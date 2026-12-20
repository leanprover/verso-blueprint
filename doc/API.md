# Blueprint Lean APIs and runtime internals

## Choosing an API

- Use `lake exe vbp query` to inspect a site. Rebuild with
  `lake exe vbp build` when changing VBP revisions.
- Use the [graph model](#graph-data-apis) for Lean graph consumers.
- Use [Lean grafts](#lean-graft-and-render-apis) to place a node in another
  document. For proof status see [Lean completeness evidence](#lean-completeness-evidence).
- For interactive features, use the bundled Lean/VIR runtime described in
  [VIR.md](./VIR.md). See the [manual](./MANUAL.md) for authoring.

## API Scope and Compatibility

The generated files and JavaScript modules are private to the matching build.
The standalone JavaScript data and preview entry points have been removed.
For existing scripts, move inspection to the CLI and rendering to Lean.
Rebuild the whole site so that pages, program packs and data agree. The
implementation notes below document the current format for maintainers.

## Generated Data Files

The generator writes private data under `-verso-data/`.

- `blueprint-manifest.json` contains semantic entries keyed by preview key,
  generated-page hrefs, labels, dependency data, Lean-code
  associations, a shared group catalog, ownership, tags, priority, effort,
  status metadata, display metadata, and the folding policy needed by reusable
  block renderers.
- `bodies/` holds typed prose bodies, located by each entry's `typedBody`.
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
  want its rendered statement or proof body, and the HTML cache for its code
  fragments
- keep the manifest and cache from the same generated site; keys are shared,
  but the rendered HTML is not a portable semantic source

Generator-side data flow is capture, traversal, then rendering and private site data.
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

Every graph block shows the one captured project graph. `GraphBlockData.selection`
chooses which project nodes an occurrence shows: `none` shows the whole project,
`some labels` shows the subgraph induced on `labels` (`GraphModel.induce`), and
`some #[]` shows an empty graph. A block chooses nodes and rendering options;
it cannot introduce nodes, change dependencies or contribute assessments. Every
selected label must be a node that the whole-project graph shows; an unknown
label, or a captured node without a rendered occurrence, link or preview, is an
error rather than a smaller graph. Selections do not change the manifest node and group catalogs or
the project read by the editor widget.
`SummaryBlockData` selects a project or supplied summary while keeping
`showDebugDiagnostics` local to the summary occurrence.
Both overview resolvers return `Except String`: a missing or malformed captured
model is an error, including for an empty graph selection. An explicitly
supplied empty summary remains valid.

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
Pass the effective statement and proof references for one source to
`Informal.Relation.byTarget`. The result pairs each referenced label with
its facet records. Statement targets come first, followed by proof-only
targets in their original order. A target mentioned on both facets occurs
once and retains both records. Panels apply traversal order separately.
Rebuild downstream Lean consumers and regenerate manifests, traversal checkpoints,
and bundled runtime assets together.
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

Use `Informal.Realizations.Assessment.run` for consumer validation rather than
assembling a `Registry` from display data. Capture gathers the ordinary source
inventory and explicit authoring records and checks current Lean inputs.
Elaboration derives obligations and admits the complete model. Graph, summary,
headings and CLI queries share the resulting snapshot.
Pure `Validation`/`Translations` APIs can evaluate supplied contracts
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

Generated name fields use Lean's display encoding. Internal admission,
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
Ordinary graph and query consumers use `Assessment.run` for admitted models and
validation evidence. For experiments on a single immutable source inventory,
call `Capture.collect (Capture.Raw.ofState state)` with resolved inventory.
This returns `Capture.Facts` even if project policy options are invalid.
Use `Capture.plan`, `Capture.observe` and `Capture.replay` separately to
inspect or reuse the keyed provider answers.
Call `Elaboration.evaluate facts extra` for each additional array of translation
policies. Authored policies apply in every run. This pure API performs no file
reads and consults no ambient project options. `Assessment.evaluate plan answers`
is the short form with authored rules only. The production entry point resolves
project options, imports and the implicit default through
`Environment.configuredPolicies` before observation.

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
A preview key resolves (`PreviewArtifactIndex.resolves`) when it has a manifest
entry and a body: an HTML cache fragment, typed prose, or, for a code-only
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
Unicode whitespace. Typed prose
and code-only groups omit the cache body. The generator writes a record for
them only when the occurrence has panel overrides.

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

The preview store validates the requested node's assessment and realization
display on demand. A malformed unrelated node leaves other previews usable.
The source panel joins each selected facet's source references with the
declared documents. This lookup fetches no PDF, image or text assets.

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
carries native validation. The separate `completion` field counts
[requested work](#completion-in-generated-sites). The generator sets
`primaryKey` to the statement resource when available, otherwise to the proof.
This key selects metadata. A code-only statement can supply the title and
source location while the proof supplies the default hover preview.
Readers follow the stored key and check that the resource belongs to the label.
When neither facet has a resource, `primaryKey` is null and `bodyless` supplies
the occurrence metadata and canonical link. The node still participates in
status, counts and the work queue.

The internal manifest schema is version 43. Lean/VBP manifest readers check the
`vbpInternalSchemaVersion` marker. Rebuild generated sites with
`lake exe vbp build` when migrating across versions.

Each preview entry has an ordered `declPopupItems` array. A `leanDecl` entry
has one row. A code-only block with exclusively external declarations has
one row per occurrence, in the order of `leanCodePreviewKeys`. Other entries,
including groups that mix inline and external code, have no rows. A
diagnostic row occupies its place in the list.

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

Every preview entry has `typedBody`: a locator into `-verso-data/bodies/`, or
null. It is set when the entry's prose renders faithfully in the browser. The
record holds that prose as Manual blocks in VIR `json-safe-v1`. Authored
references are `Informal.Inline.resolvedReference` extensions, whose data
carries the label, the link and the preview trigger attributes of the native
HTML. Citations and resolved Verso section references are ordinary links. Prose
with any other extension has no typed body and keeps its rendered fragment.

Inline popups, child popups, relation panels, template previews and callers
of `surface.showPreview({previewKey, ...})` share one selection rule. They use
declaration rows first, then typed prose, then rendered fragments. If a
selected row or typed body fails to load, the surface shows a diagnostic.
A graph node without an available preview opens nothing.

A code-only block has no body of its own. Its preview comes from its ordered
Lean panels. When the block has no declaration rows, the fragment renderer
composes those panels even if the parent has no cache record.

Native readers (grafts and Slides) render typed bodies with
`Graft.RenderContext.bodyHtml?`. Use `ofDataDirectory` for a written site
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
`Entry.hasSourceDocument`, `NodeOccurrenceMetadata.matchesText`, and
`Entry.matchesCode` provide
the same source filtering and search predicates used by the `lake exe vbp query`
interface.

The manifest’s `frontier` contains exact-key `uses`, the direct requirement
graph (`key`, `prerequisites`, `status`, and `ordinaryNative`), relation records
and typed `actions` with exact anchors. Each relation owns its independent
`coverageResult` and `correspondenceResult` judgments. Display links project
their statuses from that record.
`vbp query frontier <label> [--full]` follows these identities across rendered and
off-site nodes. From each reached target it also follows the pending, visible
citation checks owned by that exact target, so a chain of prose citations reaches
its last link. A citation from a prose source outside the walk that holds a
reached target is reported among `unresolvedPrerequisites`, without opening the
source's other policy targets. `nextActions` shows reachable work, including
[optional reviews and reviews waiting on prerequisites](#navigating-from-one-realization).
A row with open citation checks carries `blocksRoot`. It is true when a target
held by the row is one of the root's own targets or a destination their pending
checks wait on, transitively. Rows without citation checks carry no `blocksRoot`,
because the snapshot does not record which work a failed or off-site selection holds.

The `path` for `finish-native` or `review-correspondence` ends at the exact
requirement. A review's `label` names the source of the final `relation`
step, or is null if a prerequisite led directly to the check. A
`create-target` path reaches a recorded anchor or the target itself, either
directly or through a requirement on that realization. An empty path means
the root already holds the creation action. Identify work by its typed
`action` independently of the order in which the walk discovered it.

A `reviewCorrespondence` action carries one `requirement`. In Lean,
`requirement.subject.translation?` identifies the active relation. On the
wire, `policyReview.owner` is the relation for a generated review. A named
review refers to `subject.translation.key` or `subject.claim.key.translation`.
The relation may be an authored override in either case. Generated review
criteria and reviewers use arrays of name components. Strings keep their
exact spelling and `{"num":"9007199254740993"}` represents a numeric component.
Join on the structural key even when two display names coincide.

By default, the query returns the **open frontier**. The walk traverses
all reachable prerequisites internally so `nextActions`, `unresolvedPrerequisites`,
and `cycles` stay exact, while settled/completed ancestor realizations and
completed relations are omitted from `dependencies` and `relations` and summarized
in `counts.omittedCompletedAncestors` and `counts.omittedCompletedRelations`.
The frontier consults each ancestor's captured realization even if its page
is absent. An off-site dependency carries `rendered: false`. When the
realization is recorded, read its `standing` on the compact dependency or
under `realization` in full mode. A passing optional check alone cannot
settle an unassessed realization.
A relation's captured standing determines whether to omit it, including
when none of its endpoints has a rendered card. Reaching an endpoint's
check through a prerequisite also reaches its incident relations.
Emitted `dependencies` record compact `[origin, format, role]` realization tuples
with `depth`, `via` vertex tuples, and `edgePurpose`; `nextActions` and `cycles`
`path` steps expose `to` (vertex tuple) and `edgePurpose`, collapsing contiguous
runs of `>= 2` settled intermediate hops into `{skippedCompleted, to, edgePurpose}`;
`target.assessment.proseCorrespondence` summarizes completed root links in
`omittedCompletedTranslations` / `omittedCompletedOtherTranslations`; `relations`
and `unresolvedPrerequisites` emit compact summaries. Every relation carries
the same structural `key` in compact and full output, whether or not it has a
card. Use that key to join relations. Two policies can share a project,
display name and target while selecting different sources. A translation or
claim requirement in a compact path
uses `["req", requirementKey]`. Pass `--full` to include the
complete transitive cone (including settled ancestors and completed relations)
with full typed `PathStep` records (identifying both `source` and `target` by
realization or requirement key, including hops through translation and claim
reviews), full `UseEdge` `selection` objects, and full relation records
(`RealizationDisplay.Link` for rendered relations, and a summary with
`key`, `kind`, semantic `source` and `target` keys, `standing` and any
`openRequests` for relations without a displayed endpoint). Similarly, `vbp query prose-backlog [--ready-only] [--full]` and
`vbp query diagnostics [--full]` default to compact summaries (with multi-node
list selectors `labels`, `work-queue`, default `prose-backlog`, `metadata`,
`search`, and `code` omitting unset triage fields, redundant `authoredLabel`,
`key`, `href`, and `leanCodePreviewKeys`, and default `prose-backlog` emitting
compact `[node, origin, format, role]` `target` tuples matching `outstanding`)
and expose full node summary,
`RealizationKey`, `citations`, and `selection` payloads under `--full`. Pass
`--ready-only` to `prose-backlog` to return only ready entries with an empty
`unresolvedReferences` array while preserving site-wide `totalCount`,
`readyCount`, `cyclicCount`, and `unresolvedReferenceCount`.
A `create-target` action carries its exact `target`. A missing policy
destination is `pending` for an on-site citation and `unassessed` for an
off-site citation without evidence. A citation check's `outstanding` lists the
exact destination roles that still need to complete.
Pending citation checks also form deadlocks: a target waits on a destination
whose own checks wait, transitively, on the first target. `vbp query frontier`
reports these among `cycles` with their `realizations` (and empty
`requirements`) and gives the citations inside them the reason
`policy-citation-cycle`. Requirement cycles stay separate, since requirements
wait only on requirements. `vbp query prose-backlog` marks cyclic candidates
and entries with `inCycle: true`; `cyclicCount` is the number of nodes with at
least one target in a cycle.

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

#### Navigating from one realization

Prepare one index per loaded site. Pass full realization keys to distinguish
a statement from its proof, a definition from its implementation, or different
projects and formats attached to the same node.

```lean
import VersoBlueprint.Vbp.Frontier

open VersoBlueprint.Vbp.Navigation

def inspectGoals (site : Informal.PreviewManifest.File)
    (goals : Array Informal.Realizations.RealizationKey) :=
  let query := prepare site
  goals.map fun goal => (goal, query.directUses? goal, query.reachableActions? goal)
```

- `directUses?` returns the exact source's default-visible `UseEdge` rows in
  captured order, including unresolved references. Inspect their selectors,
  selected targets, diagnostics and citation checks. This lookup skips the walk.
- `reachableActions?` gives one shortest navigation path per captured action.
  A creation request at the root may have an empty path. A path to an
  unwritten proof can end at the requirement requesting it, even before a
  proof realization exists. Native and review paths end at the exact
  requirement. For a review reached through a semantic endpoint, read
  the endpoint key from the final `relation` step with `ActionPath.reviewAnchor?`.
  A review reached directly as a prerequisite ends in a `validation` step and
  has no such anchor.
- Both methods return `none` for keys absent from the navigation index.
  The index includes every realization in the project snapshot, even when
  only a subset of pages is published. It also includes keys introduced by
  uses, checks, action anchors and semantic endpoints. A known key can
  yield `some #[]` even with a failed check. For example, a context-only
  realization on an omitted page is known, but context alone offers no
  route to a review. Use `file.findNodeRow?` to check page membership.

The node-wide `vbp query frontier` starts from all the node's keys and keeps
one path to shared work. Filtering that path by role can lose other routes.
Group shared work by the typed `Action` and retain each goal's path.

Both `reachableActions?` and `nextActions` follow incidental citations and
blueprint-wide relations.
Check separately whether the goal requires it and whether it can start.
An optional review can appear even when the blueprint is complete.
A correspondence between A and B can await review locally while a missing
proof of A blocks the check. Starting at B can reveal both actions even
when B has met all its own obligations.

Use the assessment's selected requests for completion. For a review, look up
its `requirement` key in `manifest.frontier.requirements` and inspect the
row's `status` and `prerequisites`. Apply project holds separately.

#### Node Label Addressing and CLI Exit Contract

All node selectors and the Lean lookups `Index.findNodeRow?`,
`File.findNodeRow?` and `File.findPrimaryQueryableEntry?` accept both the
readable public label and the canonical serialized Lean `Name`. For example,
a flat label `def:showcase.base` also resolves as `«def:showcase.base»`.
You can pass a structural `node` from a frontier action, path or use edge
directly to a selector. Structural keys keep their lossless encoding.
Node responses use the readable public spelling in `label`. Non-canonical
quoting such as `«plain»` for `plain` is rejected.

Option parsing happens first. Use `«--site»` to address a node named
`--site` with any selector. Both `frontier` and `realizations` also accept
a literal label after `--`, as in `vbp query realizations --full -- --site`.

In Lean, bind `let index := file.index` once per loaded site. For each
`VersoBlueprint.Vbp.QueryPlan`, `plan.run index` returns `Except MissingLabel Json`.
The first panel query computes the forward, reverse and group views. Later
queries on that index share the result.
For CLI callers, check the exit status and the output stream together.

| Query result | Exit status | Output |
| --- | ---: | --- |
| Success, including an empty result | 0 | JSON on stdout |
| Unknown label, including a dependency absent from the site catalog | 1 | JSON on stdout with `"error":"unknown-label"` and the supplied `label` |
| Missing, unreadable or invalid site manifest | 1 | Diagnostic on stderr |
| Invalid selector or option syntax | 2 | Diagnostic on stderr |

#### Rendering source-backed previews

Generator-side Lean callers can configure source-backed external-markup cache
fragments with `Informal.ExternalMarkupRender.Config`. The
default mode, `.markdown`, renders selected Markdown slots through MD4Lean with
raw HTML disabled and falls back to escaped source if MD4Lean cannot render the
fragment; TeX falls back to escaped source. `.source` always emits escaped
source; `.none` keeps
external-markup entries semantic-only with no generated HTML-cache fragment.
A relation to such a node has no preview key unless the node has another
facet that resolves, such as a proof.
Every other relation, graph and Lean code preview reference must resolve, or
generation fails, as described under "Keyed source and realization data".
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

#### Reading dependencies and groups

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
statement is blank and the proof has a preview. A popup independently
uses the resource marked `defaultPreview`. The CLI returns `previewKey: null`
when there is no popup.

`file.groups` holds a label, a title and a `declared` flag per group.
The primary occurrence's `parent` (or the bodyless occurrence's `parent`)
selects the group. `Index.findGroup?` and `panels.group?` include the current
member, as a group popup does. `panels.siblings?` and `vbp query group`
exclude that member. A group can be undeclared and still have members.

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
rendered fragments, so it misses prose with a typed body. For
client-facing node lists, use `PreviewManifest.File.nodes` or `vbp query labels`.
`nodeEntries` and `findPrimaryQueryableEntry?` select existing display resources.
A bodyless occurrence has a node row even when it supplies no preview resource.
For code-only blocks, `RenderContext.bodyHtml?` returns `none`. Use
`PreviewArtifactIndex.resolves` for availability. Full grafts and Slides require
every panel in the group. Compact nodes omit the panels.

A declaration can have different badges or source links in two blocks. The
HTML cache entry for a block may carry `codeOverrides`, an array of
`[codeKey, html]` pairs for just the panels whose presentation differs.
Each key must be unique within the entry. Both values must be nonblank strings.
Omit the field or use an empty array when all panels are shared. An explicit
`null` is invalid.

Lean grafts and the bundled preview runtime select these fragments automatically. Custom
renderers should walk `leanCodePreviewKeys` in order, require the matching
canonical fragments and substitute any override from the selected block.
Keep the cache's hover table with its fragments. A missing snippet chunk
does not prevent rendering the complete cached group.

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

## Node and blueprint completion in Lean

Import `VersoBlueprint.Realizations.Completion` and derive the counts once
from an admitted `Informal.Realizations.Assessment.Snapshot` with
`let index := snapshot.completionIndex`. For example, to distinguish an
unknown label from an existing node with no requests, use

```lean
import VersoBlueprint.Realizations.Completion

open Informal.Realizations.Assessment

def completionText (index : Completion.Index) (label : Lean.Name) : String :=
  match index.byNode[label]? with
  | none => "unknown node"
  | some counts =>
    if !counts.assessed then "unassessed"
    else if counts.complete then "complete"
    else s!"{counts.satisfied}/{counts.total} obligations met"
```

`snapshot.completionItems` lists the exact requests, their current results
and policy slots. Each item counts once toward the blueprint and toward at
most one node, given by `item.node?`. A relation without a policy owner counts
only toward the blueprint. `index.progress.blueprint` counts distinct requests.
`index.progress.nodes` counts assessed nodes and
`index.progress.unassessedNodes` counts the others. A blueprint can have an
outstanding review even when all assessed nodes are complete. The
[selection rules](design/REALIZATIONS_AND_TRANSLATIONS.md#completion-selection)
explain which node each request counts toward.

There is no built-in API for attributing a request to additional nodes, and
authored attribution to several nodes is not supported. A custom view can
select and group `completionItems` itself, for example to show a cross-node
review at both endpoints.

Counts describe the current judgments, not historical effort. A checked
statement with a missing requested proof has one of two judgments satisfied
(1/2). Attaching a proof adds a judgment for that proof realization. An
unrelated theorem satisfies only the statement (1/3), since its proof
realization also depends on the independent expectation. A matching witness
satisfies all three (3/3). A single repair can close several judgments.

### Completion in generated sites

`manifest.completion` covers the admitted blueprint. A site may include only
some of its nodes. Each captured row carries both `assessment` and `completion`.
A captured row with no requested work has zero `satisfied` and `total` and is
unassessed. A source-only row has null values for both fields. The CLI exposes
the counts as `validation.completion` and derives `validation.completionState` from them.

Each request counts toward at most one node, and some requests belong to the
blueprint alone.
The manifest is a trusted build artifact: readers decode its typed fields but
do not cross-check the stored counts against the outstanding rows. Rebuild the
project to evaluate the original evidence and policies.

Use these queries to distinguish a node with all its obligations met from
one that has passed its native checks and still has work outstanding.

```sh
lake exe vbp query labels --completion complete
lake exe vbp query labels --native-state complete --completion incomplete
lake exe vbp query stats
```

In `stats`, `completion` gives project totals. The histograms `byCompletionState` and
`byNativeState` count labels in the site. Native graph colors, role standings
and readiness use the same validation results as before. Use the site summary
for obligations met and nodes complete.

### Outstanding requests

```sh
lake exe vbp query outstanding
lake exe vbp query outstanding --offset 50 --limit 25
lake exe vbp query why-not-complete myTheorem
```

`outstanding` covers the admitted blueprint, including nodes outside the site
and judgments assigned to no node. The response has `scope` set to `blueprint`,
`asOf`, `completion`, `outstandingCount`, `outstanding`, `offset` and `nextOffset`.
The count is the difference between total and satisfied before pagination.
It and `completion` are null if there was no capture. Offsets start at zero.
The default page has up to 50 entries. Supply a positive limit and use
`nextOffset` on the same captured site until it is null.

Each item identifies a selected judgment by `kind` and its typed `key`. Kinds
are `realization`, `requirement`, `translation` (a proves relation), `coverage`
and `correspondence`. Two judgments on one relation can share a key. The
`status` belongs to the judgment. Diagnostic `codes` and direct `blockedBy`
requirement keys appear when present. A policy delivery includes `policySlot`
and `policyTarget`. Relation items add `relationKind`, `standing`, `sources`
and `targets`. Only `node` indicates attribution. A missing `node` means that
the request counts solely toward the blueprint, even if a target names a node.

For example, one missing proof may leave an explicit proof request and a
formalization delivery outstanding. Both count. A single creation action
may address both. Use `frontier <label>` to inspect available actions. In
`prose-backlog`, each candidate has `readyToCreate` in compact and full output.
The node flag `readyForFormalization` is true if any candidate is ready.
`--ready-only` keeps all candidates of those nodes, including blocked ones.
An unwitnessed proof target remains a candidate even when its policy has
yet to evaluate citations. Only a matching creation action makes it ready.
The backlog covers Lean creation actions, citation checks and unwitnessed
proof targets. Use `outstanding` for the full set of open judgments.
In `stats`, `readyProseCount` counts nodes with a ready candidate, including
a node with a Lean statement ready for a proof. `proseOnlyCount` instead
counts nodes with prose and no native role. Neither count bounds the other.

The generator uses `snapshot.completionWithFrontier` to produce the completion
index, frontier and the matching realization document texts together. For
completion it records only unfinished judgments, attached to their existing
requirement and relation rows or listed in `openRealizations`.
For coverage and correspondence, a relation stores `null` when the judgment
does not apply. Otherwise it stores `status` and, for a selected unfinished
request, `openReasons` with `codes` and `blockedBy`. The presence of
`openReasons` matters even when both arrays are empty. `openTranslation`
records a selected unfinished request for a whole translation. The full
frontier query derives `openRequests` for relations without a displayed
endpoint. A requirement counts as unfinished when its `openCodes` field is
present, including an empty array. Its current causes are in `blockedBy`.

Lean callers can build `Frontier.Records` for display or use `snapshot.frontier`
(`Frontier.Work`) for navigation. Only the `Frontier.Snapshot` returned by
`completionWithFrontier` or loaded from a captured site supports
`Completion.foldOutstandingM`. Check `file.completion` for capture before
interpreting an empty result.

On generation and load, the site checks that each outstanding request is
unique and unfinished. Satisfied plus outstanding must equal the total for
the blueprint and each published node with counts. The number of distinct
nodes with outstanding work must agree with the assessed node totals.
All project requests participate, including work outside the published pages
and relations with no counting node. The producer owns policy selection and
delivery. The reader uses the recorded delivery without inferring ownership
from endpoints. The browser runtime leaves completion and frontier queries
to `vbp query` and the Lean API.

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

`Informal.Realizations.Assessment.run` coordinates source capture and pure
elaboration under the configured policies. It returns an admitted registry, selected
uses and diagnostics. Structural or import conflicts reject the whole assessment.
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
checks are recorded in `manifest.frontier`. Source-only producer previews
are uncaptured.

### Realization records and node queries

The project snapshot stores `realizations`, `requirements`, `relations` and
`proofTargets` once. A node row identifies a published page. Excluding a
page restricts the realization documents published for it. Project records
can still disclose declaration names, claims, evidence and diagnostics for
that node. Do not use page selection as a confidentiality boundary.

To read the same node view as the CLI, build one index for the site and reuse it.

```lean
def readNode (file : Informal.PreviewManifest.File) (label : String) :
    Option Informal.RealizationDisplay.Node := do
  let row ← file.findNodeRow? label
  return file.realizationIndex.node row.label
```

For repeated Lean lookups, bind `let index := file.realizationIndex` outside
the loop and call `index.node` for each label. Running a separate CLI query
plan per label rebuilds the index. For a live registry, use
`Informal.RealizationDisplay.Index.build registry`.
Both paths derive slugs, link membership, views and explanations from the
same records. The CLI fields described below belong to the resulting view.

* `required` lists the ordered checks selected by a realization, relation
  or claim. A separate audit may have the same subject.
* `prerequisites` on a check records its contract. `blockedBy` records its
  current causes. A cause can name a retired check with no live row.
  A reference to a retired policy check keeps the exact key, names the
  source node and uses the relation kind as its subject. This address
  does not imply that the page or relation still exists.
* For an active translation, `snapshot.policyFor? key` gives its policy
  obligation, if any. It returns `none` for a displaced generated key.
* A relation's `spec.authored` records its project, name, kind and ordered
  endpoints. A non-null `delivery` identifies an explicit policy override.
  A generated `spec.policy` stores the obligation and ordered `roles`.
  The obligation supplies the semantic source, direction and target base.
  Admission checks that it and the ordered roles reproduce the supplied
  kind and endpoints. The slot alone cannot tell whether the target includes
  an implementation.
* Lean projections `row.key`, `row.kind`, `row.delivery?`, `row.source` and
  `row.target` work for both cases. Each endpoint has
  a `realization` key and a `role`. Both `target` and `context` place the
  link on cards. Only `target` participates in navigation. Keep the
  project relation order when grouping by node.
* A citation check names the target whose creation it gates. For its
  destination use `edge.citationDestination check.target`. The citation
  supplies the node and the gated target supplies the origin and format.
* A generated policy link with a missing or planned target is visible if it
  selects a check or carries a claim, including a claim without checks.
  Excluding a page leaves its endpoint identities available. The published
  site omits off-site document selections and unreferenced text.

The registry's standing values, in order, are `missing`, `stub`,
`unfinished`, `unassessed`, `review-out-of-date`, `awaiting-review`, `waiting`,
`linked`, and `complete`. A displayed link carries `coverageResult` and
`correspondenceResult` as independent statuses, with `null` for an inapplicable
projection. Claims have their own standing.

The ordered `documents` array on a realization keeps each selection's `format`,
basename (`name`), opaque `selection` and `digest`. Inline sources may have an
empty basename. The selection identifies the document key, including its
context and any fragment. Its content may change without changing that key.
Neither a basename nor a digest identifies a realization or a review subject.

Treat `selection` as an opaque token within a site. It hashes the document
key using `Validation.BindingEncoding.documentKey`, so a change to that
encoding can change the token. The full path is omitted, but someone who
knows the context can check a guessed path against the hash.

For external text, find the locator whose `recordKey` is the `digest` in the
top-level `realizationDocuments` array, and read that record from its chunk in
`-verso-data/documents/`. Each digest is the lowercase SHA-256 of the exact
UTF-8 text, which the generator checks when it writes the store. Equal text
shares one record, even across distinct selections.
Separately rendered Lean and Verso sources have `digest: null`. Both CLI
modes omit `text` and `byteCount` for these selections. A copied site needs
no original files.

Load a saved manifest with `Informal.PreviewManifest.readFile` before running
a query plan. The reader checks that the manifest locates every selected
document exactly once. Query plans assume that check has passed. Build a plan's
`QueryInput` with `Vbp.readQueryInput`, which reads document texts from the
site's store only for plans that set `readsDocuments`. Other readers use
`Informal.RealizationDocuments.readTexts` with the manifest's locators.

`realizations.proofTargets` lists independent Lean proof requirements awaiting
witnesses. Each entry carries a requirement, including its exact `ref.key`,
and `specifications`, the names of the checked proposition definitions.
The requirement key uses the Lean proof role as its subject and `expectedProof`
as its name. After attachment, the same key appears on the actual proof.
A pending request has no evidence binding and adds no realization row.
`why-not-complete` reports a `proof-target` explanation. When targets are
present the CLI assessment also includes `proofTargets` with the key, names
and status. Native standing continues to describe available native content.

`realizations.prerequisites` holds the requirements elsewhere that the node's open
requirements wait on, directly or through others, so every chain can be followed
from a single query response. Each requirement carries its `ref` (the node, subject
and name to look it up by; a link's subject is its stable `address`, the first 12
hex digits of the SHA-256 of its typed key, unique within the site, with its display
name in `link`), its `status` with prerequisites and `localStatus` on
its own evidence, `reviewOutOfDate` for a stale selected review, its `reasons`
with stable diagnostic codes, the `waitsOn` references it is blocked by,
`inCycle`, and its `evidence`: what was recorded for
it, each with its `kind` (`check`, `proof` or `review`), `outcome`, and whether it
is `current` for the requirement's content and contract, with the registry's
`mismatch` code when it is not. A review names its `reviewer`, carries the
reviewer's `note`, and marks the `selected` one; a native check or proof lists the
`assumptions` (axioms) the checked declaration relies on, as Lean reports them,
without judging them.

`lake exe vbp query realizations <label> [--full]` returns the node's
realizations, links, checks and explanations. The default omits document
bodies. Each selection with a digest includes `byteCount`. Use `--full` to
include its exact `text`, including `""` for an empty document. For a label
starting with `--` use `realizations --full -- <label>`. Both queries report
`asOf` as `captured-build` when the row has a captured assessment and
`uncaptured` otherwise.

### Why not complete?

`lake exe vbp query why-not-complete <label>` returns the node's `tags` and
the `captured`, `completionState`, `completion`, `nativeState` and `actionableStage` fields of `validation`
alongside `scope` set to `node` and the complete `outstanding` subset attributed
to this label. Use that array to account for the difference between requested
and satisfied work. Read `validation.completionState` before interpreting the separate
facet-level `explanations` list. An optional prose facet can report `no-requirements` even when
the node has met all requested obligations.

Pages and the CLI both compute the facet list with
`Informal.RealizationDisplay.Node.explanations` on the derived view. Each explanation has the subject (`kind`, `name`), its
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

Use `Informal.RealizationDisplay.Node.views` to derive the available languages
from the node's realizations and exact link endpoints. The CLI includes this
result in `realizations.views`, Lean first. The saved site omits it. Informal text is a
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
`completionState`, `nativeState`, the graph status fields, `actionableStage`, `proseCorrespondence`,
`sourceDiagnostics`, and `externalDeclarationChecks` (each captured external
check alongside its facet and canonical name).

Use the three `standing` fields to describe individual roles and
`actionableStage` to choose the next action. The graph labels
`statementStatus` and `proofStatus` group roles for display. In particular,
a definition's statement cell covers both its signature and its implementation.
If `standing.statement` is `complete` and `standing.implementation` is
`unfinished`, show “Signature checked, implementation unfinished”. The
graph cell can say “ready to formalize” while the signature is already checked.
When `actionableStage` is `implementation`, offer “Finish implementation”.
The corresponding `work-queue` entry carries that action in `nextStep`.
Use `status <label>` for the individual standings.

Use `lake exe vbp query realizations <label>` and `why-not-complete <label>` for
realization/link requirement results, and `lake exe vbp query diagnostics` for
site-wide failed selections and source diagnostics. It replaces the former aggregate `verdict`, `complete`,
`statementComplete`, `proofComplete` and `declarations` fields.
`asOf: "captured-build"` means the answer describes the last generation;
`"uncaptured"` means no assessment was supplied. Query does not recheck sources.
Rebuild current sources before treating a persisted capture as current.
The graph runtime consumes the graph's exported `actionableStage` rather
than reconstructing readiness from status colors.

The Lean resolver matches canonical and authored labels. A statement lookup
can fall back to external markup if it has no block statement.
An ordinary external directive has `provedStatus: null` in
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
