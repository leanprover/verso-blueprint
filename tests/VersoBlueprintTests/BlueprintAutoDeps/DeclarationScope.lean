/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint
import VersoBlueprint.Realizations.Assessment
import VersoBlueprint.Vbp.Frontier
import VersoBlueprint.Informal.RealizationDisplay

open Lean Elab Command Term Informal Realizations Validation Translations
namespace DeclarationScope

set_option verso.blueprint.project "Scope"
set_option verso.blueprint.standardPolicy false

-- Neither direction actually needs the proof which points back.
@[blueprint "left"] theorem leftBase : True := True.intro
@[blueprint "right"] theorem rightBase : True := True.intro
@[blueprint "left" (autoDeps := true)] theorem leftUser : True := rightBase
@[blueprint "right" (autoDeps := true)] theorem rightUser : True := leftBase

-- All proofs are locally valid. Only an explicit Blueprint prerequisite is missing.
@[blueprint "source" (proofUses := ["absent"])] theorem provider : True := True.intro
@[blueprint "siblings" (autoDeps := true)] theorem intermediate : True := provider
@[blueprint "siblings" (autoDeps := true)] theorem consumer : True := intermediate
@[blueprint "siblings" (autoDeps := true)] theorem independent : True := True.intro
@[blueprint "outside" (autoDeps := true)] theorem downstream : True := consumer
@[blueprint "outside" (autoDeps := true)] theorem clear : True := independent
@[blueprint "filtered" (autoDeps := true) (proofUses := [-provider])]
theorem excluded : True := provider
@[blueprint "filtered" (autoDeps := true)] theorem included : True := provider

-- An explicitly authored use covers the whole group even when inference
-- reaches only its successful member.
@[blueprint "manual" (autoDeps := true) (proofUses := ["siblings"])]
theorem overlapping : True := independent
@[blueprint "manual"] theorem other : True := True.intro

-- The only path from the client to a repair crosses a hidden sibling edge.
@[blueprint "work"] theorem unfinished : True := by sorry
@[blueprint "chain" (autoDeps := true)] theorem first : True := unfinished
@[blueprint "chain" (autoDeps := true)] theorem second : True := first
@[blueprint "chain"] theorem unrelated : True := True.intro
@[blueprint "client" (autoDeps := true)] theorem needsWork : True := second
@[blueprint "ready" (autoDeps := true)] theorem ready : True := unrelated

private def contract (role node decl : Name) : RequirementKey :=
  .named (.declaration ⟨node, `Scope, `lean, role⟩ ⟨.forSystem `lean `Scope, decl.toString⟩) role

