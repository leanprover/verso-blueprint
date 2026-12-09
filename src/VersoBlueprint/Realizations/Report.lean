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
  coverageResult : Option Result := none
  correspondenceResult : Option Result := none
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

private def proofDocuments (report : RequirementReport) : Array DocumentKey :=
  match report.value.expected with
  | .proof goal _ => goal.documents
  | _ => #[]

private def selectedReport (registry : Registry) (ordinaryNative : Std.HashSet RealizationKey)
    (linked : Std.HashSet RealizationKey) (node : Option Name) : SnapshotReport :=
  let models := registry.realizations.filter fun value => node.all (· == value.key.node)
  let translations := registry.translations.filter fun value => node.all fun node =>
    (value.source ++ value.target).any (·.realization.node == node)
  let relationKeys := translations.foldl (init := ({} : Std.HashSet TranslationKey)) fun out row =>
    out.insert row.key
  let selected (subject : Subject) : Bool := node.isNone || match subject with
    | .realization key | .declaration key _ => node == some key.node
    | .translation key => relationKeys.contains key
    | .claim key => relationKeys.contains key.translation
  let requirements := (registry.requirements.filter (selected ·.key.subject)).map (requirement registry)
  let objectKeys := (models.flatMap (·.declarations)).foldl (init := ({} : Std.HashSet ObjectKey))
    (fun out declaration => out.insert declaration.object)
  let objects := registry.objects.filter fun value => node.isNone || objectKeys.contains value.key
  let documents := (models.flatMap (·.documents) ++ objects.filterMap (·.document) ++
    requirements.flatMap proofDocuments).foldl (init := ({} : Std.HashSet DocumentKey)) (·.insert ·)
  {
    nodes := registry.nodes.filter fun value => node.all (· == value.label)
    documents := registry.documents.filter (fun value => node.isNone || documents.contains value.key) |>.map reportedDocument
    objects
    realizations := models.map (realization registry ordinaryNative linked)
    translations := translations.map fun value => {
      value, result := registry.resultFor (.translation value.key)
      standing := registry.standingForWith linked.contains (.translation value.key)
      hasCorrespondenceContract := registry.hasCorrespondenceContract value
      coverageResult := registry.coverageResult value.key
      correspondenceResult := registry.correspondenceResult value.key }
    claims := registry.claims.filter (fun value => selected (.claim value.key)) |>.map fun value =>
      { value, result := registry.resultFor (.claim value.key)
        standing := registry.standingForWith linked.contains (.claim value.key) }
    requirements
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

/-- Inspect one concept and its incident correspondences without building
reports for the rest of the registry. -/
def ofNode (registry : Registry) (node : Name) : SnapshotReport :=
  selectedReport registry (ordinaryNativeKeys registry) registry.linkedRealizations (some node)

/-- Cached reports for a batch of node assessments, including context-only
incidence. Rows retain the order of the canonical registry report. -/
structure ReportIndex where
  private byNode : Std.HashMap Name SnapshotReport

private def addRows (buckets : Std.HashMap Name SnapshotReport) (nodes : Array Name)
    (add : SnapshotReport → SnapshotReport) : Std.HashMap Name SnapshotReport :=
  nodes.foldl (init := buckets) fun buckets node =>
    buckets.alter node fun found => some (add (found.getD default))

def ReportIndex.build (registry : Registry) : ReportIndex := Id.run do
  let report := ofRegistry registry
  let mut buckets : Std.HashMap Name SnapshotReport := {}
  for row in report.nodes do
    buckets := addRows buckets #[row.label] fun node => { node with nodes := node.nodes.push row }
  for row in report.realizations do
    buckets := addRows buckets #[row.value.key.node] fun node =>
      { node with realizations := node.realizations.push row }
  let mut incidence : Std.HashMap TranslationKey (Array Name) := {}
  for row in report.translations do
    let nodes := canonical ((row.value.source ++ row.value.target).map (·.realization.node))
    incidence := incidence.insert row.value.key nodes
    buckets := addRows buckets nodes fun node => { node with translations := node.translations.push row }
  let subjectNodes (subject : Subject) : Array Name :=
    match subject with
    | .realization key | .declaration key _ => #[key.node]
    | .translation key => incidence[key]?.getD #[]
    | .claim key => incidence[key.translation]?.getD #[]
  for row in report.claims do
    buckets := addRows buckets (subjectNodes (.claim row.value.key)) fun node =>
      { node with claims := node.claims.push row }
  for row in report.requirements do
    buckets := addRows buckets (subjectNodes row.value.key.subject) fun node =>
      { node with requirements := node.requirements.push row }
  for row in report.reviewSelections do
    buckets := addRows buckets (subjectNodes row.requirement.subject) fun node =>
      { node with reviewSelections := node.reviewSelections.push row }
  for row in report.evidence do
    buckets := addRows buckets (subjectNodes row.requirement.subject) fun node =>
      { node with evidence := node.evidence.push row }
  for key in report.unfinished do
    buckets := addRows buckets (subjectNodes (.translation key)) fun node =>
      { node with unfinished := node.unfinished.push key }
  for key in report.actionable do
    buckets := addRows buckets (subjectNodes (.translation key)) fun node =>
      { node with actionable := node.actionable.push key }
  -- Object and document indices serve every bucket, including goal documents
  -- selected by requirements on relations incident to this node.
  let objectPositions := report.objects.zipIdx.foldl (init := ({} : Std.HashMap ObjectKey Nat))
    (fun out (row, pos) => out.insert row.key pos)
  let documentPositions := report.documents.zipIdx.foldl (init := ({} : Std.HashMap DocumentKey Nat))
    (fun out (row, pos) => out.insert row.key pos)
  let byNode := buckets.map fun _ node =>
    let objects := canonical (node.realizations.flatMap fun row =>
      row.value.declarations.filterMap fun declaration => objectPositions[declaration.object]?)
    let objects := objects.map (report.objects[·]!)
    let documentKeys := node.realizations.flatMap (·.value.documents) ++ objects.filterMap (·.document) ++
      node.requirements.flatMap proofDocuments
    let documents := canonical (documentKeys.filterMap (documentPositions[·]?))
    { node with objects, documents := documents.map (report.documents[·]!) }
  return ⟨byNode⟩

def ReportIndex.ofNode (index : ReportIndex) (node : Name) : SnapshotReport :=
  index.byNode[node]?.getD default

end Informal.Realizations.Report
