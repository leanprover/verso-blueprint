/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprintTests.Blueprint.Support
import VersoBlueprintTests.BlueprintNativeFixture

open Lean Verso Genre Manual Informal

namespace Verso.VersoBlueprintTests.ReferenceNameAdmission

/-- A two-level hygienic suffix whose one-pass erased key still changes. -/
def malformedCanonical : Name :=
  let stem := Name.str (Name.str (Name.mkSimple "unstable") "_@") "_hyg"
  Name.str (Name.str stem "_@") "_hyg"

def testFact (label : Name) (site : Nat) (ref : Data.ExternalRef) (facet : Name := `statement) :
    Contributions.Record := {
  id := { moduleName := `ReferenceNameAdmission, producer := `test, subject := label, site, slot := 0 }
  label
  nativeAssociations := BlueprintNativeFixture.associations label facet #[ref]
  priority := none
  source := none }

/-- Relevant committed producer fields, compared independently of their Repr. -/
def sameProducerNodes (before after : Environment.State) : Bool :=
  #[`checked_attribute, `checked_directive].all fun label =>
    match before.inventory.get? label, after.inventory.get? label with
    | some previous, some current =>
      previous.nativeAssociations == current.nativeAssociations &&
        previous.uses == current.uses &&
        previous.leanDecls == current.leanDecls && previous.tags == current.tags &&
        previous.priority == current.priority && previous.count == current.count
    | _, _ => false

@[blueprint "checked_attribute"]
theorem checkedAttribute : True := True.intro

#docs (Manual) checkedDirectives "Checked producer names" :=
:::::::
:::lemma_ "checked_directive" (lean := "Nat.add_assoc")
A real statement association.
:::
:::proof "checked_directive" (lean := "Nat.add_comm")
A real proof association.
:::
:::::::

-- Actual producer output is accepted without supplying a naming premise.
-- All selected facets and the attribute record pass the production gate.
run_cmd do
  let state := Environment.informalExt.getState (← getEnv)
  let records := state.factRecords.reverse
  let some attributeNode := state.inventory.get? `checked_attribute
    | throwError "Attribute producer was rejected"
  let some directiveNode := state.inventory.get? `checked_directive
    | throwError "Directive producer was rejected"
  unless attributeNode.leanDecls.contains
      `Verso.VersoBlueprintTests.ReferenceNameAdmission.checkedAttribute &&
      (directiveNode.nativeRefsOn `statement).size == 1 && (directiveNode.nativeRefsOn `proof).size == 1 &&
      directiveNode.leanDecls.contains `Nat.add_assoc && directiveNode.leanDecls.contains `Nat.add_comm &&
      (NodeAssembly.referenceNameErrors `checked_attribute records).isEmpty &&
      (NodeAssembly.referenceNameErrors `checked_directive records).isEmpty do
    throwError "Real producer snapshots did not pass checked name admission"

-- Rejection is atomic for present/missing observations on either facet. The
-- guarded Boolean ensures unexpected errors cannot pass by being dropped.
/-- info: true -/
#guard_msgs (drop error, info) in
#eval show CoreM Bool from do
  for facet in #[`statement, `proof, `implementation] do
    for present in #[false, true] do
      let before := Environment.informalExt.getState (← getEnv)
      let bad : Data.ExternalRef := {
        written := malformedCanonical, binding? := if present then some { canonical := malformedCanonical } else none }
      let fact := testFact `checked_local_bad 20 bad facet
      let .error errors := NodeAssembly.assemble `checked_local_bad
          #[{ tags := #["must-not-leak"] }] [fact]
        | return false
      unless errors.any (·.contains "hidden Lean name") do return false
      let accepted ← Environment.contributeRecord fact { tags := #["must-not-leak"] }
      let after := Environment.informalExt.getState (← getEnv)
      unless accepted.isNone && after.factRecords == before.factRecords &&
          after.localFactRecords == before.localFactRecords && after.nextCount == before.nextCount &&
          after.leanNameLabels.toList == before.leanNameLabels.toList &&
          !after.inventory.contains `checked_local_bad && !after.nodeRegistrations.contains `checked_local_bad &&
          sameProducerNodes before after do return false
  return true

-- A colliding malformed variant must retain the existing identity diagnostics,
-- rather than being dropped or preempted by the later name check.
#guard
  let bad : Data.ExternalRef := { written := malformedCanonical, binding? := some { canonical := malformedCanonical } }
  let fact := testFact `checked_collision 30 bad
  match NodeAssembly.assemble `checked_collision #[] [fact, { fact with priority := some "changed" }] with
  | .ok _ => false
  | .error errors => errors.any (·.contains "conflicting contribution identity") &&
      !errors.any (·.contains "hidden Lean name")

-- Destination and name diagnostics are both retained, with destination errors
-- first. Neither check changes collision/priority rejection precedence above.
#guard
  let bad : Data.ExternalRef := { written := malformedCanonical, binding? := some { canonical := malformedCanonical } }
  let fact := testFact `checked_both_invalid 35 bad `implementation
  let fact := { fact with nativeAssociations := fact.nativeAssociations.map fun association =>
    { association with context := ⟨some `rust, `blueprintFixtures⟩ } }
  match NodeAssembly.assemble `checked_both_invalid #[] [fact] with
  | .ok _ => false
  | .error errors => errors[0]?.any (·.contains "wrong-native-context") &&
      errors.any (·.contains "hidden Lean name")

-- Simulate raw evidence exported by an external/older producer. This deliberate
-- test-only state injection bypasses local registration so the import boundary
-- must check again. The full malformed record remains in the exported evidence.
run_cmd do
  let good := testFact `checked_imported_bad 40 (Data.ExternalRef.ofName `Nat.add_assoc)
  let some _ ← Environment.contributeRecord good { tags := #["exported"] }
    | throwError "Valid import fixture seed was rejected"
  let bad := testFact `checked_imported_bad 41 {
    written := malformedCanonical, binding? := none } `implementation
  Environment.modify fun state => { state with
    factRecords := Contributions.collector.insert bad state.factRecords
    localFactRecords := Contributions.collector.insert bad state.localFactRecords }

end Verso.VersoBlueprintTests.ReferenceNameAdmission

-- Even a raw Lean caller bypassing authoring cannot silently relabel
-- the scoped declaration or borrow its status for the public one.
#guard
  let hiddenName := Lean.addMacroScope `M `exampleName 42
  let a := (Data.ExternalRef.ofName hiddenName).withStatus (some (.incomplete {}))
  let b := (Data.ExternalRef.ofName `exampleName).withStatus (some .proved)
  let refs := Data.ExternalRef.mergeSnapshots #[a] #[b]
  refs.map (·.boundName?) == #[some hiddenName, some `exampleName] &&
    refs.map (·.provedStatus) == #[a.provedStatus, b.provedStatus]
