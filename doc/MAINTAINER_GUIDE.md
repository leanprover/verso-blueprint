# Blueprint Maintainer Guide

This guide covers repository-level maintenance for `verso-blueprint`: local
worktrees, testing and browser/Infoview checks, reference and test blueprints,
shared caches, CI/Pages workflows, and Lean release-line transitions.

- End-user docs: [project_template/README.md](../project_template/README.md),
  [GETTING_STARTED.md](./GETTING_STARTED.md), [MANUAL.md](./MANUAL.md),
  [API.md](./API.md)
- Policy & architecture: [CONTRIBUTING.md](./CONTRIBUTING.md),
  [DESIGN_RATIONALE.md](./DESIGN_RATIONALE.md), [ROADMAP.md](./ROADMAP.md),
  [roadmap/README.md](./roadmap/README.md), [scripts/README.md](../scripts/README.md)

## Command Model

Shell wrappers under [`scripts/`](../scripts/README.md) front common tasks;
three Python CLIs are the source of truth for flags, path resolution, and
orchestration:

- `python3 -m scripts.blueprint_harness --help`: worktrees, branch/release
  checks, PR scaffolds, landing, toolchain bumps, and Lake artifact cache GC
- `python3 -m scripts.blueprint_reference_harness --help`: editable external
  composition, reference generation/validation, status, sync, editable clones,
  pin bumps, and reference cache pruning
- `python3 -m scripts.blueprint_test_blueprints --help`: local test-blueprint
  listing (`list`, `list-json`), generation (`generate`, `generate-all`), and
  validation

### Shared Lake Artifact Cache

Run long Lean/Lake commands through `scripts/lean-low-priority`, which wraps
`scripts/with-blueprint-lake-cache`. It locates the nearest `lean-toolchain`
from the working directory and configures a shared content-addressed cache at
`.worktrees/_lake-artifact-cache/<toolchain>/`:

```bash
export LAKE_CACHE_DIR="$(scripts/with-blueprint-lake-cache --print-cache-dir)"
export LAKE_ARTIFACT_CACHE=true
export LAKE_RESTORE_ARTIFACTS=false
```

Cache-in-place artifacts are validated for `lake lean`, `lake exe vbp build`,
and `lean-beam` across the active release line (`v4.37.0` / Lean `v4.37.1`) and
maintained lines (`v4.36.0`, `v4.35.0`). Explicit `LAKE_CACHE_DIR`,
`LAKE_ARTIFACT_CACHE`, or `LAKE_RESTORE_ARTIFACTS` values take precedence;
`BP_LAKE_ARTIFACT_CACHE_ROOT` overrides only the shared root while keeping
toolchain partitioning. Inspect the effective environment with
`scripts/with-blueprint-lake-cache --print-config`.

Because cache partitions follow the nearest `lean-toolchain`, reference
projects on an RC (for example `v4.37.0-rc2`) stay isolated from the package
checkout's final toolchain (`v4.37.1`). Mutable `.lake` build trees remain
private to each worktree or project. To reclaim stale entries in
`.worktrees/_lake-artifact-cache/` (which `blueprint_reference_harness prune`
does not touch), run:

```bash
python3 -m scripts.blueprint_harness lake-cache-gc --dry-run
python3 -m scripts.blueprint_harness lake-cache-gc --max-age-hours 24 --artifact-grace-hours 6
```

Direct filesystem consumers of canonical `.lake/build` paths can opt into
`LAKE_RESTORE_ARTIFACTS=true` (see `UPC-0020`). `scripts/with-blueprint-lake-cache`
is transitional maintainer tooling tracked for upstream replacement in `UPC-0021`.

### Agent-Facing `vbp` Helper

`lake exe vbp ...` and `skills/verso-blueprint/` form the project-facing helper
surface for Blueprint generation and local coding-agent queries. End-user docs
treat `lake exe vbp build` as the normal generation workflow.

