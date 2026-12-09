# UPC-0037 Lightweight Read-Only Lake Workspace Metadata Query

Status: open
Kind: upstream-api
Priority: medium
Origin: upstream-lake
Last reviewed: 2026-12-08
Owner: none
Issue: none linked
PR: none linked
Upstream timing: next supported-toolchain bump
Removal target: `src/VersoBlueprint/LakeWorkspace.lean` (`findLakeInstallForLean`, `loadWorkspace`, `sourceDirsOfWorkspace`, `packageTargetsOfWorkspace`, `workspaceSourceTargets`), `src/VersoBlueprint/Rosetta/PackageTarget.lean`, and `supportInterpreter := true` where needed solely for workspace discovery
Related cards: UPC-0025

## Summary

Provide a lightweight read-only Lake API (or structured CLI metadata output) that reports a workspace's resolved packages, compiler package IDs, package root directories, and library/executable `srcDir`s without invoking `Lake.loadWorkspace` or requiring `supportInterpreter := true` in downstream tools.

## Impact

Both `vbp` (`src/VersoBlueprint/VbpMain.lean`) and live Rosetta analysis (`src/VersoBlueprint/Rosetta/Analysis.lean`) only need read-only workspace metadata (package names, package roots keyed by compiler package ID, and library/executable source directories). Today, querying that metadata requires importing `Lake.Load.Workspace`, replicating `findLakeInstallForLean` to locate Lake from Elan sysroots, linking `supportInterpreter := true` on any executable using it, and evaluating full Lakefiles.

## Roadmap Decision

Track upstream in Lake. Keep the shared non-core `src/VersoBlueprint/LakeWorkspace.lean` leaf until Lake provides a lightweight read-only workspace metadata query.

## Reproduction Status

Confirmed directly in `src/VersoBlueprint/LakeWorkspace.lean`, `src/VersoBlueprint/VbpMain.lean`, `src/VersoBlueprint/Rosetta/Analysis.lean`, and `lakefile.lean` (`VersoBlueprintLakeWorkspace` kept outside precompiled `VersoBlueprint` to avoid `libLake_shared.so` plugin/dynlib coupling).

## Preliminary Analysis

- `Lake.loadWorkspace` is the only in-process API exposing `workspace.packages`, `pkg.id?`, `pkg.dir`, `pkg.srcDir`, `lib.srcDir`, and `exe.toLeanLib.srcDir`.
- Loading a Lean-configured workspace in-process forces `supportInterpreter := true` on executables like `vbp` and `isabelle-blueprint-docs`, and forces Blueprint to keep `VersoBlueprint.LakeWorkspace` outside the precompiled `VersoBlueprint` library.
- A read-only metadata query (such as `lake query --json` workspace/package metadata or a lightweight Lake metadata library without interpreter execution) would remove the `Lake.Load.Workspace` dependency from both `vbp` and Rosetta analysis runners.

## Scope Boundary

- Owns read-only discovery of Lake workspace packages, package roots, and target `srcDir`s from CLI/tooling processes.
- Does not own verified source-path lookup for already-loaded Lean modules inside elaboration (`UPC-0025`).

## Expected Behavior

- Lake exposes a lightweight, stable read-only query returning each package's compiler package ID, canonical root directory, and library/executable source directories without requiring `supportInterpreter := true` in the caller.

## Evidence

- `src/VersoBlueprint/LakeWorkspace.lean`
- `src/VersoBlueprint/VbpMain.lean` (`generatorContext`, `generateSite`)
- `src/VersoBlueprint/Rosetta/Analysis.lean` (`resolveSourceForPart`)
- `lakefile.lean` (`VersoBlueprintLakeWorkspace`, `vbp`, `isabelle-blueprint-docs`)

## Current Workaround

- `src/VersoBlueprint/LakeWorkspace.lean` wraps `Lake.findLeanInstall?`, `findLakeInstallForLean`, and `Lake.loadWorkspace`, declared as a separate non-precompiled `lean_lib VersoBlueprintLakeWorkspace` after `VersoBlueprint` in `lakefile.lean`.
- Delete `src/VersoBlueprint/LakeWorkspace.lean` (and remove `VersoBlueprintLakeWorkspace` and metadata-only `supportInterpreter := true` flags) once Lake exposes a lightweight read-only metadata query.
