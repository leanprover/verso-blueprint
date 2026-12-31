# Blueprint Design Rationale

This document records the current architecture boundaries and the reasons the
Blueprint implementation is shaped the way it is.

It is intentionally not:

- the user-facing reference for options and rendering details
- the maintainer workflow guide
- the change backlog

Those responsibilities live in
[`MANUAL.md`](./MANUAL.md),
[`API.md`](./API.md),
[`MAINTAINER_GUIDE.md`](./MAINTAINER_GUIDE.md), and
[`ROADMAP.md`](./ROADMAP.md).

## Architecture Snapshot

### Canonical Semantic Source

Blueprint's core semantic model is a database of hybrid informal/formal
objects, each identified by a global label.

A labeled object may carry the informal statement or proof text, ownership and
group metadata, and links to formal material such as inline Lean code,
attributed compiled declarations, or external `(lean := "...")` references.

That database lives in `Environment.State`. Each label's persisted input is its
`NodeRegistrations` in `Environment.State.nodeRegistrations`; the compiled node
information, `Data.NodeInventory`, lives in `Environment.State.inventory` and is
reassembled from those registrations on import. Companion group and author
metadata live in the same environment state. Elaboration and compilation are responsible for recording
the object-level facts and persisting them through Lean's compiled environment
data (oleans), rather than trying to precompute whole-site presentation.

An open directive keeps its metadata and uses in `Environment.DirectiveDraft`
until admission. A registered source takes its project and language from the
document key. Prose carries one typed Manual body and its original source
syntax. The body feeds placement and previews, while the syntax locates the
authored bytes for capture. Docstring ownership belongs to prose, and a fence
selection belongs to its text or markup payload.

Later, the generator binary re-enters that persisted state during Verso
traversal and assembles the final rendered metadata in document context.
Traversal resolves numbering, hrefs, cross-page references, previews, and
other relationships that depend on the whole rendered site rather than one
compiled object in isolation.

That boundary is deliberate. The environment answers "what is this informal
object, and what local formal/informal data belongs to it?" The
traversal/rendering pass answers "how do these objects sit inside this rendered
site?" Rendering and UI layers are expected to project from those two stages
rather than invent parallel sources of truth.

### Blueprint Identity and Original-Source Identity

Blueprint labels and traversal-generated heading numbers identify nodes inside
the Blueprint site. They must remain independent of identities inherited from
an original TeX, PDF, or text source. A source span may therefore record a
stable source-native `anchor` and a human-facing `citation` either alongside
physical page, text, or PDF locations or, for an anchor-only span, instead of
them. For example, a node generated as `Lemma 2.2` can point to `itm:ib-first`
and display `source: Lemma 2.1(1)` without changing its graph key,
cross-references, or intrinsic numbering.

The source anchor, qualified by its document id, is machine identity within the
site; the citation is presentation, never a join key. Repeated anchors across
documents are distinct, while several regions within a document may share an
anchor or citation. Neither field is reconstructed from visible prose, and
neither is used as a substitute for the
Blueprint node label. This is particularly important for Blueprints generated
from TeX, where definitions or split list items may consume different
Blueprint counters than the source theorem environment.

### Command Split

Command modules are split by concern:

- `VersoBlueprint/Graph.lean` owns the semantic and finalized graph types,
  materialization, DOT rendering helpers, and graph-view variant construction
  used by page graphs and compact widgets
- `VersoBlueprint/GraphApi.lean` owns the traversal/cache-facing API for
  storing semantic graph data and finalizing it against completed traversal
  state
- `VersoBlueprint/Commands/Graph.lean`
- `VersoBlueprint/Commands/Summary.lean`
- `VersoBlueprint/Commands/Progress.lean`
- `VersoBlueprint/Commands/Bibliography.lean`
- command debug option in `VersoBlueprint/Commands/Common.lean` and site-only
  command CSS and lightweight asset-bundle plumbing in
  `VersoBlueprint/Commands/Assets.lean`
- the Lean `DomM` page UI engine in `VersoBlueprintVir/PageUi/` (`Dom`,
  `Placement`, `Surface`, `InlinePreview`, `RelationPanel`, `Template`,
  `TypedPopup`, and `PageUi.lean`), lazily booted on first interaction by
  `VersoBlueprint/Commands/page-ui-vir.mjs`
- shared graph-data and preview browser helpers in
  `VersoBlueprint/blueprint-{graph,preview}-core.mjs`,
  `blueprint-page-runtime.mjs`, and `blueprint-widget-host.mjs`.
  `blueprint-api-types.mjs` describes the graph adapter for type checking.
  The private manifest schema comes from Lean. Test its projections with the
  generated schema, CLI and browser readers so a handwritten fixture cannot
  drift independently of the data it describes.
- private runtime and VIR host modules under `VersoBlueprint/Commands/`
  (`preview-runtime-{base,data,hydration}.mjs`,
  `page-ui-vir.mjs`, `blueprint-{graphviz-bundle,react-host,vir-client}.mjs`,
  `blueprint-graphviz-bundle.LICENSES.txt`, `graph.mjs`, `graph-runtime-core.mjs`)

Informal-block support is split across focused submodules under `Informal/Block/`:

- `Informal/Block.lean` and `Informal/Block/{Config,Model,Traversal,Splice,Render,SiteRender}.lean`:
  statement/proof directive parsing, model options, traversal, splicing,
  HTML rendering, and the site `@[block_extension]` descriptor
- `Informal/Block/{Assets,Common,Store,RelatedPanel}.lean`:
  block CSS, shared block/code types, stored-block lookup/numbering, and
  relation-panel emission
- `Informal/MetadataView.lean`:
  shared metadata presentation policy used by block rendering and summary
  badges
- `VersoBlueprintVir/PageUi/RelationPanel.lean`:
  Lean `DomM` relation-panel preview binding (`uses`, `used by`, and group panels)

Shared preview and rendering helpers live in `VersoBlueprint/Lib/`, notably:

- `HoverRender.lean`
- `PreviewSource.lean`

Shared and feature-specific browser assets are written as ESM source modules
(regular Manual pages receive `blueprint-page-runtime.mjs` + support modules;
slide decks add `blueprint-slide-runtime.mjs`; per-command CSS overlays stay
beside their commands in `Commands/{graph,summary,bibliography}.css`).

### Lake Library Split

The package splits authoring, Infoview widgets, site generation, embedded page
assets, proof-only laws, and the `vbp` CLI into separate Lake libraries with
disjoint asset `needs` and single-root plugin targets:

- `VersoBlueprintAuthoring` (`VersoBlueprint.Authoring`): directives,
  attributes, AST constructors, expanders, Lean code blocks, macros, math
  linting, and read-only manifest/data models (`PreviewManifest.Data`,
  `PreviewManifest.Index`, `needs := #[mathLintWorkerJs, lakeConfigReader]`;
  zero page CSS/JS `needs` and zero `Widget`, `Site`, `*Laws`, or `Lake.*`
  imports)
- `VersoBlueprintWidget` (`VersoBlueprint.Widget`): Infoview widget host
  (`needs := #[widgetHostJs]`; zero page asset or `Site` imports)
- `VersoBlueprint` (`VersoBlueprint`): default chapter facade re-exporting
  `VersoBlueprint.Authoring` and `VersoBlueprint.Widget` with zero extra `needs`
- `VersoBlueprintCliSupport` (`VersoBlueprint.CliSupport`): shared output
  transactions (`OutputTransaction*`), CLI option parsing
  (`PreviewManifest.Cli`, `Informal.ExternalMarkupRender.Config`), and package
  target records (`Rosetta.PackageTarget`) used by `VersoBlueprintSite` and
  `vbp` without coupling authoring, widgets, or user chapters to CLI/transaction
  edits
- `VersoBlueprintSite` (`VersoBlueprint.Site`): all Manual `@[block_extension]`
  and `@[inline_extension]` descriptors, site traversal, manifest/cache
  emission, site-only inline page JS/CSS and renderers (`PageBehavior`,
  `Commands/Assets`, `Rust`, `ForeignCode/Render`, `Macros/Render`,
  `ExternalDeclRender/Render`, `DeclSnippet/Render`), `buildSite` /
  `blueprintMain`, and `#blueprint_build` (zero asset `needs`)
- `VersoBlueprintSiteAssets` (`VersoBlueprint.Site.Assets`): narrow single-root
  plugin owning only the 4 leaf embedded-asset modules (`Site.Assets`,
  `Site.BrowserAssets`, `Site.EmbeddedAssets`, `Commands.GraphvizBundle`) with
  `needs := #[embeddedBlueprintAssets, blueprintMathJs]`, isolating page asset
  rebuilds away from non-asset site modules
- `VersoBlueprintLaws`: non-default, non-precompiled library isolating all
  proof-only `*Laws.lean` modules out of production plugins
- `VersoBlueprintLakeWorkspace` (`LakeWorkspace`, `Vbp`, `VbpMain`): `vbp` CLI
  depending on `VersoBlueprintAuthoring`, `VersoBlueprintCliSupport`, and `Lake`
  without pulling in `Widget` or `Site`

Because page assets live in `VersoBlueprintSiteAssets` and HTML/TeX descriptors
plus inline page behavior live strictly in `VersoBlueprintSite`, editing browser
JS/CSS assets or site renderers does not rebuild `VersoBlueprintAuthoring`,
`VersoBlueprintWidget`, `VersoBlueprint`, `VersoBlueprintCliSupport`, `vbp`, or
user Blueprint chapters.

Browser asset composition is intentionally separate from physical emission.
`Informal.Commands.BlueprintAssetBundle` in `Commands/Assets.lean` records the
ordered CSS and any feature-local JavaScript fragments needed by a Blueprint
feature. At Manual emission, `withBlueprintCascade` removes only the marked
Blueprint sheets from Verso's unordered inline set. It sorts them by rank
and content and links one shared stylesheet after the remaining inline rules
and before project head entries. Keep these sheets self-contained because
relative URLs in a file resolve against its own directory. Only the layout being emitted
gets the updated asset set. Manual pages load JavaScript
through the generated ESM page runtime. Slides load runtime
JavaScript through the generated ESM slide runtime. Harness tests discover
browser `include_str` references directly from the Lean source and verify that
the corresponding Lake inputs and library-level `needs` declarations cover
them. These tests are not the semantic source of asset ordering; the Lean
bundles remain authoritative for composition.

Maintainer builds share only Lake's content-addressed, toolchain-scoped artifact
cache. Project and worktree `.lake` directories remain private. Supported
generator entry points consume cache artifact paths through Lake, so the shared
cache defaults to `LAKE_RESTORE_ARTIFACTS=false` rather than copying artifacts
back into canonical build directories.

Elaboration-time MathLint resources use the same declared-input discipline but
are not emitted browser assets. Blueprint embeds its Node worker in
`VersoBlueprint.MathLint` and imports Verso's public embedded KaTeX string, so
linting never infers a package root from source or `.olean` locations.

## Rendering Clients

The same Blueprint object data is consumed in three broad ways:

1. local chapter content:
   inline references, informal blocks, and attached code snippets
2. global overview pages:
   graphs, summaries, and bibliography-style rollups
3. interactive clients:
   previews, widgets, and other runtime surfaces

This split is why one-source-of-truth pressure matters so much: local blocks,
global pages, and runtime widgets all need to agree on the same semantics while
projecting them differently.

## Blueprint Data Workflow

Blueprint has one semantic authoring model, but it deliberately crosses several
phase boundaries before a generated site is interactive. Each boundary exists
because the next phase owns facts that the previous phase cannot know yet:
compiled Lean elaboration owns local object semantics, Verso traversal owns
site-local anchors and numbering, preview-data emission owns whole-site cache
artifacts, and browser JavaScript owns interaction and hydration.

The current workflow is:

```mermaid
flowchart TD
  source["Blueprint source modules<br/>informal directives, Lean code, citations, groups"]
  elab["Lean / Verso elaboration<br/>directive parsing and local semantic registration"]
  env["Environment.State<br/>persisted Blueprint source and authoring records"]
  capture["Realizations.Capture<br/>collect source facts and check declarations"]
  assess["Realizations.Elaboration<br/>derive obligations, admit and bind evidence"]
  policies["Configured policies"]
  traverse["Verso traversal<br/>numbering, hrefs, anchors, local preview blocks"]
  indexes["TraversalIndex domains<br/>Nodes, InlineCode, ForeignInlineCode,<br/>TraversalPreviews, LeanCodePreviews,<br/>citations, external-decl anchors"]
  render["HTML page rendering<br/>manual pages, graph, summary, bibliography"]
  manifest["PreviewManifest extra step<br/>semantic manifest and rendered-fragment cache"]
  artifacts["Generated artifacts<br/>HTML pages, assets, -verso-docs.json,<br/>blueprint-manifest.json, blueprint-html-cache.json"]
  browser["Browser runtime<br/>blueprint-page-runtime<br/>graph/summary/block JS"]
  consumers["External/custom consumers<br/>Slides, audit views, dashboards, custom wrappers"]

  source --> elab
  elab --> env
  env --> traverse
  env --> capture
  capture --> assess
  policies --> assess
  assess --> render
  traverse --> indexes
  indexes --> render
  indexes --> manifest
  render --> artifacts
  manifest --> artifacts
  artifacts --> browser
  artifacts --> consumers
  browser --> consumers
```

The same flow can be read as four contracts:

1. **Elaboration to environment.**
   Source directives, inline Lean blocks, `@[blueprint]` attributes with
   declaration-name or explicit labels,
   external `(lean := "...")` references, group declarations, author
   declarations, citations, and metadata are elaborated into
   `Informal.Environment.State`. This is the canonical semantic store for
   Blueprint-owned facts. It is persisted through Lean environment extensions
   and imported through compiled oleans, so downstream modules see one merged
   object database. Attribute registration also writes a small per-module
   catalog of distinct labels that preserves first application order. The node
   itself remains the single source of truth for associated Lean declarations.
   This is the ownership and ordering source for `{includeBlueprintModule}`;
   the include path does not infer chapters by sorting labels or reparsing Lean
   source.

   Blueprint's existing environment extension persists the authored source
   inventory and producer records in compiled modules. `Data.NodeInventory` now stores
   keyed source destinations, scoped uses, and typed native associations rather
   than fixed statement/proof slots. Normal attributes and directives enroll
   their sources through this path automatically. A logical project option
   supplies stable source identity; explicit authoring modules use
   `Realizations.Authoring.configureProject` before staging independently authored
   realizations or expected propositions. Configuration sets identity; it is
   not a switch that enables ordinary enrollment.

   Import and local contribution remain one transaction boundary. Producer
   records retain their full identity and provenance through import. The
   collector rejects conflicting source destinations, identities, or semantic
   metadata with diagnostics rather than retaining an arrival-dependent prefix.
   Authored attachments are raw records in the same extension, not a second
   persistent store. No imported record carries a validation result, admitted
   registry, or proof evidence.

   A consumer calls `Realizations.Assessment.run` after the owning modules have
   been built. Capture collects the complete ordinary and authored input,
   performs current Lean checks and returns replayable facts. Pure elaboration
   generates the native, expected-proof, translation and dependency contracts.
   Admission binds fresh observations to that exact model. A structural or import
   failure returns no partial snapshot. Graphs, summaries, headings and CLI status queries use
   `Snapshot.assessmentFor`; retained display snapshots are inventory only.
   `NodeInventory.proseView`, `usesOn`, and `nativeRefsOn` are derived presentation
   helpers, not alternate semantic storage or completion authority.

   Capture takes Lean declarations and docstrings from the loaded compiled
   artifacts. The owning module also retains the authored bodies of Verso
   directives and Rust and markup fences at elaboration time. Rebuilding that
   module updates those selections. Only explicitly authored external files
   use the disk provider. Recorded source ranges support presentation.

   Pure `Validation` and `Translations` functions check contract shape, subject,
   content binding and observation suitability. They do not authenticate who
   supplied an observation or run a checker. The native capture path runs Lean's
   provider, which checks the actual declaration and—when an independent
   expectation is present—elaborates and kernel-checks that closed proposition,
   checks definitional equality with the witness type, then checks native proof
   completeness. The independently authored expectation is not inferred from
   the witness or prose. Docstring presence alone does not create a review or
   correspondence requirement.

   The completion view keeps separate results for the declaration's own native
   statement and body checks, explicit requirements, and selected Blueprint
   dependencies. Ordinary dependency edges select the target declaration's
   existing native proof requirement; projects need not create a duplicate
   proof specification. A passing local proof can therefore coexist with an
   unfinished dependency or correspondence. Prose assessment is optional unless
   an explicit review requirement is authored. Resolution failures remain
   visible as diagnostics, not fabricated proof outcomes.

   Review bindings explicitly select statement or implementation content.
   Statement identity follows types and computational dependencies, excluding
   proof bodies; implementation identity also includes the selected declaration's
   own body. Prerequisite completion remains a separate gate, so a proof becoming
   admitted preserves its statement review without completing a proof-dependent
   claim. Authored prose, foreign sources and compiled Markdown docstrings bind
   their selected text. Compiled Verso docstrings bind a structural encoding of the
   elaborated tree and its supported extension payloads. Capture can verify an
   adopted docstring for display even when its canonical content is unavailable.
   In that case, the visible prose cannot discharge a review requirement.
   The [freshness contract](design/REALIZATIONS_AND_TRANSLATIONS.md#bindings-and-prerequisites)
   specifies exact scope, structural-equality limits and binding migration.

   SHA-256 Merkle fingerprints are freshness descriptors, not proof certificates
   or provider authentication. Native checks run afresh. Memoization is local to
   one immutable capture environment; no proof-success cache or historical receipt
   store is persisted. Compiler version strings and provider implementation bytes
   are not mathematical review content.

2. **Environment to traversal.**
   After importing the project's `<Lib>.Blueprint` (default) or `<Lib>.Site`
   (custom) module, `#blueprint_build` captures the `RenderModel` and Lake's
   source selection in a `BlueprintCapture`. It then invokes `SiteBuild`
   directly in `IO` without JSON round-tripping or carrying a Lean environment
   into the site's library modules. The model initializes Verso's traversal
   state through a standard extension initializer, before visiting any chapter,
   title, or nested block.

   Compiled chapters contain labels and `BlockOccurrence` records. Bodies,
   authored source references, source locations, folding and numbering policies
   remain local to each occurrence. Node semantics come from the initialized registry,
   so later proof or attribute contributions require no AST rewriting and cannot
   leave stale semantic copies inside an earlier chapter or inline reference.

   `RenderNode` is shared by capture and the canonical `TraversalIndex.Nodes`
   store. Traversal enriches it with its canonical occurrence and anchor ids.
   The temporary `BlockData` view combines the shared semantics with a requested
   occurrence; it is not separately persisted. Numbering and statement/proof
   occurrence selection remain traversal responsibilities. Captured nodes without
   a rendered occurrence keep their authored labels as preview titles rather than
   acquiring synthetic numbered headings. The model's captured
   graph and summary live in `RenderOverviews`, and custom overview blocks can
   select their own explicitly supplied data. Graph occurrences store only their
   selection and options, resolving the shared project topology at finalization.
   Overview commands do not build and discard a second project model.

   `RenderingResolution` supplies pure queries over these stores. `occurrence`
   resolves a requested placement for HTML or TeX, preserving its source and
   folding settings while reusing document numbering. `canonical` resolves the
   node with the selected source provenance and reports missing or malformed
   captures explicitly. `reference` and `referenceOfData` share title and target
   policy between inline references and manifest entries; the latter reuses semantic
   metadata from either occurrence or canonical resolution in the same state.
   It obtains reference numbering and the ordinary-reference facet from stored node
   presentation, so an arbitrary page occurrence cannot change a canonical link's title. An explicit facet selects only its own title,
   target, and preview; it never borrows another facet's content. An ordinary
   node reference follows the canonical target and preview. Preview keys remain
   candidates until artifact finalization. `referenceOrLabel` explicitly retains
   label fallback for optional relation targets; authored references use checked
   lookup during traversal and HTML/TeX rendering.
   These queries do not mutate stores, select new bodies, or finalize resources.
   Preview consumers retain the complete selected `PreviewCache.Entry`, keeping
   body, target, and provenance together.

   `RenderingResolution.Facet` pairs that complete selected entry with checked
   node metadata. `facetByKey?` distinguishes absence from malformed content or
   mismatched identity; `facet` also serves bulk consumers that already decoded
   an entry. Grafts and manifest generation share these queries, along with
   included code-panel lookup and panel-local declaration facts. A manifest
   shell is projected from the resolved pair; missing required semantics no
   longer become default metadata. This view is transient and adds no persisted
   schema, store, or finalization pass.
   `CodePanel` similarly pairs included code-preview content with checked facts.
   Both live grafts and exports validate storage/payload identity; inline panels
   also require the matching block metadata and owner. Missing or malformed
   required panel facts are diagnostics, never an empty successful projection.
   Panel discovery deduplicates keys before rendering. Equal HTML does not make
   different panel identities interchangeable, and blank output is handled
   separately from identity and semantic resolution.

   Export prepares a private ordered map of resolved facets once per invocation.
   Failed entries retain a rejection marker so markup fallback cannot reinterpret
   them as absent content. Preview emission, code-source attribution and source
   validation share the admitted entries, avoiding repeated whole-domain body
   decoding and duplicate malformed-entry diagnostics. This collection belongs to
   one export call; it is neither persisted nor a checked-document certificate.

   Each selected statement/proof occurrence owns its body, target, Lean source
   location and original-source provenance in `TraversalPreviews`. A nonempty
   body replaces a placeholder. Later passes refresh only the selected writer.
   Node links and public cross-references follow the selected body target
   while numbering remains stable.

   For authored Verso prose, the directive carries its registered realization
   key and document selection into traversal. The selected preview keeps this
   pair in `bodySource`. Two selections may share text, and one node may have
   several statements or proofs. Neither the digest nor the label identifies
   the source of a particular preview. This internal association alone cannot
   establish which bodies were published on a page.

   Preview bodies, inline code panels, citations, and runtime assets retain their
   dedicated traversal stores. Together with the node registry, these form the
   completed state passed to page rendering and manifest construction through
   `PreparedRendererState`. `BlockMetadata` supplies the portable fields shared
   with manifest entries, avoiding parallel field lists and preserving owner and
   PR-link metadata. JSON schema generation flattens inherited fields using the
   same field enumeration as Lean's derived JSON instances.

   Captured summaries cover the selected project. Graph and relation
   enumeration distinguish rendered occurrences from other
   captured nodes. An empty model is an empty rendering context, not a bypass
   for stale chapter metadata. See [the API guide](API.md) for direct traversal
   and synthetic-renderer usage.

   An imported attribute-backed node has no source block of its own.
   `Attribute.Placement` constructs an explicit plan containing the graft
   selection, optional statement occurrence, and presentation overrides.
   One visible graft owns the plan's emitted destinations and resolves semantics
   from the captured `RenderModel`. It uses the shared traversal registration
   and renderer, but registers code destinations only when it displays code.
   Declaration navigation prefers the selected statement's row when available,
   otherwise a visible code placement; compact placements cannot claim code
   destinations. Selected facet previews retain their own folding defaults,
   separately from node numbering and placement overrides. Persisted
   provider-module proof bodies are not yet projected into proof-facet traversal
   entries.
   `{includeBlueprintModule}` builds a real Verso part by applying that same
   placement operation to every entry in one imported module's ordered catalog.
   Catalog lookup selects exact-module attribute applications, not exclusive
   prose ownership. A selected label renders its complete merged node, including
   sibling contributions available in the captured model.
   Statement payloads that already contain elaborated Manual blocks are
   reconstructed through Manual's typed JSON instances. This is a localized
   value-quotation bridge, not a second persisted body schema and not a
   synthetic document elaboration pass. Reconstruction is validated at consuming
   elaboration: malformed JSON reports a diagnostic instead of becoming prose.

3. **Traversal to generated artifacts.**
   Page rendering and preview-data emission both consume the traversal state.
   HTML pages get the visible document, graph, summary, bibliography, inline
   preview triggers, and feature-specific assets. The Blueprint preview-data
   extra step emits structured files under `-verso-data/`:
   `blueprint-manifest.json` (semantic preview entries, node catalog, frontier,
   and metadata), revisioned `bodies/` and `snippets/` chunk stores (typed prose
   and highlighted Lean), `vir/` runtime packs, and `blueprint-html-cache.json`
   (opaque rendered fragments plus hover side data for non-typed entries only).

4. **Artifacts and runtime.**
   Browser code should treat the generated artifacts as immutable inputs. Page
   markup carries canonical lookup keys and lightweight data attributes.
   Generated pages and slides start a private preview context via
   `blueprint-page-runtime.mjs` and `blueprint-slide-runtime.mjs`. It owns
   the configured loaders, caches, TeX prelude and hydration options.
   The page bridge closes over that context. Offline tools use Lean readers
   or the CLI. Keep generator, runtime and artifacts on the same revision.

### Normalization and query boundaries

For a fixed project revision, **store each fact with the smallest identity
that determines it**. Record what can vary independently. A reference
carries the key and facts specific to the relationship, including meaningful
order and multiplicity. Resolve shared attributes through the key. For
example, a citation owns its intent. Its destination owns the canonical
title. A local caption belongs to that occurrence.

Keep identity, content and requested work separate. Two proofs of the same
statement can cite the same lemma and select identical bytes. Each can have
its own dependencies and approvals. Sharing bytes is safe. Merging subjects
by content would change what the user asked to review.

**Before compressing a repeated fact, establish whether it needs to exist
at that multiplicity in the semantic model.** Ask what can change for one
occurrence while the others stay fixed. For example, several declarations
can share a realization's authored dependency selection while each has its own
evidence and result. Compute the selection at its owner and preserve each
declaration's independent checks. Then measure what still repeats in the
saved representation. A reader must be able to resolve references without
reconstructing the policy that selected them.

* **Construction establishes meaning.** Give distinct capabilities to
  intermediate and finalized values. An unanswered query cannot silently
  become an empty answer. Keep derived indexes local to one immutable input
  and reuse them for a batch. A consumer cannot supply a replacement verdict
  alongside its inputs.
* **Persist decisions once.** Generate a portable projection when an offline
  reader lacks the observations or the evaluator. Derive consumer views from
  it. Record any additional materialization, its owner and the independent
  use case in [Workflow Sources Of Truth](#workflow-sources-of-truth).
  Check agreement with the owner's projection. A reader checks the
  invariants needed by its supported operations without rerunning policy.
* **Test growth where it originates.** Add more references to one long
  title. Edge counts should grow while the destination record stays unique.
  Add an independent proof and expect a new subject even if the bytes stay
  the same. Compare live and copied-site queries by exact key, ownership,
  order and multiplicity. Measure raw and compressed sizes separately for
  generator input, saved data and page assets. Repeated bytes alone cannot
  establish that two facts have the same meaning.

### Workflow Sources Of Truth

Each fact has one owning phase. Later phases project from that owner.
A fact also has one stored form in generated data. Any other form
of the same fact is derived when it is read, or appears in the list of
intentional projections below with the reason it exists. A change that adds
or moves an owning phase, a persisted record family or a deliberate second form
updates this table in the same PR. The table lists record families. Lean types
define their fields. The [manifest inventory](MAINTAINER_GUIDE.md#inspect-manifest-field-ownership)
traces JSON properties back to Lean declarations, including inherited fields.
The [Duplication](../AGENTS.md#duplication) rules in `AGENTS.md` say how changes
are checked against it. Known duplicate forms that still await removal are
listed under Data Model and Status Semantics in the [roadmap](ROADMAP.md).

| Fact family | Owner | Stored as | Main consumers |
| --- | --- | --- | --- |
| Curated test site selection | `#test_blueprint` owns the capture point. `TestBlueprintRegistryMeta` owns catalog descriptions. | Test modules export the slug and owning module. `TestBlueprintRegistryCoverage` joins these with the catalog for one harness run. The selected render model stays in memory. | Test site generation and browser fixtures |
| Blueprint labels, node kind, declared dependencies, parent/group, owner, tags, priority, effort, PR URL, issue URL | Elaboration | `Environment.State.inventory` compiled nodes; captured `RenderNode` records for rendering | traversal, graph, summary, manifest construction |
| Inferred Lean dependencies | The resolver observes the contributing declaration, its role, the reached declaration and its attached base after site exclusions. | Only inference recipes persist in the environment. Assessment selects contracts for each contributing declaration, including siblings. Saved requirement prerequisites retain that scope. Visible uses group the selected targets by source role and destination and omit internal arrows. | Native contract selection and the conceptual graph |
| Visible dependencies | Assessment selects the visible uses. `Relation.byTarget` groups effective references by authored destination and retains metadata per facet. | Exact uses in `File.frontier.uses`. Graph and saved-site panels project these in memory. Occurrence `statementUses` and `proofUses` retain the block renderer’s per-axis inputs. Page and slide markup carries the rows needed to open its own panels. | Graph edges and neighborhoods, traversal panels, summary counts, saved-site queries |
| Relation and requirement identities | Authors name their own relations and checks. Policy expansion selects the active owner and generates obligation and review keys. A generated key names its obligation. Only authored overrides require a separate association. | `TranslationKey` and `RequirementKey` in the registry and captured site. Only `Validation.BindingEncoding` projects identities into the v6 hash domain. | retirement, approvals, completion, frontier actions, display joins |
| Attribute-module ownership and first-application order | Attribute elaboration | `Environment.State.blueprintAttributeLabelsByModule`; node semantics remain in `Environment.State.inventory` | `{includeBlueprintModule}`, exact-module diagnostics |
| Group and author declarations | Elaboration | `Environment.State.groups` and `Environment.State.authors` (projected into `RenderModel.authors` and `TraversalIndex.RenderOverviews` for render-time owner resolution) | block rendering, summary, graph/group panels, live progress directives |
| Declared tags | `:::tag` elaboration (`Environment.State.tags`) | Normalized tag IDs and optional descriptions in `Environment.State.tags`, projected into `RenderModel.tags` → `TraversalIndex.RenderOverviews` (`tags`, read with `required`) → `PreviewManifest.File.tags`. Nodes store normalized tag IDs only, never descriptions. | node elaboration, capture validation, tag chip tooltips, `vbp query tags`, live progress directives, CLI filters |
| Inline Lean and foreign attachments | Capture owns inline Lean proof status (`RenderNode.literateDeclarations`); elaboration plus traversal own block placement, declaration names, and code-panel indexes; `SourceLocationResult.reconcilePathForModule` owns module-relative path reconciliation | semantic code refs in environment; block-local identity (`InlineCodeData` without `provedStatus`) in compiled blocks; render-time code-panel indexes in `TraversalIndex.InlineCode` and `TraversalIndex.ForeignInlineCode` (capture finalization caches `(module?, path)` reconciliation only for that capture run) | block renderers, code panels, manifest entries |
| Module source ownership | Lake selects each project import when preparing the wrapper. Lean supplies toolchain modules. | Temporary directory groups passed to the wrapper and indexed by module in `BlueprintCapture`. Discarded after rendering. | Declaration links, inline locations and prose previews |
| External Lean declaration snapshots | Chapter elaboration resolves a written name once and records the selected declaration, owner and ranges when available. Capture projects unresolved requests onto their authored role in `Realization.unresolved`. They block that role and never schedule native checks. For selected declarations, `NativeSource` checks the canonical name and recorded provenance against the checked environment. Capture assesses proof status and resolves source locations. | `ExternalRef` owns the written request and its optional `DeclarationBinding`. Only the binding has a canonical name, kind, provenance, source locations and proof evidence. Snapshot merging uses exact Lean names and distinguishes an unbound spelling from a selection. The summary derives missing rows from the role and any failed source lookups. Only selected names contribute entries to the facet check table or declaration links. Each capture owns its temporary range and link tables. | block renderers, code-summary badges, summary, graph, manifest |
| Numbering, hrefs, anchors, preview keys, and placement folding policy | Traversal for each HTML layout | In-memory `TraverseState` and `TraversalIndex` domains in the checked `HtmlDocument`. Emission projects the fields needed by site readers into the manifest and pages. | page rendering, preview manifest, browser triggers |
| Statement/proof preview source blocks | Directive registration identifies authored prose. Traversal selects the occurrence. | `TraversalIndex.TraversalPreviews` stores the selected `PreviewCache.Entry` with its optional `bodySource` from `BlockOccurrence`. | manifest/cache emission, same-document manual grafts |
| Summary metadata | Captured nodes own PR links, owners, effort and tags. The definition and theorem-like indexes select labels and supply declaration links. | The renderer reads metadata once per selected entry in label order and derives counts from the resulting rows. | Linked PRs, Missing owner, Missing effort and Untagged |
| Site progress rollups and ready-action queue | `Informal.Progress.computeRollup` and `Informal.Progress.NodeFilter` own progress counts (keyed by canonical owner ID), exact ready actions (`finish-native` requirement keys, `create-target` keys), and filter matching over `(entries, frontier)`. | Derived in memory on demand with no second stored copy: from `PreviewManifest.File.nodes` + `File.frontier` for CLI queries, and from `TraversalIndex.Nodes` + `Frontier.Snapshot` via `TraversalIndex.Progress.buildFromState` (shared read-only across one finalized HTML emit via `TraversalIndex.Progress.Session`, never persisted). | `vbp query stats`, `vbp query labels`, `vbp query work-queue`, `blueprint_summary` owner/tag rollups, `{blueprint_count}`, `{blueprint_list}` |
| Public graph data | Elaboration plus completed traversal | shared captured `Informal.Graph.GraphModel` plus occurrence label selection/options in `TraversalIndex.Graphs`, then finalized once through `Informal.GraphApi.finishData` into private-constructor `GraphData`, after the artifact index has resolved each node's default preview | graph command rendering, browser runtime, custom graph consumers |
| Lean code preview fragments | Traversal | `TraversalIndex.LeanCodePreviews` | Lean links, manifest/cache emission |
| Project TeX macros | `RenderModel.projectTexPrelude` | `PreviewManifest.File.texPrelude` for detached consumers. Static pages and Slides inline the prelude so math renders without a manifest fetch. | KaTeX in pages, previews and Slides |
| Formula rendering and project macro precedence | `Commands/preview-runtime-hydration.mjs` | Bundled into the standalone Manual script and React hosts so each can load independently | static pages, hydrated previews, Cast and Infoview |
| Rendered preview bodies | Preview-data emission | `blueprint-html-cache.json` | browser runtime, Slides, custom generated consumers |
| Semantic preview/catalog entries | Preview-data emission | `blueprint-manifest.json` | browser runtime, Slides, audit/custom UIs |
| Included node rows | Preview-data emission | `PreviewManifest.File.nodes` (`NodeRow`) | CLI queries and status |
| Ordinary links and popups | Traversal chooses the link. Resource finalization selects an available popup independently. Native generation and saved-site reads check that each default targets a node and is unique per canonical label. | Primary or bodyless occurrence, with `NodeRow.reference?` for exceptional links. `Entry.defaultPreview` selects the popup. `File.offsiteOrder` places referenced off-site labels in traversal order. | `Index.panels`, `File.toGraphModel`, CLI, grafts and slides |
| Group catalog | Preview-data emission collects the groups named by included nodes. A declaration supplies the title when present. | `File.groups` (`Relation.GroupMetadata`) holds group facts. The occurrence’s `parent` determines membership in site order. | Graph, CLI, grafts and slides |
| Translation policy selection | `Environment.configuredPolicies` supplies the candidate project to `Policies.effective` when `standardPolicy` is enabled. | The resolver validates and normalizes authored and standard rules before deduplication. Only authored rules travel with their module. | Configured assessment and rendering. Pure replay supplies extra rules explicitly. |
| Realization, requirement and relation facts | Registry assessment, exported by `Frontier.records`. Admission checks that each generated relation is recoverable from its obligation and target roles. | `Frontier.Snapshot` in the render model and `File.frontier` in the site, including authored endpoints or generated obligations with their ordered target roles, direct selections, evidence, blockers, and `RequirementRow.binding?` (exported from `Registry.bindingFor` for `.review` contracts with available content only; never read back by capture) | `RealizationDisplay.Index` derives node results, card links (projected once per node into the in-memory `TraversalIndex.CardLinks`), and explanations. Navigation follows semantic endpoints only. `vbp query outstanding`, `why-not-complete`, and `frontier` project `RequirementRow.binding?` so offline reviewers can quote literal bindings. |
| Language views | `RealizationDisplay.Node.views` joins exact endpoint keys to the node’s realizations | Computed on demand | Lean readers and `vbp query realizations` |
| Realization documents | Admission owns the ordered document keys and text. `Frontier.records` derives selections and shared UTF-8 payloads together from that registry. | Path-free selections on realizations and one payload table in the render model; on a site, content-hashed chunks in `-verso-data/documents/` through `realizationDocumentStore`, restricted to included nodes, with one manifest directory entry per digest. The entry repeats the text’s UTF-8 size on purpose, counted from the same bytes when they are packed, so that listing documents opens no chunk | Offline readers read texts from the store. `vbp query realizations` takes sizes from the directory and opens chunks only for `--full` |
| Live requirement references | The ordered table in `Frontier.Snapshot.requirements` determines a position for each unique live key. | The render model and its traversal-state JSON use keys. Only `PreviewManifest.File.encode` substitutes zero-based positions in prerequisites and selected-use requirements. Blockers can refer to retired keys and remain structural. | The manifest reader expands positions to keys before queries or filtering. Review bindings and actions use keys throughout. |
| Original source documents | Preview-data emission from captured source provenance | `PreviewManifest.File.sourceDocuments` (`Informal.Source.Document`) | source panel templates generated by Lean, grafts and native manifest readers |
| Project completion | `Assessment.Snapshot.completionItems` selects requests. `completionWithFrontier` exports counts and unfinished judgments together. | `Frontier.Snapshot` marks selected unfinished judgments on the project records. Coverage and correspondence each store one status shared by display and completion. `File.completion` and node counts also account for satisfied requests that offline readers cannot reconstruct. | CLI status and outstanding pages, the open-work list on each card and the summary's remainder. Cards and remainder group the same fold by `Outstanding.concerns` in the in-memory `TraversalIndex.OpenWork`. The loader reconciles counts against the same fold used for queries. |
| Native declaration checks and semantic fingerprints | Compiled Lean environment and realization capture | Replay observations carry full descriptors. Fresh rendering checks availability and computes descriptors for content selected by durable contracts, then exports outcomes only. | Assessment, review freshness and render model |
| Declaration snippets | `RenderExternalDeclSnippets.ofPayloads` merges chapter payloads into structured chunks. `ChunkStore.packM` assigns the same content-based filenames and locators as for prose and documents. | `-verso-data/snippets/` contains the VIR encoding of the structured chunks. | Native pages and grafts use the finalized site locators and chunks. Standalone rendering keeps the original capture. The browser and deck export read the same records from the site. |
| Typed preview bodies | Preview-data emission | content-hashed chunks in `-verso-data/bodies/`, stored through `previewBodyStore` | browser typed popups, grafts, Slides |
| Manual Blueprint styles | Extensions register marked rules. `withBlueprintCascade` owns their order at emission. | One `-verso-data/blueprint-<digest>.css` per HTML layout with marked rules. Each page links the file at the same cascade position. | Manual pages, including copied sites |
| VIR program and runtime | `VersoBlueprintVir.resources.forSite` | `-verso-data/vir/<content id>.virres` and the runtime directory `-verso-data/vir/<content id>/` | browser runtime |
| Declaration docstring links | `RenderingResolution.referencePresentation` uses the ordinary link from traversal and the selected preview key independently. | `PreviewManifest.finalizeSnippets` resolves the shared capture once per site before publication. It updates the content revision and all locators together. Until Manual accepts a typed rendering context, `PreparedRendererState.withPreviewFiles` projects the selected locators and chunks into `TraverseState` as temporary JSON. | Native pages, post-render steps, Cast, grafts and Slides read the same resolved references as typed prose. |
| Interaction state | Browser runtime | DOM state, plus runtime references for behaviour, React roots and request generations | previews, panels, graph controls, custom wrappers |

Intentional projections, each kept for the reason given:

- Ordinary chips on a prepared Manual page share one `script.bp-relation-table`
  per group, derived from traversal membership and resolved preview keys. Each
  chip carries its own current index. Blocks inside custom wrappers carry a
  self-contained table because a wrapper can discard a child. Manifest-backed
  grafts and Slides project the group catalog into per-chip `bp-relation-entries`
  with selection included so a detached fragment needs no page table.
- The preview artifact index derives a membership set from the final default
  key map once per index. Page rendering and deferred preview selection use
  this in-memory set to avoid scanning the map for every reference.
- Generated manifest entries project traversal state. Detached consumers read
  the manifest, while the generator reads traversal state; see below.
- The rendered-fragment cache holds HTML projections of semantic entries for
  consumers that have no typed renderer yet. It shrinks as typed bodies replace
  it.

This is why Blueprint keeps manifest state and traversal state separate even
when they describe the same object. Traversal state is the live, generator-local
working set. Manifest state is the serialized interchange artifact for
generated consumers. A renderer may project traversal state into manifest-shaped
entries for code reuse, but it should not pretend that generated manifest files
are the traversal source of truth inside the current generator.

Graph topology follows the same ownership rule. Before traversal completes,
`GraphModel.nodes` owns dependency and membership semantics through each node's
`statementUses`, `proofUses`, and `parent`; `groupMetadata` has no child list.
Selection, filtering, and live/disk overlay happen only on this semantic type.
`GraphModel.mergePreferLeft` selects one complete node record per label, and
the traversal cache stores only that model plus render options.

```mermaid
flowchart LR
  environment["Environment.State"] --> model["GraphModel<br/>authoritative nodes + group metadata"]
  model --> cache["Traversal cache<br/>model + options"]
  cache --> finish["GraphApi.finishData"]
  finish --> data["GraphData<br/>derived edges + groups + variants"]
  data --> page["Page JSON"]
  data --> previewRefs["Preview artifact<br/>reference resolution"]
  previewRefs --> manifest["Manifest JSON"]
  page --> consumers["Browser / custom consumers"]
  manifest --> consumers
```

`GraphApi.finishData` is the single traversal-aware semantic-to-public
transition. It enriches the completed traversal model, then delegates to
`GraphModel.finish`, the core materializer that canonicalizes dependencies,
derives deduplicated edges while omitting dangling dependencies, derives group
children while preserving title and declaration metadata, and generates DOT
variants from the same topology.
The `GraphData` constructor is private, so its public edges, children, and
variants form one immutable materialized snapshot rather than another graph
model. JSON decoding validates the same invariant before constructing it.

Site generation waits for the preview artifact index before finishing graph
blocks, and fails if a node's default preview does not resolve
(`PreviewArtifactIndex.resolves`). Nodes and variant lookup entries therefore
share the same key by construction.

Resource construction resolves every reference with
`File.finalizePreviewReferences`, fails on any that should resolve and does
not, and returns `PreviewManifest.Files`, whose private constructor makes
the phase transition concrete. It also resolves retained HTML choices before
serialization. There is no second admission path accepting arbitrary serialized
bodies. A key whose cache body is blank under the browser's whitespace rules
does not count as available.

Generated output is trusted. Every check runs while generation still holds the
data it is about to write, so a failure names its source and stops the build.
An after-the-fact audit of written files would be a second implementation of
the same invariants, and could only find hand edits, which are unsupported.

Reference indexing visits the manifest entries and rendered cache once,
including the body text needed to determine which previews are available.
Graph preparation looks up each selected node's default preview and checks
its availability before constructing variants. It needs no separate pass
over the variant mappings.

The CLI and widget share the typed manifest reader. The catalog and frontier
supply project facts even on pages with no graph blocks. A block selection and
its DOT variants belong to the page that renders them. During generation,
`PreviewManifest.Files.graphs` supplies both deferred blocks and page rendering.
Queries have no reason to reconstruct layout variants.

### Render Path Inventory

There are several Blueprint render callers, but only a few true assembly
layers. The useful split is:

```mermaid
flowchart TD
  manualMain["Manual site generator<br/>Informal.buildSite"]
  versoEmit["Verso Manual HTML emitters<br/>single-page and multi-page output"]
  informalManual["Informal Manual block renderer<br/>Informal.Block.toHtml"]
  commandRenderers["Command/inline renderers<br/>graph, summary, bibliography, math, cite, code"]
  previewPrepare["Prepare resources once<br/>buildPreviewDataFiles"]
  previewExtra["Export prepared resources after pages<br/>emitBlueprintPreviewData"]
  previewFiles["Manifest/cache files<br/>blueprint-manifest.json<br/>blueprint-html-cache.json"]

  attributeEnv["Persistent attribute node/catalog<br/>Environment.State"]
  moduleInclude["Attribute module part command<br/>includeBlueprintModule"]
  attributePlacement["Attribute placement plan<br/>Attribute.Placement"]
  manualGraft["Manual graft command<br/>Graft.renderManualGraftNode"]
  traversalPreview["Checked selected facet and node metadata<br/>RenderingResolution.facetByKey?"]
  manualPreviewHtml["Manual preview-body render<br/>renderManualBlocksHtmlWithStateAndHovers"]

  slideMain["Slide deck generator<br/>Slides.slidesMainWithBlueprintPreviews"]
  slideRender["Slide node render<br/>Slides.Render.renderBlueprintSlideNode"]
  customRender["Custom generated consumer<br/>audit UI, dashboard, wrapper"]
  graftCache["Manifest/cache node render<br/>Graft.renderNodeFromManifestCache"]
  graftContent["Shared node assembly<br/>Graft.renderNodeWithContent"]
  manifestBlock["Manifest-backed block shell<br/>PreviewManifest.BlockRender.renderWithRenderedContent"]
  blockShell["Canonical block shell<br/>Informal.Block.Render.renderInformalBlockModel"]
  browserRuntime["Browser hydration<br/>blueprint-page-runtime<br/>and feature hydrators"]

  manualMain --> previewPrepare
  previewPrepare --> versoEmit
  versoEmit --> informalManual
  versoEmit --> commandRenderers
  versoEmit --> previewExtra
  previewPrepare --> previewExtra
  previewExtra --> previewFiles

  attributeEnv --> moduleInclude
  attributeEnv --> attributePlacement
  moduleInclude --> attributePlacement
  attributePlacement --> manualGraft
  manualGraft --> traversalPreview
  traversalPreview --> manualPreviewHtml
  manualPreviewHtml --> graftContent

  previewFiles --> slideMain
  slideMain --> slideRender
  slideRender --> graftCache
  previewFiles --> customRender
  customRender --> graftCache
  previewFiles --> graftCache
  graftCache --> graftContent
  graftContent --> manifestBlock
  manifestBlock --> blockShell
  informalManual --> blockShell
  previewFiles --> browserRuntime
```

The current paths are:

| Path | Entry point | Data input | Shared assembly point | Output |
| --- | --- | --- | --- | --- |
| Normal Manual site pages | `Informal.buildSite` | `Environment.State` plus `TraverseState` | `Informal.Block.Render.renderInformalBlockModel` for informal blocks; command-specific renderers for graph, summary, and bibliography | generated Manual HTML pages and assets |
| Preview manifest/cache emission | `Informal.PreviewManifest.emitBlueprintPreviewData` via `Informal.buildSite` | checked document and its retained prepared `Files` | resource preparation before pages, paired export after pages | `blueprint-manifest.json`, `blueprint-html-cache.json`, merged hover docs |
| Manual attribute placement | `{blueprint_node}` for an untraversed attribute node, or `{includeBlueprintModule}` for a module catalog | `Attribute.Placement` plan from persistent node/catalog data and statement blocks | `Block.blueprintGraftNode` uses shared traversal registration and rendering with explicit code visibility | one visible occurrence, its traversal entries, and its emitted destinations |
| Manual same-document graft | `Informal.Graft.renderManualGraftNode` through `{blueprint_node}` in Manual | checked selected facet and node metadata from `RenderingResolution`, whether authored directly or attribute-materialized | `Informal.Graft.renderNodeWithContent` | grafted Manual HTML block |
| Slides graft node | `Informal.Slides.slidesMainWithBlueprintPreviews` plus `Informal.Slides.renderBlueprintSlideNode` | serialized manifest/cache files copied from the Blueprint site | `Informal.Graft.renderNodeFromManifestCache` then `renderNodeWithContent` | static slide-node HTML plus slide assets |
| Slides side-by-side wrapper | `VersoSlides.BlockExt.wrap` emitted by `blueprint_side_by_side` in Slides | already rendered child slide blocks | upstream Slides wrapper; child nodes follow the Slides graft-node path | side-by-side slide HTML wrapper |
| External/custom generated consumers | direct calls to `Informal.Graft.renderNodeFromManifestCache` | serialized manifest/cache files | `Informal.Graft.renderNodeFromManifestCache` then `renderNodeWithContent` | consumer-owned HTML wrapper |
| Browser preview/panel hydration | Page and slide runtimes | Private stores | Lean/VIR and verso-cast | Interactive panels |

This inventory is also the answer to "how many render contexts do we have?" for
grafted Blueprint nodes. `VersoBlueprint.Graft.Render` owns the one concrete
manifest/cache render context, `Informal.Graft.RenderContext`. It stores the
manifest index, HTML-cache index, typed body store (`typedBodies`), declaration
snippet lookup (`snippets`), TeX prelude flag (`hasTexPrelude`), optional hover
table (`hovers?`), and error logger. `VersoBlueprint.Slides.Render`
uses that context with slide-specific render configuration. Manual
grafts do not use a manifest render context, because they already have the live
`TraverseState`; they still end at `Informal.Graft.renderNodeWithContent` so the
block shell is assembled the same way.

Traversal-time relation panels read the live `TraverseState` directly: forward
dependencies resolve through the canonical node index, while precomputed
traversal indexes (`RelatedPanelUsedByCache` and
`RelatedPanelGroupMembersCache`) provide reverse dependencies and group members
without rescanning every stored informal block for each rendered panel or
same-document graft. Manifest readers instead derive dependency panels and
group siblings in memory from `File.frontier.uses` and node `parent` links via
`PreviewManifest.Index.panels`.

### Browser Rendering Path Inventory

Pages and slide decks each create one private preview context. The graph,
relation and summary panels share it. The generated data and JS modules
may change together with their Lean producers. Interactive clients use
VIR. The standalone data and preview modules and page cloning have been
retired.

### Node Component Ownership

A rendered Blueprint node is intentionally assembled from a small set of owned
components. When adding or changing node UI, use this table as the duplication
check: a component should have one semantic renderer, with genre- or
browser-specific code limited to configuration, lookup, insertion, or
hydration. This table covers rendering code; the data a node renders has its
owners in [Workflow Sources Of Truth](#workflow-sources-of-truth).

| Component | Single owner | Used by | Duplication status |
| --- | --- | --- | --- |
| Statement caption and display label | `Informal.BlockHeading` | `NodeDisplay.numberedHeading?` for document occurrences and `PreviewManifest.Entry.heading` for manifest entries | `BlockHeading.title` also supplies proof and code panel titles |
| Blueprint inline math, external images and references in Cast | `VersoBlueprint.Vir.Manual.createBlueprintManualRenderers`, with a shared default `CastRenderState` and one per inline panel | declaration docstrings and typed prose bodies | each inline highlighter sends tooltips to a stable portal outside its scrolling body. The page supplies the KaTeX component. Cast owns Markdown token parsing and fallback in those portals. |
| Reference title, link, nested preview and trigger attributes | `RenderingResolution.referencePresentation` reads the node once for the link, heading, status and candidate keys. `ReferencePresentation.resolve` selects a body independently of the link. The heading reuses the destination and stores a label override only for a different public spelling. `ResolvedReference.render` derives the trigger attributes and chooses the link, button or text. | Native HTML, summaries, typed prose and declaration docstrings | Generation selects the preview independently of the link. Both native HTML and Cast supply an element constructor to the same renderer. |
| Bibliography label to Lean declaration | `Cite.bibExt` | `Cite.resolveCitation`, `Cite.allBibEntries` | Each module exports its local bindings. Registration and import check the same label rule. A direct citation reserves its declaration name. Only an explicit attribute lists a work. |
| Citation text and layout | `Cite.CiteInlineData.layout` | native HTML, TeX and typed prose bodies | single layout; each consumer supplies only its text and link nodes |
| Node wrapper, heading, title row, label, body container, and folded/open details shape | `Informal.Block.Render.renderInformalBlockModel` through `renderInformalBlockShell` | normal Manual blocks, manifest/cache rendering, grafted nodes, Slides nodes | single Lean owner |
| Statement metadata panel for owner, effort, priority, tags, PR link, and issue link | `Informal.Block.Render.renderStatementMetadataPanel` fed by `MetadataPresentation` | normal Manual blocks and manifest/cache-backed nodes | single node owner; summary renders separate badge views from the same metadata model |
| Header-extra slot ordering and wrapper classes | `Informal.Block.Render.renderHeaderExtras` | group, uses, used-by, code, and custom extras in normal and manifest-backed nodes | single layout owner |
| Related blocks in generated pages | `Informal.RelatedPanel.Row` in `VersoBlueprintRuntime.Relation` | Manual, Graft and Slides chips, with shared tables for repeated groups | `renderPanel` projects the ordered rows and emits only the chip's current position. The generator and VIR derive the writer and decoder from the same type. The manifest keeps the underlying facet dependencies. |
| Relation selection and badge presentation | `VersoBlueprintVir.PageUi.RelationPanel` | Shared group tables and directly embedded rows | Open on the first other member. A chip never stores a selected row. VIR renders the relation badges. |
| Lean status marks | `Informal.StatusKeyEntry` | Headings, declaration badges, the legend and related blocks | A mark determines its symbol, CSS class and meaning. `Informal.statusKey` orders the legend. The heading owns the extra assessment details. |
| Preview panel DOM and lifetime | `PageUi.Surface.createPreviewPanel` returns the elements used by `createPreviewSurface`. The mounting `DomScope` removes the panel. | Inline, template, relation and graph previews | Each surface registers one close action with the page. Dismissal uses that list even while a panel is detached or waiting on content. |
| Relation popup opening, selection state, and loading/error messages | `VersoBlueprintVir.PageUi.RelationPanel` building its popup with `VersoBlueprintVir.PageUi.Surface` (`createPreviewPanel` / `createPreviewSurface`) on first open | relation chips emitted by normal, grafted, Slides, and custom generated nodes | single Lean `DomM` owner for click/hover opening, pinning, keyboard focus, and dismissal; pure placement/state transitions live in `VersoBlueprint.Runtime.{PopupPlacement,PopupState}` (modules `VersoBlueprintRuntime.{PopupPlacement,PopupState}`) |
| Local code and source previews | `Informal.HoverRender.templatePreviewRoot` pairs one trigger with one sibling template. | Heading code badges, code-panel indicators and provenance chips | `PageUi.Template` delegates to the document and clones only the selected body into one shared panel. Inserting a subtree requires no new binding. |
| Declaration-level Lean status labels, classes, and symbols | `Informal.Data.declarationBadge` and `DeclHeaderBadge` | Summary rows, heading marks and declaration headers in native HTML and Cast | `ProvedStatus.presentation` adds the evidence location to compact summaries. The badge determines the CSS classes and status mark. |
| Code-summary semantics, declaration rows, status marks, and indicators | `Informal.CodeSummary` using `ProvedStatus.presentation` for declaration-status vocabulary | node heading code extra and code-panel summary indicator | single code-summary owner; declaration status presentation is delegated to `ProvedStatus` |
| Companion Lean/external-code panel shell | `Informal.mkCodePanel` | inline Lean panels, external declaration panels, Rust panels, manifest/cache-backed code panels | single panel-shell owner |
| External declaration rows | `Informal.ExternalCode.resolveDeclRow` and `VersoBlueprint.DeclSnippet.DeclRow.render` | Static panels, grafts, Slides and Cast | Resolve a name once to a snippet or a diagnostic. Both destinations render that row, including its fallback text and source link. Only the page supplies permanent anchors and name links. |
| Manifest/cache-backed block shell assembly | `Informal.PreviewManifest.BlockRender.renderWithRenderedContent` | Slides, grafts, and custom generated consumers | single manifest-backed assembly owner; callers only supply config and content |
| Declaration markup | `VersoBlueprint.DeclSnippet.Renderer.render` | Native HTML and Cast previews | The snippet owns signature variants, docstrings and members. The occurrence supplies status and source. Each destination builds its own nodes and owns its token hovers. |
| Graft node lookup, diagnostics, and outer graft attrs | `Informal.Graft.renderNodeFromManifestCache` / `renderNodeWithContent` | Manual grafts, Slides grafts, external generated consumers | single graft owner |
| Browser generated-data URLs | `dataUrl` in `blueprint-graph-core.mjs` | Page stores and graph requests | All requests use the site's data base URL. |
| Browser preview key lookup | `PreviewManifest.sortPreviewRows` at generation and `VersoBlueprint.Vir.Manifest.entry?` at lookup | Direct links, code groups and rendered fragments | The sorted array is the index. The page shares each load and searches in Lean string order. |
| Browser graph data | `blueprint-graph-core.mjs` | Page and slide graph runtime | Shared graph projection |
| Code panel order and presentation | `Entry.leanCodePreviewKeys` orders canonical panels. `ExternalCode.resolveDeclRow` projects occurrence evidence. | Cast popups and native grafts | Each canonical row owns its locator. Only code-only facets with different presentation emit sparse `panelOverrides` for the browser. Native rendering reads the facet evidence, including docstring adoption. |
| Highlighted Lean in prose and code panels | `PreviewBody.prepareLeanBlock` projects Manual blocks for both `prepare` and `prepareCodePanel?` | Cast and `PreviewBody.renderHtml` | Replay keeps the highlighted tokens and dispatch ID. Traversal definitions, file, range and repeated raw source stay out of the chunks. Panel chunks are packed separately so prose can load without them. |
| Preview body preparation | `PreviewManifest.SiteEntry` pairs each generated entry with its optional excerpt | Preview availability, typed chunks and rendered fragments | The entry owns the key. An excerpt supplies checked prose or structured native HTML. Prepared prose retains one typed presentation per occurrence, with candidate keys and no precomputed attribute arrays. `Prepared.finish` selects triggers without the traversal state. Only finished Manual blocks enter a typed chunk. Code rows can supply a preview without a prose body. |
| Browser preview bodies | `VersoBlueprintVir.PageUi.TypedPopup` (`TypedPreviews.resolve`) for code rows, typed prose bodies, fragment selection and store diagnostics, with `PageUi.Surface` owning insertion and hydration order | inline, relation, summary and graph previews (`surface.showPreview`), on pages and slides | One selection rule gives priority to code rows, then typed prose, then rendered fragments. A typed body has no HTML recovery path. Graph variants choose preview keys by SVG id. The selected manifest entry supplies the preview heading and link. Each `createPagePreview` context owns its named hydrators. Direct calls and popup insertion use that context’s `hydrate`. |
| Native typed body rendering | `Informal.PreviewBody.readChunk` (the `json-safe-v1` decoder for `encodeChunk`) and `Informal.PreviewBody.renderHtml`, behind `Graft.RenderContext.bodyHtml?` | grafts, Slides and tests | renders the same blocks as the browser with the native reference, math and Lean renderers, and adds code hovers to `RenderContext.hovers?`; the HTML cache holds no copy |
| Typed prose eligibility | `Informal.PreviewBody.prepare` checks the same `excerptImpls` registry used for native replay. | Generator, Cast, grafts and Slides | Paragraph groups and tables retain their children. Index and term targets stay on the original page. Terms defined on the site become links. Lean code is typed when none of its tokens links into the site. One unsupported child keeps the entire excerpt native. |
| Browser manifest and HTML-cache stores | `loadRows` in `Commands/preview-runtime-data.mjs` | Slides and `PageUi.TypedPopup` | The JS provider shares each file load within a site context. Cold inline hover can start the manifest fetch alongside VIR startup. Fragment requests load the HTML cache on demand. |
| Browser data chunks | `PageUi.PreviewData` owns one `ChunkCache` per store. `RecentChunks` in `VersoBlueprintRuntime/Chunk.lean` defines retention. | all surfaces in one page mount, including both inline portals | One pending request per filename and eight recently used decoded chunks per store. Each `PreviewData.forPortal` binds a Cast renderer to its own hover target. Disposal aborts the mount and drops the stores and renderers. |
| Mounted page resources | `PageUi.DomScope` supplies the mount signal to listeners, VIR's `DomM.onSettled` and `AbortSignal.delay?` | Inline, template, relation and graph panels, chunk requests and React roots | The scope aborts callbacks before releasing resources, including after a failed setup. Each interaction can cancel its own pending hide through `PageUi.HideTimer`. Surface request tokens handle replacement and dismissal within a live page. `Commands/page-ui-vir.mjs` owns the longer document lifetime, including bootstrap and mount state. The program signal ends that lifetime on final page exit and preserves it across persisted navigation. |
| Browser preview panel shell and current selection | `PageUi.Surface` and `PageUi.Placement` | Code summary, summary, inline, relation, slide and graph previews | Each surface owns one request generation from selection through React commit. Replacement, dismissal and teardown invalidate pending work. Bulk dismissal also reaches hidden pending surfaces. |
| Anchored preview placement | `PageUi.PanelGeometry` follows the active anchor and panel through VIR's `UI.observeGeometry`. `VersoBlueprintRuntime.PopupPlacement` computes the fit. | Inline, template, relation and graph previews | Observation ends on replacement, docking, close or page abort. The graph toolbar uses CSS for its own legend and options. |
| Interactive dismissal order | VIR's document stack via `UI.addDismissLayer` for `PageUi.PanelDismissal` and `UI.React.useDismiss` for Cast | Inline, template, relation and graph panels, toolbar popovers and Cast tooltips | One registration per open interaction. VIR owns key filtering, outside-event order and layer removal. Blueprint decides which triggers count as inside and where to return focus. |
| Browser inline-preview panel behavior, child panel, and nested hover behavior | `VersoBlueprintVir.PageUi.InlinePreview` configured with explicit host policies plus `VersoBlueprintVir.PageUi.Surface` and `Placement` | inline Lean links, bibliography links, nested previews | Lean `DomM` owner for preview lookup and nested-panel rules; only leaving the active trigger can schedule a hide, even when two triggers have the same key. Panel slots, header updates, close-button behavior, trigger lifetime, pointer checks, and resize/scroll binding share `PageUi.Surface` and `PageUi.Placement` |
| Browser graph previews | `PageUi.PageController.createSurface` owns the panel, behavior, active node and dismissal. `Commands/graph.mjs` links SVG nodes to the active graph variant. | Page and slide graphs | Bind once on the persistent canvas per mount. The scope aborts retained commands before unmounting content and removing its shell. The graph renderer releases its observers, layouts and timers on the same signal. |
| Summary preview targets | `SummaryHtmlContext.entryRef` selects the canonical key through `PreviewResources.select`. | Summary labels in Manual pages, grafted nodes and Slides | `PageUi.InlinePreview` handles these like other manifest-backed links. The summary supplies only the sizing policy. |

When adding node UI, use this checklist before introducing a renderer or
browser helper:

1. Identify the semantic owner for the component in the table above.
2. Keep genre-specific Lean code to lookup, options, rendered body content, or
   caller-provided attributes.
3. Keep browser code to cache lookup, insertion, hydration, and interaction
   behavior; do not reconstruct node semantics from DOM fragments.
4. Prefer existing shell, metadata, relation-panel, code-panel, and preview
   helper APIs before adding a new wrapper.
5. Add a new owner to this table when a genuinely new component appears.

### Shared rendering plan

The HTML cache carries the fragments that still lack a typed renderer.
A static page alone cannot supply every preview to another page or slide.
Keep each fallback until its last consumer can read the corresponding
typed content.

The goal is one typed input per renderable occurrence. Reuse Verso Manual
blocks and the existing Cast declaration data. Keep selection, ordering
and source facts in Lean. Share declaration content where possible, and
apply the owning occurrence's badges and links when rendering. Represent
an absent body explicitly so a link can remain useful without a popup.

For declarations, [one layout](../src/VersoBlueprintRuntime/DeclLayout.lean)
constructs the destination's nodes directly. Both hosts render the same
`DeclRow`, including diagnostics that require no snippet lookup. A page may
link the name and mark a docstring that its statement adopted. The native
renderer threads the destination hover table through highlighted roots.
Cast renders
interactive tokens and Manual blocks in its existing React tree. The layout
reads only the captured signature variants, so a declaration with one
signature emits one `pre` even on a narrow screen. Each group of members has
a local accessible name. Rendering a declaration twice requires no new
document IDs or panel-specific keys.

The [Lean fixture](../tests/WidgetGraphFixture.lean) generates a single-page
Blueprint, reads the published manifest and typed body chunks, and projects
a definition, a theorem and its proof into the widget statement input.
The [browser tests](../tests/integration/test_widget_graph.py) render the
theorem and proof beside an editor preview. On a generated page they mount
the server-rendered theorem and definition separately at their published
anchors. The page owns both wrappers, the source chip, relationship controls,
code panel and proof. One consumer owns the two React roots and releases them
before disposing of the shared VIR session.

With JavaScript disabled, the link navigates and the math and declaration
badge are present. Hydration preserves both links and the current focus.
The page opens a nested preview from the definition preview, displays the
source citation and retains native Lean token hovers. Neither reader fetches
the HTML cache. The fixture uses a detached DOM to assemble the page. A
production build still needs an insertion point during generation, rules
for folded and custom blocks, and a way to load only the requested bodies.

Prose previews read typed bodies everywhere: `Entry.typedBody` locates the
blocks in `-verso-data/bodies/`, with references, citations and section
references resolved by the generator. Browser surfaces render them with Cast;
grafts and Slides decode the same chunks and render them natively. Prose with a
typed body has no rendered fragment, so each body has one source. Prose that the
browser cannot render faithfully keeps its rendered fragment until its
extensions have typed renderers. Inline Lean and external declaration panels use typed records in both
renderers. A rich inline extension outside the Cast subset keeps just its own
fragment. The native pass allocates hover IDs as it renders, and Slides uses
that same hover table for the deck.
Compare generation time, output size and interaction latency on a reference
site.
There is no planned persistent HTML cache in the target design.

### Manifest And Rendered-Fragment Cache Contract

The manifest owns the meaning of each preview and its key. During generation,
the entry travels with its optional excerpt. A typed excerpt holds Manual
blocks and a native excerpt holds structured HTML. Generation orders the pairs
once, determines which targets have content and then resolves nested links.
This lets two previews refer to each other without either depending on
serialization order.

Typed prose goes into body chunks. Only the remaining native fragments and
their hover payloads go into the HTML cache. A code-only preview uses the
referenced panels directly. A metadata-only entry can retain a link without
providing any popup content.

Group metadata is normalized inside the manifest itself. Entries and node rows
carry only their optional `parent` label, while the top-level `groups` catalog
(`Relation.GroupMetadata`) stores each group's `label`, `title`, and `declared`
state once; group membership is derived in memory from each node's `parent`.
Lean and browser consumers join through the parent label instead of copying the
title or sibling list into every preview entry. Generation builds both from
the same included nodes and takes the catalog title from
`TraversalIndex.Groups.header`, so the join holds by construction.

Consumers follow the entry to the relevant content. A native fragment joins
by preview key when a renderer needs it. Read labels, dependencies, code
status and group membership from the manifest so the presentation can change
independently. Before adding a field, check whether those facts already
determine the answer.

Manifest links and source locations deliberately answer different questions.
`Entry.href` points at a generated Blueprint occurrence, suitable for jumping to
the statement, proof, or Lean-code preview in the site. `Entry.sourceLocation`
points back to the source file and range that produced the entry, and carries an
explicit success/error result so missing source data is visible to clients.

Source-backed external-markup fragments follow the same split. The manifest
entry owns the label, facet, Lean preview keys, code data, source language,
slot, and optional source range. When external markup rendering is enabled, the
cache entry owns only the generated body fragment: MD4Lean-rendered Markdown
with raw HTML disabled by default, or escaped source text for TeX and
`--external-markup-render source`. With `--external-markup-render none`, the
manifest entry remains semantic and intentionally has no rendered-fragment cache
body. Shared source summaries and escaped source blocks live in
`Informal.ExternalMarkupView`, so source-location display and external-markup
body rendering do not grow separate escaping or range-formatting rules.

The generation boundary is:

```text
Lean/Verso source modules
  -> RenderModel capture + compiled occurrence references
  -> initialized node registry
  -> Manual traversal completes occurrence facts and preview stores
  -> HtmlDocument (checked fixed point, captured state, text, layout)
  -> PreparedRendererState
       |-> optional resource preparation -> finalized Files and declaration lookup
       |       `-> page extensions use finalized graphs and preview availability
       |-> completed TraverseState -> Manual HTML emission
       |-> export retained Files -> manifest/cache and merged hover docs
       `-> BlueprintExtraStep post-render steps
  -> private runtime modules and Lean/VIR clients
```

Traversal domains are richer than rendered page HTML. They carry semantic
payloads for the current generator process, including bodyless directives whose
visible text comes from an external source. The standard renderer first checks a fixed point
through `HtmlDocument`, then computes block part joins and relation indexes
through `PreparedRendererState`. HTML emission and post-render steps use
the text, state, mode, and configuration retained in that wrapper. Preview-enabled
generation attaches the finalized files and their declaration lookup together.
The original capture stays available for standalone rendering. Embedded graph
JSON reuses the prepared graph objects, including resource availability,
without another traversal store or semantic-resolution pass. `Files.withPageExtensions`
uses one availability index for relation panels and inline references. Missing bodies
remove preview triggers, without erasing node links or relation rows and badges.
Single relations without a body use the regular panel's unavailable state.
Blank resource panels
remain omitted; external markup can retain semantic entries without cache bodies.
Neither case removes graph topology or accepted node facts. Plain generation
skips resource preparation. Hover-table merging remains after
page emission. Direct preview-data callers retain the narrower
`PreparedPreviewState` API, which only prepares indexes and supports synthetic
states used in tests. Cached bodies remain structured HTML until availability is
known. `PreviewResources.deferred` stores a preview key and its two HTML branches
in a self-contained choice node. Independent producers can compose fragments
without a mutable session or a side table. The pure finalizer selects branches
against the completed resource index and diagnoses malformed choices along the
selected path or branches that change body presence. Discarded branches are not recursively
validated. Both phases use `Html`, so finalization before serialization is enforced
by the production boundary and tests, not a second HTML type. Choices and hover
payloads resolve before serialization; no temporary choice enters traversal state or generated files. This does not repeat
semantic lookup or body rendering, and leaves raw external HTML opaque. Availability changes
preview affordances, not whether an authored body exists. Plain/direct rendering
and custom renderers outside this hook retain runtime availability diagnostics.

Each requested HTML layout uses the document, project model and extension
implementations of the current invocation. Keeping the checked document in
memory prevents a later invocation from silently rendering earlier inputs.
To reuse a build across processes, copy the complete generated site.
Verso Manual also supports split generation for mutually linked books. That
workflow needs cross-references before page rendering. Blueprint publishes
the links and pages together in the same output transaction.

Completion verification costs one additional Manual traversal pass because
Verso's traversal result does not distinguish convergence from exhausted
fuel. UPC-0002 tracks exposing that result and a TeX emit-from-state hook.
TeX's separate pipeline remains outside this HTML boundary.

For `a` HTML assets, `b` stored blocks, and `e` dependency uses, renderer-state
preparation takes one `O(a + b + e)` pass per layout. The wrapper's preview-state
projection is `O(1)`.
Reverse panels invert the same target rows used by forward panels, in
source traversal order. An entry with no dependents has an empty cached
row. Both prepared and unprepared traversal use the same construction.
A graph restricts the endpoints to its selected nodes. A panel can still
cite a target outside those nodes. Summary counts retain both facets
while a reverse lookup lists each referring source once.
`buildPreviewDataFiles` is the normalization point where those traversal facts
become documented generated data. It must therefore decide from traversal
metadata, not from whether a rendered block body is empty, whether a preview
entry is semantically real. If that boundary loses semantic data such as Lean
preview keys, downstream fallbacks should report or copy the existing traversal
metadata rather than reconstruct it from rendered markup.

Serialized preview references are finalized at this boundary. Relation entries,
graph nodes, graph variants, and Lean-code associations may start from
traversal-time preview candidates. Generation resolves each one against the
written manifest and rendered-fragment cache and fails on a reference that
should resolve and does not; the three targets without a preview by design are
listed under [Generated Data Files](reference/manifest-and-render.md#generated-data-files). Semantic
manifest entries without cache bodies remain queryable without advertising a
missing rendered preview.

### Body Fragments vs Full Node Wrappers

The current implementation divides the work across three outputs.

- `-verso-data/bodies/`, `-verso-data/snippets/`, and `blueprint-html-cache.json`
  store reusable preview bodies: typed prose and highlighted Lean live in the
  chunk stores, while `blueprint-html-cache.json` holds opaque HTML fragments
  only for entries outside the typed subset (such as rich extensions, citations,
  or source-backed external markup).
- `blueprint-manifest.json` stores the semantic entry, including the generated
  page `href` and the entry key used as its canonical manifest identity. Every
  relation, graph, and Lean-code `previewKey` it carries resolves via
  `PreviewArtifactIndex.resolves` against the manifest, chunk stores, and
  (for non-typed entries) rendered-fragment cache.
- the generated HTML page remains the owner of the exact page-level node shell:
  heading layout, wrapper attributes, relation-panel placement, code extras,
  folded state, and any future page-local affordances.

Code-backed facets without prose or a rendered external witness keep their
standard statement/proof key. Their `codeOnlyPreview` manifest flag tells preview
readers to compose the panels named by `leanCodePreviewKeys`. Grafts render
those panels directly and the parent has no stored fragment.
This keeps standalone hovers useful without duplicating code inside full nodes
or asking JavaScript to infer semantic availability by inspecting cached HTML.

### Phase Boundary Checklist

When adding a new Blueprint surface, choose its data boundary explicitly:

1. If the fact is authored by a directive or Lean declaration, put it in
   `Environment.State` or a typed semantic model referenced from it.
2. If the fact depends on document placement, rendered numbering, hrefs, or
   anchors, put it in a `TraversalIndex` domain.
3. If a semantic fact must be consumed outside the current generator process,
   emit it through `PreviewManifest`.
4. If a rendered body must be reused outside the current page render, put the
   already-rendered fragment in the rendered-fragment cache and keep it opaque
   to consumers.
5. If the fact is only UI interaction state, keep it in browser-owned DOM or JS
   state.
6. If two phases need the same shape, share a projection or renderer, not the
   mutable phase-local store itself.

## External Declaration Model

External Lean declarations are handled in stages.

1. A `(lean := "...")` reference first becomes a persistent record saying "this
   Blueprint object points at this Lean declaration."
2. That record is then enriched with facts such as whether the declaration is
   present, where it came from, whether a source link is available, and what
   rendered declaration content was produced.
3. Local block rendering uses that enriched record to build hover and panel
   views.
4. Global summaries and graphs read the same enriched record for status and
   reporting.

The goal is to avoid a world where local rendering, global status, and preview
surfaces each re-resolve external declarations differently.

## Code Rendering Path Map

The "code rendering path" is not one pipeline; it is a small family of related
paths that share data and status helpers.

### Inline Lean attached to an informal block

This is the path for a rendered informal statement with a nearby Blueprint Lean
code block:

1. `Informal/Code.lean` elaborates the Lean block and records block-local
   `InlineCodeData` (block identity, label, declaration names and folding
   settings). The captured declarations supply locations and proof status.
2. `RenderNode` captures external associations and authoritative capture-time
   `literateDeclarations` proof statuses (`RenderNode.ofNode` /
   `literateDeclarationsOf`). `Informal/Block.lean` resolves these project facts
   for the heading independently of traversed code panels, while inline-code
   renderers and `RenderingResolution.codePanel` project panel-local facts from
   `RenderNode.literateDeclarations.forNames`.
3. `Informal/CodeSummary.lean` computes the heading badge, summary hover body,
   and code-panel indicator from their respective project or panel declaration facts.
4. `Informal/Block/Common.lean` provides the shared panel/header helpers used
   by both inline and external code panels.

This path owns semantic Lean completeness only. It does not currently carry a
separate "render health" channel because the code panel body is the original
rendered Lean block.

### External `(lean := "...")` references

1. `Informal/ExternalCode.lean` resolves the author's names.
   `ExternalRefSnapshot.lean` records kind and source information on the selected
   binding. An unresolved spelling has no binding and never enters snippet lookup.
   Plain chapters can also contribute a structured declaration snippet through
   `externalDeclSnippetExt`. A `module` chapter defers snippet extraction to
   capture, where imported declaration data is available.
2. `checkedExternalDeclSnippetStore` checks for conflicting contributions
   and fills missing snippets from the inventory. The realization assessment
   supplies proof status. During site finalization, `RenderModel.ofSnapshot`
   refreshes source information in the environment that builds the site.
3. Renderers turn the structured snippet into a declaration panel. The heading,
   summary and graph use the assessment. A failed snippet render produces a
   diagnostic and leaves the semantic status intact.

### Shared preview and manifest path

Preview rendering has a shared-manifest path that reuses stored preview targets
rather than page-local template bodies:

1. `PreviewSource.lean` and `PreviewCache.lean` store statement/proof preview
   identities and blocks during traversal. `CitationUsages` records each cited
   work by label and its occurrences by Verso ID. The work supplies one
   preview and the final traversal tags supply the backlinks.
2. `PreviewManifest.lean` assembles and emits the semantic Blueprint manifest,
   typed body/snippet chunk stores, and rendered-fragment cache (whose Verso
   hover side table is merged into `-verso-docs.json`), while `Site.lean`
   exports the public `Informal.buildSite` and `PreviewManifest.blueprintMain`
   entry points with every Manual extension descriptor in scope. Exact
   dependency edges live once in `File.frontier.uses`, and group titles live
   once in `File.groups`; `PreviewManifest.Panels` derives per-node uses,
   reverse uses, and group siblings in memory.
   `Informal/ExternalMarkupRender.lean` owns the
   source-backed external-markup fragment renderer so source selection,
   MD4Lean Markdown rendering, fallback source rendering, and the source-backed
   notice shell stay out of manifest entry construction.
   `PreviewManifest/Data.lean` owns the read-only wire types and `HtmlCache`
   structures, `PreviewManifest/Index.lean` owns validated manifest/cache file
   loading, single-pass validated indexing (`Index.ofValidatedFile`,
   `HtmlCache.Index.ofValidatedFile`), graph/panel projections, and queries
   (`vbp` CLI and `Widget.lean` import these directly without pulling in site
   rendering or page assets), and `PreviewManifest/Cli.lean` owns command-line
   option parsing and help text for the generator wrapper, leaving
   `PreviewManifest.lean` focused on schema, manifest/cache assembly, and
   artifact emission.
3. `Site/BrowserAssets.lean` owns the site-only browser `.mjs` embeds, compiled
   VIR page resource pack, and emission of `blueprint-page-runtime.mjs` plus the
   ESM support modules for data access, fragment insertion, diagnostics and
   hydration. Lean/VIR
   owns panel lifetime, placement, dismissal and template binding.
4. The slide entrypoint imports the page runtime and registers slide link
   hydration once for grafts and popups. The graft owns its optional link base.
   A popup outside a graft can use the current deck's only explicit base.
   Reveal callbacks belong to the document claim and retire even if the Lean
   controller never mounted. The page module owns one preview context per site. The data
   provider stays fixed for the lifetime of that context so pending requests
   cannot switch to another site's manifest or fragments.
5. Pages and slides pass that context to `Commands/graph.mjs`. Graph rendering
   and preview hydration use separate functions and share the same stores.
6. `VersoBlueprint.Graft` provides the `{blueprint_node}` grafting command
   and the Slides-only `blueprint_side_by_side` layout. Manual grafts resolve
   facets and code panels through `RenderingResolution` (`facetByKey?`,
   `codePreviewKeys`, `codePanelByKey`), project that preview into the same
   semantic entry shape emitted by `PreviewManifest.lean`, then use the
   shared manifest-backed block renderer. `VersoBlueprint.Graft.Render` owns the
   reusable manifest/cache rendering path for generated consumers; Slides supply
   slide-specific link attributes, classes, and diagnostics while delegating the
   semantic lookup and block assembly to that shared path. Browser JavaScript
   then hydrates links, math, and related-entry preview panels; it does not
   reconstruct Blueprint block markup or relationship topology from ad hoc
   manifest scans.
   `VersoBlueprint.ModuleInclude` owns the module-to-part authoring boundary:
   it reads the persistent attribute catalog, creates the Verso part, and
   delegates every contained node to the same Manual graft materialization
   path.

Inline Blueprint references, summary labels, citation references, and the `used by`/group
relationship panels are preview-data callers: the rendered page carries the
canonical lookup key, while the preview body comes from the typed chunk stores
(`bodies/`, `snippets/`) or, for non-typed entries, the rendered-fragment cache.
Those surfaces deliberately avoid page-local fallback templates so preview
content has one generated source of truth. If a required chunk or cache entry
is unavailable or missing, the browser renders a local diagnostic message
instead of silently using stale local preview HTML.

### Blueprint render entry point

`Informal.buildSite` (defined in `VersoBlueprint.Site`) resolves the requested
site or dump before replaying Rosetta data. It shares render configuration
parsing and site emission with `PreviewManifest.blueprintMain` (also defined
in `VersoBlueprint.Site` so `extension_impls%` discovers every Blueprint Manual
descriptor).

- Blueprint owns its extra CLI flags, asset configuration, stylesheet order
  during page emission, preview data and public xref filtering.
- Verso owns document traversal, TeX emission, word counts, search generation,
  the page shell and the single-page and multi-page HTML emitters.

The important boundary is that Blueprint may adapt `TraverseState` and
`HtmlAssets` after traversal and before HTML emission, but it should not fork
Verso's HTML emitters unless upstream APIs leave no alternative. This keeps
local upstream workarounds, such as the highlighted-code docstring
`textContent` asset rewrite, on structured assets rather than on generated
HTML files.

Verso's find page fetches `xref.json`. After HTML emission Blueprint replaces
that file with the public projection of traversal data. Verso retains ownership
of the page and its content security policy. An upstream hook could apply the
filter before serialization.

### Current diagnostic policy

The current policy is:

- semantic completion remains driven by `ProvedStatus`
- `ProvedStatus.presentation` selects the declaration label and badge.
  `StatusKeyEntry` supplies the mark’s class, symbol and meaning.
- external render failures surface as local UI warnings
- optional summary diagnostics can expose those failures for maintainers
- coverage buckets and completion counts remain semantic rather than
  renderer-health-based

## Ownership Boundaries

Two naming domains must stay distinct:

1. Blueprint node labels are Blueprint-owned metadata.
2. `(lean := "...")` names are Lean-owned identifiers.

That boundary matters because convenience policies for Blueprint labels must not
quietly rewrite or reinterpret external Lean declaration names.

## Preview Rationale

### Shared Browser Runtime

Preview behavior is correctness-sensitive, and it is easy for multiple page
features to drift apart if each one hand-rolls its own browser logic. The
shared browser-side runtime therefore owns reusable operations such as:

- template collection and decoding
- manifest and fragment loading, retry on new demand, and preview-key normalization
- math rendering for inserted preview bodies
- anchored-panel positioning
- close-button policy
- subtree hydration for nested preview content

The goal is consistent preview behavior across inline references, summary
panels, graph panels, and other Blueprint surfaces.

That runtime boundary is now explicit:

- `Site/BrowserAssets.lean` owns regular Manual browser runtime emission and
  writes the generated ESM entrypoint plus shared support modules and the
  compiled VIR page resource pack.
- `Commands/Common.lean` owns CSS tokens, preview-panel CSS, and lightweight
  `BlueprintAssetBundle` composition only; it does not assemble browser runtime
  JavaScript.
- `Slides/Assets.lean` owns slide CSS and the slide-specific ESM runtime
  entrypoint.
- `page-ui-vir.mjs` creates the site context and owns document startup.
  The `preview-runtime-*` modules provide transport, hydration and diagnostics.
  Lean selects and inserts preview content.
- feature-specific browser behavior stays with the owning feature when the code
  is not meaningfully shared.

### Separate Informal and Lean-Code Preview Identities

Statement and proof previews are keyed by `(label, facet)`. Lean-code previews
use `Informal.LeanCodePreview` under code-oriented namespaces: external
declaration previews are keyed by canonical Lean name, while inline Lean code
previews are keyed by the source code-block identity and expose their
declarations as ordered rows. Each cited work has one preview, keyed by its registered
label. The bibliography row and preview share the name encoding from
`Vir.nameKey`. A citation's style and note belong to its inline. The panel
shows the current locator in the heading, so two references to different
pages share the work's body. The bibliography
domain supplies the destination page even when its title or position changes.

That split is deliberate:

- statement/proof previews are blueprint-entry overviews
- external Lean-code previews are declaration-centric navigation
- inline Lean-code previews are block-level snippets whose declaration rows are
  identified by the owning informal label plus row index when needed
- citation previews describe a work, with one trigger per occurrence
- external-markup entries are semantic import witnesses and may intentionally
  have no rendered preview body

The UI can converge while the identity schemes remain distinct. Manifest entries
therefore carry a `targetKind` tag (`block`, `leanDecl`, `inlineLeanCode`,
`citation`, or `externalMarkup`) instead of relying on every preview key to mean
`(label, facet)`. They also carry `authoredLabel` next to the canonical `label`
so review clients can present labels exactly enough for authored markup sources
without treating Lean pretty-name syntax as a UI contract.

### Shared Retrieval Namespace for Callers

Call sites that only need "give me the preview for this label" behavior should
prefer the shared `PreviewSource` namespace rather than decode
multiple storage formats directly.

That contract is intentionally narrow and phase-specific:

- traversal-time callers use its traversal helpers when they need cached
  preview blocks or manifest lookup keys
- environment-time callers use its environment helpers when they need semantic
  preview content from `Informal.Environment.State`
- renderers that only need one label at a time should prefer it over direct
  `PreviewCache.Entry` decoding

`PreviewSource.Selection` belongs to the environment-time preview path. It keeps
the chosen facet, lookup key, and elaboration payload together. Finished traversal
uses different queries: `traversalEntry?` returns the complete selected prose entry,
including its target and provenance; `traversalPreviewCandidateKey?` selects a
candidate key and can also find code-only or external-markup previews.

For reference presentation, `RenderingResolution.reference` combines the title,
target, and preview candidate. Live panels and generation share that choice.
The saved-site reader joins the occurrence with the selected popup in
`Index.panels`. Resource finalization checks the default once per node.
See [Reading dependencies and groups](reference/manifest-and-render.md#reading-dependencies-and-groups). Explicit facet requests use the query's
facet argument; fixed `PreviewCache.statementKey` and `PreviewCache.proofKey` values
identify a facet without establishing its presence or artifact availability.

Manifest construction is still a whole-domain consumer rather than a
one-label selection caller. It enumerates decoded statement/proof traversal
entries through `TraversalIndex.TraversalPreviews.entries`, because the manifest
must emit every renderable statement and proof facet, not only the best preview
for a label. Other preview families expose store-specific enumeration helpers,
such as `TraversalIndex.LeanCodePreviews.entries` and
`TraversalIndex.CitationUsages.entries`, so manifest construction assembles
entries without knowing each traversal domain's raw JSON decoding details.

Finished manifest files also own the reusable query helpers for downstream
Lean clients. `Informal.PreviewManifest.File` provides block-entry filtering,
primary label lookup, owner/tag/metadata extraction, graph-status-backed work
queues, and entry search
predicates. Generated-data tools such as `VersoBlueprint.Vbp` only query the
written files, and neither layer should own a parallel selector model.

The work queue joins frontier actions with the captured node catalog and
assessment. A graph block can select a subset of nodes without changing the
queue. Tags such as `formalized` and planning metadata such as effort or
priority do not establish readiness.

### Traversal Storage Roles

Blueprint currently uses multiple storage channels during elaboration and
rendering:

- `Informal.Environment.State` for canonical semantic data authored in Lean
  modules
- `TraverseState.contents` for tiny traversal-local scalar state
- `TraverseState.domains` for link-oriented indexes plus local runtime caches

That mix is intentional, but the roles should stay explicit:

- semantic domains:
  document-level objects or declarations, whether or not the current
  renderer gives each one its own public anchor
- internal indexes:
  traversal-local lookup tables that support rendering but are not themselves
  semantic document objects
- runtime caches:
  stored preview payloads used to build shared browser manifests or local hover
  content
- accumulators:
  traversal-time backlink or ownership tables that are updated incrementally as
  blocks and inlines are traversed

`TraversalIndex` is the local module that names and classifies those stores.
Callers should prefer its typed APIs over reaching into raw domain names and
ad hoc JSON payloads directly.

### Process-Local Runtime Cache

`RuntimeCache` owns process-local facts that are expensive enough to avoid
recomputing but should not be serialized into `Informal.Environment.State` or
Verso traversal domains.

For source links, it caches Git roots and repository metadata, the active
toolchain and custom Lake build directories. Git and toolchain facts assume
a stable checkout and installation for the life of a build. Long-lived callers
can call `RuntimeCache.clear` between builds. Layout entries are checked
against the modification times and sizes of configuration inputs.

### Portable Source Locations

`vbp build` assumes a successful Lake build and stable inputs through rendering.
The same workspace that prepares the wrapper identifies each imported library's
source directory. `VbpMain` supplies the workspace lookup to
`SourceResolution.writeLakeSources`, which groups module names by directory in
a temporary file beside the wrapper setup. The wrapper reads it once.
No absolute directory index goes into a chapter, site or query response.
The source selection stays on `BlueprintCapture` because prose occurrences
only become known during traversal. A custom site forwards that capture to
the renderer. Standalone callers explicitly opt into fallback lookup.

- Registration records Lean's module and ranges. `RenderModel.ofSnapshot` binds
  one `makeExternalRefRefresher` to the current environment, workspace, source
  selection and options. Live ranges win. If Lean has no range, each occurrence
  keeps its recorded range. The refresher shares range lookups by declaration
  and links by declaration, owner and effective range. Unknown or inconsistent
  owners cannot acquire a link.
- `Source/Resolution.lean` uses the selected source directory for project
  modules and the active installation for toolchain modules. A missing file
  never promotes a same-named file elsewhere. Manual combinations of old
  artifacts and edited sources are outside the build contract.
- Inline code panels and their origin links read captured declaration locations.
  Prose previews use the same build selection for their own block ranges.
  `Source/Path.lean` converts paths for publication, including siblings in the
  same Git checkout and symlinked Lake packages. A pinned Git link still depends
  on the published revision containing the source.
- Widgets and standalone commands without this build input use conservative
  source-path lookup. `LakeLayout.lean` identifies materialized library owners.
  For custom layouts `LakeWorkspace/ReadConfig.lean` batches cold lookups in
  a separate Lean process. Check Lake's `importConfigFileCore` and
  `elabConfigFile` on each toolchain bump.

[UPC-0025](roadmap/cards/UPC-0025-loaded-module-verified-source-query/README.md)
tracks the remaining need for a loaded-module lookup outside project builds.

### Traversal Indexes

Functionally, the primary traversal indexes used by Blueprint have the shape
below. The complete, authoritative code-side inventory of `TraverseState.domains`
specs is `Informal.TraversalIndex.allSpecs` (which also registers auxiliary
stores such as `InlineCode.labelSpec`, `SourceDocuments`, `Graphs`,
`ResolvedPlacements`, `DocstringBlocks`, `DocstringBlocks.selectionSpec`, and
`BlockPartJoins`); `ExternalDeclSnippets` is stored separately in
`TraverseState.contents` via `installRenderSources`. The tables below summarize
the main stores in prose.

| Index | Role | Functional map | Value description |
| --- | --- | --- | --- |
| `Nodes` | semantic domain | informal label -> `RenderNode` plus node anchor ids | Captured node semantics, external declarations, and literate declaration facts, enriched by traversal with numbering and occurrence presentation settings; canonical links follow the selected facet body. |
| `RenderOverviews` | internal index | overview name -> captured graph or summary | Project overview data selected by the generator; custom blocks may supply their own models. |
| `OpenWork` | internal index | informal label -> `Array RealizationDisplay.OpenItem` | The worded open requests that concern a node, grouped once from the captured frontier. Not saved in `xref.json`. |
| `CardLinks` | internal index | informal label -> `Array RealizationDisplay.LinkItem` | The worded links between realizations that a node's card shows. Not saved in `xref.json`. |
| `InlineCode` | internal index | source code-block identity -> `InlineCodeData` plus code-panel anchor ids | Inline/literate Lean code data for a node: declared definitions/theorems, command ordering, proof/code folding settings, and the code panel destination. |
| `ForeignInlineCode` | internal index | `(label, realization, role[, symbol])` -> `ForeignCode` inline/decl data plus code-panel anchor ids | Foreign code and external declaration panel payloads: raw source or symbol, optional Rosetta target, and folding settings. |
| `ExternalMarkup` | semantic domain | informal label -> `ExternalMarkupSet` plus markup block anchor ids | Raw imported TeX/Markdown attachments keyed by language and slot, with optional project-relative LSP ranges for source comparison tooling. |
| `Groups` | semantic domain | group label -> `GroupBlockData` | Declared group metadata for a parent/group label, currently its display header. Group membership itself is stored on `Nodes` through each node's `parent`. |
| `TraversalPreviews` | runtime cache | `(informal label, preview facet)` -> selected `PreviewCache.Entry` and occurrence anchors | The selected body, canonical target, Lean source location and original-source provenance for each statement/proof facet. Entries may also carry HTML-cache keys for associated Lean-code previews; the code preview payloads themselves remain in `LeanCodePreviews`. |
| `LeanCodePreviews` | runtime cache | external Lean declaration name or source code-block identity -> `LeanCodePreview.Entry` plus code-preview anchor ids | Preview payloads for external Lean declaration links and inline code blocks. Inline declarations inherit row-level identity from `(code-block identity, declaration index)` inside the owning block metadata. |
| `ExternalDeclAnchors` | internal index | `(statement occurrence, canonical external declaration)` -> rendered declaration row anchor ids | Row-level destinations for rendered external declaration snippets, so summary and graph links can jump to the specific rendered occurrence. |
| `Bibliography` | semantic domain | citation label -> bibliography block anchor ids | Public cross-references target the block. Inline citations link to individual rows using `Cite.bibliographyEntryId`. |
| `CitationUsages` | accumulator | citation label -> `CitedWork` | One work for the preview and one use per inline ID. The final traversal state supplies each backlink. |
| `RelatedPanelUsedByCache` | internal index | informal label -> ordered reverse-dependency metadata keyed by source label | Compact reverse-dependency facts grouped by target label so traversal-time used-by panels avoid a full node scan; canonical source-node data remains in `Nodes`. |
| `RelatedPanelGroupMembersCache` | internal index | group label -> ordered statement labels | Group-member labels collected once by parent label so group panels and same-document grafts avoid a full node scan; canonical member data remains in `Nodes`. |

The auxiliary indexes above are normalized out of `Nodes` for different
reasons:

| Index | Main writers | Main readers | Normalization rule |
| --- | --- | --- | --- |
| `Nodes` | Rendering-model initialization and informal block traversal | `TraversalIndex.Nodes.capturedData?`, `TraversalIndex.Nodes.entries`, node rendering, graph finalization, relation-panel construction, and preview-manifest construction | Capture node semantics once, then add canonical occurrence data and anchors to the same record. Bulk readers use `Nodes.allEntries` for the captured project or `Nodes.entries` for document occurrences. |
| `RenderOverviews` | Rendering-model initialization | Graph and summary blocks | Capture project graph and summary data once; occurrences keep their own display options and may explicitly select custom data. |
| `OpenWork` | Rendering-model initialization | Statement and proof cards, grafted cards, heading popups, and the summary's remainder | Group `Completion.foldOutstandingM` by the nodes each request concerns. The frontier owns the requests; this index only spares each card a scan of the project. |
| `CardLinks` | Rendering-model initialization | Statement and proof cards, and grafted cards | `RealizationDisplay.Index` names each relation once per semantic endpoint node, including unstated policies. `OpenWork` and `CardLinks` share that lazy projection before selecting their rows. |
| `InlineCode` | `Block.informalCode.traverse` | Informal block/code renderers | Store every distinct inline Lean code block under its source identity. The label index retains block identities in document order, and statement headers, summaries, and manifests resolve the complete collection. Inline code takes precedence over external declaration hints for the heading source when both are available. |
| `ForeignInlineCode` | `Block.informalForeignCode.traverse` | `TraversalIndex.ForeignInlineCode` accessors and foreign code-panel rendering | Store foreign code-panel payloads outside `Nodes` so the semantic node index stays language-neutral while renderers still get typed panel sources. |
| `ExternalMarkup` | `Block.externalMarkup.traverse` | `TraversalIndex.ExternalMarkup.entries`, `Informal.ExternalMarkupView`, preview-manifest construction, `PreviewManifest/ExternalMarkupRender.lean`, and optional external-markup display | Store markup attachments outside `Nodes` so late source blocks can be merged by label during traversal. Preview-backed labels expose the deterministic language/slot array on their block manifest entry; witness-only labels become semantic `externalMarkup` manifest entries and, by default, source-backed HTML-cache bodies selected by `Informal.ExternalMarkupRender.Config`. |
| `TraversalPreviews` | Informal block traversal, once per statement/proof block | `RenderingResolution.facetByKey?`, prose/candidate selection in `PreviewSource`, and checked whole-domain preview-data construction | Store preview metadata and rendered-preview source blocks once per `(label, facet)`, where facet is statement or proof. Entries may point at associated Lean-code HTML-cache keys even when the rendered body is empty; empty body blocks are not a signal that the semantic preview metadata is empty. This keeps hover/cache consumers from embedding preview bodies into every link or node entry. |
| `LeanCodePreviews` | Inline Lean code traversal and external declaration snapshot registration | `TraversalIndex.LeanCodePreviews.entry?`, `TraversalIndex.LeanCodePreviews.decodedEntry?`, `TraversalIndex.LeanCodePreviews.entries`, preview-data construction, same-document grafts, and Lean declaration links via the shared lookup key | Store external declaration previews by canonical Lean declaration target and inline code previews by source code-block identity. This keeps external declaration previews shared across references while avoiding duplicate inline preview bodies for multiple declarations from the same code block; declaration-specific inline identity lives in the owning block's ordered inline code metadata. |
| `ExternalDeclAnchors` | Informal block traversal for rendered external declarations | Informal block rendering plus summary/graph/code-summary links that jump to rendered external rows | Store only occurrence-specific row anchors keyed by `(statement occurrence, canonical declaration)`. Each rendered row has its own destination, including repeated occurrences of one label. Canonical links select the statement facet first and then its declaration row. |
| `CitationUsages` | Citation inline traversal | Preview construction reads `entries`. Bibliography rendering reads `backlinks`. | Repeated uses of the same label share one preview. The use ID identifies the location summary and locator. The `Bibliography` domain supplies the destination page. |
| `RelatedPanelUsedByCache` | `Informal.RelatedPanel.patchRelationCaches` after traversal | `TraversalIndex.RelatedPanelUsedByCache.data?` and traversal-time used-by relation-panel rendering (`Informal/Block/RelatedPanel.lean`) | Store only the source label plus dependency records binding each facet to its origin and intent. Resolve the source's canonical node data through `Nodes` instead of copying a full `BlockData` into every target cache. |
| `RelatedPanelGroupMembersCache` | `Informal.RelatedPanel.patchRelationCaches` after traversal | `TraversalIndex.RelatedPanelGroupMembersCache.data?`, group relation-panel rendering, and same-document graft construction | Store ordered statement labels once per parent label. Resolve canonical member data through `Nodes` instead of copying full statement records into the group cache. |

The node registry retains external declaration rendering data captured during
elaboration. Literate code panels and preview bodies have their own stores;
renderers assemble the temporary `BlockData.codeData` view from these sources.
That view retains both external declarations and inline blocks. Heading status
and tooltips summarize their union; panel-specific indicators describe the
panel's own inputs. `BlockData` keeps mathematical kind and occurrence facet
separate. A transient `NodeDisplay` resolves the optional document number,
preventing captured-only metadata from acquiring a displayed elaboration number.
Public `xref.json` exports only anchored nodes and projects their resolved
metadata without code rendering payloads. The in-memory traversal state retains
the complete registry so rendering can resolve references without consulting
a Lean environment.

Most traversal payloads use compact internal JSON to keep repeated preview and
cross-reference data small. That JSON is not a public interchange schema:
callers should go through `TraversalIndex` or the relevant typed model module.
Internal traversal/domain cache data is regenerated by the current generator;
old cache files are not a public API contract.

This does not mean every internal store has already moved off traversal
domains. Under current upstream Verso APIs, domains are still operationally
better than `TraverseState.set/get?` for hot per-entry updates, while
`TraverseState.set/get?` remains a good fit for tiny scalar state such as the
global numbering counter.

If Verso later grows a typed traversal-store API with linkable entries,
Blueprint should be able to migrate behind `TraversalIndex`: semantic domains
would remain the public link surface, while internal indexes, runtime caches,
and accumulators could move to the new backend without changing rendering
callers.

### Portable Snippet Rendering

Some previews are rendered inside a full page, while others are rendered in
isolated contexts such as editor or LSP hovers. Isolated renderers therefore
cannot rely on page-global hover tables. That is why Blueprint sometimes
rewrites hover payloads into self-contained HTML. Generated cache fragments are
not treated as isolated snippets: they keep normal
`data-verso-hover` attributes and carry hover payloads as cache side data, so
generated pages and Slides can use the standard Verso hover path without
duplicating hover HTML into every fragment.

### Server-Mode Lean Elaboration

Blueprint Lean blocks elaborate both during ordinary document generation and
inside the interactive Lean server.

Server-mode elaboration is intentionally cheaper. `VersoBlueprint.Lean`
consults `Elab.inServer` directly instead of threading a block-level flag
through Blueprint code-block configuration. When `Elab.inServer` is `true`, it
skips declaration analysis and the expensive full highlighted-code pass, and
falls back to plain-text block and output payloads. The richer analysis and
highlighting path remains for non-server document generation, where render
quality matters more than editor latency.

## Graph and Completion Rationale

### Two-Track Status Model

The graph pipeline computes two orthogonal tracks per node:

- statement track (`StatementStatus`) drives border color
- proof/background track (`ProofStatus`) drives fill color

This keeps "can I state it?" separate from "can I finish the proof?" instead of
collapsing all progress into one overloaded color.

The generated graph uses these proof fill states:

- `unassessed`
- `no proof status`
- `Lean code incomplete`
- `locally formalized`
- `locally formalized + dependencies complete`

An associated theorem with an unfinished body check uses the `Lean code incomplete`
fill even when its prerequisites pass. `actionableStage` independently records
the highest-priority ready native check in the frontier. Warning markers
identify unresolved Blueprint references. Missing declarations and unavailable
sources appear in frontier source diagnostics.

### Completion Policy

Completion blocking policy is centralized in one place so summary pages, graph
coloring, and other status views do not silently drift apart.

`Realizations.Capture` collects ordinary source registrations, native associations
and fresh observations. `Realizations.Elaboration` derives contracts, admits
the complete model and binds those observations to the resulting snapshot.
Graph, summary, headings and CLI use `Snapshot.assessmentFor` and its
safe detailed report. Declaration panels summarize captured and retained
display statuses for their own declarations.

Native validity, independently specified propositions and prose correspondence
remain distinct. A local native proof may pass while required Blueprint
dependencies are unfinished. Prose without an explicit assessment is unassessed.
Source-only previews are uncaptured until supplied with a completed snapshot.
The public graph exports actionability; browser and CLI clients do not infer it
from colors or duplicate prerequisite evaluation.

Native checking uses each selected declaration's actual kind:

- a definition's statement includes its value, so body-side gaps block it;
- theorem statements require their types to be valid;
- native proof completion requires complete checked dependency coverage.

These native checks do not assert that a theorem proves an independently authored
expected proposition or corresponds to informal prose. Detailed assessments expose
the actual checked subjects and requirements.

### Precision and Warning Policy

Inline code has finer-grained provenance than external declaration snapshots.
The UI should expose useful external information without pretending it has the
same precision as local literate code.

Unresolved Blueprint references remain graph warnings. Missing native
declarations and source associations are assessment diagnostics; missing informal
coverage is informational summary data, not an automatic validation obligation. Incomplete associated Lean code is instead promoted into the
proof-fill track so the graph can distinguish "not started", "started but
incomplete", "locally complete", and "complete with dependencies" directly in
the node fill.

## Active Tension Points

These are the current architectural fault lines that still deserve care:

1. aggregate graph/summary status buckets still need care when new completion
   states are added, even though declaration-level labels/classes now share
   `ProvedStatus.presentation`
2. preview retrieval still has multiple internal representations and adapters
3. external hover and panel rendering still share concepts that are not fully
   unified in one view model
4. preview regressions are easy to miss without traversal-level regression
   coverage

Those concerns motivate the cleanup priorities tracked in
[`ROADMAP.md`](./ROADMAP.md).
