/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint
import VersoBlueprint.Realizations.Authoring
import VersoBlueprint.Realizations.Assessment

/-! Which native contracts each declared use selects. Every selection below comes
from an ordinary capture of this module's real declarations; nothing is mocked.

An authored label use requires all its ordinary Lean declarations. Inference
selects the reached declarations. The use's axis decides the contract of each declaration: a
proof-axis use requires each theorem's proof, a statement-axis use only each
theorem's statement; both require each data definition's implementation and
each proposition definition's statement. -/

open Lean Elab Command Term Informal
open Realizations Validation Translations

namespace DependencySelectionFixture

run_cmd liftCoreM <| Realizations.Authoring.configureProject `dependencyFixtures

@[blueprint "dependencies.clean"]
theorem clean : True := True.intro

@[blueprint "dependencies.admitted"]
theorem admitted : True := by sorry

/-- A data definition is selected through its implementation contract on both axes. -/
@[blueprint "dependencies.definition"]
def definitionTarget : Nat := 1

/-- A proposition definition has a statement and no proof to select. -/
@[blueprint "dependencies.proposition"]
def propositionTarget : Prop := True

/-- Declarations sharing one label are required together. -/
@[blueprint "dependencies.grouped"]
theorem groupedOne : True := True.intro

@[blueprint "dependencies.grouped"]
theorem groupedTwo : True := True.intro

/-- A data definition and the theorems about it form one development. -/
@[blueprint "dependencies.mixed"]
def mixedValue : Nat := 0

@[blueprint "dependencies.mixed"]
theorem mixedValueZero : mixedValue = 0 := rfl

@[blueprint "dependencies.mixed"]
theorem mixedValueSmall : mixedValue ≤ 1 := Nat.zero_le 1

/-- A data definition whose body is admitted. -/
@[blueprint "dependencies.admittedDefinition"]
def admittedValue : Nat := sorry

@[blueprint "dependencies.source"
  (uses := ["dependencies.clean", "dependencies.admitted", "dependencies.definition",
    "dependencies.proposition", "dependencies.grouped", "dependencies.mixed", "dependencies.missing"])
  (proofUses := ["dependencies.clean", "dependencies.admitted", "dependencies.definition",
    "dependencies.proposition", "dependencies.grouped", "dependencies.mixed", "dependencies.missing"])]
theorem source : True := True.intro

/-- A statement mentioning an admitted theorem is meaningful once it is stated. -/
@[blueprint "dependencies.statementUser" (uses := ["dependencies.admitted"])]
theorem statementUser : True := True.intro

/-- A proof using an admitted theorem is not done. -/
@[blueprint "dependencies.proofUser" (proofUses := ["dependencies.admitted"])]
theorem proofUser : True := True.intro

/-- A proof using a mixed development requires all of it. -/
@[blueprint "dependencies.mixedUser" (proofUses := ["dependencies.mixed"])]
theorem mixedUser : True := True.intro

@[blueprint "dependencies.shared" (proofUses := ["dependencies.clean", "dependencies.missing"])]
theorem sharedClean : True := True.intro

@[blueprint "dependencies.shared"]
theorem sharedAdmitted : True := admitted

/-- A definition's body is part of its meaning, so it gates a statement using it. -/
@[blueprint "dependencies.admittedDefinitionUser" (uses := ["dependencies.admittedDefinition"])]
theorem admittedDefinitionUser : True := True.intro

@[blueprint "dependencies.consumer" (uses := ["dependencies.source"])]
theorem consumer : True := source

@[blueprint "dependencies.empty"]
theorem empty : True := True.intro

/-- The only use names a missing target; nothing else leaves this node unfinished. -/
@[blueprint "dependencies.unresolved" (uses := ["dependencies.missing"])]
theorem unresolved : True := True.intro

@[blueprint "dependencies.unresolvedConsumer" (uses := ["dependencies.unresolved"])]
theorem unresolvedConsumer : True := unresolved

@[blueprint "dependencies.unfinishedTarget" (proofUses := ["dependencies.missing"])]
theorem unfinishedTarget : True := True.intro

@[blueprint "dependencies.autoBoth" (autoDeps := true)]
theorem autoBoth : True ∧ unfinishedTarget = unfinishedTarget := ⟨unfinishedTarget, rfl⟩

@[blueprint "dependencies.explicitBoth" (uses := ["dependencies.unfinishedTarget"])
    (proofUses := ["dependencies.unfinishedTarget"])]
theorem explicitBoth : True ∧ unfinishedTarget = unfinishedTarget := ⟨unfinishedTarget, rfl⟩

@[blueprint "dependencies.derived" (autoDeps := true)]
def derived : Prop := propositionTarget ∧ True

-- Exercise the checked role of a proof written with the def command.
set_option linter.defProp false in
@[blueprint "dependencies.witness" (autoDeps := true)]
def witness : propositionTarget := unfinishedTarget

@[blueprint "dependencies.orphan" (proofUses := ["dependencies.clean"])]
def orphan : Prop := True

@[blueprint "dependencies.lateOwner" (proofUses := ["dependencies.clean"])]
def lateOwner : Prop := True

theorem externalBoth : True ∧ unfinishedTarget = unfinishedTarget := ⟨unfinishedTarget, rfl⟩

open Verso Verso.Genre.Manual in
#docs (Genre.Manual) dependencyOwnersDoc "Dependency owners" :=
:::::::
:::definition "dependencies.lateOwner"
A proposition with an informal proof.
:::
:::proof "dependencies.lateOwner"
Use the clean theorem.
:::
:::lemma_ "dependencies.externalBoth"
The external theorem mentions its prerequisite twice.
:::
:::proof "dependencies.externalBoth" (lean := "externalBoth") (autoDeps := true)
The proof placement supplies the whole Lean declaration.
:::
:::lemma_ "dependencies.inlineBoth"
The inline theorem mentions its prerequisite twice.
:::
```lean "dependencies.inlineBoth" (autoDeps := true)
theorem inlineBoth :
    True ∧ unfinishedTarget = unfinishedTarget :=
  ⟨unfinishedTarget, rfl⟩
