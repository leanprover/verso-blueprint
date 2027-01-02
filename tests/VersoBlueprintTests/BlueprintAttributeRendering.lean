/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintAttribute.Provider
import VersoBlueprintTests.BlueprintAttribute.Reexport
import VersoBlueprintTests.BlueprintAttribute.HybridProvider
import VersoBlueprintTests.BlueprintAttribute.DefaultLabelProvider
import VersoBlueprintTests.Blueprint.Support

open Lean
open Informal

namespace Verso.VersoBlueprintTests.BlueprintAttributeRendering

open Verso
open Verso.Genre.Manual
open Verso.VersoBlueprintTests.Blueprint.Support

private def manualImpls : ExtensionImpls := extension_impls%

#docs (Genre.Manual) placedAttributeDoc "Placed attribute-owned nodes" :=
:::::::
Introductory prose before the imported declaration.

{blueprint_node "attr.exported.theorem"}

Connecting prose between declarations.

{blueprint_node "attr.exported.undocumented"}

Concluding prose after the imported declarations.
:::::::

#docs (Genre.Manual) includedAttributeModuleDoc "Attribute module inclusion" :=
:::::::
{includeBlueprintModule 0 VersoBlueprintTests.BlueprintAttribute.Provider (title := "Imported attribute declarations")}
:::::::

#docs (Genre.Manual) includedAttributeModuleDefaultDoc "Default attribute module inclusion" :=
:::::::
{includeBlueprintModule VersoBlueprintTests.BlueprintAttribute.Provider}
:::::::

#docs (Genre.Manual) includedHybridAttributeModuleDoc "Hybrid attribute module inclusion" :=
:::::::
{includeBlueprintModule VersoBlueprintTests.BlueprintAttribute.HybridProvider}
:::::::

set_option verso.blueprint.foldCodeBlocks true

#docs (Genre.Manual) placedDefaultLabelDoc "Placed default-label declaration" :=
:::::::
{blueprint_node "Verso.VersoBlueprintTests.BlueprintAttribute.DefaultLabelProvider.qualifiedDefaultLabel"}
:::::::

#docs (Genre.Manual) includedDefaultLabelModuleDoc "Default-label module inclusion" :=
:::::::
{includeBlueprintModule VersoBlueprintTests.BlueprintAttribute.DefaultLabelProvider}
:::::::

set_option verso.blueprint.foldCodeBlocks false

set_option verso.blueprint.numbering "global" in
#docs (Genre.Manual) globallyNumberedAttributeModuleDoc "Globally numbered attribute module" :=
:::::::
{includeBlueprintModule VersoBlueprintTests.BlueprintAttribute.Provider}
:::::::

set_option verso.blueprint.numbering "global" in
#docs (Genre.Manual) repeatedAttributePlacementDoc "Repeated attribute placement" :=
:::::::
{blueprint_node "attr.exported.theorem"}

Intervening prose between two placements of the same declaration.

{blueprint_node "attr.exported.theorem"}
:::::::

set_option verso.blueprint.numbering "local" in
#docs (Genre.Manual) interleavedLocalAttributePlacementDoc "Interleaved local attribute placement" :=
:::::::
:::definition "attr.consumer.before.placement"
A consumer-authored node before an imported attribute placement.
:::

{blueprint_node "attr.exported.theorem"}

:::definition "attr.consumer.after.placement"
A consumer-authored node after an imported attribute placement.
:::
:::::::

set_option verso.blueprint.numbering "local" in
#docs (Genre.Manual) locallyNumberedHybridAttributeModuleDoc "Locally numbered hybrid module" :=
:::::::
:::definition "attr.consumer.before.module"
A consumer-authored node that precedes the imported attribute module.
:::

{includeBlueprintModule VersoBlueprintTests.BlueprintAttribute.HybridProvider}
:::::::

/--
error: Blueprint module include: imported module 'VersoBlueprintTests.BlueprintAttribute.Reexport' has no declarations registered with `@[blueprint]`
-/
#guard_msgs in
#docs (Genre.Manual) rejectedEmptyAttributeModuleDoc "Rejected empty attribute module" :=
:::::::
{includeBlueprintModule VersoBlueprintTests.BlueprintAttribute.Reexport}
:::::::

/--
error: Blueprint module include: module 'NotImported.BlueprintModule' is not available through this Lean module's imports; add `import NotImported.BlueprintModule`
-/
#guard_msgs in
#docs (Genre.Manual) rejectedUnimportedAttributeModuleDoc "Rejected unimported attribute module" :=
:::::::
{includeBlueprintModule NotImported.BlueprintModule}
:::::::

