# `vbp` Reference

Use `lake exe vbp ...` from the Blueprint project root.

## Commands

Run `lake exe vbp --help` for complete local CLI usage, or `lake exe vbp <subcommand> --help` (for `discover`, `build`, `serve`, or `query`) for focused subcommand help. The main command forms are:

```bash
lake exe vbp discover
lake exe vbp build [--site <name>] [--output <dir>] [--pdf] [--verbose] [--serve] [--port <n>] [--rosetta-bundle <file>]
lake exe vbp serve [--site <dir>] [--port <n>]
lake exe vbp query [--site <dir>] <selector>
```

Query selectors:

```text
selectors
labels [--completion <state>] [--native-state <state>] [--owner <owner>] [--tag <tag>] [--kind <kind>]
node <label>
node-compact <label>
status <label>
frontier <label> [--full]
outstanding [--offset <n>] [--limit <n>]
realizations <label> [--full]
why-not-complete <label>
uses <label>
used-by <label>
group <label>
owners
tags
work-queue
prose-backlog [--ready-only] [--full]
diagnostics [--full]
metadata
search <text>
code <decl>
stats
```

Defaults:

- `build` writes `_out/site`.
- `serve` serves `_out/site/html-multi` without rebuilding.
- `query` reads `_out/site`.
- Pass `--output <dir>` only to choose where `build` writes generated output.
- Pass `--pdf` to build `_out/site/pdf/main.pdf` from the generated TeX.
- Pass `--verbose` to show Blueprint generation phase progress while building.
- Pass `--site <dir>` to `serve` or `query` only when reading a non-default site.

## Build And Serve

`discover` reports the Lake-backed package, discovered site or default document module (`siteModule`), custom site declaration (`siteDecl`, which is `null` for a default `<Lib>.Blueprint` site), source file (`siteFile`), and default output paths. Fields ending in `Guess`, such as `topLevelBlueprintModuleGuess` and `chapterCandidateGuesses`, are convention-based hints for agents and may be null or incomplete. The JSON includes `"apiStability":"unstable"` and a `discoveryErrors` array. When Lake workspace discovery fails or no `<Lib>.Site` or `<Lib>.Blueprint` module can be found, package and site fields are null and `discoveryErrors` explains why.

`build` discovers `<Lib>.Site` / `<Lib>.site`, or defaults to `<Lib>.Blueprint` when no custom site or legacy Main file is present (select explicitly via `--site <name>`), builds its imports with Lake, and runs `#blueprint_build` from a disposable non-module wrapper with the owning library's `leanOptions`:

```lean
import VersoBlueprint.SiteBuild
import <Lib>.Blueprint
#blueprint_build default <Lib>.Blueprint "--output" "<output>"
```

When a custom `<Lib>/Site.lean` is present, the wrapper runs `#blueprint_build <Lib>.site "--output" "<output>"` instead.

`build --verbose` passes `--verbose` through to the site build, enabling
Blueprint generation phase progress. `build` resolves the final destination and
serializes writers with a per-user lock. It passes a temporary `--output` to the
site builder. Use that path for generated files and post-render checks. The CLI
publishes only after a successful process exit. A direct Blueprint invocation
commits at the end of the renderer and its extra steps. The same staging rule
covers slide decks, including copying their preview data. Build a dependent
deck after the site completes. Nested builds fail promptly on lock conflicts,
including conflicts caused by the shared Unicode path lock.

HTML, TeX and PDF directories and whole slide decks carry a
`.vbp-generated.json` path list. A build refuses to replace an unmarked
directory. Choose a new output or move the old directory aside. Rebuilds
replace requested directories wholesale and warn about removed additions.
Edits to generated paths are overwritten silently. Keep custom inputs outside
these directories.

Pass `--pdf` to build `_out/site/pdf/main.pdf` from the generated TeX output.
`--pdf-engine <cmd>` and `--pdf-runs <n>` are forwarded to the generator when
the local project's `vbp` binary supports them; run `lake exe vbp build --help`
for the exact local flag surface. Pass `--rosetta-bundle <file>` to replay a
saved Rosetta foreign-code analysis bundle into the built site.

`build --serve` builds once, then serves `<output>/html-multi` with a local static server and keeps running. Without `--port`, it tries port `8000` and falls back to an available port. With `--serve --port <n>`, it fails if the requested port is unavailable. `--port` is accepted only with `--serve` on `build`. The command prints the actual preview URL.

