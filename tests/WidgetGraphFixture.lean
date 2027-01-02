/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint
import VersoBlueprint.SiteBuild
import VersoBlueprint.PreviewBody

open Lean Informal Informal.Widget Verso Verso.Genre.Manual

set_option verso.blueprint.project "VersoBlueprintTests"
set_option verso.blueprint.standardPolicy false

#docs (Genre.Manual) facetDoc "Typed previews" :=
:::::::
:::source_document "arithmetic"
%%%
title := "Elementary Arithmetic"
kind := .pdf
pdf := "arithmetic.pdf"
%%%
:::

:::definition "neutral_element"
A neutral element preserves its argument under {bpref "addition"}[addition].
:::

:::theorem "zero_add" (title := "Additive identity") (lean := "Nat.zero_add")
%%%
source := {
  document := "arithmetic"
  spans := #[{ page := "5", citation := "Lemma 5", anchor := "zero-add" }]
}
%%%
For every natural number $`n`, we have $`0 + n = n`. Zero is a {bpref "neutral_element"}[neutral element].
:::

:::proof "zero_add"
Induct on the argument to show that zero is a {bpref "neutral_element"}[neutral element].
:::

:::definition "addition"
Addition combines two natural numbers.
:::
:::::::

/-- Render a real site and read the selected occurrences and resolved references
from its published manifest and typed chunks, just as a site consumer would. -/
private def sitePanels (capture : BlueprintCapture) (destination : System.FilePath) : IO (Array Json) := do
  let code ← Informal.buildSite capture facetDoc.toPart
    ["--external-markup-render", "none"] extension_impls%
    (config := { destination, emitTeX := false, emitHtmlSingle := .immediately, emitHtmlMulti := .no })
  unless code == 0 do throw (IO.userError s!"Failed to generate statement site ({code})")
  let dir := destination / "html-single" / "-verso-data"
  let manifest ← PreviewManifest.readFile (dir / PreviewManifest.manifestFilename)
  if manifest.previews.any (·.key == PreviewCache.proofKey `neutral_element) then
    throw (IO.userError "A missing proof borrowed its statement")
  let bodies ← Informal.PreviewBody.loadBodies (manifest.previews.filterMap (·.typedBody))
    fun name => IO.FS.readFile (dir / VersoBlueprint.previewBodyStore.directory / name)
  let panel : String → IO Json := fun key => do
    let some entry := manifest.previews.find? (·.key == key)
      | throw (IO.userError s!"Missing facet {key}")
    let some blocks := bodies[key]? | throw (IO.userError s!"Missing typed body {key}")
    let decls := (entry.codeData.map (·.displayExternalDecls)).getD #[]
    let data : StatementData := {
      -- The proof's reference title includes its relationship to the theorem.
      -- Its numbered heading alone is identical to the statement's.
      heading := if entry.facet == .proof then { caption := entry.title, displayLabel := "" }
                 else entry.heading
      label := entry.authoredLabel
      blocks
      decls := decls.map fun decl => {
        name := decl.written.toString, canReveal := false,
        badge := some (ExternalCode.headerBadgeForDecl decl) } }
    let some href := entry.href | throw (IO.userError s!"Missing destination for {key}")
    pure (Json.mkObj [("href", toJson href), ("panel", writeStatementJson data)])
  #[PreviewCache.statementKey `zero_add, PreviewCache.proofKey `zero_add,
    PreviewCache.statementKey `neutral_element].mapM panel

/-- Exercise the same Lean JSON encoders as the Infoview RPCs. -/
def exportWidgetFixture : Informal.SiteBuild := fun capture _ => do
  let some path ← IO.getEnv "VBP_WIDGET_OUTPUT"
    | throw (IO.userError "Expected VBP_WIDGET_OUTPUT environment variable")
  let siteDir? ← IO.getEnv "VBP_WIDGET_SITE_DIR"
  let bundle ← IO.ofExcept (buildEmbeddedVirWidgetBundle ())
  let previewBundle ← IO.ofExcept (buildVirWidgetBundleOf VersoBlueprintVir.previewResources)
  let statement : StatementData := {
    heading := { caption := "Lemma", displayLabel := "" }
    label := "sum_even"
    decls := #[{ name := "Example.«sum.even»", canReveal := true, badge := some .proved }]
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
  let facets ← match siteDir? with
    | none => pure #[]
    | some dir => sitePanels capture dir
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
  return 0

#blueprint_build exportWidgetFixture
