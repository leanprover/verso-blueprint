# `vbp` Reference

Use `lake exe vbp ...` from the Blueprint project root.

## Commands

Run `lake exe vbp --help` for complete local CLI usage, or `lake exe vbp <subcommand> --help` (for `discover`, `build`, `serve`, `query`, or `check`) for focused subcommand help. The main command forms are:

```bash
lake exe vbp discover
lake exe vbp build [--output <dir>] [--pdf] [--verbose] [--serve] [--port <n>]
lake exe vbp serve [--site <dir>] [--port <n>]
lake exe vbp query [--site <dir>] <selector>
lake exe vbp check [--site <dir>]
```

Query selectors:

```text
selectors
labels [--state <state>] [--owner <owner>] [--tag <tag>] [--kind <kind>]
node <label>
node-compact <label>
status <label>
frontier <label>
realizations <label>
why-not-complete <label>
uses <label>
used-by <label>
group <label>
owners
tags
work-queue
prose-backlog
diagnostics
metadata
search <text>
code <decl>
stats
```

Defaults:

- `build` writes `_out/site`.
- `serve` serves `_out/site/html-multi` without rebuilding.
- `query` and `check` read `_out/site`.
- Pass `--output <dir>` only to choose where `build` writes generated output.
- Pass `--pdf` to build `_out/site/pdf/main.pdf` from the generated TeX.
- Pass `--verbose` to show Blueprint generation phase progress while building.
- Pass `--site <dir>` to `serve`, `query`, or `check` only when reading a non-default site.

## Build And Serve

`discover` reports the Lake-backed package, generator entry point, generator module, generator source file, and default output paths. Fields ending in `Guess`, such as `topLevelBlueprintModuleGuess` and `chapterCandidateGuesses`, are convention-based hints for agents and may be null or incomplete. The JSON includes `"apiStability":"unstable"` and a `discoveryErrors` array. When Lake workspace discovery fails or no generator entry point can be found, package and generator fields are null and `discoveryErrors` explains why.

`build` discovers the generator, then uses Lake's Lean-file runner to build its
imports and execute it through Lean's interpreter:

```bash
lake lean <GeneratorMain>.lean -- --run <GeneratorMain>.lean --output <output>
```

`build --verbose` passes `--verbose` through to the generator run, enabling
Blueprint generation phase progress.
Pass `--pdf` to build `_out/site/pdf/main.pdf` from the generated TeX output.
`--pdf-engine <cmd>` and `--pdf-runs <n>` are forwarded to the generator when
the local project's `vbp` binary supports them; run `lake exe vbp --help` for the
exact local flag surface.

`build --serve` builds once, then serves `<output>/html-multi` with a local static server and keeps running. Without `--port`, it tries port `8000` and falls back to an available port. With `--serve --port <n>`, it fails if the requested port is unavailable. `--port` is accepted only with `--serve` on `build`. The command prints the actual preview URL.

`serve` serves an already-built site from `<site>/html-multi` (or `<site>` directly when `<site>/-verso-data/blueprint-manifest.json` exists) without forcing a rebuild. It defaults to `--site _out/site` and shares the same port selection behavior (`--port <n>` pins a fixed TCP port; omitting `--port` tries `8000` then falls back to an available port). If the HTML directory does not exist, `serve` exits nonzero and instructs you to run `lake exe vbp build` first.

`discover`, `query`, and `check` print compact JSON to stdout on success.
`build` streams the attached Lake/generator stdout and stderr. If the generator
run fails, `vbp` writes `vbp build: generator run failed ...` to stderr and
exits nonzero.
Argument errors print to stderr and exit with code 2. Missing or inconsistent
generated data also prints an error to stderr and exits nonzero.

## Query Output

All query commands print compact JSON for agent consumption. The JSON shape is fully unstable today; do not treat it as a compatibility contract. Top-level query objects include `"apiStability":"unstable"`. Query arguments are validated before generated data is read, so unknown or malformed selectors do not require a built site. Query reads the semantic manifest only for valid selectors; use `check` when you need to validate the rendered HTML cache as well.