private def proof := contract `proof

private def check (ok : Bool) (message : String) : TermElabM Unit :=
  unless ok do throwError message

run_cmd liftTermElabM do
  let .ok snapshot ← Assessment.run | throwError "Could not assess scoped dependencies"
  let r := snapshot.registry
  let complete (k : RequirementKey) := (r.resultForRequirement k).complete
  let requires (k t : RequirementKey) := (r.requirement? k).any (·.prerequisites.contains t)
  let a := proof `left ``leftUser
  let b := proof `right ``rightUser
  check (complete a && complete b && requires a (proof `right ``rightBase) &&
    requires b (proof `left ``leftBase) && !requires a b && !requires b a)
    "Grouping two independent uses introduced a proof cycle"
  let blocked := proof `siblings ``intermediate
  let internal := proof `siblings ``consumer
  let free := proof `siblings ``independent
  let external := proof `outside ``downstream
  let unaffected := proof `outside ``clear
  check (requires internal blocked && requires external internal && !requires external blocked &&
    !complete internal && !complete external && complete free && complete unaffected &&
    requires unaffected free && !requires unaffected internal)
    "An internal use must block its actual dependents and leave its siblings independent"
  check (!(snapshot.uses.any fun e => e.source == `siblings && e.reference.label == `siblings) &&
    snapshot.uses.any (fun e => e.source == `outside && e.requirements == canonical #[internal, free]))
    "Hide self arrows and expose the union of the actually selected contracts"
  let (_, saved, _) := snapshot.completionWithFrontier
  check (saved.requirements.any (fun row => row.key == internal && row.prerequisites.contains blocked) &&
    saved.uses.any (fun edge => edge.source.node == `outside &&
      edge.resolutionOutcome.requirements == canonical #[internal, free]))
    "Saving the frontier lost the internal prerequisite or widened the visible edge"
  check (complete (proof `filtered ``excluded) && !complete (proof `filtered ``included))
    "One site's exclusion must not change its sibling's selection"
  for decl in #[``overlapping, ``other] do
    let k := proof `manual decl
    check (!complete k && #[blocked, internal, free].all (requires k))
      "An inferred overlap narrowed an authored dependency"

  let query := VersoBlueprint.Vbp.Navigation.prepare { frontier := saved }
  let paths (node : Name) := query.reachableActions? ⟨node, `Scope, `lean, `proof⟩
  check ((paths `client).any fun routes => routes.any fun route =>
    route.action == .finishNative (proof `work ``unfinished) &&
    route.path.any fun step => step.source == .requirement (proof `chain ``second) &&
      step.target == .requirement (proof `chain ``first))
    "The saved site must retain the path through the same-label prerequisite"
  check ((paths `ready).any (·.isEmpty))
    "A use of an independent declaration exposed a repair on a sibling"


-- Recursive occurrences are part of the inductive definition. An external
-- field of either type is an input to the whole family, even in direct mode.
mutual
  inductive Tree where
  | leaf | branch (xs : Forest)
  inductive Forest where
  | nil | cons (x : Tree) (xs : Forest)
end
attribute [blueprint "trees" (autoDeps := true)] Tree Forest

@[blueprint "payload" (proofUses := ["absent"])] def Payload := Nat
mutual
  inductive ExprTree where
  | branch (xs : ExprForest)
  inductive ExprForest where
  | nil | cons (n : Payload) (x : ExprTree) (xs : ExprForest)
end
section
set_option verso.blueprint.autoDeps.expandUntagged false
attribute [blueprint "exprs" (autoDeps := true)] ExprTree
attribute [blueprint "forests" (autoDeps := true)] ExprForest
end

@[blueprint "mixed"] private theorem original : True := True.intro
@[blueprint "mixed"] def sibling : Nat := 7
@[blueprint "privateUse" (autoDeps := true)] private theorem caller : True := original
@[blueprint "overlap" (autoDeps := true) (proofUses := ["mixed"])]
theorem withManual : True := original
@[blueprint "typed" (autoDeps := true)] def typed : Fin (sibling + 1) := ⟨0, Nat.zero_lt_succ _⟩
@[blueprint "typed" (autoDeps := true)] def untouched : Nat := 0
@[blueprint "propSource" (autoDeps := true)] def condition : Prop := sibling = 7
@[blueprint "siblings" (autoDeps := true) (proofUses := [-intermediate])]
theorem excludeSelf : True := consumer
@[blueprint "siblings" (autoDeps := true) (proofUses := [-"siblings"])]
theorem excludeLabel : True := consumer

theorem metaProof : True := True.intro

set_option doc.verso true in
open Verso Verso.Genre.Manual in
#docs (Genre.Manual) automaticMetadata "Explicit selectors" :=
:::::::
:::theorem "metadata" (lean := "metaProof") (autoDeps := true) (uses := "mixed") (uses_origin := "automatic")
An explicit use annotated automatic.
:::

:::theorem "inlineProvider"
Inline provider.
:::

```lean "inlineProvider"
theorem providedInline : True := True.intro
```
:::::::

@[blueprint "inlineUser" (autoDeps := true)] theorem usesInline : True := providedInline
@[blueprint "metadata"] theorem secondProvider : True := True.intro
@[blueprint "externalUser" (autoDeps := true)] theorem usesExternal : True := metaProof

run_cmd liftTermElabM do
  let .ok snapshot ← Assessment.run | throwError "Could not assess inductive families"
  let r := snapshot.registry
  let complete (k : RequirementKey) := (r.resultForRequirement k).complete
  let requires (k t : RequirementKey) := (r.requirement? k).any (·.prerequisites.contains t)
  let impl := contract `implementation
  let stmt := contract `statement
  for decl in #[``Tree, ``Forest] do
    check (complete (impl `trees decl)) "Structural recursion created a Blueprint cycle"
  let t := impl `exprs ``ExprTree
  let f := impl `forests ``ExprForest
  for k in #[t, f] do
    check (!complete k && requires k (impl `payload ``Payload) &&
      !requires k t && !requires k f)
      "A mutual family must retain the other member's external constructor inputs"
  let data := impl `mixed ``sibling
  let theoremKey := proof `mixed ``original
  let owner := proof `privateUse ``caller
  check (requires owner theoremKey && !requires owner data && complete owner)
    "The private declaration was widened to its sibling"
  check (requires (stmt `typed ``typed) data && !requires (stmt `typed ``untouched) data &&
      requires (stmt `propSource ``condition) data)
    "Type and proposition-body hits must select the reached implementation"
  let manual := proof `overlap ``withManual
  let (_, saved, _) := snapshot.completionWithFrontier
  let rows := saved.uses.filter (·.source.node == `overlap)
  check (requires manual theoremKey && requires manual data && rows.size == 1 &&
    rows.all (fun e => e.origin == .manual && e.resolutionOutcome.requirements == canonical #[data, theoremKey]))
    "An explicit mixed-base use must keep both contracts on one manual row"
  let metaRows := saved.uses.filter (·.source.node == `metadata)
  check (metaRows.size == 1 && metaRows.all (fun e =>
      e.source.format == `verso && e.origin == .automatic &&
      e.selectedTargets == #[⟨`mixed, `Scope, `lean, `statement⟩]) &&
      !requires (stmt `metadata ``metaProof) data)
    "Explicit prose tagged automatic must remain a citation on its authored source"
  for decl in #[``excludeSelf, ``excludeLabel] do
    check (complete (proof `siblings decl)) "An exclusion must apply to the entire selected base"
  check (requires (proof `inlineUser ``usesInline) (proof `inlineProvider ``providedInline))
    "The inline association was not admitted as an ordinary native owner"
  let usingExternal := proof `externalUser ``usesExternal
  check (requires usingExternal (proof `metadata ``metaProof) &&
      !requires usingExternal (proof `metadata ``secondProvider))
    "An external Lean association must preserve its exact native target"

-- Assess saved reviews against the actual selected prerequisites. One
-- review follows the proof's dependencies, the other only its own subject.
private def reviewContracts (r : Registry) (key : RequirementKey) : TermElabM Registry := do
  let some proofCheck := r.requirement? key | throwError "Missing proof to review"
  let reviews := #[`dependent, `standalone].map fun name => ({
    provenance := { id := name, moduleName := `Scope }
    value := {
      key := .named key.subject name, expected := .review `test `MockReviewer
      prerequisites := if name == `dependent then proofCheck.prerequisites else #[] }
    } : Contribution Requirement)
  let input := r.contributions
  let .ok registry := admit { input with requirements := input.requirements ++ reviews }
    | throwError "Could not admit review controls"
  return registry

-- Replay the typed handoff at the collector boundary. A provider can be
-- unavailable without changing any of the other declarations in the group.
set_option maxHeartbeats 800000 in
run_cmd liftTermElabM do
  let .ok facts ← Capture.collect (Capture.Raw.ofState (← Informal.Environment.resolvedState))
    | throwError "Failed to capture replay controls"
  let replay (change : SourceData.InferredUse → SourceData.InferredUse) : TermElabM Assessment.Snapshot := do
    let uses := facts.uses.map fun batch => { batch with inferred := batch.inferred.map change }
    match Elaboration.evaluate { facts with uses } with
    | .error issues => throwError "A scoped failure aborted assessment: {repr issues}"
    | .ok snapshot => pure snapshot
  let before ← replay id
  let manual := RequirementKey.named (proof `overlap ``withManual).subject `proof.dependencySelection
  let withoutOverlap := facts.uses.map fun batch =>
    { batch with inferred := batch.inferred.filter (·.owner != ``withManual) }
  let .ok alone := Elaboration.evaluate { facts with uses := withoutOverlap }
    | throwError "Could not select the authored use alone"
  check ((before.registry.bindingFor manual).isSome &&
    before.registry.bindingFor manual == alone.registry.bindingFor manual)
    "An already covered inference changed the selection binding"
  let tagged := facts.uses.map fun batch =>
    { batch with authored := batch.authored.map fun use => { use with origin := .automatic } }
  let .ok taggedSnapshot := Elaboration.evaluate { facts with uses := tagged }
    | throwError "Could not select the explicit native metadata"
  check ((taggedSnapshot.registry.requirement? (proof `manual ``other)).any
    (·.prerequisites.contains (proof `siblings ``consumer)))
    "An origin tag narrowed an explicit native selector to the inferred declaration"
  let affected := proof `siblings ``consumer
  let moved ← replay fun hit =>
    if hit.owner == ``consumer then { hit with reached := ``independent } else hit
  let old ← reviewContracts before.registry affected
  let current ← reviewContracts moved.registry affected
  for name in #[`dependent, `standalone] do
    let key := RequirementKey.named affected.subject name
    let some binding := old.bindingFor key | throwError "Missing original review binding"
    let some updated := current.bindingFor key | throwError "Missing updated review binding"
    let some request := current.requirement? key | throwError "Missing review contract"
    let saved : Evidence := {
      id := name, requirement := key, binding
      observation := .review { criterion := `test, reviewer := `MockReviewer, outcome := .passed } }
    let expected := if name == `dependent then some DiagnosticCode.staleContent else none
    check (saved.mismatch? request updated == expected)
      "Only a review selecting the changed prerequisites should go stale"
  let lost ← replay fun hit =>
    if hit.owner == ``consumer then { hit with reached := `absentSibling }
    else if hit.owner == ``caller then { hit with owner := `missingOwner }
    else hit
  check (lost.sourceDiagnostics.nodes.any fun (label, issue) =>
    label == `privateUse && issue.code == DiagnosticCode.missingUseRealization)
    "An unavailable source must produce a local diagnostic"
  let gate := RequirementKey.named affected.subject `proof.dependencySelection
  let unaffected := proof `siblings ``independent
  let prior := before.registry.bindingFor unaffected
  check (prior.isSome && lost.registry.bindingFor unaffected == prior &&
    before.registry.bindingFor gate != lost.registry.bindingFor gate)
    "Changing a selection must preserve the independent sibling's binding"
  let (_, frontier, _) := lost.completionWithFrontier
  check (frontier.requirements.any fun row => row.key == affected && row.blockedBy.contains gate)
    "A failed internal selection must remain an explicit blocker"
  let node := (Informal.RealizationDisplay.Index.ofRecords frontier.toRecords).node `siblings
  check (node.prerequisites.any fun req => req.ref.key == gate && req.reasons.any fun reason =>
    reason.code == DiagnosticCode.unavailableNativeContract && reason.node == "siblings")
    "The saved display lost the reason for the hidden prerequisite"

end DeclarationScope
