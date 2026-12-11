/*
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
*/

// Node SSR + VIR unit tests for `VersoBlueprintVir.Widget.Program`:
// loads the real compiled `.virres` runtime and widget program packs via
// `prepareRuntime` and verifies `createShell` (`graphPanel`, `previewPanel`,
// `decodePreview`, `locatePreview`) and `renderPreviewDocument` via `react-dom/server`.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import * as React from "react";
import { renderToStaticMarkup } from "react-dom/server";

import { prepareRuntime } from "../.lake/packages/lean_vir/web/src/vir-runtime.js";
import { decodeResourcePack } from "../.lake/packages/lean_vir/web/src/resources/descriptor.js";
import { createBrowserHostBindings } from "../.lake/packages/lean_vir/web/src/vir-host-bindings.js";
import { createBrowserReactHostBindings } from "../.lake/packages/lean_vir/web/src/vir-react-host-bindings.js";
import katex from "../.lake/packages/verso/vendored-js/katex/katex.mjs";

const packageRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const runtimePackPath = path.join(
  packageRoot,
  ".lake/packages/lean_vir/.vir-generated/VirResourceRuntime.virres",
);
const widgetPackPath = path.join(
  packageRoot,
  ".lake/build/lib/lean/vir-assets/VersoBlueprintVir/Widget/Program.virres",
);

async function openWidgetProgram() {
  const runtimePack = await decodeResourcePack(readFileSync(runtimePackPath));
  const wasmPath = runtimePack.descriptor.fileEntries.find((e) => e.role === "wasm").path;
  const wasmBytes = runtimePack.files.get(wasmPath);
  const runtimeManifest = {
    contentId: runtimePack.contentId,
    descriptor: runtimePack.descriptor,
  };

  const programPack = await decodeResourcePack(readFileSync(widgetPackPath));
  const setPath = programPack.descriptor.fileEntries.find((e) => e.role === "programSet").path;
  const setJson = JSON.parse(new TextDecoder().decode(programPack.files.get(setPath)));
  const irPackageSet = setJson.packages.map((member) => programPack.files.get(member.path));

  const prepared = await prepareRuntime({
    wasmBytes,
    runtimeManifest,
    expectedRuntimeContentId: runtimePack.contentId,
    defaultHostBindings: () =>
      createBrowserHostBindings({
        reactHostBindings: createBrowserReactHostBindings,
      }),
  });
  return prepared.createProgram({ irPackageSet });
}

function makeMathLeaf(prelude = "") {
  return function MathFormula({ source, children: _children, ...attributes }) {
    const displayMode = attributes["data-verso-math-mode"] === "display";
    const html = katex.renderToString(prelude ? `${prelude}\n${source}` : source, {
      displayMode,
      output: "mathml",
      throwOnError: false,
      trust: false,
      macros: {},
    });
    return React.createElement("span", { ...attributes, dangerouslySetInnerHTML: { __html: html } });
  };
}

const mkInline = (name, data, content = []) => ({
  other: { container: { name, id: null, data }, content },
});

const mkBlock = (name, data, content = []) => ({
  other: { container: { name, id: null, data, properties: {} }, content },
});