Generated output is trusted: generation builds the manifest and rendered
fragment cache together, fails on unresolved preview references, and replaces
output folders whole so no stale page survives a rebuild. There is no separate
audit command (`vbp check` was retired); editing or mixing generated files by
hand is unsupported. `vbp query` parses and validates selectors before reading
generated files, and `work-queue` reads the semantic node catalog without
reconstructing the graph.

Treat `vbp` JSON as fully unstable — it may change as agent workflows evolve
and is not part of the documented integration API. Prefer in-band discovery via
`lake exe vbp --help`, `lake exe vbp discover`, and
`lake exe vbp query selectors`.

## Validation and Local Testing

### Branch Validation Progression

Full pre-merge check (Lean tests, Python harness tests, `scripts/check_docs.py`,
reference blueprints, test blueprints, and browser regressions):

```bash
./scripts/validate-branch.sh
```

Cheaper targeted checks while iterating:

```bash
scripts/lean-low-priority lake build VersoBlueprint VersoBlueprintSite vbp   # production gate (no law modules)
scripts/lean-low-priority lake build \
  +VersoBlueprint.Contributions.Laws:olean \
  +VersoBlueprint.NodeAssembly.Laws:olean                 # law verification
./scripts/run-lean-tests.sh                               # Lean tests + Lake ownership + axiom policy + schema checks
python3 tests/integration/check_incremental_rebuilds.py   # incremental rebuild isolation across split libraries
python3 -m unittest discover -s tests/harness -p 'test_*.py'
python3 scripts/check_docs.py
./scripts/generate-test-blueprints.sh preview_runtime_showcase
./scripts/validate-test-blueprints.sh --skip-generate
```

- **PDF tests:** opt-in via `VBP_RUN_PDF_TESTS=1 ./scripts/run-lean-tests.sh`
  (real `lualatex` macro checks) or
  `./scripts/validate-test-blueprints.sh --run-real-pdf-smoke` (builds
  `project_template` with `--pdf` when `lualatex` is installed).
- **Schema check:** `./scripts/run-lean-tests.sh` runs Python integration
  checks requiring `tests/integration/requirements.txt`. Run standalone via
  `uv run --with-requirements tests/integration/requirements.txt python tests/integration/check_source_schema.py`.
- **Browser pytest:** run directly via
  `uv run --project tests/browser --locked --extra test python -m pytest tests/browser -q --browser chromium`.
  Harnessed runs use pytest-xdist (up to 4 workers); override with
  `VBP_BROWSER_WORKERS=1` or `-n <count>`.
- **Contribution scaling probe:** build once and invoke the binary directly
  (`indexed`, `assemble`, or slow `reference` mode):

```bash
scripts/lean-low-priority lake build blueprint-contribution-bench
scripts/lean-low-priority .lake/build/bin/blueprint-contribution-bench indexed 200 200
scripts/lean-low-priority .lake/build/bin/blueprint-contribution-bench assemble 200 200
```

- **Patch review artifacts** (full reference catalog + all or selected test
  blueprints):

```bash
./scripts/generate-review-artifacts.sh
./scripts/generate-review-artifacts.sh preview_runtime_showcase summary-blockers
```

### Browser Runtime, VIR Hosts, and Infoview Widget Checks

After editing browser TypeScript/JS modules, `scripts/react-host-entry.mjs`,
`scripts/graphviz-entry.mjs`, `scripts/math-entry.mjs`,
`scripts/widget-host-entry.mjs`, `scripts/widget-runtime.mjs`, or updating
`lean_vir`, rebuild and verify the committed bundles
(`src/VersoBlueprint/Commands/blueprint-react-host.mjs`,
`src/VersoBlueprint/Commands/blueprint-graphviz-bundle.mjs`,
`src/VersoBlueprint/Commands/blueprint-graphviz-bundle.LICENSES.txt`,
`static-web/math.js`, `src/VersoBlueprint/blueprint-widget-host.mjs`):

```bash
npm ci
npm run typecheck
npm run build:react-host && npm run check:react-host
npm run build:widget-host && npm run check:widget-host
node --test tests/preview_runtime_data.test.mjs tests/widget_graph.test.mjs
```

For the live VIR Infoview widget and document preview checks:

```bash
scripts/lean-low-priority lake build VersoBlueprintVirWidgetResources
uv run --project tests/browser --locked --extra test python -m pytest tests/integration/test_widget_graph.py -q --browser chromium
scripts/lean-low-priority lake build +VersoBlueprintTests.BlueprintWidget:olean +VersoBlueprintTests.BlueprintWidgetDocument:olean
scripts/lean-low-priority lake env lean --run tests/WidgetDocumentRpc.lean
./scripts/check-widget-vscode.sh
```

`./scripts/check-widget-vscode.sh` runs an isolated VS Code + Lean 4 Infoview
smoke check (Linux, Node >= 22, `code`, `leanprover.lean4`, `xvfb-run`) with
`scripts/with-blueprint-lake-cache` pre-wired. Headless runs fail on warning
banners by default (`--allow-warnings` opts out). Useful flags: `--theme
light|dark|hc|hc-light`, `--infoview-width <px>`, `--interactive`, `--workspace`,
`--file`, `--line`, `--screenshot`. For split chapter navigation checks:

```bash
./scripts/check-widget-vscode.sh --split --infoview-width 315 --theme light \
  --file tests/VersoBlueprintTests/BlueprintWidgetDocument.lean --line 14 \
  --expect-node gcd --click-node gcd --expect-jump-line 20-21 \
  --expect-preview-label gcd --no-check-hops
```

### Cover Feature Intersections

User-facing authoring behavior should be verified through its final rendered
surface, not only at the parser or environment boundary:

| Boundary | What to assert | Current attribute-first fixtures |
| --- | --- | --- |
| Declaration and import | persisted label, declaration association, dependencies, module ownership/order | `BlueprintAttribute.lean` (`Provider`, `HybridProvider`, `DefaultLabelProvider`) |
| Consumer traversal | numbering, folding/options, relation data, preview keys | `BlueprintAttributeRendering.lean`, `BlueprintPlacementContracts.lean` |
| Final rendering model | late dependencies, metadata/code across placement forms, occurrence options, document isolation | `BlueprintAttributeLateRendering.lean`, `LatePlacement.lean` |
| Final Manual HTML | statement body, code-only fallback, docstrings/math, code-panel disclosure | `BlueprintAttributeRendering.lean` |
| Docstring references | persisted dependencies, forward/link-only refs, exclusions, first-body ownership, fallbacks | `BlueprintDocstringReferences.lean`, `DocstringProvider.lean` |
| Generated site | embedded assets and external-declaration renderer | `preview_runtime_showcase`, `check_blueprint_code_panels.py` |
| Browser runtime | summary navigation to unique visible code rows, hydration | `test_preview_runtime_regressions.py` |

Require declaration hrefs to resolve to one unique emitted element and direct
Manual vs manifest/cache rendering to agree on supported content and facet
defaults. Browser tests for Manual pages should use
`blueprint_render_api_script` / `wait_for_blueprint_render_api` from
`tests/browser/support.py` (which import `-verso-data/blueprint-page-runtime.mjs`);
Slide tests should wait for `window.VersoBlueprint.slides.hydrate`.

### Embedded Text Inputs and Browser Assets

Embedded CSS/JS/MJS assets and the private `katex-lint.mjs` Node worker are
loaded via `include_str`. Root `lakefile.lean` and standalone fixtures declare
these files as Lake inputs and attach them to their owning libraries via
`needs`. Harnessed generation relies on those Lake dependency edges and must
not touch owner-module mtimes, delete cached outputs, or materialize canonical
`.olean` files.

Harness tests scan Lean sources for `include_str` references and verify that
Lake inputs cover them. When adding an embedded asset, keep it under a declared
filtered input or add an explicit `input_file` attached with `needs`, and keep
asset ordering in the Lean `BlueprintAssetBundle` definitions.

### Preview Data Artifacts

Each generated site writes `-verso-data/blueprint-manifest.json` and
`-verso-data/blueprint-html-cache.json` (see [API.md](./API.md)).

### Inspect manifest field ownership

To inspect manifest structure-field ownership, run:

```bash
scripts/lean-low-priority lake lean scripts/manifest-fields.lean
```

Each tab-separated row reports the wire record/JSON key, original Lean
projection, reviewed dependency-family role, and source of truth (advisory;
custom codecs, HTML, graphs, and CLI responses are outside this inventory).

## Reference and Test Blueprints

Keep the two artifact families distinct:

- **Reference blueprints:** external/catalog Blueprint projects built and
  published as release examples, configured by `branch-policy.json` (release
  ids, branches, baseline Lean/`verso` refs, backport policy, `deploy_pages`)
  and `tests/harness/projects.json` (project ids, git refs, `publish_reference`,
  and exact `reference_toolchain` overrides).
- **Test blueprints:** local rendering/browser fixtures declared by
  `#test_blueprint` in individual Lean tests (curated docs) and
  `tests/harness/test_blueprints.json` (standalone packages:
  `preview_runtime_showcase`, `visual_inspection`).

### Reference Catalog Rules and Commands

Inspect active projects and build or validate them for the current checkout's
release line (switch branches instead of forcing a different release):

```bash
python3 -m scripts.blueprint_reference_harness projects
python3 -m scripts.blueprint_reference_harness status
python3 -m scripts.blueprint_reference_harness release-status
./scripts/generate-reference-blueprints.sh
./scripts/validate-reference-blueprints.sh
python3 -m scripts.blueprint_reference_harness generate --project spherepackingblueprint
python3 -m scripts.blueprint_reference_harness validate --project project-template --run-lean-tests
```

Key catalog invariants:

- **One target per external project:** move a project's target forward when it
  advances rather than accumulating legacy targets; manifest loading rejects
  multi-target external entries.
- **Monotonic same-family toolchain rule:** an external project's top-level
  `lean-toolchain` is immutable and must match `reference_toolchain` (or the
  release baseline), stay in the same Lean release family as VBP, and never be
  newer than VBP (for example, VBP on `v4.37.1` may build a project pinned to
  `v4.37.0-rc2`, while VBP/Verso stay on the release target).
- **Pausing a reference during migration:** set `publish_reference: false`
  while keeping its pin selectable via `--project`; restore `true` and drop
  obsolete `reference_toolchain` overrides together once validated.
- **Local override & committed manifests:** external projects should commit
  `lake-manifest.json`; the harness ephemerally rewrites the cloned
  `lakefile.lean` `VersoBlueprint` git dependency to the local checkout and
  runs `lake update` without rewriting `lean-toolchain`.
- **Phase timings:** pass `--verbose` for live generator phase logs, or
  `--record-build-metrics` to write `build-metrics.json` (total command time
  plus every `Blueprint: finished <phase> in <ms>ms` line). Reference CI
  aggregates these into `/build-data/reference-blueprints.json` (retaining 50
  snapshots and warning advisories only above both +20% and +1s against a
  matching revision/toolchain baseline).
