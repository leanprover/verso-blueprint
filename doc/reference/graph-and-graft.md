# Graph Data and Lean Graft APIs

Back to [Lean APIs and Runtime Internals](../API.md) · [Documentation Index](../README.md).

## Graph Data APIs

Lean callers can build the semantic graph object from elaboration state with
`Informal.Graph.buildModel`. Before Verso traversal finishes, the value is a
`GraphModel`: it may not yet include rendered hrefs or display titles and it
contains no derived edge, child, or DOT-variant caches:

```lean
import VersoBlueprint.Graph

def semanticGraph (snapshot : Informal.Realizations.Assessment.Snapshot) :
    Informal.Graph.GraphModel :=
  let roots := snapshot.registry.nodes.map (·.label)
  Informal.Graph.buildModel snapshot roots
```

For dependency queries alone, use `snapshot.defaultGraphUses label axis`
on a live assessment. It selects the authored target, omits hidden and
self references and gives manual uses precedence on that axis. The proof
axis includes implementations. Exact roles and selectors remain available
for assessment and navigation.

For a generated site, `File.mapNodeDependencies` reads the default-visible
uses once and visits nodes in catalog order. The second result lists
missing labels in first-use order. A captured target outside the published
pages remains a reference and contributes no missing label. This example
also works on sites without a graph block.

```lean
import VersoBlueprint.PreviewManifest

open Lean Informal

def targetsBySource (file : PreviewManifest.File) :
    Array (Name × Array Name) × Array Name :=
  file.mapNodeDependencies fun row _ deps =>
    (row.label, deps.map (·.1))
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

During site generation, the preview artifact index supplies each label's
default key, and generation fails if that key does not resolve.
`GraphApi.finishData` applies the lookup before `GraphModel.finish` builds
edges, children and DOT variants, so a finished graph never needs its keys
filtered.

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

Graph traversal caches store the label selection and `GraphOptions`.
`CachedGraphData.selection` is resolved against the shared captured project
graph by `GraphApi.resolveModel`. No occurrence copies topology or caches derived
edges, group children, or render variants.
`cachedEntries` preserves malformed traversal-cache records as `DecodeError`
values and successful records as canonical-name/data pairs, so callers can
report corruption instead of silently omitting graphs. Site generation
reports those errors and continues with valid graph entries.

Each rendered graph block embeds its own `GraphData` in a
`script.bp-graph-data` element. During generation, `PreviewManifest.Files.graphs`
holds the prepared records. The manifest contains the project catalog and
frontier, independent of graph block count or selection. Each embedded record
contains `schemaVersion`, `nodes`, `edges`, `groups`, and `variants`, with
status enums, dependency axes, preview keys, hrefs when traversal resolved
them, and visual metadata for renderers that want Blueprint's default styling.
Graph schema version 13 exports the full legend and, when applicable, the group
legend in `legends`, and includes `cluster` and `transitiveReduction` initial
toggle options on each render variant (each variant's `dot` carries all clusters
and edges, marking transitively redundant edges with
`class="bp_graph_edge_transitive"`). A client-created graph uses the same legend as the site.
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
projects and off-site nodes. Graph construction derives statuses from the assessment and
frontier actions. An uncaptured node has unassessed statuses and no stage. The node catalog comes from the site's
rendered occurrences alone; a rendered node without a preview body, such as a
blank body, gets a bodyless row. Graph blocks add no catalog rows. Captured use rows, requirements,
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
selects each graph node's preferred `previewKey`. Preview generation replaces
it with the node's resolved default preview, or `null` when the node has none
by design. When a
statement preview is unavailable but a proof preview exists, graph and relation
UI can point at the proof preview. Bodyless source-backed nodes can point at
their `externalMarkup:<label>` preview only when that key resolves. When a
retained node has no preview, the embedded graph's `previewKey` is `null` and
its bundled variants omit the node from `previewKeyByNodeId`.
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
point where topology is finalized. The page embeds this projection once per
rendered block.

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
    (dataDir : System.FilePath)
    (label : String) : IO Verso.Output.Html := do
  let node :=
    ({ label := label, compact := true, showHeader := false } :
      Informal.Graft.BlueprintNodeConfig).toNode
  let ctx ← Informal.Graft.RenderContext.ofDataDirectory dataDir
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

Use `PreviewManifest.File.findEntry?` and `RenderContext.bodyHtml?` when you
need direct lookup. `PreviewManifest.HtmlCache.File.findHtml?` finds only
rendered fragments. Use the context for typed prose and code. For
client-facing node lists, use `PreviewManifest.File.nodes` or `vbp query labels`.
`nodeEntries` and `findPrimaryQueryableEntry?` select existing display resources.
A bodyless occurrence has a node row even when it supplies no preview resource.
For code-only blocks, `RenderContext.bodyHtml?` returns `none`. Use
`PreviewArtifactIndex.resolves` for availability. Full grafts and Slides require
every panel in the group. Compact nodes omit the panels.

A declaration can have different statuses or source links in two blocks.
Each occurrence carries a compact `DeclHeaderBadge` value. The shared Lean
renderer derives its mark, classes and title from this value. Use
`RenderContext.codeHtmlEntries` to render the selected facet with the
appropriate badge, link and adopted docstring policy. It returns an
`IO (Except String (Array (String × String)))`. A successful result pairs
each panel key with its HTML in first-occurrence order. The render pass owns
the hover table. Slides continues this table when rendering the deck.

Generation, grafts and VIR share `PreviewManifest.collectCodePanels`. A full
code-only group requires every member. A missing or unusable member returns
an error identifying the problem, so a graft cannot silently display part of
the group. Panels attached to prose are supplemental and may be omitted.
Compact grafts skip panel collection entirely.
For custom HTML output, use a fresh context per document. After rendering
all its panels, read the state from `ctx.hovers?` and include
`state.dedup.docJson` in the document's hover data.

`PreviewManifest.Files.writeTo` writes generated data into a data directory,
with the chunk stores its locators name.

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
