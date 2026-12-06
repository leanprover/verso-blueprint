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

/-- info: true -/
#guard_msgs in
#eval show Bool from
  let first := r#"
\newcommand*{\new}[1][{default}]{First #1}
\renewcommand{\renew}{First}
\providecommand\provide{First}
\def\direct#1{First {#1}}
\DeclareMathOperator*{\operator}{First}
\def\same{Same}
\newcommand{\wrapper}{\def\ignored{Nested}}
% \def\comment{Commented}
"#
  let second := r#"
\newcommand*\new[1][{default}]{Second #1}
\renewcommand{\renew}{Second}
\providecommand{\provide}{Second}
\def\direct#1{Second {#1}}
\DeclareMathOperator*{\operator}{Second}
\def\same{Same}
\def\ignored{Standalone}
\def\comment{Real}
"#
  Macros.duplicateMacroDefinitions #[first, second] ==
    #["\\new", "\\renew", "\\provide", "\\direct", "\\operator"] &&
  (Macros.duplicateMacroDefinitions #[r#"\def\within{First}\def\within{Second}"#]).isEmpty

/-- info: true -/
#guard_msgs in
#eval show Bool from
  let repeated := r#"
\newcommand{\common}{K}
\DeclareMathOperator{\commonOperator}{op}
\def\sameDef{K}
\renewcommand{\sameRenew}{K}
\providecommand{\sameProvide}{K}
"#
  Macros.duplicateMacroDefinitions
    #[repeated ++ r#"\def\one{1}"#, repeated ++ r#"\def\two{2}"#] ==
      #["\\common", "\\commonOperator"]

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

#docs (Genre.Manual) widgetPreviewLayouts "Blueprint Widget HTML Layouts" :=
:::::::
:::definition "widget_image"
Image preview uses $`\widgetmacro`.

![Blueprint preview image](https://example.invalid/widget.png)
:::

::::definition "widget_row"
Row preview uses $`\widgetmacro`.

:::row (align := "middle")
First cell.

Second cell.
:::
::::
:::::::

#docs (Genre.Manual) externalPanelOnly "External declaration math" :=
:::::::
:::theorem "external_panel_only" (lean := "compiledChapterFormula")
:::
:::::::

/-- warning: Conflicting tex_prelude definitions for \chapterconflict -/
#guard_msgs in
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

private def usesSharedMathNode (json : String) : Bool :=
  hasSubstr json "Informal.Math.Inline.bpMath" &&
    !hasSubstr json "bpProjectMath" &&
    !hasSubstr json "\"texPrelude" &&
    !hasSubstr json "\"hasPrelude\"" &&
    !hasSubstr json "chapterconflict{First}" &&
    !hasSubstr json "chapterconflict{Second}" &&
    !hasSubstr json "mathsf"

#eval show IO Unit from do
  let text := { compiledMacroRoot.toPart with
    content := widgetPreviewDoc.toPart.content, subParts := #[chapterA.toPart, chapterB.toPart] }
  let model := widgetPreviewDocBlueprint.model
  let first := r#"\def\chapterconflict{First}"#
  let second := r#"\def\chapterconflict{Second}"#
  let sharedBlocks := model.docstringBlocks.bodies.filter fun prepared =>
    hasSubstr (toJson prepared.blocks).compress "chapterconflict"
  let authored := (toJson widgetPreviewDoc.toPart.content).compress
  unless usesSharedMathNode authored && hasSubstr authored "widgetmacro" &&
      sharedBlocks.size == 1 &&
      sharedBlocks.all (fun prepared => usesSharedMathNode (toJson prepared.blocks).compress) &&
      appearsBefore model.projectTexPrelude first second do
    throw <| IO.userError "Authored and compiled formulas must share a prelude-free math node"
  let impls : ExtensionImpls := extension_impls%
  let suffix ← IO.rand 0 1000000000000
  let out := System.FilePath.mk ".lake/build/tmp" / s!"compiled-macro-prelude-{suffix}"
  try
    let (messages, code) ← IO.FS.withIsolatedStreams <| PreviewManifest.blueprintMain text
      (extensionImpls := impls)
      (options := ["--output", out.toString, "--without-html-single", "--without-html-multi"])
      (config := { emitTeX := true }) (model := model)
    unless code == 0 do throw <| IO.userError messages
    let tex ← IO.FS.readFile (out / "tex" / "main.tex")
    let preamble := TeX.withStandardMathFallbacks model.projectTexPrelude ++ "\n% End Blueprint TeX prelude"
    unless countSubstr tex "% Blueprint TeX prelude" == 1 &&
        model.projectTexPreludeChunks.all (fun chunk => countSubstr tex chunk == 1) &&
        countSubstr tex TeX.standardMathFallbackPreamble == 1 &&
        appearsBefore tex preamble "\\title{" &&
        countSubstr tex r#"$\chapterconflict$"# == 2 &&
        countSubstr tex r#"$\widgetmacro$"# == 1 do
      throw <| IO.userError "TeX must emit one ordered project prelude for authored and compiled formulas"
    for chapter in #[widgetPreviewDoc, chapterA, chapterB] do
      let html ← renderManualDocHtmlString impls chapter (model := model)
      unless hasSubstr html "data-bp-tex-prelude-id=\"default\"" do
        throw <| IO.userError "A Blueprint formula did not reference the default HTML prelude"
  finally
    if ← out.pathExists then IO.FS.removeDirAll out

-- A page can render math entirely in external declaration panels.
#eval show IO Unit from do
  let impls : ExtensionImpls := extension_impls%
  let model := widgetPreviewDocBlueprint.model
  let (html, state) ← renderManualDocHtmlStringAndState impls externalPanelOnly (model := model)
  let panelAst := (toJson externalPanelOnly.toPart.content).compress
  let scripts := state.toHtmlAssets.extraJs.toArray.map (·.js)
  unless !hasSubstr panelAst "Informal.Math.Inline.bpMath" &&
      hasSubstr html "class=\"bp_math inline\"" &&
      hasSubstr html "data-bp-tex-prelude=\"" &&
      hasSubstr html "\\chapterconflict" &&
      (scripts.filter (· == Macros.blueprintMathJs)).size == 1 &&
      (scripts.filter (· == Macros.texPreludeTableJs model.projectTexPrelude)).size == 1 do
    throw <| IO.userError "External-panel-only math must receive one project math script and table"
  let (emptyHtml, emptyState) ← renderManualDocHtmlStringAndState impls widgetPreviewDoc
    (model := { model with projectTexPreludeChunks := #[] })
  unless hasSubstr emptyHtml "<code class=\"bp_math inline\">" &&
      !hasSubstr emptyHtml "data-bp-tex-prelude-id" &&
      (emptyState.toHtmlAssets.extraJs.toArray.map (·.js)).contains Macros.blueprintMathJs &&
      !hasExtraJs emptyState "window.bpTexPreludeTable = Object.assign" do
    throw <| IO.userError "Math without a project prelude must keep the script and omit the table and id"

private def checkMathRenderingJs : String := r#"
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { renderBlueprintMath } from './src/VersoBlueprint/Commands/preview-runtime-hydration.mjs';

const fixture = JSON.parse(readFileSync(0, 'utf8'));
const katexModule = { exports: {} };
Function('module', 'exports', fixture.katexSource)(katexModule, katexModule.exports);
const katex = katexModule.exports;

const window = {};
Function('window', fixture.tableJs)(window);
assert.equal(window.bpTexPreludeTable.default, fixture.projectMacros);
if (fixture.reactAvailable) {
  const { default: React } = await import('react');
  const { renderToStaticMarkup } = await import('react-dom/server');
  const calls = [];
  const widgetSource = fixture.widgetJs.replace(/^\s*import .+$/gm, '').replace('export default', 'return');
  const widget = Function('React', 'katex', 'window', widgetSource)(React, {
    renderToString(input, options) {
      calls.push(input);
      return katex.renderToString(input, options);
    }
  }, { bpTexPreludeTable: { default: '\\def\\widgetmacro{Wrong}' } });
  const errors = [];
  const reportError = console.error;
  console.error = (...args) => errors.push(args);
  try {
    const render = previewHtml => renderToStaticMarkup(
      React.createElement(widget, { previewHtml, projectMacros: fixture.projectMacros, legends: [] })
    );
    const image = render(fixture.imageHtml);
    assert.ok(image.includes('<img') && image.includes('alt="Blueprint preview image"'));
    const row = render(fixture.rowHtml);
    assert.ok(row.includes('class="verso-row"'));
    assert.ok(row.includes('style="display:flex;flex-wrap:wrap;align-items:center;gap:1em"'));
    assert.ok([image, row].every(html => html.includes('katex-mathml')));
    assert.deepEqual(calls, Array(2).fill(fixture.projectMacros + '\n\\widgetmacro'));
    assert.ok(render(fixture.rawHtml).includes('<em>raw widget markup</em>'));
    const styleControl = render(fixture.styleHtml);
    assert.ok(styleControl.includes('--Accent:blue;line-height:1.5'));
    assert.ok(styleControl.includes('url(&quot;data:image/svg+xml;&quot;)'));
  } finally {
    console.error = reportError;
  }
  assert.deepEqual(errors, []);
}

// The chapter's statement and raw external panel come from the same rendered page.
const math = [...fixture.chapterHtml.matchAll(/<code\b([^>]*)>\\chapterconflict<\/code>/g)]
  .map(match => Object.fromEntries([...match[1].matchAll(/([\w-]+)="([^"]*)"/g)]
    .map(([, name, value]) => [name, value])))
  .filter(attrs => attrs.class?.split(/\s+/).includes('bp_math'));
assert.equal(math.length, 2);
assert.ok(math.every(attrs => attrs['data-bp-tex-prelude-id'] === 'default'));
const panel = math.find(attrs => attrs['data-bp-tex-prelude']?.includes('First'));
assert.ok(panel && !panel['data-bp-tex-prelude'].includes('Second'));

class Element {
  constructor(attrs, textContent) {
    this.attrs = { ...attrs };
    this.textContent = textContent;
  }
  getAttribute(name) { return this.attrs[name] ?? null; }
  setAttribute(name, value) { this.attrs[name] = value; }
}
const renderToHtml = input => katex.renderToString(input, { output: 'html' });
const renderer = { render(input, node) { node.html = renderToHtml(input); } };
globalThis.Element = Element;
globalThis.window = window;
globalThis.katex = renderer;
const checkPage = (render, attrs, expected) => {
  const formulas = attrs.map(a => new Element(a, '\\chapterconflict'));
  const root = new Element({}, '');
  root.querySelectorAll = selector => selector === '.bp_math.inline' ? formulas : [];
  render(root);
  assert.deepEqual(formulas.map(node => node.html), formulas.map(() => renderToHtml(expected)));
};
const pageMath = root => Function('document', 'window', 'katex', fixture.mathJs)({
  addEventListener(_event, run) { run(); },
  querySelectorAll: root.querySelectorAll
}, window, renderer);
for (const render of [pageMath, renderBlueprintMath]) checkPage(render, math, 'Second');
delete window.bpTexPreludeTable;
for (const render of [pageMath, renderBlueprintMath]) checkPage(render, [panel], 'First');
"#

#eval show Lean.Elab.Term.TermElabM Unit from do
  let nodeAvailable ← try
    pure ((← IO.Process.output { cmd := "node", args := #["--version"] }).exitCode == 0)
  catch _ => pure false
  let image ← buildFor (Name.mkSimple "widget_image")
  let row ← buildFor (Name.mkSimple "widget_row")
  let imageHtml := toJson (← image.renderPreviewHtml)
  let rowHtml := toJson (← row.renderPreviewHtml)
  let model := widgetPreviewDocBlueprint.model
  let (chapterHtml, state) ← renderManualDocHtmlStringAndState extension_impls% chapterA (model := model)
  let tableJs := Macros.texPreludeTableJs model.projectTexPrelude
  unless state.extraJs.toArray.any (·.js == tableJs) &&
      countSubstr chapterHtml "data-bp-tex-prelude-id=\"default\"" == 2 do
    throwError "Chapter A's statement and panel must both select the project macro table"
  if nodeAvailable then
    let reactAvailable ← (System.FilePath.mk "node_modules/react-dom/server.js").pathExists
    let styleHtml := Lean.Html.element "span"
      #[("style", "--Accent: blue; line-height: 1.5; background-image: url(\"data:image/svg+xml;\");")] (.text "CSS")
    let response ← IO.Process.output {
      cmd := "node", args := #["--input-type=module", "--eval", checkMathRenderingJs]
      env := #[("NODE_ENV", some "development")] }
      (some (Json.mkObj [
        ("reactAvailable", toJson reactAvailable), ("imageHtml", imageHtml), ("rowHtml", rowHtml),
        ("styleHtml", toJson styleHtml), ("chapterHtml", toJson chapterHtml),
        ("rawHtml", toJson (Lean.Html.raw "<em>raw widget markup</em>")),
        ("projectMacros", toJson model.projectTexPrelude), ("tableJs", toJson tableJs),
        ("widgetJs", toJson blueprintWidget.javascript), ("mathJs", toJson Macros.blueprintMathJs),
        ("katexSource", toJson Output.Html.katex.js)]).compress)
    unless response.exitCode == 0 do
      throwError "Blueprint math rendering failed: {response.stderr}"

private def conditionalMathPreamble : String := r#"\ifPDFTeX \usepackage{mathtools} \fi"#
private def engineOptionsPreamble : String :=
  r#"\ifPDFTeX \usepackage{mathtools} \fi"# ++ "\n" ++ r#"\ifLuaTeX \usepackage[showonlyrefs]{mathtools} \fi"#

block_extension Block.conditionalMathPackage where
  traverse := fun _ _ _ => pure none
  preamble := [conditionalMathPreamble]
  toHtml := none
  toTeX := some (fun _ _ _ _ _ => pure .empty)

block_extension Block.engineOptionsMathPackage where
  traverse := fun _ _ _ => pure none
  preamble := [engineOptionsPreamble]
  toHtml := none
  toTeX := some (fun _ _ _ _ _ => pure .empty)

#eval show IO Unit from do
  let lualatexAvailable ← try
    let packages ← IO.Process.output {
      cmd := "kpsewhich", args := #["mathtools.sty", "fontspec.sty", "sourcecodepro.sty",
        "sourcesanspro.sty", "sourceserifpro.sty", "tcolorbox.sty", "newunicodechar.sty"] }
    pure (packages.exitCode == 0 && (← IO.Process.output { cmd := "lualatex", args := #["--version"] }).exitCode == 0)
  catch _ => pure false
  let renewal := r#"\renewcommand{\mathclap}{:=}"#
  let sameLineConditional := r#"\ifPDFTeX \usepackage{mathtools} \fi \renewcommand{\mathclap}{:=}"#
  let catcodeProbe := r#"\makeatletter \usepackage{mathtools} \@ifpackageloaded{mathtools}{}{} \makeatother"#
  let cases : Array (RenderModel × Array (Doc.Block Verso.Genre.Manual) × Option String × String) := #[
    ({ projectTexPreludeChunks := #[renewal] }, #[], none, renewal),
    ({ projectTexPreludeChunks := #[renewal] }, #[.other Block.conditionalMathPackage #[]], some conditionalMathPreamble, renewal),
    ({ projectTexPreludeChunks := #[renewal] }, #[.other Block.engineOptionsMathPackage #[]], some engineOptionsPreamble, renewal),
    ({ projectTexPreludeChunks := #[sameLineConditional] }, #[], none, sameLineConditional),
    ({ projectTexPreludeChunks := #[catcodeProbe] }, #[], none, catcodeProbe)
  ]
  for (caseModel, extra, expectedPreamble?, marker) in cases do
    IO.FS.withTempDir fun out => do
      let text := { compiledMacroRoot.toPart with
        content := #[.para #[.text "A math-free document."]] ++ extra }
      let (messages, code) ← IO.FS.withIsolatedStreams <| PreviewManifest.blueprintMain text
        (extensionImpls := extension_impls%)
        (options := ["--output", out.toString, "--without-html-single", "--without-html-multi"])
        (config := { emitTeX := true }) (model := caseModel)
        (pdfOptions := { enabled := lualatexAvailable, runs := 1 })
      unless code == 0 do throw <| IO.userError messages
      let tex ← IO.FS.readFile (out / "tex" / "main.tex")
      let guarded := TeX.standardMathPackages.all fun pkg =>
        appearsBefore tex ("\\IfPackageLoadedTF{" ++ pkg ++ "}{}{" ++ TeX.usePackage pkg ++ "}") marker
      unless guarded && appearsBefore tex marker "\\title{" &&
          (match expectedPreamble? with
            | none => true
            | some expected => appearsBefore tex expected "% Blueprint TeX prelude") &&
          (!lualatexAvailable || (← (out / "pdf" / "main.pdf").pathExists)) do
        throw <| IO.userError "Math-free generation did not check standard math packages cleanly at TeX runtime"

-- Checkpoint resumption must use the TeX/HTML assets selected by the original capture.
#eval show IO Unit from do
  let model := widgetPreviewDocBlueprint.model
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
  let originalTable := Macros.texPreludeTableJs model.projectTexPrelude
  try
    saved.save path
    for other in #[{ model with projectTexPreludeChunks := #[otherPrelude] }, {}] do
      let some resumed ← ((HtmlDocument.load .multi cfg path).run
          (other.withExtensions impls)).run logger
        | throw <| IO.userError "Could not resume a captured compiled math chapter"
      unless resumed.text == saved.text && resumed.state == saved.state &&
          Math.projectPreludeChunks? resumed.state == some model.projectTexPreludeChunks &&
          resumed.state.extraJs.toArray.any (·.js == originalTable) &&
          resumed.state.extraJs.toArray.any (·.js == Macros.blueprintMathJs) &&
          !(resumed.state.extraJs.toArray.any (fun js => hasSubstr js.js "ResumeOnly")) do
        throw <| IO.userError "The resuming generator replaced the saved project macro assets"
  finally
    IO.FS.removeDirAll out

end Verso.VersoBlueprintTests.BlueprintTexMacros