- **Project-local option docs:** keep project-specific option policies in their
  owning repo (e.g.
  [`ejgallego/verso-noperthedron/OPTIONS.md`](https://github.com/ejgallego/verso-noperthedron/blob/main/OPTIONS.md)).

### Composing an Arbitrary External Blueprint

To test this `VersoBlueprint` checkout against an editable local Blueprint
without adding it to `tests/harness/projects.json`:

```bash
python3 -m scripts.blueprint_reference_harness compose /path/to/source-checkout \
  --project-root blueprint \
  --id local-blueprint
```

`compose` writes `_out/.../reference-blueprints/local-blueprint/` (rejecting
output paths overlapping the source checkout), temporarily overrides a
`VersoBlueprint` dependency and restores `lakefile.lean`/`lake-manifest.json`
afterward, enforces exact `lean-toolchain` release parity, and requires
`lake exe cache get` to succeed whenever Mathlib is in the Lake graph.

### Editable Reference Clones and Pin Rollouts

Editable reference clones live under `.worktrees/_reference-blueprints/edit/<checkout>/`
and are untouched by `sync`, `generate`, or `prune`:

```bash
python3 -m scripts.blueprint_reference_harness edit <project-id> [--branch feat/...]
python3 -m scripts.blueprint_reference_harness bump-verso-blueprint --project <project-id> --ref <ref> --generate --commit
python3 -m scripts.blueprint_reference_harness prune --dry-run
python3 -m scripts.blueprint_reference_harness prune
```

### Test Blueprints

```bash
./scripts/generate-test-blueprints.sh
./scripts/generate-test-blueprints.sh state-showcase summary-blockers
./scripts/validate-test-blueprints.sh -k preview
python3 -m scripts.blueprint_test_blueprints list-json   # standalone fixtures only (no Lean)
```

For a curated site, add its catalog entry in
[`TestBlueprintRegistryMeta.lean`](../tests/VersoBlueprintTests/TestBlueprintRegistryMeta.lean).
Mark the point in its test source where the document has all its declarations
and associations. Later declarations can change dependencies and completion.

```lean
#test_blueprint "hover-link" hoverLinkDoc.toPart
```

Import the owner in
[`TestBlueprintRegistryCoverage.lean`](../tests/VersoBlueprintTests/TestBlueprintRegistryCoverage.lean).
`lake test` checks that every slug has exactly one marker and one catalog
entry. Ordinary elaboration records the marker without generating its site.

`generate-test-blueprints.sh` replaces the former `blueprint-test-docs`
executable for rendering. It checks the catalog, groups the selected slugs
by owner and runs `lake lean` once per selected source. A selected marker
passes a fresh typed model directly to the site renderer. The harness stages
all requested curated sites until their files finish elaborating successfully.
The combined index is under `_out/.../test-blueprints/index.html`.

## Output Layout

- Root checkout: `_out/reference-blueprints/<project-id>/` and
  `_out/test-blueprints/<slug>/`
- Linked worktree: `_out/<worktree>/reference-blueprints/<project-id>/` and
  `_out/<worktree>/test-blueprints/<slug>/`

Inspect all resolved paths for the current checkout with
`python3 -m scripts.blueprint_harness paths`.

## External Reference Cache Ownership

Every external git-checkout project source has one `reference_source_identity`
derived from repository URL, project root, and pinned source ref (independent
of the current `VersoBlueprint` checkout or release label). Local and CI
matrices serialize this identity and its dependency paths identically:

| Role | Path | Ownership |
| --- | --- | --- |
| Lake artifact cache | `.worktrees/_lake-artifact-cache/<toolchain>/` | Shared, content-addressed; never moved/copied into a private `.lake` tree; GC via `lake-cache-gc` |
| Disposable source checkout | `.worktrees/_reference-blueprints/cache/<source-identity>/` | Shared; refreshed by `sync`, safe to `prune` |
| Warmed dependencies | `.worktrees/_reference-blueprints/deps/<source-identity>/{packages,path-builds}/` | Shared; stays resident while consumers copy from it |
| Validation checkout | `.worktrees/_reference-blueprints/by-worktree/<checkout>/<source-identity>/` | Owned by one root checkout or linked worktree |
| Editable reference clone | `.worktrees/_reference-blueprints/edit/<checkout>/` | Manual developer checkout; untouched by `sync`/`generate`/`prune` |
| Generated site | `_out/.../reference-blueprints/<project-id>/` | Output artifact; never stored in a dependency cache |

Dependency packages and path-build trees are **copied** (`rsync`, required on
`PATH` for external `sync`/`generate`/`validate`) from the shared cache into
each validation checkout rather than moved, so multiple worktrees can seed from
one warmed cache and interrupted runs never corrupt it. (Note: `rsync` warm-up
does not yet provide transactional concurrency across simultaneous writers.)
After warm-up, the disposable source checkout's duplicate `.lake/packages/`
copy is deleted while the shared dependency cache stays resident.

## Parallel Worktree Coordination

Start implementation work in a linked worktree under `.worktrees/`, keeping the
root checkout as the clean base:

```bash
python3 -m scripts.blueprint_harness release-status --require-sync
python3 -m scripts.blueprint_harness require-branch-role default_dev
python3 -m scripts.blueprint_harness create-worktree <name> --owner <agent> --lock --priority P1 --summary "<text>" --scope <path>
python3 -m scripts.blueprint_harness create-worktree <name> --lightweight   # docs/Python-only work
```

`create-worktree` bases on `origin/<default-dev-branch>` by default (pass
`--base <release-ref>` for backports), syncs root `.lake/` (skip with
`--skip-sync`), and seeds reference clones (skip with `--skip-reference-sync`),
or pass `--lightweight` to skip both. Afterward, `generate`
and `validate` reuse the worktree's `.lake/` (avoiding local rebuilds unless
`--allow-local-build` is passed); refresh explicitly with:

```bash
python3 -m scripts.blueprint_harness sync-root-lake
python3 -m scripts.blueprint_reference_harness sync
```

Local coordination state is untracked under `.worktrees/`:
- `.worktrees/_meta/_root.json` and `.worktrees/_meta/<name>.json`: manual
  source of truth (`owner`, `lock`, `priority`, `summary`, `status`, `scope`).
- `.worktrees/registry.json`: generated snapshot refreshed by `worktree-list`.

Lifecycle commands:

```bash
python3 -m scripts.blueprint_harness worktree-list
python3 -m scripts.blueprint_harness worktree-claim <name> --unlock --priority P0 --status review
python3 -m scripts.blueprint_harness worktree-status <name>
python3 -m scripts.blueprint_harness worktree-release <name>
python3 -m scripts.blueprint_harness worktree-prune-candidates
python3 -m scripts.blueprint_harness worktree-retire <name> --dry-run
python3 -m scripts.blueprint_harness worktree-retire <name> --merged-pr <number>
```

`worktree-retire` removes a merged clean worktree, deletes its local branch,
and prunes its stale reference clones. Pass `--merged-pr <number>` after a
GitHub squash merge (or to clean up an interrupted retirement) so the harness
verifies the merged PR head SHA, head branch, and base branch before deleting
the local branch. Only retire worktrees or branches created/landed by your own
session unless explicitly asked.

## PR Scaffolds, Backports, and Landing

Policy lives in [CONTRIBUTING.md#pull-request-conventions](./CONTRIBUTING.md#pull-request-conventions).
Harness commands:

```bash
python3 -m scripts.blueprint_harness prepare-pr
python3 -m scripts.blueprint_harness prepare-backports
python3 -m scripts.blueprint_harness prepare-backport-pr <release> --main-pr <pr>
python3 -m scripts.blueprint_harness prepare-backport-pr --all-required --main-pr <pr>
python3 -m scripts.blueprint_harness land-release <branch> [--cleanup]
```

- `prepare-backport-pr --main-pr <pr>` reads the PR title, source branch, and
  commit series from GitHub (works after merge too; `--main-title` /
  `--source-branch` are offline fallbacks) and emits the `git cherry-pick -x`
  sequence and `backport-<release>` label.
- `land-release` runs from a clean, in-sync root release branch and only
  fast-forwards; `--cleanup` also retires the source worktree and branch.

## Toolchains and Lean Release Lines

### Bump Toolchain Within a Release Line

```bash
python3 -m scripts.blueprint_harness bump-toolchain 4.37-rc2
python3 -m scripts.blueprint_harness bump-toolchain v4.37.1 --skip-validation
```

`bump-toolchain` rewrites managed `lean-toolchain` files, updates direct pins
in `lakefile.lean` (`verso`, `verso-slides`, `subverso`, `proofwidgets`,
`lean_vir`, `verso-cast`, `rosetta` / `verso-rosetta`; override individually
with `--verso-ref`, `--verso-slides-ref`, `--subverso-ref`,
`--proofwidgets-ref`, `--lean-vir-ref`, `--verso-cast-ref`, `--rosetta-ref`),
updates `project_template`'s `VersoBlueprint` pin, refreshes committed
manifests for the root package, `project_template`, and every standalone
package under `tests/test_blueprints/` (`preview_runtime_showcase`,
`visual_inspection`), syncs in-repo RC target metadata, and runs validation
unless `--skip-validation` is passed.

### Start or Retire a Lean Release Line

From a newly created release branch (e.g. `v4.37.0`) branched from the previous
default-dev branch:

```bash
python3 -m scripts.blueprint_harness start-release-line 4.37-rc1 --keep-maintenance 0 --keep-release-targets
python3 -m scripts.blueprint_harness prepare-pr --release-line-bootstrap
```

- `--keep-maintenance COUNT`: number of inherited maintenance lines to keep as
  required backport targets (`0` drops all backport requirements; omitting it
  retains every inherited line).
- `--keep-release-targets`: preserves existing release targets in
  `branch-policy.json` and `tests/harness/projects.json` (for Pages
  publication) even when retired from required backports.
- `start-release-line` runs the toolchain/manifest updates above across root,
  `project_template`, and `tests/test_blueprints/*`, updates
  `branch-policy.json`, updates in-repo CI fixtures in
  `tests/harness/projects.json`, removes retired targets, and rewrites the
  managed backport lines in `.github/PULL_REQUEST_TEMPLATE.md`.
- On each retained maintenance branch, commit only the policy update printed by
  `start-release-line` (never backport the toolchain bump itself):
  `python3 -m scripts.blueprint_harness set-default-dev-branch <new-ref>`.
- To retire the oldest maintenance line on an active default branch (once no
  external reference remains on it), run:

```bash
python3 -m scripts.blueprint_harness retire-release-line <oldest-release> [--keep-release-target]
python3 -m scripts.blueprint_harness prepare-pr --release-line-retirement <oldest-release>
```

`--keep-release-target` removes the branch from `required_backport_branches`
while keeping its release target entry for Pages deployment.

### Cutting Immutable Release Tags and Checking Mathlib Pin Alignment

Downstream Mathlib workspaces rely on two release-hygiene invariants:

1. **Direct dependency pin alignment with `mathlib4`:** every direct dependency
   that overlaps with `leanprover-community/mathlib4` (for example
   `proofwidgets`) must match the commit pinned by `mathlib4` for the same
   `lean-toolchain`, so `lake update` and `lake exe cache get` work without
   manual overrides. Run:

```bash
python3 scripts/check_mathlib_pin_alignment.py
```

Direct overlaps fail on commit or URL mismatch; inherited overlaps pulled
through upstream dependencies (for example `plausible` or `Cli` via `verso`)
are reported as advisory warnings (pass `--strict-inherited` to fail on them).
The `Harness Tests` job in `.github/workflows/ci.yml` runs this check with
`--allow-missing-mathlib-ref` on every PR and `v*` push.

2. **Assemble staged changelog fragments:** before cutting a release tag, join
   staged entries from `doc/changelog/` into `CHANGES.md`:

```bash
python3 -m scripts.blueprint_harness assemble-changelog v4.37.1 --dry-run
python3 -m scripts.blueprint_harness assemble-changelog v4.37.1
```

3. **Immutable annotated release tags:** after landing a release-ready commit
   on a release branch, plan or create an annotated tag matching
   `lean-toolchain` (`v4.37.1`, then `v4.37.1-bp.1`, `v4.37.1-bp.2`, … for
   additional cuts on the same Lean version):

```bash
python3 -m scripts.blueprint_harness release-tag --check-mathlib-pins
python3 -m scripts.blueprint_harness release-tag --check-mathlib-pins --create
```

`release-tag` never pushes automatically; push explicitly with
`git push origin <tag>` once verified.

## CI and Pages

### Workflows

| Workflow | Purpose |
| --- | --- |
| `.github/workflows/ci.yml` | Main PR and `v*` push verification |
| `.github/workflows/incremental-rebuilds.yml` | Scheduled and manual verification of split-library incremental rebuild isolation via `tests/integration/check_incremental_rebuilds.py` |
| `.github/workflows/backport-discipline.yml` | Enforces paired backport / bootstrap / retirement PR contracts via `scripts/check_backport_pr.py` |
| `.github/workflows/blueprint-pages.yml` | Reusable GitHub Pages build/deploy workflow (copied verbatim into `project_template/.github/workflows/blueprint-pages.yml`) |
| `.github/workflows/reference-blueprints.yml` | Builds `publish_reference: true` reference projects (with PDFs) and test blueprints per release; stages `_site/` when `deploy_pages: true` |
| `.github/workflows/reference-blueprints-deploy.yml` | Controller workflow that validates all published heads and publishes the combined GitHub Pages site |
| `.github/workflows/publish-reference-blueprints.yml` | Reusable build-and-stage workflow invoked by `reference-blueprints-deploy.yml` |

### `ci.yml` Jobs

| Job | Trigger | Checks |
| --- | --- | --- |
| `Blueprint Build` | PR & `v*` push | `lake build VersoBlueprint VersoBlueprintSite vbp` (production gate without law modules) |
| `Blueprint Tests` | PR & `v*` push | Contribution/assembly law oleans, `run-lean-tests.sh` (Lean tests + Lake ownership guard + axiom policy), assessment & semantic-binding freshness, `rosetta-docs` plan + `tests/lsp/check_vbp_replay.py`, `check_math_lint_fresh_repo.py` |
| `VIR Client` | PR & `v*` push | VIR vs native browser comparison, `VersoBlueprintVirWidgetResources`, `check:react-host`, `check:widget-host`, `widget_graph.test.mjs`, Playwright widget tests, `WidgetDocumentRpc.lean` |
| `Browser Regressions` | PR & `v*` push | Generates and validates all curated + standalone test blueprints and Playwright regressions |
| `Harness Tests` | PR & `v*` push | Python-only (no Lean/Lake): `unittest discover -s tests/harness`, `compileall -q scripts`, `python3 scripts/check_docs.py`, `python3 scripts/check_mathlib_pin_alignment.py --allow-missing-mathlib-ref` |
| `Browser Runtime Checks` | PR & `v*` push | `npm run typecheck`, `node --test tests/preview_runtime_data.test.mjs` |
| `Project Template Fresh Repo` | PR only | `actionlint` across all workflows, `cmp` on `blueprint-pages.yml` copy, `check_project_template_fresh_repo.py` |

### Reference Matrix Replay and Pages Deployment

- Replay `reference-blueprints.yml`'s release-matrix decision locally with a
  saved event JSON:
  `python3 scripts/emit_reference_release_matrix.py --github-event pull_request event.json`
  (or `push` / `workflow_dispatch`; omit `--github-event` to inspect the local
  catalog). On maintenance lines, the workflow reads the default-development
  branch's controller catalog unless the PR/push itself modifies the catalog.
- Automatic Pages publication (`reference-blueprints-deploy.yml`) triggers
  after a passing same-repo push of `reference-blueprints.yml` once every
  published release head and the controller commit have green push runs (manual
  dispatch on the default branch bypasses the wait). Only the default-dev
  release target adds `--pdf` during deploy unless expanded. A run that decides
  not to publish shows the reason as a warning.
- Deployments run one at a time. A merge does not cancel a running deployment.
  The newest waiting run publishes next. A first attempt can publish after the
  default branch advances. A retry requires unchanged branch heads, so it cannot
  replace a newer site.
- Exact-identity caching (`scripts/reference_artifact_identity.py`,
  `scripts/stage_reference_deploy_artifacts.py`) keys each deploy matrix entry
  by `(release_id, project_id, one-project manifest, release-branch commit)`
  with no prefix fallback; staging independently recomputes identities against
  fresh GitHub refs and strips identity metadata before Pages upload.
- Staging helper (`python3 ./scripts/prepare_reference_blueprints_pages.py`)
  handles both single-release (`_site/reference-blueprints/<project-id>/`) and
  combined deploy (`_site/reference-blueprints/<release-id>/<project-id>/`)
  layouts alongside `_site/test-blueprints/{index.html,preview_runtime_showcase/,visual_inspection/,<slug>/}`.
- When advancing the default-development branch, update the `github-pages`
  environment's deployment branch policy to allow the new default branch (if
  `Deploy Pages` fails immediately without step logs, check this policy first).
