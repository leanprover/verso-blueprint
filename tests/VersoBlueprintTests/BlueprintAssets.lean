/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.Site
import VersoBlueprint.Slides

namespace Verso.VersoBlueprintTests.BlueprintAssets

/-- Every popup page gets the shared panel shell before its own styles. -/
private def panelCss (extras : List String) : List String :=
  [Informal.Commands.blueprintTokensCss, Informal.Commands.previewPanelCss,
    Informal.Commands.inlinePreviewCss] ++ extras

/-- info: true -/
#guard_msgs in
#eval
  let bundle :=
    Informal.Commands.previewPanelAssetBundle
      (cssExtras := ["graph-css"])
      (jsAfter := ["graph-js"])
  bundle.css == panelCss ["graph-css"] &&
    bundle.js == ["graph-js"]

/-- info: true -/
#guard_msgs in
#eval
  Informal.Commands.graphAssetBundle.css == panelCss [Informal.Commands.graphCss] &&
    Informal.Commands.graphAssetBundle.js == []

/-- info: true -/
#guard_msgs in
#eval
  Informal.Commands.summaryAssetBundle.css == panelCss [Informal.Commands.summaryCss] &&
    Informal.Commands.summaryAssetBundle.js == []

/-- info: true -/
#guard_msgs in
#eval
  Informal.Commands.bibliographyAssetBundle.css == panelCss [Informal.Commands.bibliographyCss] &&
    Informal.Commands.bibliographyAssetBundle.js == []

/-- info: true -/
#guard_msgs in
#eval
  Informal.Block.Assets.codeAssetBundle.css ==
      [Informal.Commands.blueprintTokensCss, Informal.Block.Assets.css,
        Verso.Genre.Manual.docstringStyle] &&
    Informal.Block.Assets.codeAssetBundle.js == []

/-- info: true -/
#guard_msgs in
#eval
  Informal.Block.Assets.blockAssetBundle.css ==
      panelCss [Informal.Block.Assets.css, Verso.Genre.Manual.docstringStyle] &&
    Informal.Block.Assets.blockAssetBundle.js == [Informal.PageBehavior.jsInteractive] &&
    Informal.PreviewManifest.blueprintBlockHtmlAssets.extraJs ==
      Informal.Block.Assets.blockJsAssets &&
    Informal.PageBehavior.jsInteractive.contains "const enableTocToggle = true;" &&
    Informal.PageBehavior.jsInteractive.contains "const enableAnchorLinks = true;" &&
    Informal.PageBehavior.jsInteractive.contains "resolveHashTarget" &&
    !(Informal.PageBehavior.js {}).contains "const enableTocToggle = true;" &&
    !(Informal.PageBehavior.js {}).contains "const enableAnchorLinks = true;"

/-- info: true -/
#guard_msgs in
#eval
  Informal.Graft.manualGraftAssetBundle.css ==
      Informal.Block.Assets.blockCssAssets ++ Informal.Graft.cssAssets &&
    Informal.Graft.manualGraftAssetBundle.js == Informal.Block.Assets.blockJsAssets

/-- info: true -/
#guard_msgs in
#eval
  Informal.Cite.citeAssetBundle.css == panelCss [] &&
    Informal.Cite.citeAssetBundle.js == []

/-- info: true -/
#guard_msgs in
#eval
  Informal.usesAssetBundle.css == panelCss [] &&
    Informal.usesAssetBundle.js == []

/-- info: true -/
#guard_msgs in
#eval
  Informal.foreignCodeAssetBundle.css ==
      Informal.Block.Assets.codeCssAssets ++ [Informal.ForeignCode.css] &&
    Informal.foreignCodeAssetBundle.js == []

/-- info: true -/
#guard_msgs in
#eval
  Informal.Slides.blueprintSlidesCss ==
      String.intercalate "\n\n" Informal.Slides.blueprintSlidesAssetBundle.css &&
    Informal.Slides.blueprintSlidesAssetBundle.js == []