- `selectors`: query selector forms supported by this `vbp` binary. This selector does not require generated Blueprint data.
- `labels [--state <state>] [--owner <owner>] [--tag <tag>] [--kind <kind>]`: summaries for included Blueprint nodes in `manifest.nodes` (including statement blocks, external-markup statements, proof-only nodes, and bodyless nodes). Optional filters combine as logical AND and are validated before reading the manifest:
  - `--state <state>`: one of `complete`, `locally-complete-blocked`, `native-actionable`, `native-blocked`, `prose-only`, `uncaptured`.
  - `--owner <owner>`: exact match against `ownerDisplayName` or authored `owner` label.
  - `--tag <tag>`: exact tag match (may be repeated to require multiple tags).
  - `--kind <kind>`: one of `definition`, `proposition`, `lemma`, `theorem`, `corollary`, `unknown` (case-insensitive).
- `node <label>`: one complete node entry with title, kind, href, parent/group, owner/tags/priority/effort/PR/issue links, statement/proof uses, reverse uses, group data, and Lean preview keys (or bodyless occurrence metadata when no preview resource exists).
- `node-compact <label>`: compact node record retaining authored identity, metadata/links, source location, statement/proof uses, reverse-use labels, canonical declarations/ranges (without rendered HTML payloads), and compact captured status (including independent `proseCorrespondence`), while omitting sibling group expansion and full `codeData`/`details` blobs.
- `status <label>`: the generated capture's native checks and full labeled assessments. Returns `asOf: "captured-build"` or `"uncaptured"`, `validation` (including `captured`, native statement/body/proof results, `requiredComplete`, `selectedLeanUseCount`, dependency completion flags, `externalDeclarationChecks`, and `details`), and display-only `sourceDeclarationSnapshots`.
- `frontier <label>`: target-scoped authored-frontier and blocker explanation over the node's authored `statementUses` and `proofUses` closure. Distinguishes `openProsePrerequisites` (prose-only plan nodes with no Lean realization yet), `actionableNativePrerequisites`, `blockedNativePrerequisites` (split by `locallyComplete` so checked conditional/locally-proved nodes waiting on open ancestors stay distinct from local holes), `completeNativeDependencies`, `unresolvedPrerequisites` (keeping off-site registered dependencies visible as `off-site-complete` / `off-site-incomplete` / `off-site-error` distinct from capture-confirmed `missing-target`), `uncapturedPrerequisites`, `cycles` (rooted closed paths from `<label>`), and bounded `nextActions` (`formalize-prose`, `formalize-native-statement`, `complete-native-proof`, `complete-native-implementation`, `resolve-dependency-sorry`, `resolve-verification-gap`, `resolve-missing-target`, `resolve-failed-selection`) without inventing local proof tasks for unavailable bodies, dependency-only `sorry` evidence, computational implementations, off-site resolved dependencies, or inherited blockers. Keeps full blocker detail and step paths on `target`, `nextActions`, `unresolvedPrerequisites`, and `cycles`, while emitting compact ancestor summaries (`distance`, `pathLabels`, and per-bucket status/counts/correspondence) across deep-ancestor arrays; drill into any specific ancestor with `frontier <ancestor>` or `node-compact <ancestor>`. Preserves independent `proseCorrespondence` status (covering `verso` and origin-named `docstring` prose realizations with `verso`/`markdown` syntax format while separating non-prose or foreign `otherRealizations`/`otherTranslations` such as Lean-to-Lean `proves` or Verso-to-Rocq relations).
- `realizations <label>`: the node's realizations in each language, the links relating them with their claims, and each requirement's result, reasons and evidence (review outcomes, the axioms a checked proof relies on).
- `why-not-complete <label>`: for each realization or link of the node that is not complete, the open requirements, where the chains of what they wait on end (possibly on other nodes), and `start`, the requirement to act on first.
- `uses <label>`: statement/proof dependencies and resolved related entries for one label.
- `used-by <label>`: reverse dependencies for one label.
- `group <label>`: group metadata and sibling entries for one label, when present.
- `owners` and `tags`: distinct values across included Blueprint nodes.
- `work-queue`: included node labels whose captured native assessment has an
  actionable `nextStep` (`statement` or `proof`), with `statementStatus` and
  `proofStatus`. The queue is available in documents with or without a graph
  block. Because it reflects actionable captured Lean checks only, both
  prose-only nodes (`hasNativeDeclarations: false`) and dependency-blocked
  native nodes are omitted; use `prose-backlog` and `frontier <label>` for
  those views.
