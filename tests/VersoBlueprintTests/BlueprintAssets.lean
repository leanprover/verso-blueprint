/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.Commands.Bibliography
import VersoBlueprint.Commands.Graph
import VersoBlueprint.Commands.Summary
import VersoBlueprint.Cite
import VersoBlueprint.Graft
import VersoBlueprint.Informal.ForeignCodeBlock
import VersoBlueprint.PreviewManifest
import VersoBlueprint.Informal.Uses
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
    Informal.Block.Assets.blockAssetBundle.js == [Informal.PageBehavior.jsInteractive]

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

/-- Blueprint's cascade is fixed by rank, whatever order the stylesheets arrive in, and
holds only Blueprint's own sheets: Verso's and the project's stay out, even when they
mention Blueprint classes. -/
private def cascadeFixture : String :=
  "\n\n".intercalate [markedTokens, markedShell, markedBlock]

/-- info: true -/
#guard_msgs in
#eval
  Informal.PreviewManifest.blueprintCascadeCss
      #[markedBlock, ".verso {}", projectSheet, markedShell, markedTokens] == cascadeFixture &&
    Informal.PreviewManifest.blueprintCascadeCss
      #[markedTokens, projectSheet, markedBlock, ".verso {}", markedShell] == cascadeFixture

-- Ranks compare as numbers, not text: rank 10 comes after rank 2.
/-- info: true -/
#guard_msgs in
#eval
  let late := Informal.Stylesheet.mark 10 ".bp_late {}"
  let early := Informal.Stylesheet.mark 2 ".bp_early {}"
  Informal.Stylesheet.rank? late == some 10 && Informal.Stylesheet.rank? ".bp_x {}" == none &&
    Informal.PreviewManifest.blueprintCascadeCss #[late, early] == s!"{early}\n\n{late}"

-- Every stylesheet Blueprint registers is marked, so none of them is left out of the
-- ordered copy.
/-- info: true -/
#guard_msgs in
#eval
  (Informal.Block.Assets.blockCssAssets ++ Informal.Graft.cssAssets ++
      [Informal.Commands.graphCss, Informal.Commands.summaryCss,
        Informal.Commands.bibliographyCss, Informal.Rust.css, Informal.ForeignCode.css,
        Informal.ExternalMarkupRender.css]).all
    fun css => Informal.Stylesheet.isMarked css || css == Verso.Genre.Manual.docstringStyle

-- The ordered copy goes ahead of the project's own head entries, so a project
-- override placed there still wins a tie against Blueprint's rules.
/-- info: true -/
#guard_msgs in
#eval
  let head := Informal.PreviewManifest.withBlueprintCascade
    #[.raw "<style>.bp_block { color: red; }</style>"] #[".verso {}", markedBlock]
  head.size == 2 &&
    head[0]!.render == s!"<style>{markedBlock}</style>" &&
    head[1]!.render == "<style>.bp_block { color: red; }</style>"

end Verso.VersoBlueprintTests.BlueprintAssets