/--
error: Blueprint module include is only available in Manual documents
-/
#guard_msgs in
#docs (VersoSlides.Slides) rejectedSlidesAttributeModuleDoc "Rejected Slides module include" :=
:::::::
{includeBlueprintModule VersoBlueprintTests.BlueprintAttribute.Provider}
:::::::

private def substringsInOrder (text : String) : List String → Bool
  | [] => true
  | needle :: rest =>
    match text.splitOn needle with
    | _before :: after =>
      if after.isEmpty then
        false
      else
        substringsInOrder (String.intercalate needle after) rest
    | _ => false

/- The no-level form creates a child part and derives its title from the module name. -/
/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    includedAttributeModuleDefaultDoc.toPart.subParts.any fun part =>
      part.titleString == "Provider" && part.content.size == 4

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let (html, state) ← renderManualDocHtmlStringAndState manualImpls placedAttributeDoc (model := model)
    let theoremKey := Informal.PreviewCache.statementKey (Name.mkSimple "attr.exported.theorem")
    let undocumentedKey :=
      Informal.PreviewCache.statementKey (Name.mkSimple "attr.exported.undocumented")
    pure <|
      hasSubstr html "Introductory prose before the imported declaration." &&
      hasSubstr html "Connecting prose between declarations." &&
      hasSubstr html "Concluding prose after the imported declarations." &&
      hasSubstr html "Exported theorem used to verify" &&
      hasSubstr html "bp_external_decl_item" &&
      hasSubstr html "exportedTheorem" &&
      hasSubstr html "exportedUndocumentedDefinition" &&
      !hasSubstr html "Blueprint node not found" &&
      !hasSubstr html "Blueprint node has no cached content" &&
      ((Informal.RenderingResolution.facetByKey? state theoremKey).toOption.join).isSome &&
      ((Informal.RenderingResolution.facetByKey? state undocumentedKey).toOption.join).isSome

/- A regular imported Lean module can become a source-ordered Verso part. -/
/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let (html, state) ← renderManualDocHtmlStringAndState manualImpls includedAttributeModuleDoc (model := model)
    let hasIncludedTitle :=
      includedAttributeModuleDoc.toPart.subParts.any
        (·.titleString == "Imported attribute declarations")
    let labels := #[
      "attr.exported.theorem",
      "attr.exported.definition",
      "attr.exported.inductive",
      "attr.exported.undocumented"
    ]
    let hasAnchor := hasSubstr html "bp_external_decl_item"
    let ordered := substringsInOrder html [
        "exportedTheorem",
        "exportedDefinition",
        "exportedInductive",
        "exportedUndocumentedDefinition"
      ]
    let hasEntries := labels.all fun label =>
        let key := Informal.PreviewCache.statementKey (Name.mkSimple label)
        ((Informal.RenderingResolution.facetByKey? state key).toOption.join).isSome
    pure <| hasIncludedTitle && hasAnchor && ordered && hasEntries

/- Generated module nodes honor non-default Blueprint numbering options. -/
/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let (_html, state) ←
      renderManualDocHtmlStringAndState manualImpls globallyNumberedAttributeModuleDoc (model := model)
    let theoremLabel := Name.mkSimple "attr.exported.theorem"
    let definitionLabel := Name.mkSimple "attr.exported.definition"
    let some theoremData := Informal.TraversalIndex.Nodes.renderedData? state theoremLabel
      | return false
    let some definitionData := Informal.TraversalIndex.Nodes.renderedData? state definitionLabel
      | return false
    pure <|
      theoremData.numberingMode == .global &&
      theoremData.globalCount == some 1 &&
      theoremData.count == 1 &&
      (theoremData.display state).number? == some "1" &&
      definitionData.numberingMode == .global &&
      definitionData.globalCount == some 2 &&
      definitionData.count == 2 &&
      (definitionData.display state).number? == some "2"

/- Repeated placements keep the first number and canonical traversal anchors. -/
/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let (html, state) ←
      renderManualDocHtmlStringAndState manualImpls repeatedAttributePlacementDoc (model := model)
    let label := Name.mkSimple "attr.exported.theorem"
    let previewKey := Informal.PreviewCache.statementKey label
    let some data := Informal.TraversalIndex.Nodes.renderedData? state label
      | return false
    let some nodeObject := Informal.TraversalIndex.Nodes.object? state label
      | return false
    let some previewObject :=
        Informal.TraversalIndex.TraversalPreviews.object? state previewKey
      | return false
    pure <|
      data.numberingMode == .global &&
      data.globalCount == some 1 &&
      data.count == 1 &&
      Informal.nextGlobalBlockNumber state == 2 &&
      nodeObject.ids.toArray.size == 1 &&
      previewObject.ids.toArray.size == 1 &&
      (html.splitOn "class=\"bp_graft_node bp_graft_manifest_node\"").length == 3

