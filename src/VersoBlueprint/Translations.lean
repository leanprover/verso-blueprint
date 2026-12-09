/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Validation
import VersoBlueprint.Util.SHA256
import VersoBlueprint.Validation.BindingEncoding
import Lean.Util.SCC
import Std.Data.TreeSet.Basic

/-! Pure admission and validation for canonical Blueprint capture. Admission
checks supplied observations; it does not authenticate their providers. Production
consumers obtain fresh observations through `Realizations.Capture`. -/

namespace Informal.Translations

open Lean Realizations Validation

/-- The kinds of relation with a defined validation policy. -/
inductive TranslationKind where
  | correspondence
  | proves
  | formalization
  | informalization
  deriving Ord, Repr, Inhabited, BEq, ReflBEq, LawfulBEq, Hashable, DecidableEq

def TranslationKind.wireName : TranslationKind → String
  | .correspondence => "correspondence"
  | .proves => "proves"
  | .formalization => "formalization"
  | .informalization => "informalization"

def TranslationKind.ofWireName? : String → Option TranslationKind
  | "correspondence" => some .correspondence
  | "proves" => some .proves
  | "formalization" => some .formalization
  | "informalization" => some .informalization
  | _ => none

instance : ToJson TranslationKind where
  toJson kind := .str kind.wireName

instance : FromJson TranslationKind where
  fromJson? json := do
    let name ← json.getStr?
    let some kind := TranslationKind.ofWireName? name | throw s!"Unknown translation kind '{name}'"
    return kind

/-- Contextual endpoints bind review content without gating target completion. -/
inductive EndpointRole where
  | semantic
  | context
  deriving Ord, Repr, Inhabited, BEq, ReflBEq, LawfulBEq, Hashable, DecidableEq

def EndpointRole.tag : EndpointRole → String
  | .semantic => "target"
  | .context => "context"

instance : ToJson EndpointRole where
  toJson role := .str role.tag

instance : FromJson EndpointRole where
  fromJson? json := do
    match ← json.getStr? with
    | "target" => pure .semantic
    | "context" => pure .context
    | name => throw s!"Unknown endpoint role '{name}'"

/-- An exact realization selected as a semantic endpoint or contextual input. -/
structure Endpoint where
  realization : RealizationKey
  role : EndpointRole := .semantic
  deriving Ord, Repr, Inhabited, BEq, ReflBEq, LawfulBEq, Hashable, DecidableEq, ToJson, FromJson

instance : Coe RealizationKey Endpoint := ⟨fun key => { realization := key }⟩

structure Translation where
  key : TranslationKey
  kind : TranslationKind := .correspondence
  /-- Classification only; tags never select validation policy or enter bindings. -/
  tags : Array Name := #[]
  source : Array Endpoint
  target : Array Endpoint
  /-- Exact requirements, including selected target validation and obligations. -/
  required : Array RequirementKey := #[]
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

structure Claim where
  key : ClaimKey
  interpretation : String
  assumptions : Array String := #[]
  /-- Validation of this claim itself. External mathematical obligations belong
  in these requirements' prerequisites and cannot replace claim-local evidence. -/
  required : Array RequirementKey := #[]
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

/-- Declared origins, formats, and roles that can name unmaterialized endpoints. -/
structure Vocab where
  origins : Array Name := #[]
  formats : Array Name := #[]
  roles : Array Name := #[]
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson, FromJson

/-- Collected before cross-record resolution, permitting forward references. -/
structure Input where
  nodes : Array (Contribution Node) := #[]
  documents : Array (Contribution Document) := #[]
  objects : Array (Contribution ObjectObservation) := #[]
  realizations : Array (Contribution Realization) := #[]
  translations : Array (Contribution Translation) := #[]
  claims : Array (Contribution Claim) := #[]
  requirements : Array (Contribution Requirement) := #[]
  evidence : Array (Contribution Evidence) := #[]
  reviewSelections : Array (Contribution ReviewSelection) := #[]
  bindingInputs : Array (Contribution BindingInput) := #[]
  vocab : Vocab := {}
  /-- Complete role evidence rules out inapplicable missing endpoints. An exact
  registered realization, including a planning stub, takes precedence. -/
  baseClassifications : Array (RealizationBase × Array Name) := #[]
  deriving Repr, Inhabited, BEq, DecidableEq, ToJson

/-- Exact keys referenced by definitions, relation endpoints, requirement subjects,
and binding-input subjects. Keys appearing only inside a requirement's `prerequisites`
are covered once that prerequisite requirement is itself declared (otherwise admission
rejects the input with `unknown-requirement`). -/
def Input.allReferencedRealizationKeys (input : Input) : Array RealizationKey :=
  canonical <| input.realizations.map (·.value.key) ++
    input.translations.flatMap (fun record =>
      (record.value.source ++ record.value.target).map (·.realization)) ++
    input.requirements.filterMap (·.value.key.subject.realization?) ++
    input.bindingInputs.filterMap (·.value.subject.realization?)

/-- Availability of the same selection whose parts enter a content binding.
Native checks can use fresh observations without the semantic descriptors that
a review of native content requires. -/
private structure ContentAvailability where
  sourceIssues : Array Diagnostic := #[]
  semanticIssues : Array Diagnostic := #[]
  deriving Repr, Inhabited

/-- Construct only through full admission. All indexes/caches are derived from
this one immutable input; public source access cannot update a Registry. -/
structure Registry where
  private mk ::
  private input : Input
  private nodeValues : Array Node
  private documentValues : Array Document
  private objectValues : Array ObjectObservation
  private realizationValues : Array Realization
  private translationValues : Array Translation
  private claimValues : Array Claim
  private requirementValues : Array Requirement
  private semanticValues : Array BindingInput
  private reviewSelectionValues : Array ReviewSelection
  private evidenceValues : Array Evidence
  private nodeIndex : Std.HashMap Name Node
  private documentIndex : Std.HashMap DocumentKey Document
  private objectIndex : Std.HashMap ObjectKey ObjectObservation
  private realizationIndex : Std.HashMap RealizationKey Realization
  private effectiveVocab : Vocab
  private baseClassificationIndex : Std.HashMap RealizationBase (Array Name)
  private translationIndex : Std.HashMap TranslationKey Translation
  private claimIndex : Std.HashMap ClaimKey Claim
  private claimsByTranslationIndex : Std.HashMap TranslationKey (Array Claim) := {}
  private requirementIndex : Std.HashMap RequirementKey Requirement
  private reviewSelectionIndex : Std.HashMap RequirementKey (Array ReviewSelection)
  private evidenceIndex : Std.HashMap RequirementKey (Array Evidence)
  private requiredIndex : Std.HashMap Subject (Array RequirementKey) := {}
  private contentAvailability : Std.HashMap Subject ContentAvailability := {}
  private requirementAvailability : Std.HashMap RequirementKey (Array Diagnostic) := {}
  private bindings : Std.HashMap RequirementKey ContentBinding := {}
  private localValues : Std.HashMap RequirementKey Result := {}
  private resultValues : Std.HashMap RequirementKey Result := {}
  deriving Repr

private def values [BEq α] [Ord α] (records : Array (Contribution α)) : Array α :=
  canonical (records.map (·.value))

private def indexBy [BEq κ] [Hashable κ] (key : α → κ) (values : Array α) : Std.HashMap κ α :=
  values.foldl (fun out value => out.insert (key value) value) {}

/-- Read-only admitted source. Changing input requires complete admission. -/
def Registry.contributions (r : Registry) : Input := r.input

def Registry.vocab (r : Registry) : Vocab := r.effectiveVocab

def Registry.nodes (r : Registry) : Array Node := r.nodeValues
def Registry.documents (r : Registry) : Array Document := r.documentValues
def Registry.objects (r : Registry) : Array ObjectObservation := r.objectValues
def Registry.realizations (r : Registry) : Array Realization := r.realizationValues
def Registry.translations (r : Registry) : Array Translation := r.translationValues
def Registry.claims (r : Registry) : Array Claim := r.claimValues
def Registry.requirements (r : Registry) : Array Requirement := r.requirementValues
def Registry.evidence (r : Registry) : Array Evidence := r.evidenceValues
def Registry.evidenceForRequirement (r : Registry) (key : RequirementKey) : Array Evidence :=
  r.evidenceIndex[key]?.getD #[]
def Registry.reviewSelections (r : Registry) : Array ReviewSelection := r.reviewSelectionValues

def Registry.bindingInputs (r : Registry) : Array BindingInput := r.semanticValues

def Registry.document? (r : Registry) (key : DocumentKey) : Option Document := r.documentIndex[key]?

