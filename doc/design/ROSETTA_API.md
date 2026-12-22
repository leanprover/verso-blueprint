# Rosetta integration

[Rosetta](https://github.com/ejgallego/rosetta) analyzes foreign-language code and
references through LSP. Its Lean/Std core owns sessions, versioned documents,
source projection, and saved results. The separate `verso-rosetta` package owns
Manual authoring and rendering. Neither depends on Blueprint. VBP integrates
offline replay directly into `VersoBlueprint` and `Informal.buildSite`
while keeping live language-server execution in the optional
`VersoBlueprint.Rosetta.Analysis` module.

## Current workflow

1. Compile `lspCode` blocks, `lspRef` roles, `Block.lspSource` external source
   excerpts, Blueprint foreign code blocks (`rust`, `rocq`, `c`, `isabelle`,
   `foreign` with `(context := ...)`), or Blueprint `:::foreign_source`
   directives (`(definition := ...)`, `(symbol := ...)`, or `(file := ...)`
   with `(context := ...)`) into relocatable `VersoRosetta.PendingRequest` /
   `Rosetta.SourceExcerptRequest` values. Compilation starts no server during
   batch builds and does not require an installed foreign toolchain.
2. In an offline or live analysis runner importing
   `VersoBlueprint.Rosetta.Analysis`, configure one `ContextProfile` per context
   (or use `Rosetta.ProverProfiles.IsabelleSessionConfig` and
   `Informal.RosettaAnalysis.analyzeIsabelleBlueprint` for Isabelle/HOL Blueprints).
3. Run `Informal.RosettaAnalysis.analyzeBlueprintWithRosetta` or
   `Informal.RosettaAnalysis.analyzeIsabelleBlueprint` to open overlays in
   caller-selected project files, gather explicit diagnostic evidence, and
   produce a serializable `Bundle`.
4. Save that bundle with `Informal.RosettaAnalysis.saveRosettaBundle`, then build
   any Blueprint normally with `lake exe vbp build --rosetta-bundle analysis.json`
   (or pass `--rosetta-bundle analysis.json` directly to a generator calling
   `Informal.buildSite`). Replay and HTML/TeX
   generation require no running language server and no `Lake` workspace loading
   inside core `VersoBlueprint`.

Without `--rosetta-bundle`, `Informal.buildSite` runs the standard
Blueprint build and renders unanalyzed foreign panels with their lexical/plain
fallback. Supplying `--rosetta-bundle` validates the bundle, resolves authored
Lean modules (`--rosetta-source-dir` alone suffices for standalone Rosetta
requests; package-owned Blueprint foreign panels require
`--rosetta-package-src-dir` or `--rosetta-package-target`, which
`lake exe vbp build` forwards automatically from Lake's workspace metadata),
verifies
declared foreign languages against the bundle's `languageId`, strips host
filesystem paths from rendered diagnostics and external definition locations, and
enriches the document before traversal. Use a fresh traversal when supplying a
bundle.

See the [manual guide](../guides/lean-integration.md#attached-foreign-code-and-rosetta-analysis),
the Rust/Rocq analysis fixtures ([`RosettaDocsMain.lean`](../../tests/RosettaDocsMain.lean)
and [`RosettaDocs/Site.lean`](../../tests/RosettaDocs/Site.lean)), the
Isabelle Blueprint fixtures ([`IsabelleBlueprintMain.lean`](../../tests/IsabelleBlueprintMain.lean)
and [`IsabelleBlueprint/Site.lean`](../../tests/IsabelleBlueprint/Site.lean)), and
[reproducible acceptance commands](../../tests/lsp/README.md).

## Contract and use cases

`lspCode` and Blueprint foreign code blocks (`rust`, `rocq`, `c`, `isabelle`,
`foreign`) analyze authored snippets; when `rosetta.live` and `Elab.inServer`
are enabled with a registered live profile, both also project live diagnostics,
hovers, and semantic tokens onto the editor buffer (Blueprint foreign blocks
validate their declared language against `profile.languageId` via `checkProfile?`
before client startup, cache lookup, or prefix recording). `lspRef` queries a
written symbol in that context's composed scope using a profile-supplied
language wrapper.
`:::foreign_source` and `Block.lspSource` (`VersoRosetta.pendingSourceExcerpt` /
`Rosetta.SourceTarget` including `.definition`, `.symbol`, `.file`, and
inclusive 1-based `.fileLines`) capture existing-workspace or external-library
declaration excerpts (`SourceSnapshot`) into `Bundle.excerpts` and replay them
with sanitized `data-rosetta-location` provenance via `collectRosettaExcerpts`
and `VersoRosetta.enrich` (with `:::foreign_source` also registering the
node's `(node, origin, format, role)` realization with a canonical external
selector location and uncaptured text so review requirements stay blocked until
excerpt capture exists, while rendering inside a card-joining Blueprint panel
alongside optional authored notes). Workspace symbol discovery and existing-source excerpts remain
separate core APIs; a server's display container name is not a compiler's
qualified-name resolver.

Results describe evidence with explicit diagnostic coverage. They do not certify
foreign proofs or change Blueprint proof progress. Unsupported features, valid
empty results, and optional-feature server errors remain distinct. Session-fatal
failures abort analysis with typed errors, including incomplete cleanup.

Bundle revision 3 stores each diagnostic in request coordinates and omits
authored filesystem origins from `RequestSnapshot`, deriving authored source
line numbers at render time from the compiled `PendingRequest` line map.
Compiled Manuals store relocatable module names, content hashes
(`VersoRosetta.AuthoredSource`), and compact UTF-16 line-start maps, allowing
Lake's shared artifact cache to reuse compiled chapters across checkouts.
Replay resolves authored modules against the active checkout's source
directories (scoped to each module's compiled Lake package via Lake target
ownership for `lean_lib` `roots`/`globs` and `lean_exe` roots),
verifies each referenced source file against its compiled content hash, and
matches saved snapshots by `(key, context, kind, text)`
(`RequestSnapshot.matchesRequest`), so saved bundles stay portable across
checkout moves and line shifts until analyzable content changes. When analyzing
or collecting requests from a document that places attribute-backed statements
via `{blueprint_node}`, pass `(model? := some doc.model)` so spliced statements
are expanded in document order before collection and enrichment.

The Manual bridge encodes logical `(context, key)` pairs without delimiter
collisions. Verso assigns occurrence IDs and page paths. Repeated inclusions and
grafted Blueprint nodes share analysis and receive distinct HTML IDs; definition
links select the first canonical occurrence in traversal order, across pages.
Hover text is escaped; external filesystem targets do not become outbound
browser links, and host paths are sanitized out of rendered diagnostics and
feature-failure messages.

## Repository boundary and validation

VBP pins both Git packages (`rosetta` and `«verso-rosetta»`) to the same
repository URL and revision in `lakefile.lean`, selecting `/ "verso"` for the
bridge. The explicit core Git dependency
avoids inherited workspace-relative lockfile paths when VBP is itself a path
dependency. Update both packages together and regenerate saved analysis after a
schema or request-identity change.

Core `VersoBlueprint` imports `Rosetta.Document` and `VersoRosetta` (offline
replay, rendering, and opt-in editor live projection through `VersoRosetta.Live`
when a caller registers a live profile under `Elab.inServer = true` and
`rosetta.live = true`), never `Rosetta.Client`, `RosettaProverProfiles`, or
`Lake`. Out-of-band batch bundle analysis lives in the optional
`VersoBlueprintRosettaAnalysis` library (`VersoBlueprint.Rosetta.Analysis`).

For API signatures and migration details, use the standalone
[API guide](https://github.com/ejgallego/rosetta/blob/main/doc/API.md),
[bridge README](https://github.com/ejgallego/rosetta/blob/main/verso/README.md),
and [migration notes](https://github.com/ejgallego/rosetta/blob/main/doc/MIGRATION.md).
These are the API source of truth.
