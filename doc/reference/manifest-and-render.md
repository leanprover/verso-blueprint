# Generated Data Files, Manifest, and Rendering API

Back to [Lean APIs and Runtime Internals](../API.md) · [Documentation Index](../README.md).

## Generated Data Files

The generator writes private data under `-verso-data/`.

- `blueprint-manifest.json` contains semantic entries keyed by preview key,
  generated-page hrefs, labels, dependency data, Lean-code
  associations, a shared group catalog, ownership, tags, priority, effort,
  status metadata, display metadata, and the folding policy needed by reusable
  block renderers.
- `bodies/` holds typed prose and highlighted Lean in separate chunks.
  A prose entry uses `typedBody`. An inline code row carries its own locator.
- `documents/` holds the text of selected realization documents, located by
  the manifest's `realizationDocuments`.
- `blueprint-html-cache.json` contains rendered body fragments keyed by
  preview keys for entries that have generated preview bodies and no typed
  body. Some semantic entries, such as source-backed external markup generated
  with `--external-markup-render none`, intentionally have no cache fragment.
  The cache is presentation data; do not parse it to rediscover graph topology,
  labels, statuses, or dependency relationships.

The cache also carries the Verso hover payloads referenced by those
rendered fragments; generated Blueprint pages merge them into
`-verso-docs.json`, and Slides preloads them when rendering a deck.

Internal schema markers help the Lean readers reject stale files. Regenerate
a mismatched site instead of adapting its files in place.

In practice:

- use the manifest when you need to count nodes, inspect statuses, follow
  dependencies, or build a graph view
- use `entry.href` to jump to a generated Blueprint occurrence, and read
  `entry.sourceLocation` when a client needs the source file/range that
  produced the manifest entry; source location is an explicit result object
  with `{ ok, location, error }`, not an optional field
- use `Graft.RenderContext.bodyHtml?` when you already know a preview entry and
  want its rendered statement or proof body, and `RenderContext.codeHtmlEntries`
  for its [ordered panels](graph-and-graft.md) or an incomplete-group error
- keep the manifest and cache from the same generated site; keys are shared,
  but the rendered HTML is not a portable semantic source

Generator-side data flow is capture, traversal, then rendering and private site data.
After importing `<Lib>.Blueprint` (default) or `<Lib>.Site` (custom) in a
non-module environment, `#blueprint_build` collects the project's
`Informal.RenderModel` and Lake's source selection in an
`Informal.BlueprintCapture`. It then invokes
the `Informal.SiteBuild` function (`BlueprintCapture → List String → IO UInt32`)
outside term elaboration.
`Informal.buildSite` (and the internal `PreviewManifest.blueprintMain` helper)
take that `capture : Informal.BlueprintCapture` directly as their first
argument. Compiled chapter blocks contain `BlockOccurrence` values with a label,
statement/proof facet, source location, presentation settings and an optional
reference to the directive's authored prose. Inline references contain only
their label. The generator resolves node metadata without rewriting the document.

The model initializes `TraversalIndex.Nodes` with `RenderNode` records before
Verso traversal starts. Traversal completes those same records with canonical
occurrences and anchors. Page rendering and manifest construction resolve their
metadata from this registry. `BlockData` is a temporary resolved view, not a
second serialized node store. `BlockMetadata` supplies the common fields used by
both rendering nodes and manifest entries, including ownership and PR links.

Standard projects expose `<Lib>/Blueprint.lean` with no `Site.lean` needed.
Projects with custom options or hooks add an optional `<Lib>/Site.lean`
importing `VersoBlueprint.Site` and exporting a `SiteBuild` function:

```lean
import VersoBlueprint.Site
import MyProject.Blueprint

def MyProject.site : Informal.SiteBuild := fun capture args =>
  Informal.buildSite capture (%doc MyProject.Blueprint) args
```

