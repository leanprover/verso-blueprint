/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.ConceptMetadata

/-! Pure identities and authored realization data. No environment extension,
language-server transport, renderer, or completion checker is installed here. -/

namespace Informal.Realizations

open Lean

/-- Logical namespace, independent of checkout paths and compiler processes. -/
structure Context where
  system : Option Name
  project : Name
  deriving Ord, Repr, Inhabited, BEq, Hashable, DecidableEq, ToJson, FromJson, Quote

/-- A project namespace for prose or other sources without a formal system. -/
def Context.prose (project : Name) : Context := ⟨none, project⟩

/-- A project namespace within a particular formal system. -/
def Context.forSystem (system project : Name) : Context := ⟨some system, project⟩

structure ObjectKey where
  context : Context
  native : String
  deriving Ord, Repr, Inhabited, BEq, Hashable, DecidableEq, ToJson, FromJson, Quote

structure DocumentKey where
  context : Context
  path : String
  deriving Ord, Repr, Inhabited, BEq, Hashable, DecidableEq, ToJson, FromJson

/-- Current canonical bytes supplied by the owning source provider. -/
structure Document where
  key : DocumentKey
  format : Name
  text : String
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

/-- The provider request retains the source format independently of the document identity. -/
structure DocumentRequest where
  key : DocumentKey
  format : Name
  deriving Ord, Repr, Inhabited, BEq, Hashable, DecidableEq, ToJson

/-- Registration groups source roles under a shared base before classification. -/
structure RealizationBase where
  node : Name
  origin : Name
  format : Name
  deriving Ord, Repr, Inhabited, BEq, ReflBEq, LawfulBEq, Hashable, DecidableEq, ToJson, FromJson, Quote

structure RealizationKey where
  node : Name
  origin : Name
  format : Name
  role : Name
  deriving Ord, Repr, Inhabited, BEq, ReflBEq, LawfulBEq, Hashable, DecidableEq, ToJson, FromJson, Quote

def RealizationBase.keyFor (base : RealizationBase) (role : Name) : RealizationKey :=
  ⟨base.node, base.origin, base.format, role⟩

def RealizationKey.base (key : RealizationKey) : RealizationBase :=
  ⟨key.node, key.origin, key.format⟩

def RealizationBase.address (base : RealizationBase) : String :=
  s!"{base.node}/{base.origin}/{base.format}"

/-- The readable address. Structural equality remains on the four typed fields. -/
def RealizationKey.address (key : RealizationKey) : String :=
  s!"{key.base.address}/{key.role}"

instance : ToString RealizationKey := ⟨RealizationKey.address⟩

inductive UseDemand where
  | statement
  | complete
  deriving Ord, Repr, Inhabited, BEq, ReflBEq, LawfulBEq, Hashable, DecidableEq, ToJson, FromJson

def UseDemand.axis : UseDemand → Name
  | .statement => `statement
  | .complete => `proof

/-- An authored selector, prior to resolving the destination in the assembled project. -/
inductive AuthoredTarget where
  | bare (label : Name) (demand : UseDemand := .statement)
  | reachedBase (base : RealizationBase) (demand : UseDemand)
  | exact (key : RealizationKey)
  deriving Ord, Repr, Inhabited, BEq, ReflBEq, LawfulBEq, Hashable, DecidableEq, ToJson, FromJson

def AuthoredTarget.node : AuthoredTarget → Name
  | .bare node _ => node
  | .reachedBase base _ => base.node
  | .exact key => key.node

