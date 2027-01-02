/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintProofLeanRefs
import VersoBlueprintTests.BlueprintProofLeanRefs.Provider

open Lean Informal
open Verso.VersoBlueprintTests.BlueprintProofLeanRefs

-- Both direct and transitive imports replay one identified record per producer.
-- Proof-only records remain proof-only; canonical duplicates keep both facets
-- and appear only once in the accepted declaration-to-label index.
/-- info: true -/
#guard_msgs in
#eval show CoreM Bool from do
  let state := Environment.informalExt.getState (← getEnv)
  let label := Name.mkSimple "proof.imported.crossFacet"
  let some node := state.inventory.get? label | return false
  let records := state.factRecords.filter (·.label == label)
  let proofOnly := state.factRecords.filter (·.label == Name.mkSimple "proof.imported.associations")
  let refs (record : Contributions.Record) (facet : Name) :=
    record.referencesAt ⟨record.label, `blueprintFixtures, `lean⟩ ⟨some `lean, `blueprintFixtures⟩ facet
  return records.length == 2 &&
    (records.filter fun r => !(refs r `statement).isEmpty && (refs r `proof).isEmpty).length == 1 &&
    (records.filter fun r => (refs r `statement).isEmpty && !(refs r `proof).isEmpty).length == 1 &&
    proofOnly.length == 2 && proofOnly.all (fun r => (refs r `statement).isEmpty && !(refs r `proof).isEmpty) &&
    (node.nativeRefsOn `statement).map (·.requestName) == #[``Provider.crossFacetProof] &&
    (node.nativeRefsOn `proof).map (·.requestName) == #[``Provider.crossFacetProof] &&
    node.leanDecls == #[``Provider.crossFacetProof] &&
    state.leanNameLabels.getD ``Provider.crossFacetProof #[] == #[⟨label, `blueprintFixtures, `lean⟩] &&
    node.associatedExternalRefs.size == 1

/-- info: true -/
#guard_msgs in
#eval show CoreM Bool from do
  let some node ← Environment.getNodeInventory? (Name.mkSimple "proof.imported.associations")
    | return false
  return node.leanDecls == #[``Provider.firstProof, ``Provider.secondProof] &&
    (← Environment.attachmentsForLeanDecl ``Provider.firstProof).map (·.node) == #[Name.mkSimple "proof.imported.associations"] &&
    (← Environment.attachmentsForLeanDecl ``Provider.secondProof).map (·.node) == #[Name.mkSimple "proof.imported.associations"] &&
    (node.nativeRefsOn `proof).map (·.requestName) == #[``Provider.firstProof, ``Provider.secondProof]

/-- info: true -/
#guard_msgs in
#eval show CoreM Bool from do
  let some node ← Environment.getNodeInventory? (Name.mkSimple "proof.imported.repeated")
    | return false
  let labels := (← Environment.attachmentsForLeanDecl ``Provider.admittedProof).map (·.node)
  return node.leanDecls == #[``Provider.admittedProof] &&
    (node.nativeRefsOn `proof).size == 1 &&
    node.associatedExternalRefs[0]!.provedStatus.any (·.isIncomplete) &&
    labels.size == 1 && labels.contains (Name.mkSimple "proof.imported.repeated")

/-- info: true -/
#guard_msgs in
#eval show CoreM Bool from do
  let label := Name.mkSimple "proof.inline.overlap"
  return (← Environment.getNodeInventory? label).isNone &&
    !(← Environment.attachmentsForLeanDecl ``Provider.admittedProof).any (·.node == label)
