/- Copyright (c) 2026 Lean FRO LLC. All rights reserved. Released under Apache 2.0 license. -/

import VersoBlueprintTests.BlueprintImportedContributions.CoherenceEqualA
import VersoBlueprintTests.BlueprintImportedContributions.CoherenceEqualB

open Lean Informal

/-- info: true -/
#guard_msgs in
#eval show CoreM Bool from do
  let some node ← Environment.getNodeInventory? `coherent_equal | return false
  let labelsA := (← Environment.attachmentsForLeanDecl `CoherenceEqualA.declaration).map (·.node)
  let labelsB := (← Environment.attachmentsForLeanDecl `CoherenceEqualB.declaration).map (·.node)
  return (← Environment.importedConflicts).isEmpty &&
    node.priority == some "high" &&
    (node.nativeRefsOn `statement).any (·.requestName == `CoherenceEqualA.declaration) &&
    (node.nativeRefsOn `statement).any (·.requestName == `CoherenceEqualB.declaration) &&
    labelsA == #[`coherent_equal] && labelsB == #[`coherent_equal]
