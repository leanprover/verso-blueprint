/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Realizations

public section

/-! Subject-specific requirements and observations. These records describe the
boundary to trusted language tools; constructing a record does not run a checker.
In particular, equality of goal descriptions below is not Lean type checking. -/

namespace Informal.Validation

open Lean Realizations

/-- An independently authored expected proposition in a selected formal context.
The provider must elaborate it, check the witness's actual type against it, and
report completeness. `fingerprint` is an opaque provider-owned structural identity
including binders and selected package arguments. It is neither readable proposition
text nor a theorem-name shortcut. Native Lean uses a SHA-256 structural digest. -/
structure Goal where
  context : Context
  fingerprint : String
  documents : Array DocumentKey := #[]
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

/-- Source documents are provenance, not part of proposition equality. Actual
definitional equality must be established by the provider before this boundary. -/
def Goal.sameProposition (a b : Goal) : Bool :=
  a.context == b.context && a.fingerprint == b.fingerprint

/-- Proof checking, human review, and named executable checks remain distinct. -/
inductive Expectation where
  /-- An independently checked proposition awaiting an exact native proof.
  No observation can discharge it until capture selects a witness. -/
  | proofTarget (goal : Goal)
  | proof (goal : Goal) (witness : ObjectKey)
  /-- Exact own-type support; the registry checks the receiving P/S selections. -/
  | proves (witness : ObjectKey)
  | review (criterion : Name) (reviewer : Name)
  | check (validator : Name)
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

namespace NativeLean

/-- Shared contract identities; native completeness is not an arbitrary check
named `proof`, or a proof of an independently specified proposition. -/
def statementValidator : Name := `lean.declarationStatement
def bodyValidator : Name := `lean.declarationCompleteness
def ownTypeValidator : Name := `lean.ownTypeProof
def sourceContext : Name := `source.semanticContext
def statementContext : Name := `source.statementContext
def expectedContext : Name := `lean.expectedContext

/-- Intrinsic roles supplied by a checked Lean declaration. -/
inductive NativeRole where
  | statement
  | proof
  | implementation
  deriving Ord, Repr, Inhabited, BEq, ReflBEq, LawfulBEq, Hashable, DecidableEq

def NativeRole.ofName? : Name → Option NativeRole
  | `statement => some .statement
  | `proof => some .proof
  | `implementation => some .implementation
  | _ => none

def NativeRole.toName : NativeRole → Name
  | .statement => `statement
  | .proof => `proof
  | .implementation => `implementation

def NativeRole.all : Array NativeRole := #[.statement, .proof, .implementation]

def NativeRole.projection : NativeRole → ContentScope
  | .statement => .statement
  | .proof | .implementation => .implementation

def NativeRole.validator : NativeRole → Name
  | .statement => statementValidator
  | .proof | .implementation => bodyValidator

def NativeRole.contextName : NativeRole → Name
  | .statement => statementContext
  | .proof | .implementation => sourceContext

/-- Select the native role that supplies a dependency on the given axis. -/
def roleForAxis (roles : Array NativeRole) (axis : Name) : NativeRole :=
  if roles.contains .implementation then .implementation
  else if axis == `proof && roles.contains .proof then .proof
  else .statement

def isNativeValidator (validator : Name) : Bool :=
  validator == statementValidator || validator == bodyValidator

end NativeLean

/-- The mechanical dependency-selection check and the descriptor of what it
selected. The descriptor records other nodes' target selection, so it binds
only its own selection contract, never the declaration it is attached to. -/
def dependencySelectionValidator : Name := `blueprint.dependencySelection
def selectedUses : Name := `blueprint.selectedUses
def mathematicalProofCriterion : Name := `mathematicalProof

def Expectation.isNativeDeclarationCheck : Expectation → Bool
  | .check validator => NativeLean.isNativeValidator validator
  | _ => false

inductive Coverage where
  | subject
  | dependencyClosure
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

structure Requirement where
  key : RequirementKey
  expected : Expectation
  coverage : Coverage := .subject
  prerequisites : Array RequirementKey := #[]
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

inductive Outcome where
  | passed
  | failed
  | unavailable
  | notApplicable
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

/-- Input from the owning checker, not an unchecked success flag on a realization.
`actualType` must be obtained from the checked witness. Complete proof evidence
requires dependency-closure coverage, including absence of holes/verification gaps.
Project-specific axiom policies belong to separately named requirements. -/
structure ProofObservation where
  witness : ObjectKey
  actualType : Option Goal := none
  outcome : Outcome
  coverage : Coverage := .subject
  assumptions : Array String := #[]
  explanation : String := ""
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

structure ReviewObservation where
  criterion : Name
  reviewer : Name
  outcome : Outcome
  coverage : Coverage := .subject
  explanation : String := ""
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

