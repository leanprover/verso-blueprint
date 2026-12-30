/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Realizations.Policy
public import VersoBlueprint.Informal.RealizationDocuments

public section

/-! Project-wide records shared by live and saved-site readers. Identity,
direct contract membership, prerequisites and current blockers are independent.

Projections expose the underlying `Layout` types. Define their methods in
that namespace so dot notation also works on inferred array elements. -/

namespace Informal.Frontier
open Lean Realizations Translations Validation

inductive EdgePurpose where
  | citation
  | validation
  deriving Inhabited, Repr, BEq, ToJson, FromJson

/-- Only references to live requirements vary between memory and file.
Keys that can name retired blockers stay structural in both forms. -/
structure Layout.Resolution (Ref : Type) where
  requirements : Array Ref := #[]
  diagnostic : Option Diagnostic := none
  deriving Inhabited, Repr, ToJson, FromJson

abbrev Resolution := Layout.Resolution RequirementKey

/-- Status of this citation at the exact destination of a policy target. -/
structure CitationCheck where
  target : RealizationKey
  status : Status
  /-- Exact destination roles whose contracts have yet to complete. -/
  outstanding : Array RealizationKey := #[]
  deriving Inhabited, Repr, BEq, Ord, ToJson, FromJson

/-- An authored incidence with its exact captured resolution. A failed
selection can still carry individually identified prerequisite contracts. -/
structure Layout.UseEdge (Ref : Type) where
  source : RealizationKey
  authoredSelector : AuthoredTarget
  selectedTargets : Array RealizationKey
  edgePurpose : EdgePurpose
  resolutionOutcome : Layout.Resolution Ref
  origin : Data.UseOrigin
  intent : Data.UseIntent
  defaultVisible : Bool
  ordinaryNative : Bool := false
  citationChecks : Array CitationCheck := #[]
  deriving Inhabited, Repr, ToJson, FromJson

abbrev UseEdge := Layout.UseEdge RequirementKey

/-- A citation names a node in the edition of the gated target. -/
def Layout.UseEdge.citationDestination (edge : Layout.UseEdge α) (target : RealizationKey) : RealizationBase :=
  { target.base with node := edge.authoredSelector.node }

inductive Action where
  | createTarget (target : RealizationKey)
  | finishNative (requirement : RequirementKey)
  | reviewCorrespondence (requirement : RequirementKey)
  deriving Inhabited, Repr, BEq, Ord, DecidableEq, Hashable, ToJson, FromJson

/-- Exact anchors keep actions reachable even for helpers without rendered rows. -/
structure ActionRow where
  action : Action
  anchors : Array RealizationKey
  deriving Inhabited, Repr, BEq, Ord, ToJson, FromJson

/-- Compact evidence for a selected unfinished judgment. Preserve exact blockers
without copying source text or diagnostic provenance into the frontier. -/
structure Reasons where
  codes : Array String := #[]
  blockedBy : Array RequirementKey := #[]
  deriving Inhabited, Repr, ToJson, FromJson

structure OpenResult extends Reasons where
  status : Status
  deriving Inhabited, Repr, ToJson, FromJson

structure OpenRealization extends OpenResult where
  key : RealizationKey
  deriving Inhabited, Repr, ToJson, FromJson

structure Delivery where
  target : RealizationBase
  slot : ObligationSlot
  deriving Inhabited, Repr, ToJson, FromJson

/-- A proves relation selects the whole translation. Other relations may
select two independent judgments. Their delivery belongs to the relation. -/
structure OpenRelation where
  translation? : Option OpenResult := none
  coverage? : Option OpenResult := none
  correspondence? : Option OpenResult := none
  deriving Inhabited, Repr, ToJson

/-- One assessed status, also used by completion when the request is selected.
An empty set of reasons still marks an outstanding request. -/
structure RelationJudgment where
  status : Status
  openReasons? : Option Reasons := none
  deriving Inhabited, Repr, ToJson, FromJson

def RelationJudgment.openResult? (judgment : RelationJudgment) : Option OpenResult :=
  judgment.openReasons?.map fun reasons => { toReasons := reasons, status := judgment.status }

