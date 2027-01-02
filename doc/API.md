# Blueprint Lean APIs and Runtime Internals

## Choosing an API

- **Inspect a generated site from the shell or an agent:** use `lake exe vbp query`
  ([CLI Query and Frontier Reference](reference/cli-query.md)).
- **Read a Blueprint's semantic or finalized graph in Lean:** use
  [Graph Data and Lean Graft APIs](reference/graph-and-graft.md#graph-data-apis).
- **Render Blueprint nodes inside a Manual or Slides deck:** use
  [Graph Data and Lean Graft APIs](reference/graph-and-graft.md#lean-graft-and-render-apis).
- **Inspect realization capture, completion counts, or Lean completeness evidence:**
  use [Completeness Evidence and Realizations API](reference/completeness-and-realizations.md).
- **Work on the generator, manifest, typed bodies, or `-verso-data/` files:**
  use [Generated Data Files, Manifest, and Rendering API](reference/manifest-and-render.md).
- **Embed VIR resources or develop browser/widget hosts:** use
  [VIR.md](VIR.md).

For Blueprint authoring, start with the [Blueprint Manual](MANUAL.md).

## Choosing a Lean Import

- **Blueprint chapters (default):** `import VersoBlueprint` (re-exports
  authoring directives/attributes plus the Infoview widget without site
  rendering or page assets).
- **Headless authoring / tooling without Infoview widgets:**
  `import VersoBlueprint.Authoring`.
- **Lightweight read-only manifest / HTML-cache readers:**
  `import VersoBlueprint.PreviewManifest.Index` (or
  `VersoBlueprint.PreviewManifest.Data` for wire types only).
- **Custom `<Lib>/Site.lean` generators calling `Informal.buildSite`:**
  `import VersoBlueprint.Site` (registers all Blueprint Manual extension
  descriptors for `extension_impls%`).
- **Build wrapper callers invoking `#blueprint_build`:**
  `import VersoBlueprint.SiteBuild`.

## API Scope and Compatibility

No compatibility is promised across revisions or releases, including for
documented Lean APIs, generated data files, CLI queries, or browser runtime
internals. Regenerate site artifacts and update callers together when changing
`verso-blueprint` revisions.

- **Public Lean APIs:** `Informal.Graph.GraphModel`, `Informal.Graph.GraphData`,
  `Informal.GraphApi`, `Informal.Graft`, `Informal.PreviewManifest.BlockRender`,
  `Informal.Data.analyzeDeclaration`, `Informal.Realizations.Assessment`, and
  `Informal.Realizations.Assessment.Completion` (module
  `VersoBlueprint.Realizations.Completion`).
- **Unstable agent CLI:** `lake exe vbp query` JSON shapes are unstable agent
  interfaces (discover live selectors via `lake exe vbp query selectors`).
- **Private site format:** `-verso-data/` files (`blueprint-manifest.json`,
  `blueprint-html-cache.json`, `bodies/`, `snippets/`, `documents/`, `blueprint-page-runtime.mjs`)
  are private to one `verso-blueprint` revision. Their schema versions are
  `PreviewManifest.manifestInternalSchemaVersion` and
  `Graph.graphDataSchemaVersion`. The validation binding is
  `vbp-binding-sha256-v6`.

### External Lean requests

Chapter elaboration records the spelling and origin in `Informal.Data.ExternalRef`.
Its optional `binding?` contains the selected declaration, provenance and any
evidence. Use `boundName?` for declaration lookup and navigation. Use
`snapshotKey` for merging requests. The display name `requestName` falls back
to the spelling, which may also name an unrelated declaration in a later scope.

An unresolved external reference has no `binding`. It stays
missing in capture, has no declaration link and uses a separate preview key.
CLI declaration rows report a null `kind` in this case. A selected declaration
can still await checking or lack a renderable snippet.

At capture, `Realization.unresolved` records distinct unbound spellings for
that role. Only a selected declaration gets a native object and check. For
example, an unresolved proof blocks a complete-base dependency while a
checked statement remains available to statement-only dependencies. An
inferred use of a specific declaration selects only the objects it reached.

## Reference Guide Map

- [CLI Query and Frontier Reference](reference/cli-query.md): captured
  assessments, `vbp query` selectors (`frontier`, `prose-backlog`,
  `diagnostics`, `outstanding`, `labels`, `stats`, `realizations`,
  `why-not-complete`, `status`), `Vbp.Navigation`, label addressing, and exit
  codes.
- [Completeness Evidence and Realizations API](reference/completeness-and-realizations.md):
  `NodeInventory`, `SourceData`, `Contributions`, `Realizations`,
  `Translations`, `Capture`/`Elaboration`, `Completion`, `analyzeDeclaration`,
  and the transitive sorry-analysis semantics matrix and kernel theorem
  boundary.
- [Generated Data Files, Manifest, and Rendering API](reference/manifest-and-render.md):
  `-verso-data/` layout, `BlueprintCapture`, `SiteBuild`, `RenderModel`,
  `RenderingResolution`, `HtmlDocument.traverse`, `PreparedRendererState`,
  `PreviewResources`, `buildPreviewDataFiles`, source provenance JSON,
  `PreviewManifest.File`/`Index` helpers, `declPopupItems`/`typedBody`, and
  dependency panels.
- [Graph Data and Lean Graft APIs](reference/graph-and-graft.md): `GraphModel`,
  `GraphData`, `GraphApi`, `PreviewSource`, `Informal.Graft`, `RenderContext`,
  `BlockRender`, and `BlockHeading`.
- [VIR Runtime and Client Guide](VIR.md): VIR resource embedding, browser and
  Infoview hosts, preview lookup, and client examples.
