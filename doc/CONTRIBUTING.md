# Contributing

This repository keeps local parallel work simple:

- one linked worktree per feature or fix branch under `.worktrees/`
- untracked `.worktrees/` metadata as the local coordination layer
- pull requests as the durable review and merge artifact

## Branch Conventions

- `branch-policy.json` is the tracked source of truth for the repository's
  default development branch.
- If a checkout's `lean-toolchain` release line differs from
  `branch-policy.json.default_dev_branch`, treat that checkout as backport-only
  and limit changes to backports or explicit branch-policy maintenance.
- Use `python3 -m scripts.blueprint_harness require-branch-role default_dev`
  when automation should reject non-backport work on backport-only lines.
- Branch prefixes:
  - `feat/<slug>` — user-facing or architectural changes
  - `fix/<slug>` — bug fixes
  - `docs/<slug>` — documentation-only work
  - `chore/<slug>` — maintenance and cleanup
  - `wip/<slug>` — local-only exploratory branches not ready for review
- For paired backport branches, reuse the prefix and slug with a release marker:
  `<type>/backport-<release-marker>-<slug>` (for example
  `fix/backport-v4-36-0-backport-discipline`).
- **Immutable release tags:** tag release cuts on release branches with
  annotated Git tags matching `lean-toolchain` (`v4.37.1` for the first cut on
  a Lean toolchain, and `v4.37.1-bp.1`, `v4.37.1-bp.2`, … for follow-up cuts on
  the same toolchain) so downstream consumers can pin immutable tags instead of
  raw commit SHAs. Plan and verify tags with
  `python3 -m scripts.blueprint_harness release-tag --check-mathlib-pins`.

## Commit Conventions

Follow Lean upstream's commit convention for public commits and PR titles:

```text
type: summary
```

Use the Lean title types `feat`, `fix`, `doc`, `style`, `refactor`, `test`,
`chore`, and `perf`. Do not add type scopes such as `feat(entry): ...`; put the
affected area in the subject instead. Use imperative present tense, lowercase
first letter, no trailing period, and avoid generic subjects like `Update files`.

Examples:

- `feat: add local worktree registry commands`
- `fix: preserve inline proof-gap precision`
- `doc: document worktree claim workflow`

## Verso Upstream Backlog

Eventual upstream work is tracked with `UPC-*` cards under
[`doc/roadmap/cards/`](./roadmap/cards/) and indexed in
[`doc/roadmap/README.md`](./roadmap/README.md).

A request to "add this to the Verso upstream backlog" (or similar) means:

- add or update a `UPC-*` card under `doc/roadmap/cards/`
- link it from the appropriate section of `doc/roadmap/README.md`

It does **not** mean opening an upstream GitHub issue, commenting on an
upstream PR, or mutating `leanprover/verso` unless explicitly requested.

## Pull Request Conventions

### Title and Body

- Match the Lean-style `type: summary` format without tool prefixes such as
  `[codex]`.
- Generate the public scaffold with
  `python3 -m scripts.blueprint_harness prepare-pr` (and fill in the prompted
  `Single source:` line, or pass `--single-source`, when changing generated
  data or raising a VIR size cap).
- Start the body with a short paragraph beginning `This PR ...` explaining
  motivation and contrast with previous behavior; avoid module-by-module file
  inventories.
- For user-visible changes (new directives, CLI flags, manifest/query contracts,
  UI features, or breaking changes), add a staged fragment file under
  [`doc/changelog/`](changelog/README.md) (`doc/changelog/<area>-<slug>.md` with
  `- [<area>] ...` bullets) rather than editing [`CHANGES.md`](../CHANGES.md)
  directly; fragments are assembled into `CHANGES.md` on release via
  `python3 -m scripts.blueprint_harness assemble-changelog <version>`.
- When reporting measurements, explain what changed and why before raw
  before/after values.
- Omit routine validation transcripts (CI is the default validation record);
  mention manual checks only when CI cannot show them, or skipped checks when
  they affect review risk.
- Keep questions, local worktree notes, and coordination details out of the
  public PR description (use comments if needed).

### Backport Discipline

- When `branch-policy.json` lists required backport branches, draft PRs
  targeting the default-development branch must declare one `Backport <release>:`
  line per required branch. When `required_backport_branches` is empty,
  ordinary PRs need no backport lines.
- Non-draft PRs must replace each `pending` entry with either a paired backport
  PR (`Backport <release>: #122`) or an explicit exemption
  (`Backport <release>: exempt: docs-only change`).
- **Exemptions** are allowed only when every changed file is documentation or
  repository metadata (including `tests/harness/projects.json`). Source,
  scripts, other tests, templates, package configuration, and runtime assets
  require paired backports.
- **`release-line bootstrap`** is machine-checked (not an exemption): CI
  accepts it only when the PR advances the Lean toolchain and default-dev
  branch coherently and retains an ordered prefix (`0..N`) of inherited
  maintenance lines (using `--keep-maintenance 0` drops all required backports).
  Generate it with `prepare-pr --release-line-bootstrap`.
- **`release-line retirement`** is likewise machine-checked: CI accepts it only
  when the default Lean line stays fixed, the oldest contiguous suffix of
  required backports is removed, and remaining release targets stay unchanged.
  Generate with `retire-release-line <release>` +
  `prepare-pr --release-line-retirement <release>`.

### Paired Backport Workflow

- Keep the primary review on the default-development PR; paired backport PRs
  surface CI and merge state on maintenance lines.
- Build paired backport branches with `git cherry-pick -x` so every backport
  commit records its default-dev source SHA. The `Paired Backport` CI check
  verifies target branch, non-draft status, source SHAs, commit count, commit
  order, and check state (it intentionally does not compare patch IDs so normal
  conflict resolution works).
- Merge backported default-dev PRs with a **merge commit** so cherry-picked
  source SHAs stay in history; **squash merge** is appropriate when no paired
  backports are required or all are exempt.
- Apply the scaffolded `backport-<release>` label to paired backport PRs.
- Harness scaffolding commands (`prepare-pr`, `prepare-backports`,
  `prepare-backport-pr`) are documented in
  [`MAINTAINER_GUIDE.md#pr-scaffolds-backports-and-landing`](./MAINTAINER_GUIDE.md#pr-scaffolds-backports-and-landing).

```text
Backport <release>: pending
Backport <release>: #122
Backport <release>: exempt: docs-only change
```

## Local Worktree Coordination

Use the two maintainer CLIs cleanly:

- `python3 -m scripts.blueprint_harness` for worktrees, branch landing, PR
  scaffolds, and local coordination metadata
- `python3 -m scripts.blueprint_reference_harness` for reference generation,
  validation, cache sync, and editable reference clones

See
[`MAINTAINER_GUIDE.md#parallel-worktree-coordination`](./MAINTAINER_GUIDE.md#parallel-worktree-coordination)
for the full `create-worktree`, `worktree-list`, `worktree-claim`,
`worktree-retire`, output-path, and reference-cache ownership workflow.

By default, only retire or delete worktrees and branches created or landed by
your current session; never remove unrelated local worktrees unless the owner
or user explicitly asks.