/- Generated placements cannot reuse a later authored block's source-local count. -/
/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let (_html, state) ←
      renderManualDocHtmlStringAndState manualImpls interleavedLocalAttributePlacementDoc (model := model)
    let some beforeData :=
        Informal.TraversalIndex.Nodes.renderedData? state (Name.mkSimple "attr.consumer.before.placement")
      | return false
    let some attributeData :=
        Informal.TraversalIndex.Nodes.renderedData? state (Name.mkSimple "attr.exported.theorem")
      | return false
    let some afterData :=
        Informal.TraversalIndex.Nodes.renderedData? state (Name.mkSimple "attr.consumer.after.placement")
      | return false
    pure <|
      beforeData.numberingMode == .local &&
      attributeData.numberingMode == .local &&
      afterData.numberingMode == .local &&
      beforeData.count + 1 == attributeData.count &&
      attributeData.count + 1 == afterData.count &&
      beforeData.globalCount == some 1 &&
      attributeData.globalCount == some 2 &&
      afterData.globalCount == some 3

/- Imported placements receive source-local numbers in consumer traversal order. -/
/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let (_html, state) ←
      renderManualDocHtmlStringAndState manualImpls locallyNumberedHybridAttributeModuleDoc (model := model)
    let some consumerData :=
        Informal.TraversalIndex.Nodes.renderedData? state (Name.mkSimple "attr.consumer.before.module")
      | return false
    let some bodyData :=
        Informal.TraversalIndex.Nodes.renderedData? state (Name.mkSimple "attr.hybrid.body")
      | return false
    let some versoDocstringData :=
        Informal.TraversalIndex.Nodes.renderedData? state (Name.mkSimple "attr.hybrid.verso_docstring")
      | return false
    let some sharedData :=
        Informal.TraversalIndex.Nodes.renderedData? state (Name.mkSimple "attr.hybrid.shared")
      | return false
    pure <|
      consumerData.numberingMode == .local &&
      bodyData.numberingMode == .local &&
      consumerData.count + 1 == bodyData.count &&
      bodyData.count + 1 == versoDocstringData.count &&
      versoDocstringData.count + 1 == sharedData.count &&
      consumerData.globalCount == some 1 &&
      bodyData.globalCount == some 2 &&
      versoDocstringData.globalCount == some 3 &&
      sharedData.globalCount == some 4

/-- Compare the statement and declaration bodies directly. Self-contained
signatures also carry a hidden docstring per distinct layout in the hover. -/
private def renderBodies (doc : Doc.VersoDoc Genre.Manual) (model : Informal.RenderModel) :
    IO (String × TraverseState) := do
  let (html, state) ← renderManualDocHtmlAndState manualImpls doc model
  let bodies := Id.run <| html.rewritePostM fun
    | .element "span" attrs children => pure <|
      if attrs.contains ("class", "hover-info") then .empty else .element "span" attrs children
    | other => pure other
  return (bodies.render, state)

/- Persisted Manual bodies, Verso docstrings, flattened extension children, and
   repeated labels share the module path. -/