`serve` serves an already-built site from `<site>/html-multi` (or `<site>` directly when `<site>/-verso-data/blueprint-manifest.json` exists) without forcing a rebuild. It defaults to `--site _out/site` and shares the same port selection behavior (`--port <n>` pins a fixed TCP port; omitting `--port` tries `8000` then falls back to an available port). If the HTML directory does not exist, `serve` exits nonzero and instructs you to run `lake exe vbp build` first.

`discover` and `query` print compact JSON to stdout on success.
When running repeated `query` calls in an already-built project (especially inside scripts or agent pipelines that require empty stderr and clean JSON), invoke the compiled `vbp` binary directly (for example `.lake/packages/VersoBlueprint/.lake/build/bin/vbp query --site _out/site ...`) instead of `lake exe vbp`, which replays dependency build warnings to stderr and adds Lake startup overhead. Note that `discover` on `.lean` lakefiles still needs a Lake environment (`lake env ...` or `lake exe vbp discover`).
`build` streams the attached Lake/site stdout and stderr. If the site
build fails, `vbp` writes `vbp build: site build failed ...` to stderr and
exits nonzero.
Argument errors print to stderr and exit with code 2. Missing or inconsistent
generated data also prints an error to stderr and exits nonzero.

## Query Output

All query commands print compact JSON for agent consumption. The JSON shape is fully unstable today; do not treat it as a compatibility contract. Top-level query objects include `"apiStability":"unstable"`. Query arguments are validated before generated data is read, so unknown or malformed selectors do not require a built site. Query reads the semantic manifest only for valid selectors.

- `selectors`: query selector forms supported by this `vbp` binary. This selector does not require generated Blueprint data.
- `labels [--completion <state>] [--native-state <state>] [--owner <owner>] [--tag <tag>] [--kind <kind>]`: compact node summaries for included Blueprint nodes in `manifest.nodes` (including statement blocks, external-markup statements, proof-only nodes, and bodyless nodes). Multi-node list queries (`labels`, `work-queue`, default `prose-backlog`, `metadata`, `search`, `code`) emit compact node summary fields (`label`, `title`, optional `kind`, non-default `facet`, distinct `authoredLabel`, and populated triage fields only, omitting null/empty triage fields, `key`, `href`, and `leanCodePreviewKeys`; inspect a single node with `node <label>` or `node-compact <label>`). Optional filters combine as logical AND and are validated before reading the manifest:
  - `--completion <state>` selects requested work. Choose `complete`, `incomplete`, `unassessed` or `uncaptured`.
  - `--native-state <state>` selects one of `complete`, `locally-complete-blocked`, `native-actionable`, `native-blocked`, `prose-only`, `uncaptured`.
  - `--owner <owner>`: canonical author ID first, else unique `ownerDisplayName` alias, resolved against owners present on site-included entries in the manifest (declared authors with zero site entries have no manifest record and fail with `No entry in this site has Blueprint owner '...'`).
  - `--tag <tag>` / `--exclude-tag <tag>`: case-normalized match against declared `:::tag` entries in `manifest.tags` (may be repeated; unknown tags fail; a declared tag with zero nodes matches zero entries or excludes nothing).
  - `--kind <kind>`: one of `definition`, `proposition`, `lemma`, `theorem`, `corollary`, `unknown` (case-insensitive).