/-- The completion demand of a selector, including an explicit body endpoint. -/
def AuthoredTarget.demand : AuthoredTarget → UseDemand
  | .bare _ demand | .reachedBase _ demand => demand
  | .exact key => if key.role == `statement then .statement else .complete

structure AuthoredUse where
  source : RealizationKey
  target : AuthoredTarget
  origin : Data.UseOrigin := .manual
  intent : Data.UseIntent := .regular
  deriving Ord, Repr, Inhabited, BEq, ReflBEq, LawfulBEq, DecidableEq, ToJson, FromJson

def AuthoredUse.reference (use : AuthoredUse) : Data.UseRef :=
  { label := use.target.node, origin := use.origin, intent := use.intent }

def AuthoredUse.sourceAxis (use : AuthoredUse) : Name :=
  if use.source.role == `implementation then `proof else use.source.role

/-- The dependency-graph edge of a visible authored use: its source axis and the
authored target's reference, or `none` for a self reference. Live and persisted
graph readers filter visibility first and share this rule. -/
def AuthoredUse.graphRef? (use : AuthoredUse) : Option (Name × Data.UseRef) :=
  if use.target.node == use.source.node then none else some (use.sourceAxis, use.reference)

/-- Formats of direct compiled docstrings, distinguished from authored prose. -/
def isDocstringFormat (format : Name) : Bool :=
  format == `docstring || format == `versodocstring

/-- Supported prose formats (authored prose and compiled docstrings). -/
def isProseFormat (format : Name) : Bool :=
  format == `verso || format == `markdown || isDocstringFormat format

/-- Known formats constrain their system. Custom formats declare their own context. -/
def expectedSystem? (format : Name) : Option (Option Name) :=
  if isProseFormat format then some none
  else if #[`lean, `rocq, `isabelle, `hol, `rust].contains format then some (some format)
  else none

def docstringFormat? (format : Name) : Option Name :=
  if format == `verso then some `versodocstring
  else if format == `markdown then some `docstring
  else none

/-- Format of a docstring obtained from Lean's compiled docstring store. -/
def docstringFormat (format : Name) : Name :=
  (docstringFormat? format).getD .anonymous

deriving instance Quote for Data.PolicyKind

/-- Slot order also determines the order of policy cards for one endpoint pair. -/
inductive ObligationSlot where
  | proof
  | proofCoverage
  | statement
  deriving Ord, Repr, Inhabited, BEq, ReflBEq, LawfulBEq, Hashable, DecidableEq, ToJson, FromJson, Quote

/-- The target base identifies the obligation independently of which parts exist today. -/
structure Policies.Obligation where
  kind : Data.PolicyKind
  source : RealizationKey
  target : RealizationBase
  slot : ObligationSlot
  deriving Ord, Repr, Inhabited, BEq, Hashable, DecidableEq, ToJson, FromJson, Quote

inductive TranslationKey where
  | authored (project name : Name)
  | policy (obligation : Policies.Obligation)
  deriving Ord, Repr, Inhabited, BEq, Hashable, DecidableEq, ToJson, FromJson, Quote

def TranslationKey.project : TranslationKey → Name
  | .authored project _ => project
  | .policy obligation => obligation.target.origin

def TranslationKey.isPolicy : TranslationKey → Bool
  | .policy _ => true
  | .authored .. => false

structure ClaimKey where
  translation : TranslationKey
  name : Name
  deriving Ord, Repr, Inhabited, BEq, Hashable, DecidableEq, ToJson, FromJson, Quote

/-- Content interpretation belongs to an owned source selection, not a requirement. -/
inductive ContentScope where
  | statement
  | implementation
  deriving Ord, Repr, Inhabited, BEq, Hashable, DecidableEq, ToJson

/-- Exact independently addressable assessment subjects. -/
inductive Subject where
  | realization (key : RealizationKey)
  | declaration (key : RealizationKey) (object : ObjectKey)
  | translation (key : TranslationKey)
  | claim (key : ClaimKey)
  deriving Ord, Repr, Inhabited, BEq, Hashable, DecidableEq, ToJson, FromJson, Quote

def Subject.realization? : Subject → Option RealizationKey
  | .realization key | .declaration key _ => some key
  | _ => none

def Subject.translation? : Subject → Option TranslationKey
  | .translation key => some key
  | .claim key => some key.translation
  | _ => none

inductive RequirementKey where
  | named (subject : Subject) (name : Name)
  | policyReview (owner : TranslationKey) (criterion reviewer : Name)
  deriving Ord, Repr, Inhabited, BEq, Hashable, DecidableEq, Quote

def RequirementKey.subject : RequirementKey → Subject
  | .named subject _ => subject
  | .policyReview owner .. => .translation owner

def RequirementKey.isPolicyReview : RequirementKey → Bool
  | .policyReview .. => true
  | .named .. => false

namespace RequirementKey