Pass the capture through unchanged, or use `{ capture with model := updatedModel }`
when transforming the model. Prose previews need the same source selection after
traversal that capture used for declarations. Outside a project build,
`Informal.BlueprintCapture.standalone model` explicitly requests standalone
lookup. Ambiguous source locations can be unavailable in this mode.

Direct Verso callers use `capture.model.withExtensions impls` for traversal,
then use the resulting state in memory for HTML, TeX or previews.
Pass `capture.lakeSources?` as the first argument of `buildPreviewDataFiles`
when preparing previews directly. Call `RenderModel.install` if you own
traversal initialization.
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
after export and leaves the manifest schema unchanged. Verbose mode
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

### Graph and summary selection

Summaries cover the captured project environment. Graphs select nodes with
rendered targets or preview candidates. Preview titles use document numbers
only for traversed nodes; source-only entries retain their labels.
`Nodes.allEntries` includes every
captured node, while `Nodes.entries` includes only traversed occurrences for
numbering and relation indexes. In a multi-site package, `lake exe vbp build
--site <Lib>` selects the custom `<Lib>.Site` or the default `<Lib>.Blueprint`.
Use `--site <Module>:<decl>` to name a specific custom entry point.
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

Every graph block shows the one captured project graph. `GraphBlockData.selection`
chooses which project nodes an occurrence shows: `none` shows the whole project,
`some labels` shows the subgraph induced on `labels` (`GraphModel.induce`), and
`some #[]` shows an empty graph. A block chooses nodes and rendering options;
it cannot introduce nodes, change dependencies or contribute assessments. Every
selected label must be a node that the whole-project graph shows; an unknown
label, or a captured node without a rendered occurrence, link or preview, is an
error rather than a smaller graph. Selections do not change the manifest node and group catalogs or
the project read by the editor widget.

`SummaryBlockData` selects the project summary or a supplied `Commands.Summary`.
`showDebugDiagnostics` applies only to that occurrence. For a supplied summary,
put each selected label once in either `definitionIndex` or `theoremLikeIndex`.
Leave both empty for a counts-only summary.

The renderer visits the selected entries in label order. It reads metadata
from the document's captured nodes, including nodes without a rendered
occurrence. An unknown label causes a rendering error. **Linked PRs**,
**Missing owner**, **Missing effort** and **Untagged** each count their own
rows. A linked entry without an owner appears in both of the first two sections.

Both overview resolvers return `Except String`. A missing or malformed captured
model is an error, even for an empty graph selection. An explicitly supplied
empty summary remains valid.

Rebuild downstream Lean modules and generated output when adopting this API.

### Preview sources and code panels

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

For a directive's own Verso prose, `PreviewCache.Entry.bodySource` links the
selected body to its realization key (`holder`) and document selection ID
(`selection`) in the same build. The pair stays internal to traversal. A
placement or adopted docstring can have a visible body with no such reference.
Check `hasRenderedBody` for blocks and the emitted manifest for a typed body.

External declaration links use the selected statement occurrence and canonical
declaration. Repeated statements have distinct DOM IDs even on the same page.
Unresolved rows have a separate preview key and no declaration anchor, including
when a selected declaration on the same statement has the same spelling.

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
with their `codeData`, so panel status follows the included bodies. Heading
and relation marks use the node's captured assessment even when the statement
has no `codeData`. A declaration attached only to the proof remains on that facet.
Treat these keys as opaque; regenerate artifacts after changing source locations.
Relation entries carry `dependencies`, an array of records binding `facet`,
`origin` and `intent` together. Facet views filter these records before deriving
`PanelEntry.badges`. Graph-edge `axes` are unchanged. In a group, pass the
current block's label to `renderPanel`. The chip carries its position, so
every member can use the same table. VIR chooses the first other member on open.
The shared `HeaderExtras.forFacet isProof uses statementExtras` policy selects
before building: the statement-only builder is lazy and never runs for proofs.
Attach source/custom extras to its result explicitly. Live and manifest-backed
shells retain empty dependency chips and the missing Lean association signal.
Pass the effective statement and proof references for one source to
`Informal.Relation.byTarget`. The result pairs each referenced label with
its facet records. Statement targets come first, followed by proof-only
targets in their original order. A target mentioned on both facets occurs
once and retains both records. Panels apply traversal order separately.
Rebuild downstream Lean consumers and regenerate manifests and bundled runtime
assets together.
Regenerate old artifacts after changes to the generated-data contract. The
reader's stale-artifact diagnostic supplies the required rebuild guidance;
clients must not depend on the value of the internal schema marker.