/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let (html, state) ← renderBodies includedHybridAttributeModuleDoc model
    let labels := #[
      "attr.hybrid.body",
      "attr.hybrid.verso_docstring",
      "attr.hybrid.shared",
      "attr.hybrid.late_docstring",
      "attr.hybrid.first_body"
    ]
    let hasEntries := labels.all fun label =>
      let key := Informal.PreviewCache.statementKey (Name.mkSimple label)
      ((Informal.RenderingResolution.facetByKey? state key).toOption.join).isSome
    let some bodyData :=
        Informal.TraversalIndex.Nodes.renderedData? state (Name.mkSimple "attr.hybrid.body")
      | return false
    let firstBodyMarkerCount :=
      countSubstr html "First repeated-label statement body marker."
    let laterBodyMarkerCount :=
      countSubstr html "Later repeated-label declaration docstring marker."
    pure <|
      hasSubstr html "<strong>structural emphasis</strong>" &&
      hasSubstr html "First persisted Manual list item." &&
      hasSubstr html "Second persisted Manual list item." &&
      hasSubstr html "<strong>structurally emphasized Verso docstring body</strong>" &&
      countSubstr html "<code>Nat.succ</code>" == 2 &&
      hasSubstr html "First imported docstring list item." &&
      hasSubstr html "Second imported docstring list item." &&
      3 ≤ (html.splitOn "<ul>").length &&
      hasSubstr html "<code class=\"bp_math inline\">1 + 1 = 2</code>" &&
      hasSubstr html "<code class=\"bp_math inline\">2 + 2 = 4</code>" &&
      hasSubstr html "hybridSharedFirst" &&
      hasSubstr html "hybridSharedSecond" &&
      hasSubstr html
        "A later declaration docstring stays in its Lean panel" &&
      hasSubstr html "hybridLateDocstringFirst" &&
      hasSubstr html "hybridLateDocstringSecond" &&
      firstBodyMarkerCount == 2 && laterBodyMarkerCount == 1 &&
      hasSubstr html "hybridFirstBody" &&
      hasSubstr html "hybridLaterBody" &&
      bodyData.statementUses.map (·.label) ==
        #[Name.mkSimple "attr.hybrid.verso_docstring"] &&
      bodyData.proofUses.map (·.label) == #[Name.mkSimple "attr.hybrid.shared"] &&
      hasEntries

/- A manifest-backed graft must project only the selected dependency facet. -/
/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let files ← buildManualPreviewDataFiles manualImpls includedHybridAttributeModuleDoc (model := model)
    let ctx ←
      Informal.Graft.RenderContext.ofFiles files
    let node :=
      (({ label := "attr.hybrid.body" } :
        Informal.Graft.BlueprintNodeConfig).toNode)
    let rendered ← Informal.Graft.renderNodeFromManifestCache {} ctx node
    let html := rendered.render
    pure <|
      hasSubstr html "Statement uses · 1" &&
      hasSubstr html "attr.hybrid.verso_docstring" &&
      !hasSubstr html "attr.hybrid.shared"

/- This is the final-HTML regression behind the attribute-first authoring
   feedback: an imported bare attribute, a structural Verso docstring, both
   placement paths, and consumer-side code folding. -/
/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let label := Name.mkSimple
      "Verso.VersoBlueprintTests.BlueprintAttribute.DefaultLabelProvider.qualifiedDefaultLabel"
    let (placedHtml, placedState) ←
      renderBodies placedDefaultLabelDoc model
    let (moduleHtml, moduleState) ←
      renderBodies includedDefaultLabelModuleDoc model
    let key := Informal.PreviewCache.statementKey label
    let renderedAsExpected (html : String) : Bool :=
      countSubstr html "<strong>qualified default-label theorem</strong>" == 2 &&
      countSubstr html "<code class=\"bp_math inline\">3 + 4 = 7</code>" == 1 &&
      countSubstr html "<code class=\"bp_math inline\" data-bp-tex-prelude-id=\"default\">3 + 4 = 7</code>" == 1 &&
      countSubstr html "<code class=\"bp_math display\">3 + 5 = 8</code>" == 1 &&
      countSubstr html "<code class=\"bp_math display\" data-bp-tex-prelude-id=\"default\">3 + 5 = 8</code>" == 1 &&
      countSubstr html
          "href=\"https://example.com/qualified-docstring\"" == 2 &&
      countSubstr html "<blockquote>" == 2 &&
      countSubstr html "First qualified-label list item." == 2 &&
      countSubstr html "<strong>Qualified structural subsection</strong>" == 2 &&
      countSubstr html
          "Subsection content remains part of the imported statement." == 2 &&
      hasSubstr html "class=\"bp_code_block bp_code_panel\"" &&
      hasSubstr html "qualifiedDefaultLabel" &&
      !hasSubstr html "open=\"open\""
    pure <|
      ((Informal.RenderingResolution.facetByKey? placedState key).toOption.join).isSome &&
      ((Informal.RenderingResolution.facetByKey? moduleState key).toOption.join).isSome &&
      ((Informal.RenderingResolution.facetByKey? placedState key).toOption.join).map
          (·.preview.foldCodeBlock) == some true &&
      ((Informal.RenderingResolution.facetByKey? moduleState key).toOption.join).map
          (·.preview.foldCodeBlock) == some true &&
      renderedAsExpected placedHtml &&
      renderedAsExpected moduleHtml &&
      hasSubstr moduleHtml "qualifiedDefaultDefinition"

