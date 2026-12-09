/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Translations

/-! Output-only inspection of supplied registry contracts. This is not
project readiness, omitted Blueprint dependency closure, provider authentication
or a source/tool freshness check. All assessment delegates to existing rules. -/

namespace Informal.Realizations.Report

open Lean Validation Translations

structure Assessed (α : Type) where
  value : α
  result : Result
  standing : Standing := .unassessed
  deriving Repr, Inhabited, BEq, ToJson

structure DeclarationReport where
  value : Declaration
  subject : Subject
  result : Result
  standing : Standing := .unassessed
  deriving Repr, Inhabited, BEq, ToJson

private def reportedDocument (value : Document) : DocumentRequest :=
  { key := value.key, format := value.format }

structure RealizationReport where
  value : Realization
  result : Result
  standing : Standing := .unassessed
  declarations : Array DeclarationReport
  documents : Array DocumentRequest
  ordinaryNative : Bool
  deriving Repr, Inhabited, BEq, ToJson

structure TranslationReport where
  value : Translation
  result : Result
  standing : Standing := .unassessed
  /-- Eligibility for correspondence reporting, computed before serialization. -/
  hasCorrespondenceContract : Bool := false
  deriving Repr, Inhabited, BEq, ToJson

structure RequirementReport where
  value : Requirement
  localResult : Result
  result : Result
  deriving Repr, Inhabited, BEq, ToJson

structure EvidenceSuitability where
  matchesCurrentRequirement : Bool
  mismatch : Option String
  deriving Repr, Inhabited, BEq, ToJson

structure EvidenceReport where
  id : Name
  requirement : RequirementKey
  observation : Observation
  suitability : Option EvidenceSuitability
  selectedCurrentReview : Bool
  deriving Repr, Inhabited, BEq, ToJson

structure SnapshotReport where
  nodes : Array Node
  documents : Array DocumentRequest
  objects : Array ObjectObservation
  realizations : Array RealizationReport
  translations : Array TranslationReport
  claims : Array (Assessed Claim)
  requirements : Array RequirementReport
  reviewSelections : Array ReviewSelection
  evidence : Array EvidenceReport
  unfinished : Array TranslationKey
  actionable : Array TranslationKey
  deriving Repr, Inhabited, BEq, ToJson

private def realization (registry : Registry) (ordinaryNative : Std.HashSet RealizationKey)
    (linked : Std.HashSet RealizationKey) (value : Realization) : RealizationReport := {
  value
  result := registry.resultFor (.realization value.key)
  standing := registry.standingForWith linked.contains (.realization value.key)
  documents := value.documents.filterMap fun key => (registry.document? key).map reportedDocument
  ordinaryNative := ordinaryNative.contains value.key
  declarations := value.declarations.map fun declaration =>
    let subject := Subject.declaration value.key declaration.object
    { value := declaration, subject, result := registry.resultFor subject
      standing := registry.standingForWith linked.contains subject } }

private def requirement (registry : Registry) (value : Requirement) : RequirementReport := {
  value
  localResult := registry.localResult value.key
  result := registry.resultForRequirement value.key }

private def evidence (registry : Registry) (value : Evidence) : EvidenceReport :=
  -- Structural admission guarantees the referenced requirement. Keep this
  -- lookup total and evaluate suitability against this evidence's own contract.
  let suitability : Option EvidenceSuitability := do
    let contract ← registry.requirement? value.requirement
    let binding ← registry.bindingFor value.requirement
    let mismatch := value.mismatch? contract binding
    return { matchesCurrentRequirement := mismatch.isNone, mismatch }
  { id := value.id
    requirement := value.requirement
    observation := value.observation
    suitability
    selectedCurrentReview := (registry.selectedReview value.requirement).toOption == some (some value.id) }

/-- Index ordinary native provenance once for a batch of node reports. -/
def ordinaryNativeKeys (registry : Registry) : Std.HashSet RealizationKey :=
  registry.contributions.realizations.foldl (init := {}) fun keys record =>
    if record.isOrdinaryNativeRealization then keys.insert record.value.key else keys

private def selectedReport (registry : Registry) (ordinaryNative : Std.HashSet RealizationKey)
    (linked : Std.HashSet RealizationKey) (node : Option Name) : SnapshotReport :=
  let models := registry.realizations.filter fun value => node.all (· == value.key.node)
  let translations := registry.translations.filter fun value => node.all fun node =>
    (value.source ++ value.target).any (·.realization.node == node)
  let selected (subject : Subject) : Bool := match subject with
    | .realization key | .declaration key _ => node.all (· == key.node)
    | .translation key => translations.any (·.key == key)
    | .claim key => translations.any (·.key == key.translation)
  let requirements := registry.requirements.filter (selected ·.key.subject)
  let objects := registry.objects.filter fun value => node.isNone || models.any fun model =>
    model.declarations.any (·.object == value.key)
  let documents := models.flatMap (·.documents) ++ objects.filterMap (·.document) ++
    requirements.flatMap fun value => match value.expected with | .proof goal _ => goal.documents | _ => #[]
  {
    nodes := registry.nodes.filter fun value => node.all (· == value.label)
    documents := registry.documents.filter (fun value => node.isNone || documents.contains value.key) |>.map reportedDocument
    objects
    realizations := models.map (realization registry ordinaryNative linked)
    translations := translations.map fun value => {
      value, result := registry.resultFor (.translation value.key)
      standing := registry.standingForWith linked.contains (.translation value.key)
      hasCorrespondenceContract := registry.hasCorrespondenceContract value }
    claims := registry.claims.filter (fun value => selected (.claim value.key)) |>.map fun value =>
      { value, result := registry.resultFor (.claim value.key)
        standing := registry.standingForWith linked.contains (.claim value.key) }
    requirements := requirements.map (requirement registry)
    reviewSelections := registry.reviewSelections.filter (selected ·.requirement.subject)
    evidence := registry.evidence.filter (selected ·.requirement.subject) |>.map (evidence registry)
    unfinished := registry.unfinished.filter (fun value => selected (.translation value.key)) |>.map (·.key)
    actionable := registry.actionable.filter (fun value => selected (.translation value.key)) |>.map (·.key)
  }

/-- Inspect supplied admitted contracts through the existing evaluator/query
methods. Provider observations and exact-current-binding suitability are distinct;
neither authenticates the provider or implies aggregate readiness. Source bytes,
bindings and raw contributions are not exported. There is no report import path. -/
def ofRegistry (registry : Registry) : SnapshotReport :=
  selectedReport registry (ordinaryNativeKeys registry) registry.linkedRealizations none

/-- The same safe assessment projection restricted to a concept and its incident
correspondences. This filters output; it never admits or evaluates a partial model. -/
def ofNodeWith (registry : Registry) (ordinaryNative : Std.HashSet RealizationKey) (node : Name)
    (linked : Std.HashSet RealizationKey := registry.linkedRealizations) :
    SnapshotReport := selectedReport registry ordinaryNative linked (some node)

/-- Inspect one concept and its incident correspondences. -/
def ofNode (registry : Registry) (node : Name) : SnapshotReport :=
  ofNodeWith registry (ordinaryNativeKeys registry) node registry.linkedRealizations

end Informal.Realizations.Report
