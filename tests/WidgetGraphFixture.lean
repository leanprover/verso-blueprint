/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Widget

open Lean Informal.Widget

/-- Exercise the same Lean JSON encoders as the Infoview RPCs. -/
def main (args : List String) : IO Unit := do
  let [path] := args | throw (IO.userError "Expected an output path")
  let bundle ← IO.ofExcept (buildEmbeddedVirWidgetBundle ())
  let panel : GraphPanelData := {
    shownNodes := 3, totalNodes := 10, focus := some "thm:Cohn-Elkies"
    warnings := #["sample warning"]
    notes := #[{ message := "Showing live nodes only", detail := some "missing manifest" }]
  }
  let empty : GraphPanelData := { warnings := panel.warnings }
  let full : GraphPanelData := { panel with shownNodes := 10, focus := none }
  IO.FS.writeFile path (Json.mkObj [
    ("bundle", toJson bundle),
    ("panel", writeGraphPanelJson panel),
    ("empty", writeGraphPanelJson empty),
    ("full", writeGraphPanelJson full)
  ]).compress
