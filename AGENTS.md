# Project Notes

## Scope

- Repository root: `/home/egallego/lean/verso-blueprint` (standalone
  `verso-blueprint` package root).
- Primary work areas: `src/VersoBlueprint`, `tests`, `tests/browser`,
  `scripts`, `doc`.
- Tracked default-development branch source of truth: `branch-policy.json`.

## Branch Policy

- The checkout's release line comes from `lean-toolchain`. If it differs from
  `branch-policy.json.default_dev_branch`, treat the checkout as backport-only
  and do not do feature/cleanup work unless explicitly asked for a backport or
  branch-policy maintenance.
- Check policy programmatically with:
  - `python3 -m scripts.blueprint_harness release-status`
  - `python3 -m scripts.blueprint_harness require-branch-role default_dev`

## Worktree Policy

- Start new implementation work in a linked worktree under `.worktrees/`
  created **only** via `python3 -m scripts.blueprint_harness create-worktree <name>`
  (add `--lightweight` for docs/Python-only work). Never edit the root checkout
  for normal implementation work or create ad hoc `git worktree add` paths
  unless debugging the harness.
- Treat the root checkout as the stable base for seeding worktrees, syncing
  shared `.lake` artifacts, and hosting shared preview output under
  `_out/<worktree>/`.
- Keep coordination state untracked under `.worktrees/` (`registry.json`,
  `_meta/_root.json`, `_meta/<name>.json`). Do not add a tracked dashboard at
  the root, and do not update archival
  `/home/egallego/lean/verso-blueprint-old/WORKTREE_DASHBOARD.md` unless asked.
- Branches are local-only by default; do not push to `origin` unless the user
  explicitly asks.

## Pull Request Submission

Full policy lives in `doc/CONTRIBUTING.md#pull-request-conventions`. Key rules:

- Generate PR scaffolds via `python3 -m scripts.blueprint_harness prepare-pr`
  (and `prepare-backport-pr <release> --main-pr <pr>` for paired backports).
- When `required_backport_branches` is non-empty, `Backport <release>: pending`
  is draft-only; replace with `#<pr>` or `exempt: <reason>` (docs/metadata-only
  changes) before marking ready for review, and wait for paired-backport CI
  before merging.
- Do not hand-roll PR bodies from local status notes or routine validation
  transcripts, do not add tool prefixes like `[codex]` to titles, and keep
  local worktree bookkeeping out of public PR bodies unless it helps review.

## Development Model

- Continuous development on `default_dev_branch`, maintaining Lean-aligned
  release lines.
- Correctness, simplicity, maintainability, and a coherent data model take
  priority over compatibility. No compatibility is promised across revisions or
  releases (Lean APIs, generated schemas, CLI, or browser APIs); do not add
  compatibility layers solely to avoid downstream updates.
- Keep changes internally coherent across tests, docs, templates, examples, and
  reference blueprints.

## Product Direction

- External reference blueprints live in their own repositories:
  `ejgallego/verso-noperthedron`, `ejgallego/verso-sphere-packing`,
  `ejgallego/verso-flt`, and `ejgallego/verso-carleson`.
- The starter example and reusable template are landed in `project_template/`.
  Project scaffolding (`lake exe vbp new`) remains planned and not yet landed.
- Active catalog targets live in `tests/harness/projects.json`; inspect with
  `python3 -m scripts.blueprint_reference_harness projects`.
- End-user docs treat `lake exe vbp build` as the preferred generation
  interface, must not require Python helpers or a system Graphviz install, must
  honestly describe the current Verso workflow (source modules + generator
  entry point writing `_out/`), and must distinguish current vs planned
  behavior.

## Commands & Artifact Routing

- Run long `lake`, `lean`, `elan`, and `.lake/build/bin/*` commands via
  `scripts/lean-low-priority ...` (uses shared cache at
  `.worktrees/_lake-artifact-cache/<toolchain>/` with
  `LAKE_ARTIFACT_CACHE=true`, `LAKE_RESTORE_ARTIFACTS=false`; inspect via
  `scripts/with-blueprint-lake-cache --print-config`).
- Embedded CSS/JS/MJS inputs are declared as Lake inputs attached via `needs`;
  harnessed generation must not touch owner-module mtimes, delete cached
  outputs, or materialize canonical `.olean` files.
- Core commands (full reference in `doc/MAINTAINER_GUIDE.md`):
  - End-user: `lake exe vbp build ...`
  - Build/test: `scripts/lean-low-priority lake build`,
    `scripts/lean-low-priority lake test`, `./scripts/run-lean-tests.sh`,
    `python3 scripts/check_docs.py`
  - Reference / test blueprints: `./scripts/generate-reference-blueprints.sh`,
    `./scripts/validate-reference-blueprints.sh`,
    `./scripts/generate-test-blueprints.sh`,
    `./scripts/validate-test-blueprints.sh`
  - Harness CLIs: `python3 -m scripts.blueprint_harness --help` and
    `python3 -m scripts.blueprint_reference_harness --help`
