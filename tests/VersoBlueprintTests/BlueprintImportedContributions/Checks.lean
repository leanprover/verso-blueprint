/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint

open Lean Informal

namespace ImportedContributions

def completeNode (withAttachment : Bool) : CoreM Bool := do
  let state := Environment.informalExt.getState (← getEnv)
  let some node ← Environment.getNodeInventory? `key_theorem | return false
  let some statement := node.proseView `blueprintFixtures `verso `statement | return false
  let some proof := node.proseView `blueprintFixtures `verso `proof | return false
  let labels := (← Environment.attachmentsForLeanDecl `ImportedContributions.attachedTheorem).map (·.node)
  return state.importedConflicts.isEmpty && state.nodeRegistrations.all (fun _ pending => pending.localRegistrations.isEmpty) &&
    state.inventory.size == 3 && node.kind == .theorem && node.count == 3 &&
    statement.hasBody && proof.hasBody &&
    node.usesOn `statement == #[{ label := `statement_dep }] &&
    node.usesOn `proof == #[{ label := `proof_dep, intent := .technical }] &&
    node.parent == some `split_group && node.owner == some `split_author &&
    node.priority == some "high" && node.tags == #["statement", "proof"] &&
    node.hasAssociatedCode == withAttachment &&
    labels == (if withAttachment then #[`key_theorem] else #[])

end ImportedContributions