def Registry.realization? (r : Registry) (key : RealizationKey) : Option Realization := r.realizationIndex[key]?
def Registry.translation? (r : Registry) (key : TranslationKey) : Option Translation := r.translationIndex[key]?
def Registry.requirement? (r : Registry) (key : RequirementKey) : Option Requirement := r.requirementIndex[key]?
def Registry.claim? (r : Registry) (key : ClaimKey) : Option Claim := r.claimIndex[key]?

def Registry.claimsForTranslation (r : Registry) (key : TranslationKey) : Array Claim :=
  r.claimsByTranslationIndex[key]?.getD #[]

/-- Whether a translation has an attached claim or an explicitly required
review contract. A coverage-only formalization can complete without either. -/
def Registry.hasCorrespondenceContract (r : Registry) (relation : Translation) : Bool :=
  !(r.claimsForTranslation relation.key).isEmpty ||
    relation.required.any fun key =>
      key.subject == .translation relation.key &&
        (r.requirement? key).any fun requirement =>
          match requirement.expected with
          | .review .. => true
          | _ => false

/-- Whether a complete translation of `kind` attests that its semantic endpoints say
the same thing. `proves` relates a proof to its statement, and coverage-only
`formalization` or `informalization` relations without a correspondence contract
never vouch for cross-realization correspondence; context endpoints never take part. -/
def attestsCorrespondence (kind : TranslationKind) (hasCorrespondenceContract : Bool) : Bool :=
  match kind with
  | .proves => false
  | .correspondence => true
  | .formalization | .informalization => hasCorrespondenceContract

