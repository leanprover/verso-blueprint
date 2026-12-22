# Blueprint Maintainer Guide

Last updated: 2026-08-20

This document is the repository-level workflow guide for maintaining Blueprint
support in `verso-blueprint`, its in-repo validation projects, and its
published reference blueprints.

It focuses on:

- generation and validation commands
- output locations
- CI and GitHub Pages publication for the published subset of the validation
  catalog
- linked-worktree usage
- repository-local policy for the validation harness and reference-project
  tooling

End-user onboarding lives in
[`../project_template/README.md`](../project_template/README.md),
[`GETTING_STARTED.md`](./GETTING_STARTED.md), [`MANUAL.md`](./MANUAL.md), and
[`API.md`](./API.md).
Architecture background lives in [`DESIGN_RATIONALE.md`](./DESIGN_RATIONALE.md).
Planned cleanup and follow-up work live in [`ROADMAP.md`](./ROADMAP.md) and the
card index under [`roadmap/`](./roadmap/).

## Scope

This is a maintainer document for this repository. It is not the end-user guide
for starting a Blueprint project or learning every Blueprint directive.

## Command Model

The shell wrappers are the normal front door for day-to-day work. The Python
modules are the canonical source for flags, path resolution, and orchestration:

- `blueprint_harness` handles worktrees, branch/release checks, PR scaffolds,
  landing, toolchain bumps, and local coordination
- `blueprint_reference_harness` composes editable user-provided Blueprints and
  handles reference-project generation, validation, status, sync, editable
  checkouts, pin bumps, and pruning
- `blueprint_test_blueprints` handles local test-blueprint listing,
  generation, and validation

Start from the help text instead of copying flag lists into docs:

```bash
python3 -m scripts.blueprint_harness --help
python3 -m scripts.blueprint_reference_harness --help
python3 -m scripts.blueprint_test_blueprints --help
```

### Shared Lake Artifact Cache

Long Lean and Lake commands run through `scripts/lean-low-priority`, which in
turn applies `scripts/with-blueprint-lake-cache`. The wrapper discovers the
nearest `lean-toolchain` from the command's working directory and initializes a
repository-shared cache at:

```text
.worktrees/_lake-artifact-cache/<toolchain>/
```

The default environment is equivalent to:

```bash
export LAKE_CACHE_DIR="$(scripts/with-blueprint-lake-cache --print-cache-dir)"
export LAKE_ARTIFACT_CACHE=true
export LAKE_RESTORE_ARTIFACTS=false
```

Cache-in-place artifacts are supported by `lake lean` and `lake exe vbp build`
on the maintained v4.36 and v4.35 release lines. The `lean-beam` language-server
workflow was also validated on the former v4.33 line. Explicit
`LAKE_CACHE_DIR`, `LAKE_ARTIFACT_CACHE`, and `LAKE_RESTORE_ARTIFACTS` values
take precedence. Use
`scripts/with-blueprint-lake-cache --print-config` to inspect the effective
configuration. `BP_LAKE_ARTIFACT_CACHE_ROOT` changes only the shared root while
retaining toolchain scoping; it is useful for isolated measurements.

The nearest-toolchain rule is important for reference projects that remain on
an RC within the current release family. Their artifacts occupy a different
cache directory from the package checkout's final-release toolchain. The
shared cache is content-addressed and may be pruned as a unit for one toolchain;
mutable `.lake` build directories remain private to each worktree or project.
Use `scripts/with-blueprint-lake-cache --print-cache-dir` from the intended
project directory to resolve the exact toolchain partition before inspecting or
manually pruning it; the reference-cache `prune` command does not manage Lake's
artifact cache.
Consumers that independently read canonical `.lake/build` paths can opt into
restoration; the narrower editor compatibility investigation remains recorded
in UPC-0020.

Treat `scripts/with-blueprint-lake-cache` as transitional maintainer tooling,
not a permanent package interface. UPC-0021 tracks the Lake-native,
workspace-local configuration and administration surface required to remove it
without imposing VBP's cache policy on downstream packages.

### Agent-Facing `vbp` Helper

`lake exe vbp ...` and `skills/verso-blueprint/` are maintained as the
project-facing helper surface for Blueprint generation and local coding-agent
queries. End-user docs should present `lake exe vbp build` as the normal
rendering workflow; it discovers the project generator entry point and invokes
it internally.

Generated output is trusted. Generation builds the manifest and the
rendered-fragment cache together and fails instead of writing a preview
reference that does not resolve, and each build replaces its output folders
whole, so no stale page survives a rebuild. There is no separate audit command;
editing or mixing generated files by hand is unsupported. The `work-queue` selector reads the manifest's semantic node catalog and skips graph reconstruction. Query
arguments are parsed into a validated plan before any generated file is read,
so unknown or malformed selectors fail without paying manifest-decoding cost.

Treat `vbp` JSON as fully unstable. It may change within this repository as
agent workflows evolve, and is not part of the documented integration API.
Prefer in-band discovery through `lake exe vbp --help`,
`lake exe vbp discover`, and `lake exe vbp query selectors` instead of copying
selector lists or JSON shapes into long-lived docs.

The two generated artifact families serve different purposes:

- reference blueprints are known Blueprint projects built and published as
  release validation examples; release targets in `branch-policy.json` and
  project targets in `tests/harness/projects.json` decide which projects are
  built and published for each Lean release line
- test blueprints are local rendering and browser-regression fixtures declared
  in `tests/VersoBlueprintTests/TestBlueprintRegistry.lean` and
  `tests/harness/test_blueprints.json`

Reference-project commands resolve the current checkout's release line by
default. `generate`, `validate`, and `sync` require a matching checkout release
line; switch branches instead of forcing a different release target.

Reference release metadata has two tracked sources of truth. `branch-policy.json`
owns release ids, branch names, baseline Lean toolchain refs, baseline `verso`
refs, default-development/backport policy, and the release-level Pages deploy
flag. `tests/harness/projects.json` owns project ids, external repository refs,
the `publish_reference` flag, and the exact `reference_toolchain` when an
external project is behind VBP within the same release family.
Matrix emitter scripts derive effective per-project `toolchain` and `verso_ref`
values from those two files. A project-target `rc` is reserved for VBP's own
in-repository fixtures, which move in lockstep with VBP. External reference
projects never select the VBP/Verso ref: their `reference_toolchain` controls
only the effective compiler, while the release target continues to control
VBP/Verso.

To pause automatic builds of one reference during a toolchain migration,
set its target's `publish_reference` to `false`. Keep its pin so the project
remains selectable with `--project`. Once the new pin builds and validates
with the release toolchain, remove any obsolete `reference_toolchain`
override and restore `publish_reference` to `true` in the same change.

## Everyday Workflows

### Start Implementation Work

Create implementation work in a linked worktree and keep the root checkout as
the stable base:

```bash
python3 -m scripts.blueprint_harness create-worktree <name> --owner codex --lock --priority P1 --summary "short description"
```

For docs, Python harness, or other work that does not need synced Lake
artifacts or warmed reference clones, prefer a lightweight worktree:

```bash
python3 -m scripts.blueprint_harness create-worktree <name> --lightweight
```

Before non-backport work, check the branch role and release sync state:

```bash
python3 -m scripts.blueprint_harness release-status --require-sync
python3 -m scripts.blueprint_harness require-branch-role default_dev
```

### Validate a Branch

For the full pre-merge check, run:

```bash
./scripts/validate-branch.sh
```

That command runs Lean tests, Python harness tests, reference blueprint
generation, test-blueprint generation, and configured panel/browser
regressions.

For rendering-specific changes, use a cheaper progression first:

```bash
scripts/lean-low-priority lake test
./scripts/generate-test-blueprints.sh preview_runtime_showcase
./scripts/validate-test-blueprints.sh --skip-generate
```

The production gate intentionally requests only the public library and CLI.
Use the standalone CLI target when that is the scope being checked, or both
production targets for the complete production gate:

```bash
scripts/lean-low-priority lake build vbp
scripts/lean-low-priority lake build VersoBlueprint vbp
```

The law modules import the production contribution and assembly definitions;
the production targets do not import the proof layer. CI verifies the laws
explicitly in the test job before the ordinary Lean test driver:

```bash
scripts/lean-low-priority lake build \
  +VersoBlueprint.Contributions.Laws:olean \
  +VersoBlueprint.NodeAssembly.Laws:olean
./scripts/run-lean-tests.sh
```

For contribution collision scaling, build the optional native probe and invoke
the executable directly so Lake startup is outside the measurement:

```bash
scripts/lean-low-priority lake build blueprint-contribution-bench
scripts/lean-low-priority .lake/build/bin/blueprint-contribution-bench indexed 200 200
scripts/lean-low-priority .lake/build/bin/blueprint-contribution-bench assemble 200 200
```

Arguments are mode, record count, and number of labels checked. Inputs have one
full production record per label; output is JSON with checked-label count and
elapsed nanoseconds, excluding input construction. `indexed` calls production
collision detection; `assemble` runs the complete production node assembler.
The optional `reference` mode reproduces the former exhaustive existential
decision for comparisons and can be very slow. Run paired modes in both orders
and retain raw observations; timings are evidence, not CI thresholds. The
ordinary test suite also exercises 200 actual registrations and compiled import
replay with concrete membership/index checks.

Bare `lake build` builds the package library and CLI default targets without
rebuilding the test suite; use `scripts/lean-low-priority lake test` (or
`./scripts/run-lean-tests.sh`) to build and run `VersoBlueprintTests`.

The `BlueprintTexMacros` real `lualatex` rendering checks are opt-in during
`lake test` / `./scripts/run-lean-tests.sh` so default Lean test runs stay fast:

```bash
VBP_RUN_PDF_TESTS=1 ./scripts/run-lean-tests.sh
```

The full `./scripts/run-lean-tests.sh` suite also runs Python integration checks,
including validation of Lean-serialized provenance fixtures against the generated
JSON Schema. Install `tests/integration/requirements.txt` in your Python
environment before running that suite (CI installs it automatically). To run the
schema check alone:

```bash
uv run --with-requirements tests/integration/requirements.txt python tests/integration/check_source_schema.py
```

PDF changes can add the optional real-engine smoke check:

```bash
./scripts/validate-test-blueprints.sh --run-real-pdf-smoke
```

The smoke check builds `project_template` with `--pdf`, verifies
`pdf/main.pdf`, and skips itself when `lualatex` is not installed.

Use browser pytest directly only when the patch changes browser runtime or
interaction behavior:

```bash
uv run --project tests/browser --extra test python -m pytest tests/browser -q --browser chromium
```

Harnessed browser validation runs pytest-xdist in parallel by default (up to 4
workers). Override the worker count with `VBP_BROWSER_WORKERS` (for example
`VBP_BROWSER_WORKERS=1` to run serially) or pass `-n <count>` directly.

For changes to the live Lean Infoview `BlueprintGraph` widget, run the
maintainer VS Code smoke harness (Linux with Node.js >= 22, local `code`, the
`leanprover.lean4` extension, and `xvfb-run` for headless runs):

```bash
scripts/lean-low-priority lake build VersoBlueprintTests.BlueprintWidget
./scripts/check-widget-vscode.sh
```

For changes to chapter navigation, check that the initial Preview appears
before the harness selects Split. Clicking the graph node should select the
definition in both the editor and the chapter while keeping the graph visible.
Repeat with a wider Infoview to check that the views fit side by side.

```bash
scripts/lean-low-priority lake build VersoBlueprintTests.BlueprintWidgetDocument
./scripts/check-widget-vscode.sh --split --infoview-width 315 --theme light \
  --file tests/VersoBlueprintTests/BlueprintWidgetDocument.lean --line 14 \
  --expect-node gcd --click-node gcd --expect-jump-line 20-21 \
  --expect-preview-label gcd --no-check-hops
```

The harness runs VS Code in an isolated temporary profile via
`scripts/with-blueprint-lake-cache` in the target `--workspace` so `lake serve`
reuses the worktree's shared artifact cache instead of reporting out-of-date
imports. Headless smoke runs disable VS Code Workspace Trust for the trusted
local checkout being tested; `--interactive` preserves the normal Workspace
Trust prompt on the current `DISPLAY`/`WAYLAND_DISPLAY`. Use `--workspace` /
`--file` / `--line` / `--screenshot` to check a local reference blueprint
checkout. Run `./scripts/check-widget-vscode.sh --help` for the full option
list.

### Cover Feature Intersections

User-facing authoring behavior should be tested through its final rendered
surface, not only at the parser or environment-extension boundary. For a feature
that crosses phases, cover the applicable rows of this matrix:

| Boundary | What to assert | Current attribute-first fixtures |
| --- | --- | --- |
| Declaration and import | persisted label, declaration association, dependencies, module ownership/order | `BlueprintAttribute.lean` with `BlueprintAttribute/Provider.lean`, `HybridProvider.lean`, and `DefaultLabelProvider.lean` |
| Consumer traversal | numbering, folding/options, relation data, preview keys | `BlueprintAttributeRendering.lean`, `BlueprintPlacementContracts.lean` |
| Imported informal proofs | explicit proof-facet lazy materialization without provider-document inclusion, late sibling proofs, dependency axes, unique destinations, repeated folding, and manifest/typed-body parity | `BlueprintImportedProofGrafts.lean` with `BlueprintAttribute/ProofProvider.lean` |
| Final rendering model | late dependencies, metadata and code through both placement forms; occurrence options and captured-document isolation | `BlueprintAttributeLateRendering.lean` with `BlueprintAttribute/LatePlacement.lean` |
| Final Manual HTML | statement body, code-only fallback, structural docstrings/math, code-panel disclosure state | `BlueprintAttributeRendering.lean` |
| Docstring references | persisted dependencies, forward links, link-only references, exclusions, first-body ownership, editor and panel fallbacks | `BlueprintDocstringReferences.lean` with `BlueprintAttribute/DocstringProvider.lean` |
| Generated site | embedded assets and the reusable external-declaration renderer | `preview_runtime_showcase` and `check_blueprint_code_panels.py` |
| Browser runtime | summary navigation to unique visible code rows; transformations and hydration | `test_preview_runtime_regressions.py` |

