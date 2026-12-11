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
import { registerHooks } from "node:module";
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

async function openWidgetProgram({ onElement } = {}) {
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
        reactHostBindings: (lifecycle) => {
          const base = createBrowserReactHostBindings(lifecycle);
          if (!onElement) return base;
          return {
            ...base,
            "react.node.createElement": (elementType, props, children) => {
              onElement(elementType, props);
              return base["react.node.createElement"](elementType, props, children);
            },
          };
        },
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
  const createdButtons = [];
  const program = await openWidgetProgram({
    onElement: (elementType, props) => {
      if (elementType === "button" && props) {
        createdButtons.push(props);
      }
    },
  });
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
      nodeHeadersJson: JSON.stringify([
        {
          label: "thm:sample",
          kind: "theorem",
          numberText: "1.2",
          captionText: null,
          proofOf: null,
          statementLocation: null,
          decls: [
            {
              name: "MyProject.sampleTheorem",
              badge: {
                className: "bp_external_decl_ok",
                markSuffix: "proved",
                symbol: "✓",
                title: "complete",
              },
              location: {
                uri: "file:///tmp/MyProject.lean",
                line: 10,
                character: 0,
                endLine: 10,
                endCharacter: 20,
              },
            },
          ],
          proofDecls: [],
        },
      ]),
    });
    assert.equal(decoded.ok, true);
    assert.equal(typeof shell.decodeCursorCard, "function");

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
        onRevealLocation: () => {},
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
    assert.match(previewHtml, /class="vbp-card-kind">Theorem 1\.2<\/span>/, "expected shared BlockHeader Theorem 1.2 heading");
    assert.match(previewHtml, /vbp-decl-status-proved vbp-decl-pill-link[^>]*>✓ sampleTheorem<\/button>/, "expected clickable proved decl pill");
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
    assert.equal(hiddenPreviewHtml, "", "non-Manual files without cursorCard must render empty preview");

    // Plain `.lean` file with cursor on `@[blueprint "thm:sample"]` renders Blueprint Statement card.
    const stmtPart = {
      title: [],
      titleString: "",
      metadata: null,
      content: [
        {
          para: [
            { text: "Every " },
            mkInline("Informal.Math.Inline.bpMath", { mode: "inline", source: "x \\in \\RR" }),
            { text: " works." },
          ],
        },
      ],
      subParts: [],
    };
    const decodedCard = shell.decodeCursorCard({
      uri: "file:///tmp/MyProject.lean",
      version: 1,
      headerJson: JSON.stringify({
        label: "thm:sample",
        kind: "theorem",
        numberText: "1.2",
        captionText: null,
        proofOf: null,
        statementLocation: {
          uri: "file:///tmp/Blueprint.lean",
          line: 15,
          character: 0,
          endLine: 15,
          endCharacter: 20,
        },
        decls: [
          {
            name: "MyProject.sampleTheorem",
            badge: {
              className: "bp_external_decl_ok",
              markSuffix: "proved",
              symbol: "✓",
              title: "complete",
            },
            location: {
              uri: "file:///tmp/MyProject.lean",
              line: 10,
              character: 0,
              endLine: 10,
              endCharacter: 20,
            },
          },
        ],
        proofDecls: [],
      }),
      statementDocumentJson: JSON.stringify(stmtPart),
    });
    assert.equal(decodedCard.ok, true);
    const cursorCardHtml = renderToStaticMarkup(
      React.createElement(shell.previewPanel, {
        optionVerified: true,
        hasManualDoc: false,
        cursorCard: decodedCard.value,
        onRevealLocation: () => {},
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
        data: null,
        previous: null,
        cursorLine: -1,
        cursorCharacter: -1,
        reportJson: null,
      }),
    );
    assert.match(cursorCardHtml, /Blueprint Statement/);
    assert.match(cursorCardHtml, /Theorem 1\.2/);
    assert.match(cursorCardHtml, /✓ sampleTheorem/);
    assert.match(cursorCardHtml, /<math[\s>]/, "expected KaTeX MathML inside cursor statement card");

    // Without statementDocumentJson, card shows clickable Open Blueprint statement button when in another file.
    const emptyBodyCard = shell.decodeCursorCard({
      uri: "file:///tmp/MyProject.lean",
      version: 1,
      headerJson: JSON.stringify({
        label: "lem:remote",
        kind: "lemma",
        numberText: null,
        captionText: null,
        proofOf: null,
        statementLocation: {
          uri: "file:///tmp/Blueprint.lean",
          line: 40,
          character: 0,
          endLine: 40,
          endCharacter: 18,
        },
        decls: [],
        proofDecls: [],
      }),
      statementDocumentJson: null,
    });
    assert.equal(emptyBodyCard.ok, true);
    const emptyBodyHtml = renderToStaticMarkup(
      React.createElement(shell.previewPanel, {
        optionVerified: true,
        hasManualDoc: false,
        cursorCard: emptyBodyCard.value,
        onRevealLocation: () => {},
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
        data: null,
        previous: null,
        cursorLine: -1,
        cursorCharacter: -1,
        reportJson: null,
      }),
    );
    assert.match(emptyBodyHtml, /Open Blueprint statement →/);

    // Detached proof renders `Proof of <displayTitle>` via shared BlockHeader.proofTitle,
    // while an attached proof (count=1) for the same label keeps plain `Proof` via detachedProofCounts.
    const detachedDecoded = shell.decodePreview({
      uri: "file:///tmp/Detached.lean",
      version: 1,
      hasErrors: false,
      documentJson: JSON.stringify({
        title: [{ text: "Detached" }],
        titleString: "Detached",
        metadata: null,
        content: [
          mkBlock(
            "Informal.Block.informal",
            { label: "thm:detached", role: "authoredStatement", count: 1 },
            [{ para: [{ text: "Statement body." }] }],
          ),
          mkBlock(
            "Informal.Block.informal",
            { label: "thm:detached", role: "proof", foldProofBlock: false, count: 1 },
            [{ para: [{ text: "Attached proof body." }] }],
          ),
          { para: [{ text: "Separator." }] },
          mkBlock(
            "Informal.Block.informal",
            { label: "thm:detached", role: "proof", foldProofBlock: false, count: 1 },
            [{ para: [{ text: "Detached proof body." }] }],
          ),
        ],
        subParts: [],
      }),
      sourceMapJson: JSON.stringify({ entries: [] }),
      nodeHeadersJson: JSON.stringify([
        {
          label: "thm:detached",
          kind: "theorem",
          numberText: "1.2",
          captionText: null,
          proofOf: "Theorem 1.2",
          detachedProofIndices: [1],
          statementLocation: null,
          decls: [],
          proofDecls: [],
        },
      ]),
    });
    assert.equal(detachedDecoded.ok, true);
    const detachedHtml = renderToStaticMarkup(
      React.createElement(shell.previewPanel, {
        optionVerified: true,
        hasManualDoc: true,
        statusMessage: "",
        matchesSelection: true,
        followCursor: false,
        debug: false,
        highlightChanges: false,
        onToggleFollowCursor: () => {},
        onToggleDebug: () => {},
        onToggleHighlightChanges: () => {},
        onDoubleClick: () => {},
        sectionRef: null,
        headerRef: null,
        data: detachedDecoded.value,
        previous: null,
        cursorLine: null,
        cursorCharacter: null,
        reportJson: null,
      }),
    );
    const attachedProofIdx = detachedHtml.indexOf("Attached proof body.");
    const detachedProofIdx = detachedHtml.indexOf("Detached proof body.");
    assert.ok(attachedProofIdx > 0 && detachedProofIdx > attachedProofIdx, "expected both proof bodies");
    assert.match(
      detachedHtml.slice(0, attachedProofIdx),
      /<span class="vbp-card-kind">Proof<\/span>/,
      "attached proof occurrence (count=1) must render plain Proof",
    );
    assert.match(
      detachedHtml.slice(attachedProofIdx, detachedProofIdx),
      /<span class="vbp-card-kind">Proof of Theorem 1\.2<\/span>/,
      "detached proof occurrence (count=2) must display Proof of Theorem 1.2",
    );

    // Proof-only declarations appear on the proof card, not on the statement card.
    const placementDecoded = shell.decodePreview({
      uri: "file:///tmp/Placement.lean",
      version: 1,
      hasErrors: false,
      documentJson: JSON.stringify({
        title: [{ text: "Placement" }],
        titleString: "Placement",
        metadata: null,
        content: [
          mkBlock("Informal.Block.informal", { label: "thm:place", role: "authoredStatement", count: 1 }, [
            { para: [{ text: "Stmt." }] },
          ]),
          mkBlock(
            "Informal.Block.informal",
            { label: "thm:place", role: "proof", foldProofBlock: false, count: 1 },
            [{ para: [{ text: "Pf." }] }],
          ),
        ],
        subParts: [],
      }),
      sourceMapJson: JSON.stringify({ entries: [] }),
      nodeHeadersJson: JSON.stringify([
        {
          label: "thm:place",
          kind: "theorem",
          numberText: "2.1",
          captionText: null,
          proofOf: null,
          statementLocation: null,
          decls: [
            {
              name: "Pkg.stmtDecl",
              badge: { className: "bp_external_decl_ok", markSuffix: "proved", symbol: "✓", title: "complete" },
              location: null,
            },
          ],
          proofDecls: [
            {
              name: "Pkg.proofOnlyDecl",
              badge: { className: "bp_external_decl_ok", markSuffix: "proved", symbol: "✓", title: "complete" },
              location: null,
            },
          ],
        },
      ]),
    });
    assert.equal(placementDecoded.ok, true);
    const placementHtml = renderToStaticMarkup(
      React.createElement(shell.previewPanel, {
        optionVerified: true,
        hasManualDoc: true,
        statusMessage: "",
        matchesSelection: true,
        followCursor: false,
        debug: false,
        highlightChanges: false,
        onToggleFollowCursor: () => {},
        onToggleDebug: () => {},
        onToggleHighlightChanges: () => {},
        onDoubleClick: () => {},
        sectionRef: null,
        headerRef: null,
        data: placementDecoded.value,
        previous: null,
        cursorLine: null,
        cursorCharacter: null,
        reportJson: null,
      }),
    );
    const bodyHtml = placementHtml.slice(placementHtml.indexOf("</style>"));
    const stmtIdx = bodyHtml.indexOf('data-verso-kind="blueprint-statement"');
    const proofIdx = bodyHtml.indexOf('data-verso-kind="blueprint-proof"');
    assert.ok(stmtIdx >= 0 && proofIdx > stmtIdx, "expected statement and proof cards");
    const stmtSlice = bodyHtml.slice(stmtIdx, proofIdx);
    const proofSlice = bodyHtml.slice(proofIdx);
    assert.match(stmtSlice, /✓ stmtDecl/, "statement header must show statement decl");
    assert.doesNotMatch(stmtSlice, /proofOnlyDecl/, "statement header must not show proof-only decl");
    assert.match(proofSlice, /✓ proofOnlyDecl/, "proof header must show proof-only decl");
    assert.doesNotMatch(proofSlice, /stmtDecl/, "proof header must not duplicate statement decl");

    // Invoke real onClick handlers captured during React render for both the declaration pill
    // and Open Blueprint statement button with a receiver-dependent SyntheticEvent.stopPropagation()
    // to ensure `this` stays bound on real React events.
    const revealed = [];
    createdButtons.length = 0;
    renderToStaticMarkup(
      React.createElement(shell.previewPanel, {
        optionVerified: true,
        hasManualDoc: true,
        onRevealLocation: (loc) => revealed.push(loc),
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
    const declBtn = createdButtons.find((props) =>
      String(props.className ?? "").includes("vbp-decl-pill-link"),
    );
    assert.ok(declBtn && typeof declBtn.onClick === "function", "expected clickable decl pill button");
    let declStopped = false;
    declBtn.onClick({
      nativeEvent: { stopPropagation() { declStopped = true; } },
      stopPropagation() { this.nativeEvent.stopPropagation(); },
    });
    assert.equal(declStopped, true, "decl pill click must call ev.stopPropagation() with bound receiver");
    assert.deepEqual(revealed, [
      {
        uri: "file:///tmp/MyProject.lean",
        range: { start: { line: 10, character: 0 }, end: { line: 10, character: 20 } },
      },
    ]);

    const openRevealed = [];
    createdButtons.length = 0;
    renderToStaticMarkup(
      React.createElement(shell.previewPanel, {
        optionVerified: true,
        hasManualDoc: false,
        cursorCard: emptyBodyCard.value,
        onRevealLocation: (loc) => openRevealed.push(loc),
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
        data: null,
        previous: null,
        cursorLine: -1,
        cursorCharacter: -1,
        reportJson: null,
      }),
    );
    const openBtn = createdButtons.find((props) =>
      String(props.className ?? "").includes("vbp-open-stmt-btn"),
    );
    assert.ok(openBtn && typeof openBtn.onClick === "function", "expected Open Blueprint statement button");
    let openStopped = false;
    openBtn.onClick({
      nativeEvent: { stopPropagation() { openStopped = true; } },
      stopPropagation() { this.nativeEvent.stopPropagation(); },
    });
    assert.equal(openStopped, true, "Open Blueprint statement click must call ev.stopPropagation() with bound receiver");
    assert.deepEqual(openRevealed, [
      {
        uri: "file:///tmp/Blueprint.lean",
        range: { start: { line: 40, character: 0 }, end: { line: 40, character: 18 } },
      },
    ]);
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
        theme: "dark",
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
    assert.match(safeHtml, /data-vbp-theme="dark"/, "expected dark theme legend");
    assert.match(safeHtml, /#252a33/, "expected dark palette neutral swatch in legend");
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

    // Unified BlueprintPanel tests: `#doc` tabbed mode (Preview default + Graph tab),
    // `#doc` without graph, plain `.lean` Graph + Statement card, and collapsed state.
    assert.equal(typeof shell.blueprintPanel, "function");
    const decodedDoc = shell.decodePreview({
      uri: "file:///tmp/TabbedDoc.lean",
      version: 1,
      hasErrors: false,
      documentJson: JSON.stringify(sampleBlueprintPart),
      sourceMapJson: JSON.stringify({ entries: [] }),
      nodeHeadersJson: "[]",
    });
    assert.equal(decodedDoc.ok, true);
    const decodedCard = shell.decodeCursorCard({
      uri: "file:///tmp/Plain.lean",
      version: 1,
      headerJson: JSON.stringify({
        label: "thm:sample",
        kind: "theorem",
        numberText: "1.2",
        captionText: null,
        proofOf: null,
        statementLocation: null,
        decls: [],
        proofDecls: [],
      }),
      statementDocumentJson: null,
    });
    assert.equal(decodedCard.ok, true);

    const commonGraphProps = {
      panelId: "vbp-lg-tab",
      embedded: true,
      optionVerified: true,
      ready: true,
      enabled: true,
      hops: 2,
      cone: "both",
      theme: "dark",
      focusLabel: "«thm:sample»",
      activeSvgId: "bp_node_1",
      dot: "digraph { a -> b }",
      hasView: true,
      hasNodes: true,
      totalNodes: 4,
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
    };
    const commonPreviewProps = {
      embedded: true,
      optionVerified: true,
      hasManualDoc: true,
      cursorCard: null,
      onRevealLocation: () => {},
      statusKind: "ready",
      statusMessage: "",
      onRetry: () => {},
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
      data: decodedDoc.value,
      previous: null,
      cursorLine: -1,
      cursorCharacter: -1,
      reportJson: null,
    };

    const docPreviewDefaultHtml = renderToStaticMarkup(
      React.createElement(shell.blueprintPanel, {
        panelId: "vbp-bp-1",
        optionVerified: true,
        isOpen: true,
        onToggleOpen: () => {},
        hasManualDoc: true,
        showGraph: true,
        hasCursorCard: false,
        hasGraphNodes: true,
        shownNodes: 2,
        totalNodes: 4,
        focusLabel: "«thm:sample»",
        activeTab: "preview",
        onSelectPreview: () => {},
        onSelectGraph: () => {},
        onTabKeyDown: () => {},
        graphProps: commonGraphProps,
        previewProps: commonPreviewProps,
      }),
    );
    assert.match(docPreviewDefaultHtml, /class="vbp-blueprint-panel"/);
    assert.match(docPreviewDefaultHtml, /role="tablist"/);
    assert.match(docPreviewDefaultHtml, /data-vbp-tab="preview"[^>]*>Preview<\/button>/);
    assert.match(docPreviewDefaultHtml, /aria-selected="true"[^>]*data-vbp-tab="preview"/);
    assert.match(docPreviewDefaultHtml, /aria-selected="false"[^>]*data-vbp-tab="graph"[^>]*>Graph \(2\/4\)<\/button>/);
    assert.match(docPreviewDefaultHtml, /id="vbp-bp-1-panel-graph" role="tabpanel" aria-labelledby="vbp-bp-1-tab-graph" hidden=""/, "Graph tabpanel wrapper stays mounted so aria-controls is always valid");
    assert.match(docPreviewDefaultHtml, /\[data-vbp-linked="true"\]/, "PreviewPanel CSS must style data-vbp-linked attribute directly");
    assert.match(docPreviewDefaultHtml, /◎ thm:sample/);
    assert.match(docPreviewDefaultHtml, /Test Blueprint Chapter/);
    assert.doesNotMatch(docPreviewDefaultHtml, /data-stub-dot="digraph/, "GraphvizDisplay must not mount while Preview tab is active");

    const docGraphTabHtml = renderToStaticMarkup(
      React.createElement(shell.blueprintPanel, {
        panelId: "vbp-bp-2",
        optionVerified: true,
        isOpen: true,
        onToggleOpen: () => {},
        hasManualDoc: true,
        showGraph: true,
        hasCursorCard: false,
        hasGraphNodes: true,
        shownNodes: 2,
        totalNodes: 4,
        focusLabel: "«thm:sample»",
        activeTab: "graph",
        onSelectPreview: () => {},
        onSelectGraph: () => {},
        onTabKeyDown: () => {},
        graphProps: commonGraphProps,
        previewProps: commonPreviewProps,
      }),
    );
    assert.match(docGraphTabHtml, /aria-selected="true"[^>]*data-vbp-tab="graph"/);
    assert.match(docGraphTabHtml, /aria-labelledby="vbp-bp-2-tab-preview" hidden=""/, "Preview tabpanel stays mounted while hidden");
    assert.match(docGraphTabHtml, /class="vbp-live-graph-panel vbp-live-graph-embedded"/);
    assert.match(docGraphTabHtml, /data-vbp-graph-summary="Blueprint Graph \(2 \/ 4 nodes\)"/);
    assert.match(docGraphTabHtml, /data-stub-dot="digraph/);

    const docNoGraphHtml = renderToStaticMarkup(
      React.createElement(shell.blueprintPanel, {
        panelId: "vbp-bp-3",
        optionVerified: true,
        isOpen: true,
        onToggleOpen: () => {},
        hasManualDoc: true,
        showGraph: false,
        hasCursorCard: false,
        hasGraphNodes: false,
        shownNodes: 0,
        totalNodes: 0,
        focusLabel: null,
        activeTab: "preview",
        onSelectPreview: () => {},
        onSelectGraph: () => {},
        onTabKeyDown: () => {},
        graphProps: commonGraphProps,
        previewProps: commonPreviewProps,
      }),
    );
    assert.doesNotMatch(docNoGraphHtml, /role="tablist"/, "#doc without graph omits redundant tab bar");
    assert.match(docNoGraphHtml, /Blueprint Preview/);

    const docGraphCollapsedHtml = renderToStaticMarkup(
      React.createElement(shell.blueprintPanel, {
        panelId: "vbp-bp-2c",
        optionVerified: true,
        isOpen: false,
        onToggleOpen: () => {},
        hasManualDoc: true,
        showGraph: true,
        hasCursorCard: false,
        hasGraphNodes: true,
        shownNodes: 2,
        totalNodes: 4,
        focusLabel: "«thm:sample»",
        activeTab: "graph",
        onSelectPreview: () => {},
        onSelectGraph: () => {},
        onTabKeyDown: () => {},
        graphProps: commonGraphProps,
        previewProps: commonPreviewProps,
      }),
    );
    assert.doesNotMatch(docGraphCollapsedHtml, /data-stub-dot="digraph/, "collapsed tabbed panel must not mount GraphvizDisplay");

    const plainLeanOpenHtml = renderToStaticMarkup(
      React.createElement(shell.blueprintPanel, {
        panelId: "vbp-bp-4-open",
        optionVerified: true,
        isOpen: true,
        onToggleOpen: () => {},
        hasManualDoc: false,
        showGraph: true,
        hasCursorCard: true,
        hasGraphNodes: true,
        shownNodes: 2,
        totalNodes: 4,
        focusLabel: "«thm:sample»",
        activeTab: "preview",
        onSelectPreview: () => {},
        onSelectGraph: () => {},
        onTabKeyDown: () => {},
        graphProps: commonGraphProps,
        previewProps: {
          ...commonPreviewProps,
          hasManualDoc: false,
          cursorCard: decodedCard.value,
        },
      }),
    );
    assert.doesNotMatch(plainLeanOpenHtml, /role="tablist"/, "plain .lean mode shows Graph and Statement card together without tabs");
    assert.match(plainLeanOpenHtml, /data-stub-dot="digraph/, "open plain .lean mode mounts embedded Graph");
    assert.match(plainLeanOpenHtml, /class="vbp-cursor-card-heading">Blueprint Statement<\/div>/, "open plain .lean mode mounts embedded Statement card");

    const plainLeanCollapsedHtml = renderToStaticMarkup(
      React.createElement(shell.blueprintPanel, {
        panelId: "vbp-bp-4",
        optionVerified: true,
        isOpen: false,
        onToggleOpen: () => {},
        hasManualDoc: false,
        showGraph: true,
        hasCursorCard: true,
        hasGraphNodes: true,
        shownNodes: 2,
        totalNodes: 4,
        focusLabel: "«thm:sample»",
        activeTab: "preview",
        onSelectPreview: () => {},
        onSelectGraph: () => {},
        onTabKeyDown: () => {},
        graphProps: commonGraphProps,
        previewProps: {
          ...commonPreviewProps,
          hasManualDoc: false,
          cursorCard: decodedCard.value,
        },
      }),
    );
    assert.doesNotMatch(plainLeanCollapsedHtml, /<details open="" class="vbp-blueprint-panel"/, "collapsed state omits open attribute");
    assert.doesNotMatch(plainLeanCollapsedHtml, /data-stub-dot="digraph/, "collapsed plain .lean mode must not mount GraphvizDisplay");
    assert.match(plainLeanCollapsedHtml, /class="vbp-cursor-card-heading">Blueprint Statement<\/div>/, "plain .lean mode keeps Statement card");
  } finally {
    program.dispose();
  }
});

test("Generated BlueprintWidgetHost completes first SSR render without ReferenceError/TDZ", async () => {
  const infoviewStubUrl = new URL("./__stub_leanprover_infoview__.mjs", import.meta.url).href;
  const graphvizStubUrl = new URL("./__stub_d3_graphviz__.mjs", import.meta.url).href;
  const widgetModStubUrl = new URL("./__stub_widget_module__.mjs", import.meta.url).href;
  const reactDomStubUrl = new URL("./__stub_react_dom__.mjs", import.meta.url).href;
  const infoviewStub = `
    import * as React from "react";
    const dummyCtx = React.createContext({
      call: () => Promise.resolve(null),
      events: { serverStopped: { on: () => ({ dispose() {} }) }, serverRestarted: { on: () => ({ dispose() {} }) } },
      revealLocation: () => Promise.resolve(),
    });
    export const EditorContext = dummyCtx;
    export const RpcContext = dummyCtx;
    export const DocumentPosition = { isEqual: (a, b) => a === b };
    export function InteractiveCode() { return null; }
    export function TaggedText_stripTags(t) { return String(t ?? ""); }
    export function mapRpcError(err) { return { message: String(err?.message ?? err) }; }
    export function useRpcSession() { return { call: () => Promise.resolve(null) }; }
    export function useClientNotificationEffect() {}
    export function useServerNotificationEffect() {}
    export function useEvent() {}
    export function importWidgetModule() { return Promise.resolve({ default: () => null }); }
  `;
  const hooks = registerHooks({
    resolve(specifier, context, nextResolve) {
      if (specifier === "@leanprover/infoview") {
        return { url: infoviewStubUrl, shortCircuit: true };
      }
      if (specifier === "d3-graphviz") {
        return { url: graphvizStubUrl, shortCircuit: true };
      }
      if (specifier === "react-dom") {
        return { url: reactDomStubUrl, shortCircuit: true };
      }
      if (specifier.startsWith("widget_module:")) {
        return { url: widgetModStubUrl, shortCircuit: true };
      }
      return nextResolve(specifier, context);
    },
    load(url, context, nextLoad) {
      if (url === infoviewStubUrl) {
        return { format: "module", source: infoviewStub, shortCircuit: true };
      }
      if (url === graphvizStubUrl) {
        return { format: "module", source: "export const graphviz = () => null;", shortCircuit: true };
      }
      if (url === reactDomStubUrl) {
        return {
          format: "module",
          source: "export function createPortal(n) { return n; } export function createRoot() { return { render() {}, unmount() {} }; }",
          shortCircuit: true,
        };
      }
      if (url === widgetModStubUrl) {
        return { format: "module", source: "export default function StubWidget() { return null; }", shortCircuit: true };
      }
      return nextLoad(url, context);
    },
  });
  try {
    const hostUrl = new URL("../src/VersoBlueprint/blueprint-widget-host.mjs", import.meta.url);
    const { default: BlueprintWidgetHost } = await import(hostUrl.href);
    const html = renderToStaticMarkup(
      React.createElement(BlueprintWidgetHost, {
        pos: { uri: "file:///tmp/FirstRender.lean", line: 0, character: 0 },
      }),
    );
    assert.equal(html, "", "initial unverified host render returns empty markup cleanly without throwing");
  } finally {
    hooks.deregister();
  }
});