private def issue [ToJson α] (code : String) (subject : α) (message : String)
    (provenance : Array Provenance := #[]) : Diagnostic :=
  { code, subject := (toJson subject).compress, message, provenance := canonical provenance }

private def familyIssues [BEq α] [Ord α] [BEq κ] [Hashable κ] [ToJson κ]
    (family : String) (key : α → κ) (records : Array (Contribution α))
    (extraConflict : Array (Contribution α) → Bool := fun _ => false) : Array Diagnostic := Id.run do
  let mut buckets : Std.HashMap κ (Array (Contribution α)) := {}
  for record in records do
    let k := key record.value
    buckets := buckets.insert k ((buckets[k]?.getD #[]).push record)
  let mut diagnostics := #[]
  for (k, bucket) in buckets do
    if (values bucket).size > 1 || extraConflict bucket then
      diagnostics := diagnostics.push <| issue DiagnosticCode.semanticConflict k
        s!"Incompatible {family} definitions" (bucket.map (·.provenance))
  return diagnostics

/-- Compose compatible planning and content records by exact realization key.
The original producer records remain available for provenance and replay checks. -/
def normalizeRealizations (records : Array (Contribution Realization)) :
    Array Realization × Array Diagnostic := Id.run do
  let mut buckets : Std.HashMap RealizationKey (Array (Contribution Realization)) := {}
  for record in records do
    let key := record.value.key
    buckets := buckets.insert key ((buckets[key]?.getD #[]).push record)
  let mut realizations := #[]
  let mut diagnostics := #[]
  for (key, bucket) in buckets do
    let some first := bucket[0]? | continue
    let (stubs, content) := bucket.partition (·.value.isPlanned)
    let bodies := values content
    if bucket.any (·.value.context != first.value.context) || bodies.size > 1 then
      diagnostics := diagnostics.push <| issue DiagnosticCode.semanticConflict key
        "Incompatible realization definitions" (bucket.map (·.provenance))
      continue
    let model := bodies[0]?.getD first.value
    let model := if stubs.isEmpty then model else
      { model with required := canonical (model.required ++ stubs.flatMap (·.value.required)) }
    realizations := realizations.push model
  return (canonical realizations, canonical diagnostics)

/-- Check same-family records by typed equality, not lossy display serialization.
The tag below only distinguishes families sharing a producer id. -/
private def producerRecords [BEq α] (tag : String) (records : Array (Contribution α)) :
    Array (Name × String × Provenance × Bool) := Id.run do
  let mut seen : Std.HashMap Name (Contribution α) := {}
  let mut result := #[]
  for record in records do
    let compatible :=  (seen[record.provenance.id]?).all (· == record)
    seen := seen.insert record.provenance.id record
    result := result.push (record.provenance.id, tag, record.provenance, compatible)
  return result

private def Input.structuralProducers (input : Input) : Array (Name × String × Provenance × Bool) :=
  producerRecords "node" input.nodes ++ producerRecords "document" input.documents ++
    producerRecords "object" input.objects ++ producerRecords "realization" input.realizations ++
    producerRecords "translation" input.translations ++ producerRecords "claim" input.claims ++
    producerRecords "requirement" input.requirements ++
    producerRecords "reviewSelection" input.reviewSelections ++
    producerRecords "bindingInput" input.bindingInputs

private abbrev ProducerBuckets := Std.HashMap Name (Array (String × Provenance × Bool))

/-- Extend only the affected producer buckets. An old structural bucket is
available by identity when an evidence producer tries to reuse that identity. -/
private def producerBuckets (records : Array (Name × String × Provenance × Bool))
    (prior : ProducerBuckets := {}) : ProducerBuckets := Id.run do
  let mut buckets : ProducerBuckets := {}
  for (id, family, provenance, compatible) in records do
    let bucket := buckets[id]?.getD (prior[id]?.getD #[])
    buckets := buckets.insert id (bucket.push (family, provenance, compatible))
  return buckets

private def producerIssues (buckets : ProducerBuckets) : Array Diagnostic := Id.run do
  let mut diagnostics := #[]
  for (id, bucket) in buckets do
    if id.isAnonymous || bucket.any (·.2.1.moduleName.isAnonymous) || bucket.any (! ·.2.2) ||
        bucket.any (fun entry => entry.1 != bucket[0]!.1) then
      diagnostics := diagnostics.push <| issue DiagnosticCode.producerCollision id
        "Producer-site identity is empty or has incompatible records" (bucket.map (·.2.1))
  return diagnostics

def Registry.hasSubject (r : Registry) : Subject → Bool
  | .realization key => (r.realization? key).isSome
  | .declaration key object => (r.realization? key).any (·.declarations.any (·.object == object))
  | .translation key => (r.translation? key).isSome
  | .claim key => (r.claim? key).isSome

/-- Own-type reuse is applicable only to these exact owned native selections.
Role data is checked independently of realization names. -/
def Registry.ownTypeEndpoints (r : Registry) (relation : Translation) (witness : ObjectKey) : Bool := Id.run do
  let #[source] := relation.source | return false
  let #[target] := relation.target | return false
  let some proof := r.realization? source.realization | return false
  let some statement := r.realization? target.realization | return false
  return source.role == .semantic && target.role == .semantic && !proof.isPlanned && !statement.isPlanned &&
    proof.key.role == `proof && statement.key.role == `statement &&
    proof.key.origin == statement.key.origin && proof.key.format == `lean && statement.key.format == `lean &&
    proof.context == witness.context && statement.context == witness.context &&
    proof.documents.isEmpty && statement.documents.isEmpty &&
    proof.declarations.size == 1 && statement.declarations.size == 1 &&
    proof.declarations[0]!.object == witness && statement.declarations[0]!.object == witness &&
    proof.declarations[0]!.projection == .implementation && statement.declarations[0]!.projection == .statement

/-- Reject structurally invalid endpoint keys. A registered stub takes precedence
over classification. Relation-specific materialization checks follow this ladder. -/
def Registry.endpointAdmissionIssue? (r : Registry) (endpoint : Endpoint) : Option Diagnostic :=
  let key := endpoint.realization
  let vocab := r.vocab
  if !r.nodeIndex.contains key.node then
    some (issue DiagnosticCode.missingNode endpoint "Endpoint node does not exist")
  else if key.origin.isAnonymous || key.format.isAnonymous || key.role.isAnonymous ||
      !vocab.origins.contains key.origin || !vocab.formats.contains key.format ||
      !vocab.roles.contains key.role then
    some (issue DiagnosticCode.unknownVocabulary endpoint "Endpoint origin, format, or role is outside registry vocabulary")
  else if (r.realization? key).isSome then none
  else if (r.baseClassificationIndex[key.base]?).any (! ·.contains key.role) then
    some (issue DiagnosticCode.roleNotApplicable endpoint "Endpoint role is not applicable to the classified realization base")
  else none

def Registry.nodeReferenceIssues (r : Registry) : Array Diagnostic :=
  r.nodes.filterMap fun node =>
    if node.label.isAnonymous then some (issue DiagnosticCode.invalidNode node.label "Empty node label")
    else none

def Registry.documentReferenceIssues (r : Registry) : Array Diagnostic :=
  r.documents.filterMap fun doc =>
    if !doc.key.valid || doc.format.isAnonymous then
      some (issue DiagnosticCode.invalidDocument doc.key "Invalid document identity")
    else none

def Registry.objectReferenceIssues (r : Registry) : Array Diagnostic := Id.run do
  let mut diagnostics := #[]
  for object in r.objects do
    if !object.key.valid then
      diagnostics := diagnostics.push <| issue DiagnosticCode.invalidObject object.key "Invalid object identity"
    if let some doc := object.document then
      if doc.context != object.key.context || !r.documentIndex.contains doc then
        diagnostics := diagnostics.push <| issue DiagnosticCode.unknownDocument object.key "Missing/wrong-context source"
  return diagnostics

def Registry.realizationReferenceIssues (r : Registry) : Array Diagnostic := Id.run do
  let mut diagnostics := #[]
  for realization in r.realizations do
    if !realization.key.base.valid || !realization.context.valid ||
        !r.nodeIndex.contains realization.key.node then
      diagnostics := diagnostics.push <| issue DiagnosticCode.invalidRealization realization.key "Missing node/context"
    if realization.body matches .materialized #[] #[] then
      diagnostics := diagnostics.push <| issue DiagnosticCode.invalidRealization realization.key
        "A materialized realization requires a document or declaration selection"
    if realization.key.role.isAnonymous then
      diagnostics := diagnostics.push <| issue DiagnosticCode.invalidRole realization.key "Missing mathematical role"
    if (canonical (realization.declarations.map (·.object))).size != realization.declarations.size then
      diagnostics := diagnostics.push <| issue DiagnosticCode.duplicateDeclaration realization.key "Duplicate declaration"
    for doc in realization.documents do
      if doc.context != realization.context || !r.documentIndex.contains doc then
        diagnostics := diagnostics.push <| issue DiagnosticCode.unknownDocument realization.key "Missing/wrong-context owned source"
    for decl in realization.declarations do
      if !decl.object.valid || decl.object.context != realization.context then
        diagnostics := diagnostics.push <| issue DiagnosticCode.wrongProject decl.object "Declaration is outside realization context"
      for key in decl.required do
        if key.subject.realization? != some realization.key then
          diagnostics := diagnostics.push <| issue DiagnosticCode.wrongSubject key "Declaration requirement belongs elsewhere"
        if let .declaration _ object := key.subject then
          if object != decl.object then
            diagnostics := diagnostics.push <| issue DiagnosticCode.wrongDeclarationSubject key
              "A declaration-local requirement cannot validate a sibling declaration"
        if let .realization _ := key.subject then
          if let some req := r.requirement? key then
            if let .proof _ witness := req.expected then
              if witness != decl.object then
                diagnostics := diagnostics.push <| issue DiagnosticCode.wrongWitness key "Declaration requires its own checked witness"
    for key in realization.requirements do
      if key.subject.realization? != some realization.key then
        diagnostics := diagnostics.push <| issue DiagnosticCode.wrongSubject key "Realization requirement belongs elsewhere"
  return diagnostics

def Registry.translationReferenceIssues (r : Registry) : Array Diagnostic := Id.run do
  let mut diagnostics := #[]
  for translation in r.translations do
    let endpoints := translation.source ++ translation.target
    if !translation.key.valid ||
        !translation.source.any (·.role == .semantic) ||
        !translation.target.any (·.role == .semantic) ||
        (canonical (endpoints.map (·.realization))).size != endpoints.size then
      diagnostics := diagnostics.push <| issue DiagnosticCode.invalidEndpoints translation.key
        "Translation needs distinct endpoints and a semantic endpoint on each side"
    let proves := translation.kind == .proves
    let mut wrongProofEndpoints := false
    for endpoint in endpoints do
      let admissionIssue := r.endpointAdmissionIssue? endpoint
      if let some diagnostic := admissionIssue then
        diagnostics := diagnostics.push diagnostic
      if proves && (endpoint.role == .context ||
          (admissionIssue.isNone && !(r.realization? endpoint.realization).any (! ·.isPlanned))) then
        wrongProofEndpoints := true
    if wrongProofEndpoints then
      diagnostics := diagnostics.push <| issue DiagnosticCode.wrongProofEndpoints translation.key
        "A proves relation requires materialized non-stub semantic proof and statement endpoints"
  return diagnostics

def Registry.claimReferenceIssues (r : Registry) : Array Diagnostic := Id.run do
  let mut diagnostics := #[]
  for claim in r.claims do
    if (r.translation? claim.key.translation).isNone || claim.key.name.isAnonymous || blank claim.interpretation then
      diagnostics := diagnostics.push <| issue DiagnosticCode.invalidClaim claim.key "Claim needs owner/name/interpretation"
    for key in claim.required do
      if key.subject != .claim claim.key then
        diagnostics := diagnostics.push <| issue DiagnosticCode.wrongClaimSubject claim.key
          "Claim validation must name this claim; link external obligations through prerequisites"
          ((r.contributions.claims.filter (·.value.key == claim.key)).map (·.provenance))
  return diagnostics

def Registry.requirementReferenceIssues (r : Registry) : Array Diagnostic := Id.run do
  let mut diagnostics := #[]
  for requirement in r.requirements do
    if !r.hasSubject requirement.key.subject || requirement.key.name.isAnonymous || !requirement.expected.valid then
      diagnostics := diagnostics.push <| issue DiagnosticCode.invalidRequirement requirement.key "Invalid subject/name/expectation"
    if let .proves witness := requirement.expected then
      let valid : Bool := match requirement.key.subject with
        | .translation key => (r.translation? key).any fun relation =>
            relation.kind == .proves && r.ownTypeEndpoints relation witness
        | _ => false
      unless valid do
        diagnostics := diagnostics.push <| issue DiagnosticCode.wrongProofEndpoints requirement.key
          "Own-type proof support requires exact P/S selections of the same declaration"
    if requirement.expected.isNativeDeclarationCheck then
      match requirement.key.subject with
      | .declaration _ object =>
        if object.context.system != some `lean then
          diagnostics := diagnostics.push <| issue DiagnosticCode.wrongNativeContext requirement.key
            "Native Lean checks require a Lean declaration subject"
      | _ =>
        diagnostics := diagnostics.push <| issue DiagnosticCode.wrongNativeSubject requirement.key
          "An own-declaration native check must name the exact declaration it checks"
    if let .proof goal witness := requirement.expected then
      if let .declaration _ object := requirement.key.subject then
        if witness != object then
          diagnostics := diagnostics.push <| issue DiagnosticCode.wrongWitness requirement.key
            "Declaration requires its own checked witness"
      if let some key := requirement.key.subject.realization? then
        if !(r.realization? key).any (·.context == goal.context) then
          diagnostics := diagnostics.push <| issue DiagnosticCode.wrongProject requirement.key "Proof goal is outside realization context"
      for doc in goal.documents do
        if doc.context != goal.context || !r.documentIndex.contains doc then
          diagnostics := diagnostics.push <| issue DiagnosticCode.unknownDocument requirement.key "Missing expected-goal source"
    for key in requirement.prerequisites do
      if (r.requirement? key).isNone then
        diagnostics := diagnostics.push <| issue DiagnosticCode.unknownRequirement key "Missing prerequisite"
  return diagnostics

def Registry.requiredReferenceIssues (r : Registry) : Array Diagnostic := Id.run do
  let mut diagnostics := #[]
  let required := r.realizations.flatMap (·.requirements) ++
    r.translations.flatMap (·.required) ++ r.claims.flatMap (·.required)
  for key in required do
    if (r.requirement? key).isNone then
      diagnostics := diagnostics.push <| issue DiagnosticCode.unknownRequirement key "Missing contract requirement"
  return diagnostics

def Registry.reviewSelectionReferenceIssues (r : Registry) : Array Diagnostic := Id.run do
  let mut diagnostics := #[]
  for selection in r.reviewSelections do
    unless (r.requirement? selection.requirement).any (fun req => match req.expected with
        | .review .. => true | _ => false) do
      diagnostics := diagnostics.push <| issue DiagnosticCode.invalidReviewSelection selection.requirement
        "Current review selections require an existing named-reviewer obligation"
  return diagnostics

def Registry.bindingInputReferenceIssues (r : Registry) : Array Diagnostic := Id.run do
  let mut diagnostics := #[]
  for input in r.bindingInputs do
    if !r.hasSubject input.subject || input.name.isAnonymous || blank input.content then
      diagnostics := diagnostics.push <| issue DiagnosticCode.invalidBindingInput input.subject "Missing semantic subject/name/content"
    if let some key := input.requirement then
      unless key.subject == input.subject && (r.requirement? key).isSome do
        diagnostics := diagnostics.push <| issue DiagnosticCode.invalidBindingInput key
          "A contract input must name an existing requirement of its subject"
  return diagnostics

def Registry.referenceIssues (r : Registry) : Array Diagnostic :=
  r.nodeReferenceIssues ++ r.documentReferenceIssues ++ r.objectReferenceIssues ++
    r.realizationReferenceIssues ++ r.translationReferenceIssues ++ r.claimReferenceIssues ++
    r.requirementReferenceIssues ++ r.requiredReferenceIssues ++ r.reviewSelectionReferenceIssues ++
    r.bindingInputReferenceIssues

private def Registry.evidenceIssues (r : Registry) (records : Array (Contribution Evidence))
    (evidence : Array Evidence) : Array Diagnostic :=
  familyIssues "evidence" (·.id) records ++ evidence.filterMap fun item =>
    if item.id.isAnonymous || (r.requirement? item.requirement).isNone then
      some (issue DiagnosticCode.invalidEvidence item.id "Missing evidence identity/requirement")
    else none

private def Registry.computeRequiredFor (r : Registry) : Subject → Array RequirementKey
  | .realization key => (r.realization? key).map (·.requirements) |>.getD #[]
  | .declaration key object =>
      ((r.realization? key).bind (fun value => value.declarations.find? (·.object == object))).map
        (·.required) |>.getD #[]
  | .translation key =>
      ((r.translation? key).map (·.required) |>.getD #[]) ++
        (r.claimsForTranslation key).flatMap (·.required)
  | .claim key => (r.claim? key).map (·.required) |>.getD #[]

def Registry.requiredFor (r : Registry) (subject : Subject) : Array RequirementKey :=
  r.requiredIndex[subject]?.getD #[]

private def fingerprint (domain : String) (value : Json) : String :=
  SHA256.tagged domain #[value.compress]

private def sourceTag (scope : ContentScope) : Name :=
  if scope == .statement then NativeLean.statementContext else NativeLean.sourceContext

/-- Only the native provider's two known content descriptors are scope-selected.
Other supplied inputs remain conservative. Expected-goal and dependency-selection
descriptors belong to individual contracts, never to every review of their
containing realization: a proof binds its expected-goal semantic context and a
selection check binds its selection record. -/
private def selectedInput (scope : ContentScope) (native : Bool) (input : BindingInput) : Bool :=
  input.requirement.isNone &&
    (!(native && (input.name == NativeLean.sourceContext || input.name == NativeLean.statementContext)) ||
      input.name == sourceTag scope)

private structure SelectedContent where
  parts : Array String := #[]
  availability : ContentAvailability := {}
  unmaterialized : Bool := false
  deriving Inhabited

private def ContentAvailability.issues (availability : ContentAvailability)
    (includeSemantics : Bool := true) : Array Diagnostic :=
  canonical (availability.sourceIssues ++ if includeSemantics then availability.semanticIssues else #[])

private def selectDocument (documents : Std.HashMap DocumentKey SelectedContent)
    (key : DocumentKey) : SelectedContent :=
  documents[key]?.getD {
    availability.sourceIssues := #[issue DiagnosticCode.contentUnavailable key "Selected canonical source is missing"] }

/-- A foreign declaration binds the identity and bytes of its source document.
Lean declarations instead use current compiled semantics. -/
private def Registry.selectObject (r : Registry) (documents : Std.HashMap DocumentKey SelectedContent)
    (key : ObjectKey) : SelectedContent := Id.run do
  let some observation := r.objectIndex[key]? | return {
    availability.sourceIssues := #[issue DiagnosticCode.objectUnavailable key "No source resolution observation"] }
  let native := key.context.system == some `lean
  let source := if native then {} else match observation.document with
    | some document => selectDocument documents document
    | none => {
      availability.sourceIssues := #[issue DiagnosticCode.objectUnavailable key "No canonical source document for selected declaration"] }
  if observation.resolution != .resolved then
    return { source with availability.sourceIssues := #[
      issue DiagnosticCode.objectUnavailable key s!"{repr observation.resolution}: {observation.explanation}"] }
  return source

private def bindingInputPart (input : BindingInput) : String :=
  (BindingEncoding.bindingInput input).compress

private def claimPart (claim : Claim) : String :=
  (BindingEncoding.claim claim.key claim.interpretation claim.assumptions).compress

private def combineAvailability (selections : Array SelectedContent) : ContentAvailability := {
  sourceIssues := selections.flatMap (·.availability.sourceIssues)
  semanticIssues := selections.flatMap (·.availability.semanticIssues) }

/-- Resolve an owned declaration or document once for both its binding parts
and availability. Role projections and endpoint order remain structural. -/
private def Registry.selectContent (r : Registry) (documents : Std.HashMap DocumentKey SelectedContent)
    (subjectInputs : Std.HashMap Subject (Array BindingInput)) :
    Std.HashMap Subject SelectedContent := Id.run do
  let inputs (subject : Subject) (scope : ContentScope) (native : Bool) :=
    (subjectInputs[subject]?.getD #[]).filter (selectedInput scope native)
  let bindingSubjects := r.requirements.foldl (fun out req => out.insert req.key.subject)
    ({} : Std.HashSet Subject)
  -- Model parts are also used by relation endpoints. Source availability is
  -- needed for any model, even if no assessment binds that entire model.
  let boundModels := r.translations.foldl (fun out relation =>
    (relation.source ++ relation.target).foldl
      (fun out endpoint => out.insert (.realization endpoint.realization)) out) bindingSubjects
  let mut content : Std.HashMap Subject SelectedContent := {}
  for model in r.realizations do
    let subject := Subject.realization model.key
    if model.isPlanned then
      content := content.insert subject {
        availability.sourceIssues := #[issue DiagnosticCode.plannedRealization model.key
          "Realization is a planning stub without content"]
        unmaterialized := true }
      continue
    let mut declarations := #[]
    let mut associationIssues := #[]
    let mut observationIssues := #[]
    for declaration in model.declarations do
      let object := declaration.object
      let subject := Subject.declaration model.key object
      let native := object.context.system == some `lean
      let source := r.selectObject documents object
      let inputs := inputs subject declaration.projection native
      let selection : SelectedContent := {
        parts := #[(BindingEncoding.subject subject).compress,
            (BindingEncoding.contentScope declaration.projection).compress] ++
          inputs.map bindingInputPart ++ source.parts
        availability := {
          sourceIssues := declaration.sourceIssues ++ source.availability.sourceIssues
          semanticIssues := if native && !(inputs.any (·.name == sourceTag declaration.projection)) then
            #[issue DiagnosticCode.semanticContextUnavailable object
              "Selected native content lacks its requested semantic descriptor"] else #[] } }
      declarations := declarations.push selection
      associationIssues := associationIssues ++ declaration.sourceIssues
      observationIssues := observationIssues ++ source.availability.sourceIssues
      content := content.insert subject selection
    let selectedDocuments := model.documents.map (selectDocument documents)
    let sourceIssues := associationIssues ++
      if model.documents.isEmpty && declarations.isEmpty then
        #[issue DiagnosticCode.contentUnavailable subject "Selected subject has no associated source content"]
      else selectedDocuments.flatMap (·.availability.sourceIssues) ++ observationIssues
    content := content.insert subject {
      parts := if !boundModels.contains subject then #[] else
        #[(BindingEncoding.realizationKey model.key).compress,
        (BindingEncoding.context model.context).compress] ++
        (inputs subject .statement false).map bindingInputPart ++ selectedDocuments.flatMap (·.parts) ++
        declarations.map (fun declaration => SHA256.tagged "vbp.owned-declaration.v6" declaration.parts)
      availability := {
        sourceIssues, semanticIssues := declarations.flatMap (·.availability.semanticIssues) } }
  let models := content
  let endpoint (value : Endpoint) :=
    let selection := models[Subject.realization value.realization]?.getD {
      availability.sourceIssues := #[issue DiagnosticCode.missingRealization value.realization
        "Translation endpoint realization is not yet present"]
      unmaterialized := true }
    (value, selection)
  let endpointParts (values : Array (Endpoint × SelectedContent)) :=
    values.map fun (endpoint, selection) =>
      SHA256.tagged "vbp.endpoint.v6" (#[
        (BindingEncoding.realizationKey endpoint.realization).compress, endpoint.role.tag] ++ selection.parts)
  let claimsByRelation := r.claims.foldl (fun out claim =>
    out.insert claim.key.translation ((out[claim.key.translation]?.getD #[]).push claim))
    ({} : Std.HashMap TranslationKey (Array Claim))
  for relation in r.translations do
    let source := relation.source.map endpoint
    let target := relation.target.map endpoint
    let selections := (source ++ target).map (·.2)
    let availability := combineAvailability selections
    let unmaterialized := selections.any (·.unmaterialized)
    -- Keep the v6 identity of the former simple Lean name.
    let endpoints := #[(BindingEncoding.translationKey relation.key).compress,
      Vir.nameKey (.mkSimple relation.kind.wireName),
      SHA256.tagged "vbp.source-endpoints.v6" (endpointParts source),
      SHA256.tagged "vbp.target-endpoints.v6" (endpointParts target)]
    let claims := claimsByRelation[relation.key]?.getD #[]
    let insert (content : Std.HashMap Subject SelectedContent) (subject : Subject) (claims : Array Claim) :=
      content.insert subject {
        parts := endpoints ++ claims.map claimPart ++ (inputs subject .statement false).map bindingInputPart
        availability, unmaterialized }
    content := insert content (.translation relation.key) claims
    for claim in claims do
      content := insert content (.claim claim.key) #[claim]
  return content

/-- Add the content selected by an exact validation contract to its subject.
An owned witness already contributes its binding parts through the subject.
For a claim or relation, the independently selected witness contributes its
own source. Lean goal documents are provenance; the provider selects and checks
those separately, and its expected context binds the checked semantics. -/
private def Registry.selectRequirementContent (r : Registry)
    (content : Std.HashMap Subject SelectedContent) (documents : Std.HashMap DocumentKey SelectedContent)
    (inputs : Array BindingInput) (requirement : Requirement) : SelectedContent := Id.run do
  let key := requirement.key
  let selected := content[key.subject]?.getD {}
  let contractInputs := inputs.filter (·.requirement == some key)
  let parts := #[(BindingEncoding.requirement requirement).compress] ++ selected.parts ++
    contractInputs.map bindingInputPart
  let .proof goal witness := requirement.expected
    | return { parts, unmaterialized := selected.unmaterialized, availability := {
        sourceIssues := selected.availability.sourceIssues
        semanticIssues := if requirement.expected.isNativeDeclarationCheck then #[]
          else selected.availability.semanticIssues } }
  let witnessSelection : SelectedContent := match key.subject.realization? with
    | some owner =>
      let subject := Subject.declaration owner witness
      match content[subject]? with
      | some selection => { selection with parts := #[] }
      | none => { availability.sourceIssues := #[issue DiagnosticCode.unknownDeclaration subject
          "Declaration is not owned by the selected realization"] }
    | none => r.selectObject documents witness
  let witnessIssues := witnessSelection.availability.sourceIssues
  let witnessIssues := if witnessIssues.isEmpty then witnessIssues else
    witnessIssues.push (issue DiagnosticCode.witnessUnavailable witness "No current resolved witness source")
  let goalSources := (goal.documents.filter (·.context.system != some `lean)).map (selectDocument documents)
  let descriptors := contractInputs.filter (·.name == NativeLean.expectedContext)
  -- For a proof of an exact Lean declaration, the independent provider's
  -- descriptor covers that witness. Whole models and endpoints select the
  -- other declarations' semantic content as well.
  let subjectSemantics := match key.subject with
    | .declaration .. => #[]
    | _ => selected.availability.semanticIssues
  return {
    parts := parts ++ #[(BindingEncoding.objectKey witness).compress] ++
      goalSources.flatMap (·.parts) ++ witnessSelection.parts
    unmaterialized := selected.unmaterialized
    availability := {
      sourceIssues := selected.availability.sourceIssues ++ witnessIssues ++ goalSources.flatMap (·.availability.sourceIssues)
      semanticIssues := subjectSemantics ++ if descriptors.isEmpty then
        #[issue DiagnosticCode.semanticContextUnavailable key
          "Expected proposition/witness lacks current provider/build semantic inputs"] else #[] } }

/-- Prerequisite identities are in the requirement encoding. Their contents
and evidence do not become selections of this contract. -/
private def Registry.deriveBindings (r : Registry) : Registry := Id.run do
  let documents := r.documents.foldl (fun out document =>
    out.insert document.key {
      parts := #[fingerprint "vbp.document.v6" (BindingEncoding.document document)]
      availability.sourceIssues := if blank document.text then
        #[issue DiagnosticCode.contentUnavailable document.key "Selected canonical source is empty"] else #[] })
    ({} : Std.HashMap DocumentKey SelectedContent)
  let subjectInputs := r.bindingInputs.foldl (fun out input =>
    out.insert input.subject ((out[input.subject]?.getD #[]).push input))
    ({} : Std.HashMap Subject (Array BindingInput))
  let content := r.selectContent documents subjectInputs
  let mut bindings := {}
  let mut requirementAvailability := {}
  for requirement in r.requirements do
    let key := requirement.key
    let selected := r.selectRequirementContent content documents (subjectInputs[key.subject]?.getD #[]) requirement
    unless selected.unmaterialized do
      bindings := bindings.insert key ("vbp-binding-sha256-v6:" ++ SHA256.tagged "vbp.assessment.v6" selected.parts)
    requirementAvailability := requirementAvailability.insert key selected.availability.issues
  let contentAvailability := content.fold (fun out subject selected => out.insert subject selected.availability) {}
  return { r with bindings, contentAvailability, requirementAvailability }

/-- Exact bindings are derived once from this immutable admitted input. -/
def Registry.bindingFor (r : Registry) (key : RequirementKey) : Option ContentBinding :=
  r.bindings[key]?

/-- Exact selections, without widening a declaration to siblings. -/
private def Registry.subjectContentIssues (r : Registry) (subject : Subject) : Array Diagnostic :=
  if subject.translation?.isSome then #[] else
  match r.contentAvailability[subject]?, subject with
  | some selected, _ => selected.sourceIssues
  | none, .realization key => #[issue DiagnosticCode.unknownRealization key "Missing source realization"]
  | none, .declaration .. =>
      #[issue DiagnosticCode.unknownDeclaration subject "Declaration is not owned by the selected realization"]
  | none, _ => #[]

private def Registry.availabilityIssues (r : Registry) (subject : Subject)
    (includeSemantics : Bool := true) : Array Diagnostic :=
  match r.contentAvailability[subject]? with
  | some available => available.issues includeSemantics
  | none => match subject.translation? with
    | some key => #[issue DiagnosticCode.unknownTranslation key "Missing relation"]
    | none => r.subjectContentIssues subject

/-- Selection is resolved before suitability. No old matching approval is searched.
Distinct active selections are ordinary unresolved assessment data. -/
def Registry.selectedReview (r : Registry) (key : RequirementKey) : Except String (Option Name) :=
  match (r.reviewSelectionIndex[key]?.getD #[]).toList with
  | [] => .ok none
  | [selection] => .ok selection.judgment
  | _ => .error DiagnosticCode.conflictingReviewSelections

/-- Independent local suitability, before prerequisite traversal. -/
private def Registry.computeLocalResult (r : Registry) (key : RequirementKey) : Result := Id.run do
  let some req := r.requirement? key
    | return { status := .blocked, diagnostics := #[issue DiagnosticCode.unknownRequirement key "Missing requirement"] }
  let mut candidates := r.evidenceForRequirement key
  let mut reviewIssues := #[]
  if let .review .. := req.expected then
    match r.selectedReview key with
    | .error code =>
      reviewIssues := #[issue code key "Select one current judgment explicitly"]
    | .ok none =>
      reviewIssues := #[issue DiagnosticCode.noCurrentReview key "No current approval selected"]
    | .ok (some id) =>
      candidates := candidates.filter (·.id == id)
      if candidates.isEmpty then
        reviewIssues := #[issue DiagnosticCode.missingCurrentReview id "Selected judgment is unavailable"]
  let unavailable := r.requirementAvailability[key]?.getD #[]
  let some binding := r.bindingFor key
    | return { status := .blocked, diagnostics := canonical ((unavailable ++ reviewIssues).push
        (issue DiagnosticCode.missingBinding key "Requirement has no current content binding")) }
  if !unavailable.isEmpty then
    return { status := .blocked, diagnostics := canonical (unavailable ++ reviewIssues) }
  if !reviewIssues.isEmpty then return { status := .pending, diagnostics := reviewIssues }
  if candidates.any (fun evidence => (evidence.mismatch? req binding).isNone) then
    return { status := .complete, localComplete := true }
  -- An old or unrelated unavailable observation cannot block current work.
  let providerUnavailable := candidates.any fun evidence =>
    evidence.mismatch? req binding == some DiagnosticCode.validationUnavailable
  return {
    status := if providerUnavailable then .blocked else .pending
    diagnostics := candidates.filterMap fun evidence =>
      (evidence.mismatch? req binding).map fun code => issue code evidence.id
        s!"Evidence does not discharge requirement. {evidence.observation.explanation}" }

private def Registry.computeResults (r : Registry) : Std.HashMap RequirementKey Result := Id.run do
  let mut results : Std.HashMap RequirementKey Result := {}
  let prerequisites (key : RequirementKey) :=
    (r.requirement? key).map (·.prerequisites) |>.getD #[]
  -- Edges point to prerequisites, so SCC returns them before their dependents.
  let components := Lean.SCC.scc (r.requirements.map (·.key)).toList (fun key => (prerequisites key).toList)
  let localResult (key : RequirementKey) := r.localValues[key]?.getD { status := .blocked }
  for members in components do
    let component := canonical members.toArray
    let first := component[0]!
    let firstPrerequisites := prerequisites first
    let cyclic := component.size > 1 || firstPrerequisites.contains first
    let external :=
      if cyclic then
        let members := component.foldl (fun out key => out.insert key) ({} : Std.HashSet RequirementKey)
        canonical ((component.flatMap prerequisites).filter (fun key => !members.contains key))
      else firstPrerequisites
    let prerequisiteResults := external.map fun dependency =>
      results[dependency]?.getD { status := .blocked }
    if !cyclic && prerequisiteResults.all (·.complete) then
      results := results.insert first (localResult first)
      continue
    let unfinishedExternal := external.filter fun key =>
      !(results[key]?.getD { status := .blocked }).complete
    let blockedBy := canonical ((if cyclic then component else #[]) ++ unfinishedExternal)
    -- Share cycle reasons across members and deduplicate prerequisite reasons
    -- as they are collected. The ordered set uses the same order as `canonical`.
    let mut diagnostics : Std.TreeSet Diagnostic := {}
    for key in component do
      diagnostics := diagnostics.insertMany (localResult key).diagnostics
      if cyclic then
        diagnostics := diagnostics.insert (issue DiagnosticCode.requirementCycle key "Recursive validation requirement")
    for prerequisite in prerequisiteResults do
      diagnostics := diagnostics.insertMany prerequisite.diagnostics
    for key in component do
      let unfinished := issue DiagnosticCode.unfinishedPrerequisite key "A selected prerequisite requirement is unfinished"
      results := results.insert key { localResult key with
        status := .blocked, blockedBy, diagnostics := (diagnostics.insert unfinished).toArray }
  return results

/-- Cached local suitability and closure are derived from the same immutable
admitted snapshot; querying performs no graph traversal or provider operation. -/
def Registry.localResult (r : Registry) (key : RequirementKey) : Result :=
  r.localValues[key]?.getD {
    status := .blocked, diagnostics := #[issue DiagnosticCode.unknownRequirement key "Missing requirement"] }

def Registry.resultForRequirement (r : Registry) (key : RequirementKey) : Result :=
  r.resultValues[key]?.getD {
    status := .blocked, diagnostics := #[issue DiagnosticCode.unknownRequirement key "Missing requirement"] }

def Vocab.normalized (vocab : Vocab) : Vocab :=
  { origins := canonical vocab.origins, formats := canonical vocab.formats, roles := canonical vocab.roles }

def Vocab.issues (vocab : Vocab) : Array Diagnostic :=
  #[("origin", vocab.origins), ("format", vocab.formats), ("role", vocab.roles)].filterMap fun (kind, names) =>
    if names.any Name.isAnonymous then
      some (issue DiagnosticCode.unknownVocabulary kind "Vocabulary names must be nonempty")
    else none

def classificationIndex (entries : Array (RealizationBase × Array Name)) :
    Std.HashMap RealizationBase (Array Name) × Array Diagnostic := Id.run do
  let mut index := {}
  let mut diagnostics := #[]
  for (base, roles) in entries do
    let roles := canonical roles
    if !base.valid || roles.any Name.isAnonymous then
      diagnostics := diagnostics.push (issue DiagnosticCode.invalidRealization base
        "Complete role classifications require a valid realization base and role names")
    if (index[base]?).any (· != roles) then
      diagnostics := diagnostics.push (issue DiagnosticCode.semanticConflict base
        "Incompatible complete role classifications")
    index := index.insert base roles
  return (index, diagnostics)

/-- Validate the input and derive its structural bindings once. The pure
callback can only read those bindings; its evidence is validated together
with all existing evidence before any registry escapes. -/
def admitWithEvidence (input : Input)
    (collect : (RequirementKey → Option ContentBinding) →
      Except (Array Diagnostic) (Array (Contribution Evidence))) :
    Except (Array Diagnostic) Registry := do
  let (baseClassificationIndex, classificationIssues) := classificationIndex input.baseClassifications
  let vocab := input.vocab.normalized
  let vocabularyIssues := vocab.issues ++ classificationIssues
  unless vocabularyIssues.isEmpty do throw (canonical vocabularyIssues)
  let input := { input with vocab, baseClassifications :=
    baseClassificationIndex.toArray.qsort (fun a b => compare a.1 b.1 == .lt) }
  let nodes := values input.nodes
  let documents := values input.documents
  let objects := values input.objects
  let (realizations, realizationIssues) := normalizeRealizations input.realizations
  let effectiveVocab := (Vocab.mk (vocab.origins ++ realizations.map (·.key.origin))
    (vocab.formats ++ realizations.map (·.key.format) ++ documents.map (·.format))
    (vocab.roles ++ realizations.map (·.key.role))).normalized
  let translations := values input.translations
  let claims := values input.claims
  -- Prerequisites are a set. Use the same canonical order as the binding
  -- encoding while preserving the exact producer records for replay.
  let requirementRecords := input.requirements.map fun record =>
    { record with value.prerequisites := canonical record.value.prerequisites }
  let requirements := values requirementRecords
  let evidence := values input.evidence
  let reviewSelectionIndex := (values input.reviewSelections).foldl (fun out selection =>
    out.insert selection.requirement ((out[selection.requirement]?.getD #[]).push selection))
    ({} : Std.HashMap RequirementKey (Array ReviewSelection))
  let r : Registry := {
    input, effectiveVocab, baseClassificationIndex, reviewSelectionIndex, reviewSelectionValues := values input.reviewSelections, nodeValues := nodes, documentValues := documents, objectValues := objects
    realizationValues := realizations, translationValues := translations
    claimValues := claims, requirementValues := requirements
    semanticValues := values input.bindingInputs, evidenceValues := evidence
    nodeIndex := indexBy (·.label) nodes, documentIndex := indexBy (·.key) documents
    objectIndex := indexBy (·.key) objects, realizationIndex := indexBy (·.key) realizations
    translationIndex := indexBy (·.key) translations, claimIndex := indexBy (·.key) claims
    claimsByTranslationIndex := claims.foldl (fun out claim =>
      out.insert claim.key.translation ((out[claim.key.translation]?.getD #[]).push claim)) {}
    requirementIndex := indexBy (·.key) requirements, evidenceIndex := {} }
  let structureProducers := producerBuckets input.structuralProducers
  let evidenceProducers := producerBuckets (producerRecords "evidence" input.evidence) structureProducers
  let allProducers := evidenceProducers.fold (fun out id bucket => out.insert id bucket) structureProducers
  -- Capture owns dependency-selection gates, even if an authored contract
  -- with the same key happens to describe the identical check.
  let requirementIssues := familyIssues "requirement" (·.key) requirementRecords fun bucket =>
    bucket.any (! ·.provenance.generated) && bucket.any fun record =>
      record.provenance.generated && record.value.expected == .check dependencySelectionValidator
  let diagnostics := producerIssues allProducers ++
    familyIssues "node" (·.label) input.nodes ++ familyIssues "document" (·.key) input.documents ++
    familyIssues "object" (·.key) input.objects ++ realizationIssues ++
    familyIssues "translation" (·.key) input.translations ++ familyIssues "claim" (·.key) input.claims ++
    requirementIssues ++ r.evidenceIssues input.evidence evidence ++
    familyIssues "binding input" (fun value => (value.subject, value.name, value.requirement)) input.bindingInputs ++
    r.referenceIssues
  unless diagnostics.isEmpty do throw (canonical diagnostics)
  let subjects := r.realizations.flatMap (fun value => #[Subject.realization value.key] ++
      value.declarations.map (fun decl => .declaration value.key decl.object)) ++
    r.translations.map (fun value => .translation value.key) ++ r.claims.map (fun value => .claim value.key)
  let requiredIndex := subjects.foldl (fun out subject => out.insert subject (r.computeRequiredFor subject))
    ({} : Std.HashMap Subject (Array RequirementKey))
  let r := { r with requiredIndex }
  let r := r.deriveBindings
  let additional ← collect r.bindingFor
  let (input, evidence) ← if additional.isEmpty then pure (input, evidence) else do
    let input := { input with evidence := input.evidence ++ additional }
    let evidence := values input.evidence
    let buckets := producerBuckets (producerRecords "evidence" input.evidence) structureProducers
    let diagnostics := producerIssues buckets ++ r.evidenceIssues input.evidence evidence
    unless diagnostics.isEmpty do throw (canonical diagnostics)
    pure (input, evidence)
  let evidenceIndex := evidence.foldl (fun out item =>
    out.insert item.requirement ((out[item.requirement]?.getD #[]).push item))
    ({} : Std.HashMap RequirementKey (Array Evidence))
  let r := { r with input, evidenceValues := evidence, evidenceIndex }
  let localValues := r.requirements.foldl (fun out req => out.insert req.key (r.computeLocalResult req.key))
    ({} : Std.HashMap RequirementKey Result)
  let r := { r with localValues }
  return { r with resultValues := r.computeResults }

/-- Admit a complete supplied batch. No partial registry escapes validation. -/
def admit (input : Input) : Except (Array Diagnostic) Registry :=
  admitWithEvidence input (fun _ => pure #[])

/-- Assess a subject with precomputed semantic target results. Use
`Registry.resultFor` to derive those results for a formalization. -/
def Registry.assessSubject (r : Registry) (subject : Subject)
    (targets : Array Result) : Result := Id.run do
  if !r.hasSubject subject then
    return { status := .blocked, diagnostics := #[issue DiagnosticCode.unknownSubject subject "Missing subject"] }
  let keys := canonical (r.requiredFor subject)
  let results := keys.map (r.resultForRequirement ·) ++ targets
  let blockedBy := canonical (results.flatMap (·.blockedBy))
  let unavailable := if subject.translation?.isSome then r.availabilityIssues subject (includeSemantics := false)
    else r.subjectContentIssues subject
  if !unavailable.isEmpty then
    return { status := .blocked, blockedBy, diagnostics := canonical (unavailable ++ results.flatMap (·.diagnostics)) }
  -- A missing contract changes the aggregate status, but existing contracts
  -- still report their own validation failures.
  let diagnostics := canonical (results.flatMap (·.diagnostics))
  let unassessed : Result := { status := .unassessed, blockedBy, diagnostics }
  -- Every required declaration needs its own explicit validation contract.
  if let .realization key := subject then
    if (r.realization? key).any (·.declarations.any (·.required.isEmpty)) then
      return unassessed
  if let .translation key := subject then
    let relation := (r.translation? key).get!
    match relation.kind with
    | .proves =>
      let supported := keys.any fun key =>
        (r.requirement? key).any fun req => match req.expected with
          | .proves witness => req.key.subject == subject && r.ownTypeEndpoints relation witness
          | .review criterion _ => criterion == mathematicalProofCriterion &&
              (req.key.subject == subject || req.key.subject.translation? == some relation.key)
          | _ => false
      unless supported do
        return { unassessed with diagnostics := canonical (diagnostics.push (issue
          DiagnosticCode.missingMathematicalSupport key "A proves contract requires exact formal or mathematical review support")) }
    | .formalization =>
      if targets.any (·.status == .blocked) then
        return { status := .blocked, blockedBy, diagnostics }
    | .correspondence | .informalization =>
      if (r.claimsForTranslation key).isEmpty then return unassessed
    -- Native support establishes the P/S connection, not additional authored
    -- claims. Every attached claim needs its own assessment contract.
    if (r.claimsForTranslation key).any (·.required.isEmpty) then
      return unassessed
  if results.isEmpty then return unassessed
  return {
    status := if results.all (·.complete) then .complete
      else if results.any (·.status == .blocked) then .blocked else .pending
    localComplete := results.all (·.localComplete)
    blockedBy
    diagnostics }

/-- Public subject assessment, including semantic target gates for a formalization.
An explicit correspondence contract is required for mathematical correspondence.
Context endpoints contribute content to bindings. Only semantic target
assessments gate formal target coverage. -/
def Registry.resultFor (r : Registry) (subject : Subject) : Result :=
  let targets := match subject with
    | .translation key =>
      if let some relation := r.translation? key then
        if relation.kind == .formalization then
          (relation.target.filter fun endpoint =>
            endpoint.role == .semantic && r.realizationIndex.contains endpoint.realization).map fun endpoint =>
            let result := r.assessSubject (.realization endpoint.realization) #[]
            if result.status == .unassessed then
              { result with status := .blocked, diagnostics := canonical (result.diagnostics.push
                (issue DiagnosticCode.unassessedTarget endpoint.realization "Formalization target has no assessed contract")) }
            else result
        else #[]
      else #[]
    | _ => #[]
  r.assessSubject subject targets

private def isMissingDiagnosticCode (code : String) : Bool :=
  code == DiagnosticCode.missingDeclaration ||
  code == DiagnosticCode.missingRealization ||
  code == DiagnosticCode.unknownRealization ||
  code == DiagnosticCode.unknownDeclaration ||
  code == DiagnosticCode.unknownSubject

private def Registry.isReviewRequirement (r : Registry) (key : RequirementKey) : Bool :=
  (r.requirement? key).any fun req =>
    match req.expected with
    | .review .. => true
    | _ => false

/-- Whether a translation is eligible to establish cross-realization
correspondence (excluding native `proves` relations and unreviewed/coverage-only
`formalization` or `informalization` links without a correspondence contract). -/
def Registry.isCorrespondenceEligible (r : Registry) (relation : Translation) : Bool :=
  attestsCorrespondence relation.kind (r.hasCorrespondenceContract relation)

private def hasDistinctCompletePeer (byNode : Std.HashMap Name (Nat × Option RealizationKey))
    (key : RealizationKey) : Bool :=
  match byNode[key.node]? with
  | some (n, single?) => n >= 2 || single?.any (· != key)
  | none => false

/-- Realizations tied by at least one complete correspondence-eligible translation
(never `proves` or a coverage-only `formalization`/`informalization`) to a complete
semantic peer on the **opposite side** of the same node. Memoizes realization
assessments across the batch so total cost is `O(endpoint visits + distinct
subject assessments)` rather than re-assessing shared endpoints per incident
translation. -/
def Registry.linkedRealizations (r : Registry) : Std.HashSet RealizationKey := Id.run do
  let mut linked : Std.HashSet RealizationKey := {}
  let mut realizationResults : Std.HashMap RealizationKey Result := {}
  for relation in r.translations do
    if !r.isCorrespondenceEligible relation then
      continue
    let mut targets : Array Result := #[]
    let mut allTargetsComplete := true
    if relation.kind == .formalization then
      for endpoint in relation.target do
        if endpoint.role == .semantic && r.realizationIndex.contains endpoint.realization then
          let base ← match realizationResults[endpoint.realization]? with
            | some cached => pure cached
            | none => do
              let computed := r.assessSubject (.realization endpoint.realization) #[]
              realizationResults := realizationResults.insert endpoint.realization computed
              pure computed
          if !base.complete then
            allTargetsComplete := false
            break
          targets := targets.push { status := .complete, localComplete := true }
    if !allTargetsComplete then
      continue
    if !(r.assessSubject (.translation relation.key) targets).complete then
      continue
    let mut completeSources : Std.HashMap Name (Nat × Option RealizationKey) := {}
    let mut completeTargets : Std.HashMap Name (Nat × Option RealizationKey) := {}
    for endpoint in relation.source do
      if endpoint.role == .semantic then
        let res ← match realizationResults[endpoint.realization]? with
          | some cached => pure cached
          | none => do
            let computed := r.assessSubject (.realization endpoint.realization) #[]
            realizationResults := realizationResults.insert endpoint.realization computed
            pure computed
        if res.complete then
          let node := endpoint.realization.node
          completeSources := match completeSources[node]? with
            | none => completeSources.insert node (1, some endpoint.realization)
            | some (1, some first) =>
              if first == endpoint.realization then completeSources
              else completeSources.insert node (2, none)
            | some _ => completeSources
    for endpoint in relation.target do
      if endpoint.role == .semantic then
        let res ← match realizationResults[endpoint.realization]? with
          | some cached => pure cached
          | none => do
            let computed := r.assessSubject (.realization endpoint.realization) #[]
            realizationResults := realizationResults.insert endpoint.realization computed
            pure computed
        if res.complete then
          let node := endpoint.realization.node
          completeTargets := match completeTargets[node]? with
            | none => completeTargets.insert node (1, some endpoint.realization)
            | some (1, some first) =>
              if first == endpoint.realization then completeTargets
              else completeTargets.insert node (2, none)
            | some _ => completeTargets
    for endpoint in relation.source do
      if endpoint.role == .semantic && hasDistinctCompletePeer completeTargets endpoint.realization then
        linked := linked.insert endpoint.realization
    for endpoint in relation.target do
      if endpoint.role == .semantic && hasDistinctCompletePeer completeSources endpoint.realization then
        linked := linked.insert endpoint.realization
  return linked

/-- Whether `key` is tied to a complete semantic peer on the opposite side of the
same node by a complete correspondence-eligible translation. -/
def Registry.isLinkedRealization (r : Registry) (key : RealizationKey) : Bool :=
  r.translations.any fun relation =>
    r.isCorrespondenceEligible relation &&
    (r.resultFor (.translation relation.key)).complete &&
    let oppositeComplete (sameSide otherSide : Array Endpoint) : Bool :=
      sameSide.any (fun ep => ep.role == .semantic && ep.realization == key) &&
      otherSide.any fun peer =>
        peer.role == .semantic &&
        peer.realization.node == key.node &&
        peer.realization != key &&
        (r.resultFor (.realization peer.realization)).complete
    oppositeComplete relation.source relation.target ||
      oppositeComplete relation.target relation.source

/-- Pure derived standing for a subject using a precomputed `linked` predicate.
Never stored in content bindings. Precedence (highest → lowest):
1. `missing`  2. `stub`  3. `unfinished` (current applicable negative finding,
rejected review, or requirement cycle)  4. `unassessed` (unavailable, absent,
stale-only, or partial non-review evidence, or unavailable review inputs)
5. `reviewOutOfDate`  6. `awaitingReview`  7. `waiting` (when no local contract
is missing)  8. `linked` (zero own requirements + complete correspondence to an
opposite-side checked peer on the same node)  9. `unassessed` (unchecked or
missing local contract)  10. `complete`. -/
def Registry.standingForWith (r : Registry) (isLinked : RealizationKey → Bool) (subject : Subject) : Standing := Id.run do
  -- 1. Missing subject, endpoint, or provider-confirmed missing declaration.
  if !r.hasSubject subject then return .missing
  let relation? : Option Translation := subject.translation?.bind r.translation?
  if let some relation := relation? then
    if (relation.source ++ relation.target).any (fun ep => !r.realizationIndex.contains ep.realization) then
      return .missing
  let hasMissingObject : Bool := match subject with
    | .declaration _ obj => (r.objectIndex[obj]?).any (·.resolution == .missing)
    | .realization key => (r.realization? key).any fun model =>
        model.declarations.any fun decl => (r.objectIndex[decl.object]?).any (·.resolution == .missing)
    | _ => false
  if hasMissingObject then return .missing
  let unavailable := if subject.translation?.isSome then r.availabilityIssues subject (includeSemantics := false)
    else r.subjectContentIssues subject
  let keys := canonical (r.requiredFor subject)
  if unavailable.any (fun d => isMissingDiagnosticCode d.code) ||
      keys.any (fun key => (r.localResult key).diagnostics.any (fun d => isMissingDiagnosticCode d.code)) then
    return .missing
  -- 2. Planning stub (or translation/claim touching any stub endpoint).
  match subject with
  | .realization key | .declaration key _ =>
    if (r.realization? key).any (·.isPlanned) then return .stub
  | .translation _ | .claim _ =>
    if let some relation := relation? then
      if (relation.source ++ relation.target).any (fun ep => (r.realization? ep.realization).any (·.isPlanned)) then
        return .stub
  -- Inspect own requirements for Priorities 3–6.
  let mut hasUnfinished := false
  let mut hasUnavailable := !unavailable.isEmpty
  let mut hasStaleReview := false
  let mut hasAwaitingReview := false
  for key in keys do
    let loc := r.localResult key
    let res := r.resultForRequirement key
    let isReview := r.isReviewRequirement key
    if res.blockedBy.contains key then
      hasUnfinished := true
    else if !loc.complete then
      let reqUnavailable :=
        !(r.requirementAvailability[key]?.getD #[]).isEmpty || (r.bindingFor key).isNone
      if isReview then
        if reqUnavailable then
          hasUnavailable := true
        else
          let selectedNegative := match r.requirement? key, r.bindingFor key, r.selectedReview key with
            | some req, some binding, .ok (some id) =>
              (r.evidenceForRequirement key).any fun ev =>
                ev.id == id && ev.isApplicableNegative req binding
            | _, _, _ => false
          if selectedNegative || loc.diagnostics.any (·.code == DiagnosticCode.reviewNotAccepted) then
            hasUnfinished := true
          else if loc.diagnostics.any (·.code == DiagnosticCode.validationUnavailable) then
            hasUnavailable := true
          else if loc.diagnostics.any (·.code == DiagnosticCode.staleContent) then
            hasStaleReview := true
          else
            hasAwaitingReview := true
      else
        let hasApplicableFailure := match r.requirement? key, r.bindingFor key with
          | some req, some binding =>
            !reqUnavailable &&
              (r.evidenceForRequirement key).any (·.isApplicableNegative req binding)
          | _, _ => false
        if hasApplicableFailure then
          hasUnfinished := true
        else
          hasUnavailable := true
  -- 3. Active failure (applicable negative finding, rejected review, or cycle).
  if hasUnfinished then return .unfinished
  -- 4. Unavailable, absent, stale-only, or partial non-review evidence, or unavailable review inputs.
  if hasUnavailable then return .unassessed
  -- 5. Stale review.
  if hasStaleReview then return .reviewOutOfDate
  -- 6. Awaiting review.
  if hasAwaitingReview then return .awaitingReview
  let result := r.resultFor subject
  -- 10. Complete (checked before waiting/unassessed so completed relations never demote).
  if result.complete then return .complete
  -- Structural local contract gaps must report unassessed rather than waiting.
  let hasMissingLocalContract : Bool := match subject with
    | .realization key => (r.realization? key).any (·.declarations.any (·.required.isEmpty))
    | .translation key =>
      if let some relation := r.translation? key then
        let claims := r.claimsForTranslation key
        let uncontractedClaim := claims.any (·.required.isEmpty)
        let unsupportedGeneric := match relation.kind with
          | .correspondence | .informalization => claims.isEmpty
          | .proves | .formalization => false
        uncontractedClaim || unsupportedGeneric || result.status == .unassessed
      else false
    | .claim key => (r.claim? key).any (·.required.isEmpty)
    | .declaration _ _ => keys.isEmpty
  -- 7. Waiting on upstream prerequisites or incomplete formalization semantic targets.
  let hasOpenFormalizationTarget := match subject with
    | .translation key =>
      (r.translation? key).any fun rel =>
        rel.kind == .formalization &&
        rel.target.any fun ep =>
          ep.role == .semantic && !(r.resultFor (.realization ep.realization)).complete
    | _ => false
  if !hasMissingLocalContract && (!result.blockedBy.isEmpty || hasOpenFormalizationTarget) then
    return .waiting
  -- 8. Linked (zero own requirements + complete correspondence to opposite-side checked peer).
  if let .realization key := subject then
    if result.status == .unassessed && keys.isEmpty && isLinked key then
      return .linked
  -- 9. Unchecked / unassessed.
  return .unassessed

/-- Pure derived standing for a subject in the admitted registry. -/
def Registry.standingFor (r : Registry) (subject : Subject) : Standing :=
  r.standingForWith r.isLinkedRealization subject

/-- Select by identity and validation name, never by which alternative is complete.
Selectors can restrict the origin, format, role, or compilation namespace. -/
structure Selection where
  node : Name
  context : Option Context := none
  origin : Option Name := none
  format : Option Name := none
  role : Option Name := none
  requirement : Name
  deriving Repr, Inhabited

def Registry.selectRequirement (r : Registry) (selection : Selection) : Except Diagnostic RequirementKey :=
  let candidates := r.requirements.filter fun req =>
    match req.key.subject.realization? with
    | none => false
    | some key => key.node == selection.node &&
        selection.origin.all (· == key.origin) && selection.format.all (· == key.format) &&
        selection.context.all (fun context => (r.realization? key).any (·.context == context)) &&
        req.key.name == selection.requirement &&
        selection.role.all (· == key.role)
  match candidates.toList with
  | [req] => .ok req.key
  | [] => .error (issue DiagnosticCode.missingPrerequisite selection.node "No matching selected requirement")
  | _ => .error (issue DiagnosticCode.ambiguousPrerequisite selection.node "Select one realization and requirement")

/-- Inventory does not depend on rendered graph nodes or external task status. -/
def Registry.unfinished (r : Registry) : Array Translation :=
  r.translations.filter (fun t => !(r.resultFor (.translation t.key)).complete)

def Registry.actionable (r : Registry) : Array Translation :=
  r.translations.filter (fun t => (r.resultFor (.translation t.key)).actionable)

end Informal.Translations
