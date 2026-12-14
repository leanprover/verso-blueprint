# Blueprint API Reference

This document is for integration work: custom generators, dashboards, audit
pages, slide adapters, and browser scripts that need to read Blueprint data or
render Blueprint fragments outside the standard generated pages.

For authoring syntax and rendering behavior, see
[`MANUAL.md`](./MANUAL.md). For the architecture boundaries behind these APIs,
see [`DESIGN_RATIONALE.md`](./DESIGN_RATIONALE.md).

For exact JavaScript signatures, typedefs, return shapes, and module-level
examples, use the
[generated JavaScript API reference](https://leanprover.github.io/verso-blueprint/js-api/).
This source document is the curated integration guide: it explains which API
surface to choose and where the public/internal boundaries are.

If you are not sure where to start, read [Choosing an API](#choosing-an-api)
first. The short version is:

- use the generated ESM modules for ordinary browser `import { ... } from ...`
  JavaScript
- use `createPreviewData()` from `api/data.mjs` when a client only needs
  manifest/cache data and should not import DOM rendering code
- use `createPreview()` from `api/preview.mjs` when a browser client needs to
  render Blueprint nodes, fragments, or external-markup fallbacks
- use `api/graph.mjs` when a client needs graph data or graph rendering
- use the generated manifest for semantic data and the HTML cache for rendered
  fragments
- use the Lean graft/render APIs when a generator wants to place Blueprint nodes
  into a custom page
- use the generated JavaScript API reference, not this guide, for exhaustive
  browser export documentation

## Contents

- [API Scope and Compatibility](#api-scope-and-compatibility)
- [Choosing an API](#choosing-an-api)
- [Rendering Path Map](#rendering-path-map)
- [Generated Data Files](#generated-data-files)
- [Graph Data APIs](#graph-data-apis)
- [Lean Graft and Render APIs](#lean-graft-and-render-apis)
- [Browser ESM APIs](#browser-esm-apis)
- [Browser Runtime API](#browser-runtime-api)
- [Preview Result Shapes](#preview-result-shapes)
- [Bundled Helper Boundary](#bundled-helper-boundary)
- [Standalone Example](#standalone-example)

## API Scope and Compatibility

This document describes the current public integration surface. It does not
promise compatibility across versions: documented Lean names, generated data
files, generated ESM modules, and browser runtime entrypoints may change when a
different design improves the project. They are intended for custom generators,
dashboards, audit pages, slide adapters, and standalone browser clients that pin
the Blueprint version they use.

Bundled helper APIs are narrower. They exist so Blueprint's own graph, summary,
relation-panel, inline-preview, and slide scripts can share runtime mechanics.
They are not part of the public custom-client surface unless promoted into the
tables below.

Browser clients should use the generated ESM modules. `api/preview.mjs` imports
the renderer directly and exposes `createPreview()` so each client makes its
rendering dependency explicit at the call site. Regular generated Manual pages
load `-verso-data/blueprint-page-runtime.mjs` as a module script from
`extraHead`; that page runtime constructs the renderer and starts Blueprint's
own inline-preview, relation-panel, graph, and template-preview hydrators
without depending on `window.VersoBlueprint`. Generated slide decks load
`-verso-data/blueprint-slide-runtime.mjs`, which constructs the same renderer
shape and passes it explicitly to the slide, inline-preview, relation-panel,
and graph feature scripts.

## Choosing an API

Start from what you are building:

| You are building | Start with | Why |
| --- | --- | --- |
| A small browser script or standalone web page | [`api/data.mjs`](#browser-esm-apis), [`api/preview.mjs`](#browser-esm-apis), or [`api/graph.mjs`](#browser-esm-apis) | These are normal ESM modules, so clients can use regular `import { ... } from ...` syntax. |
| A script loaded by a generated Blueprint page | `createPreview()` from [`api/preview.mjs`](#browser-esm-apis) | The generated module constructs the renderer directly from emitted runtime modules without waiting on a page-global render hook. |
| A Node-like audit or migration tool that only reads generated data | `createPreviewData()` from [`api/data.mjs`](#browser-esm-apis) | It loads manifest/cache data without importing render, hydration, or DOM surface code. |
| A graph dashboard or audit page | [`loadGraphs()`](#graph-data-apis) | It reads finalized graph records from `blueprint-manifest.json`, even when the current page has no rendered graph block. |
| A custom browser widget beside an existing graph block | [`getGraphData(element)`](#graph-data-apis) | This reads the graph data and its `variants` from the single payload embedded next to a rendered graph. `getGraphVariants(element)` remains a convenience projection. |
| A custom page or slide that wants to render manifest graph data | [`renderGraphData(host, graph, { previewUtils })`](#graph-data-apis) | It constructs the standard graph block from finalized graph data and initializes the same renderer used by generated graph pages. |
| A custom page or slide that already has graph-block markup | [`renderGraphBlock(element, { previewUtils })`](#graph-data-apis) | It loads the graph renderer and initializes an existing standard graph block, using an explicit preview renderer for graph popovers. |
| A custom page that needs a rendered preview body only | [`renderPreviewInto(element, key)`](#browser-esm-apis) or [`api.renderPreviewInto`](#browser-runtime-api) | This inserts the cached rendered fragment into your own wrapper. |
| A custom page that should look like generated Blueprint nodes | [`renderCanonicalPreviewInto(element, key)`](#browser-esm-apis) or [`api.renderCanonicalPreviewInto`](#browser-runtime-api) | This inserts the standard Blueprint node wrapper and body. |
| A custom page that starts from a label and can render external TeX or Markdown fallback source | [`renderNode(element, request)`](#browser-esm-apis) | This renders the generated node shell for native previews and external-markup fallbacks; external renderers own only the content slot. |
| A Lean generator that renders Blueprint nodes into another page | [`Informal.Graft.renderNodeFromManifestCache`](#lean-graft-and-render-apis) | It reuses the generated manifest/cache pair while letting the generator choose wrapper classes and diagnostics. |
| Lean code that needs graph data during rendering | [`Informal.GraphApi`](#graph-data-apis) | It finalizes semantic graph data against completed traversal state. |

Prefer the highest-level entry point that matches the job. Direct
manifest/cache lookup is available, but it is usually only needed when a client
wants custom joining behavior or explicit diagnostics.

Two rules keep most integrations simple:

1. Treat `blueprint-manifest.json` as semantic data: labels, statuses, graph
   records, dependency data, preview keys, hrefs, and display metadata.
2. Treat `blueprint-html-cache.json` as rendered HTML: insert it and hydrate it,
   but do not parse it to recover semantic facts.

## Rendering Path Map

Most integrations fit one of the paths below. The main choice is whether the
client owns a custom interface, is part of Blueprint's generated page runtime,
or is part of Blueprint's generated slide runtime.

| Context | Entry point | What it owns | What callers should use |
| --- | --- | --- | --- |
| Regular generated Manual page | `-verso-data/blueprint-page-runtime.mjs` | Creates one renderer with `createPreview()`, starts inline previews, relation panels, graphs, and descriptor-bound template previews. | Nothing extra; `withBlueprintAssets` installs this module. |
| Generated Blueprint slide deck | `-verso-data/blueprint-slide-runtime.mjs` | Creates one renderer with `createPreview()`, starts inline previews, relation panels, graphs, and slide-node hydration. | Nothing extra; `slidesMainWithBlueprintPreviews` installs this module. |
| Custom browser page, dashboard, audit view, or slide adapter | `-verso-data/api/preview.mjs` | Manifest/cache loading, preview lookup, rendered-fragment insertion, canonical node loading, math rendering, and hydration. | `createPreview()`, then `resolvePreview`, `renderPreviewInto`, `renderCanonicalPreviewInto`, `renderNode`, or `hydrate`. |
| Data-only browser or Node-like client | `-verso-data/api/data.mjs` | Manifest/cache URL helpers, loading, status readers, source-document lookup, source-metadata resolution, and graph-data loading without DOM rendering. | `createPreviewData()`, `loadManifest`, `loadSourceDocuments`, `resolveSourceMetadata`, `loadHtmlCache`, `loadGraphs`, or single-entry readers. |
| Graph data or graph rendering | `-verso-data/api/graph.mjs` | Graph JSON discovery, manifest graph loading, graph-block construction, lazy graph runtime loading, and graph initialization. | `loadGraphs`, `getGraphData`, `getGraphVariants`, `renderGraphData(host, graph, { previewUtils })`, or `renderGraphs(root, { previewUtils })`. |
| Blueprint-owned panels in generated pages | Renderer bundled helpers (backed by Lean `VersoBlueprintVir.PageUi.{Placement,Surface}`) | Panel slots, content updates, trigger lifetime, dismissal, repositioning, diagnostics, and shared preview lookup. | Feature scripts use `createPreviewSurface` or `resolvePreviewHtml`; custom clients should not import these helpers directly. |
| Summary and code-summary previews | Lean-emitted template descriptors plus `VersoBlueprintVir.PageUi.Template` (lazy-mounted via `Commands/page-ui-vir.mjs`) | Selector configuration and binding for preview templates. | Emit descriptor attributes from Lean; no feature-specific startup script is needed. |

The current public data boundary is the generated manifest/cache pair. The
public browser module boundary is `api/data.mjs`, `api/preview.mjs`, and
`api/graph.mjs`. Files under `src/VersoBlueprint/Commands/` are implementation
chunks for Blueprint's own runtime unless this document lists a generated
module that re-exports a public API.

## Generated Data Files

Generated Blueprint sites write reusable data under `-verso-data/`:

- `blueprint-manifest.json` contains semantic entries keyed by preview key,
  generated-page hrefs, graph records, labels, dependency data, Lean-code
  associations, a shared group catalog, ownership, tags, priority, effort,
  status metadata, display metadata, and the folding policy needed by reusable
  block renderers.
- `blueprint-html-cache.json` contains rendered body fragments keyed by
  preview keys for entries that have generated preview bodies. Some semantic
  entries, such as source-backed external markup generated with
  `--external-markup-render none`, intentionally have no cache fragment. The
  cache is presentation data; do not parse it to rediscover graph topology,
  labels, statuses, or dependency relationships.
- `api/graph.mjs` exposes graph-data helpers for ordinary browser `import`
  usage, plus graph-block rendering helpers for pages that carry generated
  graph markup.
- `api/data.mjs` exposes manifest/cache/key/URL helpers and source-metadata
  resolution for clients that do not need to render DOM previews.
- `api/preview.mjs` exposes the preview/render API for ordinary browser
  `import` usage.

The manifest is the current semantic data contract for generated-site consumers.
Cached HTML is an opaque rendered fragment cache that can be inserted and
hydrated. The cache also carries the Verso hover payloads referenced by those
rendered fragments; generated Blueprint pages merge them into
`-verso-docs.json`, and Slides preloads them when rendering a deck.

The manifest may also contain VBP-internal generated-data markers used to
diagnose stale artifacts. These markers are not part of the public interface
and may change whenever VBP needs a new internal reader boundary. Public
clients should use the semantic entries, graph records, source documents, and
generated browser APIs described here rather than depending on those markers.

On the Lean 4.35 line, declaration `range` and `selectionRange` source positions
use Lean's object encoding: `pos` and `endPos` contain `{ "line": ..., "column": ... }`
instead of the former `[line, column]` arrays. Update consumers to read those
named fields and regenerate sites with `lake exe vbp build`. LSP ranges still
use `line` and `character`.

In practice:

- use the manifest when you need to count nodes, inspect statuses, follow
  dependencies, or build a graph view
- use `entry.href` to jump to a generated Blueprint occurrence, and read
  `entry.sourceLocation` when a client needs the source file/range that
  produced the manifest entry; source location is an explicit result object
  with `{ ok, location, error }`, not an optional field
- use the HTML cache when you already know a preview key and want the rendered
  statement/proof/code fragment
- keep the manifest and cache from the same generated site; keys are shared,
  but the rendered HTML is not a portable semantic source

Generator-side data flow is capture, traversal, then rendering and public JSON.
`blueprintMain` and `blueprintMainWithPreviewData` automatically capture an
`Informal.RenderModel` after the generator's imports. Compiled chapter blocks
contain `BlockOccurrence` values: a label, statement/proof facet, source location,
and presentation settings. Inline references contain only their label. They do
not embed semantic node metadata or need a later document-rewriting pass.

The model initializes `TraversalIndex.Nodes` with `RenderNode` records before
Verso traversal starts. Traversal completes those same records with canonical
occurrences and anchors. Page rendering and manifest construction resolve their
metadata from this registry. `BlockData` is a temporary resolved view, not a
second serialized node store. `BlockMetadata` supplies the common fields used by
both rendering nodes and manifest entries, including ownership and PR links.

For wrappers and collections, capture once after all project imports and pass the
document together with its rendering context:

```lean
def projectDocument : Informal.BlueprintDocument :=
  .capture (%doc Project.Blueprint)

def generateBlueprint (document : Informal.BlueprintDocument) (args : List String)
    (impls : Verso.Genre.Manual.ExtensionImpls) : IO UInt32 :=
  Informal.PreviewManifest.blueprintMainWithPreviewData document.text args impls
    (model := document.model)
```

Direct Verso callers use `document.model.withExtensions impls` for traversal,
then retain its returned state for HTML, TeX, preview generation, and saved-state
workflows. `RenderModel.install`
provides the equivalent operation for callers that own traversal initialization.
The model contains runtime data and does not require a Lean environment at render
time. Missing node references produce a traversal diagnostic.

Rendering consumers can use `Informal.RenderingResolution` over that completed state.
The unchecked `Nodes.resolve?` API has been removed; use `Nodes.resolve` for raw
occurrence resolution or `RenderingResolution.occurrence` for resolved numbering.

The shared queries are:

| Query | Result |
| --- | --- |
| `occurrence state requested context?` | Checked `BlockData` for this placement, preserving its source and folding while resolving shared document numbering. HTML callers can supply their traversal context; TeX uses stored numbering. |
| `canonical state label` | Checked `BlockData` with canonical source provenance; missing models, unknown labels, and corrupt records return distinct errors. |
| `reference state label facet?` | Checked title, href, and preview candidate; known unrendered nodes retain label text. Missing or malformed nodes return errors. An explicit facet selects only its own title, target, and preview. |
| `referenceOfData state data facet?` | The same reference policy using semantic metadata from either `occurrence` or `canonical` in this state, without decoding it again. Stored node presentation supplies reference numbering and the ordinary-reference facet. |
| `referenceOrLabel state label` | Best-effort presentation for optional relation targets, with a label-only fallback. Do not use this to validate authored references. |
| `facetByKey? state key` | `Except String (Option Facet)`: an absent facet is `none`; malformed content, mismatched key identity, or missing node semantics is an error. |
| `facet state key preview` | Resolve an already decoded entry into a `Facet`, checking its identity and node semantics without decoding its body again. |
| `codePreviewKeys state resolved` | Included code-panel keys, preserving the selected entry's keys first. Omitted inline panels stay unavailable. |
| `codePanelByKey state key` | Required code-preview content and declaration facts, with distinct missing, malformed, and identity-mismatch diagnostics. |
| `codePanel state key preview` | Check an already decoded code preview and resolve its required panel facts without decoding its body again. |

`referenceOfData` accepts either occurrence-resolved or canonical data from the
same rendering state. The supplied record's `isProof`, numbering, source, and
folding settings do not affect reference presentation. Thus a proof occurrence
can supply metadata for an ordinary reference to the canonical statement; pass
`some .proof` explicitly to request the proof reference.

`Facet` is a transient pair of the complete selected `PreviewCache.Entry` and
its resolved `BlockData`. Render selected content from `preview`, including its
source, target, and folding defaults; `data` supplies node semantics and numbering.
`Facet` and `CodePanel` are ordinary transient records, not certificates of a
validated document. Their matching rendering state remains a caller obligation.
Keep each view paired with the state that produced it. Placement folding
overrides and declaration-row DOM IDs remain local to each visible graft.

Live grafts and manifest construction use the same facet query and code-panel
queries. `PreviewManifest.blockEntryOfFacet` adapts a resolved view to the shared
manifest-backed HTML shell without another semantic lookup or a JSON round trip.
The old `findTraversalBlockEntry?`, `blockEntryOfTraversalPreview`, and optional
`PreviewSource.traversalEntryByKey?` / `traversalFacetEntry?` wrappers are removed.
Use `facetByKey?` for stored entries, or `facet` with the actual storage key for
already decoded entries, then `blockEntryOfFacet` when a manifest shell is needed.
The separate `codePreview` / `codeFacts` queries and `leanCodePreviewData` are
replaced by `codePanelByKey` / `codePanel`: content and facts are resolved together.
Inline panels require metadata with the matching source block identity and owner;
external panels require agreement between the declaration, target, and storage key.
Required invalid facets report errors and are omitted from exported preview data;
a failed lookup cannot silently produce default node metadata.

Code-panel keys form an ordered unique union, including keys already present in
the selected facet. Live and manifest-backed grafts render each key once. Distinct
panels retain their own facts even when they produce identical HTML; an empty
rendered body contributes neither visible content nor panel-local facts.

Each `buildPreviewDataFiles` call decodes and resolves stored facets once into a
private, invocation-local collection. Block previews, markup fallback, code-source
attribution and source-reference validation reuse those inputs. Rejected facets
are diagnosed once and remain distinguishable from absent facets; their invalid
payloads are excluded from subsequent projections. The collection is discarded
after export and does not change saved-state or manifest schemas. Verbose mode
instruments the same code-preview emission path and preserves output and errors.
Whole-domain callers use `TraversalIndex.TraversalPreviews.entries`; the obsolete
`PreviewSource.traversalStoredEntries` wrapper and `StoredTraversalEntry` are removed.

These queries do not select a new preview body or prove artifact availability.
Keep a selected `PreviewCache.Entry` intact when rendering its body and sources.
An ordinary node reference follows the canonical target and preview. An explicit
statement or proof request never borrows another facet's target or preview:
a placeholder with neither prose nor code can have a link without a preview, and
an absent facet has neither. Included code can supply a preview without inventing
a prose body.
External markup can supply a statement preview, but never a proof preview.
Authored references use checked lookup in traversal and HTML/TeX rendering;
only optional relation targets use `referenceOrLabel`. Live relation panels and manifest relations share the same queries. Human-facing fallback
titles consistently use unquoted label text, including qualified names with punctuation.

Summaries cover the captured project environment; graphs select nodes with
rendered targets or preview candidates. Preview titles use document numbers
only for traversed nodes; source-only entries retain their labels.
`Nodes.allEntries` includes every
captured node, while `Nodes.entries` includes only traversed occurrences for
numbering and relation indexes. A multi-project generator captures each project
in its own module and collects the resulting `BlueprintDocument` values.
`Nodes.capturedData?` resolves captured metadata even without an occurrence;
`Nodes.renderedData?` requires a traversed occurrence and target. `Nodes.display?`
and `BlockData.display` produce a transient `NodeDisplay` with an optional document
number. Use its `title`/`proofTitle` for text and its `number?` for structured
headings; captured elaboration counts are not display numbers. `BlockData.kind`
is always the mathematical `NodeKind`, while `isProof` records the occurrence
facet. Citation summaries likewise keep a label and facet and resolve their
kind and numbering through the registry.
Synthetic renderers explicitly construct a model with a `nodes` array, using
`RenderNode.ofBlockData` when convenient; an empty model no longer means “trust metadata embedded in the
chapter.” Every fixture in the repository catalog passes its selected model.

`GraphBlockData.graphModel := none` selects the captured project graph;
`some graph` selects a custom graph, including an explicitly empty one.
`SummaryBlockData` similarly selects a project or supplied summary while keeping
`showDebugDiagnostics` local to the summary occurrence.
Both overview resolvers return `Except String`: a missing or malformed captured
model is an error. An explicitly supplied empty model remains valid.

Rebuild downstream Lean modules and generated output when adopting this API.

Use `PreviewSource.traversalPreviewCandidateKey?` for references that allow
statement, proof, or external-markup fallback. `traversalLookupKey?` selects only
statement/proof bodies without decoding their document blocks; `traversalEntry?`
returns that selected entry when its content is needed. Read `PreviewCache.Entry.blocks`
directly. Metadata-only consumers can still decode `Metadata` or `Occurrence`
without loading the body.

`TraversalPreviews` selects one occurrence per `(label, facet)`, preferring a
nonempty body over a placeholder. Its entry owns the body, canonical target,
Lean source location and original-source reference. Node links and public
cross-references use the selected body target; document numbering remains stable
across repeated occurrences. Manifest `sources` come from each selected facet.
External declaration rows are keyed by `(statement occurrence, canonical declaration)`;
canonical declaration links resolve through the selected statement's row. Repeated
statements therefore have distinct DOM IDs even on the same page.

Literate code is represented by `InlineCodeBlocks`, an ordered collection of
`InlineCodeData` records. Each record has its own `blockId`, derived from the source
module and byte position. `TraversalIndex.InlineCode.blocks` selects all blocks for
a label; `forDecl?` finds the block owning a declaration. These are document-local
panels. `BlockCodeData` holds project facts in `literateDeclarations` and
`externalDecls`; `RenderNode` captures both, independently of which chapters are
included. `LiterateDeclarations` shares the declaration record used by inline
panels, without carrying a block identity or folding options. Code-summary
renderers receive traversed `inlineBlocks` separately for preview lookup keys.
`leanCodePreviewKeys` lists available code previews only, shared by both facets.
Each code-preview entry supplies its own declaration facts in `codeData`.
Manifest-backed composite renderers pair the included `RenderedContent.codeBodies`
with their `codeData`, so panel status follows the included bodies while heading
status follows the project entry.
Treat these keys as opaque; regenerate artifacts after changing source locations.
Relation entries now carry `dependencies`, an array of records binding `facet`,
`origin`, and `intent` together, instead of a separate `axes` array. Facet-specific
views filter these records before deriving badge codes; statement metadata cannot
leak into a proof panel. Graph-edge `axes` are unchanged. `PanelEntry` uses the same
records and derives `badgeCodes`; relation-header helpers now return pure HTML.
The shared `HeaderExtras.forFacet isProof uses statementExtras` policy selects
before building: the statement-only builder is lazy and never runs for proofs.
Attach source/custom extras to its result explicitly. Live and manifest-backed
shells retain empty dependency chips and the missing Lean association signal.
`Relation.Dependency.ofUseRef` and `Relation.addUse` take `PreviewCache.Facet`
directly; callers should pass `.statement` or `.proof` instead of booleans.
Rebuild downstream Lean consumers and regenerate manifests, traversal checkpoints,
and browser API artifacts for this change (internal schema marker 9).
Regenerate old artifacts after changes to the generated-data contract. The
reader's stale-artifact diagnostic supplies the required rebuild guidance;
clients must not depend on the value of the internal schema marker.

### Keyed source and realization data

`Informal.Data.NodeInventory` is the compiled node information for one Blueprint
label: the checked assembly of every registration, with its module provenance
(`ownerModule`, `modules`). It stores keyed `sources`, scoped `uses`, and typed
`nativeAssociations`; it no longer stores a fixed statement/proof body or fixed
external-reference arrays. The persisted input is the label's
`Environment.NodeRegistrations`; the inventory is rebuilt from it on import and is
read with `Environment.getNodeInventory?`.
Use `NodeInventory.proseView origin format role`, `usesOn role`,
`nativeRefsOn placement`, and the other `NodeInventory` helpers for display. These
are derived views and must not be written back as semantic input: they
intentionally omit some destination and scope information retained by the keyed
arrays.

Custom source producers submit an `Informal.SourceData.Registration` through
`Informal.Environment.contribute`. The registration extends the shared node
metadata and carries `SourceData.SourceSelection` values with a
`SourceDestination` (node, origin, format, and optional role), a document key
with `system` and `project` context, source location, and typed payload.
Set `introduces := true` on producers that introduce a concept, including
bodyless statements. Proof and metadata extensions can leave it false. Prose, text and markup sources
state their role, such as `statement`, `proof` or `implementation`; Rust code
blocks are `implementation`. Compiled Lean payloads state no role
(`role := none`): capture derives each declaration's roles from its checked
classification. Each `AuthoredUse` names its exact source realization and an
`AuthoredTarget`. A bare label uses the source origin, a reached base retains
the target base discovered through a Lean declaration, and an exact target
names all four fields. Lean statement and completion demands select different
contracts. A prose citation records the authored selector in its review binding
and can be resolved without depending on native completion.

A `SourceData.NativeAssociation` attaches a compiled declaration to a node. Its
`placement`, such as `statement` or `proof`, only says where the declaration is
presented. The declaration's roles come from its checked classification: a
theorem contributes a statement and proof, a data definition a type-only
statement and implementation, and a proposition definition a statement.
Only a declaration that cannot be classified falls back to its placement, so it
stays visible where its author put it.

Identified records in `Informal.Contributions.Record` carry native declaration
associations and priority. Call `Environment.contributeRecord` when supplying
those selected facts; its producer-site identity must be stable across import
replay. Ordinary directives and attributes already use the same environment
admission path. A registration/import candidate is committed as a unit;
capture rejects structural conflicts instead of returning a partial registry.

Use `Informal.Realizations.Capture.capture` for consumer validation rather than
assembling a `Registry` from display data. Capture gathers the ordinary source
inventory and explicit authoring records, checks current Lean inputs, admits the
complete model, and returns one snapshot for graph, summary, headings, and CLI
queries. Pure `Validation`/`Translations` APIs can evaluate supplied contracts
and observations, but a supplied `passed` observation is not authenticated or
rechecked by those pure functions. Use the native capture/provider path when a
real Lean check is required. See [Lean completeness and realization
assessment](#lean-completeness-evidence) for the public query contract.

`Commands.CoverageSplit` uses `nativeCompleteRequirementsPending` and
`requirementsComplete`, replacing `formalizedWithoutAncestors` and `fullyClosed`.
`requirementsComplete` counts entries whose generated native checks and selected
Blueprint prerequisites pass. `nativeCompleteRequirementsPending` counts entries
whose local native checks pass while a selected prerequisite is unfinished.
Independent expected propositions and reviews have their own detailed results.

`Validation.NodeAssessment` folds the registry standing of each selected
ordinary Lean realization into its role. Each use requires all of its target's
ordinary Lean declarations, and its axis picks a theorem's statement or proof
check. `manifest.frontier.uses` retains the exact edge inventory and failed
selections. Widgets and code headings share the same standing-based wording.

Node labels are stable global concept identifiers within the Blueprint.
Realization keys are node-scoped selectors for current representations, with no
cross-revision stability guarantee. Agent workflows should retain the node label
and query its current realizations; persisted evidence must still match current
content and requirements.

Ordinary capture validates public labels before returning a snapshot: labels must
be nonempty, round-trip through Lean name JSON, and have distinct readable CLI
spellings. The same check includes unresolved dependency targets and parent group
names (groups have their own namespace). For example, a simple string label
`"A.b"` and the hierarchical Lean name `A.b` are individually supported but cannot
identify different nodes in one capture because both query as `A.b`. Choose
explicit distinct labels to resolve the diagnostic. Pure registries can still
represent arbitrary typed names; they are not a bypass for public capture checks.

Public JSON name fields use Lean's display encoding. Internal admission,
producer identities, and content bindings use structural identities.

Native expected-goal results expose `Goal.fingerprint`, an opaque structural
identity scoped by its context. This replaces `Goal.proposition`; it is not
readable proposition text, and comparing fingerprints does not perform Lean
conversion checking. The native provider still checks the independently authored
expectation and witness using definitional equality and the kernel.

Realizations use the key `(node, origin, format, role)`. Markdown and Verso
docstrings use `docstring` and `versodocstring` respectively. A Lean theorem can
supply separate statement and proof realizations from one declaration: the
statement selects its proposition, while the proof selects its implementation.
In Lean, `Realization.body` is either `.planned` or `.materialized` with
declaration and document selections. Admission requires at least one selection
for a materialized body. The core `Realization` serializer emits flat `stub`,
`declarations`, and `documents` fields. The realization display row exposes
`planned` and the registry's `standing`.

Translations use the closed `TranslationKind` cases `.correspondence`,
`.proves`, `.formalization`, and `.informalization`. Endpoints name exact
realizations, with disjoint keys on each side. Lean's `EndpointRole.semantic`
serializes as `"target"`, and `.context` serializes as `"context"`. Rewriting proof content does not change a statement binding when the
selected statement and its interpretation stay unchanged. A proof required only
as a completion prerequisite remains a separate gate and is not implicitly added
to the reviewed content. Native completeness is still checked against the
current source.

Planning vocabulary is scoped by `(origin, format)`. Built-in roles apply to
known scopes, and explicitly registered realization keys can use a custom role
without authorizing that role for absent keys. A node's display includes links
incident to the node through either semantic or context endpoints.

Link display rows expose `standing` and nullable `coverageResult` and
`correspondenceResult` statuses. Formalization coverage checks semantic target
completion, and informalization coverage checks delivery of target content.
Correspondence requires an attached claim or a translation-owned review listed in
`required`. When correspondence is contracted, its own obligations are evaluated
independently of target coverage. Use `Registry.resultFor` for the aggregate
translation result, which requires all applicable projections to complete. A completed correspondence can link a realization to an
independently complete semantic peer on the opposite side at the same node.

Each review obligation names its criterion and required reviewer. A
`ReviewSelection` explicitly selects its current judgment, or selects none;
stale, missing, rejected or unsuitable selected judgments do not fall back to an
older approval. Requirement bindings include the selected subject/content and
its local contract, while evidence and review-selection state affect eligibility
and completion rather than the binding. The `vbp-binding-sha256-v6` encoding
makes older bindings stale; recapture and reassess affected judgments. See the
[bindings and prerequisites](design/REALIZATIONS_AND_TRANSLATIONS.md#bindings-and-prerequisites)
for source identity and migration limits.

`NativeLean.CheckedDeclaration.classification` carries a closed declaration
classification when the checked environment supplies the original declaration
kind. Its roles are an ordered array of `NativeLean.NativeRole`. Convert with
`NativeRole.toName` at generic realization and source boundaries. The
`NativeSource.Prepared.roles` replay field continues to use Lean names.

`NativeLean.SemanticContext` takes `ContentScope`, project and roots. Create it
with `NativeLean.newSemanticContext` within one immutable checked environment;
reuse it sequentially within that capture only. `NativeLean.Checked` and
`NativeSource.Prepared` expose implementation `semanticContext` and
`statementContext` descriptors separately. These opaque descriptors are freshness
inputs, never proof certificates. Ordinary consumers should use capture rather
than assemble provider descriptors themselves.

Standalone source adapters can use `NativeSource.prepare` for checked declaration
identity and `NativeSource.prepareDocumented` for the declaration's own comment.
Ordinary graph and query consumers use `Capture.capture` for admitted models and
validation evidence.

Capture resolves native declarations, including inline Lean code and named
specifications, from the checked environment. Direct documentation comes from
Lean's compiled metadata. Markdown binds the stored string and Verso binds a
tagged encoding of its elaborated structure and supported extension payloads.
An unsupported extension produces `unsupported-docstring-extension` and
leaves the declaration's native checks available. Rebuild the owner to update
any of these inputs.

Verso registration copies the authored prose or fence body during elaboration.
Directive headers and options are separate from the prose selection. Inline
Lean registrations carry the typed module that compiled their declarations.
The `DocumentKey` encodes the module name losslessly and identifies the selection.
Source links and physical paths are presentation metadata. Only `AuthoredBatch.sources`
uses the document reader. Those keys must have project-relative paths to
external non-Lean files. Reviews over migrated selections may need to be
recaptured and reassessed.

During Manual traversal, Blueprint records preview identities, rendered bodies, Lean-code
associations, citations, graph data, and external-markup witnesses in traversal
state and traversal domains. `HtmlDocument.traverse` runs Manual traversal and
checks that another pass changes neither the document nor its state. Logged
errors prevent admission, including errors from a stable traversal. The captured
graph and summary must be present and decodable. This adds one verification pass
until Verso exposes convergence in its traversal result.

`PreparedRendererState.prepare` accepts that checked document, applies Blueprint
HTML asset patches, and constructs the `PreparedPreviewState` relation indexes.
It retains the checked text, configuration, and mode; `BlueprintExtraStep` now
accepts only this prepared wrapper. Custom steps read `text`, `config`, `mode`,
and `state` from it instead of receiving four independent arguments.

`blueprintMainWithPreviewData` also fills `previewFiles?` once before page
emission. The standard graph HTML renderer consumes those finalized graphs;
post-render export writes the same manifest/cache pair and merges hover docs only
after Verso has written the page hover table. `emitBlueprintPreviewData` consumes
this prepared result and no longer accepts extension implementations or markup
configuration. Use `blueprintMainWithPreviewData` to request preparation, rather
than adding the exporter to plain `blueprintMain`'s extra steps. Plain generation
leaves `previewFiles?` absent and performs no preview resource rendering.

`Files.withPageExtensions` binds the standard graph, informal-block, and Blueprint
reference HTML implementations to the prepared output. Graphs reuse their finalized
objects; relation panels and inline references share one `PreviewArtifactIndex`.
Only preview keys are filtered: titles, links, relation rows, and badges retain
their semantic meaning. A single relation without a preview opens a normal relation
panel instead of creating an inline hover trigger without a lookup key.

Traversal, TeX, and other extension hooks are preserved. Custom replacements for
these standard HTML implementations need to integrate resource selection explicitly.
The lower-level adapters are `Commands.withPreparedGraphs`,
`Block.withPreviewAvailability`, and `Inline.withPreviewAvailability`.

Cached preview bodies use the same reference and relation presentation policy.
`Block.withPreviewRendering` and `Inline.withPreviewRendering` accept a
`PreviewResources.Render` hook: page adapters render immediately, while resource
construction retains pure presentation decisions until availability is known.
Semantic lookup and document-body rendering happen before that hook. Structured
HTML and its hover payloads are finalized before cache serialization, without
rendering bodies again or parsing opaque HTML. External raw HTML remains opaque;
custom renderers must use the hook to participate in resource selection.
`PreviewResources.Render` is a pure keyed choice with two lazy HTML branches.
`immediate` constructs the selected branch; `deferred` retains both branches in a
self-contained intermediate HTML node. Fragments can be composed independently:
there is no mutable session, indexed side table, or retained rendering closure.
Keep them structured until `PreviewResources.finish available`, which returns
`Except String Html` and diagnoses malformed choices or branches that disagree
about body presence. It recursively validates the selected path, not discarded
alternatives. Both unresolved and resolved fragments have type `Html`; the
production boundary and tests enforce finalization before serialization, rather
than a distinct resolved-HTML type. Serialize only the successful result. These temporary nodes
are implementation data and never belong in emitted HTML or saved state.

Direct preview-data callers can still use `PreparedPreviewState.prepare` for
synthetic or partial states: this narrower API only prepares relation indexes.

Delayed HTML generation writes a versioned Blueprint checkpoint containing the
unpatched document/state pair and serializable layout settings. It prepares no
preview resources and emits no HTML or xrefs until resumed. Resume checks the layout and fixed point, reapplies
renderer preparation, and writes xrefs into the selected output directory.
The checkpoint's saved document and captured project model are authoritative;
resume does not replace them with the current generator's document or model.
Output destination, output scheduling, verbosity, and traversal limit may change.
Other serializable settings must match, including draft selection, split depth,
and assets. Asset bundles compare as sets, independent of JSON array order;
ordered configuration fields such as extra head elements remain order-sensitive.
Single-page output normalizes split depth to zero. Legacy Verso
`SavedState` files must be regenerated; they lack the layout binding.

These checks establish a fixed point under the current extension implementations,
not correctness of arbitrary extension code or cryptographic checkpoint integrity.
Function-valued hooks are supplied by the current generator, not serialized.
TeX still uses Verso's separate traverse-and-emit function and does not yet cross
this boundary; the upstream emitter seam is tracked in UPC-0002.
`Informal.PreviewManifest.buildPreviewDataFiles` then assembles structured resource
candidates and finalizes their nested views and manifest references against one
resource index, producing the emission-ready semantic manifest/rendered-fragment-cache
`Files` pair. This is the sole construction path for emission-ready resources.
The redundant `PreviewDataModel` and its serialized-artifact promotion API have
been removed. Tools that already own serialized data use `PersistedFiles` and
`vbp check`; auditing does not promote that data to `Files`.
`File.finalizePreviewReferences` is a pure semantic projection for testing and
reference filtering, not an artifact validator or an admission function.
The final type has a private constructor, so unresolved candidates cannot enter
the normal emission path. Generated ESM APIs load those two files; they do not rerun
traversal and should not recover semantics by scraping cached HTML.

Persisted or externally supplied manifest/cache pairs enter maintainer audits
as `PreviewManifest.PersistedFiles`, not as emission-ready `Files`. Parsing each
file cannot by itself establish their cross-artifact reference invariants;
`vbp check` reports violations without repairing or promoting the decoded pair.
Preview keys must be unique within each file: repeated manifest preview keys or
HTML cache entry keys are audit errors, even when their payloads agree. Matching
keys across the two files are expected and are not duplicates.
A cache key with an empty or whitespace-only body is unavailable and receives an
audit diagnostic even if nothing references it. Blank detection agrees with the
browser's `String.trim()` contract, including Unicode whitespace.

Source-provenance data also lives in the manifest. Declared source documents
are exported as `sourceDocuments`. Each manifest entry carries a `sources` array
of zero or more refs pointing back to those documents.

The following excerpt omits unrelated manifest-entry fields but includes every
field of the source-provenance objects. Optional values are emitted as `null`
when absent, rather than omitted:

```json
{
  "sourceDocuments": [
    {
      "id": "paper",
      "title": "Representation Theory",
      "kind": "pdf",
      "pdf": "source/paper.pdf",
      "pageRoot": "source/pages",
      "imageRoot": "source/pages/images",
      "textRoot": null,
      "textUrl": null
    }
  ],
  "previews": [
    {
      "sources": [
        {
          "document": "paper",
          "spans": [
            {
              "page": "12",
              "anchor": "lem:representation",
              "citation": "Lemma 4.2",
              "text": {
                "path": "source/pages/page-12.md",
                "startLine": 41,
                "endLine": 45,
                "startCharacter": null,
                "endCharacter": null
              },
              "pdf": {
                "path": "source/pages/page-12.pdf",
                "image": "source/pages/images/page-12.png",
                "box": {
                  "scale": 2,
                  "pageWidth": 1600,
                  "pageHeight": 2200,
                  "xMin": 120,
                  "yMin": 240,
                  "xMax": 980,
                  "yMax": 520
                }
              }
            }
          ]
        }
      ]
    }
  ]
}
```

Clients should read `entry.sources`; the manifest does not emit a singular
`entry.source` field. Most block and external-markup entries have at most one
source ref, while Lean-code preview entries can aggregate refs from multiple
sourced Blueprint nodes that share the same rendered Lean preview.

Generated browser APIs expose the same split. Data-only clients should use
`api/data.mjs` when they only need manifest facts: `loadManifestEntry`,
`loadManifestNode`, `loadGroup`, `loadGroups`, `loadSourceDocument`, `loadSourceDocuments`, and
`resolveSourceMetadata` do not import DOM rendering code. Render-capable clients
should use `api/preview.mjs`
when they also need `resolvePreview`, `renderNode`, canonical node loading, or
hydration. Both entrypoints reuse the cached manifest load; resolving source
metadata does not fetch a second JSON file.

Clients can call `resolveSourceMetadata(source)` from either entrypoint when
they want the source refs attached to a preview joined with declared
source-document metadata. The `source` argument can be a preview key, a manifest
entry, or a result returned by `resolvePreview`, `resolveCanonicalPreview`, or
`renderNode`:

```javascript
const key = api.statementPreviewKey("Chapter2:Problem2.11.6");
const sourceMetadata = await api.resolveSourceMetadata(key);
if (sourceMetadata.ok) console.log(sourceMetadata.sources[0].document?.title);
```

`api/data.mjs` exposes `resolveSourceMetadata` both as an isolated
`createPreviewData()` instance method and as a module-level named export. Use
the instance method when a client supplies a custom `fetchJson`; the module-level
export is convenient for ordinary generated-site scripts that use the default
loader.

Page blocks render source chips from their occurrence provenance; browser-rendered
previews obtain the selected facet's provenance from the manifest. The API returns
structured metadata only: richer PDF page viewers and crop overlays remain Blueprint/Verso
interface work rather than browser API policy. Returned file paths and
PDF/image/text coordinates are metadata; `resolveSourceMetadata` does not fetch
those assets or decide how a richer source review interface should look.

Here `ok: true` means the entry has provenance, not that an original excerpt is
available. A source may have `document: null` when its document id cannot be
joined, and an anchor-only span may have no displayable location. Clients should
preserve the citation and anchor in those cases and distinguish metadata-only,
unresolved-document, and unavailable-asset states in their own source UI. Do not
substitute informal Markdown/TeX and present it as the original source.

Source anchors are scoped by document id; use `(documentId, anchor)` for
source-native identity within a site, never the human-readable citation. Neither
an anchor nor a printed page label implies a physical PDF destination.

When a sourced Blueprint node has associated Lean code previews, the
corresponding `leanDecl` or `inlineLeanCode` manifest entries also expose every
owning ref in `sources`. This union means **sources of linked Blueprint nodes**,
not that the Lean declaration was authored in every cited document. Authoring
currently accepts one document ref per statement/proof occurrence; the plural
export is not general multi-document authoring for a single facet. External
declaration previews are keyed by canonical Lean declaration; inline-code
previews are keyed by the source code-block identity, so all declarations from
one inline block share one rendered preview
entry. Declaration-specific inline identity is the source code-block identity plus
the declaration's position in the owning block entry's ordered inline code
metadata (`definedDefs` followed by `definedTheorems`). This lets audit clients
follow the source-document, Blueprint-node, and Lean-code chain without
scraping rendered HTML.

Lean-side clients that need common manifest queries should use the helper
methods on `Informal.PreviewManifest.File` rather than reimplementing filters:
`nodeEntries`, `findQueryableEntriesByLabel`,
`findPrimaryQueryableEntry?`, `blockStatementEntries`,
`findBlockEntriesByLabel`, `findPrimaryBlockEntry?`, `sourceDocument?`,
`entriesWithSource`, `entriesForSourceDocument`, `ownerValues`, and `tagValues`.
The manifest stores one `nodes` row per included Blueprint label. Its `assessment`
carries the captured validation. When the label has a display resource,
`primaryKey` identifies it. For a bodyless occurrence, `primaryKey` is null
and `bodyless` supplies the occurrence metadata and canonical link. The node
still participates in status, counts and the work queue.
The internal manifest schema is version 34. Lean/VBP manifest readers check the
`vbpInternalSchemaVersion` marker. Rebuild generated sites with
`lake exe vbp build` when migrating across versions.

Each preview entry has an ordered `declPopupItems` array. A `leanDecl` entry
has one row. A code-only block with exclusively external declarations has
one row per occurrence, in the order of `leanCodePreviewKeys`. An empty
array selects the HTML path for other entries, including groups that mix
inline and external code. A diagnostic row occupies its place in the list.

| `BlueprintDeclPopupItem.kind` | Payload |
| --- | --- |
| `snippet` | `fields.locator` identifies the chunk and record. `fields.badge` and `fields.origin` describe this occurrence. |
| `missing` | `value` is the written name that could not be resolved. |
| `renderError` | `fields.written`, `fields.message` and optional `fields.sourceHref` describe the failure. |

The row format follows VIR `json-safe-v1`. Every optional field is present
as `{kind: "none"}` or `{kind: "some", value: ...}`. The origin link uses
the literal key `href?`. Only displayed snippet rows require chunks.
Use `codeData` for the underlying declaration facts, including declarations
whose preview failed. A row describes one occurrence, so two rows can
share a locator and display different badges.

The `metadata` query selects nodes with owner, tag, priority, or effort metadata.
`manifest.frontier.actionableStageMap` projects ready native declaration checks by
label. The work queue joins that map to included nodes and picks one stage per
label in the order `statement`, `implementation`, `proof`. A graph-free chapter
has the same work queue as one that
displays those nodes in a graph. Additional markup previews do not increase
node counts. Use the queryable helpers for the
same node selection as `lake exe vbp query`; use the block-only helpers when a
consumer explicitly needs rendered block entries and should exclude
source-backed bodyless external-markup nodes. Entry- and node-level helpers
`Entry.hasSourceDocument`, `NodeOccurrenceMetadata.matchesText`, and
`Entry.matchesCode` provide
the same source filtering and search predicates used by the `lake exe vbp query`
interface.

The manifest’s `frontier` contains exact-key `uses`, the direct requirement
graph (`key`, `prerequisites`, `status`, and `ordinaryNative`), minimal semantic relation
incidences, and typed `actions` with exact anchors. The existing display rows
carry the independent `coverageResult` and `correspondenceResult` projections.
`vbp query frontier <label> [--full]` follows these identities across rendered and
off-site nodes. By default, it returns the **open frontier**: the walk traverses
all reachable prerequisites internally so `nextActions`, `unresolvedPrerequisites`,
and `cycles` stay exact, while settled/completed ancestor realizations and
completed relations are omitted from `dependencies` and `relations` and summarized
in `counts.omittedCompletedAncestors` and `counts.omittedCompletedRelations`.
Emitted `dependencies` record compact `[origin, format, role]` realization tuples
with `depth`, `via` vertex tuples, and `edgePurpose`; `nextActions` and `cycles`
`path` steps expose `to` (vertex tuple) and `edgePurpose`, collapsing contiguous
runs of `>= 2` settled intermediate hops into `{skippedCompleted, to, edgePurpose}`;
`target.assessment.proseCorrespondence` summarizes completed root links in
`omittedCompletedTranslations` / `omittedCompletedOtherTranslations`; `relations`
and `unresolvedPrerequisites` emit compact summaries. Pass `--full` to include the
complete transitive cone (including settled ancestors and completed relations)
with full typed `PathStep` records (identifying both `source` and `target` by
realization or requirement key, including hops through translation and claim
reviews), full `UseEdge` `selection` objects, and full relation records
(`RealizationDisplay.Link` for rendered relations, and `RelationIncidence` with
`key`, `kind`, `source`, `target`, and `standing` for off-site relations without a
display row). Similarly, `vbp query prose-backlog [--ready-only] [--full]` and
`vbp query diagnostics [--full]` default to compact summaries (with multi-node
list selectors `labels`, `work-queue`, default `prose-backlog`, `metadata`,
`search`, and `code` omitting unset triage fields, redundant `authoredLabel`,
`key`, `href`, and `leanCodePreviewKeys`, and default `prose-backlog` emitting
compact `[node, origin, format, role]` `target` tuples matching `outstanding`)
and expose full node summary,
`RealizationKey`, `citations`, and `selection` payloads under `--full`. Pass
`--ready-only` to `prose-backlog` to return only ready entries with an empty
`unresolvedReferences` array while preserving site-wide `totalCount`,
`readyCount`, and `unresolvedReferenceCount`.
A `create-target` action carries its exact `target`. A missing policy
destination is `pending` for an on-site citation and `unassessed` for an
off-site citation without evidence. A citation check's `outstanding` lists the
exact destination roles that still need to complete.

```lean
import VersoBlueprint.PreviewManifest

def primaryNodeTitle?
    (manifest : Informal.PreviewManifest.File)
    (label : String) : Option String :=
  (manifest.findPrimaryQueryableEntry? label).map (·.title)

def workQueueNextSteps
    (manifest : Informal.PreviewManifest.File) : Array (String × String) :=
  let stageMap := manifest.frontier.actionableStageMap
  manifest.nodes.filterMap fun row => do
    let _ ← row.assessment
    let stage ← stageMap.get? row.label
    return (Informal.PreviewManifest.labelString row.label, stage)
```

Generator-side Lean callers can configure source-backed external-markup cache
fragments with `Informal.ExternalMarkupRender.Config`. The
default mode, `.markdown`, renders selected Markdown slots through MD4Lean with
raw HTML disabled and falls back to escaped source if MD4Lean cannot render the
fragment; TeX falls back to escaped source. `.source` always emits escaped
source; `.none` keeps
external-markup entries semantic-only with no generated HTML-cache fragment.
Relation, graph, and Lean-code preview references are serialized only when the
referenced preview key resolves through both the manifest and HTML cache.
Plain/direct renderers without prepared resource data may still start from
traversal preview candidates; browser
preview APIs report semantic-only missing bodies as
`semantic-preview-body-missing` rather than as stale cache data.
Set `showSourceNotice := false` when an embedding context should omit the
visible source-backed notice from generated fragments.

#### Manifest Label Fields

Manifest entries serialize several label-like fields with distinct roles:

- `key` is the canonical lookup/cache identifier for a manifest entry. It may
  contain a target-family prefix such as `externalMarkup:` and should not be
  treated as display text.
- `targetKind` says how to interpret the key namespace: `block`, `leanDecl`,
  `inlineLeanCode`, `citation`, or `externalMarkup`.
- `label` is the canonical target label used for semantic identity.
- `authoredLabel` is the authored/display string form. UI and review clients
  should prefer it when presenting or round-tripping labels that contain
  punctuation.

Group membership is normalized: an informal block or source-backed
external-markup entry's optional `parent` names one record in the manifest's
top-level `groups` array. Each group stores its traversal-ordered statement
members once. Group labels are unique, each member label belongs to at most one
group, and participating manifest entries and bodyless node rows must agree with the catalog on group
ownership and `parentTitle`. Every group member joins either a matching
block/external-markup preview entry or a `nodes[*].bodyless` row.
Both `vbp check` and the browser manifest loader enforce these joins and reject
conflicting ownership, duplicate membership, and broken preview references. Browser clients can join these records
with `loadGroup(entry.parent)` or enumerate them with `loadGroups()`; Lean
clients can use `PreviewManifest.File.groupForEntry?` when they need the current
entry filtered out of the member list.

Relation entries in `uses`, `usedBy`, and top-level `groups[*].entries` carry
their own `previewKey` field. That field is either a non-empty key that resolves
through both the manifest and rendered-fragment cache, or `null` when the
related node has no manifest/cache-backed preview in the generated artifact
set. Fresh generated data does not use an empty string as a no-preview sentinel.

Use `Informal.PreviewManifest.previewMetadataLosses state manifest` to audit
whether traversal-preview metadata survived manifest construction. A non-empty
result means a traversal preview, such as a bodyless directive carrying
`(lean := ...)`, had Lean preview keys that were not represented by the matching
manifest entry. The standard preview-data generator reports the same condition
as a non-fatal warning so source-backed import issues are visible without blocking
site generation.

Three common workflows consume that same model:

1. A Manual page can graft a node from the same document while traversal state
   is still available.
2. A Slides deck or generated audit page can graft nodes from a manifest/cache
   pair emitted by a Blueprint site.
3. Browser-side UI can use the generated ESM modules to create a renderer,
   resolve previews, and insert hydrated fragments after the page loads.

## Graph Data APIs

Lean callers can build the semantic graph object from elaboration state with
`Informal.Graph.buildModel`. Before Verso traversal finishes, the value is a
`GraphModel`: it may not yet include rendered hrefs or display titles and it
contains no derived edge, child, or DOT-variant caches:

```lean
import VersoBlueprint.Graph

def semanticGraph (snapshot : Informal.Realizations.Capture.Snapshot) :
    Informal.Graph.GraphModel :=
  let roots := snapshot.registry.nodes.map (·.label)
  Informal.Graph.buildModel snapshot roots
```

`GraphModel` has one topology representation: each node's `statementUses`,
`proofUses`, and `parent`. Its `groupMetadata` records carry only label, title,
and declaration status. Select and transform nodes at this stage. For the
common live/disk overlay case, `mergePreferLeft` selects the preferred model's
complete node record for each label rather than combining topology fields:

```lean
def mergedSemanticGraph
    (live disk : Informal.Graph.GraphModel) : Informal.Graph.GraphModel :=
  live.mergePreferLeft disk
```

If both inputs are already finalized, convert them back only for selection and
merge, then finish the result immediately. This deliberately discards their old
edges, group children, and variants instead of attempting to combine them:

```lean
def mergeFinishedGraph
    (key : String)
    (live disk : Informal.Graph.GraphData)
    (options : Informal.Graph.GraphOptions) : Informal.Graph.GraphData :=
  (live.toModel.mergePreferLeft disk.toModel).finish key options
```

The caller chooses the new record's stable key and render options; neither is
inferred from the projections being discarded.

`GraphModel.canonicalize` is safe before caching: it retains the first complete
node record for each label, canonicalizes repeated dependency refs, and merges
group metadata. `Informal.PreviewManifest.File.toGraphModel` reconstructs a
project-wide `GraphModel` directly from persisted manifest `nodes`, `groups`,
and default-visible `frontier.uses` edges without requiring a single rendered
`{blueprint_graph}` block. For scoped projections on the semantic model, `GraphModel.induce`
retains only nodes in a `NameSet` plus their referenced group metadata, while
`GraphModel.neighborhood` and `GraphModel.neighborhoodOf` select directed
upstream/downstream k-hop cones around one or more seed labels without hub
expansion across unrelated siblings. `GraphModel.finish` is the lower-level finalization operation.
It derives one edge per retained source/target pair with combined
statement/proof axes, omits dependencies with a missing source endpoint,
derives group membership from node parents, preserves metadata for retained
groups, and generates the DOT variants from that same graph.

The resulting `GraphData` constructor is private. A finished record can be
inspected or converted back with `toModel`, but its topology cannot be changed
while retaining old edges, children, or variants. `FromJson GraphData` likewise
rejects duplicate dependencies and any edge, group-membership, preview mapping,
or DOT variant that disagrees with the authoritative nodes.

Topology finalization and preview-artifact resolution are separate boundaries.
`GraphModel.finish` fixes topology and DOT exactly once. Later, after the
manifest and rendered-fragment cache are both known,
`PreviewManifest.File.finalizePreviewReferences` uses
`GraphData.filterPreviewReferences` to remove unavailable preview keys from nodes
and their variant lookup entries together. That synchronized post-pass cannot
change nodes' dependencies or parents, derived edges or children, or DOT, and
cannot rewrite one preview key into another.

Once traversal has completed, use `Informal.GraphApi` to finalize either one
rendered graph block or every graph cached during traversal:

```lean
import VersoBlueprint.GraphApi

def graphForRenderedBlock
    (state : Verso.Genre.Manual.TraverseState)
    (blockId : Verso.Multi.InternalId)
    (semantic : Informal.Graph.GraphModel) : Except String Informal.Graph.GraphData :=
  Informal.GraphApi.finishDataForBlock state blockId semantic {}

def allRenderedGraphEntries
    (state : Verso.Genre.Manual.TraverseState) :
    Array (Except Informal.TraversalIndex.DecodeError
      (Informal.TraversalIndex.StoredEntry Informal.Graph.GraphData)) :=
  Informal.GraphApi.cachedEntries state
```

Graph traversal caches store model selection and `GraphOptions`.
`CachedGraphData.model := none` selects the shared captured project graph;
`some model` supplies canonical topology for a custom graph. Project graph
occurrences do not copy topology. No occurrence caches derived edges, group
children, or render variants.
`cachedEntries` preserves malformed traversal-cache records as `DecodeError`
values and successful records as canonical-name/data pairs, so callers can
report corruption instead of silently omitting graphs. The generated-manifest
path reports those errors and continues with valid graph entries.

Generated `blueprint-manifest.json` includes a `graphs` array. Each entry
contains `schemaVersion`, `nodes`, `edges`, `groups`, and `variants`, with
status enums, dependency axes, preview keys, hrefs when traversal resolved
them, and visual metadata for renderers that want Blueprint's default styling.
Graph schema version 12 exports the full legend and, when applicable, the group
legend in `legends`. A client-created graph uses the same legend as the site.
The visual fields `gradientangle` and `tooltip` may be omitted. Every node
carries `statementStatus`, `proofStatus`, and `actionableStage`. An unresolved
endpoint has both statuses `unassessed` and a null `actionableStage`. An associated
theorem with an unfinished proof can be `incomplete` with `actionableStage` set to
`"proof"`.

Read the scalar `NodeAssessment` from `manifest.nodes[].assessment` by node label.
The assessment carries nullable `statement`, `implementation`, and `proof` standings
and an `axiomLike` flag. A persisted catalog row can set `axiomLike` only if at least
one native role is present. Native actions for catalogued nodes require a
locally unfinished standing for their role. Displayed requirement references
carry an exact `ref.key`, which explanations use to follow prerequisites across
projects and off-site nodes. The manifest validates graph statuses against the
assessment and actionability against frontier actions. An uncaptured row with a primary
resource requires unassessed graph statuses and no stage. A custom graph node with finalized statuses and no capture gets a
bodyless catalog row with a null assessment. Captured use rows, requirements,
actions, and source diagnostics live in `manifest.frontier`. Rebuild generated
Blueprint sites when adopting this revision.

Generated `edges` and group `children` are projections of the authoritative node
fields. Lean and the browser require both statuses to be unassessed together
with a null actionable stage. A proof formalized with its ancestors requires a
formalized statement. A statement is `ready` exactly when the selected action is
`statement` or `implementation`. A `proof` action requires an incomplete proof. The browser also checks the render-variant contract. The `full` variant comes first, variant
keys are unique, and select/hover mappings target variants in the same record.
Lean's `FromJson GraphData` additionally checks edges, group membership, and
variants against the finalized topology. Treat generated graph data as immutable
output.

That finished traversal state is the appropriate public boundary. Consumers
should not reconstruct graph hrefs or titles from lower-level traversal
internals when the finalized graph data is available.

Finalized graph data is traversal-backed. Imported semantic nodes or code-only
nodes that have no rendered occurrence in the current site are omitted from the
public graph; explicit unknown-reference diagnostics are retained. Traversal
selects each graph node's preferred `previewKey`; manifest graph records then
validate those candidates against the emitted manifest/cache pair. When a
statement preview is unavailable but a proof preview exists, graph and relation
UI can point at the proof preview. Bodyless source-backed nodes can point at
their `externalMarkup:<label>` preview only when that key has a manifest entry
and rendered cache body. When a retained node has no manifest/cache-backed
preview in the generated artifact set, the manifest graph's `previewKey` is
`null` and its bundled variants omit the node from `previewKeyByNodeId`.
Preview-enabled pages reuse those finalized graph objects. Plain/direct graph
renderers may retain traversal candidates; the runtime still resolves them through
the manifest/cache pair. Use fixed facet keys such as
`PreviewCache.statementKey` or `PreviewCache.proofKey` only when your code is
explicitly requesting that facet.

| Need | Use |
| --- | --- |
| Reference title, target, and preview candidate from finished traversal | `RenderingResolution.reference` |
| Only a preview candidate key from finished traversal | `PreviewSource.traversalPreviewCandidateKey?` |
| Selected prose with its target and provenance | `PreviewSource.traversalEntry?` (complete `PreviewCache.Entry`) |
| Captured environment preview selection | `PreviewSource.capturedSelection?` (`Selection`) |
| Fallback environment preview selection (failed capture) | `PreviewSource.environmentSelection?` (`Selection`) |
| Manifest/cache-backed preview key in generated data | Finalized relation or graph node `previewKey` |
| Explicit statement facet identity | `PreviewCache.statementKey label` |
| Explicit proof facet identity | `PreviewCache.proofKey label` |

Both environment queries prefer the statement and can fall back to a proof.
Pass `(facet? := some .statement)` to request only the statement, or
`(facet? := some .proof)` for the proof. If competing editions leave the
statement ambiguous, the statement query returns `none`. Use
`capturedSelection?` for verified docstrings. After failed capture,
`environmentSelection?` marks a direct docstring as `unverifiedDocstring`.

The bundled graph renderer uses that finalized graph data as its block-level
source of truth. `GraphApi.finishData` attaches DOT render variants at the one
semantic-to-public topology boundary, so page rendering and custom clients
exercise the same schema and topology without scraping rendered graph pages.

Browser callers can use the generated ESM graph module directly:

```javascript
// Import graph helpers from the generated graph API module.
import { loadGraphs, getGraphData } from "../-verso-data/api/graph.mjs";

// Load every finalized graph record from blueprint-manifest.json.graphs.
const graphs = await loadGraphs();

// Read graph data embedded in a rendered graph block on the current page.
const graph = getGraphData(document);
```

`loadGraphs()` omits records that fail the current schema, top-level collection,
or render-variant checks. `getGraphData()` returns `null` when embedded graph
data is missing or fails the same checks. Lean remains responsible for semantic
topology agreement before serialization.

For rendering new graph blocks, prefer `loadGraphs()` and the manifest graph
record's Lean-emitted `variants` field. Generated graph blocks embed one
`script.bp-graph-data` payload that carries both the graph data and its render
variants for reading back graph blocks that already exist on a generated page,
including markup emitted by the page renderer.

The same module can render a graph from finalized manifest data. Rendering also
needs the Blueprint browser render runtime for preview surfaces, popovers, and
hydration. Custom module-only pages should pass an explicit API object as
`previewUtils`, usually one created with `createPreview()`. The ESM render
helpers lazy-load the interactive graph runtime, so callers should `await` them.

```javascript
import { createPreview } from "../-verso-data/api/preview.mjs";
import { loadGraphs, renderGraphData } from "../-verso-data/api/graph.mjs";

const previewUtils = createPreview();
const [graph] = await loadGraphs();
if (graph) {
  await renderGraphData(document.querySelector("#graph-host"), graph, {
    previewUtils,
    layout: "fill"
  });
}
```

Use `createGraphBlock(graph, options)` when a client wants to construct the
standard `.bp_graph_fullwidth` element first and insert or render it later. Use
`renderGraphData(host, graph, options)` when the host should be populated and
rendered in one call. Both helpers consume the graph record's precomputed
`variants` array and return `null` when it does not contain valid render
variants.

The module can also initialize an existing graph block. That existing-markup
path is for markup that is already present, such as the standard
`.bp_graph_fullwidth` markup emitted by `{blueprint_graph}`, including its
embedded `script.bp-graph-data` payload.

```javascript
import { createPreview } from "../-verso-data/api/preview.mjs";
import { renderGraphBlock } from "../-verso-data/api/graph.mjs";

const block = document.querySelector(".bp_graph_fullwidth");
if (block) {
  const previewUtils = createPreview();
  const controller = await renderGraphBlock(block, { previewUtils });
  controller.setView("full");
}
```

For slide or embed contexts whose container should own the graph height, pass
`layout: "fill"` or set `data-bp-graph-layout="fill"` on the graph block:

```javascript
import { createPreview } from "../-verso-data/api/preview.mjs";
import { renderGraphBlock } from "../-verso-data/api/graph.mjs";

const previewUtils = createPreview();
const block = document.querySelector(".bp_graph_fullwidth");
await renderGraphBlock(block, { previewUtils, layout: "fill" });
```

`await renderGraphBlock(block, options)` resolves to a controller with `render()`,
`scheduleRender()`, `setView(key)`, `setOptions({ direction, pack })`,
`setDirection(direction)`, `setPack(enabled)`, and
`setPreviewBehavior(mode, placement)`. Use `renderGraphs(root, options)` to
initialize every graph block under a document, element, or fragment.

Browser consumers should read graph data from the graph API, even when they are
also using the preview/render API:

```javascript
import { getGraphData } from "../-verso-data/api/graph.mjs";

const block = document.querySelector(".bp_graph_fullwidth");
const graph = getGraphData(block);
console.log(graph?.nodes.length ?? 0);
```

Standalone clients that do not render a graph block can still load the manifest
graph records directly:

```javascript
import { loadGraphs } from "../-verso-data/api/graph.mjs";

const graphs = await loadGraphs();
for (const graph of graphs) {
  console.log(graph.key, graph.nodes.length, graph.edges.length);
}
```

## Lean Graft and Render APIs

Custom generators should follow the same manifest/cache path as Slides. This is
the right layer for audit reports, dashboards, comparison pages, and other
interfaces that create their own wrappers around Blueprint nodes.

The useful data boundary is small:

- `Informal.Graft.BlueprintNodeConfig` is the command-level selection shape. It
  records the label plus options such as `facet`, `displayLabel`, `compact`,
  `showHeader`, and `siteBase`.
- `BlueprintNodeConfig.toNode` normalizes that selection into
  `Informal.Graft.BlueprintNode`, including the exact preview `key`.
- `BlueprintNode.toAttrs` and `BlueprintNode.fromAttrs?` encode and decode the
  neutral DOM shell used by generated interfaces. The decoder requires the
  encoded preview key rather than deriving one from label/facet attributes. The
  shell carries the `bp_graft_manifest_node` class as a documented selector for
  custom consumers.
  Slides use `Informal.Slides.blueprintNodeAttrs` and
  `Informal.Slides.renderedBlueprintNodeAttrs` to add slide-specific classes
  without making them part of the generic graft contract.
- `Informal.Graft.setClassAttr`, `Informal.Graft.appendClassAttr`, and
  `BlueprintNode.renderedAttrsWithClass` let custom renderers replace or extend
  CSS classes without creating duplicate `class` attributes.
- `Informal.Slides.SideBySideConfig` parses the Slides-only
  `blueprint_side_by_side` options such as `+boxed`, and its `attrs` helper
  produces the slide wrapper classes. Custom consumers arrange nodes in their
  own UI.
- Slide generators and other generated consumers should import and use the
  `Informal.Graft` node/config names directly.

Manual documents expose two attribute-owned authoring paths before reaching
this rendering boundary. `{includeBlueprintModule 0 Some.Module}` reads that
imported module's persistent, source-ordered label catalog and creates one
Manual part containing all directly owned nodes. `{blueprint_node "label"}`
materializes one imported attribute node at the command's source position. In
both cases the registered statement body is reused when present; otherwise a
code-only preview entry is produced. Only the declaration introducing a label
supplies an implicit docstring body. Ordinary informal nodes must already be
in the traversal, and Slides always use the manifest/cache supplied by their
generator. The module command is deliberately Manual-only. Module selection and
statement-facet materialization are document-elaboration concerns; persisted
informal proof bodies are not yet materialized from imported modules. The
config, manifest entry, and rendering APIs below remain shared.

`VersoBlueprint.Graft.Render` packages that lookup-and-render path for custom
interfaces. A consumer such as an audit view can provide its own wrapper
classes and diagnostics while reusing the same manifest/cache content:

```lean
import VersoBlueprint.Graft

def renderAuditNode
    (manifest : Informal.PreviewManifest.File)
    (htmlCache : Informal.PreviewManifest.HtmlCache.File)
    (label : String) : IO Verso.Output.Html := do
  let node :=
    ({ label := label, compact := true, showHeader := false } :
      Informal.Graft.BlueprintNodeConfig).toNode
  let ctx := Informal.Graft.RenderContext.ofPreviewData? (some manifest) (some htmlCache)
  Informal.Graft.renderNodeFromManifestCache
    {
      blockRenderConfig := {
        wrapperClass := "audit_blueprint_node"
        codeBodyClass := "audit_blueprint_code"
      }
      nodeAttrs := fun node =>
        node.renderedAttrsWithClass "audit_graft_node"
    }
    ctx
    node
```

Use `PreviewManifest.File.findEntry?` and
`PreviewManifest.HtmlCache.File.findHtml?` when you need direct lookup. For
client-facing node lists, use `PreviewManifest.File.nodes` or `vbp query labels`.
`nodeEntries` and `findPrimaryQueryableEntry?` select existing display resources.
A bodyless occurrence has a node row even when it supplies no preview resource. Code
panels can reuse `HtmlCache.File.codeHtmlBodies`.

A declaration can have different badges or source links in two blocks. The
HTML cache entry for a block may carry `codeOverrides`, an array of
`[codeKey, html]` pairs for just the panels whose presentation differs.
Each key must be unique within the entry. Both values must be nonblank strings.
Omit the field or use an empty array when all panels are shared. An explicit
`null` is invalid.

The graft and preview APIs select these fragments automatically. Custom
renderers should walk `leanCodePreviewKeys` in order, require the matching
canonical fragments and substitute any override from the selected block.
Keep the cache's hover table with its fragments. A missing snippet chunk
does not prevent rendering the complete cached group.

`renderNodeFromManifestCache` has three diagnostic branches that custom
interfaces can keep or override with `ManifestRenderConfig.renderMissingNode`:
missing manifest, missing manifest entry for the normalized node key, and
missing rendered-fragment body or incomplete full code-only group for a
manifest entry. The cache-miss branch also calls the context's `logError`
callback so generators can fail or report broken manifest/cache pairs
consistently.

Consumers that already have a semantic manifest entry and rendered body content
can call `Informal.Graft.renderNodeWithContent` directly. This keeps the graft
node attributes, wrapper classes, and `displayLabel`/`compact`/`showHeader`
behavior aligned with `{blueprint_node}` while letting the caller decide where
the content came from.

For still lower-level consumers, the final shared block-shell assembly point
remains `Informal.PreviewManifest.BlockRender.renderWithRenderedContent`. Pass
it the semantic manifest entry plus `BlockRender.RenderedContent`. Use
`BlockRender.htmlFragment` for bodies from `blueprint-html-cache.json`, and set
`codeData` to the metadata for the code bodies actually included in that
rendering, not all code associated with the semantic node. The render options
map directly to graft behavior:
`displayLabelOverride?`, `compact`, and `showHeader`.

For custom headings, `entry.heading displayLabelOverride?` returns an
`Informal.BlockHeading`. Use `caption` and `displayLabel` for separate spans
or `heading.title` for a single line. A display override affects the statement,
its proof target and its code panel. Keep using `entry.label` for node identity.
Callers migrating from `PreviewManifest.EntryHeading` should rename the display
field from `label` to `displayLabel` and pass the heading directly to
`InformalBlockRenderContext.forBlock`.

## Browser ESM APIs

Generated sites emit importable modules under `-verso-data/api/`:

- `data.mjs`
- `preview.mjs`
- `graph.mjs`

This section is a navigation guide for choosing the right generated module. It
is intentionally not the exhaustive JavaScript reference. Use the
[generated JavaScript API reference](https://leanprover.github.io/verso-blueprint/js-api/)
for complete export lists, signatures, typedefs, result shapes, and examples.

The relative path depends on the generated page location. Root generated pages
can import from `-verso-data/api/...`; nested generated pages commonly import
from `../-verso-data/api/...`. Generated clients that need to resolve the
module URL from an arbitrary page should use the same generated-data path
convention as `dataUrl`: find `/html-multi/` or `/html-single/` in the current
URL and append `-verso-data/api/data.mjs`,
`-verso-data/api/preview.mjs`, or `-verso-data/api/graph.mjs`.

Generated sites also emit root implementation modules,
`-verso-data/blueprint-data-api.mjs`,
`-verso-data/blueprint-preview-api.mjs`, and
`-verso-data/blueprint-graph-api.mjs`. The public `api/*.mjs` modules re-export
those implementations from shorter public import paths. The generated data
directory also contains internal support files used by those modules, such as
`blueprint-graph-core.mjs`, `blueprint-preview-core.mjs`,
`blueprint-api-common.mjs`, the `Commands/preview-runtime-*.mjs` renderer
chunks, and the `Commands/graph-runtime-core.mjs`/`Commands/graph.mjs` graph
renderer chunks. Those support files are not public import paths. New clients
should use the `-verso-data/api/` paths.

URL, key, manifest/cache, rendering, hydration, and graph helpers are available
through generated ESM modules. `api/preview.mjs` constructs its renderer
directly from emitted runtime chunks; it does not need
page-global render hooks. Graph
helpers live in `api/graph.mjs`. Use `createPreview()` when a client wants an
explicit renderer object. The top-level helper functions use module-local
defaults for small scripts.

Use these modules when the client can use normal JavaScript modules:

```javascript
import { createPreviewData } from "../-verso-data/api/data.mjs";
import { renderPreviewInto } from "../-verso-data/api/preview.mjs";
import { loadGraphs } from "../-verso-data/api/graph.mjs";
```

If the script does not know how deeply nested the current page is, resolve the
generated data URL using the same marker convention as the core helpers: find
the `/html-multi/` or `/html-single/` path segment and append
`-verso-data/api/data.mjs`, `-verso-data/api/preview.mjs`, or
`-verso-data/api/graph.mjs`.

Load generated data without importing render code:

```javascript
import { createPreviewData } from "../-verso-data/api/data.mjs";
import { loadManifestGraphs } from "../-verso-data/api/graph.mjs";

const fetchJson = async (url) => readFromClientCacheOrFetch(url);
const data = createPreviewData({ fetchJson });

const manifest = await data.loadManifest();
const entry = await data.loadManifestEntry(data.previewKey("addition_right_identity", "statement"));
const sourceMetadata = await data.resolveSourceMetadata(entry);
const graphs = await loadManifestGraphs(data.manifestUrl(), { fetchJson });
```

Render only a preview body fragment:

```javascript
// Import the key builder and body-fragment renderer from the generated module.
import {
  previewKey,
  renderPreviewInto
} from "../-verso-data/api/preview.mjs";

// Build the manifest/cache key for one rendered statement preview.
const key = previewKey("addition_right_identity", "statement");

// Choose the DOM element where the rendered fragment should be inserted.
const target = document.querySelector("#audit-preview");
if (target) {
  // Render only the preview body fragment into the target element.
  await renderPreviewInto(target, key);
}
```

Render the full generated Blueprint node from a module path and key:

```html
<!-- Provide a target element for the rendered Blueprint node. -->
<div id="blueprint-node"></div>

<script type="module">
  // Point at the generated ESM preview/render API module.
  const apiModulePath = "../-verso-data/api/preview.mjs";

  // Use a full preview key: "<label>--<facet>".
  const key = "addition_right_identity--statement";

  // Import the full-node renderer from the generated module.
  const { renderCanonicalPreviewInto } = await import(apiModulePath);

  // Find the target element in this page.
  const target = document.querySelector("#blueprint-node");
  if (target) {
    // Render the same Blueprint node wrapper used on the generated page.
    const result = await renderCanonicalPreviewInto(target, key);

    // Surface diagnostics when the key or generated source page is unavailable.
    if (!result.ok) {
      console.warn("Could not render Blueprint node:", result.reason);
    }
  }
</script>
```

Create an explicit renderer object and call the public methods from it:

```javascript
import {
  createPreview,
  previewKey
} from "../-verso-data/api/preview.mjs";

const api = createPreview();
const key = previewKey("addition_right_identity", "statement");
const target = document.querySelector("#audit-preview");

if (target) {
  await api.renderPreviewInto(target, key);
}
```

At a high level, the public generated browser modules are:

| Module | Purpose |
| --- | --- |
| `api/data.mjs` | Data-only clients: generated-data URLs, manifest/cache loading, semantic label/declaration resolution, source-metadata resolution, status readers, and preview-key helpers. |
| `api/preview.mjs` | Render-capable clients: data helpers, semantic label/declaration resolution, preview resolution, fragment insertion, canonical node rendering, label-based `renderNode`, and hydration. |
| `api/graph.mjs` | Graph clients: finalized graph loading, embedded graph-block data access, manifest-data graph rendering, and graph-block rendering with an explicit preview renderer. |

Only the files listed in this table are public generated-site browser API
entrypoints. Other generated JavaScript files under `-verso-data/`, including
the `blueprint-*-core.mjs`, `blueprint-api-common.mjs`, and
`Commands/*.mjs` support chunks, are implementation modules owned by the
generated page runtime or by those public entrypoints.

The exact JavaScript signatures, typedefs, and module-level examples are
generated from JSDoc and published on GitHub Pages at
[leanprover.github.io/verso-blueprint/js-api/](https://leanprover.github.io/verso-blueprint/js-api/).
CI also uploads the same generated HTML as an artifact named `js-api-docs` for
PR-local inspection.
Locally, run `npm run docs` and open `_out/jsdoc-api/index.html`.

ESM clients can use the same semantic resolvers after importing the generated
preview module:

```javascript
import { resolveDeclaration, resolveLabel } from "./api/preview.mjs";

const label = await resolveLabel("addition_right_identity", { facet: "statement" });
const declaration = await resolveDeclaration("Nat.add");

if (label.ok && label.sourceLocation.ok) {
  console.log(label.href, label.sourceLocation.location.path);
}
if (declaration.ok && declaration.sourceLocation.ok) {
  console.log(declaration.href, declaration.sourceLocation.location.path);
}
```

Data-only clients can import the same resolvers from `api/data.mjs` when they
do not need DOM rendering or hydration:

```javascript
import { resolveLabel } from "./api/data.mjs";

const result = await resolveLabel("addition_right_identity");
if (result.ok) {
  console.log(result.key, result.sourceLocation);
}
```

## Browser Runtime API

Browser-side custom interfaces should start from `createPreview()` in
`api/preview.mjs`. It returns the render API object that loads the manifest and
rendered-fragment cache from the page's `-verso-data/` directory, keeps load
status for diagnostics, and hydrates inserted fragments. The renderer is scoped
to the importing module; clients do not need page-global render hooks.

Use `renderPreviewInto` when the client just needs to place a preview body
fragment into the page:

```javascript
import { createPreview } from "../-verso-data/api/preview.mjs";

const api = createPreview();
const key = api.previewKey("addition_right_identity", "statement");
const target = document.querySelector("#audit-preview");
if (target) {
  const result = await api.renderPreviewInto(target, key);
  if (result.ok) console.log(result.manifestEntry.title);
}
```

`createPreview(options)` also accepts data-loading and hydration defaults for
custom clients:

- `dataBaseUrl`: a generated `-verso-data/` URL or API-module URL used to
  resolve `blueprint-manifest.json`, `blueprint-html-cache.json`, and API
  module URLs. The public ESM module supplies its own `import.meta.url` by
  default.
- `fetchJson`: an optional JSON loader `(url, options) => data`. Use this for
  standalone clients, tests, Node-like environments, authenticated requests, or
  clients that already own a cache. If omitted, VBP uses the ambient `fetch`.
- `fetchText`: an optional text loader `(url, options) => html` used by
  canonical-node rendering when it needs to load the generated source page.
- `loadDocument`: an optional canonical-page loader
  `({ url, sourceUrl, options }) => Document | string`. It overrides
  `fetchText`; string results are parsed with `DOMParser`.
- `canonicalBaseUrl`: an optional base URL for resolving manifest `href`
  values when the client is not running on a generated Blueprint page.
- `hydrators`: a function, array, `Map`, or plain object of named functions.
  Each hydrator receives `(root, context)` after VBP inserts a fragment.
  Hydrators may run more than once and on later lazy insertions such as relation
  rows, so they should scope work to `root` and bind idempotently.
- `inheritPageHydrators`: defaults to `true`. Set it to `false` for standalone
  clients that should not reuse generated-page feature hydrators.
- `templateBinder`: an optional function for clients that need to bind preview
  descriptors through their own component lifecycle.

Render-call options accept the same `fetchJson`, `fetchText`, `loadDocument`,
`canonicalBaseUrl`, `hydrators`, `inheritPageHydrators`, and `templateBinder`
keys, plus `hydrate: false` and `renderMath: false`. Per-call options override
factory defaults for that render.

```javascript
import { createPreview } from "../-verso-data/api/preview.mjs";

const api = createPreview({
  fetchJson: async (url) => {
    return readFromClientCacheOrFetch(url);
  },
  inheritPageHydrators: false,
  hydrators: {
    audit(root) {
      root.dataset.auditHydrated = "true";
    }
  }
});

await api.renderPreviewInto(target, key, {
  hydrators(root, context) {
    console.log("hydrated by", context.source);
  }
});
```

Use `renderCanonicalPreviewInto` when the client wants the same Blueprint node
wrapper that appears on the generated page. This resolves the semantic manifest
entry, follows its generated-page link, extracts the canonical node by id, and
hydrates the inserted copy:

```javascript
import { createPreview } from "../-verso-data/api/preview.mjs";

const api = createPreview();
const key = api.previewKey("addition_right_identity", "statement");
const target = document.querySelector("#audit-preview");
if (target) {
  const result = await api.renderCanonicalPreviewInto(target, key);
  if (result.ok) console.log(result.canonicalSourceHref);
}
```

Use `resolvePreview` when the client needs semantic data before deciding how to
display the preview:

```javascript
import { createPreview } from "../-verso-data/api/preview.mjs";

const api = createPreview();
const key = api.previewKey("addition_right_identity", "statement");
const result = await api.resolvePreview(key);
if (result.ok) {
  const row = document.createElement("section");
  row.className = "audit-preview-row";
  row.dataset.previewKey = result.key;
  const heading = document.createElement("h3");
  heading.textContent = result.manifestEntry.title;
  const body = document.createElement("div");
  body.className = "audit-preview-body";
  row.appendChild(heading);
  row.appendChild(body);
  const inserted = await api.renderPreviewInto(body, result.key);
  if (inserted.ok) document.querySelector("#audit-previews").appendChild(row);
}
```

Use `resolveLabel` to start from a Blueprint label. With an explicit facet it
looks up that block entry. With no facet it uses the generated default preview
when available and falls back to block metadata when there is no renderable
preview. The result includes the generated-page `href` and the manifest
`sourceLocation`.

```javascript
import { createPreview } from "../-verso-data/api/preview.mjs";

const api = createPreview();
const result = await api.resolveLabel("addition_right_identity", { facet: "statement" });
if (result.ok) {
  console.log(result.href);
  if (result.sourceLocation.ok) {
    console.log(result.sourceLocation.location.path);
  } else {
    console.warn(result.sourceLocation.error);
  }
}
```

Use `resolveDeclaration` when the client starts from a Lean declaration name and
needs a declaration-keyed preview entry. It resolves external/declaration-keyed
manifest entries and returns both the generated Blueprint occurrence `href` and
the manifest `sourceLocation` result. Inline-code previews are keyed by the
source code-block identity; clients that start from an inline block should read
that block entry's `leanCodePreviewKeys` or call `resolvePreview` with the
explicit preview key. The `href` points to the generated Blueprint preview
occurrence; the `sourceLocation` points to the Lean source definition:

```javascript
import { createPreview } from "../-verso-data/api/preview.mjs";

const api = createPreview();
const result = await api.resolveDeclaration("Nat.add");
if (result.ok) {
  console.log(result.href);
  if (result.sourceLocation.ok) {
    console.log(result.sourceLocation.location.path);
  } else {
    console.warn(result.sourceLocation.error);
  }
}
```

Use `renderNode` when the client starts from a Blueprint label and wants a
generated Blueprint node. Omit the facet to use the site's prepared default
preview. Specify `facet: "statement"` or `facet: "proof"` to request that
native facet directly. VBP inserts the generated shell for native content or
prepared external markup. Call-scoped external-markup renderers receive the
node's content slot as their target.

The ownership boundary is strict:

- `renderNode` owns the outer Blueprint node shell.
- The supplied external-markup renderer owns only the body target passed as its
  second argument, which is the generated node's `.bp_content` slot.
- The renderer should replace or append children inside that body target; it
  should not replace the surrounding node, heading, relation chips, metadata
  panel, anchors, or hydrated preview controls.
- If external markup exists but VBP cannot find a generated node shell for the
  label, `renderNode` reports `external-markup-node-shell-missing` rather than
  inventing a different wrapper.

```javascript
import { createPreview } from "../-verso-data/api/preview.mjs";

const api = createPreview();
const target = document.querySelector("#comparison-preview");
if (target) {
  const result = await api.renderNode(target, {
    label: "Chapter2:Problem2.11.6",
    facet: "statement",
    externalMarkup: {
      prefer: [
        { language: "markdown", slot: "original", render: renderMarkdown },
        { language: "tex", slot: "original", render: renderTexSource },
        { display: "source" }
      ]
    }
  });

  if (!result.ok) {
    console.warn(result.reason);
  }
}

async function renderMarkdown(markup, target) {
  const node = await markdownToDom(markup.raw);
  target.replaceChildren(node);
}

async function renderTexSource(markup, target) {
  const pre = document.createElement("pre");
  pre.textContent = markup.raw;
  target.replaceChildren(pre);
}
```

External-markup selection runs in Lean through the generated site's lazily
loaded VIR program. Native previews do not initialize it. Serve all generated
assets; a loading or execution failure returns
`reason: "external-markup-selection-failed"`, with diagnostics unless disabled.
There is no JavaScript selection fallback. See [VIR support](./VIR.md).

The renderer receives
`{ raw, language, slot, location, node, manifestEntry, label, facet, nativePreview, externalMarkup }`
plus the node-body target element as its second argument. `node` and
`manifestEntry` are the manifest entry that owns the external markup; `location`
is the optional project-relative source range recorded by the `tex` or `md`
block. If the manifest has external markup but no generated Blueprint node shell
for the label, `renderNode` returns a typed diagnostic instead of inventing a
different wrapper shape.

A complete standalone version of this pattern is available in
[`standalone-render-node-markdown.js`](../tests/test_blueprints/preview_runtime_showcase/PreviewRuntimeShowcase/Chapters/standalone-render-node-markdown.js).
It does not use the showcase card UI: it binds one target element, calls
`renderNode`, and renders Markdown into the body slot supplied by VBP.

Graph rendering lives in `api/graph.mjs`, not on the public preview API. Pass an
explicit preview renderer when the graph block needs preview panels or
hydration. This keeps the dependency visible at the render site while still
using the same graph runtime as generated graph pages:

```javascript
import { createPreview } from "../-verso-data/api/preview.mjs";
import { loadGraphs, renderGraphData } from "../-verso-data/api/graph.mjs";

const previewUtils = createPreview();
const [graph] = await loadGraphs();
await renderGraphData(document.querySelector(".current-slide"), graph, {
  previewUtils,
  layout: "fill"
});
```

### Runtime Readiness

Regular Manual pages load one module entrypoint:
`-verso-data/blueprint-page-runtime.mjs`. `withBlueprintAssets` injects it with
Manual's `extraHead` as:

```html
<script type="module" src="-verso-data/blueprint-page-runtime.mjs"></script>
```

That module imports `api/preview.mjs`, constructs the page renderer with
`createPreview()`, installs target-detail opening, and starts Blueprint's
inline-preview, relation-panel, graph, and template-preview bindings. Command
renderers still contribute markup, CSS, and documented data attributes, but
they no longer inject preview-runtime startup JavaScript into Manual `extraJs`.
`withBlueprintAssets` also includes the CSS needed for manifest-backed block
shells and source-backed external-markup fragments; feature-specific JavaScript
continues to be registered by the renderers that emit those interactive
features.

Generated slide decks load one slide-specific module entrypoint:
`-verso-data/blueprint-slide-runtime.mjs`. `withBlueprintSlidesAssets` injects
it with Slides `extraHead`. New custom clients should import the ESM modules
directly.

### Public Custom-Client API

External clients should start from the public API below. These entry points are
the current interface for audit tools, dashboards, slide adapters, comparison
views, and browser-only examples. This table is a compact public-surface index
used by the docs tests to keep the documented method set aligned with the
runtime source; the generated JavaScript API reference remains the detailed
signature and type reference.

| Entry point | Use |
| --- | --- |
| `createPreview(options)` | Construct a render API object from the generated ESM runtime modules. This is the preferred entry point for custom browser clients. `options.dataBaseUrl` and `options.fetchJson` configure JSON loading; `options.fetchText`, `options.loadDocument`, and `options.canonicalBaseUrl` configure canonical page loading; `options.hydrators`, `options.inheritPageHydrators`, and `options.templateBinder` configure hydration defaults for this renderer. |
| `api.dataUrl(filename)` / `api.manifestUrl()` / `api.htmlCacheUrl()` | Resolve generated `-verso-data/` URLs relative to the current page. |
| `api.loadManifest(options)` / `api.loadHtmlCache(options)` | Load the generated `Map` values keyed by preview key. `options.fetchJson` can override the renderer's default JSON loader for that call. |
| `api.readManifestStatus()` / `api.readHtmlCacheStatus()` | Inspect diagnostics such as `idle`, `loading`, `ready`, and `error`. |
| `api.loadManifestEntry(key, options)` / `api.loadHtmlCacheEntry(key, options)` | Read one generated entry by key. `options.fetchJson` can override the renderer's default JSON loader for that call. |
| `api.loadManifestNode(label, options)` | Read the node row for a canonical Blueprint node label: its captured `assessment` and `realizations`, listed once per included node. |
| `api.loadGroups(options)` / `api.loadGroup(label, options)` | Read the shared group catalog or one group by its label. Manifest entries join to this catalog through `entry.parent`. |
| `api.loadSourceDocuments(options)` / `api.loadSourceDocument(id, options)` | Read declared source-document metadata from the manifest, either as the full list or by source-document id. |
| `api.dataApiModuleUrl()` | Resolve the generated ESM data API module URL for dynamic imports from custom clients. |
| `api.previewApiModuleUrl()` | Resolve the generated ESM preview/render API module URL for dynamic imports from custom clients. |
| `api.graphApiModuleUrl()` | Resolve the generated ESM graph API module URL for dynamic imports from custom clients. Use this instead of hard-coding a relative `-verso-data/api/graph.mjs` path when code may run from `html-multi/`, `html-single/`, slides, or embedded contexts. |
| `api.previewKey(label, facet)` / `api.statementPreviewKey(label)` | Build normalized preview keys for custom render targets. |
| `api.resolveLabel(label, options)` | Resolve a Blueprint label through the prepared default or an explicit `{ facet }`, returning `{ ok, label, facet, key, reason, manifestEntry, href, sourceLocation }`. |
| `api.resolveDeclaration(declName, options)` | Resolve a declaration-keyed Lean preview entry from a Lean declaration name, returning `{ ok, declaration, key, reason, manifestEntry, href, sourceLocation }`. Inline code previews are keyed by their source code-block identity and should be loaded through the explicit key in `leanCodePreviewKeys`. |
| `api.resolvePreview(key, options)` | Resolve manifest data and a rendered body fragment together, returning `{ ok, key, reason, manifestEntry, htmlCacheEntry, html, diagnosticHtml }`. |
| `api.renderPreviewInto(element, key, options)` | Write the rendered body fragment or diagnostic HTML into `element`, then hydrate nested previews and math. Render options may set `hydrators`, `inheritPageHydrators`, `templateBinder`, `hydrate: false`, or `renderMath: false`. |
| `api.resolveCanonicalPreview(key, options)` | Resolve the same data as `resolvePreview`, then load the generated page named by `manifestEntry.href` and return `canonicalHtml` plus `canonicalSourceHref` for the real Blueprint node wrapper. |
| `api.renderCanonicalPreviewInto(element, key, options)` | Write the canonical Blueprint node wrapper or diagnostic HTML into `element`, then hydrate nested previews and math. It accepts the same hydration options as `renderPreviewInto`. |
| `api.renderNode(element, request, options)` | Render a generated Blueprint node by label using the prepared default or an explicit facet. For external markup it can use a prepared fragment or a call-scoped TeX/Markdown renderer from `request.externalMarkup` or `request.preferredExternalMarkup`. It accepts the same hydration options as `renderPreviewInto`. |
| `api.resolveSourceMetadata(source, options)` | Resolve source provenance for a preview key, manifest entry, or render result. It joins `entry.sources` with declared source documents and returns `{ ok, key, manifestEntry, sources }`. |
| `api.hydrate(element, options)` | Hydrate custom wrappers that inserted cached rendered fragments themselves. It accepts the same hydration options as `renderPreviewInto`. |

## Preview Result Shapes

Preview/render helpers resolve to plain objects with an `ok` boolean and the
normalized preview `key`. Successful render results include semantic manifest
data and the rendered HTML used by the operation. Failed render results include
a `reason` and `diagnosticHtml` suitable for insertion into the page.
`resolveSourceMetadata` is data-only: it returns source metadata and failure
reasons, but no rendered HTML. It also does not load source PDFs, extracted
text, or page images; callers use the returned paths and spans in the source UI
they own. Each span may carry a source-native `anchor` (for example a TeX
`\label`) and a human-readable `citation` (for example `Lemma 2.1(1)`) in
addition to its optional page, text range, and PDF location.

Generated JSON includes every source-provenance field. Fields backed by Lean
`Option` values are encoded as either their documented value or `null`, rather
than being omitted. In particular, clients must handle page-less spans as
`page: null` and use their anchor, text range, or PDF location instead.

| Helper | Success shape | Failure shape |
| --- | --- | --- |
| `resolveLabel(label, options)` | `{ ok: true, label, facet, key, manifestEntry, href, sourceLocation }` | `{ ok: false, label, facet, key, reason, manifestEntry, href, sourceLocation }` |
| `resolveDeclaration(declName)` | `{ ok: true, declaration, key, manifestEntry, href, sourceLocation }` | `{ ok: false, declaration, key, reason, manifestEntry, href, sourceLocation }` |
| `resolvePreview(key)` | `{ ok: true, key, manifestEntry, htmlCacheEntry, html }` | `{ ok: false, key, reason, diagnosticHtml }` |
| `renderPreviewInto(element, key, options)` | The `resolvePreview` success shape after writing `html` into `element` and hydrating it. | The `resolvePreview` failure shape after writing `diagnosticHtml` into `element`. |
| `resolveCanonicalPreview(key)` | `{ ok: true, key, manifestEntry, htmlCacheEntry, html, canonicalHtml, canonicalSourceHref }` | `{ ok: false, key, reason, diagnosticHtml }` |
| `renderCanonicalPreviewInto(element, key, options)` | The `resolveCanonicalPreview` success shape after writing `canonicalHtml` into `element` and hydrating it. | The `resolveCanonicalPreview` failure shape after writing `diagnosticHtml` into `element`. |
| `renderNode(element, request, options)` | Native-preview success shape with `renderMode: "native"` and `canonicalHtml`, or external-markup success shape with `renderMode: "external-markup"`, `externalMarkup`, and `canonicalHtml`. | `{ ok: false, key, reason, manifestEntry?, externalMarkup?, nativePreview?, diagnosticHtml }` after writing diagnostics unless `options.diagnostics === false`. |
| `resolveSourceMetadata(source)` | `{ ok: true, key, manifestEntry, sources }`, where each source has `{ sourceRef, documentId, document, spans }`. | `{ ok: false, key, reason, manifestEntry?, sources: [] }`. |

The most common failure `reason` values are:

- `missing-key`
- `missing-label`
- `label-entry-missing`
- `missing-declaration`
- `declaration-entry-missing`
- `manifest-entry-missing`
- `html-cache-entry-missing`
- `semantic-preview-body-missing`
- `canonical-href-missing`
- `canonical-preview-node-missing`
- `canonical-preview-load-failed`
- `external-markup-entry-missing`
- `external-markup-missing`
- `external-markup-renderer-missing`
- `external-markup-render-failed`
- `external-markup-node-shell-missing`
- `external-markup-node-shell-load-failed`
- `source-missing`

`semantic-preview-body-missing` means the manifest entry exists and the HTML
cache is loaded, but the entry is semantic-only in this artifact set and has no
rendered preview body. This is distinct from `html-cache-entry-missing`, which
signals a preview key that should have a cache fragment but does not.

Treat `html` and `canonicalHtml` as opaque rendered fragments. Use
`manifestEntry` for semantic facts such as labels, titles, dependency metadata,
group data, code associations, and generated links.

Blueprint's bundled graph, summary, relation-panel, inline-preview, and slide
JavaScript receive the same render API from the generated page or slide module
entrypoint. Custom clients should get the same API shape from `createPreview()`
so preview lookup, diagnostics, and hydration stay on one runtime path without
depending on page globals. The runtime keeps
manifest/cache load state private; clients should inspect it through
`readManifestStatus()` and `readHtmlCacheStatus()` rather than reading `window`
globals.

Slide decks keep their slide-specific rehydration bridge under the same
namespace as `window.VersoBlueprint.slides`. That bridge is for the generated
slide asset and does not expose the general render API; custom preview clients
should use the public render API table above unless a slide-specific hook is
explicitly documented there.

For semantic queries, use `resolveLabel`, `resolveDeclaration` for
declaration-keyed previews, or use the manifest entry returned by
`resolvePreview` or `loadManifestEntry`. Do not parse inserted or cached
fragments to rediscover labels, source locations, dependencies, group
membership, Lean-code associations, or status metadata. The cached fragment is
presentation: it may display those facts, but the manifest
is the data contract.

### Component-Framework Pattern

Custom component frameworks should keep the same split. A React, audit, or
dashboard client owns its component tree, selection state, filters, and wrapper
markup, but it should treat Blueprint data as manifest/cache records loaded
through the render API. Components should pass preview keys to
`resolvePreview`, `renderPreviewInto`, `resolveCanonicalPreview`, or
`renderCanonicalPreviewInto`, or pass labels plus call-scoped external-markup
renderers to `renderNode`. They should render user-interface controls around
the returned manifest entry, not scrape generated Blueprint DOM, call private
bundled helpers, or couple component state to the current shape of the generated
preview runtime.

### Private Runtime Chunks

The `preview-runtime*` files under `src/VersoBlueprint/Commands/` are private
source chunks used to build the generated runtime asset and the generated ESM
preview module implementation. They are not client import targets and do not
change the public browser API. Custom clients should continue to use
`api/preview.mjs`; regular generated Manual pages start through
`blueprint-page-runtime.mjs`, which imports the public preview module and the
private feature modules it owns.

Blueprint's browser source files are ESM modules. Browser logic should be
written as ESM source and started through one explicit entrypoint.

The current private source chunks are:

| Chunk | Private responsibility |
| --- | --- |
| `preview-runtime-base.mjs` | Small shared helpers, template collection, HTML escaping, and debug hooks. |
| `preview-runtime-data.mjs` | Manifest/cache loading, status readers, and store lookups. |
| `preview-runtime-render.mjs` | Manifest/cache joins, rendered-fragment insertion, diagnostics, and canonical generated-node fetching. |
| `preview-runtime-source-metadata.mjs` | Source-provenance lookup and source-document joins for structured metadata. |
| `preview-runtime-hydration.mjs` | Math rendering, fragment hydration, and feature hydrator dispatch. |
| `page-ui-vir.mjs` | Mounts Lean `VersoBlueprintVir.PageUi` on first interaction for inline, relation and template previews. Connects the configured data loader and project TeX prelude to the renderer. Static reading and fragment navigation issue no `/vir/` requests. |
| `preview-runtime-snippets.mjs` | Validates declaration locators, shares concurrent chunk loads and retains up to eight decoded chunks per page. |
| `blueprint-vir-client.mjs` | Loads the shared VIR program and disposes mounted controllers and React roots before disposing the program. |
| `blueprint-react-host.mjs` | Supplies React bindings and the KaTeX component on demand for VersoCast declaration popups. |
| `preview-runtime-api.mjs` | Public render API assembly and `createPreviewRuntimeApi`. |

Bundled pages and generated ESM modules share the following implementation files.

| Chunk | Private responsibility |
| --- | --- |
| `blueprint-graph-core.mjs` | Graph JSON discovery, graph manifest loading, and current-schema/top-level/render-variant validation shared by the page runtime, slide runtime, and `api/graph.mjs`; Lean remains the owner of semantic topology finalization. |
| `blueprint-preview-core.mjs` | Generated-data URL helpers and preview-key construction shared by the page runtime, slide runtime, `api/data.mjs`, and `api/preview.mjs`. |
| `blueprint-api-common.mjs` | Common generated-ESM wrapper mechanics shared by `api/data.mjs` and `api/preview.mjs`, including default data-base options, URL/key forwarding, default API handles, fallback statuses, and method dispatch. |

The graph command also has private `graph-runtime-core.mjs` and `graph.mjs`
chunks. The core chunk owns graph option normalization, canvas sizing, graph
block state, script loading, and graph-specific panel positioning. `graph.mjs`
owns graph rendering orchestration, variant selection, and graph UI event
binding. Regular generated pages import them through `blueprint-page-runtime.mjs`;
custom clients should use `api/graph.mjs` or the render API instead.

## Bundled Helper Boundary

Bundled-feature helper APIs are intentionally narrower than the public API.
They are present on the renderer returned by `createPreview()` so Blueprint's
own feature scripts can share runtime mechanics without duplicating them. A
helper is not a custom-client interface unless it is promoted into the public
table above.

The intended path for Blueprint-owned panels is `createPreviewSurface`; it owns
content updates plus trigger, dismissal, and reposition lifetimes. Lower-level
helpers remain exported only where bundled graph popovers, positioning
callbacks, or generated preview code still need them directly.

| Helper family | Helpers | Bundled consumers |
| --- | --- | --- |
| Template lifecycle | `collectPreviewTemplates` | Template-only code-summary previews; summary preview descriptors switch to manifest/cache lookup when `allow-html-cache` is enabled |
| Surface, shell, and content | `createPreviewSurface`, `createPreviewPanel`, `resolvePreviewHtml`, `previewMessageHtml`, `escapeHtml` | Graph preview panels, inline preview panels, relation panels, and runtime diagnostics |
| Behavior, positioning, and dismissal | `bindAnchoredPopover`, `placeAnchoredPanel`, `hidePreviewSurfaces` | Graph popovers, slide-change cleanup, and placing anchored panels inside the viewport or a boundary element |
| Hydration and debug hooks | `registerPreviewHydrator`, `previewDebug`, `previewDebugLabel` | Bundled previews that need feature-specific post-render binding or local runtime diagnostics |

`hidePreviewSurfaces(root)` closes every preview panel under `root`. A panel
with a surface from `createPreviewSurface` closes through that surface's
`onClose`, so its owner's cleanup runs too, even for a panel that is still
waiting for its content.

Template-preview roots emitted by Lean carry `data-bp-template-preview-*`
descriptor attributes. The shared runtime binds those descriptors on page load
and after preview-fragment hydration, so summary and code-summary previews do
not need feature-specific startup scripts.

`createPreviewSurface` is the higher-level bundled helper for Blueprint-owned
preview panels, implemented in `VersoBlueprintVir.PageUi.Surface` and
`VersoBlueprintVir.PageUi.Placement` via `page-ui-vir.mjs`. It groups a panel's
slots, current behavior, content/header updates, close-button wiring, trigger
binding, dismissal binding, reposition binding, pointer checks, and keep-open
checks into one controller object.
`resolvePreviewHtml` (in `preview-runtime-render.mjs`) provides the narrower
shared lookup path for bundled feature scripts that already own their panel
rendering but still want key-based manifest/cache resolution and generated
diagnostics on lookup failure. Bundled feature scripts should prefer
`surface.bindTriggers`, `surface.bindDismissal`, `surface.bindRepositioner`,
`surface.position`, `surface.pointerWithin`, `surface.shouldKeepOpen`, and
`resolvePreviewHtml` over direct lifecycle and cache-resolution helpers.
External clients should stay on the public custom-client API above.

Inline-preview nesting is configured by private host policies in
`VersoBlueprintVir/PageUi/InlinePreview.lean`. Today those policies recognize relation panels, graph
preview panels, and graph group-hover panels, then choose anchored hover
behavior for nested previews inside those hosts. New bundled panel types should
add an explicit host policy instead of adding more ad hoc ancestor checks.

For new custom interfaces, prefer the highest-level entry point that fits the
job; see [Choosing an API](#choosing-an-api).

Future public browser APIs should be added to the public custom-client table
when they are intended for external clients such as audits, dashboards, slide
adapters, or comparison views. Bundled helpers can still exist for Blueprint's
own JavaScript, but they should stay outside the public table until their
argument shape is suitable for those clients.

## Standalone Example

For a browser-only client, there are two good starting points:

- copy one of the small inline examples above when you only need a single
  preview or graph record
- inspect the in-repo showcase when you want a full page with status text,
  diagnostics, module imports, rendered Blueprint nodes, and graph access

The in-repo `preview_runtime_showcase` test blueprint includes the same pattern
as a standalone browser client on its `Custom Render Client` page. It also
includes a graph-data card that imports `loadGraphs()` from `api/graph.mjs` to
read `blueprint-manifest.json.graphs` without embedding a rendered graph, a
`type="module"` example that imports `renderPreviewInto` from
`-verso-data/api/preview.mjs`, `renderNode` cards for native label rendering and
a metadata-bearing external-markup node with a call-scoped body renderer and
generated source refs, and a graph module example that imports `loadGraphs`
from `-verso-data/api/graph.mjs`.

The client asset lives in
[`custom-render-client.js`](../tests/test_blueprints/preview_runtime_showcase/PreviewRuntimeShowcase/Chapters/custom-render-client.js),
with the page shell in
[`CustomRenderClient.lean`](../tests/test_blueprints/preview_runtime_showcase/PreviewRuntimeShowcase/Chapters/CustomRenderClient.lean).
After generating the test blueprint, inspect
`_out/test-blueprints/preview_runtime_showcase/html-multi/Custom-Render-Client/`
or, from a linked worktree,
`_out/<worktree>/test-blueprints/preview_runtime_showcase/html-multi/Custom-Render-Client/`.
That fixture is exercised by the browser regression tests, so it is a better
starting point than copying code from a test body.


## Lean completeness evidence

`Informal.Data.analyzeDeclaration name` analyzes the current checked Lean
environment. Its `ProvedStatus` is `proved`, `missing`, `axiomLike`, or
`incomplete { knownSorry, unverified }`. `isProved` is true only after independently
inspecting a closed transitive declaration graph with no reachable `sorryAx`
and no coverage gap. Negative cached axiom footprints and zero source-reference
counts never establish completion. See the [semantics matrix](MANUAL.md#dependency-graph)
and `ProvedStatus.ofInspection_not_reachable` for the precise trusted boundary.

`analyzeDeclarations names` certifies related roots together when their whole
checked union is clean; blocked batches retain individual evidence and policy.
This shares no negative cache across environments. External directive snapshots
use this batch entrypoint. When import visibility shows a body-hidden theorem or
definition as an axiom, snapshots record its original kind.

`Informal.Realizations.Capture.capture` collects ordinary accepted source registrations,
checks their native declarations, admits the full candidate, and binds fresh
observations to that same snapshot. It returns an admitted registry, selected
uses and diagnostics; structural/import conflicts reject the whole capture.
`Snapshot.assessmentFor` projects the existing evaluator for public consumers.
Source/provider errors in `Snapshot.sourceDiagnostics` retain typed node or
document associations; their human-readable subjects can name a transitive
dependency. `Snapshot.diagnostics` is the aggregate view, including unused
authored-document errors. Node assessments select errors by the originating
node or complete document identity (system, project and path), never by
matching diagnostic text. These diagnostics do not change completion policy.
For bounded performance diagnosis, `set_option trace.blueprint.capture.semantic true`
reports each semantic request's roots, content scope, elapsed time, raw heartbeat delta and
committed cache sizes, with progress after the first and every 1,024 collected
declarations. Progress counts are temporary work, not published evidence.
Raw heartbeats use Lean's internal units (1,000 per user-facing heartbeat).
This trace is independently opt-in; `trace.blueprint.capture` alone does not
enable it. Tracing changes neither the budget nor rollback behavior.
Observation converts ordinary exceptions to `capture-failed` diagnostics;
Lean resource exceptions (including heartbeat exhaustion) and interrupts escape
without returning partial observations. Its scope restores the environment,
metavariables and info state on every exit, retaining traces for diagnosis.
Providers share the caller's budget; observation does not reset it per request.
The standard `BlueprintDocument` capture reuses this assessment for graph,
summary, headings and manifest queries. Declaration-panel counts describe
the available native declaration snapshots.

The native assessment records the worst ordinary realization standing for
each role. `null` indicates an absent role, `complete` indicates a closed
contract, and `waiting` indicates locally complete checks with open
prerequisites. A node can have a complete proof and an unfinished
implementation. An authored expectation on the selected proof realization
contributes to that proof's standing. Correspondence reviews and declaration
checks keep their detailed labeled results in `manifest.nodes[].realizations`
and `manifest.frontier`. Source-only producer previews are uncaptured.

Each manifest node row carries `realizations`, a display projection built by
`Informal.RealizationDisplay.Index` directly from the admitted registry. It
lists realizations and links with their exact keys, readable slugs, and
`standing`. The registry's standing values, in order, are `missing`, `stub`,
`unfinished`, `unassessed`, `review-out-of-date`, `awaiting-review`, `waiting`,
`linked`, and `complete`. A link also carries `coverageResult` and
`correspondenceResult` as independent statuses, with `null` for an inapplicable
projection. Claims have their own standing. External document rows can carry
captured text for content without a native preview.

`realizations.prerequisites` holds the requirements elsewhere that the node's open
requirements wait on, directly or through others, so every chain can be followed
from the node row alone. Each requirement carries its `ref` (the node, subject
and name to look it up by), its `status` with prerequisites and `localStatus` on
its own evidence, `reviewOutOfDate` for a stale selected review, its `reasons`
with stable diagnostic codes, the `waitsOn` references it is blocked by,
`inCycle`, and its `evidence`: what was recorded for
it, each with its `kind` (`check`, `proof` or `review`), `outcome`, and whether it
is `current` for the requirement's content and contract, with the registry's
`mismatch` code when it is not. A review names its `reviewer`, carries the
reviewer's `note`, and marks the `selected` one; a native check or proof lists the
`assumptions` (axioms) the checked declaration relies on, as Lean reports them,
without judging them.

`lake exe vbp query realizations <label>` returns the node's whole `realizations`
record. Both queries report `asOf`: `captured-build` when the row has a captured
assessment, else `uncaptured`.

### Why not complete?

`lake exe vbp query why-not-complete <label>` answers why each of a node's
realizations and links is not complete, computed by
`Informal.RealizationDisplay.Node.explanations` from the node row. Pages use the
same function. Each explanation has the subject (`kind`, `name`), its
`standing`, its own `reasons`, the requirements still open in
`blocking`, and in `causes` the requirements where the chains of what they wait
on end: requirements whose own evidence fails or that sit in a cycle, possibly
on other nodes. `start` is the reference to act on first: an open requirement
whose own evidence fails, else the first cause, else the first open
requirement. `note` is `no-requirements` when nothing checks the subject, or
`unchecked-content` when some selected content has no check. Reasons a checker
reports inside its explanation (dependencies it could not select, a Lean verdict)
are read back into separate reasons, with the `node` they concern. This reading
is temporary: once checkers record these details as data, the reasons come from
that data instead.

`realizations.views` lists ways to read the node, Lean first. Informal text is a
view when a link touches it, and a node with only Lean code and unlinked prose
has no view switch. A view gives the slugs of its realizations, the minimum of
their standings in registry order, and the role of that realization when they
disagree. A realization with `linked` standing lists its witnessing links in
`checkedThrough`. Each witness has complete correspondence and an independently
complete semantic peer on the opposite side at the same node. Target coverage
can still be open. Linked views list those witnesses in `through`.

Use `status.isProved` or completion predicates for decisions; use `hasKnownSorry`
and `hasUnverifiedCoverage` to distinguish observed holes from uncertainty.
`status.reportJson` exposes `verdict`, `complete`, `knownSorry`, and `unverified`.
Blocked queries may stop at the first checked witness on an axis; evidence
arrays are not exhaustive. Clean results still require closed full inspection.
Verdicts are `complete`, `incomplete` (known hole), `unverified` (no known hole,
coverage incomplete), `missing`, and `axiom-like`. Incomplete results can contain
both known holes and verification gaps. Each gap includes its `location`,
`declaration`, and `reason`. Direct/inherited/unknown origins and optional source
counts stay in the known-sorry evidence.

`lake exe vbp query status <label>` returns `validation` separately from
`sourceDeclarationSnapshots`. `validation.captured` distinguishes a captured
assessment from unavailable validation. The captured response includes
`standing.statement`, `standing.implementation`, `standing.proof`, `axiomLike`,
`state`, the graph status fields, `actionableStage`, `proseCorrespondence`,
`sourceDiagnostics`, and `externalDeclarationChecks` (each captured external
check alongside its facet and canonical name).
Use `lake exe vbp query realizations <label>` and `why-not-complete <label>` for
realization/link requirement results, and `lake exe vbp query diagnostics` for
site-wide failed selections and source diagnostics. It replaces the former aggregate `verdict`, `complete`,
`statementComplete`, `proofComplete` and `declarations` fields.
`asOf: "captured-build"` means the answer describes the last generation;
`"uncaptured"` means no assessment was supplied. Query does not recheck sources.
Rebuild current sources before treating a persisted capture as current.
`vbp check` validates artifact consistency, not freshness or a hole-free proof.
Browser clients should consume the graph's exported `actionableStage` rather
than reconstructing readiness from status colors.

Generated data clients can use `resolveLabel(label, { facet: "statement" })`
and `resolveLabel(label, { facet: "proof" })` from `api/data.mjs`, or `loadManifest`,
to read each entry's `codeData`. `resolveLabel` matches either canonical `label`
or `authoredLabel`, and `{ facet: "statement" }` falls back to a statement-facet
`externalMarkup` entry when no block statement entry exists. An ordinary external directive has `provedStatus: null` in
`externalDecls` while awaiting capture. The registration inventory persists across
imports. `externalChecks` contains pairs of canonical names and statuses from
the current capture. A null result in one of these pairs means the declaration
could not be checked. Eager producers can supply a registration-time status.
Inline facts and `externalDecls` entries carry each declaration's kind as readers name it
(`"definition"`, `"theorem"`, `"structure"`, `"class"`, `"instance"`, `"inductive"`,
`"constructor"`, `"recursor"`, `"axiom"`, `"opaque"` or `"quotient"`; Lean's kernel
alone would call a structure inductive and an instance a definition) in
`literateDeclarations.definedDefs` and
`definedTheorems`. `definedTheorems` holds the theorems; `definedDefs` holds every
other declaration. Missing external
references (`present: false`) are visible in this display inventory. The captured
assessment is completion authority. A declaration-keyed preview or
a missing facet is not an aggregate completeness certificate. `readManifestStatus`
and `readHtmlCacheStatus` report loading state, not Lean proof status.

Source counts are obtained only after semantic analysis using
`withDirectRefCounts`; the obsolete count-only status constructors were removed.

The status payload migrated from `containsSorry: [...]` to
`incomplete: { knownSorry: [...], unverified: [...] }`; defaults are conservative.
Regenerate persisted artifacts and handle both evidence arrays. The generated
manifest schema validates the nested axes, origins, and verification reasons.