`BlueprintPlacementContracts.lean` checks crossed scenarios in both occurrence
orders: compact before full placement, opposite folding settings, statement and
proof defaults, independent local-numbered chapter modules, contributor-module
selection, and code-only previews with Markdown/TeX/blank witnesses or markup
rendering disabled. It also checks persisted-body round trips and diagnostics.
The docstring reference suite inspects recovered dependencies, not just emitted
error messages.

Require declaration hrefs to resolve to exactly one emitted element, and require
direct Manual and manifest/cache rendering to agree on supported content and
facet defaults. Substring presence alone cannot establish those properties.

When a new option or source form applies to more than one placement path, add
one compact cross-feature regression that exercises those paths together. A
unit test for each isolated component is not sufficient when data is projected
through the environment, traversal store, preview manifest, HTML cache, and
browser runtime.

Browser tests that exercise the private page runtime can use
`blueprint_render_api_script` or `wait_for_blueprint_render_api` from
`tests/browser/support.py`. Those helpers import
`-verso-data/blueprint-page-runtime.mjs` for regular Manual pages. Slide
fixtures should wait for `window.VersoBlueprint.slides.hydrate`, which is the
generated slide runtime's narrow rehydration hook, not a general render API.

### Embedded Text Inputs and Browser Assets

Several browser assets are embedded into Lean modules with `include_str`, for
example the preview runtime, graph, summary, bibliography, block, slide, and
math assets. The root `lakefile.lean` declares filtered CSS, JavaScript, and MJS
inputs, plus the out-of-tree math asset, and attaches them to the
`VersoBlueprint` library with `needs`. The preview showcase uses these same
assets.

The private `katex-lint.mjs` Node worker is also a declared text input, but it
is not a generated-site browser asset. `VersoBlueprint.MathLint` embeds that
worker in its own artifact and initializes it from Verso's public embedded
KaTeX string. It does not resolve package source or `.olean` paths at runtime.

Artifact-generation and validation flows rely on those Lake edges rather than
touching Lean sources, deleting cached outputs, or materializing canonical
`.olean` files. Both supported generation paths, `lake lean` and
`lake exe vbp build`, consume cache-in-place artifacts when
`LAKE_RESTORE_ARTIFACTS=false`. Set that variable to `true` only for an external
consumer that requires artifacts under `.lake/build`. After editing embedded
browser assets, prefer one of these paths:

```bash
./scripts/generate-test-blueprints.sh <slug>
./scripts/generate-reference-blueprints.sh
./scripts/validate-branch.sh
```

Harness tests discover textual `include_str` references directly from the Lean
source and verify that the root package and standalone showcase Lake inputs
cover them. When adding a new embedded text asset, keep it under a declared
filtered input or add an explicit `input_file`, and ensure that the owning Lean
library declares the input with `needs`. Keep browser-asset ordering in the Lean
`BlueprintAssetBundle` definitions; the coverage test protects only the build
dependency edge.

### Generate Review Artifacts

For patch review artifacts without the full validation stack, run:

```bash
./scripts/generate-review-artifacts.sh
./scripts/generate-review-artifacts.sh preview_runtime_showcase summary-blockers
```

This always rebuilds the full reference catalog and rebuilds all local test
blueprints unless you pass specific test-blueprint slugs.

### Work With Reference Blueprints

Inspect the active reference catalog before generating or validating:

```bash
python3 -m scripts.blueprint_reference_harness projects
python3 -m scripts.blueprint_reference_harness status
python3 -m scripts.blueprint_reference_harness release-status
```

Build or validate the release-selected catalog:

```bash
./scripts/generate-reference-blueprints.sh
./scripts/validate-reference-blueprints.sh
```

Use `--project` on the Python CLI to narrow a reference command, and use the
CLI help for the full flag surface:

```bash
python3 -m scripts.blueprint_reference_harness generate --project noperthedron
python3 -m scripts.blueprint_reference_harness validate --project project-template --run-lean-tests
```

To work on this package together with an editable user-provided Blueprint,
compose the external checkout directly rather than registering it in the
reference catalog:

```bash
python3 -m scripts.blueprint_reference_harness compose /path/to/source-checkout \
  --project-root blueprint \
  --id local-blueprint
```

The command builds the editable source against the current `VersoBlueprint`
checkout and writes `_out/.../reference-blueprints/local-blueprint/`. Each run
replaces that generated output so removed pages cannot survive from an older
composition. A custom output root must remain disjoint
from the source checkout; `compose` rejects output directories that contain or
sit inside that checkout. The command temporarily overrides either an official
Git dependency or a relative `verso-blueprint` path and restores the source
checkout's lakefile and manifest afterwards. The nearest `lean-toolchain`
inside the source checkout must select exactly the same Lean release as this
`VersoBlueprint` checkout; `compose` reports a mismatch without rewriting
either toolchain.

When the composed Lake graph contains Mathlib, the harness requires a
successful `lake exe cache get` before starting the build. This guarantees that
cache retrieval succeeds at command level before composition. Mathlib treats
individual remote-cache misses as warnings, however, so the harness cannot
currently prohibit Lake from compiling an unavailable artifact afterwards.

`compose` is intentionally independent of `tests/harness/projects.json`.
Projects belong in that manifest only when they are maintained release
validation or publication inputs.

Pass `--verbose` to `compose`, `generate`, or `validate` when you want each
Blueprint generator to print its own progress diagnostics during HTML
emission.

Pass `--record-build-metrics` to `generate` or `validate` when the phase
timings need to be retained. This option also enables generator `--verbose`
output, tees the normal build log unchanged, and writes `build-metrics.json`
beside each generated project artifact. The record contains the total
generator-command duration plus every canonical
`Blueprint: finished <phase> in <milliseconds>ms` measurement emitted by the
generator. In particular, single-page and multi-page HTML traversal remain
separate measurements rather than being inferred from the surrounding Lake
build time.

Reference Blueprint CI enables this recording by default. It aggregates the
per-project files into the Actions job summary and the published
`/build-data/reference-blueprints.json` report. The report retains the latest
50 snapshots and compares a run with the currently deployed baseline when the
reference source revision and Lean toolchain match. A total-command or phase
increase is marked as a regression warning only when it exceeds both 20
percent and one second; warnings are initially advisory so ordinary
hosted-runner variation cannot block a release. Full command and phase data
remains available in JSON even when a value does not cross the warning
threshold.

