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
  let previewBundle ← IO.ofExcept (buildVirWidgetBundleOf VersoBlueprintVir.previewResources)
  let statement : StatementData := {
    heading := { caption := "Lemma", displayLabel := "" }
    label := "sum_even"
    decls := #[{ name := "Example.«sum.even»", canReveal := true, badge := some {
      className := "bp_external_decl_proved", markSuffix := "proved", symbol := "✓", title := "Proved" } }]
    blocks := #[.para #[.text "A sum in ", .math .inline "\\mathbb{N}", .text " is even."]] }
  let document : DocumentData := {
    page := {
      title := #[.text "Parity"], titleString := "Parity", metadata := none
      subParts := #[{
        title := #[.text "Included chapter"], titleString := "Included chapter", metadata := none
        content := #[.para #[.text "Imported paragraph."]], subParts := #[] }]
      content := #[
        .concat #[.other { name := `Informal.Block.informal, data := toJson 0 } statement.blocks,
          .para #[.text "Same source range."]],
        .other { name := `Informal.Block.informal, data := toJson 1 } #[.para #[.text "Add the witnesses."]],
        .other { name := `Informal.Block.externalMarkup, data := .null } #[]] }
    headings := #[
      { title := "Lemma", label := statement.label, decls := statement.decls },
      { title := "Proof", label := statement.label, proof := true, folded := true
        decls := #[{ name := "Example.proof", canReveal := true, badge := none }], targetOffset := 1 }] }
  let panel : GraphPanelData := {
    shownNodes := 3, totalNodes := 10, focus := some "thm:Cohn-Elkies"
    warnings := #["sample warning"]
    notes := #[{ message := "Showing live nodes only", detail := some "missing manifest" }]
  }
  let empty : GraphPanelData := { warnings := panel.warnings }
  let full : GraphPanelData := { panel with shownNodes := 10, focus := none }
  IO.FS.writeFile path (Json.mkObj [
    ("bundle", toJson bundle),
    ("previewBundle", toJson previewBundle),
    ("statement", writeStatementJson statement),
    ("document", writeDocumentJson document),
    ("remote", writeStatementJson { statement with blocks := #[], canOpen := true }),
    ("panel", writeGraphPanelJson panel),
    ("empty", writeGraphPanelJson empty),
    ("full", writeGraphPanelJson full)
  ]).compress