```

:::definition "dependencies.inlineGroup"
A proposition, a proof, and a number share a label.
:::
```lean "dependencies.inlineGroup" (autoDeps := true)
def inlineProp : Prop := propositionTarget ∧ True
theorem inlineProof : True := unfinishedTarget
def inlineNumber : Nat := definitionTarget
```
:::::::

private def ensure (condition : Bool) (message : String) : TermElabM Unit :=
  unless condition do throwError message

private def context : Realizations.Context := ⟨some `lean, `dependencyFixtures⟩

private def contract (label : String) (declaration : Name) (role : Name) : RequirementKey :=
  .named (.declaration ((⟨Name.mkSimple ("dependencies." ++ label), `dependencyFixtures, `lean, role⟩ : RealizationKey))
    ⟨context, declaration.toString⟩) role

private def selection (snapshot : Assessment.Snapshot) (source : String) (role : Name) (target : String) :
    TermElabM (Except Diagnostic (Array RequirementKey)) := do
  let matching := snapshot.uses.filter fun use => use.source == Name.mkSimple ("dependencies." ++ source) &&
    use.axis == role && use.reference.label == Name.mkSimple ("dependencies." ++ target)
  let #[use] := matching | throwError "Expected one {role} use {source} -> {target}, found {matching.size}"
  ensure (use.context == some context) "A use was selected outside its source project context"
  return use.selected

private def selects (snapshot : Assessment.Snapshot) (source : String) (role : Name) (target : String)
    (expected : Array RequirementKey) : TermElabM Unit := do
  match ← selection snapshot source role target with
  | .ok keys =>
    unless canonical keys == canonical expected do
      throwError "{source} -> {target} ({role}) selected {repr keys}, expected {repr expected}"
  | .error diagnostic => throwError "{source} -> {target} ({role}) failed: {repr diagnostic}"

private def fails (snapshot : Assessment.Snapshot) (source : String) (role : Name) (target code : String) :
    TermElabM Unit := do
  match ← selection snapshot source role target with
  | .ok keys => throwError "{source} -> {target} ({role}) selected {repr keys}, expected {code}"
  | .error diagnostic =>
    unless diagnostic.code == code do
      throwError "{source} -> {target} ({role}) failed with {diagnostic.code}, expected {code}"

run_cmd liftTermElabM do
  let snapshot ← match ← Realizations.Assessment.run with
    | .ok snapshot => pure snapshot
    | .error diagnostics => throwError "Capture rejected the fixture: {repr diagnostics}"
  let registry := snapshot.registry
  let cleanStatement := contract "clean" ``clean `statement
  let cleanProof := contract "clean" ``clean `proof
  let admittedStatement := contract "admitted" ``admitted `statement
  let admittedProof := contract "admitted" ``admitted `proof
  let sourceStatement := contract "source" ``source `statement
  let sourceProof := contract "source" ``source `proof
  let definition := contract "definition" ``definitionTarget `implementation
  let proposition := contract "proposition" ``propositionTarget `statement
  let mixedImplementation := contract "mixed" ``mixedValue `implementation

  let assessment (label : String) := snapshot.assessmentFor (Name.mkSimple ("dependencies." ++ label))
  let stageMap := snapshot.actionableStageMap
  let savedStages := snapshot.frontier.actionableStageMap
  for node in registry.nodes do
    ensure (stageMap.get? node.label == savedStages.get? node.label)
      s!"Live and exported native readiness differ for {node.label}"
  let stage (label : String) := stageMap.get? (Name.mkSimple ("dependencies." ++ label))
  let unfinishedStatement := contract "unfinishedTarget" ``unfinishedTarget `statement
  let unfinishedProof := contract "unfinishedTarget" ``unfinishedTarget `proof
  for label in #["autoBoth", "explicitBoth", "inlineBoth", "externalBoth"] do
    selects snapshot label `statement "unfinishedTarget" #[unfinishedStatement]
    selects snapshot label `proof "unfinishedTarget" #[unfinishedProof]
    let result := assessment label
    ensure (result.statement == some .complete && result.proof == some .waiting && result.isLocallyComplete)
      s!"{label} lost a dependency or conflated a local proof with Blueprint completion"

  selects snapshot "derived" `statement "proposition" #[proposition]
  selects snapshot "witness" `statement "proposition" #[proposition]
  selects snapshot "witness" `proof "unfinishedTarget" #[unfinishedProof]
  selects snapshot "inlineGroup" `statement "proposition" #[proposition]
  selects snapshot "inlineGroup" `proof "unfinishedTarget" #[unfinishedProof]
  selects snapshot "inlineGroup" `proof "definition" #[definition]
  -- Even with several possible owners on one label, each inferred edge belongs
  -- to the declaration role whose checked content supplied the reference.
  let group := Name.mkSimple "dependencies.inlineGroup"
  let edges := snapshot.uses.filter (·.source == group)
  ensure (edges.size == 3) "Unexpected inferred dependency in the mixed inline block"
  for (target, owner) in #[("proposition", `statement), ("unfinishedTarget", `proof), ("definition", `implementation)] do
    let key := (⟨group, `dependencyFixtures, `lean, owner⟩ : RealizationKey)
    ensure (edges.any fun edge => edge.reference.label == Name.mkSimple ("dependencies." ++ target) &&
      edge.use.source == key) s!"Wrong source realization for {target}"

  -- A proof planning slot keeps its original source even after prose appears.
  for label in #["lateOwner", "orphan"] do
    selects snapshot label `proof "clean" #[cleanProof]
    let key : RealizationKey := ⟨Name.mkSimple ("dependencies." ++ label), `dependencyFixtures, `lean, `proof⟩
    ensure ((registry.realization? key).any (·.isPlanned))
      "A proof use on a proposition definition needs its own planning slot"
  for label in #["derived", "proposition", "orphan", "lateOwner"] do
    let result := assessment label
    ensure (result.statementLocallyComplete && result.isComplete && result.isLocallyComplete &&
      !result.hasBodyRequirement &&
      (stage label).isNone)
      s!"Statement-only {label} acquired native proof work"
  ensure (stage "admitted" == some "proof")
    "An actual unfinished proof disappeared from the work queue"

  -- A proof-axis use requires each target declaration to be done.
  selects snapshot "source" `proof "clean" #[cleanProof]
  selects snapshot "source" `proof "definition" #[definition]
  selects snapshot "source" `proof "proposition" #[proposition]
  selects snapshot "source" `proof "grouped"
    #[contract "grouped" ``groupedOne `proof, contract "grouped" ``groupedTwo `proof]
  selects snapshot "source" `proof "mixed" #[mixedImplementation,
    contract "mixed" ``mixedValueZero `proof, contract "mixed" ``mixedValueSmall `proof]

  -- A statement-axis use requires a theorem's statement, not its proof; a
  -- definition's body is part of its meaning on either axis.
  selects snapshot "source" `statement "clean" #[cleanStatement]
  selects snapshot "source" `statement "definition" #[definition]
  selects snapshot "source" `statement "proposition" #[proposition]
  selects snapshot "source" `statement "grouped"
    #[contract "grouped" ``groupedOne `statement, contract "grouped" ``groupedTwo `statement]
  selects snapshot "source" `statement "mixed" #[mixedImplementation,
    contract "mixed" ``mixedValueZero `statement, contract "mixed" ``mixedValueSmall `statement]
  selects snapshot "consumer" `statement "source" #[sourceStatement]

  -- Selection does not depend on whether the target is finished.
  selects snapshot "source" `statement "admitted" #[admittedStatement]
  selects snapshot "source" `proof "admitted" #[admittedProof]
  ensure ((registry.resultForRequirement cleanProof).complete &&
    (registry.resultForRequirement admittedStatement).complete &&
    !(registry.resultForRequirement admittedProof).complete)
    "The clean and admitted targets were not assessed independently of their selection"

  -- A statement using an admitted theorem is complete; a proof using it is not.
  let statementUser := contract "statementUser" ``statementUser `statement
  ensure ((registry.requirement? statementUser).any (·.prerequisites.contains admittedStatement) &&
      (registry.resultForRequirement statementUser).complete &&
      (registry.resultForRequirement (contract "statementUser" ``statementUser `proof)).complete)
    "A statement-axis use of an admitted theorem gated the using node"
  let proofUser := contract "proofUser" ``proofUser `proof
  ensure ((registry.requirement? proofUser).any (·.prerequisites.contains admittedProof) &&
      (registry.resultForRequirement (contract "proofUser" ``proofUser `statement)).complete &&
      (registry.localResult proofUser).complete && !(registry.resultForRequirement proofUser).complete)
    "A proof-axis use of an admitted theorem did not gate the using proof"

  -- A proof using a mixed development requires all of it and completes with it.
  let mixedUser := contract "mixedUser" ``mixedUser `proof
  selects snapshot "mixedUser" `proof "mixed" #[mixedImplementation,
    contract "mixed" ``mixedValueZero `proof, contract "mixed" ``mixedValueSmall `proof]
  ensure ((registry.resultForRequirement mixedImplementation).complete &&
      (registry.resultForRequirement mixedUser).complete)
    "A proof using a complete mixed development did not complete"

  -- A statement using an admitted data definition requires its implementation.
  let admittedValue := contract "admittedDefinition" ``admittedValue `implementation
  let admittedDefinitionUser := contract "admittedDefinitionUser" ``admittedDefinitionUser `statement
  selects snapshot "admittedDefinitionUser" `statement "admittedDefinition" #[admittedValue]
  ensure (!(registry.resultForRequirement admittedValue).complete &&
      (registry.localResult admittedDefinitionUser).complete &&
      !(registry.resultForRequirement admittedDefinitionUser).complete)
    "A statement using an admitted data definition was not gated by its body"

  -- Failures stay on their own edge and axis, with no invented requirement.
  fails snapshot "source" `statement "missing" "missing-node"
  fails snapshot "source" `proof "missing" "missing-node"
  ensure (!(snapshot.uses.any (·.source == Name.mkSimple "dependencies.empty")))
    "A node declaring no uses acquired a dependency edge"

  -- A failed selection gates the Blueprint closure; it does not erase the
  -- native result of the using declaration, and it reaches its own dependents.
  let gate : RequirementKey := .named sourceStatement.subject (`statement ++ `dependencySelection)
  ensure ((registry.requirement? gate).any (·.expected == .check dependencySelectionValidator) &&
    !(registry.resultForRequirement gate).complete)
    "An unresolved dependency did not leave its selection check unfinished"
  ensure ((registry.requirement? sourceStatement).any (fun requirement =>
      requirement.prerequisites.contains gate && requirement.prerequisites.contains cleanStatement &&
      requirement.prerequisites.contains admittedStatement && !requirement.prerequisites.contains admittedProof))
    "The using statement does not require its selection check and only its targets' statements"
  for key in #[sourceStatement, sourceProof] do
    ensure ((registry.localResult key).complete && !(registry.resultForRequirement key).complete)
      s!"Native validity and Blueprint closure were conflated for {repr key}"
  ensure (!(registry.resultForRequirement (contract "consumer" ``consumer `proof)).complete)
    "A dependent completed through an unfinished dependency"

  -- The use belongs to the proof realization. Each declaration owns its
  -- statement, selection check and native evidence, even on partial selection.
  let selectionBinding (decl : Name) (locallyComplete : Bool) : TermElabM ContentBinding := do
    let proof := contract "shared" decl `proof
    let statement := contract "shared" decl `statement
    let check := RequirementKey.named proof.subject `proof.dependencySelection
    ensure ((registry.localResult proof).complete == locallyComplete &&
        (registry.requirement? proof).any (·.prerequisites == canonical #[statement, check, cleanProof]) &&
        (registry.resultForRequirement proof).blockedBy == #[check])
      s!"Shared dependency selection lost the exact prerequisites or evidence of {decl}"
    let some binding := registry.bindingFor check | throwError "Missing selection binding for {decl}"
    return binding
  let first ← selectionBinding ``sharedClean true
  let second ← selectionBinding ``sharedAdmitted false
  ensure (first != second)
    "Identical use selections must still bind distinct declarations"

  -- The failed selection alone gates a node with no admitted dependency.
  let unresolvedStatement := contract "unresolved" ``unresolved `statement
  let unresolvedGate : RequirementKey := .named unresolvedStatement.subject (`statement ++ `dependencySelection)
  fails snapshot "unresolved" `statement "missing" "missing-node"
  ensure ((registry.requirement? unresolvedStatement).any (·.prerequisites == #[unresolvedGate]))
    "The unresolved statement requires something other than its selection check"
  ensure (!(registry.resultForRequirement unresolvedGate).complete)
    "A missing target did not leave its selection check unfinished"
  for key in #[unresolvedStatement, contract "unresolved" ``unresolved `proof,
      contract "unresolvedConsumer" ``unresolvedConsumer `statement,
      contract "unresolvedConsumer" ``unresolvedConsumer `proof] do
    ensure ((registry.localResult key).complete && !(registry.resultForRequirement key).complete)
      s!"A failed selection alone did not gate the closure of {repr key}"

  -- The selection record names its exact check. Each other input either
  -- describes the native declaration or names one of its own contracts.
  let selectionChecks := registry.requirements.filter (·.expected == .check dependencySelectionValidator)
  ensure (selectionChecks.any (·.key == gate) && selectionChecks.any (·.key == unresolvedGate))
    "Capture did not create the expected selection checks"
  for check in selectionChecks do
    let subjectInputs := registry.bindingInputs.filter (·.subject == check.key.subject)
    ensure (subjectInputs.any (fun input => input.name == selectedUses && input.requirement == some check.key))
      s!"The selection record of {repr check.key} must name its exact contract"
    ensure (subjectInputs.all fun input =>
      match input.requirement with
      | none => input.name == NativeLean.sourceContext || input.name == NativeLean.statementContext
      | some key => (registry.requirement? key).isSome && key.subject == check.key.subject &&
        (input.name == NativeLean.expectedContext || input.name == selectedUses))
      s!"Binding inputs on {repr check.key.subject} must name their proper owners"

  -- Changing what the uses selected re-binds the selection check only, never a
  -- review of the using statement or its native statement check.
  let review : RequirementKey := .named sourceStatement.subject `mockStatementReview
  let captured := registry.contributions
  let withReview : Input := { captured with requirements := captured.requirements.push {
    provenance := { id := `mockStatementReview, moduleName := `MockProvider, source := "synthetic-test-input" }
    value := { key := review, expected := .review `statementCorrespondence `MockReviewer } } }
  let selectionRecord (input : BindingInput) : Bool :=
    input.requirement == some gate && input.name == selectedUses
  ensure (withReview.bindingInputs.any (selectionRecord ·.value))
    "The using statement carries no selection record to change"
  let reselect (input : Contribution BindingInput) : Contribution BindingInput :=
    if selectionRecord input.value then
      { input with value := { input.value with content := input.value.content ++ " reselected" } }
    else input
  let reselected : Input := { withReview with bindingInputs := withReview.bindingInputs.map reselect }
  let readmit (input : Input) : TermElabM Registry := match admit input with
    | .ok registry => pure registry
    | .error diagnostics => throwError "Re-admission rejected the captured input: {repr diagnostics}"
  let before ← readmit withReview
  let after ← readmit reselected
  ensure (after.bindingFor review == before.bindingFor review &&
      after.bindingFor sourceStatement == before.bindingFor sourceStatement)
    "A changed dependency selection re-bound the using statement"
  ensure (after.bindingFor gate != before.bindingFor gate)
    "A changed dependency selection did not re-bind its selection check"

end DependencySelectionFixture

namespace N1bOrigins

open Lean Elab Command Term Informal Realizations Validation

run_cmd Environment.modify fun state => { state with authoringProject? := none }

set_option verso.blueprint.project "iris_v1" in
@[blueprint "n1b.iris.helper"]
theorem irisHelperV1 : True := by sorry

set_option verso.blueprint.project "iris_v2" in
@[blueprint "n1b.iris.helper"]
theorem irisHelperV2 : True := trivial

set_option verso.blueprint.project "iris_v1" in
/-- The first Lean edition. -/
@[blueprint "n1b.iris" (proofUses := ["n1b.iris.helper"])]
theorem irisV1 : True := trivial

set_option verso.blueprint.project "iris_v2" in
/-- The second Lean edition. -/
@[blueprint "n1b.iris" (proofUses := ["n1b.iris.helper"])]
theorem irisV2 : True := trivial

set_option verso.blueprint.project "iris_v1" in
@[blueprint "n1b.pending" (proofUses := ["n1b.absentHelper"])]
def pending : Prop := True

set_option verso.blueprint.project "iris_v2" in
@[blueprint "n1b.pending"]
theorem cleanSibling : True := trivial

set_option verso.blueprint.project "iris_v1" in
open Verso Verso.Genre.Manual in
#docs (Genre.Manual) pendingProofFixture "An authored proof in the pending origin" :=
:::::::
:::definition "n1b.pending"
The statement's authored presentation.
:::
:::proof "n1b.pending"
This proof supplies the pending dependency's owner.
:::
:::::::

set_option verso.blueprint.project "iris_v1" in
@[blueprint "n1b.pendingImpl" (proofUses := ["n1b.absentHelper"])]
def earlyProp : Prop := True

set_option verso.blueprint.project "iris_v1" in
@[blueprint "n1b.pendingImpl"]
def lateImpl : Nat := 37

set_option verso.blueprint.project "iris_v2" in
set_option verso.blueprint.externalCode.strictResolve false in
open Verso Verso.Genre.Manual in
/--
warning: Label «n1b.forward»: external Lean name 'N1bOrigins.laterHere' could not be resolved in current namespace/open declarations; reference remains unresolved
-/
#guard_msgs in
#docs (Genre.Manual) forwardFixture "Placement before declaration" :=
:::::::
:::theorem "n1b.forward" (lean := "N1bOrigins.laterHere")
The declaration is registered below in a different project.
:::
:::::::

set_option verso.blueprint.project "iris_v1" in
@[blueprint "n1b.forward"]
theorem laterHere : True := trivial

set_option verso.blueprint.project "" in
open Verso Verso.Genre.Manual in
#docs (Genre.Manual) planningStubFixture "A planning stub without a project" :=
:::::::
:::theorem "n1b.sourceFreeStub"
:::
:::::::

set_option verso.blueprint.project "orig_pkg" in
@[blueprint "n1b.chain"]
theorem conLeche : True := trivial

set_option verso.blueprint.project "holistic_pkg" in
@[blueprint "n1b.chain" (autoDeps := true)]
theorem holistic : True := conLeche

set_option verso.blueprint.project "n1b_fin" in
@[blueprint "n1b.bound"]
def bound : Nat := 7

def finWitness : Fin (bound + 1) := ⟨0, Nat.zero_lt_succ bound⟩

set_option verso.blueprint.autoDeps.expandUntagged false in
set_option verso.blueprint.project "n1b_fin" in
@[blueprint "n1b.fin.type" (autoDeps := true)]
def onlyType : Fin (bound + 1) := finWitness

set_option verso.blueprint.project "n1b_fin" in
@[blueprint "n1b.fin.body" (autoDeps := true)]
def onlyBody : Nat := bound

set_option verso.blueprint.project "n1b_fin" in
@[blueprint "n1b.fin.both" (autoDeps := true)]
def both : Fin (bound + 1) := ⟨0, Nat.zero_lt_succ bound⟩

private def obtain [Repr ε] (result : Except ε α) : TermElabM α :=
  match result with
  | .ok value => pure value
  | .error issues => throwError "N1b fixture rejected: {repr issues}"

private def proofContract (node origin decl : Name) : RequirementKey :=
  .named (.declaration ⟨node, origin, `lean, `proof⟩ ⟨Context.forSystem `lean origin, decl.toString⟩) `proof

private def ensure (condition : Bool) (message : String) : TermElabM Unit :=
  unless condition do throwError message

run_cmd liftTermElabM do
  let state ← Environment.resolvedState
  let raw := Capture.Raw.ofState state
  let capture (raw : Capture.Raw) : TermElabM Assessment.Snapshot := do
    let plan := Capture.plan raw
    obtain (Assessment.evaluate plan (← obtain (← Capture.observe plan)))
  let iris := Name.mkSimple "n1b.iris"
  let helper := Name.mkSimple "n1b.iris.helper"
  let irisRaw := { raw with nodes := raw.nodes.filter (fun (label, _) => label == iris || label == helper), authored := #[] }
  let some irisNode := state.inventory.get? iris | throwError "Missing the two-origin concept"
  ensure (irisNode.sources.size == 2 && irisNode.nativeAssociations.size == 2)
    "The two own docstrings and Lean origins must compose"
  let source (origin format role : Name) (system : Option Name) (payload : SourceData.ProviderPayload) :
      SourceData.SourceSelection := {
    destination := ⟨⟨iris, origin, format⟩, some role⟩
    document := ⟨⟨system, origin⟩, "iris-fixture"⟩
    source := .unavailable "Synthetic fixture has no physical path"
    payload }
  let rocq := source `iris_rocq `rocq `statement (some `rocq) (.text "Theorem iris : True.")
  let verso := source `iris_prose `verso `statement none
    (.prose { sourceText := some "Iris statement.", blocks := #[.para #[.text "Iris statement."]] })
  let irisProof (origin decl : Name) := proofContract iris origin decl
  let v1 := irisProof `iris_v1 ``irisV1
  let v2 := irisProof `iris_v2 ``irisV2
  let checkOrigins (snapshot : Assessment.Snapshot) : TermElabM Unit := do
    let r := snapshot.registry
    ensure ((r.localResult v1).complete && !(r.resultForRequirement v1).complete &&
      (r.resultForRequirement v2).complete)
      "A second origin or alternate format changed a Lean proof's closure"
    for (origin, decl) in #[(`iris_v1, ``irisHelperV1), (`iris_v2, ``irisHelperV2)] do
      let edges := snapshot.uses.filter fun edge => edge.source == iris && edge.sourceOrigin == some origin
      let #[edge] := edges | throwError "Expected one Iris dependency in {origin}"
      ensure ((edge.selected.toOption == some #[proofContract helper origin decl]))
        "An Iris dependency selected a competing origin"
  checkOrigins (← capture { irisRaw with nodes := irisRaw.nodes.map fun (label, node) =>
    (label, if label == iris then { node with sources := #[] } else node) })
  let ambiguous ← capture irisRaw
  checkOrigins ambiguous
  ensure (irisNode.defaultCuratedSource? `statement |>.isNone)
    "Competing docstrings must have no default presentation"
  ensure (ambiguous.sourceDiagnostics.nodes.any (fun (label, issue) =>
    label == iris && issue.code == DiagnosticCode.ambiguousDefaultProse) &&
    irisNode.sources.all (fun source =>
      (ambiguous.registry.realization? (source.destination.keyFor `statement)).isSome &&
      (ambiguous.verifiedDocstringBlocks? source.selectedDocumentKey).isSome))
    "Both documented editions must remain addressable without a default Verso body"

  let pendingLabel := Name.mkSimple "n1b.pending"
  let pendingRaw := { raw with nodes := raw.nodes.filter (·.1 == pendingLabel), authored := #[] }
  let pendingProof := proofContract pendingLabel `iris_v2 ``cleanSibling
  let ownerless ← capture { pendingRaw with nodes := pendingRaw.nodes.map fun (label, node) =>
    (label, { node with sources := #[] }) }
  let late ← capture pendingRaw
  for snapshot in #[ownerless, late] do
    let #[use] := snapshot.uses | throwError "Expected one pending dependency"
    let .error diagnostic := use.selected | throwError "An absent helper was selected"
    ensure (use.sourceOrigin == some `iris_v1 && use.use.source == ⟨pendingLabel, `iris_v1, `lean, `proof⟩ &&
      diagnostic.code == DiagnosticCode.missingNode &&
      (snapshot.registry.resultForRequirement pendingProof).complete)
      "A pending proof use must remain in the originating edition before and after attaching prose"
  let implementationLabel := Name.mkSimple "n1b.pendingImpl"
  let implementation ← capture { raw with nodes := raw.nodes.filter (·.1 == implementationLabel), authored := #[] }
  let #[implementationUse] := implementation.uses | throwError "Expected one late implementation use"
  let .error implementationIssue := implementationUse.selected | throwError "An absent helper was selected"
  let implementationKey : RequirementKey := .named (.declaration ⟨implementationLabel, `iris_v1, `lean, `implementation⟩
    ⟨Context.forSystem `lean `iris_v1, (``lateImpl).toString⟩) `implementation
  let implementationAssessment := implementation.assessmentFor implementationLabel
  ensure (implementationUse.use.source == ⟨implementationLabel, `iris_v1, `lean, `proof⟩ &&
    implementationIssue.code == DiagnosticCode.missingNode &&
    (implementation.registry.realization? implementationUse.use.source).any (·.isPlanned) &&
    (implementation.registry.resultForRequirement implementationKey).complete &&
    implementationAssessment.implementation == some .complete && implementationAssessment.isComplete)
    "A later implementation cannot take over an explicit proof planning slot"

  let forwardLabel := Name.mkSimple "n1b.forward"
  let forward ← capture { raw with nodes := raw.nodes.filter (·.1 == forwardLabel), authored := #[] }
  let models := forward.nativeRealizationsFor forwardLabel
  let proof := proofContract forwardLabel `iris_v1 ``laterHere
  let unresolved : RealizationKey := ⟨forwardLabel, `iris_v2, `lean, `statement⟩
  ensure (models.any (fun m => m.key.origin == `iris_v1 && m.key.role == `proof &&
    m.context == Context.forSystem `lean `iris_v1) &&
    (forward.registry.resultForRequirement proof).complete &&
    models.any (fun m => m.key == unresolved && m.declarations.isEmpty && m.unresolved == #[``laterHere]) &&
    (forward.registry.resultFor (.realization unresolved)).diagnostics.any (fun issue =>
      issue.code == DiagnosticCode.missingDeclaration && issue.subject == (``laterHere).toString))
    "An unresolved placement changed the later declaration's edition or lost its own diagnostic"

  let stubLabel := Name.mkSimple "n1b.sourceFreeStub"
  let stub ← capture { raw with nodes := raw.nodes.filter (·.1 == stubLabel), authored := #[] }
  ensure (stub.registry.nodes.any (·.label == stubLabel) && stub.registry.realizations.isEmpty)
    "A source-free planning stub must introduce a concept without a project"

  let some originalUse := irisNode.uses.find? (fun use => use.source.origin == `iris_v1 && use.source.format == `lean)
    | throwError "Missing the dependency spelling control"
  let implicitUse := { originalUse with target := .bare helper .complete }
  let explicitUse := { originalUse with target := .reachedBase ⟨helper, `iris_v1, `lean⟩ .complete }
  let statementDemand := { implicitUse with target := .bare helper .statement }
  let withUses (raw : Capture.Raw) (uses : Array AuthoredUse) :=
    { raw with nodes := raw.nodes.map fun (label, node) => (label, if label == iris then { node with authoredUses := uses, inferredUses := #[] } else node) }
  let failedPlan := Capture.plan (withUses irisRaw #[statementDemand])
  let observations ← obtain (← Capture.observe failedPlan)
  let failedChecks := observations.checks.map fun row =>
    if row.request.witness.native == (``irisHelperV1).toString then
      { row with result := row.result.map fun checked => { checked with classification := some .implementation } }
    else row
  let failed ← obtain (Assessment.evaluate failedPlan { observations with checks := failedChecks })
  let #[failedEdge] := failed.uses.filter (·.source == iris) | throwError "Missing the rejected native use"
  ensure (failedEdge.targets == #[⟨helper, `iris_v1, `lean, `statement⟩] &&
    failedEdge.diagnostic.any (·.code == DiagnosticCode.nativeRoleDisagreement))
    "A failed statement-demand use must preserve its diagnostic without inventing a proof destination"
  let absentSource := { statementDemand with source.origin := `absentEdition }
  let scopedSnapshot ← capture (withUses irisRaw #[absentSource])
  ensure (scopedSnapshot.uses.any (fun edge => edge.use == absentSource && edge.targets.isEmpty &&
      edge.requirements.isEmpty && edge.diagnostic.any (·.code == DiagnosticCode.missingUseRealization)) &&
    scopedSnapshot.sourceDiagnostics.nodes.any (fun (node, diagnostic) =>
      node == iris && diagnostic.code == DiagnosticCode.missingUseRealization) &&
    (scopedSnapshot.registry.resultForRequirement v2).complete)
    "An absent use source must stay scoped and preserve the unrelated native contract"

  let conflicting := { explicitUse with intent := .technical }
  let replaceUses (uses : Array AuthoredUse) := { irisRaw with nodes := irisRaw.nodes.map fun (label, node) =>
    (label, if label == iris then { node with authoredUses := uses, inferredUses := #[] } else node) }
  for uses in #[#[implicitUse, conflicting], #[conflicting, implicitUse]] do
    let plan := Capture.plan (replaceUses uses)
    let observations ← obtain (← Capture.observe plan)
    let .error issues := Assessment.evaluate plan observations | throwError "Equal-authority conflict passed"
    ensure (issues.any (·.code == DiagnosticCode.conflictingDependencyIntents))
      "Conflicts are checked after target resolution, in either registration order"
  let gate : RequirementKey := RequirementKey.named v1.subject `proof.dependencySelection
  let mut bindings := #[]
  for uses in #[#[implicitUse], #[explicitUse], #[implicitUse, explicitUse], #[explicitUse, implicitUse]] do
    let snapshot ← capture (replaceUses uses)
    ensure (snapshot.uses.countP (·.source == iris) == 1) "Target spelling duplicated the selection gate"
    let some binding := snapshot.registry.bindingFor gate | throwError "Missing exact selection gate"
    bindings := bindings.push binding
  ensure ((canonical bindings).size == 1)
    "Equivalent implicit and explicit target spellings changed the selection-gate binding"
  let otherOrigin := { conflicting with target := .reachedBase ⟨helper, `iris_v2, `lean⟩ .complete }
  let independent ← capture (replaceUses #[implicitUse, otherOrigin])
  ensure (independent.uses.countP (·.source == iris) == 2)
    "Dependency intents for distinct target origins must remain independent"

  let irisFacts := state.factRecords.filter (·.label == iris)
  for sources in #[irisNode.sources, irisNode.sources.reverse] do
    let mut composed : Environment.State := {}
    for doc in sources do
      let origin := doc.destination.realization.origin
      let facts := irisFacts.filter fun fact => fact.nativeAssociations.any (·.realization.origin == origin)
      let uses := irisNode.uses.filter fun use =>
        use.source.origin == origin
      let (next, _) ← obtain (composed.addNode iris origin { introduces := true, sources := #[doc], uses } facts)
      composed := next
    let (withProse, node) ← obtain (composed.addNode iris `iris_prose { sources := #[rocq, verso] } [])
    let snapshot ← capture { irisRaw with
      nodes := irisRaw.nodes.map fun (label, old) => (label, if label == iris then node else old)
      facts := (Capture.Raw.ofState withProse).facts ++ irisRaw.facts.filter (·.label != iris) }
    ensure (sources.all (fun source => (snapshot.verifiedDocstringBlocks? source.selectedDocumentKey).isSome) &&
      (snapshot.registry.realization? (rocq.destination.keyFor `statement)).isSome &&
      (snapshot.registry.realization? (verso.destination.keyFor `statement)).isSome)
      "Reversing registrations lost an own docstring or an alternative source"
    checkOrigins snapshot

  let chain := Name.mkSimple "n1b.chain"
  let some chainNode := state.inventory.get? chain | throwError "Missing translation chain"
  let original := proofContract chain `orig_pkg ``conLeche
  let translated := proofContract chain `holistic_pkg ``holistic
  let originalEndpoint : RealizationKey := ⟨chain, `orig_pkg, `lean, `statement⟩
  let hol : RealizationKey := ⟨chain, `hol_pkg, `hol, `statement⟩
  let holisticEndpoint : RealizationKey := ⟨chain, `holistic_pkg, `lean, `statement⟩
  let holSource : SourceData.SourceSelection := {
    destination := ⟨hol.base, some hol.role⟩
    document := ⟨Context.forSystem `hol `hol_pkg, "HolTheory.sml"⟩
    source := .unavailable "Synthetic fixture has no physical path"
    payload := .text "val conLeche = prove (T, trivial);" }
  let chainSnapshot ← capture { raw with
    nodes := #[(chain, { chainNode with sources := #[holSource] })]
    authored := #[{
      provenance := { id := `proofChain, moduleName := ← getMainModule, source := "translation chain" }
      project := `holistic_pkg
      authored := { translations := #[
        { key := .authored `hol_pkg `fromOriginal, source := #[originalEndpoint], target := #[hol] },
        { key := .authored `holistic_pkg `fromHol, source := #[hol], target := #[holisticEndpoint] }] } }] }
  let #[edge] := chainSnapshot.uses | throwError "Expected one intra-concept dependency"
  ensure (edge.sourceOrigin == some `holistic_pkg && edge.use.target == .reachedBase ⟨chain, `orig_pkg, `lean⟩ .complete &&
    edge.selected.toOption == some #[original] && (chainSnapshot.registry.resultForRequirement translated).complete &&
    chainSnapshot.registry.translations.size == 2 && (chainSnapshot.defaultGraphUses chain `proof).isEmpty)
    "The translation chain lost its directed cross-origin dependency or introduced a concept self-loop"
  let input := chainSnapshot.registry.contributions
  let cycle := { input with requirements := input.requirements.map fun record =>
    if record.value.key == original then
      { record with value.prerequisites := record.value.prerequisites.push translated }
    else record }
  let registry ← obtain (Translations.admit cycle)
  let blocked := registry.resultForRequirement original
  ensure (blocked.status == .blocked && blocked.blockedBy.contains original &&
    blocked.blockedBy.contains translated && (registry.resultForRequirement translated).status == .blocked)
    "A real cross-origin cycle must block both exact requirement keys"

  let boundLabel := Name.mkSimple "n1b.bound"
  let finLabel (suffix : String) := Name.mkSimple ("n1b.fin." ++ suffix)
  let finSnapshot ← capture { raw with
    nodes := raw.nodes.filter fun (label, _) => label == boundLabel || label.toString.contains "n1b.fin."
    authored := #[] }
  let boundContract : RequirementKey := .named (.declaration ⟨boundLabel, `n1b_fin, `lean, `implementation⟩
    ⟨Context.forSystem `lean `n1b_fin, (``bound).toString⟩) `implementation
  for (suffix, declaration, axes) in #[
      ("type", ``onlyType, #[`statement]), ("body", ``onlyBody, #[`proof]),
      ("both", ``both, #[`statement, `proof])] do
    let node := finLabel suffix
    let uses := finSnapshot.uses.filter (·.source == node)
    ensure (canonical (uses.map (·.axis)) == canonical axes &&
      uses.all (fun edge => edge.selected.toOption == some #[boundContract] &&
        edge.use.source == ⟨node, `n1b_fin, `lean, if edge.axis == `statement then `statement else `implementation⟩))
      s!"Wrong source axis or target contract for dependent data definition {suffix}"
    let object : ObjectKey := ⟨Context.forSystem `lean `n1b_fin, declaration.toString⟩
    let key (role : Name) : RequirementKey := .named (.declaration ⟨node, `n1b_fin, `lean, role⟩ object) role
    ensure ((finSnapshot.registry.requirement? (key `implementation)).any
        (·.prerequisites.contains (key `statement)))
      "The data implementation must require its own statement"

end N1bOrigins

namespace N1bOrigins

open Lean Elab Command Term Informal Realizations Validation

open Verso Verso.Genre.Manual in
#docs (Genre.Manual) packageOriginFixture "Declaration package origins" :=
:::::::
:::definition "n1b.packages" (lean := "Vir.nameKey, Verso.Output.Html.Markdown.attrText")
Both declarations are attached by this directive.
:::
:::::::

run_cmd liftTermElabM do
  let label := Name.mkSimple "n1b.packages"
  let some node ← Environment.getNodeInventory? label | throwError "Missing the cross-package directive"
  let env ← getEnv
  let project ← Environment.sourceProject
  let mut packages : Std.HashSet String := {}
  let mut bases : Std.HashSet RealizationBase := {}
  for association in node.nativeAssociations do
    let name := association.reference.requestName
    let some package := (env.getModuleIdxFor? name).bind env.getModulePackageByIdx?
      | throwError "Expected imported Lake package metadata for {name}"
    ensure (association.realization.origin == project &&
      association.realization.format == `lean && association.context == Context.forSystem `lean project)
      "A directive attachment to an unannotated foreign declaration must inherit the attaching project's logical origin"
    packages := packages.insert package
    bases := bases.insert association.realization
  ensure (packages.size == 2 && bases.size == 1 && node.nativeAssociations.size == 2)
    "Two unannotated foreign Lake packages attached by one directive must share one logical project base"

end N1bOrigins