/-- A result recorded for a requirement: a native check or proof, or a review. -/
structure EvidenceRow where
  /-- `check`, `proof` or `review`. -/
  kind : String
  /-- `passed`, `failed`, `unavailable` or `notApplicable`. -/
  outcome : String
  /-- The reviewer of a review. -/
  reviewer : String := ""
  /-- It was recorded for the requirement's current content and contract. -/
  current : Bool
  /-- When not current, the registry's code for why, such as `stale-content`. -/
  mismatch : String := ""
  /-- The review the project selected for its requirement. -/
  selected : Bool := false
  /-- The reviewer's note on a review. -/
  note : String := ""
  /-- The axioms the checked declaration relies on, as Lean reports them. Listed,
  not judged: an axiom policy is a separate requirement. -/
  assumptions : Array String := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- The public part of an expectation. Provider goals may contain private document paths. -/
inductive Contract where
  | check (validator : String)
  | review (criterion reviewer : String)
  | proofTarget
  | proof (witness : String)
  | proves (witness : String)
  deriving Inhabited, Repr, BEq, ToJson, FromJson

structure Issue where
  code : String
  message : String
  deriving Inhabited, Repr, ToJson, FromJson

structure Layout.RequirementRow (Ref : Type) where
  key : RequirementKey
  prerequisites : Array Ref
  status : Status
  contract : Contract
  localStatus : Status
  blockedBy : Array RequirementKey := #[]
  issues : Array Issue := #[]
  evidence : Array EvidenceRow := #[]
  /-- Present exactly when this judgment counts as unfinished work. -/
  openCodes? : Option (Array String) := none
  /-- Expected content binding for a review contract, derived from
  `Registry.bindingFor` so offline queries can report the literal binding a
  `ReviewJudgment` must quote. Present only for `.review` contracts whose
  selected inputs are available (`requirementAvailabilityFor` present and
  empty); never read back by capture. -/
  binding? : Option ContentBinding := none
  ordinaryNative : Bool := false
  deriving Inhabited, Repr, ToJson, FromJson

abbrev RequirementRow := Layout.RequirementRow RequirementKey

structure ClaimRow where
  name : Name
  interpretation : String
  assumptions : Array String := #[]
  standing : Standing
  required : Array RequirementKey := #[]
  deriving Inhabited, Repr, ToJson, FromJson

/-- An explicit relation owns its ordered endpoints and may implement a
policy delivery. For a generated relation the obligation already identifies
the direction, source and delivery. Only the ordered target roles vary. -/
inductive RelationSpec where
  | authored (project name : Name) (kind : TranslationKind) (source target : Array Endpoint)
      (delivery : Option Delivery)
  | policy (obligation : Policies.Obligation) (roles : Array Name)
  deriving Inhabited, Repr, ToJson, FromJson

/-- Navigation follows semantic endpoints only. Display also uses context. -/
structure RelationIncidence where
  spec : RelationSpec
  standing : Standing := .unassessed
  required : Array RequirementKey := #[]
  claims : Array ClaimRow := #[]
  issues : Array Issue := #[]
  coverageResult : Option RelationJudgment := none
  correspondenceResult : Option RelationJudgment := none
  openTranslation? : Option OpenResult := none
  deriving Inhabited, Repr, ToJson, FromJson

namespace RelationIncidence

/-- Reconstruct the selected requests for the completion fold and full frontier query. -/
def openRequests? (row : RelationIncidence) : Option OpenRelation := do
  let coverage? := row.coverageResult.bind RelationJudgment.openResult?
  let correspondence? := row.correspondenceResult.bind RelationJudgment.openResult?
  guard (row.openTranslation?.isSome || coverage?.isSome || correspondence?.isSome)
  return { translation? := row.openTranslation?, coverage?, correspondence? }

def key (row : RelationIncidence) : TranslationKey :=
  match row.spec with
  | .authored project name .. => .authored project name
  | .policy o _ => o.key

def kind (row : RelationIncidence) : TranslationKind :=
  match row.spec with
  | .authored _ _ kind .. => kind
  | .policy o _ => o.translationKind

def source (row : RelationIncidence) : Array Endpoint :=
  match row.spec with
  | .authored _ _ _ source .. => source
  | .policy o _ => o.sources

def target (row : RelationIncidence) : Array Endpoint :=
  match row.spec with
  | .authored _ _ _ _ target _ => target
  | .policy o roles => o.targets roles

def delivery? (row : RelationIncidence) : Option Delivery :=
  match row.spec with
  | .authored _ _ _ _ _ delivery => delivery
  | .policy o _ => some ⟨o.target, o.slot⟩

