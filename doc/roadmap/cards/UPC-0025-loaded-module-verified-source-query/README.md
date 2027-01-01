# UPC-0025 Expose Loaded-Module Verified Source Query

Status: open
Kind: upstream-api
Priority: high
Origin: upstream-lake
Last reviewed: 2027-01-01
Owner: none
Issue: none linked
PR: none linked
Upstream timing: next supported-toolchain bump
Removal target: standalone source discovery in `Source/Resolution.lean`, `LakeLayout.lean`, `LakeWorkspace/ReadConfig.lean` and the layout cache in `RuntimeCache.lean`
Related cards: UPC-0020, UPC-0023, UPC-0024

## Summary

Expose a supported Lean/Lake query mapping a loaded module (`ModuleIdx` / module
`Name`) in an active `Environment` to its canonical compiler input source path
(and package root / source digest), including when Lake runs with cache-in-place
artifacts (`LAKE_ARTIFACT_CACHE=true`, `LAKE_RESTORE_ARTIFACTS=false`).

## Impact

Editor navigation and direct Lean commands can have a loaded environment
without the Lake workspace that prepared it. Choosing the first file on a
search path can open a different package's source at a plausible line.

## Roadmap Decision

Keep the upstream request for callers without a Lake selection. A project
build already has that selection. It need not verify compiled files by
reading declaration text or comparing nearby names.

## Reproduction Status

- A project can define `Main` under `src/Main.lean` while MD4Lean supplies
  another `Main.lean`. Flat source search can select MD4Lean.
- `tests/integration/check_default_site.py` compares a clean custom build
  and a default build with competing files, then moves the declaration and
  checks the link after rebuilding.
- `tests/VersoBlueprintTests/BlueprintWidget.lean` covers standalone lookup
  across different library layouts and ambiguous owners.

## Preliminary Analysis

- `Environment.header.moduleNames` and `Lean.findDeclarationRanges?` give a
  declaration's defining module name and source line/column range, but the
  loaded `Environment` carries neither the originating `.lean` path nor the
  originating Lake package root.
- `Lean.findOLean` and `srcSearchPath.findModuleWithExt "lean" moduleName`
  perform first-match linear searches over flat `LEAN_PATH` / `LEAN_SRC_PATH`
  lists. Search order is not guaranteed to agree with Lake's per-module build
  graph when two packages export identically named modules (such as `Main`),
  when a package uses a non-default `srcDir`, or when `.olean` files live in a
  content-addressed artifact cache (`LAKE_ARTIFACT_CACHE=true`,
  `LAKE_RESTORE_ARTIFACTS=false`, see `UPC-0020`).
- Lake already knows the exact input `.lean` file, package root, and source hash
  for every module it builds or passes via `--setup` JSON; recording that
  metadata in the loaded module / Lake setup context would make source lookup
  an O(1) exact query instead of filesystem scanning and text-slice heuristics.
- Note that compiled-artifact realization capture itself relies on loaded
  `.olean` artifacts and does not depend on reading `.lean` source files; this
  card is specifically for authoritative source-path provenance.

## Scope Boundary

- Owns an upstream Lean/Lake API returning the canonical source file path (and
  optional package root / digest) for a loaded module in `Environment` / `CoreM`.
- Does not own general external-consumer compatibility for cache-in-place
  artifact paths (`UPC-0020`), declaration docstring ranges (`UPC-0023`), or
  Verso Lean fence source mapping (`UPC-0024`).

## Expected Behavior

- Given a loaded `Environment` and a `ModuleIdx` (or loaded module `Name`), Lean
  or Lake exposes a supported query returning the module's canonical source path
  (or package-relative path + package root) and source digest as compiled into
  the loaded artifact.
- Colliding module names across packages (for example, a project's `Main` vs. a
  dependency's `Main`) resolve unambiguously to the exact module that was loaded
  into the `Environment`, regardless of `LEAN_SRC_PATH` order, custom `srcDir`,
  or cache-in-place `.olean` storage.

## Evidence

- PR #544 (`e7e11c8b`, *fix: anchor external module source lookup to olean
  package and selection range*): +482 / -29 lines in
  `src/VersoBlueprint/ExternalRefSnapshot.lean`, +23 / -5 lines in
  `src/VersoBlueprint/RuntimeCache.lean`, and +460 / -0 lines in
  `tests/VersoBlueprintTests/ExternalDeclRender.lean`.

## Current Workaround

`vbp build` passes its selection directly to capture and rendering.
Standalone lookup narrows the source search using materialized artifacts
when available and withholds ambiguous locations. Replace that lookup when
the upstream query is available. The project wrapper can also drop its
temporary directory groups once the same query works for cache-in-place
imports.
