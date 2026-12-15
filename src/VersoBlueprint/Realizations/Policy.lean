/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Translations

namespace Informal.Realizations
open Lean Data Translations Validation

inductive ObligationSlot where
  | statement
  | proof
  | proofCoverage
  deriving Ord, Repr, Inhabited, BEq, ReflBEq, LawfulBEq, Hashable, DecidableEq, ToJson, FromJson

local instance : Ord (Name × Name) := ⟨fun a b => (compare a.1 b.1).then (compare a.2 b.2)⟩

structure TranslationPolicy where
  kind : PolicyKind
  sourceOrigin : Name
  sourceFormat : Name
  targetOrigin : Name
  targetFormat : Name
  nodeKinds : Array NodeKind := #[.theorem, .lemma, .proposition, .corollary, .definition]
  includeProof : Bool := false
  requireReview : Option (Name × Name) := none
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

private def optionalField [FromJson α] (j : Json) (field : String) (fallback : α) : Except String α :=
  if (j.getObjVal? field).isOk then j.getObjValAs? α field else pure fallback

instance : FromJson TranslationPolicy where
  fromJson? j := do
    let fields ← j.getObj?
    let allowed := #["kind", "sourceOrigin", "sourceFormat", "targetOrigin", "targetFormat",
      "nodeKinds", "includeProof", "requireReview"]
    for (field, _) in fields.toArray do
      unless allowed.contains field do throw s!"Unknown translation policy field '{field}'"
    let policy : TranslationPolicy := {
      kind := ← j.getObjValAs? PolicyKind "kind"
      sourceOrigin := ← j.getObjValAs? Name "sourceOrigin"
      sourceFormat := ← j.getObjValAs? Name "sourceFormat"
      targetOrigin := ← j.getObjValAs? Name "targetOrigin"
      targetFormat := ← j.getObjValAs? Name "targetFormat" }
    return { policy with
      nodeKinds := ← optionalField j "nodeKinds" policy.nodeKinds
      includeProof := ← optionalField j "includeProof" policy.includeProof
      requireReview := ← optionalField j "requireReview" policy.requireReview }

namespace Policies

private def issue [ToJson α] (code : String) (key : α) (message : String)
    (provenance : Array Provenance := #[]) : Diagnostic :=
  { code, subject := (toJson key).compress, message, provenance }

private def formats : PolicyKind → Name × Name
  | .formalization => (`verso, `lean)
  | .informalization => (`lean, `verso)

private def validate (policy : TranslationPolicy) : Except Diagnostic TranslationPolicy := do
  let fail := issue DiagnosticCode.invalidTranslationPolicy policy
  if #[policy.sourceOrigin, policy.sourceFormat, policy.targetOrigin, policy.targetFormat].any Name.isAnonymous then
    throw (fail "Policy origins and formats must be nonempty")
  if policy.sourceOrigin == policy.targetOrigin && policy.sourceFormat == policy.targetFormat then
    throw (fail "A translation policy cannot pair a base with itself")
  let expected := formats policy.kind
  unless (policy.sourceFormat, policy.targetFormat) == expected do
    throw (fail s!"Unsupported policy direction; this kind requires {expected.1} → {expected.2}")
  if policy.requireReview.any (fun (criterion, reviewer) => criterion.isAnonymous || reviewer.isAnonymous) then
    throw (fail "Policy review criterion and reviewer must be nonempty")
  return { policy with nodeKinds := canonical policy.nodeKinds }

def parseOption (config : Option String) : Except Diagnostic (Option (Array TranslationPolicy)) :=
  config.mapM fun json =>
    ((Json.parse json).bind fromJson?).mapError fun message =>
      issue DiagnosticCode.invalidTranslationPolicy "verso.blueprint.policies" message

/-- Resolve option authority and imported declarations together. The returned
project, if any, identifies the effective fallback for the warning. -/
def effective (option : Option (Array TranslationPolicy)) (imported : Array TranslationPolicy)
    (projects : Array Name) : Except Diagnostic (Array TranslationPolicy × Option Name) := do
  let explicit ← (imported ++ option.getD #[]).mapM validate
  if option.isSome || !explicit.isEmpty then return (canonical explicit, none)
  match canonical (projects.filter (! ·.isAnonymous)) with
  | #[] => return (#[], none)
  | #[project] => return (#[{
      kind := .formalization, sourceOrigin := project, sourceFormat := `verso
      targetOrigin := project, targetFormat := `lean }], some project)
  | projects => throw (issue DiagnosticCode.invalidTranslationPolicy projects
      "Multiple configured projects require an explicit translation policy")