private def hasCodeOnlyAttributePreview
    (files : Informal.PreviewManifest.Files) (label declaration : String) : Bool :=
  let key := Informal.PreviewCache.statementKey (Name.mkSimple label)
  match files.manifest.previews.find? (·.key == key), files.htmlCache.findHtml? key with
  | some entry, none =>
      entry.codeOnlyPreview &&
      !entry.leanCodePreviewKeys.isEmpty &&
      entry.kind == some .definition &&
      ((files.manifest.index.codeEntries entry).any (·.matchesCode declaration))
  | _, _ => false

/- Attribute-owned, code-only nodes remain available in the manifest/cache pair
   through both individual placement and module inclusion. -/
/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let placedFiles ← buildManualPreviewDataFiles manualImpls placedAttributeDoc (model := model)
    let moduleFiles ← buildManualPreviewDataFiles manualImpls includedAttributeModuleDoc (model := model)
    pure <|
      hasCodeOnlyAttributePreview placedFiles
        "attr.exported.undocumented" "exportedUndocumentedDefinition" &&
      hasCodeOnlyAttributePreview moduleFiles
        "attr.exported.undocumented" "exportedUndocumentedDefinition"

/-- Stale attribute docstring for same-doc placement test. -/
@[blueprint "attr.placement.before.manual.sameDoc"]
theorem placementBeforeManualSameDocThm : True := trivial

/-- Stale attribute docstring for separate-doc placement test. -/
@[blueprint "attr.placement.before.manual.separateDoc"]
theorem placementBeforeManualSeparateDocThm : True := trivial

#docs (Genre.Manual) placementBeforeManualSameDoc "Placement before later manual statement (same doc)" :=
:::::::
{blueprint_node "attr.placement.before.manual.sameDoc"}

:::theorem "attr.placement.before.manual.sameDoc"
Final authored Verso statement (same doc).
:::
:::::::

#docs (Genre.Manual) placementBeforeManualSeparatePlacement "Placement compiled before later manual statement" :=
:::::::
{blueprint_node "attr.placement.before.manual.separateDoc"}
:::::::

#docs (Genre.Manual) placementBeforeManualSeparateOverride "Later manual statement in separate doc" :=
:::::::
:::theorem "attr.placement.before.manual.separateDoc"
Final authored Verso statement (separate doc) with $`x + 1`.
:::
:::::::

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let modelAfterPlacementOverrides ← Informal.captureRenderModel none
    let sameLabel := Name.mkSimple "attr.placement.before.manual.sameDoc"
    let (sameHtml, _) ← renderManualDocHtmlAndState manualImpls placementBeforeManualSameDoc
      (model := modelAfterPlacementOverrides)
    let sameProse := collectProseBodies sameHtml
    let sameFiles ← buildManualPreviewDataFiles manualImpls placementBeforeManualSameDoc
      (model := modelAfterPlacementOverrides)
    let samePreview := (← previewBodyHtml? sameFiles (PreviewCache.statementKey sameLabel))

    let sepLabel := Name.mkSimple "attr.placement.before.manual.separateDoc"
    let (sepHtml, _) ← renderManualDocHtmlAndState manualImpls placementBeforeManualSeparatePlacement
      (model := modelAfterPlacementOverrides)
    let sepProse := collectProseBodies sepHtml
    let sepFiles ← buildManualPreviewDataFiles manualImpls placementBeforeManualSeparatePlacement
      (model := modelAfterPlacementOverrides)
    let sepPreview := (← previewBodyHtml? sepFiles (PreviewCache.statementKey sepLabel))

    pure <|
      sameProse.any (fun p => hasSubstr p "Final authored Verso statement (same doc).") &&
      !sameProse.any (fun p => hasSubstr p "Stale attribute docstring for same-doc placement test.") &&
      (samePreview.any fun html =>
        hasSubstr html "Final authored Verso statement (same doc)." &&
        !hasSubstr html "Stale attribute docstring for same-doc placement test.") &&
      sepProse.any (fun p => hasSubstr p "Final authored Verso statement (separate doc) with" &&
        hasSubstr p "<code class=\"bp_math inline\">x + 1</code>") &&
      !sepProse.any (fun p => hasSubstr p "Stale attribute docstring for separate-doc placement test.") &&
      (sepPreview.any fun html =>
        hasSubstr html "Final authored Verso statement (separate doc) with" &&
        hasSubstr html "<code class=\"bp_math inline\">x + 1</code>" &&
        !hasSubstr html "Stale attribute docstring for separate-doc placement test.")

end Verso.VersoBlueprintTests.BlueprintAttributeRendering
