/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import Lean.Elab.Term
public import Lean.OriginalConstKind
public import VersoBlueprint.Validation
public import VersoBlueprint.ProvedStatus
public import VersoBlueprint.Validation.Semantic
public import VersoBlueprint.Validation.BindingEncoding

public section

/-! Explicit native provider. Importing this module installs no completion path.
Independent-goal proof checks require a separately authored expectation; native
own-declaration checks establish neither that goal nor prose correspondence. -/

namespace Informal.Validation.NativeLean

open Lean Meta Elab Term Realizations

structure Checked where
  goal : Goal
  observation : ProofObservation
  status : Option Data.ProvedStatus := none
  semanticContext : Option String := none
  semanticDiagnostics : Array Diagnostic := #[]

private def issue (code : String) (witness : ObjectKey) (message : String) : Diagnostic :=
  { code, subject := witness.native, message }

private def nativeName (project : Name) (witness : ObjectKey) : Except Diagnostic Name := do
  if project.isAnonymous || witness.context != { system := some `lean, project } || !witness.valid then
    throw <| issue "wrong-context" witness "Witness is outside the selected Lean project"
  let name := witness.native.toName
  if name.isAnonymous || ObjectKey.leanSpelling name != witness.native then
    throw <| issue DiagnosticCode.unsupportedIdentity witness "Native object spelling is not a supported canonical Lean name"
  return name

/-- A provider tied to one immutable checked environment. Scope is explicit. -/
abbrev SemanticContext := ContentScope → Name → Array Name → CoreM (Except Diagnostic String)

/-- Share structural fingerprints only within this observation. -/
def newSemanticContext : CoreM SemanticContext := do
  let session ← Semantic.newSession
  return fun scope project roots => session.context project roots scope

/-- Standalone callers get a fresh session. Compiler/source provenance is not
statement content; native checking remains fresh on each capture. -/
def semanticContext (scope : ContentScope) (project : Name) (roots : Array Name) : CoreM (Except Diagnostic String) := do
  (← newSemanticContext) scope project roots

/-- Intrinsic content and the policy used to check the declaration's statement. -/
inductive DeclarationClassification where
  | proofValued
  | axiomStatement
  | statementDefinition
  | implementation
  deriving BEq

def DeclarationClassification.statementKind : DeclarationClassification → Data.NodeKind
  | .proofValued | .axiomStatement => .theorem
  | .statementDefinition | .implementation => .definition

def DeclarationClassification.roles : DeclarationClassification → Array NativeRole
  | .proofValued => #[.statement, .proof]
  | .axiomStatement | .statementDefinition => #[.statement]
  | .implementation => #[.statement, .implementation]

/-- Facts from current native checking. The declaration's own named checks are
derived from these facts when the caller binds them to an owned source selection. -/
structure CheckedDeclaration where
  declaration : ObjectKey
  classification : Option DeclarationClassification
  status : Data.ProvedStatus
  assumptions : Array String

def CheckedDeclaration.kind (checked : CheckedDeclaration) : Option Data.NodeKind :=
  checked.classification.map (·.statementKind)

def CheckedDeclaration.roles (checked : CheckedDeclaration) : Array NativeRole :=
  (checked.classification.map (·.roles)).getD #[]

private def statementDisposition (status : Data.ProvedStatus) (includesBody : Bool) :
    Outcome × Coverage :=
  let unknown := status.hasUnverifiedType || (includesBody && status.hasUnverifiedProof)
  let gap := status.hasTypeGap || status.hasUnlocalizedSorry || (includesBody && status.hasProofGap)
  let outcome := if gap then Outcome.failed
    else if unknown then .unavailable else .passed
  (outcome, if unknown then .subject else .dependencyClosure)

private def bodyDisposition (status : Data.ProvedStatus) : Outcome × Coverage :=
  let outcome := if status.isProved then Outcome.passed
    else if status.isUnverified then .unavailable else .failed
  (outcome, if status.hasUnverifiedCoverage then .subject else .dependencyClosure)

private def CheckedDeclaration.observation (checked : CheckedDeclaration) (validator : Name)
    (proposition : Bool) (disposition : Option (Outcome × Coverage)) : CheckObservation :=
  let (outcome, coverage, explanation) := match disposition with
    | some (outcome, coverage) =>
      -- A reader calls the body of a theorem its proof, and needs to know which this is.
      let report := checked.status.reportJson.setObjVal! "definition"
        (toJson (checked.kind == some .definition))
      (outcome, coverage, report.compress)
    | none =>
      let reason := if checked.status.isMissing then s!"{DiagnosticCode.missingDeclaration}: no current checked declaration"
        else "unknown-declaration-kind: original declaration kind unavailable"
      (.unavailable, .subject, reason)
  { validator, declaration := some checked.declaration, proposition, assumptions := checked.assumptions
    outcome, coverage, explanation }

/-- An unclassified declaration cannot supply a passing statement check. -/
def CheckedDeclaration.statement (checked : CheckedDeclaration) : CheckObservation :=
  checked.observation statementValidator false (checked.classification.map fun classification =>
    statementDisposition checked.status (classification matches .statementDefinition))

def CheckedDeclaration.body (checked : CheckedDeclaration) : CheckObservation :=
  checked.observation bodyValidator (checked.classification == some .proofValued)
    (checked.classification.map fun _ => bodyDisposition checked.status)

/-- Select the native check observation matching an intrinsic declaration role. -/
def CheckedDeclaration.observationFor (checked : CheckedDeclaration) (role : NativeRole) : CheckObservation :=
  match role.projection with
  | .statement => checked.statement
  | .implementation => checked.body

def classifyDeclarationKind (originalKind : Option ConstantKind) (proofValued propositionValued : Bool) :
    Option DeclarationClassification := do
  let kind ← originalKind
  if kind == .axiom then
    return if proofValued || propositionValued then .axiomStatement else .statementDefinition
  if proofValued then return .proofValued
  if propositionValued then return .statementDefinition
  return .implementation

def rolesForDeclarationKind (kind : Option ConstantKind) (proofValued propositionValued : Bool) :
    Array NativeRole :=
  ((classifyDeclarationKind kind proofValued propositionValued).map (·.roles)).getD #[]

private def declarationClassification (info : ConstantInfo) : CoreM (Option DeclarationClassification) := do
  -- Module imports can expose theorems, definitions, and opaques as axioms.
  let env ← getEnv
  let originalKind := Data.ConstantInfo.originalKind env info
  if originalKind.isNone then return none
  Meta.MetaM.run' do
    let proofValued ← Meta.isProp info.type
    let type ← Meta.whnf info.type
    return classifyDeclarationKind originalKind proofValued (type matches .sort .zero)

/-- The source projection and capture classify the same checked declaration. -/
def declarationRoles (info : ConstantInfo) : CoreM (Array NativeRole) := do
  return ((← declarationClassification info).map (·.roles)).getD #[]

/-- Prepare shared closure coverage for trusted native candidates. Request
identity, kernel checks, roles and assumptions are still checked separately
for each witness when its provider runs. -/
def prepareDeclarations (session : Data.SorryInspectionSession)
    (requests : Array (Name × ObjectKey)) : CoreM Unit := do
  let env ← getEnv
  let mut seen : NameSet := {}
  let mut roots := #[]
  for (project, witness) in requests do
    let .ok name := nativeName project witness | continue
    if seen.contains name then continue
    let some info := env.checked.get.find? name | continue
    if info.isUnsafe then continue
    if let .axiomInfo _ := info then
      if let .absent := Data.ConstantInfo.blueprintBodyAccess env info then continue
    seen := seen.insert name
    roots := roots.push name
  session.prepare roots

/-- An unclassified declaration cannot supply a passing observation, even if a
body inspection succeeded. Keep its inspection and assumptions for diagnostics. -/
def CheckedDeclaration.ofClassification (witness : ObjectKey) (classification : Option DeclarationClassification)
    (status : Data.ProvedStatus) (assumptions : Array String) : CheckedDeclaration :=
  { declaration := witness, classification, status, assumptions }

/-- Check the original checked environment, including declaration universes and
conservative reachable-body coverage. No expected goal is synthesized from the
witness; independent-goal proof checking remains `check` below. -/
def checkDeclaration (project : Name) (witness : ObjectKey)
    (session : Option Data.SorryInspectionSession := none) :
    TermElabM (Except Diagnostic CheckedDeclaration) := do
  let saved ← Term.saveState
  try
    let name ← match nativeName project witness with
      | .ok name => pure name
      | .error diagnostic => return .error diagnostic
    let some info := (← getEnv).checked.get.find? name
      | return .ok <| CheckedDeclaration.ofClassification witness none .missing #[]
    if info.isUnsafe then
      return .error <| issue "unsafe-declaration" witness "Unsafe declaration cannot supply trusted native validation"
    let constant := Lean.mkConst name (info.levelParams.map Level.param)
    checkWithKernel constant
    let status ← match session with
      | some session => liftM (session.analyzeDeclaration name)
      | none => Data.analyzeDeclaration name
    let assumptions ← collectAxioms name
    let assumptions := assumptions.map Name.toString
    return .ok <| CheckedDeclaration.ofClassification witness (← liftM <| declarationClassification info)
      status assumptions
  catch exception =>
    return .error <| issue "invalid-native-declaration" witness (← exception.toMessageData.toString)
  finally
    saved.restore (restoreInfo := true)

/-- The same kernel and closure checks apply before and after a witness
arrives. No synthetic declaration is needed to validate a requested goal. -/
private def withGoal (subject : ObjectKey) (expected : TermElabM Expr)
    (documents : Array DocumentKey) (session : Option Data.SorryInspectionSession)
    (next : Goal → Expr → Data.SorryInspectionSession → TermElabM (Except Diagnostic α)) :
    TermElabM (Except Diagnostic α) := do
  let saved ← Term.saveState
  try
    let proposition ← withoutErrToSorry expected
    synthesizeSyntheticMVarsNoPostponing
    let proposition ← instantiateMVars proposition
    -- Elaboration may introduce auxiliary declarations. This provider accepts
    -- expectations only in the original checked environment, not a transient
    -- extension that disappears when the read-only operation returns.
    setEnv saved.meta.core.env
    if proposition.hasMVar || proposition.hasFVar || proposition.hasLooseBVars ||
        proposition.hasLevelMVar || proposition.hasLevelParam then
      return .error <| issue "open-expectation" subject "Expected proposition must be closed, with concrete universes"
    if proposition.hasSorry then
      return .error <| issue "admitted-expectation" subject "Expected proposition contains an admission"
    checkWithKernel proposition
    unless ← isProp proposition do
      return .error <| issue DiagnosticCode.nonProposition subject "Expected term is not a proposition"
    let session ← match session with
      | some session => pure session
      | none => liftM Data.newSorryInspectionSession
    let dependencies := proposition.getUsedConstants
    unless ← liftM (session.checkDependencies dependencies) do
      return .error <| issue "unverified-expectation" subject
        "Expected proposition has admitted or unavailable dependencies"
    -- This is an opaque structural fingerprint, not the equality algorithm. It
    -- comes from the independently checked expectation, never the witness type.
    let goal : Goal := { context := subject.context, fingerprint := Semantic.fingerprint proposition, documents }
    next goal proposition session
  catch ex =>
    return .error <| issue "invalid-expectation-or-witness" subject (← ex.toMessageData.toString)
  finally
    saved.restore (restoreInfo := true)

/-- The requested and the declared type, for readers: printed so that they differ, also
when only an implicit argument does. Empty when no printing shows the difference. This
never decides whether the types agree. -/
private def renderMismatch (expected actual : Expr) : MetaM (String × String) := do
  let print (expected actual : Expr) : MetaM (String × String) :=
    return ((← ppExpr expected).pretty, (← ppExpr actual).pretty)
  try
    let (left, right) ← addPPExplicitToExposeDiff expected actual
    let short ← print left right
    if short.1 != short.2 then return short
    let full ← withOptions (·.setBool `pp.all true) <| print expected actual
    return if full.1 != full.2 then full else ("", "")
  catch _ => return ("", "")

