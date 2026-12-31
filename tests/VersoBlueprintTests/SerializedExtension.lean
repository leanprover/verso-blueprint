/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.Commands.Graph
import VersoBlueprint.Commands.Progress
import VersoBlueprint.Commands.Progress.Render
import VersoBlueprint.Commands.Summary

namespace Verso.VersoBlueprintTests.SerializedExtension

/-- info: true -/
#guard_msgs in
#eval
  let graphData : Informal.Commands.GraphBlockData := default
  let direct := Informal.Commands.Block.graph graphData
  let serialized := Informal.Commands.blockFromJsonString!
    `Informal.Commands.Block.graph (Lean.toJson graphData).compress
  direct.name == serialized.name && direct.data.compress == serialized.data.compress

/-- info: true -/
#guard_msgs in
#eval
  let summary : Informal.Commands.SummaryBlockData := { summary := some { totalEntries := 3, theorems := 2 } }
  let direct := Informal.Commands.Block.summary summary
  let serialized := Informal.Commands.blockFromJsonString!
    `Informal.Commands.Block.summary (Lean.toJson summary).compress
  direct.name == serialized.name && direct.data.compress == serialized.data.compress

/-- info: true -/
#guard_msgs in
#eval
  let countData : Informal.Commands.BlueprintCountInlineData := {
    filter := { tags := #["count-steps"], completionState? := some "incomplete", readyOnly := true }
  }
  let direct := Informal.Commands.Inline.blueprintCount countData
  let serialized := Informal.Commands.inlineFromJsonString!
    `Informal.Commands.Inline.blueprintCount (Lean.toJson countData).compress
  direct.name == serialized.name && direct.data.compress == serialized.data.compress

/-- info: true -/
#guard_msgs in
#eval
  let listData : Informal.Commands.BlueprintListBlockData := {
    filter := { tags := #["count-steps"], actionKind? := some .createTarget }
    title := some "Ready prose"
  }
  let direct := Informal.Commands.Block.blueprintList listData
  let serialized := Informal.Commands.blockFromJsonString!
    `Informal.Commands.Block.blueprintList (Lean.toJson listData).compress
  direct.name == serialized.name && direct.data.compress == serialized.data.compress

/-- info: true -/
#guard_msgs in
#eval
  let okVal : Except String Nat := .ok 7
  let errVal : Except String Nat := .error "boom"
  let roundTripOk :=
    match Lean.fromJson? (α := Except String Nat) (Lean.toJson okVal) with
    | .ok (.ok 7) => true
    | _ => false
  let roundTripErr :=
    match Lean.fromJson? (α := Except String Nat) (Lean.toJson errVal) with
    | .ok (.error "boom") => true
    | _ => false
  let rejectMultiKey :=
    match Lean.Json.parse "{\"ok\": 7, \"error\": \"oops\"}" >>= Lean.fromJson? (α := Except String Nat) with
    | .error _ => true
    | .ok _ => false
  let rejectExtraKey :=
    match Lean.Json.parse "{\"ok\": 7, \"extra\": 1}" >>= Lean.fromJson? (α := Except String Nat) with
    | .error _ => true
    | .ok _ => false
  let rejectEmptyObj :=
    match Lean.Json.parse "{}" >>= Lean.fromJson? (α := Except String Nat) with
    | .error _ => true
    | .ok _ => false
  let rejectNonObj :=
    match Lean.Json.parse "7" >>= Lean.fromJson? (α := Except String Nat) with
    | .error _ => true
    | .ok _ => false
  roundTripOk && roundTripErr && rejectMultiKey && rejectExtraKey && rejectEmptyObj && rejectNonObj

end Verso.VersoBlueprintTests.SerializedExtension
