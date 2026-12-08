/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.NodeAssembly.Laws
import VersoBlueprintTests.BlueprintNativeFixture

open Lean Informal.Data Informal.Contributions
namespace VersoBlueprintTests.BlueprintContributions

private def a : Record := {
  id := ⟨`A, `blueprint.attribute, `declA, 10, 0⟩
  label := `shared
  nativeAssociations := BlueprintNativeFixture.associations `shared `statement #[ExternalRef.ofName `declA .blueprintAttr]
  priority := none
  source := some { path := "A.lean", range := default }
}
private def b : Record := {
  id := ⟨`B, `blueprint.attribute, `declB, 20, 0⟩
  label := `shared
  nativeAssociations := BlueprintNativeFixture.associations `shared `statement #[ExternalRef.ofName `declB .blueprintAttr]
  priority := none
  source := some { path := "B.lean", range := default }
}
private def c : Record := { b with id := ⟨`C, `blueprint.attribute, `declC, 30, 0⟩ }

private def sameMembers [BEq α] (xs ys : List α) : Bool :=
  xs.all ys.contains && ys.all xs.contains

private def accepts (label : Label) (rs : List Record) (decls : List Name)
    (priority : Option String) (supports : List Record) : Bool :=
  match resolve label rs with
  | .error _ => false
  | .ok v => sameMembers v.declarations decls && v.priority == priority &&
      sameMembers v.supports supports

private def sameBuckets [BEq α] (xs ys : List (α × List Record)) : Bool :=
  xs.length == ys.length && xs.all fun (key, values) =>
    ys.any fun (expectedKey, expectedValues) => key == expectedKey && sameMembers values expectedValues

private def rejects (label : Label) (rs : List Record)
    (collisions : List (ContributionId × List Record))
    (priorities : List (String × List Record)) : Bool :=
  match resolve label rs with
  | .ok _ => false
  | .error d => sameBuckets d.collisions collisions && sameBuckets d.priorityConflict priorities

-- Positive #462: both independent producers survive either import order/replay.
#guard accepts `shared [a, b] [`declA, `declB] none [a, b]
#guard accepts `shared [b, a] [`declA, `declB] none [a, b]
#guard accepts `shared [a, b, a] [`declA, `declB] none [a, b]
#guard (collector.collect [a, b, a]).length == 2
#guard sameMembers (collector.batches [a] [[b], [a, b]]) [a, b]
#guard accepts `empty [] [] none []

-- A universal specialization, not only evaluation of the two concrete orders.
theorem issue462_positive (rs : List Record) (h : List.Perm rs [a, b]) :
    ∃ v, resolve `shared rs = .ok v ∧
      (∀ d, d ∈ v.declarations ↔ d = `declA ∨ d = `declB) ∧
      v.priority = none ∧ EvidenceEq v.supports [a, b] := by
  obtain ⟨v, hv, hd, hp, hs⟩ := independentAssociations a b `shared
    (by decide) rfl rfl rfl rfl rs h
  refine ⟨v, hv, ?_, hp, hs⟩
  intro d
  rw [hd]
  have ea : (`declA : Name).eraseMacroScopes = `declA := rfl
  have eb : (`declB : Name).eraseMacroScopes = `declB := rfl
  simp [Association, Record.allReferences, BlueprintNativeFixture.associations, a, b, ExternalRef.ofName, ea, eb] <;> simp only [eq_comm]
  constructor
  · intro h
    exact h.imp And.right And.right
  · intro h
    exact h.imp (fun h => ⟨rfl, h⟩) (fun h => ⟨rfl, h⟩)

private def lowA := { a with priority := some "low" }
private def lowB := { b with priority := some "low" }
private def highB := { b with priority := some "high" }
private def mediumC := { c with priority := some "medium" }
#guard rejects `shared [lowA, lowB, b] [(b.id, [lowB, b])] []
-- Different IDs can agree on a scalar; absent claims add no competing value.
#guard accepts `shared [lowA, b] [`declA, `declB] (some "low") [lowA, b]
#guard accepts `shared [lowA, lowB] [`declA, `declB] (some "low") [lowA, lowB]
#guard rejects `shared [lowA, highB, mediumC] []
  [("low", [lowA]), ("high", [highB]), ("medium", [mediumC])]
#guard rejects `shared [mediumC, highB, lowA] []
  [("low", [lowA]), ("high", [highB]), ("medium", [mediumC])]

-- Same ID/different record preserves all variants and all scalar conflicts.
#guard rejects `shared [a, lowA, highB] [(a.id, [a, lowA])]
  [("low", [lowA]), ("high", [highB])]
#guard rejects `shared [highB, lowA, a] [(a.id, [a, lowA])]
  [("low", [lowA]), ("high", [highB])]
#guard (collector.collect [a, lowA, a]).length == 2
private def otherA := { a with label := `other }
#guard rejects `shared [a, otherA] [(a.id, [a, otherA])] []
#guard rejects `other [otherA, a] [(a.id, [a, otherA])] []
#guard accepts `unrelated [otherA, a] [] none []

-- Complete snapshot differences are not collapsed to declaration-name equality.
private def snapshotA := { a with nativeAssociations := BlueprintNativeFixture.associations `shared `statement #[{
  (ExternalRef.ofName `declA .blueprintAttr) with
  provedStatus := some (.incomplete { knownSorry := #[{ location := .proof }] })
  provenance := .inWorkspace `A "formalization.lean"
  render := .ok { html := "proof with sorry", hoverPayloads := #[⟨7, "type info"⟩] }
}] }
#guard rejects `shared [a, snapshotA] [(a.id, [a, snapshotA])] []
-- Different contribution IDs retain BOTH snapshots as support. Status arbitration
-- is outside this resolver's guarantee; membership is still exactly declA.
private def independentSnapshotA := { snapshotA with id := c.id }
#guard accepts `shared [a, independentSnapshotA] [`declA] none [a, independentSnapshotA]

-- Proof-only identified evidence establishes normal declaration membership.
private def proofA : Record := { a with
  id := ⟨`Proof, `blueprint.directive, `declA, 0, 0⟩
  nativeAssociations := BlueprintNativeFixture.associations `shared `proof a.allReferences }
#guard accepts `shared [proofA] [`declA] none [proofA]
#guard accepts `shared [a, proofA, a, proofA] [`declA] none [a, proofA]
-- Moving a snapshot to another facet changes the record; it is not exact replay.
#guard rejects `shared [a, { proofA with id := a.id }]
  [(a.id, [a, { proofA with id := a.id }])] []
#guard match Informal.NodeAssembly.assemble `shared #[] [proofA] with
  | .error _ => false
  | .ok assembled => (assembled.node.nativeRefsOn `statement).isEmpty &&
      assembled.node.nativeRefsOn `proof == a.allReferences &&
      assembled.node.leanDecls == #[`declA]

-- Production assembly preserves both status axes across identified statement
-- and proof-facet associations of the same declaration, in either order/replay.
private def unverifiedRef : ExternalRef := {
  (ExternalRef.ofName `declA .directiveLean) with
  provedStatus := some (.incomplete { unverified := #[{
    location := .statement, declaration := `declA, reason := .bodyUnavailable }] }) }
private def unverifiedProof : Record := { proofA with nativeAssociations := BlueprintNativeFixture.associations `shared `proof #[unverifiedRef] }
#guard [[snapshotA, unverifiedProof], [unverifiedProof, snapshotA],
    collector.collect [snapshotA, unverifiedProof, snapshotA, unverifiedProof]].all fun records =>
  match Informal.NodeAssembly.assemble `shared #[] records with
  | .error _ => false
  | .ok assembled =>
    (assembled.node.nativeRefsOn `statement).size == 1 &&
    (assembled.node.nativeRefsOn `proof).size == 1 &&
    assembled.node.leanDecls == #[`declA] &&
    match assembled.node.associatedExternalRefs[0]!.provedStatus with
    | some (.incomplete info) => info.knownSorry.size == 1 && info.unverified.size == 1
    | _ => false

-- Collision diagnostics name only the changed snapshot fields, including a
-- render-content difference without embedding the rendered HTML itself.
private def diagnosticSnapshotA : Record := { a with
  nativeAssociations := BlueprintNativeFixture.associations `shared `statement #[{ (ExternalRef.ofName `declA .directiveLean) with
    present := false
    provedStatus := some (.incomplete { knownSorry := #[{ location := .proof }] })
    provenance := .outWorkspace `Snapshot "snapshot.lean"
    sourceHref? := some "https://example.invalid/snapshot"
    render := .ok { html := "diagnostic HTML must stay out of the message", hoverPayloads := #[] } }]
  source := some { path := "Snapshot.lean", range := default } }

private def collisionMessagesFor (records : List Record) : Array String :=
  match Informal.NodeAssembly.assemble `shared #[] records with
  | .ok _ => #[]
  | .error messages => messages

#guard match Informal.NodeAssembly.assemble `shared #[] [a, diagnosticSnapshotA] with
  | .ok _ => false
  | .error messages =>
    messages.size == 3 && messages[1]? != messages[2]? &&
      messages.any (·.contains "origin (") &&
      messages.any (·.contains "presence (") &&
      messages.any (·.contains "registration source") &&
      messages.any (·.contains "source metadata") &&
      messages.any (·.contains "status (") &&
      messages.any (·.contains "render differs (") &&
      !messages.any (·.contains "diagnostic HTML must stay out of the message")

-- Formatting says only how many sorry locations were observed, so the typed
-- snapshot comparison must run before that lossy diagnostic projection.
private def differentSorryLocationSnapshotA : Record := { snapshotA with
  nativeAssociations := BlueprintNativeFixture.associations `shared `statement #[{ snapshotA.allReferences[0]! with
    provedStatus := some (.incomplete { knownSorry := #[{ location := .statement }] }) }] }
#guard let messages := collisionMessagesFor [snapshotA, differentSorryLocationSnapshotA]
  messages.any (·.contains "status (incomplete(known-sorry=1, unverified=0) → incomplete(known-sorry=1, unverified=0))")
#guard collisionMessagesFor [a, diagnosticSnapshotA] ==
  collisionMessagesFor [diagnosticSnapshotA, a]

-- Ordering uses complete evidence even when only equal-length rendered bodies differ.
private def renderOnlySnapshotA : Record := { a with
  nativeAssociations := BlueprintNativeFixture.associations `shared `statement #[{ (ExternalRef.ofName `declA .blueprintAttr) with
    render := .ok { html := "same-length-A", hoverPayloads := #[] } }] }
private def renderOnlySnapshotB : Record := { renderOnlySnapshotA with
  nativeAssociations := BlueprintNativeFixture.associations `shared `statement #[{ (ExternalRef.ofName `declA .blueprintAttr) with
    render := .ok { html := "same-length-B", hoverPayloads := #[] } }] }
#guard collisionMessagesFor [renderOnlySnapshotA, renderOnlySnapshotB] ==
  collisionMessagesFor [renderOnlySnapshotB, renderOnlySnapshotA]
#guard let messages := collisionMessagesFor [renderOnlySnapshotA, renderOnlySnapshotB]
  messages.any (·.contains "render differs (ok → ok)") &&
    !messages.any (·.contains "same-length-A") &&
    !messages.any (·.contains "same-length-B")

private def missingB := { b with nativeAssociations := BlueprintNativeFixture.associations `shared `statement #[{ (ExternalRef.ofName `declB) with present := false }] }
#guard accepts `shared [a, missingB] [`declA] none [a, missingB]
#guard rejects `shared [missingB, b] [(b.id, [missingB, b])] []

-- The assembly capability follows every accepted support, rather than the
-- snapshot retained for the declaration. This reproduces the former reversal.
private def sameDeclDirective : Record := {
  id := ⟨`Directive, `blueprint.directive, `declA, 40, 0⟩
  label := `shared
  nativeAssociations := BlueprintNativeFixture.associations `shared `statement #[ExternalRef.ofName `declA .directiveLean]
  priority := none
  source := none
}

private def hasAttributeCapability (records : List Record) : Bool :=
  match Informal.NodeAssembly.assemble `shared #[] records with
  | .ok assembled => assembled.node.hasAttributeAssociations
  | .error _ => false

#guard hasAttributeCapability [a, sameDeclDirective]
#guard hasAttributeCapability [sameDeclDirective, a]
#guard hasAttributeCapability (collector.batches [] [[a], [sameDeclDirective, a]])

private def highA : Record := { a with priority := some "high" }
#guard match Informal.NodeAssembly.assemble `shared #[] [highA] with
  | .ok assembled => assembled.node.priority == some "high" &&
      assembled.view.priority == some "high"
  | .error _ => false

-- An implementation and a theorem at the same node independently own their
-- statement-axis references. A producer shorthand covers both exact owners.
#eval show IO Unit from do
  let roleUse (role : Name) (intent : UseIntent) : Informal.SourceData.UseDeclaration :=
    { node := `shared, owner := .realization `blueprintFixtures `lean (some role),
      axis := `statement, reference := { label := `dep, origin := .automatic, intent } }
  let statement := roleUse `statement .regular
  let implementation := roleUse `implementation .auxiliary
  let shorthand := { statement with owner := .realization `blueprintFixtures `lean none, reference := { statement.reference with intent := .technical } }
  let accepts := fun uses => (({} : NodeInventory).applyRegistrations `shared #[{ uses }]).isOk
  unless accepts #[statement, implementation] do
    throw <| IO.userError "Separate source owners lost their independent dependency intents"
  for exact in #[statement, implementation] do
    unless !(accepts #[shorthand, exact]) && !(accepts #[exact, shorthand]) do
      throw <| IO.userError "Shorthand and exact owner bypassed intent validation"

-- Payload reduction retains authored bodies, dependencies, and literate code.
#guard match ({} : NodeInventory).applyRegistrations `shared #[{
    sources := #[BlueprintNativeFixture.source `shared `blueprintFixtures (some `statement) `verso (.prose { sourceText := some "Fixture body", blocks := #[.para #[.text "Fixture body"]] }),
      BlueprintNativeFixture.source `shared `blueprintFixtures none `lean (.leanInline default)]
    uses := Informal.SourceData.usesFor `shared (.realization `blueprintFixtures `lean none) `statement #[{ label := `dependency }]
  }] with
  | .ok node => (node.proseView `blueprintFixtures `verso `statement).any (·.hasBody) &&
      node.usesOn `statement == #[{ label := `dependency }] && node.inlineCodes.size == 1
  | .error _ => false

-- Payload updates preserve the selected priority, facet references, and capability.
#guard match Informal.NodeAssembly.assemble `shared #[] [highA, proofA] with
  | .error _ => false
  | .ok assembled => match assembled.node.applyRegistrations `shared #[{
      sources := #[BlueprintNativeFixture.source `shared `blueprintFixtures (some `statement) `verso (.prose { sourceText := some "Fixture body", blocks := #[.para #[.text "Fixture body"]] })]
      uses := Informal.SourceData.usesFor `shared (.realization `blueprintFixtures `lean none) `statement #[{ label := `dependency }]
    }] with
    | .error _ => false
    | .ok updated => updated.hasAttributeAssociations &&
        updated.priority == some "high" && updated.nativeRefsOn `statement == a.allReferences &&
        updated.nativeRefsOn `proof == proofA.allReferences &&
        (updated.proseView `blueprintFixtures `verso `statement).any (·.hasBody) &&
        updated.usesOn `statement == #[{ label := `dependency }]

end VersoBlueprintTests.BlueprintContributions