private def checkExpected (project : Name) (witness : ObjectKey) (expected : TermElabM Expr)
    (documents : Array DocumentKey) (semantics : SemanticContext)
    (session : Option Data.SorryInspectionSession) : TermElabM (Except Diagnostic Checked) := do
  let name ← match nativeName project witness with
    | .ok name => pure name
    | .error diagnostic => return .error diagnostic
  withGoal witness expected documents session fun goal proposition session => do
    let dependencies := proposition.getUsedConstants
    let semanticResult ← semantics .implementation project (#[name] ++ dependencies)
    let (context, semanticDiagnostics) := match semanticResult with
      | .ok context => (some context, #[])
      | .error diagnostic => (none, #[diagnostic])
    let some info := (← getEnv).checked.get.find? name
      | return .ok { goal, semanticContext := context, semanticDiagnostics, observation := {
          witness, outcome := .unavailable
          explanation := "missing-witness: declaration not in checked environment" } }
    let constant ← mkConstWithFreshMVarLevels name
    Meta.check constant
    let actualType ← inferType constant
    unless ← isDefEq actualType proposition do
      -- The two propositions are for readers. The goal's fingerprint stays the identity.
      let (expected, actual) ← renderMismatch proposition actualType
      let explanation := Json.mkObj [("verdict", "wrong-proposition"),
        ("expected", expected), ("actual", actual)]
      return .ok { goal, semanticContext := context, semanticDiagnostics, observation := {
        witness, outcome := .failed, explanation := explanation.compress } }
    let constant ← instantiateMVars constant
    if constant.hasLevelMVar then
      return .error <| issue "open-witness" witness "Witness universe instantiation remains unresolved"
    checkWithKernel constant
    -- Kernel-check the conversion too, beyond Meta's unification decision.
    checkWithKernel <| mkApp (mkLambda `w BinderInfo.default proposition (mkConst ``True.intro)) constant
    let status ← liftM (session.analyzeDeclaration info.name)
    let assumptions ← collectAxioms info.name
    let (outcome, coverage) := bodyDisposition status
    return .ok {
      goal, status := some status, semanticContext := context, semanticDiagnostics
      observation := {
        witness
        -- Normalize to the expected descriptor ONLY after actual Lean defeq.
        actualType := some goal
        outcome, coverage
        assumptions := assumptions.map Name.toString
        explanation := status.reportJson.compress } }
/-- Check in the current environment, without retaining elaborator/environment
changes. Only closed, monomorphic expected propositions are supported here;
universe-polymorphic contracts need an explicit later API. Binders *inside* a
closed proposition and concrete universe/package instantiations are preserved.
The logical project is selected by the caller, not inferred from module names. -/
def check (project : Name) (witness : ObjectKey) (expected : Syntax)
    (documents : Array DocumentKey := #[])
    (semantics : SemanticContext := semanticContext)
    (session : Option Data.SorryInspectionSession := none) : TermElabM (Except Diagnostic Checked) :=
  checkExpected project witness (elabTermEnsuringType expected (some (mkSort .zero))) documents semantics session

private def specificationValue (specification : Name) : TermElabM Expr := do
  let term ← elabTermEnsuringType (mkCIdent specification) (some (mkSort .zero))
  let .const name levels := term.consumeMData | throwError "Expected a named proposition definition"
  let some (.defnInfo info) := (← getEnv).checked.get.find? name
    | throwError "Expected a checked proposition definition"
  unless name == specification && info.safety == .safe do throwError "Expected a safe specification"
  return info.value.instantiateLevelParams info.levelParams levels

/-- Validate the specification itself even if its requested proof is absent. -/
def checkGoal (project specification : Name) (session : Data.SorryInspectionSession) :
    TermElabM (Except Diagnostic Goal) :=
  withGoal (.ofLean (.forSystem `lean project) specification)
    (specificationValue specification) #[] (some session) fun goal _ _ => pure (.ok goal)

/-- A named specification selects the value of its checked Prop definition.
Two owners can independently write the same proposition. Their checked bodies
determine the goal, while their names and sources remain capture provenance. -/
def checkSpecification (project : Name) (witness : ObjectKey) (specification : Name)
    (documents : Array DocumentKey) (semantics : SemanticContext) (session : Data.SorryInspectionSession) :
    TermElabM (Except Diagnostic Checked) :=
  checkExpected project witness (specificationValue specification) documents semantics (some session)

end Informal.Validation.NativeLean
