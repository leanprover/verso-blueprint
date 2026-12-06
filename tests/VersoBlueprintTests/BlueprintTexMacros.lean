/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintTexMacros.Root
import VersoBlueprintTests.Blueprint.Support
import VersoBlueprint.Widget
import VersoBlueprint.HtmlDocument

namespace Verso.VersoBlueprintTests.BlueprintTexMacros

open Lean
open Verso
open Verso.Genre.Manual
open Informal
open Verso.VersoBlueprintTests.Blueprint.Support

set_option doc.verso true

/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let chunks ← Informal.Macros.getTexPreludeChunks
    pure (chunks == #[
      r#"\newcommand{\sharedmacro}{\mathsf{Shared}}"#,
      r#"\def\chapterconflict{First}"#,
      r#"\def\chapterconflict{Second}"#
    ])

tex_prelude r#"\newcommand{\widgetmacro}{\mathsf{Widget}}"#

/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let chunks ← Informal.Macros.getTexPreludeChunks
    pure (
      chunks == #[
        r#"\newcommand{\sharedmacro}{\mathsf{Shared}}"#,
        r#"\def\chapterconflict{First}"#,
        r#"\def\chapterconflict{Second}"#,
        r#"\newcommand{\widgetmacro}{\mathsf{Widget}}"#
      ]
    )

#docs (Genre.Manual) widgetPreviewDoc "Blueprint Widget Preview" :=
:::::::
:::definition "widget_preview"
Widget preview uses $`\widgetmacro`.
:::
:::::::

/-- Captured in this fixture's environment before unrelated fixtures are imported. -/
def widgetPreviewDocBlueprint : Informal.BlueprintDocument := .capture widgetPreviewDoc.toPart

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let out ← buildFor (Name.mkSimple "widget_preview")
    let some selection := out.previewSelection?
      | return false
    let previewHtml := toJson (← Informal.PreviewSource.renderWidgetHtml (some selection.blocks))
    let encoded := Json.compress previewHtml
    pure (
      selection.facet == .statement &&
      out.validationMessage? == some "Native Lean requirements: unassessed" &&
      selection.key == PreviewCache.statementKey (Name.mkSimple "widget_preview") &&
      !selection.blocks.isEmpty &&
      hasSubstr encoded "data-bp-tex-prelude-id" &&
      !hasSubstr encoded "data-bp-tex-prelude=\\\"" &&
      !hasSubstr encoded "\"texPrelude\"" &&
      !hasSubstr blueprintWidget.javascript "texPrelude"
    )

#docs (Genre.Manual) compiledMacroRoot "Compiled macro prelude" :=
:::::::
:::::::