structure CheckObservation where
  validator : Name
  /-- Required for native declaration checks; generic joint tests may omit it. -/
  declaration : Option ObjectKey := none
  /-- The checked declaration type is a proposition, not merely a well-typed value. -/
  proposition : Bool := false
  outcome : Outcome
  coverage : Coverage := .subject
  /-- Declared native assumptions remain inspectable; this is not an axiom policy. -/
  assumptions : Array String := #[]
  explanation : String := ""
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

inductive Observation where
  | proof (observation : ProofObservation)
  | review (observation : ReviewObservation)
  | check (observation : CheckObservation)
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

def Observation.explanation : Observation → String
  | .proof o => o.explanation
  | .review o => o.explanation
  | .check o => o.explanation

/-- Versioned SHA-256 Merkle identity of the selected current inputs.
Freshness assumes collision resistance; this string does not authenticate evidence. -/
abbrev ContentBinding := String

structure Evidence where
  id : Name
  requirement : RequirementKey
  binding : ContentBinding
  observation : Observation
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

/-- Authored current selection, distinct from assessed content. Multiple distinct
selections for one slot are unresolved; none explicitly withdraws approval. -/
structure ReviewSelection where
  requirement : RequirementKey
  judgment : Option Name := none
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson

/-- Only human review observations may be source-authored. Native facts enter
through fresh capture, never through this persisted record. -/
structure ReviewJudgment where
  id : Name
  requirement : RequirementKey
  binding : ContentBinding
  observation : ReviewObservation
  deriving Repr, Inhabited, BEq, DecidableEq

def Expectation.valid : Expectation → Bool
  | .proofTarget goal =>
    goal.context.valid && goal.context.system == some `lean && !blank goal.fingerprint && goal.documents.isEmpty
  | .proof goal witness =>
    goal.context.valid && goal.context.system.isSome && !blank goal.fingerprint && witness.valid && witness.context == goal.context
  | .proves witness => witness.valid && witness.context.system == some `lean
  | .review criterion reviewer => !criterion.isAnonymous && !reviewer.isAnonymous
  | .check validator => !validator.isAnonymous

def Coverage.covers (actual required : Coverage) : Bool :=
  actual == .dependencyClosure || actual == required

/-- Explain unsuitable evidence; successful output only means the supplied
provider observation fits this contract, not that this function checked a proof. -/
def Evidence.mismatch? (evidence : Evidence) (requirement : Requirement)
    (currentBinding : ContentBinding) : Option String := do
  if evidence.requirement != requirement.key then return DiagnosticCode.wrongSubject
  if blank evidence.binding || evidence.binding != currentBinding then return DiagnosticCode.staleContent
  match requirement.expected, evidence.observation with
  | .proof goal witness, .proof observation =>
    if observation.witness != witness then return DiagnosticCode.wrongProof
    if observation.outcome == .unavailable then return DiagnosticCode.validationUnavailable
    if observation.outcome == .notApplicable then return DiagnosticCode.notApplicable
    if !observation.actualType.any (·.sameProposition goal) then return DiagnosticCode.wrongProof
    if observation.coverage != .dependencyClosure then return DiagnosticCode.insufficientCoverage
    if observation.outcome != .passed then return DiagnosticCode.proofNotComplete
    none
  | .proves witness, .check observation =>
    if observation.validator != NativeLean.ownTypeValidator || observation.declaration != some witness then
      return DiagnosticCode.wrongProof
    if observation.outcome == .unavailable then return DiagnosticCode.validationUnavailable
    if observation.outcome != .passed then return DiagnosticCode.proofNotComplete
    if !observation.proposition then return DiagnosticCode.nonProposition
    if observation.coverage != .dependencyClosure then return DiagnosticCode.insufficientCoverage
    none
  | .review criterion reviewer, .review observation =>
    if observation.criterion != criterion || observation.reviewer != reviewer then return DiagnosticCode.wrongReview
    if observation.outcome == .unavailable then return DiagnosticCode.validationUnavailable
    if !observation.coverage.covers requirement.coverage then return DiagnosticCode.insufficientCoverage
    if observation.outcome != .passed then return DiagnosticCode.reviewNotAccepted
    none
  | .check validator, .check observation =>
    if observation.validator != validator then return DiagnosticCode.wrongValidator
    if requirement.expected.isNativeDeclarationCheck then
      let .declaration _ object := requirement.key.subject | return DiagnosticCode.wrongNativeSubject
      if observation.declaration != some object then return DiagnosticCode.wrongCheckObject
    if observation.outcome == .unavailable then return DiagnosticCode.validationUnavailable
    if !observation.coverage.covers requirement.coverage then return DiagnosticCode.insufficientCoverage
    if observation.outcome != .passed then return DiagnosticCode.checkNotPassed
    none
  | _, _ => return DiagnosticCode.wrongEvidenceKind