const sampleBlueprintPart = {
  title: [{ text: "Test Blueprint Chapter" }],
  titleString: "Test Blueprint Chapter",
  metadata: null,
  content: [
    {
      para: [
        { text: "Consider " },
        mkInline("Informal.Math.Inline.bpMath", { mode: "inline", source: "x \\in \\RR" }),
        { text: " citing " },
        mkInline(
          "Informal.Cite.Inline.bpCite",
          { citations: [{ label: "Gauss1801" }], kind: "page", index: "42" },
          [{ text: "see Remark 1" }],
        ),
        { text: " and " },
        mkInline(
          "Informal.Cite.Inline.bpCite",
          { citations: [{ label: "Euler1748" }], kind: "figure", index: "2" },
          [],
        ),
        { text: " with " },
        { link: { content: [{ text: "safe docs" }], url: "https://lean-lang.org" } },
        { text: " and " },
        {
          link: {
            content: [{ text: "blocked command" }],
            url: "command:workbench.action.terminal.new",
          },
        },
        { text: " and " },
        { link: { content: [{ text: "blocked js" }], url: "javascript:alert(1)" } },
        { text: "." },
      ],
    },
    mkBlock(
      "Informal.Block.informal",
      { label: "thm:sample", role: "authoredStatement", count: 1 },
      [
        {
          para: [
            { text: "Using " },
            mkInline("Informal.Inline.informal", { label: "lem:base" }, [{ text: "Base Lemma" }]),
            { text: "." },
          ],
        },
      ],
    ),
    mkBlock(
      "Informal.Block.informal",
      { label: "thm:sample", role: "proof", foldProofBlock: true, count: 1 },
      [{ para: [{ text: "Proof body text." }] }],
    ),
    mkBlock("Informal.Block.externalMarkup", {
      label: "thm:sample",
      display: "summary",
      markup: { language: "tex", slot: "statement", raw: "\\begin{theorem}x\\end{theorem}" },
    }),
    mkBlock("Informal.Block.externalMarkup", {
      label: "thm:sample",
      display: "hidden",
      markup: { language: "tex", slot: "proof", raw: "secret-hidden-markup" },
    }),
    mkBlock("Informal.Commands.Block.graph", {}),
    mkBlock("Informal.Commands.Block.summary", {}),
    mkBlock("Informal.Commands.Block.bibliography", {}),
    mkBlock("Informal.Graft.Block.blueprintGraftNode", { config: { label: "lem:grafted" } }),
    mkBlock("Informal.Source.Block.sourceDocument", {}),
  ],
  subParts: [],
};

