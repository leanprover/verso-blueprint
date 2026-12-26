# Blueprint Roadmap

This document tracks active repository-local engineering work for
`verso-blueprint`. Scoped upstream asks (`UPC-*`) and local cards (`BPC-*`)
live under [`roadmap/`](./roadmap/README.md).

For user authoring, APIs, architecture, and maintainer workflows, see
[`README.md`](./README.md), [`MANUAL.md`](./MANUAL.md), [`API.md`](./API.md),
[`DESIGN_RATIONALE.md`](./DESIGN_RATIONALE.md), and
[`MAINTAINER_GUIDE.md`](./MAINTAINER_GUIDE.md).

## Active Workstreams

### Realizations and Translation Semantics

The first phase captures canonical source, named realizations, directed
translations, and typed requirements in one admitted snapshot (see
[Realization model](design/REALIZATION_MODEL.md) and
[Realizations and translations](design/REALIZATIONS_AND_TRANSLATIONS.md)).

Open work:

- Richer prerequisite kinds, foreign source and proof providers, external
  artifact imports, source relocation and shared prerequisite queries (see
  [consumer pilot contracts](design/REALIZATIONS_AND_TRANSLATIONS.md#consumer-pilot-contracts-and-pending-extensions)),
  and task/Beam integrations.
- [ ] **Guard warm semantic fingerprint costs** ([#652](https://github.com/leanprover/verso-blueprint/pull/652)):
  measure a fixed batch of fresh insertions into small and large prewarmed
  sessions (excluding setup, using native measurements) and verify the test
  catches a retained reference to the committed cache.
- [ ] **Measure render cost on densely linked blueprints:** count how many
  declarations still need fingerprints for dependency selections when most
  nodes cite earlier work; compare capture time and peak memory with full
  assessment and verify identical selected bindings.
- [ ] **Measure repeated walks through unavailable imports:** exercise many
  declarations sharing a hidden dependency; confirm per-declaration source
  diagnostics and that failed walks never seed cached entries.

### Verification of Accepted Blueprint Data

V1 (assembly acceptance & resolver bridge), V2a (`ExternalRef.mergeSnapshots`
laws), V2b (facet/node membership laws), and leaf validation/realization laws
are implemented and audited by `AssemblyAxiomAudit.lean` and
`LeafValidationAxiomAudit.lean`. See [roadmap/verification.md](roadmap/verification.md)
for exact theorems and acceptance commands.

Next bounded milestones:

- **V3:** semantic environment coherence and accepted index exactness across
  registration and import transitions.
- **V4:** conservative completion lifted through snapshot merge and captured
  native assessment (coordinating coverage contracts with the axiom-analysis
  lane; no unverified global axioms).

<a id="declaration-previews-after-587"></a>
### Rendering, Typed Previews, and Duplication Retirement

Goal: replace the remaining rendered-fragment HTML cache with typed Lean
content shared across static pages, Cast popups, grafts, Slides, and Infoview
widgets (see [Shared rendering plan](./DESIGN_RATIONALE.md#shared-rendering-plan)).

Open work:

- [ ] **Navigation and Markdown in typed popups:** resolve docstring references
  through the manifest in the current document (valid destination link,
  keyboard-accessible preview-only control, or text), test Tab/Escape/focus
  restoration, and align Markdown token hovers and links.
- [ ] **Move beyond the [multi-block SSR fixture](./DESIGN_RATIONALE.md#shared-rendering-plan):**
  choose a build-time insertion point and handle folded blocks, custom
  headers and selective hydration. Compare build
  time, bytes and interaction latency once the rendering architecture
  stabilizes, before moving full pages and Slides.
- [ ] **Retire the remaining rendered-fragment HTML cache:** give remaining
  Manual extensions (`tech`, remote refs, project blocks, citations, external
  markup) typed lowerings/renderers, then remove the HTML store, fetches, deck
  copies, and insertion paths together.
- [ ] **Authored preview sources.** Selected directive previews identify their
  authored sources. Check which selections the site renders and which readers
  need original text before sharing payloads. Preserve alternative and omitted
  facets of included nodes, including selections that share the same text. Until
  then the document store also keeps the Verso prose that the page renders.
- [ ] **Lighter preview delivery:** lazily deliver Lean `codeData` so pages do
  not fetch and decode the full manifest for a few previews.
- [ ] **Measure typed popups and repeated group rows** ([#652](https://github.com/leanprover/verso-blueprint/pull/652)):
  measure cold/warm hover latency, output bytes, native chunk decoding, and
  repeated group rows in grafts/Slides on Sphere Packing and another large
  reference blueprint before optimizing React host or chunk caching.
- [ ] **Producer organization:** separate capture, dense export validation,
  packing, codecs, and static HTML; share deterministic chunk partitioning.
- [ ] **VIR host and memory use.** Evaluate the upstream lazy React provider
  and measure handle and Wasm memory retention across repeated mounts and
  chunk evictions.
- [ ] **Unified `DomScope` RAII lifetime owner and next VIR pin adoption**
  (follow-up to `#714`, `#721`–`#726`): adopt `lean-vir` `#406`, `#407`
  (`UPC-0046`, usable with today's lifetime guard or inside `DomScope`),
  `#408`, `#410`, and `#411` (`10de3ab0`); make `DomScope` own an `AbortSignal`
  from creation with `on`, `onSettled`, `signal.delay?`, `child`, and
  `addDisposer`, aborting **first** on `dispose` so teardown never runs with
  open listeners (and separating inline/relation teardown so an inline error
  cannot skip relation cleanup). Give each surface, relation panel opening,
  and template root a child scope to remove the five hand-managed hide timers
  and fix the pre-existing graph-variant hover-timer leak, reused-graph
  remount stale controller, and module-global hydrator leak across explicit
  page disposal/remount.
- [ ] **Self-describing store outcomes and public VIR dismiss stack**
  (follow-up to `#724`–`#726`): track self-describing manifest/HTML-cache
  outcomes in [#731](https://github.com/leanprover/verso-blueprint/pull/731)
  (using the existing promise contract — entry, `null` for missing, or
  rejection on failure — to remove `readManifestStatus`,
  `readHtmlCacheStatus`, and string-literal `"ready"` / `"error"` checks in
  `TypedPopup.lean`); once [`UPC-0047`](./roadmap/cards/UPC-0047-vir-public-dismiss-layer/README.md)
  lands in `lean-vir`, move Escape and outside-press dismissal onto VIR's
  shared dismiss stack and remove `isDismissEscape` and the four `document`
  `keydown` listeners.
- [ ] **Post-`#726` VIR page-UI hygiene:** extract a pure `Lru` value from
  `PageUi/Chunks.lean` for native `#guard` tests; remove redundant
  `ChunkLocator.revision` (already embedded in `chunkName`); split
  `TypedPreviews` into page-wide caches vs per-portal refs (`castStateRef`,
  `portalTarget?`); trim the redundant self-check in
  `tests/ManifestResolverOracle.lean` and stale `preview_runtime_chunks.test.mjs`
  naming / deleted-file tombstones; and trim or re-justify page pack gzip
  headroom (`539,021 / 540,000` bytes after `#726`) before the next page
  feature.
- [ ] **Richer source provenance UI:** expand compact source chips into fuller
  PDF/text excerpt and crop-overlay viewers while keeping source selection in
  Lean.

#### Performance work after the rendering architecture stabilizes

Record costs during migration. Defer tuning preview delivery, indexing,
React startup and chunk retention until the shared rendering and data paths
are stable. Keep a single Lean implementation of each selection rule.

- [ ] **Revisit the first label fallback.** With VIR running and the manifest
  loaded, the first lookup that needs candidates builds a per-file index.
  Local Chromium medians for this lookup were 10.5 ms on Sphere Packing
  (458 entries), 19 ms on Con Leche (1,008 entries) and 105 ms on a synthetic
  4,580-entry manifest. The previous JavaScript index took 0.2, 0.4 and
  1.5 ms respectively on the same inputs. These measurements vary with host
  load. Direct hits skip indexing and later fallbacks reuse the index.
  To remeasure, set `VBP_RESOLVER_BENCH_INPUT` to a generated manifest path
  and run [the full-manifest benchmark](../tests/browser/test_vir_manifest_resolver.py)
  (`test_data_api_full_manifest_costs`) in Chromium. Compare `firstFallbackMs`
  separately from startup and warm lookups. If indexing still dominates,
  evaluate batching host operations while preserving entry identity, alias
  order and lazy lookup.

#### Preview Duplication Inventory

Update or remove each row when the second implementation disappears (see
[Workflow Sources Of Truth](DESIGN_RATIONALE.md#workflow-sources-of-truth)):

| Remaining overlap | Where it lives | Removal criterion |
| --- | --- | --- |
| Manifest structural validation | VIR and the native oracle share `EntryKind`, label indexing and lookup policy. Native Lean checks canonical defaults. Key and source location checks still overlap in `preview-runtime-data.mjs` and the test oracle in `tests/ManifestResolverOracle.lean`. | Derive readers one record family at a time. Check pack size and keep direct-key lookups free of label scans. |
| Declaration and reference markup | Native `DeclSnippet.renderDeclSnippetHtmlWithHovers` / `PreviewBody.resolvedReferenceDescr` vs VIR `DeclSnippet.renderDeclSnippet` / `Manual.renderResolvedReference` | Pilot the [shared renderer](DESIGN_RATIONALE.md#shared-rendering-plan) on one complete block with readable static HTML, matching links/labels, keyboard nav, and destination-local hovers before deleting native markup. |
| Rich extensions separate delivery path | `PreviewManifest` fragments, `PageUi.Surface.renderPreviewContent`, `DeclSnippet.renderDeclList`, `Graft.RenderContext` | Add typed renderers for remaining kinds; remove the HTML store and insertion paths together. |

### Data Model and Authoring Gaps

- Remove the remaining duplicate data and processing steps
  - dependency graph page JSON repeating preview fields from the manifest
  - server-rendered pages repeating per-link preview attributes and
    code-summary templates repeating manifest declaration data
  - `authoredLabel` duplicating `label`, and graft-only folding flags
    (`foldCodeBlock`, `foldProofBlock`, `relationPanelsOpenOnHover`) on entries
  - restore imported hover docstrings inside `module` chapters once the
    `vbp`-owned capture worker combines chapter highlighting and the full
    environment in one process
  - repeated traversal-store decoding and validation-message assembly
- Extend `ProvedStatus.presentation` into a unified node-health record derived
  from `Data.NodeInventory` + external declaration checks.
- Reject invalid nested and duplicate declarations before mutating the active
  environment stack.
- Revisit external declaration footer/status semantics once out-of-workspace
  declarations distinguish declaration completeness from dependency
  completeness.
- Design unified role-indexed facet-body materialization (replacing the
  statement-only `RenderNode.defaultStatement` / `Attribute.Placement` /
  `Rosetta` split instead of bolting on a parallel `defaultProof` field as in
  closed `#683`) after Realization PRs A–C settle: decide whether
  `{graftNode}` and `{includeBlueprintModule}` materialize imported informal
  proof bodies uniformly for both chapter-authored and attribute-backed
  proofs, whether explicit Blueprint prose overrides an imported docstring
  fallback, and whether `{includeBlueprintModule}` should support
  `only`/`except` filters and interleaved module prose.
- Design attribute-side `parent`/owner/tag/effort/priority metadata without
  duplicating statement-block validation.
- Extract/upstream structural `Lean.Doc` conversion before designing typed
  adapters for custom Manual extensions, and capture exact definition/proof
  source once Lean exposes a reliable post-declaration range hook.

### Build Reliability, Delivery, and CI

- **Reclaim interrupted builds safely** ([#679](https://github.com/leanprover/verso-blueprint/pull/679)).
  Test a retry after the output parent appears, leaving a hidden stage in a
  higher directory. Cover interruption before the ownership marker is written
  too. Reclaim only stages proven to belong to the locked destination and
  preserve every `old/` recovery backup.
- **Module-level Lake input dependencies (`UPC-0019`):** avoid invalidating the
  entire `VersoBlueprint` library when one embedded asset changes.
- **Lake-native artifact cache management (`UPC-0020`, `UPC-0021`):** retire
  `scripts/with-blueprint-lake-cache` once Lake provides workspace-local cache
  configuration and editor compatibility.
- **Project scaffolding (`lake exe vbp new`):** add a user-facing scaffolding
  command matching `project_template/`.
- **Dedicated GitHub Action & PR preview deploys:** evaluate a reusable
  `verso-blueprint` GitHub Action, add PR preview deployment reusing the
  CI-assembled `_site` artifact, and keep canary deployment separate from
  routine PR checks.
- **Local upstream override surface:** add minimal maintainer CLI support for
  testing a local `verso` checkout or external Blueprint without hand-editing
  manifests.
- **Widget statement-target hardening** (extracted from closed `#631` without
  adding a fourth parallel location store): switch
  `Widget.moduleFromSourceLocation?` to `Lean.searchModuleNameOfFileName` and
  reject stale host-absolute or already-loaded-module `disk?` fallback paths
  in `Widget.statementTarget?`; revisit live empty-directive navigation only
  when `SourceData.Registration` unifies producer provenance.
- **Large-blueprint authoring & scaling gaps (FIR v2 empirical tracking, 152
  nodes / 615 decls on Lean `v4.37.1`):**
  - Opt-in elaboration-time check (`verso.blueprint.strictRefs`) for missing
    `(lean := "...")` references so renamed/moved declarations fail at chapter
    elaboration rather than silently exiting 0.
  - Prominent CLI SCC reporting and deduplicated `requirement-cycle` codes in
    `openRealizations` when coarse multi-decl grouping creates a node-level
    cycle that blocks proved downstream nodes.
  - Store package-relative source paths in `.olean`s (resolved via
    `LEAN_SRC_PATH` at site-build time) so Lake's shared artifact cache works
    across checkouts without forcing full `Chapters/*.olean` deletion.
  - Deduplicate repeated subject/preview metadata in `blueprint-manifest.json`
    and large chapter HTML pages (FIR v2 measured 26.5 MiB manifest and 14 MiB
    single-chapter HTML), and verify post-`#711`/`#729` capture latency and
    mixed-module warning behavior on FIR.
- **Targeted regression expansion:** add direct tests for preview-key
  normalization/JSON roundtrips and broader Python harness unit coverage.

## Design Candidates

- Split `blueprint_summary` into a user-facing overview/work-queue view and a
  maintainer audit/dashboard view with compact status chips.
- Revisit graph layout with a CSS-first page architecture so canvas sizing is
  less runtime-driven.
- Visual polish within the Manual style: tracked in
  [`BPC-0001`](./roadmap/cards/BPC-0001-visual-polish-within-manual-style/README.md).
- Blueprint-specific search affordances (only if Verso's search is
  insufficient) and per-chapter generated diagnostics/pages if needed.

## Risks to Watch

1. Silent divergence between local and global status rendering.
2. Preview regressions that compile-only checks miss.
3. Imported duplicate collisions for labels, groups, or authors.
4. Drift between `project_template/`, its exported Pages workflow, and any
   future GitHub Action or `vbp new` scaffolding.