- `node <label>`: one complete node entry with title, kind, href, parent/group, owner/tags/priority/effort/PR/issue links, statement/proof uses, reverse uses, group data, and Lean preview keys (or bodyless occurrence metadata when no preview resource exists).
- `node-compact <label>`: compact node record retaining authored identity, metadata/links, source location, statement/proof uses, reverse-use labels, canonical declarations/ranges (without rendered HTML payloads), and compact captured status (including independent `proseCorrespondence`), while omitting sibling group expansion and full `codeData` blobs.
- `status <label>`: requested work, native checks and node-scoped diagnostics. Returns `asOf: "captured-build"` or `"uncaptured"`, `validation` (including `captured`, nullable role standings under `standing`, `axiomLike`, graph statuses, `actionableStage`, `sourceDiagnostics`, and `externalDeclarationChecks`), and display-only `sourceDeclarationSnapshots`. For per-realization and link requirement results, use `realizations <label>` or `why-not-complete <label>`.
- `frontier <label> [--full]`: follows exact realization citations, policy relations, and
  validation requirements from a node. Read `target` for captured status and
  independent `proseCorrespondence` for prose and docstring realizations.
  Read `dependencies` and `relations` for the reached work, `unresolvedPrerequisites` for failed selections and pending
  policy citations, and `cycles[*].requirements` for validation cycles.
  `nextActions[*].action` carries a typed `createTarget` with its exact target,
  `finishNative` with its requirement, or `reviewCorrespondence` with its
  requirement. Read `policyReview.owner` for policy reviews, or the named
  subject's translation or claim owner for other correspondence reviews.
  The corresponding `kind` values are
  `create-target`, `finish-native`, and `review-correspondence`.
  Treat `nextActions` as navigation. A review can be optional even on a
  complete blueprint, or blocked by a prerequisite. Check the selected
  obligations, readiness and project holds before assigning work.
  Compact and `--full` responses use the same structural `relations[].key`.
  Join on this key. Two cards can share a name, project and target.
  Read the project from `key.authored.project` or
  `key.policy.obligation.target.origin`.
  - **Compact** is the default. The walk still visits every reachable
    prerequisite. `counts.omittedCompletedAncestors` and
    `counts.omittedCompletedRelations` count settled rows left out of the
    response. `target.assessment.proseCorrespondence` counts completed root
    links in `omittedCompletedTranslations` and `omittedCompletedOtherTranslations`.
  - Compact `dependencies` use `[origin, format, role]` realization tuples,
    `depth`, `via` vertex tuples and `edgePurpose`. The defaults are
    `rendered: true` and `planned: false`. `unresolvedPrerequisites` includes
    origins, diagnostics and `[node, origin, format, role]` outstanding tuples.
    For `nextActions` and `cycles`, each path step has `to` and `edgePurpose`.
    `skippedCompleted` counts runs of at least two settled intermediate steps.
  - **`--full`** includes completed ancestors, root links and relations,
    typed `PathStep` records (`source`, `target`, `edgePurpose`) and `UseEdge`
    selections. A citation's destination combines the selector's node with
    the gated target's origin and format. Rendered relations use
    `RealizationDisplay.Link`. A row without a card includes `key`, `kind`,
    `source`, `target`, `standing` and any `openRequests`.
  - Use `--` before labels starting with `--`.
  For an off-site dependency, `rendered: false` describes page availability.
  Read the captured `standing` on the compact dependency or under
  `realization` in full mode when present.
