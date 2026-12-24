# `scripts/`

Repository-local maintainer tooling for `verso-blueprint`.

For package-facing Blueprint generation, use `lake exe vbp build` (see
[`../README.md`](../README.md) and [`../doc/GETTING_STARTED.md`](../doc/GETTING_STARTED.md)),
not the Python harness here. For full maintainer workflows, flags, Infoview
testing, cache ownership, and release-line procedures, see
[`../doc/MAINTAINER_GUIDE.md`](../doc/MAINTAINER_GUIDE.md). This file is a
directory map of what lives under `scripts/`.

## Common Entry Points

- `./scripts/validate-branch.sh` — full pre-merge validation (Lean tests,
  Python harness tests, `scripts/check_docs.py`, reference blueprints, test
  blueprints, and browser regressions)
- `./scripts/run-lean-tests.sh` — build and run `VersoBlueprintTests`, axiom
  policy checks, and Python source-schema integration checks
- `python3 scripts/check_docs.py` — verify Markdown links, anchors,
  `doc/README.md` index coverage, `UPC-*`/`BPC-*` card coverage, and script
  references
- `./scripts/generate-review-artifacts.sh` — rebuild full reference catalog +
  all or selected local test blueprints
- `./scripts/generate-reference-blueprints.sh` /
  `./scripts/validate-reference-blueprints.sh` — build or validate the
  release-selected reference catalog
- `./scripts/generate-test-blueprints.sh` /
  `./scripts/validate-test-blueprints.sh` — build or validate local curated and
  standalone test blueprints
- `./scripts/check-widget-vscode.sh` — isolated headless or `--interactive` VS
  Code + Lean 4 Infoview smoke check for `BlueprintGraph`
- `python3 -m scripts.blueprint_harness --help` — worktrees, branch/release
  checks, PR scaffolds, landing, toolchain bumps, and `lake-cache-gc`
- `python3 -m scripts.blueprint_reference_harness --help` — editable
  composition (`compose`), reference catalog ops, sync, editable clones, pin
  bumps, and `prune`
- `python3 -m scripts.blueprint_test_blueprints --help` — local test-blueprint
  listing (`list`, `list-json`), generation (`generate`, `generate-all`), and
  validation

## Directory Map

### Shell Wrappers & Lean Environment

- `validate-branch.sh` — full pre-merge validation entry point
- `run-lean-tests.sh` — Lean test suite, axiom audit, and schema checks
- `generate-review-artifacts.sh` — patch-review reference + test artifact runner
- `generate-reference-blueprints.sh` / `validate-reference-blueprints.sh` —
  wrappers for `blueprint_reference_harness {generate,validate}`
- `generate-test-blueprints.sh` / `validate-test-blueprints.sh` — wrappers for
  `blueprint_test_blueprints {generate,validate}`
- `check-widget-vscode.sh` — wrapper for `tests/integration/check_widget_vscode.mjs`
  with shared Lake cache wiring
- `lean-low-priority` — lowers scheduler priority for Lean/Lake commands and
  applies `with-blueprint-lake-cache`
- `with-blueprint-lake-cache` — resolves nearest `lean-toolchain` and sets up
  the shared `.worktrees/_lake-artifact-cache/<toolchain>/` environment
- `report-ci-disk-usage.sh` — CI disk-usage reporter for GitHub Actions jobs

### Maintainer Python CLIs & Harness Modules

- `__init__.py` — package marker for `python3 -m scripts.*`
- `blueprint_harness.py` — worktree, branch-policy, PR-scaffold, release-line,
  landing, and `lake-cache-gc` CLI
- `blueprint_reference_harness.py` — `compose`, reference generation/validation,
  editable clones, pin bumps, and `prune` CLI
- `blueprint_test_blueprints.py` — local test-blueprint fixture catalog
  (`#test_blueprint` markers, `tests/VersoBlueprintTests/TestBlueprintRegistryMeta.lean` and
  `tests/harness/test_blueprints.json`), generation, and validation CLI
- `blueprint_harness_backports.py` — backport exemption and release-line helper
  logic shared between `blueprint_harness` and `check_backport_pr`
- `blueprint_harness_branches.py` — branch-policy loading, checkout role
  checks, and release-ref resolution