-- Review parameters are unrestricted Names. Numeric components must survive
-- JavaScript readers and string components need not be printable identifiers.
private def parts : Name → Array Json
  | .anonymous => #[]
  | .str p s => (parts p).push (.str s)
  | .num p n => (parts p).push (Json.mkObj [("num", .str (toString n))])

private def readParts (j : Json) : Except String Name := do
  let mut n := Name.anonymous
  for p in ← j.getArr? do
    match p with
    | .str s => n := .str n s
    | _ =>
      let s ← p.getObjValAs? String "num"
      let some k := s.toNat? | throw "expected numeric component"
      n := .num n k
  if Json.arr (parts n) != j then throw "noncanonical component"
  return n

instance : ToJson RequirementKey where
  toJson
    | .named subject name => Json.mkObj [("subject", toJson subject), ("name", toJson name)]
    | .policyReview owner criterion reviewer => Json.mkObj [("policyReview", Json.mkObj
        [("owner", toJson owner), ("criterion", .arr (parts criterion)), ("reviewer", .arr (parts reviewer))])]

instance : FromJson RequirementKey where
  fromJson? j := do
    let obj ← j.getObj?
    if let some review := obj.get? "policyReview" then
      unless obj.size == 1 do throw "ambiguous policy review key"
      return .policyReview (← review.getObjValAs? TranslationKey "owner")
        (← readParts (← review.getObjVal? "criterion")) (← readParts (← review.getObjVal? "reviewer"))
    return .named (← j.getObjValAs? Subject "subject") (← j.getObjValAs? Name "name")

end RequirementKey

structure Node extends Data.NodeMetadata where
  label : Name
  title : String
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

/-- Immutable producer-site identity and diagnostic provenance, not a semantic key. -/
structure Provenance where
  id : Name
  moduleName : Name
  source : String := ""
  /-- Marks an ordinary contribution generated by capture. -/
  generated : Bool := false
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson, FromJson

structure Diagnostic where
  code : String
  subject : String
  message : String
  provenance : Array Provenance := #[]
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson, FromJson

/-! Shared identifiers for validation, source and capture diagnostics. -/
namespace DiagnosticCode

/-- Persisted authoring attempted to supply a provider-owned binding input. -/
def reservedBindingInputName : String := "reserved-binding-input-name"

/-- Invalid policy configuration or imported policy declaration. -/
def invalidTranslationPolicy : String := "invalid-translation-policy"

/-- More than one explicit translation can override this generated obligation. -/
def ambiguousPolicyOverride : String := "ambiguous-policy-override"

/-- An authored definition attempts to occupy a generated identity. -/
def reservedPolicyIdentity : String := "reserved-policy-identity"


/-- A validation obligation was retired while a surviving contract still names it. -/
def retiredObligation : String := "retired-obligation"

/-- A coverage-only proof obligation cannot carry mathematical correspondence. -/
def proofCoverageCorrespondenceDisallowed : String := "proof-coverage-correspondence-disallowed"

