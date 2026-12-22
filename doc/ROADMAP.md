# Blueprint Roadmap

Last reviewed: 2026-08-23

This document tracks repository-local engineering work for `verso-blueprint`.
Scoped planning cards live under [`roadmap/`](./roadmap/). Requests that should
eventually move into upstream `verso`, Lake, Lean, or a related upstream package
are indexed in [`roadmap/README.md`](./roadmap/README.md).

This is not the place for operational commands, option reference material, or
architecture narrative. Those live in
[`MAINTAINER_GUIDE.md`](./MAINTAINER_GUIDE.md),
[`MANUAL.md`](./MANUAL.md),
[`API.md`](./API.md), and
[`DESIGN_RATIONALE.md`](./DESIGN_RATIONALE.md).

## Working Principles

1. keep one semantic source of truth for Blueprint data and status derivation
2. keep command, traversal, generated-data, and browser-runtime paths aligned
   through shared library APIs
3. broaden regression coverage before large structural splits
4. keep the public maintainer harness small, explicit, and repository-local
5. treat upstream workarounds as temporary and name the upstream API that would
   remove them

## Active Workstreams

### Realizations and Translation Semantics

The first phase captures canonical source, named realizations, directed
translations, and typed requirements in one admitted snapshot. Graph and
query completion use that snapshot's current native checks and explicit
prerequisites. The [realization design](design/REALIZATIONS_AND_TRANSLATIONS.md)
describes the implemented model and its trust boundary.

