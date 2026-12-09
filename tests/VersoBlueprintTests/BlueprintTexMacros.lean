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

set_option doc.verso false in
/--
Markdown preview uses $\widgetmacro$.

---

The paragraph after the separator.

[Review link](audit:manual) [Valid](https://example.com)

![](diagram.svg)

![](audit:x.svg)

&mdash; [Link](https://example.com)
-/
@[blueprint "widget_markdown"]
def widgetMarkdown : Nat := 0

#docs (Genre.Manual) docstringImages "Docstring images" :=
:::::::
:::definition "widget_swatch" (lean := "compiledMarkdownSwatch") (leanDocstring := "compiledMarkdownSwatch")
:::

:::definition "widget_verso_swatch" (lean := "compiledVersoSwatch") (leanDocstring := "compiledVersoSwatch")
:::
:::::::

def widgetPreviewDocBlueprint : Informal.BlueprintDocument := .capture widgetPreviewDoc.toPart

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let out ← buildFor (Name.mkSimple "widget_preview")
    let some selection := out.previewSelection?
      | return false
    let previewHtml := (← out.renderPreviewHtml).render
    pure (
      selection.facet == .statement &&
      out.validationMessage? == some "Native Lean requirements: unassessed" &&
      selection.key == PreviewCache.statementKey (Name.mkSimple "widget_preview") &&
      !selection.blocks.isEmpty &&
      hasSubstr previewHtml "data-bp-tex-prelude-id=\"default\"" &&
      !hasSubstr previewHtml "data-bp-tex-prelude=\"" &&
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
      hasSubstr html "data-bp-tex-prelude-id=\"default\"" &&
      !hasSubstr html "data-bp-tex-prelude=\"" &&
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
assert.ok(fixture.imageHtml.includes('<img') &&
  fixture.imageHtml.includes('alt="Blueprint preview image"'));
assert.ok(fixture.rowHtml.includes('class="verso-row"') &&
  fixture.rowHtml.includes('align-items: center'));
assert.ok(fixture.rawHtml.includes('<em>raw widget markup</em>'));
assert.ok(fixture.markdownHtml.includes('<p>---</p>') &&
  fixture.markdownHtml.includes('The paragraph after the separator.'));
assert.ok(fixture.markdownHtml.includes('Review link') &&
  !fixture.markdownHtml.includes('href="audit:manual"'), fixture.markdownHtml);
assert.match(fixture.markdownHtml, /<a\b[^>]*href="https:\/\/example\.com"[^>]*>Valid<\/a>/);
assert.match(fixture.markdownHtml, /<img\b[^>]*src="diagram\.svg"/);
assert.ok(fixture.markdownHtml.includes('<p>audit:x.svg</p>') &&
  !fixture.markdownHtml.includes('src="audit:x.svg"'), fixture.markdownHtml);
assert.match(fixture.markdownHtml, /— <a\b[^>]*href="https:\/\/example\.com"[^>]*>Link<\/a>/);

const widgetSource = fixture.widgetJs.replace(/^\s*import .+$/gm, '').replace('export default', 'return');
const runWidgetPreview = (previewHtml, formulas, renderer, projectMacros = fixture.projectMacros) => {
  const effects = [];
  const preview = {
    querySelectorAll(selector) {
      assert.equal(this.innerHTML, previewHtml || '');
      return formulas[selector] ?? [];
    }
  };
  const React = {
    useRef(current) { return { current }; },
    useEffect(effect, dependencies) { effects.push({ effect, dependencies }); },
    createElement(_tag, props, ...children) {
      if (props?.key === 'rv') {
        assert.deepEqual(children, []);
        props.ref.current = preview;
      }
    }
  };
  const widget = Function('React', 'katex', 'window', widgetSource)(React, renderer, window);
  widget({ previewHtml, projectMacros, legends: [] });
  const effect = effects.find(({ dependencies }) =>
    dependencies.length === 2 &&
    dependencies[0] === previewHtml && dependencies[1] === projectMacros);
  assert.ok(effect, 'Widget must install a preview effect keyed by HTML and macros');
  effect.effect();
  assert.equal(preview.innerHTML, previewHtml || '');
};
const formula = (attrs = {}) => ({
  textContent: '\\widgetmacro',
  getAttribute(name) { return attrs[name] ?? null; }
});
for (const html of [fixture.imageHtml, fixture.rowHtml, fixture.markdownHtml]) {
  const match = html.match(/<code class="bp_math inline" data-bp-tex-prelude-id="default">([^<]+)<\/code>/);
  assert.ok(match, html);
  const inline = { ...formula({ 'data-bp-tex-prelude-id': 'default' }), textContent: match[1] };
  const display = formula({ 'data-bp-tex-prelude': '\\def\\widgetmacro{Detached}' });
  const calls = [];
  runWidgetPreview(html, { '.bp_math.inline': [inline], '.bp_math.display': [display] }, {
    render(source, element, options) {
      calls.push([source, options.displayMode]);
      element.rendered = katex.renderToString(source, options);
    }
  });
  assert.deepEqual(calls, [
    [fixture.projectMacros + '\n\\widgetmacro', false],
    ['\\def\\widgetmacro{Detached}\n\\widgetmacro', true]
  ]);
  assert.ok(inline.rendered.includes('katex-mathml') && display.rendered.includes('katex-display'));
}
runWidgetPreview(fixture.rawHtml, {}, undefined);
const surviving = formula();
runWidgetPreview(fixture.imageHtml, { '.bp_math.inline': [formula(), surviving] }, {
  render(_source, element) {
    if (element !== surviving) throw Error('A failed formula must not stop rendering');
    element.rendered = true;
  }
});
assert.equal(surviving.rendered, true);

// The chapter's statement and raw external panel come from the same rendered page.
// Neither bakes chapter-local `data-bp-tex-prelude`; both select the project table
// via `data-bp-tex-prelude-id="default"`.
const math = [...fixture.chapterHtml.matchAll(/<code\b([^>]*)>\\chapterconflict<\/code>/g)]
  .map(match => Object.fromEntries([...match[1].matchAll(/([\w-]+)="([^"]*)"/g)]
    .map(([, name, value]) => [name, value])))
  .filter(attrs => attrs.class?.split(/\s+/).includes('bp_math'));
assert.equal(math.length, 2);
assert.ok(math.every(attrs => attrs['data-bp-tex-prelude-id'] === 'default'));
assert.ok(math.every(attrs => attrs['data-bp-tex-prelude'] === undefined));
const panel = math[1];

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
const checkWidgetPanel = (projectMacros, expected) => {
  const node = new Element(panel, '\\chapterconflict');
  runWidgetPreview(fixture.chapterHtml, { '.bp_math.inline': [node] }, renderer, projectMacros);
  assert.equal(node.html, renderToHtml(expected));
};
checkWidgetPanel('\\def\\chapterconflict{Widget}', 'Widget');
checkWidgetPanel('', 'Second');
// Detached consumers (slide grafts, standalone cache clients) supply the source
// project's prelude via `htmlCache.texPrelude`, even when `window.bpTexPreludeTable`
// is absent or holds another site's table.
delete window.bpTexPreludeTable;
checkPage(root => renderBlueprintMath(root, { texPrelude: fixture.htmlCacheTexPrelude }), [panel], 'Second');
window.bpTexPreludeTable = { default: '\\def\\chapterconflict{OtherSite}' };
checkPage(root => renderBlueprintMath(root, {
  dataApi: { readHtmlCacheTexPrelude: () => fixture.htmlCacheTexPrelude }
}), [panel], 'Second');
// An authoritative empty project prelude (explicit `""` or loaded cache returning `""`)
// must NOT inherit the host site's `window.bpTexPreludeTable`, whereas `null` (unloaded) does.
const checkRawMathInput = (render, expectedInput) => {
  const seen = [];
  const captureRenderer = { render(input, node) { seen.push(input); node.html = input; } };
  const prevKatex = globalThis.katex;
  globalThis.katex = captureRenderer;
  try {
    const formula = new Element(panel, '\\chapterconflict');
    const root = new Element({}, '');
    root.querySelectorAll = selector => selector === '.bp_math.inline' ? [formula] : [];
    render(root);
    assert.deepEqual(seen, [expectedInput]);
  } finally {
    globalThis.katex = prevKatex;
  }
};
checkRawMathInput(root => renderBlueprintMath(root, { texPrelude: '' }), '\\chapterconflict');
checkRawMathInput(root => renderBlueprintMath(root, {
  dataApi: { readHtmlCacheTexPrelude: () => '' }
}), '\\chapterconflict');
checkRawMathInput(root => renderBlueprintMath(root, {
  dataApi: { readHtmlCacheTexPrelude: () => null }
}), '\\def\\chapterconflict{OtherSite}\n\\chapterconflict');
"#

#eval show Lean.Elab.Term.TermElabM Unit from do
  let image ← buildFor (Name.mkSimple "widget_image")
  let row ← buildFor (Name.mkSimple "widget_row")
  let markdown ← buildFor (Name.mkSimple "widget_markdown")
  let imageHtml := (← image.renderPreviewHtml).render
  let rowHtml := (← row.renderPreviewHtml).render
  let markdownHtml := (← markdown.renderPreviewHtml).render
  let model := widgetPreviewDocBlueprint.model
  let (chapterHtml, state) ← renderManualDocHtmlStringAndState extension_impls% chapterA (model := model)
  let previewFiles ← PreviewManifest.buildPreviewDataFiles extension_impls%
    (fun msg => throw <| IO.userError msg) (PreviewManifest.PreparedPreviewState.prepare state)
  unless previewFiles.htmlCache.texPrelude == model.projectTexPrelude do
    throwError "HTML cache must carry the assembled project TeX prelude for detached consumers"
  let tableJs := Macros.texPreludeTableJs model.projectTexPrelude
  unless state.extraJs.toArray.any (·.js == tableJs) &&
      countSubstr chapterHtml "data-bp-tex-prelude-id=\"default\"" == 2 do
    throwError "Chapter A's statement and panel must both select the project macro table"
  let response ← IO.Process.output {
    cmd := "node", args := #["--input-type=module", "--eval", checkMathRenderingJs] }
    (some (Json.mkObj [
      ("imageHtml", toJson imageHtml), ("rowHtml", toJson rowHtml),
      ("markdownHtml", toJson markdownHtml), ("chapterHtml", toJson chapterHtml),
      ("rawHtml", toJson (Lean.Html.raw "<em>raw widget markup</em>").render),
      ("projectMacros", toJson model.projectTexPrelude),
      ("htmlCacheTexPrelude", toJson previewFiles.htmlCache.texPrelude),
      ("tableJs", toJson tableJs),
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

private def lualatexAvailable : IO Bool := do
  -- Local machines with TeX Live would otherwise invoke six full `lualatex` runs
  -- on every `lake test`, while CI validates TeX output without TeX Live.
  -- Set `VBP_RUN_PDF_TESTS=1` (via `run-lean-tests.sh` or `lake lean`) to run the
  -- end-to-end PDF compilation checks; missing TeX prerequisites fail loudly.
  if (← IO.getEnv "VBP_RUN_PDF_TESTS") != some "1" then
    return false
  let ready ←
    try
      let packages ← IO.Process.output {
        cmd := "kpsewhich", args := #["mathtools.sty", "fontspec.sty", "sourcecodepro.sty",
          "sourcesanspro.sty", "sourceserifpro.sty", "tcolorbox.sty", "newunicodechar.sty"] }
      pure (packages.exitCode == 0 && (← IO.Process.output { cmd := "lualatex", args := #["--version"] }).exitCode == 0)
    catch _ => pure false
  unless ready do
    throw <| IO.userError "VBP_RUN_PDF_TESTS=1 requires `lualatex` and TeX Live packages (mathtools, fontspec, sourcecodepro, sourcesanspro, sourceserifpro, tcolorbox, newunicodechar)"
  return true

#eval show IO Unit from do
  let pdfEnabled ← lualatexAvailable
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
        (pdfOptions := { enabled := pdfEnabled, runs := 1 })
      unless code == 0 do throw <| IO.userError messages
      let tex ← IO.FS.readFile (out / "tex" / "main.tex")
      let guarded := TeX.standardMathPackages.all fun pkg =>
        appearsBefore tex ("\\IfPackageLoadedTF{" ++ pkg ++ "}{}{" ++ TeX.usePackage pkg ++ "}") marker
      unless guarded && appearsBefore tex marker "\\title{" &&
          (match expectedPreamble? with
            | none => true
            | some expected => appearsBefore tex expected "% Blueprint TeX prelude") &&
          (!pdfEnabled || (← (out / "pdf" / "main.pdf").pathExists)) do
        throw <| IO.userError "Math-free generation did not check standard math packages cleanly at TeX runtime"

#eval show IO Unit from do
  let model := widgetPreviewDocBlueprint.model
  let impls : ExtensionImpls := extension_impls%
  let html ← renderManualDocHtmlString impls docstringImages (model := model)
  unless hasSubstr html "<img src=\"data:image/png;base64," && hasSubstr html "alt=\"Swatch\"" &&
      hasSubstr html "<img src=\"http://example.invalid/blank.png\"" &&
      hasSubstr html "<img src=\"//assets.example.invalid/swatch.png\" alt=\"CDN swatch\"" &&
      hasSubstr html "<img src=\"swatch.png?v=2\" alt=\"Query swatch\"" &&
      hasSubstr html "<img src=\"swatch.png#fig\" alt=\"Fragment swatch\"" &&
      hasSubstr html "<img src=\"swatch.png\" alt=\"Local swatch\"" &&
      hasSubstr html "<img src=\"https://example.invalid/verso.png\" alt=\"Verso swatch\"" do
    throw <| IO.userError "Docstring images did not preserve their URLs and alt text in HTML"
  let pdfEnabled ← lualatexAvailable
  let pngBytes : ByteArray := ByteArray.mk #[
    137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82,
    0, 0, 0, 1, 0, 0, 0, 1, 8, 2, 0, 0, 0, 144, 119, 83,
    222, 0, 0, 0, 12, 73, 68, 65, 84, 120, 156, 99, 96, 72, 91, 5,
    0, 1, 122, 1, 17, 196, 82, 34, 183, 0, 0, 0, 0, 73, 69, 78,
    68, 174, 66, 96, 130]
  IO.FS.withTempDir fun out => do
    IO.FS.createDirAll (out / "tex")
    IO.FS.writeBinFile (out / "tex" / "swatch.png") pngBytes
    let (messages, code) ← IO.FS.withIsolatedStreams <| PreviewManifest.blueprintMain docstringImages.toPart
      (extensionImpls := impls) (options := ["--output", out.toString, "--without-html-single", "--without-html-multi"])
      (config := { emitTeX := true }) (model := model) (pdfOptions := { enabled := pdfEnabled, runs := 1 })
    unless code == 0 do throw <| IO.userError messages
    let tex ← IO.FS.readFile (out / "tex" / "main.tex")
    unless hasSubstr tex "Swatch" && hasSubstr tex "Verso swatch" && hasSubstr tex "[image]" &&
        hasSubstr tex "CDN swatch" && hasSubstr tex "Query swatch" && hasSubstr tex "Fragment swatch" &&
        hasSubstr tex "\\includegraphics{\"swatch.png\"}" &&
        !hasSubstr tex "data:image/png;base64," && !hasSubstr tex "example.invalid" &&
        !hasSubstr tex "swatch.png?v=2" && !hasSubstr tex "swatch.png#fig" &&
        (!pdfEnabled || (← (out / "pdf" / "main.pdf").pathExists)) do
      throw <| IO.userError "Docstring images must include plain local assets, fall back to alt text for non-file URLs, and compile to PDF"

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