/-- Multiple occupied authored prose bases compete for the same default role. -/
def ambiguousDefaultProse : String := "ambiguous-default-prose"
/-- More than one direct docstring format or eligible source was found. -/
def ambiguousDocstring : String := "ambiguous-docstring"
/-- More than one native realization owns the selected declaration and role. -/
def ambiguousNativeContract : String := "ambiguous-native-contract"
/-- An independent proposition has no unique ordinary proof realization. -/
def ambiguousNativeExpectation : String := "ambiguous-native-expectation"
/-- A prerequisite selector matches multiple contracts. -/
def ambiguousPrerequisite : String := "ambiguous-prerequisite"
/-- Distinct typed labels share a public spelling. -/
def ambiguousPublicLabel : String := "ambiguous-public-label"
/-- Competing owning sources disagree about a native declaration. -/
def ambiguousSource : String := "ambiguous-source"
/-- Capture raised an exception during observation. -/
def captureFailed : String := "capture-failed"
/-- The current executable check did not pass. -/
def checkNotPassed : String := "check-not-passed"
/-- Equal-authority uses disagree on the intent of a shared dependency. -/
def conflictingDependencyIntents : String := "conflicting-dependency-intents"
/-- An authored use names an absent source realization. -/
def missingUseRealization : String := "missing-use-realization"
/-- Several distinct judgments are selected for one review slot. -/
def conflictingReviewSelections : String := "conflicting-review-selections"
/-- A selected source or subject has no canonical content. -/
def contentUnavailable : String := "content-unavailable"
/-- A realization lists the same declaration twice. -/
def duplicateDeclaration : String := "duplicate-declaration"
/-- The replay batch answers one request twice. -/
def duplicateObservation : String := "duplicate-observation"
/-- Imported source registrations disagree. -/
def importedConflict : String := "imported-conflict"
/-- The effective docstring comes from another declaration. -/
def inheritedDocstring : String := "inherited-docstring"
/-- The evidence covers less than the contract requires. -/
def insufficientCoverage : String := "insufficient-coverage"
/-- A semantic input lacks content or a valid owner. -/
def invalidBindingInput : String := "invalid-binding-input"
/-- A claim lacks an owner, name or interpretation. -/
def invalidClaim : String := "invalid-claim"
/-- A document has an invalid source identity. -/
def invalidDocument : String := "invalid-document"
/-- A translation has invalid identity or endpoint membership. -/
def invalidEndpoints : String := "invalid-endpoints"
/-- An observation lacks an identity or an admitted contract. -/
def invalidEvidence : String := "invalid-evidence"
/-- An independent Lean specification is unsuitable for checking. -/
def invalidExpectation : String := "invalid-expectation"
/-- An external document path is outside the allowed logical source scope. -/
def invalidExternalSource : String := "invalid-external-source"
/-- The exact selected native role lacks a matching check contract. -/
def invalidNativeContract : String := "invalid-native-contract"
/-- A node has an invalid identity. -/
def invalidNode : String := "invalid-node"
/-- A declaration or external object has an invalid identity. -/
def invalidObject : String := "invalid-object"
/-- A realization lacks a valid context or enclosing node. -/
def invalidRealization : String := "invalid-realization"

/-- A validation contract lacks a valid subject, name or expectation. -/
def invalidRequirement : String := "invalid-requirement"
/-- A current review selection does not name a reviewer obligation. -/
def invalidReviewSelection : String := "invalid-review-selection"
/-- A realization lacks its mathematical role. -/
def invalidRole : String := "invalid-role"
/-- A native source request lacks explicit typed identity or ownership. -/
def invalidSourceRequest : String := "invalid-source-request"
/-- A replay answer disagrees with the request it names. -/
def mismatchedObservation : String := "mismatched-observation"
/-- A collected observation has no binding for its admitted contract. -/
def missingBinding : String := "missing-binding"
/-- The selected review judgment is unavailable. -/
def missingCurrentReview : String := "missing-current-review"
/-- The requested declaration is absent from the checked environment or attachment. -/
def missingDeclaration : String := "missing-declaration"
/-- The declaration's compiled own docstring is empty. -/
def missingDocstring : String := "missing-docstring"