Remaining work includes richer prerequisite kinds, foreign source and proof
providers, external artifact imports, and task and Beam integrations. The
[consumer pilot contracts](design/REALIZATIONS_AND_TRANSLATIONS.md#consumer-pilot-contracts-and-pending-extensions)
track open design work on source relocation and shared prerequisite queries.

- [ ] **Guard warm semantic fingerprint costs** ([#652](https://github.com/leanprover/verso-blueprint/pull/652)).
  Measure a fixed batch of fresh insertions into small and large prewarmed
  sessions. Exclude setup and check that both produce identical digests. Use
  native measurements because heartbeats can miss the cost of copying a large
  backing array. Verify the test detects a deliberately retained reference to
  the committed cache during insertion.

- [ ] **Measure render cost on densely linked blueprints.** Count how many
  declarations still need fingerprints for dependency selections when most
  nodes cite earlier work. Compare capture time and peak memory with full
  assessment and verify that all selected bindings match.
- [ ] **Measure repeated walks through unavailable imports.** Exercise many
  declarations that share a hidden dependency. Check that each still reports
  the right source diagnostic and that failed walks cannot seed a successful
  cache entry or affect a retry in another environment.

### Verification of Accepted Blueprint Data

The verification lane owns proofs connecting identified contribution evidence
to the production assembler, accepted node fields, and environment indexes.
The [verification plan](roadmap/verification.md) records the bounded sequence,
assumptions, acceptance commands, and ownership boundaries.

V1 implements the assembly-to-resolver bridge, a two-way acceptance
characterization, and input-facing priority laws on the merged #469 admission
boundary. The next bounded milestone is V2a: snapshot merge union, normalization,
uniqueness, and presence laws. Keep facet membership, environment coherence,
and conservative completion as separate follow-ups.
Coordinate Lean observation and coverage contracts with the axiom-analysis lane;
do not replace missing API guarantees with unverified global axioms.

### Rendering and Preview Boundary

Goal: keep Blueprint's render entry point thin while making preview delivery
predictable across graph, summary, code, citation, and widget surfaces.

Current shape:

1. Blueprint generators call
   `Informal.PreviewManifest.blueprintMainWithPreviewData`.
2. Verso still owns traversal, TeX, word counts, search, page shell, and HTML
   emission.
3. Blueprint owns asset injection, public-xref filtering, preview-data
   emission, and local upstream-workaround rewrites.

Work:

1. keep the landed preview-source consolidation intact: one-label preview
   callers, traversal preview enumeration, and finished manifest entry queries
   go through shared helpers; `PreviewSource` owns statement/proof selection,
   traversal store helpers own whole-domain decoding, and
   `PreviewManifest.File` owns the internal manifest filters and label lookup
2. move persisted and traversal preview bodies to the same typed Manual block
   representation, with each phase deciding which body it can display
3. keep preview labels and titles on the canonical manifest-backed path; new
   renderers should consume resolved manifest titles instead of mixing raw
   labels, source labels, and local fallbacks
4. keep graph, summary, relation-panel, Slides, and
   inline-reference behavior on shared browser helpers where the interaction
   model is genuinely shared; the current surfaces, descriptors, trigger
   binding, dismissal, popover, slide cleanup, and resize/scroll lifecycles
   already use shared runtime helpers
5. continue toward a lighter preview delivery path so a page does not always
   fetch and decode the full shared manifest for a small number of previews;
   the reader derives group membership from node parents, so the next
   high-value split is lazily delivered Lean `codeData`
6. remove remaining browser timing workarounds only after targeted browser tests
   prove the replacement path; panel lifecycle workarounds should stay behind
   runtime helpers rather than feature-local listeners
7. replace the rendered-fragment file with typed Lean content. Preserve
   bodyless entries, ordered code panels, occurrence-specific presentation,
   source metadata and hover data. Consume the same content in VIR and
   native grafts. Retire the HTML file and its readers, writers and checks
   together once all consumers have moved.
8. extend the theorem and proof SSR and hydration test to one complete site
   block using the shared Cast component. Check readable HTML without
   JavaScript, stable links and identifiers, math, declaration hovers and
   hydration. Compare build time, bytes and first interaction with today's
   output before extending this to pages and slides. See the
   [rendering plan](./DESIGN_RATIONALE.md#shared-rendering-plan).
9. after the source metadata API stabilizes, expand the compact generated
   source previews into fuller VBP-rendered review interfaces that consume
   manifest `sourceDocuments` and `entry.sources`; keep PDF viewers, text
   excerpts, and crop overlays separate from source selection
10. keep source metadata selection in Lean and retain a single browser path
    for joining source references with documents in the preview client.
11. keep the landed runtime-side semantic-only preview handling aligned with
   generated-data finalization. Generated JSON clears traversal preview
   candidates that lack a typed body, complete code group or rendered fragment. Preview-enabled HTML generation now
   prepares resources before pages and reuses the finalized graphs for embedded
   graph JSON. Page-local relation panels and inline references now share the
   prepared availability index; missing bodies retain their semantic links,
   relation rows, and badges. Cached bodies now retain structured HTML and defer
   reference/panel presentation until that same resource set is known, without
   rerendering bodies or repairing opaque HTML strings. Deferred choices are pure,
   self-contained HTML nodes; no mutable session or indexed closure table is needed.
   Live and manifest-backed relation views share facet-bound dependency facts,
   badge projection, and header visibility. Facet selection precedes construction
   of statement-only controls. Resource construction owns the sole admission path
   to emission-ready files, and generated files are trusted once written. Plain/direct renderers
   and custom renderers outside the resource hook can retain traversal candidates.
   Keep runtime `semantic-preview-body-missing` diagnostics distinct from stale
   or broken cache loads. Future consumers should share this presentation hook
   instead of introducing another resource-discovery or rendering pass.

- [ ] **Measure repeated group rows in grafts and Slides** ([#652](https://github.com/leanprover/verso-blueprint/pull/652)).
  Manifest-backed panels embed a full set of rows per chip so each fragment
  works on its own. Measure generated bytes and rendering time as both group
  size and chip count grow. If the cost warrants sharing rows within a host,
  preserve standalone fragments, per-chip selection and links.

### Declaration previews after [#587](https://github.com/leanprover/verso-blueprint/pull/587)

Keep declaration content canonical. Resolve badges, source links and reference
destinations for each occurrence. Static HTML and VersoCast own their respective
hover IDs and rendering resources. [UPC-0014](./roadmap/cards/UPC-0014-portable-hover-fragment-transfer/README.md)
records why the old hover marker transfer is retired.

See the [preview duplication inventory](#preview-duplication-inventory) for remaining parallel paths and their removal criteria.

- [ ] **Navigation and Markdown.** Resolve docstring references through the
  manifest in the current document. Render a link for a valid destination, a
  keyboard-accessible control for a preview-only action and text otherwise.
  Preserve custom text, math, quoted names and proof-only targets. Test Tab,
  activation, nested Escape, focus restoration and unavailable destinations.
  Review Markdown token hovers and link handling with the same navigation rules.
- [x] **Shared Manual rendering.** The page and Infoview use
  `Manual.createBlueprintManualRenderers`. The widget specializes link handling
  for the editor. Page previews share a `CastRenderState` per portal target.
- [x] **Typed prose bodies.** Schema 36 adds `typedBody`: inline prose popups
  render Manual blocks whose references, citations and section references the
  generator resolved with the native resolvers, with no HTML recovery path.
  Prose with other extensions keeps its rendered fragment.
- [x] **Typed prose everywhere.** Relation, template and graph previews, grafts
  and Slides read typed bodies, and typed prose has no rendered fragment.
  Slide decks copy the chunk stores.
- [x] **Typed code panels.** Schema 42 stores highlighted inline Lean in
  body chunks and declarations in snippet chunks. Cast, grafts and Slides
  replay the same records in panel order. A missing typed member fails the group.
  Only rich inline members outside the supported subset read a fragment.
- [ ] **Measure typed popups.** Compare cold and warm hover latency and output
  size against rendered fragments on a reference site before optimizing React
  host and chunk loading.
- [x] **Verify chunk locators.** Generation checks that every declaration
  popup locator names a record of a produced chunk at its revision before
  writing, so no offline audit of written chunks is needed.
- [x] **Manifest and row resolution.** Schema 34 uses ordered
  `declPopupItems` as the sole source of display locators. Static HTML and
  the manifest share `ExternalCode.resolveDeclRow`. VIR resolves the locator
  to a loaded snippet before rendering the same row type. See the
  [manifest API](API.md) and [migration guide](MIGRATION_v437.md).
- [x] **Native replay.** Grafts and Slides render from the selected facet
  and register hovers in the destination document. The rendered-fragment file
  contains neither declaration HTML nor occurrence-specific HTML overrides.
- [ ] **Producer organization.** Separate capture, dense export validation,
  packing, codecs and static HTML as those areas change. Share an effectful
  traversal of code indices and deterministic chunk partitioning and emission.
  Preserve independent equivalence, order-invariance and exact Lean name tests.
- [ ] **VIR lifetime and host APIs.** Evaluate a lazy upstream React provider
  and an opt-in lifetime guard for both promise continuations. Remove local
  bindings only after matching the lazy-load, live rejection, pagehide and
  back-forward cache tests. Measure retained handles and Wasm memory over
  repeated mount, eviction of more than eight real chunks and disposal.
- [ ] **Performance.** Measure cold and warm label resolution and declaration
  hover latency, transferred bytes, manifest size and incremental rebuilds on
  Sphere Packing and another large reference blueprint. Profile repeated native
  chunk decoding. Use those results to decide whether to cache native chunks
  or load declaration code separately while sharing the VIR runtime.

### Preview duplication inventory

For each change to these paths, update the affected row or remove it when the
second implementation disappears. The [ownership table](DESIGN_RATIONALE.md#workflow-sources-of-truth)
records intentional projections. Keep measurements and validation in tests.

| Remaining overlap | Where it lives | How to remove it and what to verify |
| --- | --- | --- |
| Manifest fields are decoded independently | `Commands/preview-runtime-data.mjs` checks preview keys, defaults and source documents. `Runtime.ManifestResolver.decodeEntries` reads a second representation for the conformance oracle. | Generate the browser reader from Lean one record family at a time. Retire the matching JS checks and oracle reader together. Keep the shared `ManifestPolicy` selectors and test cold direct-key lookup without a label scan. |
| Group traversal and missing-member handling | `PreviewArtifactIndex.ofKeys` decides availability during generation. `TypedPopup.groupPanels?` and `Graft.RenderContext.codeOnlyGroupProblem?` each inspect ordered members again. | Move the common member classification and ordering rules into a pure Lean helper. Keep load failures at the consumer. Test empty, mixed, missing and compact groups, and reject partial full previews. |
| Declaration and reference markup | Native `DeclSnippet.renderDeclSnippetHtmlWithHovers` and VIR `DeclSnippet.renderDeclSnippet` assemble parallel trees. `PreviewBody.resolvedReferenceDescr` and VIR `Manual.renderResolvedReference` emit parallel links. | Pilot the [shared renderer](DESIGN_RATIONALE.md#shared-rendering-plan) on one complete block. Require readable static output, matching links and labels, working keyboard navigation and destination-local hovers before deleting native markup. |
| Rich extensions require a separate delivery path | `PreviewManifest` emits fragments for unsupported Manual content, citations and external markup. `preview-runtime-render.mjs` inserts standalone HTML, `DeclSnippet.renderDeclList` inserts rich group members and `Graft.RenderContext` reads fragments natively. | Give each remaining kind a typed lowering or renderer. Check rich math, references and disposal. Remove the HTML store, fetches, deck copy and insertion paths together when no caller requires them. |
| Promise lifetime guard | `blueprint-vir-client.mjs` overrides `js.promise.thenVoidWithRejection` with `thenWhileLive` for VIR callbacks. Request freshness is separately owned by each surface. | Qualify the upstream VIR guard on both settlement paths, live callback exceptions, pagehide and restored pages. Remove the local binding while keeping stale-request checks. |
| Group title stored on each occurrence | `PreviewManifest.NodeOccurrenceMetadata.parentTitle` repeats the group catalog title. | Read the title from the catalog in [#661](https://github.com/leanprover/verso-blueprint/pull/661). Cover search and bodyless entries. |

Two distinct outputs can share one input. A canonical snippet and a different
occurrence badge are both needed. `panelOverrides` projects only changed rows
for the browser, while native readers use the facet's evidence. Likewise,
Cast formula leaves and `.bp_math` fragments share the project's TeX prelude
and math options. The fragment hydrator only processes unrendered markers.

### Data Model and Status Semantics

Goal: make Blueprint state, traversal stores, and status rendering share one
model instead of recomputing similar facts in several layers.

Work:

1. remove the known duplicate stored forms, so that each fact keeps the one
   stored form that [Workflow Sources Of Truth](DESIGN_RATIONALE.md#workflow-sources-of-truth)
   requires:
   - [preview readers and rendering paths](#preview-duplication-inventory)
   - the dependency graph's page JSON repeats preview fields that the manifest
     stores
   - server-rendered pages repeat per-link preview attributes that the preview
     key determines, and code-summary templates repeat the manifest's
     declaration data
   - `authoredLabel` always equals the label, and `foldCodeBlock`,
     `foldProofBlock` and `relationPanelsOpenOnHover` are serialized only to
     rebuild block data for grafts

   and the known duplicated code and styles:
   - Blueprint's stylesheets are emitted twice on every page until Verso
     orders inline stylesheets (UPC-0027)
   - repeated traversal-store decoding and validation-message assembly across
     preview, source and status data
2. keep `Informal.Environment.DirectiveDraft` separate from `Data.NodeInventory`.
   The draft holds in-progress directive metadata. Accepted prose keeps a typed
   Manual body and the original source syntax used for provenance.
3. keep `Informal.Environment.State` as the persisted semantic store and
   traversal indexes as rendered-site projections; consolidate only if the
   replacement keeps numbering, hrefs, preview ids, and HTML-cache keys
   phase-safe
4. extend the centralized declaration-level presentation in
   `ProvedStatus.presentation` into a broader node-health record derived from
   `Data.NodeInventory` plus external declaration checks; declaration rows, summary
   detail rows, heading marks, code-entry icons, and external-code rows already
   share the declaration-status vocabulary
5. preserve the structural separation between identified external associations
   and node payloads; Blueprint labels and Lean declaration names retain their
   separate ownership through capture and rendering
6. decide whether richer group metadata belongs in the core data model, then
   either port the local `group-metadata-rendering` work or retire it
7. reject invalid nested and duplicate declarations before they mutate the
   active environment stack
8. keep imported duplicate collision checks for node labels, group labels, and
   author ids covered by sibling-import and transitive-import tests
9. revisit external declaration footer/status semantics once out-of-workspace
   declarations are represented precisely enough to distinguish declaration
   completeness from dependency completeness
10. design facet-aware materialization for persisted informal proof bodies and
    decide whether `{includeBlueprintModule}` renders them by default
11. decide whether explicit Blueprint prose should override an imported
    docstring fallback
12. design attribute-side `parent`/owner/tag/effort/priority metadata without
    duplicating statement-block validation
13. evaluate `only`/`except` filters and an ordered module-prose representation
    for `{includeBlueprintModule}`, including a `blueprint_comment`-like way to
    interleave prose among tagged declarations rather than only adding one
    introductory paragraph
14. extract or upstream the shared structural `Lean.Doc` conversion before
    designing typed adapters for custom extensions that need Manual semantics
15. capture exact definition/proof source only after Lean exposes a reliable
    post-declaration range or syntax hook to the attribute pipeline

### Asset and Build Reliability

Goal: make generated browser assets rebuild predictably without relying on
manual source touches or stale cached owner modules.

Current state:

1. filtered Lake inputs attached to the `VersoBlueprint` library with `needs`
   make embedded-asset changes and artifact-cache keys correct
2. the harness no longer mutates owner mtimes, deletes cached outputs, or
   materializes canonical `.olean` files
3. v4.33 asset-cache experiments covered changed and restored assets plus
   cache-in-place generation through both `lake lean` and `lake exe vbp build`,
   with 90/90 `vbp check` results while `LAKE_RESTORE_ARTIFACTS=false`
4. maintainer commands share a repository-local cache partitioned by the
   nearest exact Lean toolchain while keeping every `.lake` directory private
5. isolated project-template and real FLT integrations demonstrated large
   cold-to-warm improvements while retaining cache-in-place artifacts and
   passing `vbp check`; UPC-0020 owns the detailed measurements
6. Lean Beam opened, synchronized, and served semantic hover data for a VBP
   source module with restoration disabled and canonical dependency `.olean`
   files absent
7. the paired v4.32 validation covered a cold build, a build-tree-free warm
   replay, a fresh downstream project-template generation, Lean Beam, and an
   asset-change/restore cycle; all passed with artifact caching enabled and
   restoration disabled
8. MathLint embeds its declared Node worker and consumes Verso's embedded KaTeX
   value, removing package-root and `.olean`-location inference; fresh default
   and alternate-package consumers pass through Lake with restoration disabled
9. an isolated integration test changes a declared embedded asset, removes the
   private build tree between builds, verifies the output for both asset
   versions, and confirms that restoring the original succeeds without rebuilding

Work:

1. pursue module-level Lake input dependencies through UPC-0019 so one asset
   change does not invalidate every module in the library
2. keep generation Lake-backed so cached artifact paths remain usable without
   forcing all artifacts into `.lake/build`; external filesystem consumers can
   opt into `LAKE_RESTORE_ARTIFACTS=true`, while the remaining editor boundary
   is tracked through UPC-0020
3. keep direct contract tests between discovered textual `include_str`
   references and the root and standalone-project Lake input declarations
4. retire the local artifact-cache wrapper once UPC-0021's Lake-native,
   workspace-local configuration and administration surface is available
5. follow up on #679 with interrupted-build cleanup tests. A first build can
   leave a hidden stage above the directory used by a retry if the output
   parent appears between runs. Cover interruption before the ownership marker
   is written too. Reclaim only stages proven to belong to the locked
   destination and preserve every `old/` recovery backup.

### Validation and Reference Catalogs

Goal: protect behavior before refactors and keep reference output useful as a
release signal.

Work:

1. keep targeted Lean tests for traversal indexes, preview schema, duplicate
   imports, status semantics, and rendering helpers
2. keep browser coverage for graph previews, summary previews, bibliography
   citations/backrefs, and shared-manifest failure diagnostics
3. keep reference blueprint generation and validation distinct from small
   browser-regression fixtures
4. add direct regression coverage for preview-key normalization and JSON roundtrips
5. add low-cost Python coverage for harness manifest, path, and worktree logic
   so routine harness changes do not require full example rebuilds
6. add PR preview deployment that reuses the assembled reference `_site`
   artifact from CI instead of rebuilding the sites in a separate preview-only
   workflow

### Template and Client Delivery

Goal: give users a stable starter project and deployment path without making
client repositories depend on maintainer-only harness commands.

Work:

1. keep a local in-repo template/example as the documentation-facing source of
   truth for project shape, authoring patterns, and generator wiring
2. land the planned smaller starter example and reusable template
3. land `lake exe bp new` as the user-facing project creation command
4. keep `lake exe vbp build` as the documented generation interface for
   existing projects
5. add a template-owned GitHub Pages workflow and local CI script, then test the
   template as a fresh standalone repository
6. keep the maintainer harness out of the user-facing template CI contract
7. evaluate a dedicated `verso-blueprint` GitHub Action after the template
   workflow contract settles
8. keep local smoke coverage and one real GitHub-hosted canary deployment
   separate from routine PR validation

### Harness and Release-Line Maintenance

Goal: keep repository maintenance flows reproducible while avoiding public
workflow details in user-facing docs.

Work:

1. keep `branch-policy.json` as the source of truth for release targets,
   default-development, and backport behavior
2. keep linked worktree metadata local under `.worktrees/`
3. keep shell wrappers thin; keep Python harness modules as the source of truth
   for orchestration, path logic, release checks, and project catalogs
4. keep the project catalog explicit and small, with published reference
   targets plus opt-in ephemeral GitHub checkout coverage
5. validate both root-checkout and linked-worktree flows end to end
6. stabilize output-path conventions for generation, static checks, browser
   checks, and published reference catalogs
7. add the minimum local override surface needed to test a local `verso`
   checkout or an external Blueprint project without hand-editing manifests
8. retire local workaround branches promptly once their content is either
   landed, deliberately ported, or recorded in this roadmap
9. keep PR and backport scaffolds branch-level: default-development PRs should
   pass an intentional branch title to `prepare-pr`, and paired backport
   scaffolds should read the public title of `--main-pr` instead of inheriting
   the last local commit subject

## Design Candidates

These are useful ideas, but they should not displace the active workstreams
above until the semantics are clearer.

1. split `blueprint_summary` into a user-facing overview/work-queue page and a
   maintainer-oriented audit/dashboard page
2. keep the default summary focused on progress, blockers, and next ready work;
   move owner/tag rollups, dependency insights, and metadata audit to the
   maintainer view
3. use compact status chips in summary and work-queue rows
4. revisit graph layout with a CSS-first page architecture so canvas sizing is
   less runtime-driven
5. fix the largest visual problems while staying close to the Manual style;
   [`BPC-0001`](./roadmap/cards/BPC-0001-visual-polish-within-manual-style/README.md)
   ranks them and records what is deferred, including serif prose
6. add Blueprint-specific search affordances only if Verso's generated search
   cannot cover the needed workflow
7. support per-chapter commands if real projects need chapter-local generated
   pages or diagnostics
8. attach source metadata to nodes where it improves navigation or maintenance

## Risks to Watch

1. silent divergence between local and global status rendering
2. preview regressions that compile-only checks will not catch
3. imported duplicate collisions for labels, groups, or authors
4. workflow drift across long-lived worktrees and branches
5. tracked local-worktree bookkeeping leaking into public repository files
6. drift between the documented template, any exported external template, and
   the eventual GitHub Action contract