- `realizations <label> [--full]`: the node's realizations in each language, the links relating them with their claims, and each requirement's result, reasons and evidence (review outcomes, the axioms a checked proof relies on). Start with the compact metadata. Use `--full` for exact external document text. A zero-byte document then has `text: ""`. Use `realizations --full -- <label>` for flag-like labels.
- `outstanding [--offset <n>] [--limit <n>]` lists unfinished requests for the whole blueprint, including work outside site pages. Follow `nextOffset` until null (default page size 50). Use `kind` and `key` together for identity. A missing `node` means project-only work. Read `codes` and `blockedBy` when present. Open `correspondence`, `translation`, and `realization` items with locally unfinished, available reviews include `reviewBindings` (`requirement`, `criterion`, `reviewer`, `binding`, and local `codes`) — and `frontier <label>` includes `binding` on `review-correspondence` actions — for quoting literal `ReviewJudgment.binding` strings (paired with `ReviewSelection`). A single repair may resolve several requests.
- `why-not-complete <label>` includes the node's full `outstanding` subset and returns `tags` and a brief `validation` with the same node progress as `status`. Optional facets can have explanations even on a complete node. Read `explanations` for each realization or link of the node that is not complete, the open requirements, where the chains of what they wait on end (possibly on other nodes), and `start`, the requirement to act on first.
- `uses <label>`: statement/proof dependencies and resolved related entries for one label.
- `used-by <label>`: reverse dependencies for one label.
- `group <label>`: group metadata and sibling entries for one label, when present.
- `owners` and `tags`: distinct owners across included Blueprint nodes, and declared `:::tag` IDs from `manifest.tags` (including declared tags with zero nodes).
- `work-queue [--action <kind>] [--completion <state>] [--native-state <state>] [--owner <owner>] [--group <group>] [--tag <tag>] [--exclude-tag <tag>] [--kind <kind>]`: included node labels with ready native (`finish-native`) or prose creation (`create-target`) frontier actions. Each entry carries entry-level `statementStatus` / `proofStatus` (when native actions are present) and its `actions` array (`{kind: "finish-native", requirement, realization, stage}` for every actionable native requirement and/or `{kind: "create-target", target}`). Pass `--action finish-native` or `--action create-target` to restrict actions, and use the same node filters as `labels` (case-normalized `--tag` / `--exclude-tag`, `--group`, `--owner`, `--kind`, `--completion`, `--native-state`). The queue is available with or without a graph block. Use `prose-backlog` for blocked candidates, citation cycles, and unresolved references, and `frontier <label>` for target-scoped blockers. Missing or unusable external declarations appear in `diagnostics`.
- `prose-backlog [--ready-only] [--full]`: included nodes with Lean targets
  requested explicitly or through policy. Only dispatch a target with
  `readyToCreate` set to true in compact or full output. A ready node can
  also have blocked targets. By default, each entry uses compact node summary
  fields and lists `targetCandidates` with compact `[node, origin, format, role]`
  `target` tuples (matching `outstanding` tuples directly, including for
  punctuated labels) and citation counts (`pendingCount`, `unassessedCount`, and
  optional `outstanding` tuples; pass `--full` for full node summary fields,
  typed `RealizationKey` targets, and full `citations` arrays), and
  `readyForFormalization` indicates that a creation action is available (and
  `inCycle` marks entries blocked by a dependency cycle). The
  `readyCount` agrees with `stats.ready.createTarget`, `totalCount` counts all
  formalization backlog entries, `cyclicCount` counts entries blocked in a
  cycle, and `readyOnly` indicates whether filtering
  was requested. Pass `--ready-only` to return only entries with
  `readyForFormalization: true` and an empty `unresolvedReferences` array while
  keeping `totalCount`, `readyCount`, and `unresolvedReferenceCount` accurate
  for the whole site. Reverse Lean-to-Verso work appears in `frontier <label>`.
  The backlog also reports `uncapturedNodeCount`, `unresolvedReferenceCount`,
  and (without `--ready-only`) `unresolvedReferences` (compact by default; pass
  `--full` for the full captured `selection` edge). `--ready-only` and `--full`
  may be combined in either order.
- `diagnostics [--full]`: single-call site-wide inventory of captured dependency selection
  failures (`failedSelections`) and source/provider diagnostics
  (`sourceDiagnostics` — covering captured nodes, site-level diagnostics such as
  policy quarantine with `label`/`authoredLabel`/`sourceNativeState`/`sourceLocation`
  set to `null`, and unattached source-document diagnostics which also carry
  their `document` key `{context, path}`), along with `capturedNodeCount`,
  `uncapturedNodeCount`, `failedSelectionCount`, `failedNativeSelectionCount`,
  `unexplainedFailedSelectionCount`, `failedSelectionsByCode`,
  `sourceDiagnosticCount`, and `sourceDiagnosticsByCode`. Each failed selection
  records source/target labels and states, `source`, diagnostic `code`/`subject`/`message`,
  `selectedByOrdinaryNative`, and `explainedBy` (`"off-site-missing-target"`,
  `"prose-only-target"`, or `null` when unexplained); pass `--full` to also embed
  the raw captured `selection` edge. Use `diagnostics` directly whenever `stats`
  reports nonzero `failedSelectionCount` or `sourceDiagnosticCount` instead of
  sweeping individual nodes.