/-- Opens the message of a diagnostic about unsuitable evidence. -/
def undischargedMessage : String := "Evidence does not discharge requirement."

/-- The diagnostic message for unsuitable evidence. It quotes what a checker reported.
A review's text is not repeated: it is a person's note, which stays on the evidence, and
nothing in it may read as a checker's result. -/
def Evidence.undischarged (evidence : Evidence) : String :=
  match evidence.observation with
  | .review _ => undischargedMessage
  | observation => s!"{undischargedMessage} {observation.explanation}"

/-- What the checker reported, from an `Evidence.undischarged` diagnostic. The code
decides first: only these say that a checker judged the current content. Evidence for
other content, or of another kind, says nothing about it. -/
def checkerReport? (code message : String) : Option String := do
  guard <| #[DiagnosticCode.checkNotPassed, DiagnosticCode.proofNotComplete, DiagnosticCode.wrongProof,
    DiagnosticCode.validationUnavailable, DiagnosticCode.insufficientCoverage].contains code
  let report ← message.dropPrefix? undischargedMessage
  return report.toString.trimAscii.toString

/-- Whether `evidence` is a current, applicable negative finding for `requirement`
(as opposed to stale, unrelated-validator, unavailable, or passing partial-coverage
evidence). -/
def Evidence.isApplicableNegative (evidence : Evidence) (requirement : Requirement)
    (currentBinding : ContentBinding) : Bool :=
  if evidence.requirement != requirement.key || blank evidence.binding ||
      evidence.binding != currentBinding then
    false
  else
    match requirement.expected, evidence.observation with
    | .proof goal witness, .proof obs =>
      obs.witness == witness &&
        (obs.outcome == .failed || obs.outcome == .notApplicable ||
          (obs.outcome == .passed && obs.actualType.any (fun actual => !actual.sameProposition goal)))
    | .proves witness, .check obs =>
      obs.validator == NativeLean.ownTypeValidator && obs.declaration == some witness &&
        (obs.outcome == .failed || obs.outcome == .notApplicable ||
          (obs.outcome == .passed && !obs.proposition))
    | .review criterion reviewer, .review obs =>
      obs.criterion == criterion && obs.reviewer == reviewer &&
        (obs.outcome == .failed || obs.outcome == .notApplicable)
    | .check validator, .check obs =>
      let declMatches :=
        if requirement.expected.isNativeDeclarationCheck then
          match requirement.key.subject with
          | .declaration _ object => obs.declaration == some object
          | _ => false
        else true
      obs.validator == validator && declMatches &&
        (obs.outcome == .failed || obs.outcome == .notApplicable)
    | _, _ => false

inductive Status where
  | unassessed
  | pending
  | blocked
  | complete
  deriving Ord, Repr, Inhabited, BEq, DecidableEq, ToJson, Quote

instance : FromJson Status where
  fromJson? json := do
    match ← json.getStr? with
    | "unassessed" => pure .unassessed
    | "pending" => pure .pending
    | "blocked" => pure .blocked
    | "complete" => pure .complete
    | status => throw s!"unknown Validation.Status: {status}"

/-- Derived reader/CLI classification for an assessed subject, computed purely
from the admitted registry outside content bindings. -/
inductive Standing where
  | missing
  | stub
  | unfinished
  | unassessed
  | reviewOutOfDate
  | awaitingReview
  | waiting
  | linked
  | complete
  deriving Ord, Repr, Inhabited, BEq, ReflBEq, LawfulBEq, DecidableEq, Quote

def Standing.wireName : Standing → String
  | .missing => "missing"
  | .stub => "stub"
  | .unfinished => "unfinished"
  | .unassessed => "unassessed"
  | .reviewOutOfDate => "review-out-of-date"
  | .awaitingReview => "awaiting-review"
  | .waiting => "waiting"
  | .linked => "linked"
  | .complete => "complete"

/-- All subject standings, in display order. -/
def Standing.all : Array Standing :=
  #[.missing, .stub, .unfinished, .unassessed, .reviewOutOfDate, .awaitingReview, .waiting, .linked, .complete]

def Standing.ofWireName? (text : String) : Option Standing :=
  Standing.all.find? (·.wireName == text)

instance : ToJson Standing where
  toJson s := Json.str s.wireName

instance : FromJson Standing where
  fromJson? j := do
    let text ← j.getStr?
    match Standing.ofWireName? text with
    | some s => pure s
    | none => throw s!"unknown Validation.Standing: {text}"

/-- The more limiting of two standings. -/
def Standing.worst (a b : Standing) : Standing :=
  if compare a b == .lt then a else b