- Keep **reference blueprints** and **test blueprints** distinct
  (`preview_runtime_showcase` and `visual_inspection` are test blueprints, not
  reference blueprints; `project-template` is a selectable CI fixture, not a
  published reference entry).
- Disambiguate user requests for `_out` artifacts:
  - "build `_out`", "let me inspect it", "show me the output", "reference
    blueprints", "validation catalog" → `_out/.../reference-blueprints/...`
  - browser regressions, fixture iteration, or a named test blueprint
    (`preview_runtime_showcase`, `visual_inspection`, `state-showcase`, etc.) →
    `_out/.../test-blueprints/...`
  - UI review on a real deliverable → prefer reference blueprints
- Default outputs:
  - Root: `_out/reference-blueprints/` and
    `_out/test-blueprints/{<slug>,preview_runtime_showcase,visual_inspection}/`
  - Linked worktree: `_out/<worktree>/reference-blueprints/` and
    `_out/<worktree>/test-blueprints/{<slug>,preview_runtime_showcase,visual_inspection}/`
- Shared caches and per-worktree clones follow
  `doc/MAINTAINER_GUIDE.md#external-reference-cache-ownership`.
- For Mathlib-heavy projects (e.g. `verso-noperthedron`), prefer
  `python3 -m scripts.blueprint_harness sync-root-lake` in linked worktrees and
  `scripts/lean-low-priority lake exe cache get` before local rebuilds.

## Approval Policy

- Avoid unnecessary approval/escalation prompts; keep local reads, repo-local
  edits, `git status`/`git diff`, docs, and sandbox-safe checks fully local.
- Prefer repo-local scripts and already-approved prefixes.
- Do not push branches, install global tools, or write outside the workspace
  unless explicitly asked or genuinely required.

## Documentation Map

Start from `doc/README.md` for the full audience-tiered index:

- `README.md`: package overview and quick start
- `CHANGES.md` & `doc/changelog/`: user-visible changelog by release line
  (stage per-PR entries under `doc/changelog/` and assemble on release via
  `python3 -m scripts.blueprint_harness assemble-changelog <version>`)
- `project_template/README.md`: copyable starter Blueprint layout
- `doc/GETTING_STARTED.md`: shortest path to building and querying a first site
- `doc/MANUAL.md`: authoring, rendering, options, and Infoview reference
- `doc/MIGRATION_v437.md`: upgrading from `v4.36` to `v4.37`
- `doc/API.md`: Lean integration APIs, `vbp query` contracts, and site format
- `doc/VIR.md`: VIR runtime, browser/widget hosts, and manifest resolution
- `doc/DESIGN_RATIONALE.md`: architecture rationale and sources of truth
- `doc/CONTRIBUTING.md`: branch, commit, PR, and backport rules
- `doc/MAINTAINER_GUIDE.md`: harness, cache ownership, CI, and worktree workflow
- `scripts/README.md`: map of repository scripts
- `doc/ROADMAP.md`: active cleanup and follow-up work
- `doc/roadmap/README.md`: `UPC-*` upstream backlog index and card template
  ("add to the Verso upstream backlog" means adding/updating a `UPC-*` card
  here, not opening an upstream GitHub issue unless explicitly asked)

## Duplication

Apply [Normalization and query boundaries](doc/DESIGN_RATIONALE.md#normalization-and-query-boundaries)
when adding a field, a query or a saved view, and before optimizing storage.
Name the key that determines a fact. If the answer is already determined,
expose a projection and remove the second way to supply it. In tests, vary
the number of references to a single object independently of the number of
objects.

Duplicated code and data are the main source of drift in this repository. Check
these rules before publishing a change, and in every review:

1. Every authoritative fact has one owner and one stored form. Any other form is
   derived when it is read, or listed as an intentional projection in
   [Workflow Sources Of Truth](doc/DESIGN_RATIONALE.md#workflow-sources-of-truth).
   A change that adds or moves an owning phase, a persisted record family or a
   deliberate second form updates that table in the same PR. Individual fields
   are not listed there; the Lean types are their schema.
2. A shared abstraction owns its whole responsibility, including the fallbacks
   and error handling within it. Callers configure it; they do not reimplement
   part of it beside it.
3. Before publishing, search for code that already does the same thing: the
   same bridge call, renderer, decoder, copy helper or restated schema. Fix
   what turns up in the same change, or record it as a follow-up.
4. Before removing a field, audit its readers on both sides of the file
   boundary: producers, persisted sites, browser decoders, and indirect
   readers such as derived JSON instances.
5. A size-cap increase is a duplication signal. A PR that raises a cap says in
   its description what was checked and why the growth is not a second copy.
6. A review asks: what existing code or data already does this?

## General Recommendations

- Prefer descriptive names over abbreviations; avoid new inductives unless
  strictly necessary.
- Use the driving human's name (not AI assistant names) in authorship headers.
- Prefer documented public harness entry points over ad hoc internal sequences.
- Use branch prefixes `feat/`, `fix/`, `docs/`, `chore/`, or local-only `wip/`,
  and Lean-style `type: summary` titles (`feat`, `fix`, `doc`, `style`,
  `refactor`, `test`, `chore`, `perf`) without type scopes.
