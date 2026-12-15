---
name: verso-blueprint
description: Work with Verso Blueprint Lean projects. Use when building or serving Blueprint HTML, querying Blueprint labels/dependencies/owners/tags/work queues/frontiers, debugging generated graph/summary/preview data, inspecting or editing Blueprint source modules, adding conservative Blueprint nodes or metadata, or running `lake exe vbp` workflows in repositories using `VersoBlueprint`.
---

# Verso Blueprint

## Quick Start

Prefer the project-local helper:

```bash
lake exe vbp discover
lake exe vbp build
lake exe vbp query labels
```

Read `references/vbp.md` when you need exact command behavior, JSON shapes, serve behavior, or fallback commands.

Read `references/authoring-patterns.md` before editing Blueprint source, adding nodes, changing dependencies, or diagnosing authoring syntax.

## Workflow

1. Run `lake exe vbp discover` first to identify the package, generator, top-level Blueprint module, output paths, and chapter candidates. If the Blueprint lives in a nested subproject (such as `blueprint/`), run `vbp` from that subproject root, and prefer the repository's documented build wrapper (such as `make blueprint`) when one manages required build environment variables or multi-step orchestration.
2. Build with `lake exe vbp build` before querying unless generated output already exists and the user only asks to inspect it. Use `lake exe vbp serve [--site <dir>] [--port <n>]` to serve an already-built site without forcing a rebuild.
3. Query with `lake exe vbp query ...` (for example `lake exe vbp query labels --native-state prose-only --owner Alice`); do not ask users to inspect manifest/cache files directly for normal tasks. Run `lake exe vbp <subcommand> --help` for focused local usage on any subcommand.
4. Use `lake exe vbp query stats` for a single-call site-wide census (`byCompletionState`, `byNativeState`, `capturedNodeCount`, `uncapturedNodeCount`, `actionableCount`, `proseOnlyCount`, `readyProseCount`, `unresolvedReferenceCount`, `failedSelectionCount`, `failedNativeSelectionCount`, `failedSelectionsByCode`, `sourceDiagnosticCount`, plus kind/owner/tag counts), `lake exe vbp query diagnostics` for a single-call site-wide list of all failed dependency selections and node `sourceDiagnostics` whenever those counters are nonzero, `lake exe vbp query node-compact <label>` for compact node metadata, declarations, and status (or `node <label>` for the full manifest record), `lake exe vbp query status <label>` for captured native checks and labeled realization/relation assessments, `lake exe vbp query frontier <label>` to explain a target's open prose/native prerequisites and blockers without inventing false local proof tasks (drill into any summarized ancestor with `frontier <ancestor>` or `node-compact <ancestor>`), `lake exe vbp query work-queue` for actionable Lean checks, and `lake exe vbp query prose-backlog` for nodes with Lean targets awaiting creation, including partially formalized nodes, plus site-wide unresolved authored references (pass `--ready-only` to keep only nodes with at least one ready target and omit `unresolvedReferences`; a ready node can still have blocked targets, such as a ready statement with a blocked proof, so dispatch only targets with `readyToCreate: true`). Do not infer clean dependency selection health from `actionableCount == 0` and `unresolvedReferenceCount == 0` alone: also check `failedSelectionCount`, `failedNativeSelectionCount`, `sourceDiagnosticCount`, and `byCompletionState`.
5. Edit source conservatively when requested. Preserve stable labels, use existing chapter/module patterns, and keep dependency intent clear.
6. Rebuild after source edits. Use `lake exe vbp check` when auditing persisted, copied, or externally supplied generated output. Report changed labels, changed dependency edges, and remaining diagnostics.

## Completeness claims

Build the current sources before claiming that a declaration is complete, even
when an older generated site exists. `status <label>` answers as of generation;
`check` audits persisted consistency and does not establish source freshness.
Use `validation.completionState` and `validation.completion` for the node's requested
work. A zero total is unassessed. `validation.nativeState` describes Lean
progress separately. Check `stats.completion.blueprint` for project-wide
reviews that may still be open when every assessed node is complete.
Read `validation.captured`, `validation.sourceDiagnostics`, and the explicit
native role standings (`validation.standing.statement`,
`validation.standing.implementation`, and `validation.standing.proof`). A native result does not establish
prose correspondence or an axiom-free theorem.
`sourceDeclarationSnapshots` is display inventory, not current validation
evidence. A preview can be uncaptured. `work-queue` lists only actionable
captured Lean checks. Use `prose-backlog` for Lean targets awaiting creation and
`frontier <label>` for target-scoped blockers and open plan prerequisites.
For one node's realizations (Lean, prose, other systems) and the links between
them, use `realizations <label>`; to learn why one of them or a link is not
complete and where to act first, use `why-not-complete <label>`.
Use `outstanding` to include project-only reviews and follow `nextOffset`
until null. Before dispatching work from `prose-backlog --ready-only`,
check `readyToCreate` on the exact candidate. A sibling may still be blocked.
Inspect known holes separately from unavailable coverage; do not infer a local
proof-writing task from a missing body, an inherited blocker, or a clean graph
color. Read `references/vbp.md` for the current query shape and trust boundary.

## Guardrails

- Treat `_out/site` as the default generated site. Use `--output` only for build destinations and `--site` only for reading an alternate generated site.
- Do not expose `blueprint-manifest.json` or `blueprint-html-cache.json` as the normal interface; `vbp query` and `vbp check` are the normal interface.
- Treat all `vbp query` JSON shapes as unstable. They are for current agent consumption, not a compatibility promise.
- Use `uses` only for mathematical dependency edges. Use `bpref` for prose links that should not affect the graph.
- Keep statement and proof dependencies separate. Statement blocks use statement-side `uses`; `:::proof` blocks use proof-side `uses`.
- Prefer small, explicit source patches over broad rewrites. Do not rename labels unless the user asks for a migration and validation plan.
- Before formalizing or proving a node, inspect its tags and `sourceLocation` via `node-compact <label>` (following `sourceLocation` to read the authored prose) and check open requirements with `why-not-complete <label>`. If a node is tagged `statement-review` or its authored prose explicitly marks an open specification or design hole, do not invent an unauthorized specification or weaken an invariant—report the design gap instead.
- If `vbp` is unavailable, fall back to the generator commands in `references/vbp.md` and explain that the project predates the helper.
