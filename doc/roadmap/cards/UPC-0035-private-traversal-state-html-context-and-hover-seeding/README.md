# UPC-0035 Private Traversal State, `HtmlT` User Context, Initial `Hover.State`, and `ExtensionImpls` API

Status: open
Kind: upstream-api
Priority: high
Origin: upstream-verso
Last reviewed: 2026-12-06
Owner: none
Issue: none linked
PR: none linked
Upstream timing: next supported-toolchain bump
Removal target: internal `Multi.Domain` JSON workarounds and fake `Informal.renderModel` init block in `src/VersoBlueprint/TraversalIndex.lean`, `inlinePreviewMarkerBlock` in `src/VersoBlueprint/Lib/HoverRender.lean`, `<verso-blueprint-preview-choice>`/`<verso-blueprint-graph-ref>` synthetic HTML tags in `src/VersoBlueprint/Lib/PreviewResources.lean`, `hoverIdStart := 1000000` and `mergeHtmlCacheHoverDocsIntoVersoDocs` in `src/VersoBlueprint/PreviewManifest.lean`, `insertBuildMetadataHtml?` in `src/VersoBlueprint/PreviewManifest.lean`, and `unsafe Meta.evalExpr` wrappers in `src/VersoBlueprint/PreviewRender.lean` and `src/VersoBlueprint/Source/Metadata.lean`
Related cards: UPC-0001, UPC-0002, UPC-0014, UPC-0015, UPC-0028

## Summary

Provide four missing extension-plumbing contracts in `Verso.Genre.Manual` so downstream genres/packages do not have to smuggle internal state through public xref JSON domains, fake HTML elements, post-emit disk rewrites, or `unsafe Meta.evalExpr`: (1) typed or private non-exported state on `TraverseState` plus an initial-state hook on `Manual.traverse`, (2) an extensible user render-context parameter on `HtmlT` (and a page-shell metadata slot), (3) an initial `Hover.State` parameter on `Manual.emitHtmlSingle`/`emitHtmlMulti`, and (4) a public `CoreM`/`TermElabM` API for `extension_impls%` and typed metadata-block access during `DocElabM`.

## Impact

Without these four hooks, Blueprint carries **~550+ LOC** of high-fragility plumbing workarounds:
- 15 of Blueprint's 20 `Verso.Multi.Domain` stores in `TraversalIndex.lean` are internal indexes/caches rather than linkable cross-references, forcing raw JSON mutation (`object.data.setObjVal! "occurrence"`), triple JSON serialization, a fake no-op `BlockDescr` (`Informal.renderModel`) solely to register a `TraverseState` initializer, and post-hoc `xref.json`/`find/index.html` scrubbing.
- `Lib/HoverRender.lean` pushes a fake `inlinePreviewMarkerBlock` into `TraverseContext.blockContext` to pass a boolean flag into `toHtml`.
- `Lib/PreviewResources.lean`, `RelatedPanel.lean`, and `Commands/Graph.lean` inject non-HTML `<verso-blueprint-preview-choice>` and `<verso-blueprint-graph-ref>` elements (including inside `<script type="application/json">` via raw `"["`/","/`"]"` `Html` stitching) and monkey-patch 4 `ExtensionImpls` descriptors twice per build.
- `PreviewManifest.lean` reserves a hardcoded `hoverIdStart := 1000000` (a silent collision risk on large single-page manuals) and reads/parses/merges/rewrites `-verso-docs.json` after emission because `emitHtmlSingle`/`emitHtmlMulti` always start with an empty `Hover.State`; it also string-splices build metadata into `index.html` after `<div class="titlepage">...</h1>`.
- `PreviewRender.lean` (`getExtensionImpls`) and `Source/Metadata.lean` (`evalMetadataValueUnsafe`) use `unsafe Meta.evalExpr` because Verso exposes no `TermElabM ExtensionImpls` API and keeps metadata blocks as untyped `Syntax` during directive expansion.

## Roadmap Decision

Track upstream in `verso`. Where possible, Blueprint can reduce local domain sprawl internally (moving internal indexes under one private state key), while keeping this card open for the upstream `VersoManual` extension-plumbing contracts.

## Reproduction Status