#eval show IO Unit from do
  let localDef := r#"\newcommand{\authorlocal}{%
  \mathsf{Local}}"#
  let reviewLocalDef := r#"\newcommand{\reviewlocal}{Local}"#
  let groupedProjectDef := "\\begingroup\n" ++ reviewLocalDef ++ "\n\\endgroup"
  let sharedDef := r#"\newcommand{\sharedmacro}{\mathsf{Shared}}"#
  let localMath := Math.bpMathInline {
    mode := .inline, source := r#"\authorlocal"#, texPrelude := localDef
    texPreludeChunks := #[sharedDef] }
  let reviewMath := Math.bpMathInline {
    mode := .inline, source := r#"\reviewlocal"#, texPrelude := ""
    texPreludeChunks := #[reviewLocalDef] }
  let text := { compiledMacroRoot.toPart with
    content := #[.para #[localMath, .text " ", reviewMath]], subParts := #[chapterA.toPart, chapterB.toPart] }
  let capturedModel : RenderModel := blueprint_render_model%
  let model : RenderModel := { capturedModel with
    projectTexPreludeChunks := capturedModel.projectTexPreludeChunks.push groupedProjectDef }
  let first := r#"\def\chapterconflict{First}"#
  let second := r#"\def\chapterconflict{Second}"#
  let math := r#"$\chapterconflict$"#
  let impls : ExtensionImpls := extension_impls%
  let sharedBlocks := model.docstringBlocks.bodies.filter fun prepared =>
    hasSubstr (toJson prepared.blocks).compress "chapterconflict"
  unless sharedBlocks.size == 1 && sharedBlocks.all (fun prepared =>
      let json := (toJson prepared.blocks).compress
      hasSubstr json "bpProjectMath" && !hasSubstr json "First" && !hasSubstr json "Second") &&
      appearsBefore model.projectTexPrelude first second do
    throw <| IO.userError "Compiled chapters did not share the ordered project prelude"
  let suffix ← IO.rand 0 1000000000000
  let out := System.FilePath.mk ".lake/build/tmp" / s!"compiled-macro-prelude-{suffix}"
  try
    let (messages, code) ← IO.FS.withIsolatedStreams <| PreviewManifest.blueprintMain text
      (extensionImpls := impls)
      (options := ["--output", out.toString, "--without-html-single", "--without-html-multi"])
      (config := { emitTeX := true }) (model := model)
    unless code == 0 do throw <| IO.userError messages
    let tex ← IO.FS.readFile (out / "tex" / "main.tex")
    let authoredSection := (tex.splitOn "% Blueprint TeX prelude").getD 1 ""
    unless countSubstr tex first == 1 && countSubstr tex second == 1 &&
        appearsBefore tex first second && appearsBefore tex second "\\title{" &&
        countSubstr tex math == 2 && countSubstr tex sharedDef == 1 &&
        countSubstr tex localDef == 1 && countSubstr tex r#"$\authorlocal$"# == 1 &&
        appearsBefore tex localDef "\\title{" &&
        countSubstr tex groupedProjectDef == 1 &&
        countSubstr tex reviewLocalDef == 2 &&
        countSubstr authoredSection reviewLocalDef == 1 &&
        appearsBefore authoredSection reviewLocalDef "\\title{" &&
        !hasSubstr authoredSection sharedDef &&
        countSubstr tex r#"$\reviewlocal$"# == 1 do
      throw <| IO.userError "TeX lost the authored formula or duplicated definitions in the mixed compiled-math preamble"
    for chapter in #[chapterA, chapterB] do
      let html ← renderManualDocHtml impls chapter (model := model)
      unless hasSubstr html.render "data-bp-tex-prelude-id=\"project\"" do
        throw <| IO.userError "A compiled formula did not reference the shared HTML project prelude"
  finally
    if ← out.pathExists then IO.FS.removeDirAll out

-- Checkpoint resumption must use the TeX/HTML assets selected by the original capture.
#eval show IO Unit from do
  let model : RenderModel := blueprint_render_model%
  let impls : ExtensionImpls := extension_impls%
  let cfg : RenderConfig := {}
  let logger : Verso.Logger IO := { (default : Verso.Logger IO) with
    log := fun severity message _ =>
      if severity == .error then throw (IO.userError message) else pure () }
  let some saved ← ((HtmlDocument.traverse .multi cfg chapterA.toPart).run
      (model.withExtensions impls)).run logger
    | throw <| IO.userError "Could not capture the compiled math chapter"
  let suffix ← IO.rand 0 1000000000000
  let out := System.FilePath.mk ".lake/build/tmp" / s!"compiled-macro-checkpoint-{suffix}"
  IO.FS.createDirAll out
  let path := out / "checkpoint.json"
  let otherPrelude := r#"\def\chapterconflict{ResumeOnly}"#
  let originalTable := Macros.texPreludeTableJs model.projectTexPrelude "project"
  try
    saved.save path
    for other in #[{ model with projectTexPreludeChunks := #[otherPrelude] }, {}] do
      let some resumed ← ((HtmlDocument.load .multi cfg path).run
          (other.withExtensions impls)).run logger
        | throw <| IO.userError "Could not resume a captured compiled math chapter"
      unless resumed.text == saved.text && resumed.state == saved.state &&
          Math.projectPrelude? resumed.state == some model.projectTexPrelude &&
          resumed.state.extraJs.toArray.any (·.js == originalTable) &&
          !(resumed.state.extraJs.toArray.any (fun js => hasSubstr js.js "ResumeOnly")) &&
          resumed.state.texPreambleItems.toArray.qsort (· < ·) ==
            saved.state.texPreambleItems.toArray.qsort (· < ·) &&
          resumed.state.texPreambleItems.toArray.any (hasSubstr · model.projectTexPrelude) do
        throw <| IO.userError "The resuming generator replaced the saved project macro assets"
  finally
    IO.FS.removeDirAll out

end Verso.VersoBlueprintTests.BlueprintTexMacros