- `metadata`: included nodes with owner, tags, priority, or effort metadata.
- `search <text>`: included nodes whose label, title, owner, tag, or parent title contains the text, case-insensitively.
- `code <decl>`: statement-level entries with Lean preview keys or code data containing the declaration text.
- `stats`: site-wide census of distinct included node labels, including `statements`, `capturedNodeCount`, `uncapturedNodeCount`, `ready` (`ready.nodes` matching `work-queue`, `ready.finishNative` matching `work-queue --action finish-native`, and `ready.createTarget` matching `work-queue --action create-target` and `prose-backlog.readyCount`), `proseOnlyCount`, `unresolvedReferenceCount` (matching `prose-backlog.unresolvedReferenceCount`), `failedSelectionCount` (total captured dependency selections with an error across included nodes, including non-native/prose and hidden selections), `failedNativeSelectionCount` (subset selected by ordinary native Lean realizations), `failedSelectionsByCode` (counts by selection diagnostic code such as `missing-realization`, `planned-realization`, or `missing-node`), `sourceDiagnosticCount` (matching `diagnostics.sourceDiagnosticCount`), `byCompletionState` (requested work), `byNativeState` (`complete`, `locally-complete-blocked`, `native-actionable`, `native-blocked`, `prose-only`, `uncaptured`), and uniform `{total, complete, incomplete, unassessed, uncaptured, ready}` progress maps in `byKind`, `byOwner`, and `byTag`. The separate `completion` totals include the entire admitted blueprint, even work outside the site. Prefer `stats` over sweeping `node-compact` across every label when summarizing site progress; check `failedSelectionCount`, `failedNativeSelectionCount`, and `sourceDiagnosticCount` alongside `ready.nodes` and `unresolvedReferenceCount`, and drill into them with `diagnostics` because on-site cross-package selection failures, hidden/non-visible selection failures, and source diagnostics do not appear in `work-queue` or off-site `unresolvedReferenceCount`.

If generated data is missing, run `lake exe vbp build` first. Node selectors
accept public labels and canonical Lean names such as the `node` field of a
frontier action. For a label that looks like an option, use its canonical
spelling, for example `«--site»`. Both `frontier` and `realizations` also
accept the literal label after `--`, as in `vbp query realizations --full -- --site`.

On exit 1, check the output stream. JSON on stdout with
`"error":"unknown-label"` means the site has no such node. This can happen
for an off-site dependency. A diagnostic on stderr means the site could
not be read. Invalid arguments exit 2 with a diagnostic on stderr.
A successful query with an empty result exits 0.

## Completeness evidence

For a current completeness claim, run `lake exe vbp build` then
`lake exe vbp query status <label>`. An existing site is suitable for historical
inspection; say that its evidence describes the last generation. Query is
read-only and does not recheck changed sources.

After checking `validation.captured: true`, read these fields under `validation`:

- `validation.completionState` reports completion of requested work. `validation.completion` gives satisfied and total counts. A zero total is unassessed. Null counts mean no captured completion.
- `validation.nativeState` reports native progress independently. A completed statement can still have a pending proof request.
- `validation.standing.statement`, `validation.standing.implementation`, and
  `validation.standing.proof` carry the ordinary Lean standings by role.
  A null slot indicates an absent role. `waiting` indicates locally complete
  checks with open prerequisites. Proof-valued definitions contribute to
  `proof`. Use the separate realization or link results for prose
  correspondence and foreign checks.
- `validation.axiomLike` reports whether an accepted native check saw an
  axiom-like declaration.
- `validation.sourceDiagnostics`: node-scoped source/provider diagnostics kept
  separate from native proof outcomes (also aggregated site-wide by
  `lake exe vbp query diagnostics`).
- `externalDeclarationChecks`: captured declaration-level native check reports
  (`name`, `facet`, `status`).
- To inspect why any realization or link on a node is incomplete, run
  `lake exe vbp query why-not-complete <label>` (or `realizations <label>` and
  `frontier <label>`). No meaningful contract means `unassessed`, not success.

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

## Fallback Without `vbp`

Prefer `lake exe vbp build` (with `--site <Lib>` or `--site <Module>:<decl>` when needed) so capture inherits the site library's `leanOptions` and runs inside `vbp`'s output lock and transaction. For low-level debugging only, a standalone non-module file invoking `#blueprint_build <Lib>.site` can be run from the command line with `lake lean` (never inside the Lean editor/LSP; note that `lake lean` applies package options rather than library `leanOptions` and bypasses `vbp`'s outer transaction).

The manifest/cache files are implementation details for normal agent work; use them directly only when `vbp query` is unavailable or when debugging `vbp` itself.

## Adoption Boundary

This skill assumes the target project depends on a version of `VersoBlueprint` that provides `lake exe vbp`. Install or copy the whole `skills/verso-blueprint/` directory into the agent runtime's skill directory.

The `vbp query` JSON output is fully unstable for now. It is useful as an agent interface inside one release line, but it is not yet a public compatibility contract.