## Traversal, Prepared Renderers, and Preview Publication

During Manual traversal, Blueprint records preview identities, rendered bodies, Lean-code
associations, citations, graph data, and external-markup witnesses in traversal
state and traversal domains. `HtmlDocument.traverse` runs Manual traversal and
checks that another pass changes neither the document nor its state. Logged
errors prevent admission, including errors from a stable traversal. The captured
graph, summary and frontier must be present and decodable. The frontier must
pass `validateNativeActions`. Verification adds one traversal pass until
Verso exposes convergence in its result.

Both Blueprint generators accept `.immediately` and `.no` for `emitHtmlSingle`
and `emitHtmlMulti`. Direct generator flags override these defaults.
`Informal.PreviewManifest.parseRenderConfigOptions` returns
`Except String RenderConfig`. Invalid options make the generator
return 2 before reading a Rosetta bundle or emitting any format. `vbp build`
reports the generator's return code and exits 1. The generator's inspection
modes print output without publishing a site. Keep them out of `Site.lean`.
Request both layouts with `--with-html-single --with-html-multi`. For a single
page alone, use `--with-html-single --without-html-multi`.
Each requested layout runs its own traversal in memory.
Single-page traversal uses split depth zero. Multi-page traversal uses
`htmlDepth`. TeX uses Verso's separate traversal and emission path (UPC-0002).

`PreparedRendererState.prepare` accepts that checked document, identifies
adjacent parts of the same block and constructs the `PreparedPreviewState`
relation indexes. Each `BlueprintExtraStep` receives the resulting wrapper.
Custom steps read `text`, `config`, `mode` and `state` from it.

`Informal.buildSite` fills `previewFiles?` and installs the finalized
declaration lookup in `state` before page emission. Post-render steps can use
`TraversalIndex.ExternalDeclSnippets.lookupSnippet?` on that state to read
the same linked docstrings as the page. The graph HTML renderer consumes
the finalized graphs. After Verso writes the page hover table,
`emitBlueprintPreviewData` exports the same manifest and cache and merges
the hover documentation. Use `Informal.buildSite` to prepare those resources.
Plain `blueprintMain` leaves `previewFiles?` absent and keeps the original
declaration capture.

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
are implementation data and never belong in emitted HTML or the site cache.

Direct preview-data callers can still use `PreparedPreviewState.prepare` for
synthetic or partial states: this narrower API only prepares relation indexes.

`Informal.PreviewManifest.buildPreviewDataFiles` assembles structured resource
candidates and finalizes their nested views and manifest references against one
resource index, producing the emission-ready semantic manifest/rendered-fragment-cache
`Files` pair. This is the sole construction path for emission-ready resources.
A preview key resolves (`PreviewArtifactIndex.resolves`) when it has a manifest
entry and a body: an HTML fragment, typed prose, a canonical code row or, for a code-only
preview, every one of its Lean code panels.
`File.finalizePreviewReferences` first requires every node's default preview
to resolve, then resolves every relation, group entry and Lean code key against
that index. A reference opens its target's default preview when the target has
one. Otherwise, three targets have no preview by design: a label
outside the site, a node recorded without a body (`NodeRow.bodyless`), and a
node whose primary entry is semantic-only external markup (generated with
`--external-markup-render none`). Any other unresolved reference, or a Lean
code key that names something other than a Lean code preview, is an error that
names both ends. `buildPreviewDataFiles` additionally reports a facet's
required Lean code panel that has no stored preview (invalid panels are
reported when they are built, and blank ones have no entry by design), and
fails when a declaration popup names a snippet chunk record that was not
produced.
The final type has a private constructor, so unresolved candidates cannot enter
the normal emission path. The runtime loads these files without repeating traversal.