/-- All requirements attached directly to the relation or to any of its claims. -/
def allRequirements (row : RelationIncidence) : Array RequirementKey :=
  row.required ++ row.claims.flatMap (·.required)

end RelationIncidence

def semanticKeys (endpoints : Array Endpoint) : Array RealizationKey :=
  endpoints.filterMap fun ep => if ep.role == .semantic then some ep.realization else none

/-- A project can include endpoint identities outside the pages it publishes. -/
structure RealizationRow where
  key : RealizationKey
  system : Option Name := none
  /-- First source format when the node is outside the published pages. -/
  externalFormat? : Option Name := none
  planned : Bool := false
  project : String
  declarations : Array String := #[]
  documents : Array RealizationDocuments.Selection := #[]
  standing : Standing
  required : Array RequirementKey := #[]
  issues : Array Issue := #[]
  witnesses : Array TranslationKey := #[]
  deriving Inhabited, Repr, ToJson, FromJson

structure ProofRequest where
  key : RequirementKey
  specifications : Array String := #[]
  deriving Inhabited, Repr, ToJson, FromJson

/-- A source or provider diagnostic associated with an admitted concept, a
site-level policy/check (`node == .anonymous, document == none`), or an
unattached source document (`node == .anonymous, document == some doc`). -/
structure NodeDiagnostic where
  node : Name
  document : Option DocumentKey := none
  diagnostic : Diagnostic
  deriving Inhabited, Repr, BEq, Ord, ToJson, FromJson

/-- Shared rows in registry order. Display needs neither actions nor completion. -/
structure Layout.Records (Ref : Type) where
  realizations : Array RealizationRow := #[]
  proofTargets : Array ProofRequest := #[]
  requirements : Array (Layout.RequirementRow Ref) := #[]
  relations : Array RelationIncidence := #[]
  deriving Inhabited, Repr

abbrev Records := Layout.Records RequirementKey

/-- A live key identifies exactly one row in the ordered requirement table. -/
def Layout.Records.requirementIndices (data : Layout.Records α) :
    Except String (Std.HashMap RequirementKey Nat) := do
  let mut indices : Std.HashMap RequirementKey Nat := .emptyWithCapacity data.requirements.size
  for row in data.requirements, i in [:data.requirements.size] do
    if indices.contains row.key then
      throw s!"duplicate frontier requirement {(toJson row.key).compress}"
    indices := indices.insert row.key i
  return indices

/-- Navigation has exact actions, but the requested judgments have not been selected. -/
structure Layout.Work (Ref : Type) extends Layout.Records Ref where
  uses : Array (Layout.UseEdge Ref) := #[]
  actions : Array ActionRow := #[]
  sourceDiagnostics : Array NodeDiagnostic := #[]
  deriving Inhabited, Repr

abbrev Work := Layout.Work RequirementKey

def Layout.Records.documentDigests (data : Layout.Records α) : Std.HashSet String :=
  data.realizations.foldl (fun acc r => r.documents.foldl (fun out doc =>
    match doc.digest with
    | none => out
    | some digest => out.insert digest) acc) {}

/-- One set of exact-key joins for navigation and display. The arrays in
`records` retain the order needed for projections. -/
structure Lookup where
  records : Records
  models : Std.HashMap RealizationKey RealizationRow
  requirements : Std.HashMap RequirementKey RequirementRow
  relations : Std.HashMap TranslationKey RelationIncidence

def Layout.Records.lookup (data : Frontier.Records) : Lookup := {
  records := data
  models := .ofArray (data.realizations.map fun row => (row.key, row))
  requirements := .ofArray (data.requirements.map fun row => (row.key, row))
  relations := .ofArray (data.relations.map fun row => (row.key, row)) }

private def outcomeText : Validation.Outcome → String
  | .passed => "passed"
  | .failed => "failed"
  | .unavailable => "unavailable"
  | .notApplicable => "notApplicable"