When editing an external reference repository, use an editable clone rather
than the disposable validation clones:

```bash
python3 -m scripts.blueprint_reference_harness edit <project-id>
python3 -m scripts.blueprint_reference_harness bump-verso-blueprint --project <project-id> --ref <ref> --generate --commit
```

### Iterate on Test Blueprints

Generate all local HTML-producing fixtures, or only selected slugs:

```bash
./scripts/generate-test-blueprints.sh
./scripts/generate-test-blueprints.sh state-showcase summary-blockers
```

Validate local fixtures and forward pytest filters when needed:

```bash
./scripts/validate-test-blueprints.sh
./scripts/validate-test-blueprints.sh -k preview
./scripts/validate-test-blueprints.sh --pytest-arg=-k --pytest-arg preview
```

The generated test-blueprint output has a browsable index:

- `_out/test-blueprints/index.html`
- `_out/test-blueprints/<slug>/`

In a linked worktree, the same tree lives under `_out/<worktree>/test-blueprints/`.

`python3 -m scripts.blueprint_test_blueprints list-json` reports the standalone
fixture manifest without invoking Lean. Curated-document metadata comes from
the Lean registry and is validated once, before `generate-test-blueprints.sh`
starts rendering artifacts.

### Prepare or Land PRs

Use the harness to generate public PR/backport scaffolds:

```bash
python3 -m scripts.blueprint_harness prepare-pr
python3 -m scripts.blueprint_harness prepare-backports
python3 -m scripts.blueprint_harness prepare-backport-pr <maintenance-release> --main-pr <pr>
python3 -m scripts.blueprint_harness prepare-backport-pr --all-required --main-pr <pr>
```

Use `git cherry-pick -x` for paired backport branches so the paired-backport
check can verify recorded source SHAs, commit count, and commit order. The
check intentionally does not require patch-id equality, because release-line
conflict resolution often changes the exact diff while preserving provenance.

Each paired backport PR should carry its scaffolded
`backport-<maintenance-release>` label, so release-specific queues remain
visible when several maintenance lines are active.

A change limited to `tests/harness/projects.json` updates release-specific
catalog metadata and may use an explicit backport exemption; do not recreate
that catalog target on older release branches. If the same PR changes scripts,
other tests, templates, or runtime files, it still requires the normal paired
backport.

Land reviewed local work from the clean root checkout:

```bash
python3 -m scripts.blueprint_harness land-release feat/some-branch
python3 -m scripts.blueprint_harness land-release feat/some-branch --cleanup
```

### Maintain Toolchains and Caches

Refresh a linked worktree from the root checkout and warm shared reference
clones:

```bash
python3 -m scripts.blueprint_harness sync-root-lake
python3 -m scripts.blueprint_reference_harness sync
```

To bump the Lean toolchain for the root package plus the tracked in-repo
fixtures, and pin the matching `verso` and `verso-slides` releases or release
candidates in the root package:

```bash
python3 -m scripts.blueprint_harness bump-toolchain 4.34-rc1
python3 -m scripts.blueprint_harness bump-toolchain v4.34.0 --skip-validation
```

That command rewrites the managed `lean-toolchain` files, rewrites the root
package's direct `require verso` and `require «verso-slides»` pins, refreshes
the committed manifests for the root package, `project_template`, and every
standalone package under `tests/test_blueprints/`, and by default runs the same
build/test validation pass that maintainers would otherwise do manually. It
also synchronizes the current release target's RC metadata for in-repo
reference projects; external project RC overrides remain explicit. Release
candidates use the official short RC name, for example `4.34-rc1`; the harness
writes the corresponding Lean, `verso`, and `verso-slides` tag ref, such as
`v4.34.0-rc1`.
The requested toolchain must belong to the checkout's current release line.
Pass `--verso-ref <tag>` only when the Lean toolchain ref and upstream `verso`
release tag need to differ, or `--verso-slides-ref <tag>` for the corresponding
Slides override.

### Start a New Lean Release Line

When Lean opens a new release line, create the new branch from the previous
default-development branch, then let the harness do the branch-local release
setup:

```bash
python3 -m scripts.blueprint_harness start-release-line 4.34-rc1 --keep-maintenance 1
```

`--keep-maintenance COUNT` declares the desired number of inherited maintenance
lines. It retires the remaining oldest contiguous suffix and must retain the
previous default-development branch. Omitting it retains every inherited line.

Run this from the new local branch, for example `v4.34.0`. The command:

- rewrites the managed `lean-toolchain` files, the root `verso` and
  `verso-slides` pins, and the committed manifests for the root package,
  `project_template`, and the preview showcase
- updates `branch-policy.json` so the new branch is the default-development
  line, the previous default-development branch becomes a required backport
  target, the requested oldest maintenance suffix retires, and the new release
  target is recorded
- adds the new release target to in-repo CI fixtures such as
  `project-template` and records their RC override while the root package is on
  a release candidate; fixtures remain explicitly selectable for validation
  but are not added to the public reference catalog
- removes retired release targets from the project catalog, including external
  projects that have no remaining maintained target
- rewrites the PR template's managed `Backport ...` lines from the resulting
  `branch-policy.json` backport sequence

For release candidates, use the official short RC name such as `4.34-rc1`.
The branch name remains the stable release branch, for example `v4.34.0`, while
the command pins the managed root-package files to `v4.34.0-rc1`.

External reference projects are not auto-pinned for a new release line. Add
their release-target refs only after those repositories have been updated and
validated on the new Lean release. If an external project still uses a release
candidate while VBP has moved further within that release family, record its
exact compiler, for example `"reference_toolchain": "v4.34.0-rc1"`, on that
project target in `tests/harness/projects.json`.

Do not backport the branch-start commit to retained maintenance lines: that
commit changes the actual Lean toolchain. Instead, update only the tracked
branch policy metadata on each retained branch so the harness recognizes it as
backport-only:

```bash
python3 -m scripts.blueprint_harness set-default-dev-branch <new-default-dev-toolchain>
```

Use the exact command printed by `start-release-line`. For version 2 policies,
`set-default-dev-branch` also adds the new branch's baseline release target when
the retained checkout does not have it yet and adds the corresponding target to
in-repo project metadata. Passing the printed RC ref preserves its target-level
RC pin. The command preserves the retained checkout's own Lean toolchain,
existing release targets, and required-backport list.

Commit that metadata-only change separately on each retained maintenance branch,
such as `v4.33.0`. Preserve its own Lean toolchain pin. Retired branches do not
receive this metadata update.