Confirmed directly across:
- `src/VersoBlueprint/TraversalIndex.lean` (L231–238 `withInitializer`, L313–320 raw JSON `setObjVal!`, L810–831 `allSpecs` with 15 non-xref domains)
- `src/VersoBlueprint/Lib/HoverRender.lean` (L52–79 `inlinePreviewMarkerBlock`)
- `src/VersoBlueprint/Lib/PreviewResources.lean` (L28–102 `<verso-blueprint-preview-choice>` / `<verso-blueprint-graph-ref>`)
- `src/VersoBlueprint/Informal/Block/RelatedPanel.lean` (L431–497 `jsonArrayHtml`)
- `src/VersoBlueprint/PreviewManifest.lean` (L565–592 `insertBuildMetadataHtml?`, L1005–1097 `hoverIdStart := 1000000`, L2609–2623 `mergeHtmlCacheHoverDocsIntoVersoDocs`)
- `src/VersoBlueprint/PreviewRender.lean` (L177–180 `unsafe getExtensionImpls`)
- `src/VersoBlueprint/Source/Metadata.lean` (L61–86 `unsafe evalMetadataValueUnsafe`)

## Preliminary Analysis

- `UPC-0001` (private xref domain export) and `UPC-0002` (pipeline hooks) address parts of the emission surface, but do not cover: (a) private typed/non-domain state on `TraverseState` and an explicit initial-state hook on `Manual.traverse`, (b) user render context on `HtmlT` + titlepage metadata slot, (c) seeding `emitHtmlSingle`/`emitHtmlMulti` with an initial `Hover.State` so `-verso-docs.json` is written once with a single hover ID space, or (d) `TermElabM ExtensionImpls` / typed `DocElabM` metadata access.
- Splitting these into four micro-cards would scatter tightly coupled `VersoManual` extension-architecture work; if upstream lands them independently, each removal target above can be deleted incrementally as its corresponding hook ships.

## Scope Boundary

- Owns `Verso.Genre.Manual` extension plumbing: private `TraverseState` storage + init hook, `HtmlT` user context + titlepage metadata slot, initial `Hover.State` on `emitHtml*`, and `TermElabM ExtensionImpls` / typed metadata access.
- Does not own `xref.json` domain filtering (`UPC-0001`), top-level HTML emitter lifecycle hooks (`UPC-0002`), portable hover fragments (`UPC-0014`), single-owner compact xref emission (`UPC-0015`), or retained ID reservation (`UPC-0028`).

## Expected Behavior

- `Manual.traverse` accepts an initial `TraverseState → TraverseState` hook and `TraverseState` supports private non-xref extension state cleanly without polluting `domains`.
- `HtmlT` carries an extensible user render-context (or state slot) and `Manual`'s page shell exposes a structured metadata hook so downstream extensions never inject fake `blockContext` markers, fake HTML elements, or post-emit `index.html` string splices.
- `Manual.emitHtmlSingle`/`emitHtmlMulti` accept an optional initial `Hover.State` so external/cached hover entries share one hover ID space and `-verso-docs.json` is written once.
- Verso exposes a safe `TermElabM ExtensionImpls` helper and typed metadata access in `DocElabM` without `unsafe Meta.evalExpr`.

## Evidence

- `src/VersoBlueprint/TraversalIndex.lean` (L231–238, L313–320, L810–831)
- `src/VersoBlueprint/Lib/HoverRender.lean` (L52–79)
- `src/VersoBlueprint/Lib/PreviewResources.lean` (L28–102)
- `src/VersoBlueprint/PreviewManifest.lean` (L565–592, L1005–1097, L2609–2623)
- `src/VersoBlueprint/PreviewRender.lean` (L177–180)
- `src/VersoBlueprint/Source/Metadata.lean` (L61–86)

## Current Workaround

- Internal state lives in 15 `TraverseState.domains` JSON tables initialized via a fake `Informal.renderModel` `BlockDescr`; render-phase flags are tunneled via fake `blockContext` blocks, synthetic `<verso-blueprint-preview-choice>`/`<verso-blueprint-graph-ref>` HTML tags, and 4× `ExtensionImpls` patching; hover IDs start at `1000000` and are post-merged into `-verso-docs.json`; build metadata is string-spliced into `index.html`; `extension_impls%` and metadata blocks use `unsafe Meta.evalExpr`.
- Delete each local workaround incrementally as its corresponding upstream `VersoManual` hook lands.
