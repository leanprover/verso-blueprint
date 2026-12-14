/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint

open Lean Informal Informal.Widget Verso Verso.Genre.Manual

set_option verso.blueprint.project "VersoBlueprintTests"
set_option verso.blueprint.policies "[]"

#docs (Genre.Manual) facetDoc "Typed previews" :=
:::::::
:::definition "neutral_element"
A neutral element preserves its argument.
:::

:::theorem "zero_add" (lean := "Nat.zero_add")
For every natural number $`n`, we have $`0 + n = n`.
:::

:::proof "zero_add"
Induct on the argument to show that zero is a {bpref "neutral_element"}[neutral element].
:::
:::::::

/-- Exercise the exact selected occurrence without ever building site HTML. -/
private def sitePanels : IO (Array Json) := do
  let model : RenderModel := blueprint_render_model%
  let (_, state) ← traverseManualBlocks facetDoc.toPart.content
    (model.withExtensions extension_impls%) (fun msg => throw (IO.userError msg))
  let panel : String → IO Json := fun key => do
    let some facet ← IO.ofExcept (RenderingResolution.facetByKey? state key)
      | throw (IO.userError s!"Missing facet {key}")
    let entry := PreviewManifest.blockEntryOfFacet state facet
    let decls := (entry.codeData.map (·.displayExternalDecls)).getD #[]
    let data : StatementData := {
      -- The proof's reference title includes its relationship to the theorem.
      -- Its numbered heading alone is identical to the statement's.
      heading := if entry.facet == .proof then { caption := entry.title, displayLabel := "" }
                 else entry.heading
      label := entry.authoredLabel
      blocks := facet.preview.blocks
      decls := decls.map fun decl => {
        name := decl.written.toString, canReveal := false,
        badge := some (ExternalCode.headerBadgeForDecl decl) } }
    pure (writeStatementJson data)
  let .none ← IO.ofExcept (RenderingResolution.facetByKey? state (PreviewCache.proofKey `neutral_element))
    | throw (IO.userError "A missing proof borrowed its statement")
  #[PreviewCache.statementKey `zero_add, PreviewCache.proofKey `zero_add].mapM panel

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
  let facets ← sitePanels
  IO.FS.writeFile path (Json.mkObj [
    ("facets", Json.arr facets),
    ("bundle", toJson bundle),
    ("previewBundle", toJson previewBundle),
    ("statement", writeStatementJson statement),
    ("document", writeDocumentJson document),
    -- An unnumbered statement can use its authored label as the display label.
    ("remote", writeStatementJson { statement with
      blocks := #[], canOpen := true
      heading := { statement.heading with displayLabel := statement.label } }),
    ("panel", writeGraphPanelJson panel),
    ("empty", writeGraphPanelJson empty),
    ("full", writeGraphPanelJson full)
  ]).compress