-- The structural key uses hex/decimal components separated by slashes.
-- Underscores preserve those boundaries inside one public Lean name atom.
private def atom (key : Name) : String := "k" ++ (Vir.nameKey key).replace "/" "_"

private def namespaced (namespaceName : Name) (fields : Array Name) : Name :=
  fields.foldl (fun name field => .str name (atom field)) namespaceName

private def translationKind : PolicyKind → TranslationKind
  | .formalization => .formalization
  | .informalization => .informalization

structure Obligation where
  kind : PolicyKind
  source : RealizationKey
  target : RealizationBase
  slot : ObligationSlot
  deriving Ord, Repr, Inhabited, BEq, Hashable, DecidableEq

/-- Each typed field occupies one injective name atom. Endpoint expansion does
not participate in the identity. -/
def Obligation.key (obligation : Obligation) : TranslationKey :=
  let source := obligation.source
  let target := obligation.target
  let slot := match obligation.slot with
    | .statement => `statement
    | .proof => `proof
    | .proofCoverage => `proofCoverage
  ⟨target.origin, namespaced policyObligationNamespace
    #[.mkSimple (translationKind obligation.kind).wireName, source.node, source.origin, source.format, source.role,
      target.node, target.origin, target.format, slot]⟩

def reviewKey (owner : TranslationKey) (criterion reviewer : Name) : RequirementKey :=
  ⟨.translation owner, namespaced policyReviewNamespace #[criterion, reviewer]⟩

/-- Semantic endpoints shared by policy matching and the saved frontier. -/
def semanticKeys (endpoints : Array Endpoint) : Array RealizationKey :=
  endpoints.filterMap fun endpoint =>
    if endpoint.role == .semantic then some endpoint.realization else none

/-- Identify the policy slot a relation could implement. Matching a slot
does not establish that the project selected a policy for this relation. -/
def matchingObligation? (relationKind : TranslationKind) (sources targets : Array RealizationKey) :
    Option Obligation := do
  let kind ← match relationKind with
    | .formalization => some PolicyKind.formalization
    | .informalization => some PolicyKind.informalization
    | _ => none
  let #[source] := sources | none
  let target ← targets[0]?
  guard (source.node == target.node && (source.format, target.format) == formats kind)
  guard (targets.all (·.base == target.base))
  let roles := canonical (targets.map (·.role))
  let slot ← if source.role == `statement && roles.contains `statement &&
      roles.all (fun role => role == `statement || role == `implementation) then some .statement
    else if roles == #[`proof] then
      if source.role == `proof then some .proof
      else if kind == .formalization && source.role == `statement then some .proofCoverage
      else none
    else none
  return { kind, source, target := target.base, slot }

private def overrideOf (relation : Translation) : Option Obligation :=
  matchingObligation? relation.kind (semanticKeys relation.source) (semanticKeys relation.target)

structure DestinationRoleFlags where
  statement : Bool := false
  proof : Bool := false
  implementation : Bool := false
  deriving Inhabited

private def DestinationRoleFlags.add (flags : DestinationRoleFlags) (role : Name) : DestinationRoleFlags :=
  if role == `statement then { flags with statement := true }
  else if role == `proof then { flags with proof := true }
  else if role == `implementation then { flags with implementation := true }
  else flags

structure DestinationRoles where
  private byBase : Std.HashMap RealizationBase DestinationRoleFlags := {}
  private predictedByNode : Std.HashMap Name DestinationRoleFlags := {}
  deriving Inhabited

def DestinationRoles.get (index : DestinationRoles) (base : RealizationBase) : DestinationRoleFlags :=
  index.byBase[base]?.getD (index.predictedByNode[base.node]?.getD {})

/-- Full classifications replace predictions. Partial observations extend the
predicted roles, and materialized Lean roles count even at a classified base. -/
def destinationRoles (classified : Array (RealizationBase × Array Name))
    (observed : Std.HashMap RealizationBase (Array Name)) (nodes : Array Realizations.Node)
    (models : Array Realization) : DestinationRoles := Id.run do
  let predictedByNode := Std.HashMap.ofArray (nodes.map fun node =>
    (node.label, { statement := true, proof := node.kind.isTheoremLike : DestinationRoleFlags }))
  let full := Std.HashMap.ofArray (classified.map fun (base, roles) =>
    (base, roles.foldl DestinationRoleFlags.add {}))
  let predicted (base : RealizationBase) := predictedByNode[base.node]?.getD {}
  let mut byBase := full
  for (base, roles) in observed.toArray do
    unless full.contains base do
      byBase := byBase.insert base (roles.foldl DestinationRoleFlags.add (predicted base))
  for model in models do
    if !model.isPlanned && model.context.system == some `lean then
      let base := model.key.base
      byBase := byBase.insert base ((byBase[base]?.getD (predicted base)).add model.key.role)
  return { byBase, predictedByNode }