open Informal.Stylesheet in
private def markedTokens : String := mark tokensRank ":root { --bp-token: 0; }"

open Informal.Stylesheet in
private def markedShell : String := mark panelShellRank ".bp_preview_panel {}"

open Informal.Stylesheet in
private def markedBlock : String := mark featureRank ".bp_block {}"

/-- A project stylesheet that styles Blueprint classes alongside its own. -/
private def projectSheet : String := ".bp_heading { color: red; }\n.project_note {}"

open Verso.Genre.Manual

private def cascadeState (sheets : Array String) : TraverseState :=
  TraverseState.initialize { extraCss := .ofArray (sheets.map CSS.mk) }

private def checkCascade (sheets : Array String) (expected : String) : Bool :=
  let filename := s!"blueprint-{Informal.SHA256.text expected}.css"
  let (state, head) := Informal.PreviewManifest.withBlueprintCascade (cascadeState sheets) #[]
  state.extraDataFiles.size == 1 &&
    state.extraDataFiles.contains { filename, contents := expected.toUTF8 } &&
    head.size == 1 && head[0]!.render.contains s!"href=\"-verso-data/{filename}\""

-- The same single file regardless of registration order. Ranks compare as
-- numbers, ties by content, and duplicate registrations add no extra rules.
/-- info: true -/
#guard_msgs in
#eval
  let late := Informal.Stylesheet.mark 10 ".bp_late {}"
  let early := Informal.Stylesheet.mark 2 ".bp_early {}"
  let other := Informal.Stylesheet.mark 2 ".bp_other {}"
  let fixture := "\n\n".intercalate [markedTokens, markedShell, markedBlock]
  checkCascade #[markedBlock, ".verso {}", projectSheet, markedShell, markedTokens] fixture &&
    checkCascade #[markedTokens, projectSheet, markedBlock, ".verso {}", markedShell] fixture &&
    checkCascade #[late, other, early, other] s!"{early}\n\n{other}\n\n{late}"

-- Every stylesheet Blueprint registers is marked, so none of them is left out of the
-- ordered file.
/-- info: true -/
#guard_msgs in
#eval
  (Informal.Block.Assets.blockCssAssets ++ Informal.Graft.cssAssets ++
      [Informal.Commands.graphCss, Informal.Commands.summaryCss,
        Informal.Commands.bibliographyCss, Informal.Rust.css, Informal.ForeignCode.css,
        Informal.ExternalMarkupRender.css]).all
    fun css => Informal.Stylesheet.isMarked css || css == Verso.Genre.Manual.docstringStyle

-- Keep project and Verso sheets inline, preserve other files and head entries,
-- and leave the captured traversal unchanged.
/-- info: true -/
#guard_msgs in
#eval
  let project := Lean.Html.raw "<style>.bp_block { color: red; }</style>"
  let keep : DataFile := { filename := "project.txt", contents := "custom".toUTF8 }
  let original := (cascadeState #[".verso {}", markedBlock, projectSheet]).modifyHtmlAssets
    fun assets => { assets with extraDataFiles := {keep} }
  let (state, head) := Informal.PreviewManifest.withBlueprintCascade original #[project]
  let (again, sameHead) := Informal.PreviewManifest.withBlueprintCascade state head
  original.extraCss.size == 3 && original.extraDataFiles.size == 1 &&
    state.extraCss == (cascadeState #[".verso {}", projectSheet]).extraCss &&
    state.extraDataFiles.size == 2 && state.extraDataFiles.contains keep &&
    head.size == 2 && head[0]!.render.startsWith "<link rel=\"stylesheet\"" &&
    head[1]!.render == project.render && again == state &&
    sameHead.map (fun (tag : Lean.Html) => tag.render) == head.map (fun (tag : Lean.Html) => tag.render)

end Verso.VersoBlueprintTests.BlueprintAssets