test("VersoBlueprintVir.Widget renders Blueprint Cast preview, KaTeX MathML, and source-map locate", async () => {
  const program = await openWidgetProgram();
  try {
    const mathLeaf = makeMathLeaf("\\newcommand{\\RR}{\\mathbb{R}}");
    const directNode = program.call(
      "VersoBlueprint.Vir.Widget.renderPreviewDocument",
      JSON.stringify(sampleBlueprintPart),
      mathLeaf,
    );
    const html = renderToStaticMarkup(directNode);
    assert.match(html, /Test Blueprint Chapter/);
    assert.match(html, /<math[\s>]/, "expected KaTeX MathML output");
    assert.match(html, /\[Gauss1801, p\. 42, see Remark 1\]/, "expected bpCite pill with locator and authored note");
    assert.match(html, /\[Euler1748, Figure 2\]/, "expected canonical Figure locator");
    assert.match(html, /data-bp-label="thm:sample"/, "expected Blueprint statement/proof card");
    assert.match(html, /Base Lemma/, "expected Informal.Inline.informal link text");
    assert.match(html, /Proof body text\./, "expected proof body");
    assert.match(html, /<details[^>]*data-verso-kind="blueprint-proof"/, "expected folded proof details");
    assert.match(html, /External TeX markup \(statement\)/, "expected summary externalMarkup");
    assert.doesNotMatch(html, /secret-hidden-markup/, "hidden externalMarkup must not expose raw source");
    assert.match(html, /Blueprint dependency graph/, "expected Commands.Block.graph placeholder");
    assert.match(html, /Blueprint status summary/, "expected Commands.Block.summary placeholder");
    assert.match(html, /Bibliography \(assembled during site build\)/, "expected Commands.Block.bibliography placeholder");
    assert.match(html, /Grafted blueprint node: lem:grafted/, "expected Graft.Block.blueprintGraftNode label");
    assert.doesNotMatch(html, /\[block extension:/, "every tested Blueprint block extension must be handled");
    assert.match(
      html,
      /<a[^>]*href="https:\/\/lean-lang\.org"[^>]*rel="noopener noreferrer"[^>]*>safe docs<\/a>/,
      "expected safe https link",
    );
    assert.doesNotMatch(
      html,
      /href="command:/,
      "command: URIs must never be emitted as clickable hrefs in Infoview preview",
    );
    assert.doesNotMatch(
      html,
      /href="javascript:/,
      "javascript: URIs must never be emitted as clickable hrefs in Infoview preview",
    );
    assert.match(html, /class="vbp-preview-inert-link"[^>]*>blocked command<\/span>/);
    assert.match(html, /class="vbp-preview-inert-link"[^>]*>blocked js<\/span>/);

    const shell = program.call("VersoBlueprint.Vir.Widget.createShell", mathLeaf);
    assert.equal(typeof shell.graphPanel, "function");
    assert.equal(typeof shell.previewPanel, "function");
    assert.equal(typeof shell.decodePreview, "function");
    assert.equal(typeof shell.locatePreview, "function");

    const sourceMap = {
      entries: [
        {
          path: "part-root-heading",
          range: { start: { line: 0, character: 0 }, end: { line: 0, character: 22 } },
        },
        {
          path: "part-root-block-1",
          range: { start: { line: 5, character: 0 }, end: { line: 8, character: 3 } },
        },
      ],
    };
    const decoded = shell.decodePreview({
      uri: "file:///tmp/Test.lean",
      version: 3,
      hasErrors: false,
      documentJson: JSON.stringify(sampleBlueprintPart),
      sourceMapJson: JSON.stringify(sourceMap),
    });
    assert.equal(decoded.ok, true);

    const located = shell.locatePreview(decoded.value, "part-root-block-1");
    assert.equal(located.found, true);
    assert.deepEqual(located.range, {
      start: { line: 5, character: 0 },
      end: { line: 8, character: 3 },
    });
    const missingLoc = shell.locatePreview(decoded.value, "part-root-block-99");
    assert.equal(missingLoc.found, false);

    const previewHtml = renderToStaticMarkup(
      React.createElement(shell.previewPanel, {
        optionVerified: true,
        hasManualDoc: true,
        statusMessage: "",
        matchesSelection: true,
        followCursor: true,
        debug: false,
        highlightChanges: false,
        onToggleFollowCursor: () => {},
        onToggleDebug: () => {},
        onToggleHighlightChanges: () => {},
        onDoubleClick: () => {},
        sectionRef: null,
        headerRef: null,
        data: decoded.value,
        previous: null,
        cursorLine: 6,
        cursorCharacter: 2,
        reportJson: null,
      }),
    );
    assert.match(previewHtml, /class="vbp-live-preview-panel"/);
    assert.match(previewHtml, /<style>[\s\S]*\.vbp-card-statement/, "PreviewPanel must emit its own stylesheet");
    assert.match(previewHtml, /Blueprint Preview/);
    assert.match(previewHtml, /title="Double-click a block to jump to its source"/);
    assert.match(previewHtml, /vir-verso-block-focused/, "expected cursor line 6 to outline block-1");
    assert.match(
      previewHtml,
      /<details[^>]*data-bp-label="thm:sample"[^>]*>[\s\S]*<summary class="vbp-card-summary"><span class="vbp-card-header"><span class="vbp-card-kind">Proof<\/span><\/span><\/summary>/,
      "proof header must omit duplicate label chip while retaining data-bp-label",
    );

    const errorPreviewHtml = renderToStaticMarkup(
      React.createElement(shell.previewPanel, {
        optionVerified: true,
        hasManualDoc: true,
        statusKind: "error",
        statusMessage: "Preview failed",
        onRetry: () => {},
        matchesSelection: false,
        followCursor: true,
        debug: false,
        highlightChanges: false,
        onToggleFollowCursor: () => {},
        onToggleDebug: () => {},
        onToggleHighlightChanges: () => {},
        onDoubleClick: () => {},
        sectionRef: null,
        headerRef: null,
        data: decoded.value,
        previous: null,
        cursorLine: 6,
        cursorCharacter: 2,
        reportJson: null,
      }),
    );
    assert.match(errorPreviewHtml, /vbp-preview-status-error[^>]*>Preview failed<\/span>/);
    assert.match(errorPreviewHtml, /class="vbp-preview-retry-btn"[^>]*>Retry<\/button>/);

    // Prepending a new Blueprint theorem before unchanged theorems must mark only the
    // newly inserted theorem as changed even when elaborated `sourceLocation` and `count`
    // shift on the unchanged theorems (verifying Blueprint blockIdentity? + sameBlock).
    const mkThm = (label, body, count, startLine) =>
      mkBlock(
        "Informal.Block.informal",
        {
          label,
          role: "authoredStatement",
          count,
          sourceLocation: {
            found: {
              file: "Identity.lean",
              line: startLine,
              column: 0,
              endLine: startLine + 2,
              endColumn: 3,
            },
          },
        },
        [{ para: [{ text: body }] }],
      );
    const prevPart = {
      title: [{ text: "Identity Test" }],
      titleString: "Identity Test",
      metadata: null,
      content: [
        mkThm("thm:a", "Theorem A body.", 1, 10),
        mkThm("thm:b", "Theorem B body.", 2, 15),
      ],
      subParts: [],
    };
    const nextPart = {
      title: [{ text: "Identity Test" }],
      titleString: "Identity Test",
      metadata: null,
      content: [
        mkThm("thm:c", "Theorem C body.", 1, 10),
        mkThm("thm:a", "Theorem A body.", 2, 20),
        mkThm("thm:b", "Theorem B body.", 3, 25),
      ],
      subParts: [],
    };
    const prevDecoded = shell.decodePreview({
      uri: "file:///tmp/Identity.lean",
      version: 1,
      hasErrors: false,
      documentJson: JSON.stringify(prevPart),
      sourceMapJson: JSON.stringify({ entries: [] }),
    });
    const nextDecoded = shell.decodePreview({
      uri: "file:///tmp/Identity.lean",
      version: 2,
      hasErrors: false,
      documentJson: JSON.stringify(nextPart),
      sourceMapJson: JSON.stringify({ entries: [] }),
    });
    assert.equal(prevDecoded.ok, true);
    assert.equal(nextDecoded.ok, true);
    const diffHtml = renderToStaticMarkup(
      React.createElement(shell.previewPanel, {
        optionVerified: true,
        hasManualDoc: true,
        statusMessage: "",
        matchesSelection: true,
        followCursor: false,
        debug: true,
        highlightChanges: true,
        onToggleFollowCursor: () => {},
        onToggleDebug: () => {},
        onToggleHighlightChanges: () => {},
        onDoubleClick: () => {},
        sectionRef: null,
        headerRef: null,
        data: nextDecoded.value,
        previous: prevDecoded.value,
        cursorLine: null,
        cursorCharacter: null,
        reportJson: null,
      }),
    );
    assert.match(
      diffHtml,
      /vir-verso-block-changed[^>]*data-bp-label="thm:c"|data-bp-label="thm:c"[^>]*vir-verso-block-changed/,
      "newly prepended theorem C must be highlighted as changed",
    );
    assert.doesNotMatch(
      diffHtml,
      /vir-verso-block-changed[^>]*data-bp-label="thm:a"|data-bp-label="thm:a"[^>]*vir-verso-block-changed/,
      "unchanged shifted theorem A must not be highlighted as changed",
    );
    assert.doesNotMatch(
      diffHtml,
      /vir-verso-block-changed[^>]*data-bp-label="thm:b"|data-bp-label="thm:b"[^>]*vir-verso-block-changed/,
      "unchanged shifted theorem B must not be highlighted as changed",
    );

    const hiddenPreviewHtml = renderToStaticMarkup(
      React.createElement(shell.previewPanel, {
        optionVerified: true,
        hasManualDoc: false,
        statusMessage: "",
        matchesSelection: false,
        followCursor: true,
        debug: false,
        highlightChanges: false,
        onToggleFollowCursor: () => {},
        onToggleDebug: () => {},
        onToggleHighlightChanges: () => {},
        onDoubleClick: () => {},
        sectionRef: null,
        headerRef: null,
        data: null,
        previous: null,
        cursorLine: -1,
        cursorCharacter: -1,
        reportJson: null,
      }),
    );
    assert.equal(hiddenPreviewHtml, "", "non-Manual files must render empty preview");
  } finally {
    program.dispose();
  }
});

test("VersoBlueprintVir.Widget GraphPanel renders toolbar, strips guillemets, and guards unsafe SVG ids", async () => {
  const program = await openWidgetProgram();
  try {
    const shell = program.call("VersoBlueprint.Vir.Widget.createShell", null);
    const StubGraphviz = ({ dot, style }) =>
      React.createElement("div", { "data-stub-dot": dot, "data-stub-height": style?.height ?? "" });
    const StubMaximizable = ({ children }) => React.createElement("div", { "data-stub-max": "1" }, children);

    const safeHtml = renderToStaticMarkup(
      React.createElement(shell.graphPanel, {
        panelId: "vbp-lg-test1",
        optionVerified: true,
        ready: true,
        enabled: true,
        hops: 2,
        cone: "up",
        focusLabel: "«thm:Cohn-Elkies»",
        activeSvgId: "bp_node_42",
        dot: "digraph { a -> b }",
        hasView: true,
        hasNodes: true,
        totalNodes: 10,
        shownNodes: 3,
        warnings: ["sample warning"],
        notes: [{ message: "Showing live nodes only", detail: "missing manifest" }],
        error: null,
        centerOnVertex: undefined,
        onSelectHops: () => {},
        onSelectCone: () => {},
        onRefresh: () => {},
        attributer: () => {},
        onClickNode: () => {},
        GraphvizDisplay: StubGraphviz,
        Maximizable: StubMaximizable,
      }),
    );
    assert.match(safeHtml, /Blueprint Graph \(3 \/ 10 nodes\)/);
    assert.match(safeHtml, /title="Focused on thm:Cohn-Elkies"[^>]*>◎ thm:Cohn-Elkies</, "expected guillemets stripped and focus glyph");
    assert.match(safeHtml, /#vbp-lg-test1 svg g\.node#bp_node_42/, "expected scoped focus CSS");
    assert.match(safeHtml, /aria-label="Dependency direction"/);
    assert.match(safeHtml, /Uses ↑/);
    assert.match(safeHtml, /Used by ↓/);
    assert.match(safeHtml, /data-stub-height="260px"/, "expected content-sized graph height");
    assert.match(safeHtml, /class="vbp-live-graph-note" title="missing manifest">Showing live nodes only<\/p>/);
    assert.match(safeHtml, /sample warning/);

    // Unsafe SVG id with CSS injection attempt must NOT be interpolated into <style>.
    const unsafeHtml = renderToStaticMarkup(
      React.createElement(shell.graphPanel, {
        panelId: "vbp-lg-test2",
        optionVerified: true,
        ready: true,
        enabled: true,
        hops: null,
        cone: "both",
        focusLabel: null,
        activeSvgId: "x} body{display:none",
        dot: "digraph {}",
        hasView: true,
        hasNodes: true,
        totalNodes: 2,
        shownNodes: 2,
        warnings: [],
        notes: [],
        error: null,
        centerOnVertex: undefined,
        onSelectHops: () => {},
        onSelectCone: () => {},
        onRefresh: () => {},
        attributer: () => {},
        onClickNode: () => {},
        GraphvizDisplay: StubGraphviz,
        Maximizable: StubMaximizable,
      }),
    );
    assert.doesNotMatch(unsafeHtml, /display:none/, "unsafe SVG id must be rejected from CSS");
    assert.match(unsafeHtml, /aria-label="Dependency direction"[^>]*><button[^>]*disabled=""/, "All mode disables direction buttons instead of reflowing");
    assert.match(unsafeHtml, /data-stub-height="200px"/, "expected 2-node graph height of 200px");
  } finally {
    program.dispose();
  }
});