private structure ObligationData where
  targets : Array Endpoint
  reviews : Array (Name × Name) := #[]
  deriving Inhabited

private def obligations (input : Input) (policies : Array TranslationPolicy)
    (destinationRoles : DestinationRoles) (models : Array Realization) :
    Std.HashMap Obligation ObligationData := Id.run do
  let nodes := Std.HashMap.ofArray (input.nodes.map fun record => (record.value.label, record.value))
  let documents := Std.HashMap.ofArray (input.documents.map fun record => (record.value.key, record.value))
  let objects := Std.HashMap.ofArray (input.objects.map fun record => (record.value.key, record.value))
  if policies.isEmpty then return {}
  let proseSources := models.foldl (init := ({} : Std.HashSet RealizationKey)) fun keys model =>
    if proseDeliveryReady model (documents[·]?) (objects[·]?) then keys.insert model.key else keys
  let leanSources := models.foldl (init := ({} : Std.HashSet RealizationKey)) fun keys model =>
    if model.context.system == some `lean && hasAvailableContent model (documents[·]?) (objects[·]?) then keys.insert model.key else keys
  let bySource := policies.foldl (init := ({} : Std.HashMap (Name × Name) (Array TranslationPolicy)))
    fun out policy => out.alter (policy.sourceOrigin, policy.sourceFormat) fun found =>
      some ((found.getD #[]).push policy)
  let add (out : Std.HashMap Obligation ObligationData) (kind : PolicyKind) (source : RealizationKey)
      (target : RealizationBase) (slot : ObligationSlot) (roles : Array Name)
      (review : Option (Name × Name)) :=
    out.alter ⟨kind, source, target, slot⟩ fun found =>
      let targets : Array Endpoint := roles.map fun role => ⟨target.keyFor role, .semantic⟩
      some { targets, reviews := (found.map (·.reviews)).getD #[] ++ review.toArray }
  let mut out := {}
  for model in models do
    let source := model.key
    let some node := nodes[source.node]? | continue
    for policy in bySource[(source.origin, source.format)]?.getD #[] do
      unless policy.nodeKinds.contains node.kind do continue
      if node.policyOptOuts.any (fun opt => opt.kind == policy.kind &&
          opt.targetOrigin.all (· == policy.targetOrigin) && opt.targetFormat.all (· == policy.targetFormat)) then
        continue
      let target : RealizationBase := ⟨source.node, policy.targetOrigin, policy.targetFormat⟩
      match policy.kind with
      | .formalization =>
        unless proseSources.contains source do continue
        let roles := destinationRoles.get target
        if source.role == `statement && roles.statement then
          let semantic := if roles.implementation then #[`statement, `implementation] else #[`statement]
          out := add out policy.kind source target .statement semantic policy.requireReview
        if roles.proof then
          if source.role == `proof then
            out := add out policy.kind source target .proof #[`proof] policy.requireReview
          else if source.role == `statement && !proseSources.contains (source.base.keyFor `proof) then
            out := add out policy.kind source target .proofCoverage #[`proof] none
      | .informalization =>
        unless leanSources.contains source do continue
        if source.role == `statement then
          out := add out policy.kind source target .statement #[`statement] policy.requireReview
        else if source.role == `proof && policy.includeProof then
          out := add out policy.kind source target .proof #[`proof] policy.requireReview
  return out