For the branch-start PR, run `prepare-pr --release-line-bootstrap`. This emits
`Backport ...: release-line bootstrap` for each resulting maintenance line.
Create the new release branch (for example `v4.36.0`) from the previous
default-development branch and target it when opening or retargeting the
bootstrap PR. If a contributor opens a bootstrap PR against the previous
default-development branch before the new branch exists, `reference-blueprints.yml`
skips incompatible old-release external reference builds while still building
and validating test blueprints on the new toolchain.
The paired-backport check accepts that status in draft and ready PRs only after
comparing the PR base with the head checkout and verifying that the Lean
toolchain and branch policy advance coherently. The previous default and an
ordered prefix of inherited maintenance lines must remain unchanged, but the
oldest contiguous suffix may retire as part of the bootstrap. It is distinct
from the documentation/metadata exemption path and does not create paired PRs
carrying the new toolchain onto older branches.

When retiring old maintenance lines from an existing release branch, use
`Backport ...: release-line retirement` for each removed line. The check
accepts this only when the default Lean toolchain and branch stay fixed, the
removed branches are the oldest contiguous suffix of the maintenance sequence,
and all remaining release targets are byte-for-byte equivalent in policy.
This makes the policy transition self-validating without constructing obsolete
backport projects solely to satisfy the policy being removed.

Run the retirement from a default-development worktree after every external
reference Blueprint has moved off the oldest maintenance line or has been
removed from the maintained catalog:

```bash
python3 -m scripts.blueprint_harness retire-release-line <oldest-maintenance-release>
python3 -m scripts.blueprint_harness prepare-pr --release-line-retirement <oldest-maintenance-release>
```

The first command checks the ordering and reference catalog before changing
`branch-policy.json`, `tests/harness/projects.json`, and the PR template. The
second emits the machine-checked retirement line even when no maintenance
branches remain afterward. A later `start-release-line` repopulates the PR
template through its managed backport marker.

To remove stale harness-managed reference caches and orphaned local clones:

```bash
python3 -m scripts.blueprint_reference_harness prune --dry-run
python3 -m scripts.blueprint_reference_harness prune
```

## Output Layout

In the root checkout, generated artifacts go under:

- `_out/reference-blueprints/<project-id>/`
- `_out/test-blueprints/<slug>/`

In a linked worktree, generated artifacts go under the shared repo-root preview
area:

- `_out/<worktree>/reference-blueprints/<project-id>/`
- `_out/<worktree>/test-blueprints/<slug>/`

To print the resolved paths for the current checkout, run:

```bash
python3 -m scripts.blueprint_harness paths
```

`paths` prints the canonical worktree-aware output, cache, and checkout
locations used by the harness.

It also prints the shared reference checkout cache root, dependency package
cache root, and the current checkout's local clone root.

## External Reference Cache Ownership

Every selected external git-checkout project source has one
`reference_source_identity`. Its readable prefix comes from the catalog project
id, and its digest is derived from the repository URL, project root, and
selected source ref. The identity
intentionally does not include the current Verso Blueprint checkout or release
label: all paths below represent the same pinned external source. The reference
and deploy CI matrices serialize this identity together with its canonical
dependency paths so local and CI cache layouts agree.

| Role | Path | Ownership |
| --- | --- | --- |
| Lake artifact cache | `.worktrees/_lake-artifact-cache/<toolchain>/` | Shared and content-addressed; never moved or copied into a consumer's private `.lake` tree |
| Disposable source checkout | `.worktrees/_reference-blueprints/cache/<source-identity>/` | Shared; refreshed by `sync` and safe to prune |
| Warmed dependencies | `.worktrees/_reference-blueprints/deps/<source-identity>/{packages,path-builds}/` | Shared; remains resident while consumers are seeded |
| Validation checkout | `.worktrees/_reference-blueprints/by-worktree/<checkout>/<source-identity>/` | Owned by one root checkout or linked worktree |
| Generated site | `_out/.../reference-blueprints/<project-id>/` | Output artifact; never stored in a dependency cache |

Lake artifacts remain in their exact-toolchain partition and are resolved by
Lake jobs. They are independent of the source-identity caches below and are not
copied during reference-project warm-up.

Dependency packages and path-dependency build trees are copied from the shared
cache into each validation checkout. The harness never moves them or lends
their ownership to a consumer. Consequently, multiple worktrees can seed from
one warmed cache, and a failed or interrupted generation does not have to move
packages back to make the cache usable again. Cache warm-up may refresh shared
contents with `rsync`; this ownership rule does not yet provide transactional
publication for simultaneous writers.

Maintainer `sync`, `generate`, and `validate` operations involving external
git-checkout projects require `rsync` on `PATH`. The harness checks this before
starting external checkout or cache work and reports a focused diagnostic when
it is unavailable.

After warm-up, the disposable source checkout's duplicate `.lake/packages/`
tree is removed once it has been copied into the dependency cache. This deletes
only the source checkout's copy, not the shared dependency cache. CI likewise
keeps the shared dependency tree resident while a per-job checkout uses its own
copy. The additional peak disk use is an intentional tradeoff for predictable
ownership and failure behavior.

## Working from Linked Worktrees

For implementation work, create a linked worktree under `.worktrees/` and keep
the root checkout as the stable base:

```bash
python3 -m scripts.blueprint_harness create-worktree <name>
```

After `git worktree add`, that command syncs the root checkout's `.lake/` and
prepares the shared and per-worktree reference blueprint clones without running
external reference project builds. New worktrees now base off the branch policy's
preferred default-development ref, `origin/<default-dev-branch>`.
Pass `--base <release-ref>` explicitly for backport-only work.

If you want to verify that the root checkout has not drifted before branching
or landing, use:

```bash
python3 -m scripts.blueprint_harness release-status
python3 -m scripts.blueprint_harness release-status --require-sync
python3 -m scripts.blueprint_harness require-branch-role default_dev
```

Use `require-branch-role default_dev` when a script or agent should refuse to
do non-backport work from a backport-only checkout.