/-- The capture-time compiled docstring's references differ from the registered dependencies. -/
def docstringUsesChanged : String := "docstring-uses-changed"
/-- A proves relation lacks a formal or mathematical review contract. -/
def missingMathematicalSupport : String := "missing-mathematical-support"
/-- The replay batch lacks an answer the capture plan requested. -/
def missingObservation : String := "missing-observation"
/-- A prerequisite selector matches no contract. -/
def missingPrerequisite : String := "missing-prerequisite"
/-- An accepted concept lacks its retained source registrations. -/
def missingSourceEnvelope : String := "missing-source-envelope"
/-- Source preparation and native checking classified a declaration differently. -/
def nativeRoleDisagreement : String := "native-role-disagreement"
/-- No current review judgment was selected. -/
def noCurrentReview : String := "no-current-review"
/-- The selected term or witness does not establish a proposition. -/
def nonProposition : String := "non-proposition"
/-- The proof provider marked this contract inapplicable. -/
def notApplicable : String := "not-applicable"
/-- The selected object lacks a usable source resolution. -/
def objectUnavailable : String := "object-unavailable"
/-- One producer identity names incompatible records. -/
def producerCollision : String := "producer-collision"
/-- The proof provider did not establish completeness. -/
def proofNotComplete : String := "proof-not-complete"
/-- Validation requirements depend recursively on one another. -/
def requirementCycle : String := "requirement-cycle"
/-- The current review judgment did not approve the selected content. -/
def reviewNotAccepted : String := "review-not-accepted"
/-- Producers give incompatible definitions for the same semantic key. -/
def semanticConflict : String := "semantic-conflict"
/-- The selected content lacks its required semantic descriptor. -/
def semanticContextUnavailable : String := "semantic-context-unavailable"
/-- The native source owner or its checked ranges cannot be verified. -/
def sourceAssociationUnavailable : String := "source-association-unavailable"
/-- A source registration disagrees with its composed realization context. -/
def sourceContextMismatch : String := "source-context-mismatch"
/-- The current docstring format disagrees with the selected realization. -/
def sourceFormatUnavailable : String := "source-format-unavailable"
/-- An external source is empty or cannot be read. -/
def sourceUnavailable : String := "source-unavailable"
/-- Evidence was bound to different content. -/
def staleContent : String := "stale-content"
/-- A dependency declaration lacks a current checked classification. -/
def unavailableNativeContract : String := "unavailable-native-contract"
/-- A selected prerequisite does not complete. -/
def unfinishedPrerequisite : String := "unfinished-prerequisite"
/-- The selected realization lacks the requested declaration. -/
def unknownDeclaration : String := "unknown-declaration"
/-- A source document is absent or belongs to another context. -/
def unknownDocument : String := "unknown-document"
/-- The requested owned realization is absent. -/
def unknownRealization : String := "unknown-realization"
/-- An assessment references an absent validation contract. -/
def unknownRequirement : String := "unknown-requirement"
/-- A translation endpoint refers to an undeclared node. -/
def missingNode : String := "missing-node"
/-- An endpoint or vocabulary input has an unknown or empty identity component. -/
def unknownVocabulary : String := "unknown-vocabulary"
/-- Complete base classification excludes the role of a missing endpoint. -/
def roleNotApplicable : String := "role-not-applicable"
/-- A valid endpoint realization has yet to be materialized. -/
def missingRealization : String := "missing-realization"
/-- A registered planning stub has no content for assessment. -/
def plannedRealization : String := "planned-realization"
/-- A formalization target has content but no assessed contract. -/
def unassessedTarget : String := "unassessed-target"
/-- The requested assessment subject is absent. -/
def unknownSubject : String := "unknown-subject"
/-- The requested translation relation is absent. -/
def unknownTranslation : String := "unknown-translation"
/-- The declaration has no direct own docstring metadata. -/
def unsupportedDocstring : String := "unsupported-docstring"
/-- A compiled docstring payload has no safe canonical encoding. -/
def unsupportedDocstringExtension : String := "unsupported-docstring-extension"
/-- A native name cannot be represented by the current object-key codec. -/
def unsupportedIdentity : String := "unsupported-identity"
/-- A label cannot round-trip through its public identity codec. -/
def unsupportedPublicLabel : String := "unsupported-public-label"
/-- The current provider could not validate the contract. -/
def validationUnavailable : String := "validation-unavailable"
/-- The selected proof witness has no current source resolution. -/
def witnessUnavailable : String := "witness-unavailable"
/-- A native check observation names another declaration. -/
def wrongCheckObject : String := "wrong-check-object"
/-- A claim contract names a subject outside that claim. -/
def wrongClaimSubject : String := "wrong-claim-subject"
/-- A declaration-local contract attempts to validate another declaration. -/
def wrongDeclarationSubject : String := "wrong-declaration-subject"
/-- The observation kind differs from the contract's validator kind. -/
def wrongEvidenceKind : String := "wrong-evidence-kind"
/-- A compiled specification belongs to another module. -/
def wrongExpectationOwner : String := "wrong-expectation-owner"
/-- A native source or contract uses a non-Lean context. -/
def wrongNativeContext : String := "wrong-native-context"
/-- An own-declaration check lacks an exact declaration subject. -/
def wrongNativeSubject : String := "wrong-native-subject"
/-- A known realization format does not match the declared context system. -/
def wrongFormatContext : String := "wrong-format-context"
/-- A declaration or proof goal is outside its owner's context. -/
def wrongProject : String := "wrong-project"
/-- The proof observation concerns another witness or proposition. -/
def wrongProof : String := "wrong-proof"
/-- Own-type support lacks exact proof and statement endpoints. -/
def wrongProofEndpoints : String := "wrong-proof-endpoints"
/-- The review observation names another criterion or reviewer. -/
def wrongReview : String := "wrong-review"
/-- The contract or observation belongs to another subject. -/
def wrongSubject : String := "wrong-subject"
/-- An executable observation names another validator. -/
def wrongValidator : String := "wrong-validator"
/-- The selected docstring's explicit project disagrees with its package evidence. -/
def docstringSourceProjectMismatch : String := "docstring-source-project-mismatch"
/-- A named docstring has no independently established concept to extend. -/
def namedDocstringMissingConcept : String := "named-docstring-missing-concept"
/-- A translation or requirement identity cannot round-trip in the frontier. -/
def unsupportedPublicFrontierKey : String := "unsupported-public-frontier-key"
/-- A captured realization key cannot be encoded as a lossless public address. -/
def unsupportedPublicRealizationKey : String := "unsupported-public-realization-key"
/-- A declaration-local proof contract names another witness. -/
def wrongWitness : String := "wrong-witness"