def Standing.isLocallyComplete (standing : Standing) : Bool :=
  standing == .complete || standing == .waiting

/-- An unchecked native realization cannot borrow completion through correspondence. -/
def Standing.normalizeNative : Standing → Standing
  | .linked => .unassessed
  | standing => standing

/-- The aggregate standing of the ordinary native realizations on each role. -/
structure NodeAssessment where
  statement : Option Standing := none
  implementation : Option Standing := none
  proof : Option Standing := none
  axiomLike : Bool := false
  deriving Inhabited, BEq, DecidableEq, Lean.Quote

instance : ToJson NodeAssessment where
  toJson value := Json.mkObj [
    ("statement", toJson value.statement),
    ("implementation", toJson value.implementation),
    ("proof", toJson value.proof),
    ("axiomLike", toJson value.axiomLike)]

instance : FromJson NodeAssessment where
  fromJson? json := do
    let fields ← json.getObj?
    unless fields.size == 4 do
      throw "assessment must contain exactly statement, implementation, proof, and axiomLike"
    return {
      statement := ← json.getObjVal? "statement" >>= fromJson?
      implementation := ← json.getObjVal? "implementation" >>= fromJson?
      proof := ← json.getObjVal? "proof" >>= fromJson?
      axiomLike := ← json.getObjValAs? Bool "axiomLike" }

instance : Repr NodeAssessment where
  reprPrec value _ := Std.Format.text (toJson value).compress

/-- Fold an ordinary realization's standing into its role. Admission restricts
native roles to these three slots. Fallback conservatively marks the statement. -/
def NodeAssessment.addNativeStanding (a : NodeAssessment) (role : Name) (standing : Standing) :
    NodeAssessment :=
  let merge (slot : Option Standing) (s : Standing) := some (slot.elim s (·.worst s))
  let standing := standing.normalizeNative
  match role with
  | `statement => { a with statement := merge a.statement standing }
  | `implementation => { a with implementation := merge a.implementation standing }
  | `proof => { a with proof := merge a.proof standing }
  | _ => { a with statement := merge a.statement .unassessed }

def NodeAssessment.hasNative (a : NodeAssessment) : Bool :=
  a.statement.isSome || a.implementation.isSome || a.proof.isSome

def NodeAssessment.presentStandings (a : NodeAssessment) : Array Standing :=
  #[a.statement, a.implementation, a.proof].filterMap id

def NodeAssessment.isComplete (a : NodeAssessment) : Bool :=
  a.hasNative && a.presentStandings.all (· == .complete)

def NodeAssessment.isLocallyComplete (a : NodeAssessment) : Bool :=
  a.hasNative && a.presentStandings.all (·.isLocallyComplete)

def NodeAssessment.statementLocallyComplete (a : NodeAssessment) : Bool :=
  a.statement.any (·.isLocallyComplete) && a.implementation.all (·.isLocallyComplete)

def NodeAssessment.hasBodyRequirement (a : NodeAssessment) : Bool :=
  a.implementation.isSome || a.proof.isSome

def NodeAssessment.hasMissing (a : NodeAssessment) : Bool :=
  a.presentStandings.contains .missing

/-- Status wording shared by graph tooltips, the widget, and block headings. -/
def NodeAssessment.leanRequirementMessage (a : NodeAssessment) : String :=
  let status := if !a.hasNative || a.presentStandings.all (· == .unassessed) then "unassessed"
    else if a.isComplete then "complete"
    else if a.isLocallyComplete then "waiting on prerequisites"
    else "unfinished"
  s!"Native Lean requirements: {status}"

def NodeAssessment.nativeStatusMessage (a : NodeAssessment) : String :=
  let roles := #[("Statement", a.statement), ("Implementation", a.implementation), ("Proof", a.proof)]
  let classification := if a.axiomLike then ["Axiom-like declarations present"] else []
  let statuses := roles.toList.filterMap fun (role, standing) =>
    standing.map fun value => s!"{role}: {value.wireName}"
  ". ".intercalate (classification ++ statuses ++ [a.leanRequirementMessage]) ++ "."

structure Result where
  status : Status
  /-- Independent local evidence survives failure of prerequisite closure. -/
  localComplete : Bool := false
  /-- Cycle members, immediate unfinished prerequisites (across the component
  when cyclic), and retired obligations blocking closure. -/
  blockedBy : Array RequirementKey := #[]
  diagnostics : Array Diagnostic := #[]
  deriving Repr, Inhabited, BEq, DecidableEq, ToJson, FromJson

def Result.complete (result : Result) : Bool := result.status == .complete

def Result.actionable (result : Result) : Bool := result.status == .pending

end Informal.Validation
