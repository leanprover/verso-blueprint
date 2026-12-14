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
  let statementBundle ← IO.ofExcept (buildVirWidgetBundleOf VersoBlueprintVir.statementResources)
  let statement : StatementData := {
    heading := { caption := "Lemma", displayLabel := "" }
    label := "sum_even"
    decls := #[{ name := "Example.«sum.even»", canReveal := true, badge := some {
      className := "bp_external_decl_proved", markSuffix := "proved", symbol := "✓", title := "Proved" } }]
    blocks := #[.para #[.text "A sum in ", .math .inline "\\mathbb{N}", .text " is even."]] }
  let panel : GraphPanelData := {
    shownNodes := 3, totalNodes := 10, focus := some "thm:Cohn-Elkies"
    warnings := #["sample warning"]
    notes := #[{ message := "Showing live nodes only", detail := some "missing manifest" }]
  }
  let empty : GraphPanelData := { warnings := panel.warnings }
  let full : GraphPanelData := { panel with shownNodes := 10, focus := none }
  IO.FS.writeFile path (Json.mkObj [
    ("bundle", toJson bundle),
    ("statementBundle", toJson statementBundle),
    ("statement", writeStatementJson statement),
    ("remote", writeStatementJson { statement with blocks := #[], canOpen := true }),
    ("panel", writeGraphPanelJson panel),
    ("empty", writeGraphPanelJson empty),
    ("full", writeGraphPanelJson full)
  ]).compress