- `prose-backlog`: included nodes with captured assessments that have no Lean
  realization yet (`hasNativeDeclarations: false`), preserving owner, priority,
  effort, tags, PR/issue links, source location, `readyForFormalization`,
  `openPrerequisites`, and `blockingDownstream`. Uncaptured nodes are counted
  separately (`uncapturedNodeCount`) and never treated as prose-only. Also
  reports site-wide `unresolvedReferenceCount` and `unresolvedReferences`
  (authored references to labels absent from `manifest.nodes` unless every
  authored axis is verified `off-site-complete`, retaining `missing-target`,
  `off-site-incomplete`, and `off-site-unverified` along with per-axis
  `axisOutcomes` metadata) separately outside `capturedNodeCount`, `totalCount`,
  and `entries`.
- `diagnostics`: single-call site-wide inventory of captured dependency selection
  failures (`failedSelections`) and node-level source/provider diagnostics
  (`sourceDiagnostics`), along with `capturedNodeCount`, `uncapturedNodeCount`,
  `failedSelectionCount`, `failedNativeSelectionCount`,
  `unexplainedFailedSelectionCount`, `failedSelectionsByCode`,
  `sourceDiagnosticCount`, and `sourceDiagnosticsByCode`. Each failed selection
  records source/target labels and states, axis, origin/intent, `sourceOrigin`,
  `effectiveTargetOrigin`, diagnostic `code`/`subject`/`message`,
  `selectedByOrdinaryNative`, and `explainedBy` (`"off-site-missing-target"`,
  `"prose-only-target"`, or `null` when unexplained). Use `diagnostics` directly
  whenever `stats` reports nonzero `failedSelectionCount` or
  `sourceDiagnosticCount` instead of sweeping individual nodes.
- `metadata`: included nodes with owner, tags, priority, or effort metadata.
- `search <text>`: included nodes whose label, title, owner, tag, or parent title contains the text, case-insensitively.
- `code <decl>`: statement-level entries with Lean preview keys or code data containing the declaration text.
- `stats`: site-wide census of distinct included node labels, including `statements`, `capturedNodeCount`, `uncapturedNodeCount`, `actionableCount` (matching `work-queue`), `proseOnlyCount` and `readyProseCount` (matching `prose-backlog`), `unresolvedReferenceCount` (matching `prose-backlog.unresolvedReferenceCount`, covering visible unresolved off-site references, which can overlap with visible prose selection failures to missing off-site targets), `failedSelectionCount` (total captured dependency selections with an error across included nodes, including non-native/prose and hidden selections), `failedNativeSelectionCount` (subset selected by ordinary native Lean realizations), `failedSelectionsByCode` (counts by selection diagnostic code such as `missing-native-contract` or `missing-target`), `sourceDiagnosticCount` (matching `diagnostics.sourceDiagnosticCount`), `byState` (`complete`, `locally-complete-blocked`, `native-actionable`, `native-blocked`, `prose-only`, `uncaptured`), `byKind`, `byOwner`, and `byTag`. Prefer `stats` over sweeping `node-compact` across every label when summarizing site progress; check `failedSelectionCount`, `failedNativeSelectionCount`, and `sourceDiagnosticCount` alongside `actionableCount` and `unresolvedReferenceCount`, and drill into them with `diagnostics` because on-site cross-package selection failures, hidden/non-visible selection failures, and source diagnostics do not appear in `work-queue` or `unresolvedReferenceCount`.

If generated data is missing, run `lake exe vbp build` first. If a label is unknown, `query` returns JSON with `"error":"unknown-label"`.

## Completeness evidence

For a current completeness claim, run `lake exe vbp build` then
`lake exe vbp query status <label>`. An existing site is suitable for historical
inspection; say that its evidence describes the last generation. Query is
read-only and does not recheck changed sources. `check` audits artifact
consistency and cannot establish freshness.

After checking `validation.captured: true`, read these fields under `validation`:

- `hasNativeDeclarations` and `hasAxiomLike`: whether the default Lean
  realization has associated declarations, and whether any accepted check
  observed an axiom-like declaration (inventory only, not an axiom policy).
- `nativeStatementComplete`, `hasNativeBodyRequirement`, `nativeBodyComplete`,
  and `proofRoleComplete`: local native checks before Blueprint prerequisites.
  Use `proofRoleComplete` for mathematical proofs, including proof-valued
  definitions; it is `null` when no proof applies. `hasNativeBodyRequirement`
  includes computational implementations, whereas a proposition definition can
  have only a statement check.
- `requiredComplete`, `selectedLeanUseCount`, `statementDependenciesComplete`,
  and `proofDependenciesComplete`: generated native requirements together with
  their selected Lean prerequisites. `requiredComplete` is not universal node
  completion and does not establish prose correspondence or foreign checks.