Written files are trusted: there is no separate audit of persisted output, and
editing or mixing generated files by hand is unsupported. Rebuild instead.
Preview keys are unique within each file; matching keys across the two files
are expected. A cache key with an empty or whitespace-only body is unavailable.
Blank detection agrees with the browser's `String.trim()` contract, including
Unicode whitespace. Typed prose, typed panels and code-only groups have no
cache record.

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
      "textRoot": "source/pages",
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
                "path": "page-12.md",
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

The preview store validates the requested node's assessment and realization
display on demand. A malformed unrelated node leaves other previews usable.

During generation, Lean matches each facet's source references to the declared
documents and reports an error for an unknown document ID. The source chip
opens a panel from a generated template without fetching the manifest, the HTML
cache, or any PDF, image, or text assets.

A nonempty `entry.sources` records provenance. An original excerpt may still be
unavailable. For example, an anchor-only span may have no displayable location.
Preserve the citation and anchor in that case. Never present informal Markdown
or TeX as the original source.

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
methods on `Informal.PreviewManifest.File` (`nodeEntries`,
`findQueryableEntriesByLabel`, `findPrimaryQueryableEntry?`,
`blockStatementEntries`, `findBlockEntriesByLabel`, `findPrimaryBlockEntry?`,
`sourceDocument?`, `entriesWithSource`, `entriesForSourceDocument`) and on
`Informal.PreviewManifest.Index` (`file.index.ownerValues`,
`file.index.tagValues`, `file.index.resolveNode?` and
`file.index.nodeMetadata?`).
The manifest stores one `nodes` row per included Blueprint label, and a sorted
`tags` table of declared `:::tag` IDs and optional descriptions (including
declared tags referenced by zero nodes, read by `file.index.tagValues`). Each
`nodes` row's `assessment`
carries native validation. The separate `completion` field counts
[requested work](cli-query.md#completion-in-generated-sites). The generator sets
`primaryKey` to the statement resource when available, otherwise to the proof.
This key selects metadata. A code-only statement can supply the title and
source location while the proof supplies the default hover preview.
Readers follow the stored key and check that the resource belongs to the label.
When neither facet has a resource, `primaryKey` is null and `bodyless` supplies
the occurrence metadata and canonical link. The node still participates in
status, counts and the work queue.

Lean/VBP manifest readers check the `vbpInternalSchemaVersion` marker against
`PreviewManifest.manifestInternalSchemaVersion`. Rebuild generated sites with
`lake exe vbp build` when migrating across versions.

A canonical Lean panel owns its `declPopupItems` row. Groups carry an empty
array and select panels in `leanCodePreviewKeys` order. The optional
`panelOverrides` array pairs a key with a different row for this occurrence.
Diagnostic rows keep their place in the list.
A block with prose still opens its prose without fetching linked code.

| `BlueprintDeclPopupItem.kind` | Payload |
| --- | --- |
| `snippet` | `fields.locator` identifies the chunk and record. `fields.badge` and `fields.origin` describe this occurrence. |
| `inlineCode` | `value` locates the inline Lean blocks in the body store. |
| `missing` | `value` is the written name that could not be resolved. |
| `renderError` | `fields.written`, `fields.message` and optional `fields.sourceHref` describe the failure. |

The row format follows VIR `json-safe-v1`. Every optional field is present
as `{kind: "none"}` or `{kind: "some", value: ...}`. The origin link uses
the literal key `href?`. Only snippet and inline code rows require chunks.
Use `codeData` for the underlying declaration facts, including declarations
whose preview failed. A row describes one occurrence, so two rows can
share a locator and display different badges.

Every preview entry has `typedBody`: a locator into `-verso-data/bodies/`, or
null. It is set when the entry's prose renders faithfully in the browser. The
record holds that prose as Manual blocks in VIR `json-safe-v1`. Authored
references are `Informal.Inline.resolvedReference` extensions, whose data
carries a label, an optional destination and an independently selected
preview. The preview has a lookup key and can supply a heading with a
title and Lean status. The heading inherits the reference label unless
its public spelling differs. Native HTML and Cast derive the same trigger
attributes from this data. Citations, resolved Verso section references and local glossary terms
become ordinary links. Only the original page owns a term's definition anchor.
Prose and code panels replay highlighted Lean without the source path, range
or a second copy of the source text. A prose token that links into the site
keeps the excerpt native so its destination survives.
Manual index entries and cross-references in the index belong to the
original page. Excerpts omit them. A paragraph containing only these directives
and whitespace supplies no preview body. Its ordinary destination remains a
link, and an associated code panel can still supply a preview. If an extension needs a
native renderer, the excerpt keeps its HTML fragment and has no typed body.

Inline popups, child popups, relation panels, summary labels and callers
of `surface.showPreview({previewKey, ...})` share one selection rule. They use
ordered code rows first, then typed prose, then rendered fragments. If a
selected row or typed body fails to load, the surface shows a diagnostic.
A graph node without an available preview opens nothing.

A code-only block has no body of its own. Its preview comes from its ordered
Lean panels. A rich inline extension outside the Cast subset retains a
rendered fragment for that panel alone.

Grafts and Slides read the same body and snippet stores as Cast.
Use `ofDataDirectory` for a written site
or `ofFiles` for data generated in the same process. Generated data is
private to one VBP version. Readers trust it and do not repair it.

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
`Entry.hasSourceDocument`, `Index.nodeMatchesText`, and
`Entry.matchesCode` provide
the same source filtering and search predicates used by the `lake exe vbp query`
interface.

The manifest’s `frontier` contains exact-key `uses`, the direct requirement
graph (`key`, `prerequisites`, `status`, and `ordinaryNative`), relation records
(each owning independent `coverageResult` and `correspondenceResult` judgments),
and typed `actions` with exact anchors. See
[CLI Query and Frontier Reference](cli-query.md#frontier-backlog-and-diagnostics-wire-contract)
for the CLI contract and `vbp query frontier` behavior.

The file stores a full key in each `frontier.requirements` row. Two lists
refer to these rows by zero-based index, preserving order and multiplicity.

- `frontier.requirements[].prerequisites`
- `frontier.uses[].resolutionOutcome.requirements`

For example, `[2, 0]` selects the third row followed by the first. Resolve
indices against the complete table before filtering or sorting. A new build
can assign different positions to the same keys. Blockers (`blockedBy`) keep
their full keys because some name retired checks with no row.

Use `PreviewManifest.File.encode` to produce the same JSON as the site writer
and manifest dump. It returns `Except String Json` so ambiguous or missing
targets fail during encoding.

Read a persisted site with `Informal.PreviewManifest.readFile`. It checks the
schema version, resolves row indices, and validates the node catalog,
requirements, actions, completion counts and document table. The underlying
`FromJson File` conversion expands references and rejects out-of-range
indices. It does not perform the other site checks. Lean queries, review
bindings and CLI actions continue to use semantic keys.

In Lean, `Frontier.Work` and `Frontier.Records` name the key-based types.
Their inherited methods live in `Frontier.Layout` so field notation also
works on `Frontier.Snapshot`. Use the key-based names in consumers.
The generated schema describes `PreviewManifest.StoredFile` instead.

## Rendering source-backed previews

Generator-side Lean callers can configure source-backed external-markup cache
fragments with `Informal.ExternalMarkupRender.Config`. The
default mode, `.markdown`, renders selected Markdown slots through MD4Lean with
raw HTML disabled and falls back to escaped source if MD4Lean cannot render the
fragment; TeX falls back to escaped source. `.source` always emits escaped
source; `.none` keeps
external-markup entries semantic-only with no generated HTML-cache fragment.
A relation to such a node has no preview key unless the node has another
facet that resolves, such as a proof. Every other relation, graph, and Lean
code preview reference must resolve or generation fails (see
[Traversal, Prepared Renderers, and Preview Publication](#traversal-prepared-renderers-and-preview-publication)).
Direct renderers without prepared resource data may still start from
traversal preview candidates.

When an external-markup entry has no fragment in a successfully loaded cache,
the page displays “Preview body unavailable.” A graph preview leaves the
current panel unchanged. If the cache itself fails to load, both surfaces
report the failure and retry on the next request.

Set `showSourceNotice := false` when an embedding context should omit the
visible source-backed notice from generated fragments.

## Manifest Label Fields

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

Generation and native saved-site reads reject multiple defaults for a canonical
label and defaults on non-node entries. The browser trusts those checks.
The browser uses generated keys directly. The generator resolves declaration
[docstring links](../VIR.md#preview-lookup) independently of the optional
popup, even when only a proof has preview content. A failed manifest request is retryable, and a
missing key in a loaded manifest produces a distinct diagnostic.

## Reading dependencies and groups

In Lean, keep one `PreviewManifest.File.index` for repeated lookups. Pass the
node's structural label to `Index.panels`. This example reads both directions
and the group for a `row` in `file.nodes`.

```lean
let index := file.index
let panels := index.panels row.label
let statement := panels.usesForFacet .statement
let dependents := panels.usedBy
let group := panels.group?
let peers := panels.siblings? row.label
```

`uses` groups the visible dependencies by target in traversal order. The
statement and proof facets keep their own origins and intents. `usedBy`
lists the referring site nodes in site order. An absent target still has
a forward reference. `file.offsiteOrder` places captured off-site targets
among the site nodes by recording how many site nodes precede each one.
Unknown labels sort last. Use `file.findNodeRow?` to distinguish a missing
site node from one with empty panels.

An ordinary click uses the primary occurrence's title and link, or the
bodyless occurrence when there is no resource. A row's optional `reference`
selects a different facet or a separate anchor, for example when the
statement is blank and the proof has a preview. `Index.resolveNode? row`
applies this override once. Its result has `node` for ordinary navigation
and `entry` for the optional primary resource with its own facet title and URL.
Use `Index.nodeMetadata? row` when only the ordinary occurrence is needed.
An anchor with no URL stays unlinked. Panels, CLI node summaries, search and
`Index.toGraphModel` use this same occurrence.

A popup independently uses the resource marked `defaultPreview`. The CLI
returns `previewKey: null` when there is no popup.

`file.groups` holds a label, a title and a `declared` flag per group.
The primary occurrence's `parent` (or the bodyless occurrence's `parent`)
selects the group. `Index.findGroup?` and `panels.group?` include the current
member, as a group popup does. `panels.siblings?` and `vbp query group`
exclude that member. A group can be undeclared and still have members.
Entries and bodyless rows do not store the group title. `Index.parentTitle?`
reads it from `file.groups` without building the panels, and `vbp query`
reports it as `parentTitle`.

A manifest entry's `leanCodePreviewKeys` come from the same resolver that
traversal uses to record a node's Lean code, including a bodyless directive's
`(lean := ...)` declarations. A key is left out only when its panel is not
stored: an invalid or missing panel fails generation, and only an inline code
panel can be dropped as blank, since a declaration panel always renders a row.

Three common workflows consume that same model:

1. A Manual page can graft a node from the same document while traversal state
   is still available.
2. A Slides deck or generated audit page can graft nodes from a manifest/cache
   pair emitted by a Blueprint site.
3. The page runtime resolves previews through its private stores and VIR.