end DiagnosticCode

/-- Every listed declaration is required; alternatives belong in another realization. -/
structure Declaration where
  object : ObjectKey
  projection : ContentScope := .implementation
  required : Array RequirementKey := #[]
  /-- Failures of this owner's source association, even when another owner
  resolves the same canonical object. -/
  sourceIssues : Array Diagnostic := #[]
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

/-- Planned realizations have an exact identity and obligations but no content. -/
inductive RealizationBody where
  | planned
  | materialized (declarations : Array Declaration := #[]) (documents : Array DocumentKey := #[])
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

structure Realization where
  key : RealizationKey
  context : Context
  body : RealizationBody := .materialized #[] #[]
  required : Array RequirementKey := #[]
  deriving Ord, Repr, Inhabited, BEq, DecidableEq

def Realization.isPlanned (r : Realization) : Bool :=
  r.body matches .planned

def Realization.declarations (r : Realization) : Array Declaration :=
  match r.body with
  | .planned => #[]
  | .materialized declarations _ => declarations

def Realization.documents (r : Realization) : Array DocumentKey :=
  match r.body with
  | .planned => #[]
  | .materialized _ documents => documents

/-- Reports publish the original flat realization fields. -/
instance : ToJson Realization where
  toJson r := Json.mkObj [
    ("key", toJson r.key), ("context", toJson r.context), ("documents", toJson r.documents),
    ("declarations", toJson r.declarations), ("required", toJson r.required), ("stub", toJson r.isPlanned)]

def Realization.requirements (r : Realization) : Array RequirementKey := Id.run do
  let mut seen : Std.HashSet RequirementKey := {}
  let mut out : Array RequirementKey := #[]
  for key in r.required do
    unless seen.contains key do
      seen := seen.insert key
      out := out.push key
  for decl in r.declarations do
    for key in decl.required do
      unless seen.contains key do
        seen := seen.insert key
        out := out.push key
  return out

inductive Resolution where
  | resolved
  | missing
  | ambiguous
  | unsupported
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

/-- Source resolution is an observation, not proof/completeness evidence. -/
structure ObjectObservation where
  key : ObjectKey
  resolution : Resolution
  document : Option DocumentKey := none
  explanation : String := ""
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

structure Contribution (α : Type) where
  provenance : Provenance
  value : α
  deriving Repr, Inhabited, BEq, DecidableEq, ToJson

/-- A native Lean owner generated by ordinary capture, as opposed to an authored
alternative. The producer and saved-site readers share this rule. -/
def isOrdinaryNative (generated : Bool) (key : RealizationKey) (system : Option Name)
    (hasDeclarations : Bool) : Bool :=
  generated && key.format == `lean && system == some `lean && hasDeclarations

/-- Prose generated by ordinary capture from a node's own Blueprint block in its
producing project (`producedHere`: the key's origin is the realization's project),
so that block renders it. An authored alternative, or prose another project
produced, has no block of its own. The producer and saved-site readers share this
rule; the producer compares names, saved records `RealizationKey.producedBy`. -/
def isOwnBlockProse (generated : Bool) (key : RealizationKey) (producedHere : Bool) : Bool :=
  generated && isProseFormat key.format && producedHere

/-- Whether `project`, as saved records spell a project (`Name.toString (escape := false)`),
produced `key`. Only saved records compare spellings; the producer compares names. -/
def RealizationKey.producedBy (key : RealizationKey) (project : String) : Bool :=
  key.origin.toString (escape := false) == project

/-- Native Lean owners generated by ordinary capture, excluding authored alternatives. -/
def Contribution.isOrdinaryNativeRealization (record : Contribution Realization) : Bool :=
  isOrdinaryNative record.provenance.generated record.value.key record.value.context.system
    !record.value.declarations.isEmpty

/-- Current provider/build semantic inputs for a selected subject. These are
materialized with current source, never exported by source authoring or reports. -/
structure BindingInput where
  subject : Subject
  name : Name
  content : String
  /-- `some key` scopes this input exclusively to that contract. -/
  requirement : Option RequirementKey := none
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

/-- Canonical set order uses structural `Ord`, never display JSON or `Repr`.
The supplied ordering must distinguish unequal values (as the derived instances
for these records do). Deduplication still uses typed equality. -/
def canonical [BEq α] [Ord α] (values : Array α) : Array α := Id.run do
  let sorted := values.qsort (fun a b => compare a b == .lt)
  let mut result := #[]
  for value in sorted do
    if result.back? != some value then result := result.push value
  return result

/-- Resolve an existing declaration by its exact object in this realization. -/
def Realization.declaration? (model : Realization) (object : ObjectKey) : Option Declaration := do
  guard (object.context == model.context)
  let #[declaration] := model.declarations.filter (·.object == object) | none
  return declaration

/-- Attach a requirement to its uniquely owned declaration, preserving the rest
of the realization, including any source issues on the selected declaration. -/
def Realization.attachDeclarationRequirement? (model : Realization) (key : RequirementKey) :
    Option Realization := do
  let .declaration owner object := key.subject | none
  guard (owner == model.key)
  let declaration ← model.declaration? object
  let updated := { declaration with required := canonical (declaration.required.push key) }
  let declarations := model.declarations.map fun entry =>
    if entry.object == object then updated else entry
  return { model with body := .materialized declarations model.documents }

def blank (s : String) : Bool := s.trimAscii.isEmpty

def Context.valid (context : Context) : Bool :=
  context.system.all (! ·.isAnonymous) && !context.project.isAnonymous

def ObjectKey.valid (key : ObjectKey) : Bool := key.context.valid && key.context.system.isSome && !blank key.native

def DocumentKey.valid (key : DocumentKey) : Bool := key.context.valid && !blank key.path

/-- The provider that resolves this path. Compiled module paths belong to
Lean even when the selected document has no formal system. -/
def DocumentKey.provider (key : DocumentKey) : Name :=
  if key.path.startsWith "module:" then `lean else key.context.system.getD `external

def DocumentRequest.valid (request : DocumentRequest) : Bool :=
  request.key.valid && !request.format.isAnonymous

def RealizationBase.valid (base : RealizationBase) : Bool :=
  !base.node.isAnonymous && !base.origin.isAnonymous && !base.format.isAnonymous

def RealizationKey.valid (key : RealizationKey) : Bool :=
  key.base.valid && !key.role.isAnonymous

/-- The structured public key preserves every typed name through JSON. -/
def RealizationKey.hasLosslessPublicWire (key : RealizationKey) : Bool :=
  key.valid && (#[key.node, key.origin, key.format, key.role].all fun part => part.toString.toName == part) &&
    (fromJson? (α := RealizationKey) (toJson key)).toOption == some key

/-- Validate the actual keys published by capture. -/
def publicRealizationKeyIssues (keys : Array RealizationKey) : Array Diagnostic :=
  canonical <| keys.filterMap fun key =>
    if !key.valid || key.hasLosslessPublicWire then none
    else some {
      code := DiagnosticCode.unsupportedPublicRealizationKey, subject := key.address
      message := "A public realization key must round-trip through JSON" }

def TranslationKey.valid : TranslationKey → Bool
  | .authored project name => !project.isAnonymous && !name.isAnonymous
  | .policy obligation => obligation.source.valid && obligation.target.valid

end Informal.Realizations