private def evidenceOf (registry : Translations.Registry) (value : Validation.Evidence)
    (selected : Bool) : EvidenceRow :=
  let suitability : Option (Option String) := do
    let contract ← registry.requirement? value.requirement
    let binding ← registry.bindingFor value.requirement
    return value.mismatch? contract binding
  let mismatch := suitability.join.getD ""
  let current := suitability == some none
  match value.observation with
  | .check o =>
    { kind := "check", outcome := outcomeText o.outcome, current, mismatch, assumptions := o.assumptions }
  | .proof o =>
    { kind := "proof", outcome := outcomeText o.outcome, current, mismatch, assumptions := o.assumptions }
  | .review o =>
    { kind := "review", outcome := outcomeText o.outcome, current, mismatch, selected
      reviewer := o.reviewer.toString (escape := false), note := o.explanation }

private def contractOf : Expectation → Contract
  | .check n => .check (n.toString (escape := false))
  | .review c r => .review (c.toString (escape := false)) (r.toString (escape := false))
  | .proofTarget _ => .proofTarget
  | .proof _ witness => .proof witness.native
  | .proves witness => .proves witness.native

private def issues (diags : Array Diagnostic) : Array Issue :=
  diags.map fun d => ⟨d.code, d.message⟩

private def subjectIssues (r : Registry) (subject : Subject)
    (required : Array RequirementKey) : Array Issue :=
  let result := r.resultFor subject
  if result.complete then #[] else
    let explained := required.flatMap fun key => (r.resultForRequirement key).diagnostics
    issues (result.diagnostics.filter (!explained.contains ·))

/-- Export records and their matching bodies from the same admitted registry.
The selection index is local to this projection. -/
def records (r : Registry) (specifications : Std.HashMap RealizationKey (Array Name))
    (policyOverrides : Std.HashMap TranslationKey Policies.Obligation) :
    Records × Array RealizationDocuments.Payload := Id.run do
  let docs := RealizationDocuments.capture r
  let mut evidence : Std.HashMap RequirementKey (Array EvidenceRow) := {}
  for value in r.evidence do
    let selected := (r.selectedReview value.requirement).toOption == some (some value.id)
    let row := evidenceOf r value selected
    evidence := evidence.alter value.requirement fun prior => some ((prior.getD #[]).push row)
  let requirements := r.requirements.map fun req =>
    let result := r.resultForRequirement req.key
    let localResult := r.localResult req.key
    let binding? := match req.expected with
      | .review .. =>
        if (r.requirementAvailabilityFor req.key).any Array.isEmpty then
          r.bindingFor req.key
        else none
      | _ => none
    { key := req.key, prerequisites := req.prerequisites, contract := contractOf req.expected
      status := result.status, localStatus := localResult.status, blockedBy := result.blockedBy
      issues := if localResult.complete then #[] else issues localResult.diagnostics
      evidence := evidence.getD req.key #[], binding? : RequirementRow }
  let relations := r.translations.map fun tr =>
    let claims := (r.claimsForTranslation tr.key).map fun c =>
      { name := c.key.name, interpretation := c.interpretation
        assumptions := c.assumptions, standing := r.standingFor (.claim c.key), required := c.required : ClaimRow }
    let subject := Subject.translation tr.key
    let spec : RelationSpec := match tr.key with
      | .authored project name =>
        let delivery : Option Delivery := policyOverrides[tr.key]?.map fun o => ⟨o.target, o.slot⟩
        .authored project name tr.kind tr.source tr.target delivery
      | .policy o => .policy o tr.targetRoles
    { spec, required := tr.required
      claims, standing := r.standingFor subject
      issues := subjectIssues r subject (tr.required ++ claims.flatMap (·.required))
      coverageResult := (r.coverageResult tr.key).map fun result => { status := result.status }
      correspondenceResult := (r.correspondenceResult tr.key).map fun result => { status := result.status } : RelationIncidence }
  let realizations := r.realizations.map fun model =>
    let subject := Subject.realization model.key
    let standing := r.standingFor subject
    let required := model.requirements
    { key := model.key, system := model.context.system, planned := model.isPlanned
      project := model.context.project.toString (escape := false)
      declarations := model.declarations.map (·.object.native)
      documents := model.documents.map (docs.selections[·]!)
      standing, required, issues := subjectIssues r subject required
      witnesses := if standing == .linked then r.linkedWitnessesFor model.key else #[] : RealizationRow }
  let proofTargets := r.proofTargets.filterMap fun key => do
    let .realization model := key.subject | none
    return { key, specifications := (canonical (specifications.getD model #[])).map Name.toString : ProofRequest }
  return ({ requirements, relations, realizations, proofTargets }, docs.payloads)

end Informal.Frontier