- `details.assessment`: node-scoped `SnapshotReport` with `realizations`,
  `translations`, `claims`, `requirements`, `reviewSelections`, and `evidence`.
  Each row in `validation.details.assessment.requirements[]` carries `value`,
  `localResult`, and prerequisite-closed `result` (`status`, `localComplete`,
  `blockedBy`, `diagnostics`). `result.blockedBy` lists immediate unfinished or
  cyclic prerequisite requirement keys; a requirement that fails locally while
  its prerequisites are complete has empty `blockedBy`, so inspect both
  `localResult` and `result.blockedBy`. A passing observation can be stale or
  unsuitable, and local approval can remain current while a proof prerequisite
  is unfinished. No meaningful contract means `unassessed`, not success.
- `details.nativeLocalSummary`, `details.uses`, and `details.sourceDiagnostics`:
  local native summary, full selected-use inventory (including failed selections
  such as `missing-native-contract` when depending on a prose-only node or
  `missing-target`), and source/provider diagnostics kept separate from native
  proof outcomes.
- `externalDeclarationChecks`: captured declaration-level native check reports
  (`name`, `facet`, `status`).

`sourceDeclarationSnapshots` remains display inventory (`sourceSnapshotStatus`);
never promote it to current validation when `validation.captured` is false.

Declaration-level `ProvedStatus` payloads (in
`validation.externalDeclarationChecks[].status` and display-only
`sourceDeclarationSnapshots[].sourceSnapshotStatus`) expose `verdict`,
`complete`, `knownSorry`, and `unverified`. A positive native completeness
result requires inspected checked coverage without reachable `sorryAx`.
Missing/hidden bodies remain unavailable; known holes and verification gaps may
coexist. A clean theorem statement can remain valid while its body is
unfinished. Used non-sorry axioms are reported separately; passing native checks
do not establish correspondence or eliminate those assumptions.

Known-sorry entries record `location` (`statement`, `proof`, `unknown`),
`origin` (`direct`, `dependency`, `unknown`), and optional `refs` source counts.
Verification gaps record location, declaration, and reason (`bodyUnavailable`,
`declarationUnavailable`, `uncheckedExpression`). Hidden imported bodies block
verification even when Lean's cached footprint is empty. More visible checked
bodies, for example through a producer capture or a full import, can supply
verification evidence; rebuild the producer and Blueprint to refresh it.

Blocked inspections can stop at the first checked witness on each axis. The
arrays record observed evidence, not every hole or verification failure. Empty
arrays alone never certify absence; use `complete`. Clean results still require
full closed coverage, even when a blocked result was cheap to obtain.

Completion concerns admitted `sorryAx`, not other legitimate axioms or the
intended mathematical meaning. Use the exact labeled contract and its assumptions when reporting what has
been established. Use work queues for planning: an inherited hole
or verification failure does not identify a local proof-writing task. Do not
infer completeness from absent warnings, preview text, or zero sorry counts.

## Check

`lake exe vbp check` audits an already-generated artifact boundary. It is not a repair phase or a required second step after normal generation: `build` catches Lean/Lake compilation, elaboration, generator, and rendering failures, and production generation constructs and finalizes the manifest/cache pair together. Use `check` for persisted, copied, or externally supplied output. It strictly parses generated graph projections and verifies that semantic entries, Lean preview keys, relation previews, and group previews have corresponding rendered HTML cache entries. It prints:

```json
{"apiStability":"unstable","ok":true,"manifestEntries":0,"htmlCacheEntries":0,"errors":[]}
```

The command exits nonzero when generated data is missing, malformed, or internally inconsistent.

## Fallback Without `vbp`

For older projects, inspect the generator entry point, then use:

```bash
lake lean <GeneratorMain>.lean -- --run <GeneratorMain>.lean --output _out/site
lake lean <GeneratorMain>.lean -- --run <GeneratorMain>.lean --dump-manifest
lake lean <GeneratorMain>.lean -- --run <GeneratorMain>.lean --dump-html-cache
lake lean <GeneratorMain>.lean -- --run <GeneratorMain>.lean --help
```

The manifest/cache files are implementation details for normal agent work; use them directly only when `vbp query` is unavailable or when debugging `vbp` itself.

## Adoption Boundary

This skill assumes the target project depends on a version of `VersoBlueprint` that provides `lake exe vbp`. Install or copy the whole `skills/verso-blueprint/` directory into the agent runtime's skill directory.

The `vbp query` JSON output is fully unstable for now. It is useful as an agent interface inside one release line, but it is not yet a public compatibility contract.