- `blueprint_harness_changelog.py` — staged `doc/changelog/` fragment
  validation and `assemble-changelog` release assembly for `CHANGES.md`
- `blueprint_harness_cli.py` — shared `argparse` helpers
- `blueprint_harness_composition.py` — `compose` local override, toolchain
  validation, and Mathlib cache retrieval
- `blueprint_harness_manifest.py` — JSON manifest loading and field validators
- `blueprint_harness_paths.py` — worktree-aware `_out/` and reference cache
  path resolution
- `blueprint_harness_project_commands.py` — external project build/generate
  command construction and execution helpers
- `blueprint_harness_projects.py` — `tests/harness/projects.json` schema,
  release-target inheritance, and matrix serialization
- `blueprint_harness_references.py` — reference checkout, dependency cache
  warm-up, override, and prune helpers (ownership model in
  [MAINTAINER_GUIDE.md#external-reference-cache-ownership](../doc/MAINTAINER_GUIDE.md#external-reference-cache-ownership))
- `blueprint_harness_releases.py` — Lean release and RC ref normalization
- `blueprint_harness_toolchains.py` — `bump-toolchain` / `start-release-line`
  pin rewriting and manifest refreshes across root, `project_template`, and
  `tests/test_blueprints/*`
- `blueprint_harness_utils.py` — shared subprocess helpers
- `blueprint_harness_validation.py` — panel and browser regression command
  builders
- `blueprint_harness_worktrees.py` — untracked `.worktrees/` coordination
  metadata helpers

### CI Checks, Matrix Emitters, and Pages Staging

- `check_docs.py` — zero-dependency Markdown link, anchor, index, and script
  checker
- `check_backport_pr.py` — GitHub Actions `Paired Backport` policy validator
- `check_mathlib_pin_alignment.py` — verifies direct Lake dependency pins match
  `leanprover-community/mathlib4` for the active `lean-toolchain` and reports
  inherited overlap skew
- `check_math_lint_fresh_repo.py` — fresh-repo consumer smoke test for KaTeX
  linting
- `check_project_template_fresh_repo.py` — fresh-repo standalone smoke test for
  `project_template/`
- `emit_reference_release_matrix.py` — computes per-release CI build matrices
  for `reference-blueprints.yml`
- `emit_reference_deploy_matrix.py` — computes multi-release Pages deploy
  matrices for `reference-blueprints-deploy.yml`
- `reference_artifact_identity.py` — exact generated-site identity hashing for
  deploy cache admission
- `stage_reference_deploy_artifacts.py` — verifies cached/built deploy
  artifacts against fresh refs before Pages assembly
- `prepare_reference_blueprints_pages.py` — stages combined `_site/` artifacts
  (HTML, PDFs, and test-blueprint index) for GitHub Pages
- `reference_build_metrics.py` — captures generator phase timings, emits
  Actions summaries, and updates `/build-data/reference-blueprints.json`

### Browser / VIR Host Bundling & Inspection Tools

- `build-react-host.mjs` / `react-host-entry.mjs` / `graphviz-entry.mjs` /
  `math-entry.mjs` — bundle
  `src/VersoBlueprint/Commands/blueprint-react-host.mjs`,
  `src/VersoBlueprint/Commands/blueprint-graphviz-bundle.{mjs,LICENSES.txt}`, and
  `static-web/math.js` (`npm run build:react-host`, `npm run check:react-host`)
- `build-widget-host.mjs` / `widget-host-entry.mjs` / `widget-runtime.mjs` —
  bundle `src/VersoBlueprint/blueprint-widget-host.mjs`
  (`npm run build:widget-host`, `npm run check:widget-host`)
- `manifest-fields.lean` — Lean script inventorying manifest structure fields
  and ownership roles (`scripts/lean-low-priority lake lean scripts/manifest-fields.lean`)
- `bench_vir_page_ui.py` — local Playwright benchmark harness for VIR page UI
  latency and rendering comparisons

## Read Next

- [`../doc/MAINTAINER_GUIDE.md`](../doc/MAINTAINER_GUIDE.md) — full maintainer
  workflows, testing progression, and CI/Pages details
- [`../doc/CONTRIBUTING.md`](../doc/CONTRIBUTING.md) — branch, commit, PR, and
  backport rules
- [`../doc/README.md`](../doc/README.md) — complete documentation index