PR title/body, backport, and landing policy lives in
[`CONTRIBUTING.md`](./CONTRIBUTING.md#pull-request-conventions). This section is
only the maintainer command reference for producing the scaffolded text and
checking the generated backport plan.

For a new default-development PR, generate the public-facing scaffold with:

```bash
python3 -m scripts.blueprint_harness prepare-pr
```

The helper prints the public repository, base branch, PR title, and PR body. Use
that output as the source of truth for the public PR description; keep local
worktree notes and routine validation transcripts out of the body unless they
change review risk.

For an existing PR where only the backport lines need a refresh, run:

```bash
python3 -m scripts.blueprint_harness prepare-backports
```

Paste the emitted backport lines into the PR body. `CONTRIBUTING.md` owns which
lines may remain `pending`, when to replace them with paired PR numbers, and when
an exemption is acceptable.

To create one paired backport scaffold, run:

```bash
python3 -m scripts.blueprint_harness prepare-backport-pr <maintenance-release> --main-pr <pr>
```

That helper prints a standardized paired branch name, a title of the form
`[backport <maintenance-release>] ...`, a matching
`backport-<maintenance-release>` release label, and a PR body that points back
to the primary default-development review. By default the
title after the backport prefix is read from the GitHub title of `--main-pr`,
which keeps multi-commit backports from inheriting the last local commit
subject. The source branch and exact commit series also come from `--main-pr`,
so the command remains correct after the default-development PR merges. Use
`--main-title '<type>: <subject>'` or `--source-branch <branch>` only when the
GitHub lookup is not available or you intentionally need to override that PR
metadata.

When several backport releases are required, use:

```bash
python3 -m scripts.blueprint_harness prepare-backport-pr --all-required --main-pr <pr>
```

That batch mode emits one scaffold block per required release, including the
paired worktree name, branch name, release label, and the exact
`git cherry-pick -x ...` series to apply. An agent can then create each
worktree, apply the series, and resolve conflicts release by release.

The `Paired Backport` CI check consumes those scaffolded links and
`git cherry-pick -x` provenance. It verifies the paired PR target branch,
non-draft status, source commit SHAs, commit count, commit order, and paired PR
check state; it deliberately does not compare patch IDs.

To land one reviewed branch onto the active release branch safely from the root
checkout, use:

```bash
python3 -m scripts.blueprint_harness land-release feat/some-branch
python3 -m scripts.blueprint_harness land-release feat/some-branch --cleanup
```

`land-release` refuses to proceed unless the root checkout is on a clean,
in-sync local release branch such as `v4.34.0`, and it only accepts
fast-forward source refs. With `--cleanup`, it also removes the source worktree
and deletes the source branch when that can be done safely.

After creation, ordinary `generate` and `validate` runs reuse the worktree's
current `.lake/`; they do not automatically resync it from the root checkout.

The harness is worktree-aware:

- in a linked worktree it writes artifacts to `_out/<worktree>/...`
- by default it prefers reusing the root checkout's prepared package `.lake`
  artifacts and binaries
- external reference projects follow the shared-source and per-worktree
  ownership model described in
  [External Reference Cache Ownership](#external-reference-cache-ownership)
- the reference CLI avoids local `lake build` and `lake test` in a linked
  worktree by default to avoid unnecessary dependency rebuilds

If you only want a bare linked checkout and plan to bootstrap it yourself, use:

```bash
python3 -m scripts.blueprint_harness create-worktree <name> --lightweight
```

When you do want to refresh a linked worktree from the root checkout and shared
reference dependency cache, prefer:

```bash
python3 -m scripts.blueprint_harness sync-root-lake
python3 -m scripts.blueprint_reference_harness sync
```

If local rebuilding is actually required, opt in explicitly:

```bash
python3 -m scripts.blueprint_reference_harness generate --allow-local-build
python3 -m scripts.blueprint_reference_harness validate --allow-local-build --run-lean-tests
```

## Parallel Worktree Coordination

The local coordination layer is now machine-readable and untracked.

- `worktree-list` refreshes local metadata under `.worktrees/` and prints the
  current dashboard view, combining local metadata with live Git state
- `worktree-claim` records owner, lock state, priority, summary, status, and
  write scope
- `worktree-status` shows one worktree record
- `worktree-release` marks a worktree done or otherwise retired
- `worktree-prune-candidates` lists merged clean linked worktrees that are good
  manual prune candidates
- `worktree-retire` removes one merged clean linked worktree, deletes its local
  branch when one exists, and prunes its stale reference clones
- detached linked worktrees are also retireable once their `HEAD` commit is
  reachable from that worktree's preferred release ref
- after a GitHub squash merge, pass `--merged-pr <number>` so `worktree-retire`
  can verify that the merged PR head SHA, head branch, and base branch match the
  local worktree before force-deleting the local branch
- if an interrupted retirement removed the checkout directory but left Git's
  worktree metadata behind, rerun it with `--merged-pr <number>`; the harness
  verifies the merged PR, prunes the stale worktree entry, and finishes branch
  and reference-cache cleanup
- by default, each session should only retire or delete worktrees and branches
  it created or landed itself; broader cleanup should be explicit

The live local files are:

- `.worktrees/registry.json`
- `.worktrees/_meta/_root.json`
- `.worktrees/_meta/<name>.json`

Treat `.worktrees/_meta/*.json` as the local source of truth for manual
coordination fields such as owner, lock state, priority, summary, status, and
write scope.
Treat `.worktrees/registry.json` as a generated snapshot for `worktree-list`
and `worktree-status`. These files are intentionally ignored by Git and should
not be treated as repository content.

Recommended workflow:

```bash
python3 -m scripts.blueprint_harness create-worktree harness-rework --owner codex --lock --priority P1 --summary "external harness rework" --scope scripts --scope tests/harness
python3 -m scripts.blueprint_harness worktree-list
python3 -m scripts.blueprint_harness worktree-claim harness-rework --unlock --priority P0 --status review
python3 -m scripts.blueprint_harness worktree-prune-candidates
python3 -m scripts.blueprint_harness worktree-retire <name> --dry-run
python3 -m scripts.blueprint_harness worktree-retire <name> --merged-pr <number>
```

`worktree-list` already refreshes the local metadata before printing.

## Reference Blueprint Notes

- `ejgallego/verso-noperthedron` has a heavy dependency footprint, so linked
  worktrees should normally sync `.lake/` from the root checkout before
  external validation
- the default validation catalog mixes in-repo projects with external reference
  blueprints; the larger published reference blueprints live in external
  repositories
- shared cache and validation-checkout paths obey
  [External Reference Cache Ownership](#external-reference-cache-ownership)
- editable reference-project clones live separately under
  `.worktrees/_reference-blueprints/edit/<checkout>/` and are not touched by
  `sync`, `generate`, or `prune`
- `prune` cleans up stale project caches and local clones when worktrees or
  manifest entries disappear
- the Python harness rewrites the cloned project's `lakefile.lean` locally so
  `VersoBlueprint` resolves to the checkout under test before running
  `lake update`
- external reference repositories should commit `lake-manifest.json`; when that
  tracked manifest is present, the harness runs a full update from those
  committed pins, so fixed direct inputs remain pinned while the local
  `VersoBlueprint` dependency and its transitive graph are refreshed
- the selected package and external project's `lean-toolchain` files are
  immutable harness inputs; external-project flows reject missing toolchains,
  cross-release pairs, and catalog/toolchain mismatches instead of rewriting
  either file
- the Python harness is maintainer tooling for those validations, not the main
  package-facing authoring interface

To prepare one editable external reference checkout for manual changes, use:

```bash
python3 -m scripts.blueprint_reference_harness projects
python3 -m scripts.blueprint_reference_harness edit <project-id>
python3 -m scripts.blueprint_reference_harness edit <project-id> --branch feat/update-figures
```

Those editable clones are ordinary developer checkouts intended for local
edits and future PRs; they intentionally do not reuse the disposable cache
reset flow that the validation harness uses.

For repeated downstream dependency rollouts, prefer the dedicated bump command
instead of editing `lakefile.lean` by hand:

```bash
python3 -m scripts.blueprint_reference_harness bump-verso-blueprint --ref v1.2.3
python3 -m scripts.blueprint_reference_harness bump-verso-blueprint --project <project-id> --ref v1.2.3 --commit --push
```

## CI and Pages

The repository includes these GitHub Actions workflows:

- `.github/workflows/ci.yml`
- `.github/workflows/reference-blueprints.yml`
- `.github/workflows/reference-blueprints-deploy.yml`

`ci.yml` is the main verification workflow. It keeps the always-on checks for
pull requests and pushes to release branches named like `v4.34.0`:

- `Blueprint Build`
- `Blueprint Tests`
- `Harness Tests`

`Blueprint Build` explicitly builds `VersoBlueprint` and `vbp`; it does not
request the contribution/assembly law modules. `Blueprint Tests` explicitly
verifies those law modules before it runs the existing Lean and integration
test driver. `Harness Tests` is intentionally Python-only: ordinary `unittest`
discovery must not invoke Lean or Lake. The Lean-backed curated-document registry is exercised and
checked against the shared test-blueprint category/tag vocabulary by `Build
Test Blueprints` before it generates the artifact catalog.

On pull requests it also runs `Project Template Fresh Repo`, which materializes
the in-repo template as a fresh standalone repository and smoke-tests the
template-owned CI path.

`reference-blueprints.yml` is the shared build workflow. On pull requests,
pushes to release branches named like `v4.34.0`, and manual dispatch, it:

- uses the target release branch for a PR, including release bootstrap PRs.
  For a stacked PR targeting a feature branch, the checked-out `lean-toolchain`
  and `branch-policy.json` determine the release. Pushes and manual runs keep
  their triggering ref.
- uses the triggering checkout's catalog on the default-development line, but
  reads the default-development branch's controller catalog for maintenance
  lines so stale branch-local targets cannot recreate retired Blueprint builds.
  A maintenance PR or push changing the catalog tests its own version. PRs
  compare against the recorded base commit, including for a stack. Pushes
  compare against the previous commit when available.
- builds only project targets for that release that set
  `publish_reference: true`
- passes each selected target to the release-branch harness through an exact
  generated one-project manifest, preserving the controller ref and effective
  reference toolchain
- builds `pdf/main.pdf` for those reference targets, using the workflow's
  installed TeX toolchain
- builds the local `test-blueprints/` artifact set, including
  `preview_runtime_showcase`
- stages a branch-local site artifact under `_site/` only when the selected
  release target has `deploy_pages: true`
- uploads that assembled site as a normal workflow artifact
- generates external references from per-job local clones using the same
  [source identity and ownership model](#external-reference-cache-ownership)
  as local worktrees

The workflow passes the event to `scripts/emit_reference_release_matrix.py`.
To replay the decision locally, use the same checkout as the run and its
saved event JSON. For maintenance builds, the controller catalog and policy
come from one revision of the default branch under `refs/remotes/origin/`.
The workflow fetches full history. A local replay also needs the relevant
base commits and the matching remote-tracking ref.

```bash
python3 scripts/emit_reference_release_matrix.py --github-event pull_request event.json
```

Use `push` or `workflow_dispatch` with the corresponding payload. Event mode
replaces the separate controller-policy and bootstrap switches. For a local
catalog inspection without event rules, run the script with optional
`--manifest` and `--release` arguments.

Dispatch `reference-blueprints-deploy.yml` on the repository default branch to
publish the current catalog manually. Configure the `github-pages` environment
to allow that branch and remove retired branches when promoting a release.

Automatic publication starts after a successful same-repository push run of
`reference-blueprints.yml` on a branch in the published catalog. Its commit must
still be the branch head. Every other published head and the controller commit
must also have a successful push run of that workflow. While a head is pending or
has failed, the existing site stays up. A successful push validation on a
published branch causes the whole catalog to be checked again. Manual dispatch
uses the selected default-branch commit and can publish without waiting for CI.

The resolver selects releases with `deploy_pages: true` and project targets
marked `publish_reference: true`. It records the controller commit and each
release branch's generator commit before calling `publish-reference-blueprints.yml`
to build and assemble the combined Pages artifact. The catalog entry owns the
project id, release, pinned ref, and publication flag. For each deploy
matrix entry, the workflow writes a small one-project manifest from that
controller catalog and passes it to the release-branch harness with
`--manifest`; the deploy job therefore does not rely on stale branch-local
`projects.json` refs. The per-project target entry also owns the exact external
reference toolchain, so two projects in the same release family can use
different compilers while sharing the release target's VBP/Verso ref. Deploy
one-project manifests append `--pdf` to the
selected generator command only for the default-development release target, so
the current published catalog includes PDFs while archived release targets stay
HTML-only unless their deploy policy is deliberately expanded.

A release branch can remain a required backport target without publishing a
reference site. Set `deploy_pages` to `false` when that release has no published
reference targets; every release with `deploy_pages: true` must have at least
one published target in the default-development catalog.

Eligible runs share the publishing group on the default ref. A retry waits
for an active publication. Immediately before calling Pages, including on a
deploy-only retry, the deploy job reads the repository's default branch and
the controller and release heads from GitHub. A changed or deleted ref stops
publication of the recorded artifact.

Each deploy matrix entry computes an exact generated-site identity from the
release id, project id, complete generated one-project manifest, and checked-out release-branch
commit. The workflow restores only the cache key for that exact identity; it
does not use prefix or stale fallback keys. On a cache miss, normal generation
runs and installs the identity metadata before saving the generated site. On a
cache hit, toolchain installation, dependency restoration, external checkout,
and generation are skipped.

Before assembling Pages, the staging job independently recomputes the expected
identities from the resolved catalog and freshly fetched release-branch heads.
Staging fails if a release moved since resolution or if an artifact is
missing, unexpected, tampered with, or carries a different identity. It removes
the identity metadata from the public site. This permits a trusted last-known-good
generated site to cover a temporary upstream outage only while every relevant
pin and generator revision remains exactly unchanged.

The current published project/release split is intentionally not duplicated
here. Read `tests/harness/projects.json`; every project target marked
`publish_reference: true` is part of the deployed catalog for that target's
release.

The branch-local site artifact produced by `reference-blueprints.yml` for one
release includes:

- `_site/index.html`
- `_site/reference-blueprints/<project-id>/` for each deployable reference
  target selected on that branch
- `_site/reference-blueprints/<project-id>/pdf/main.pdf` for each deployable
  reference target selected on that branch
- `_site/test-blueprints/index.html`
- `_site/test-blueprints/preview_runtime_showcase/`
- `_site/test-blueprints/<slug>/`

The combined Pages artifact produced by `reference-blueprints-deploy.yml`
includes:

- `_site/index.html`
- `_site/reference-blueprints/<release-id>/<project-id>/` for each selected
  reference target across all deployable release targets
- `_site/reference-blueprints/<release-id>/<project-id>/pdf/main.pdf` for each
  selected reference target whose deploy matrix entry enables `publish_pdf`
- `_site/test-blueprints/index.html`
- `_site/test-blueprints/preview_runtime_showcase/`
- `_site/test-blueprints/<slug>/`

GitHub Pages deployments run through the `github-pages` environment. When the
default-development branch advances to a new release line, update that
environment's deployment branch policy to allow the new default branch before
expecting Pages to publish. If the generated site artifact is correct but the
`Deploy Pages` job fails immediately without step logs, check this policy first.

The shared staging helper understands both input shapes:

- a single-release local/CI artifact rooted at `_out/reference-blueprints/<project-id>/`
- or a deploy-time combined artifact rooted at
  `_out/reference-blueprints/<release-id>/<project-id>/`

For either input shape, it copies `pdf/main.pdf` next to the staged HTML and
adds an index link only when that PDF exists.

The staging helper is:

- `python3 ./scripts/prepare_reference_blueprints_pages.py`

## External Project Validation Direction

The harness is now project-driven rather than hardcoded to one project.

- release targets, branch names, and deploy flags are declared in
  `branch-policy.json`
- the default project catalog is declared in `tests/harness/projects.json`
- catalog entries can also describe ephemeral `git_checkout` projects hosted
  outside this repository
- external `projects` entries declare the repository plus the build and
  generation commands needed after checkout
- each project target owns its release ref, optional RC metadata, and
  `publish_reference: true` marker for the release-facing published catalog
- keep each external Blueprint on its one intended current release target;
  move that target when the project advances instead of retaining published
  legacy targets for older releases; manifest loading rejects external projects
  with more than one target so this cannot silently expand the build matrix
- prefer `lake exe vbp build` for package-local generation; once running, VBP
  reuses its loaded Lake workspace for discovery and the workspace's Lean-file
  runner. If the harness must drive an external project explicitly, use
  `lake lean <GeneratorMain>.lean -- --run <GeneratorMain>.lean ...`
- the harness currently rewrites the cloned `lakefile.lean` dependency line so
  external test projects exercise the local `VersoBlueprint` checkout instead
  of the committed upstream dependency
- the external project's top-level `lean-toolchain` selects its compiler; the
  harness validates that it exactly matches the project target's
  `reference_toolchain` (or the release baseline when that field is omitted),
  belongs to the same Lean release family as VBP, and is not newer than VBP;
  the harness never promotes an RC project or rewrites dependency toolchains
- the current local override injection expects a `lakefile.lean` project that
  declares `VersoBlueprint` from the official `leanprover/verso-blueprint` Git
  repository, and it tolerates different Git refs and URL spellings for that
  source
- local worktree bookkeeping is intentionally not tracked in the repository

The compatibility rule is monotonic within one Lean release family. If VBP's
subversion is older than the reference project's subversion, validation fails
and the VBP maintainers must bump VBP. If VBP is equal or newer, the reference
project's exact toolchain remains the effective compiler. For example, a
`v4.34.1` VBP release may build an external project with
`"reference_toolchain": "v4.34.0-rc2"`; VBP/Verso stay on `v4.34.0`, while the
wrapper, formalization, Mathlib artifacts, and build all stay on `v4.34.0-rc2`.
Cross-family combinations such as VBP `v4.34.0` with a `v4.33.0` reference are
always rejected.

Minimal external catalog entry shape:

```json
{
  "projects": [
    {
      "id": "some-user-project",
      "source": {
        "kind": "git_checkout",
        "repository": "https://github.com/org/some-user-project.git",
        "project_root": "."
      },
      "targets": [
        {
          "release": "v4.34.0",
          "ref": "0123456789abcdef0123456789abcdef01234567",
          "publish_reference": true
        }
      ],
      "generate_command": ["lake", "exe", "vbp", "build", "--output", "{output_dir}"],
      "site_subdir": "html-multi"
    }
  ]
}
```

`lake exe vbp build --output <dir>` is the catalog default for external
Blueprint projects. The project-owned `vbp` configuration is the source of
truth for its generation instructions; the harness must not replace it with a
guessed generator entry point or a separate broad build command.

That override policy is now the default maintainer behavior: the external
projects keep their committed dependency pointed at an approved upstream repo,
while the harness swaps in a local path dependency ephemerally during
validation.

## Preview Data Artifacts

Each generated Blueprint site includes semantic preview data and the
rendered-fragment cache at:

- `html-multi/-verso-data/blueprint-manifest.json`
- `html-multi/-verso-data/blueprint-html-cache.json`

See [`MANUAL.md`](./MANUAL.md) for the file semantics and executable
inspection flags.

### Inspect manifest field ownership

From the package root, run `scripts/lean-low-priority lake lean scripts/manifest-fields.lean`.
Each tab-separated row lists the record and JSON key, the original Lean projection,
its reviewed role and the source of the fact. For example, the JSON field
`Frontier.Snapshot.uses` comes from `Frontier.Work.uses`. Inheritance can expose
a declaration on more than one wire record.

The report reuses the manifest schema generator. It inventories ordinary structure
fields, including optional and inherited fields. Custom codecs, constructor payloads,
HTML, the graph file and CLI responses are outside this pilot. The role column
records decisions for the dependency family only. A Lean declaration identifies
where a field is defined. Determining which phase owns its meaning still requires
review. Unclassified entries are advisory and do not block a build.

## Project-Local Option Policy

Repository-level Blueprint reference material lives in the main doc set. Project
specific option policy should stay with the project that owns it.

Current project-specific reference:

- [`ejgallego/verso-noperthedron/OPTIONS.md`](https://github.com/ejgallego/verso-noperthedron/blob/main/OPTIONS.md)

## Documentation Reading Order

1. Read [`../project_template/README.md`](../project_template/README.md) and
   [`GETTING_STARTED.md`](./GETTING_STARTED.md) for the user-facing project
   shape.
2. Read [`MANUAL.md`](./MANUAL.md) for authoring, rendering, and options.
3. Read [`API.md`](./API.md) for Lean APIs and generated-site internals.
4. Return here for repository-local commands, outputs, and worktree behavior.
5. Read [`CONTRIBUTING.md`](./CONTRIBUTING.md) for branch, commit, PR, and
   local coordination conventions.
6. Read [`DESIGN_RATIONALE.md`](./DESIGN_RATIONALE.md) before touching
   architecture boundaries.
7. Read [`ROADMAP.md`](./ROADMAP.md) and [`roadmap/`](./roadmap/) before
   starting structural cleanup.