private def generated (id : Json) (value : α) : Contribution α :=
  { provenance := {
      id := .mkSimple id.compress, moduleName := `VersoBlueprint.Realizations.Policy
      source := "Blueprint translation policy", generated := true }, value }

structure Expanded where
  input : Input
  diagnostics : Array Diagnostic
  owners : Std.HashMap TranslationKey Obligation := {}
  destinationRoles : DestinationRoles := {}

private def quarantine (input : Input) (live : Std.HashSet TranslationKey)
    (coverageOnly : Std.HashSet TranslationKey) (reviews : Std.HashSet RequirementKey) : Expanded := Id.run do
  let relationCode (key : TranslationKey) : Option String :=
    if policyObligationNamespace.isPrefixOf key.name && !live.contains key then
      some DiagnosticCode.retiredObligation else none
  let subjectCode (subject : Subject) : Option String := do
    let key ← subject.translation?
    relationCode key <|> (if coverageOnly.contains key && (subject matches .claim _) then
      some DiagnosticCode.proofCoverageCorrespondenceDisallowed else none)
  let isCoverageReview (key : RequirementKey) : Bool :=
    match key.subject with
    | .translation owner => coverageOnly.contains owner
    | _ => false
  let disallowed := input.requirements.foldl (init := ({} : Std.HashSet RequirementKey)) fun out record =>
    if !record.provenance.generated && (record.value.expected matches .review ..) &&
        isCoverageReview record.value.key then
      out.insert record.value.key else out
  let requirementCode (key : RequirementKey) : Option String :=
    subjectCode key.subject <|> (if disallowed.contains key then some DiagnosticCode.proofCoverageCorrespondenceDisallowed
      else if policyReviewNamespace.isPrefixOf key.name && !reviews.contains key then some DiagnosticCode.retiredObligation
      else none)
  let diagnostic {α : Type} [ToJson α] (key : α) (code : String) (source : Provenance) : Diagnostic :=
    issue code key "Policy quarantined an inactive correspondence record" #[source]
  let mut out := { input with
    requirements := #[], claims := #[], evidence := #[], reviewSelections := #[]
    bindingInputs := #[], realizations := #[], translations := #[] }
  let mut diagnostics := #[]
  let mut blockers := input.retiredBlockers
  let strip (holder : Subject) (requirement : Option Name) (keys : Array RequirementKey)
      (blocked : Array RetiredBlocker) : Array RequirementKey × Array RetiredBlocker :=
    keys.foldl (init := (#[], blocked)) fun (kept, blocked) key =>
      match requirementCode key with
      | none => (kept.push key, blocked)
      | some code => (kept, blocked.push ⟨holder, key, code, requirement⟩)
  for record in input.requirements do
    let key := record.value.key
    if let some code := requirementCode key then
      diagnostics := diagnostics.push (diagnostic key code record.provenance)
      continue
    let (prerequisites, blocked) := strip key.subject (some key.name) record.value.prerequisites blockers
    blockers := blocked
    out := { out with requirements := out.requirements.push { record with value.prerequisites := prerequisites } }
  for record in input.claims do
    if let some code := subjectCode (.claim record.value.key) then
      diagnostics := diagnostics.push (diagnostic record.value.key code record.provenance)
    else
      let (required, blocked) := strip (.claim record.value.key) none record.value.required blockers
      blockers := blocked
      out := { out with claims := out.claims.push { record with value.required := required } }
  for record in input.translations do
    let (required, blocked) := strip (.translation record.value.key) none record.value.required blockers
    blockers := blocked
    out := { out with translations := out.translations.push { record with value.required := required } }
  for record in input.realizations do
    let model := record.value
    let (required, blocked) := strip (.realization model.key) none model.required blockers
    blockers := blocked
    let mut declarations := #[]
    for decl in model.declarations do
      let (required, blocked) := strip (.declaration model.key decl.object) none decl.required blockers
      blockers := blocked
      declarations := declarations.push { decl with required }
    let body := if model.isPlanned then RealizationBody.planned else .materialized declarations model.documents
    out := { out with realizations := out.realizations.push { record with value := { model with required, body } } }
  for record in input.evidence do
    let reason := requirementCode record.value.requirement <|>
      (if (record.value.observation matches .review _) && isCoverageReview record.value.requirement then
        some DiagnosticCode.proofCoverageCorrespondenceDisallowed else none)
    if let some code := reason then
      diagnostics := diagnostics.push (diagnostic record.value.requirement code record.provenance)
    else out := { out with evidence := out.evidence.push record }
  for record in input.reviewSelections do
    let reason := requirementCode record.value.requirement <|>
      (if isCoverageReview record.value.requirement then some DiagnosticCode.proofCoverageCorrespondenceDisallowed else none)
    if let some code := reason then
      diagnostics := diagnostics.push (diagnostic record.value.requirement code record.provenance)
    else out := { out with reviewSelections := out.reviewSelections.push record }
  for record in input.bindingInputs do
    if let some code := subjectCode record.value.subject <|> (record.value.requirement.bind requirementCode) then
      diagnostics := diagnostics.push (diagnostic record.value.subject code record.provenance)
    else out := { out with bindingInputs := out.bindingInputs.push record }
  return { input := { out with retiredBlockers := blockers }, diagnostics := canonical diagnostics }

/-- Select current obligations and overrides, quarantine obsolete authored
records, then attach the surviving policy reviews. -/
def expand (input : Input) (policies : Array TranslationPolicy)
    (observed : Std.HashMap RealizationBase (Array Name)) : Except (Array Diagnostic) Expanded := do
  let issues := input.policyIdentityIssues
  unless issues.isEmpty do throw (canonical issues)
  let (models, issues) := normalizeRealizations input.realizations
  unless issues.isEmpty do throw issues
  let roles := destinationRoles input.baseClassifications observed (input.nodes.map (·.value)) models
  -- Preserve the policy owner and its citation gates when an attachment
  -- supplies only a statement at a base with a separate proof request.
  let roles := input.proofTargetRealizations.foldl (init := roles) fun index key =>
    { index with byBase := index.byBase.insert key.base ((index.get key.base).add key.role) }
  let obligations := obligations input policies roles models
  let overrides := input.translations.foldl (init := ({} : Std.HashMap Obligation (Array (Contribution Translation))))
    fun out record => match overrideOf record.value with
      | none => out
      | some key => out.alter key fun bucket => some ((bucket.getD #[]).push record)
  let mut live := {}
  let mut owners := {}
  let mut coverageOnly := {}
  let mut newRelations : Array (Contribution Translation) := #[]
  let mut newReviews : Std.HashMap TranslationKey (Array (Contribution Requirement)) := {}
  let mut reviewKeys := {}
  for (obligation, data) in obligations.toArray.qsort (fun a b => compare a.1 b.1 == .lt) do
    let overrides := (overrides[obligation]?.getD #[]).filterMap fun candidate =>
      if data.targets.all (candidate.value.target.contains ·) then some candidate.value.key else none
    let overrides := canonical overrides
    if overrides.size > 1 then
      throw #[issue DiagnosticCode.ambiguousPolicyOverride obligation.key "Several explicit translations override this policy obligation"]
    let owner := overrides[0]?.getD obligation.key
    owners := owners.insert owner obligation
    if overrides.isEmpty then
      live := live.insert owner
      if obligation.slot == .proofCoverage then coverageOnly := coverageOnly.insert owner
      newRelations := newRelations.push (generated (toJson ("policy", owner)) {
        key := owner, kind := (translationKind obligation.kind), source := #[obligation.source], target := data.targets })
    for (criterion, reviewer) in canonical data.reviews do
      let key := reviewKey owner criterion reviewer
      if reviewKeys.contains key then continue
      reviewKeys := reviewKeys.insert key
      newReviews := newReviews.alter owner fun found =>
        some ((found.getD #[]).push (generated (toJson ("policy-review", key)) {
          key, expected := .review criterion reviewer }))
  let out := quarantine input live coverageOnly reviewKeys
  let translations := (out.input.translations ++ newRelations).map fun record =>
    let keys := (newReviews[record.value.key]?.getD #[]).map (·.value.key)
    if keys.isEmpty then record else { record with value.required := canonical (record.value.required ++ keys) }
  let reqs := newReviews.toArray.flatMap (·.2)
  let vocab : Vocab := { entries := input.vocab.entries ++ policies.flatMap fun policy =>
    #[⟨policy.sourceOrigin, policy.sourceFormat, #[]⟩, ⟨policy.targetOrigin, policy.targetFormat, #[]⟩] }
  return { out with owners, destinationRoles := roles, input := { out.input with translations, requirements := out.input.requirements ++ reqs, vocab } }

end Policies
end Informal.Realizations
