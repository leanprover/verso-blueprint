# UPC-0025 Expose Loaded-Module Verified Source Query

Status: open
Kind: upstream-api
Priority: high
Origin: upstream-lake
Last reviewed: 2026-12-08
Owner: none
Issue: none linked
PR: none linked
Upstream timing: next supported-toolchain bump
Removal target: the imported-module heuristic branch in `sourcePathForModule?` (`validatedCachedModuleSourcePath?`, `moduleExtraEvidence`, `resolveModuleSourcePathWithCandidates?`) plus `packageRootFromOLean?`, `classifySelectionRange`, `readCandidateMatch`, `moduleSourceCandidates`, `searchPathModuleCandidates`, `resolveModuleSourcePath?`, and `resolveCachedModuleSourcePath?` in `src/VersoBlueprint/ExternalRefSnapshot.lean`; the `RuntimeCache.State.moduleSourcePaths` cache entries in `src/VersoBlueprint/RuntimeCache.lean`; and the heuristic source-disambiguation tests in `tests/VersoBlueprintTests/ExternalDeclRender.lean`
Related cards: UPC-0020, UPC-0023, UPC-0024

## Summary

Expose a supported Lean/Lake query mapping a loaded module (`ModuleIdx` / module
`Name`) in an active `Environment` to its canonical compiler input source path
(and package root / source digest), including when Lake runs with cache-in-place
artifacts (`LAKE_ARTIFACT_CACHE=true`, `LAKE_RESTORE_ARTIFACTS=false`).

## Impact

Blueprint needs each external declaration's authoritative `.lean` file path to
emit clickable source links, record `sourceLocation` in `blueprint-manifest.json`,
and let CLI / agent tools (`vbp query`, `vbp query code <decl>`) locate and edit
the defining declaration.

In multi-package Lake workspaces, flat `LEAN_SRC_PATH` / `LEAN_PATH` lookup
(`srcSearchPath.findModuleWithExt "lean" moduleName` / `Lean.findOLean`) cannot
distinguish two packages that define the same module name—most commonly `Main`,
where a transitive dependency such as `MD4Lean` ships `MD4Lean/Main.lean`
alongside a downstream project's own `src/Main.lean` (or a root `Main.lean`
under a non-default `srcDir`). Without an upstream module-to-source query,
Blueprint silently attributed all public theorems in a real downstream
repository (`riemann-hypothesis/src/Main.lean`) to `MD4Lean/Main.lean`,
breaking source links, manifest `sourceLocation` entries, and agent lookups.

To fix this safely without upstream support, Blueprint had to land a ~500-LOC
heuristic workaround in PR #544 (`e7e11c8b`) that infers package roots from
`.olean` paths, scans workspace and `LEAN_SRC_PATH` candidate `.lean` files, and
parses each candidate's source text around `Lean.findDeclarationRanges?`
selection ranges to disambiguate colliding module names.

## Roadmap Decision

Track as a high-priority upstream Lake/Lean API ask. Keep the PR #544 local
workaround until Lean/Lake exposes canonical loaded-module source metadata.

## Reproduction Status

Reproduced and covered by:
- Downstream real-world failure: a project whose root package defined `Main`
  under `src/Main.lean` while depending transitively on `MD4Lean` (which also
  ships `Main.lean`), causing `srcSearchPath.findModuleWithExt "lean" moduleName`
  to resolve `Main` to `MD4Lean/Main.lean`.
- Local regression tests in `tests/VersoBlueprintTests/ExternalDeclRender.lean`
  (added in PR #544, commit `e7e11c8b`), covering `Main` shadowing by a
  dependency, `srcDir`-relocated root modules, cache-in-place `.olean` paths
  without a package root, sibling checkouts, and `Lean.findDeclarationRanges?`
  range disambiguation.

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

- In production, `sourcePathForModule?` in
  `src/VersoBlueprint/ExternalRefSnapshot.lean` validates cached entries via
  `validatedCachedModuleSourcePath?` (backed by lookup/storage in
  `RuntimeCache.State.moduleSourcePaths` in `src/VersoBlueprint/RuntimeCache.lean`)
  and otherwise combines `.olean`-derived package-root anchoring
  (`packageRootFromOLean?`), workspace and `LEAN_SRC_PATH` candidate enumeration
  (`moduleSourceCandidates`, `searchPathModuleCandidates`), and
  declaration-range source-slice scoring (`classifySelectionRange`,
  `readCandidateMatch`, `moduleExtraEvidence`,
  `resolveModuleSourcePathWithCandidates?`) to disambiguate colliding module
  source files.
- Once Lean/Lake provides a direct loaded-module source query, replace the
  imported-module branch of `sourcePathForModule?` with that API and delete the
  heuristic candidate scanner, range-matching helpers, `resolveModuleSourcePath?`
  / `resolveCachedModuleSourcePath?` entry points, and `moduleSourcePaths` cache
  plumbing.
