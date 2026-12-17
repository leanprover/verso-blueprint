# UPC-0039 Atomic File Staging, `mkdtemp`, and `O_NOFOLLOW` Primitives in `IO.FS`

Status: open
Kind: upstream-api
Priority: medium
Origin: upstream-lean
Last reviewed: 2026-12-17
Owner: none
Issue: none linked
PR: none linked
Upstream timing: next supported-toolchain bump
Removal target: `withPrivateStagingDir`, `ensureRegularOrAbsentDestination`, and the Unix-only guard in `src/VersoBlueprint/Rosetta/Analysis.lean` (`saveRosettaBundle`)
Related cards: UPC-0043

## Summary

Expose portable atomic temporary-directory/file creation (`mkdtemp` / `mkstemp` with explicit initial permissions) and no-follow destination checks/replacements in Lean's `IO.FS` so tools can atomically write generated artifacts without symlink races, temp-path prediction, or Unix-only permission workarounds.

## Impact

Saving generated artifacts such as Rosetta analysis bundles (`saveRosettaBundle`) must not leave truncated files on failure, follow attacker- or user-placed symlinks, or widen existing `0600` file permissions. Without standard `IO.FS` primitives, Blueprint has to synthesize a PID/timestamp private `0700` staging directory, enforce `0600` manually via `IO.setAccessRights`, check `symlinkMetadata` twice around `IO.FS.rename`, and reject Windows outright.

## Roadmap Decision

Track upstream in Lean core `IO.FS`. Keep the local Unix-only `withPrivateStagingDir` bracket in `src/VersoBlueprint/Rosetta/Analysis.lean` until portable atomic staging primitives land upstream.

## Reproduction Status

Confirmed directly in `src/VersoBlueprint/Rosetta/Analysis.lean` (`saveRosettaBundle`) and tested in `tests/VersoBlueprintTests/BlueprintIsabelleRosetta.lean` (atomic replace, `0600` permission preservation, symlink destination rejection, directory destination rejection, and Windows unsupported guard).

## Preliminary Analysis

- `IO.FS.withFile` with `.writeNew` creates a file exclusively, but `IO.FS` has no `mkdtemp`/`mkstemp` primitive that atomically creates a uniquely named directory/file with initial mode `0700`/`0600`.
- `IO.FS.rename` does not provide a portable no-follow replacement check against pre-existing symlinks at the destination path, forcing a best-effort `symlinkMetadata` pre-check.
- `IO.setAccessRights` does not enforce owner-only ACLs on Windows, leaving Windows callers without an equivalent safe atomic-publish helper.

## Scope Boundary

- Owns portable `IO.FS` primitives for safe temporary staging directories/files and atomic no-follow file publication.
- Does not own Rosetta bundle schema validation or serialization (`Rosetta.Bundle.toJsonString`).
- [`UPC-0043`](../UPC-0043-transactional-generated-directory-targets/README.md) covers writer locking and publication after a whole build action succeeds. Filesystem primitives can land independently.

## Expected Behavior

- Lean's `IO.FS` provides a portable `withTempDir` / `mkdtemp` (owner-only mode where supported) and an atomic file-write helper that writes to a private temporary sibling and replaces regular/absent destinations safely across Unix and Windows.

## Evidence

- `src/VersoBlueprint/Rosetta/Analysis.lean` (`withPrivateStagingDir`, `ensureRegularOrAbsentDestination`, `saveRosettaBundle`)
- `tests/VersoBlueprintTests/BlueprintIsabelleRosetta.lean` (section 9: `saveRosettaBundle` atomic/permission/symlink checks)

## Current Workaround

- `src/VersoBlueprint/Rosetta/Analysis.lean` uses a Unix-only `0700` staging directory (`withPrivateStagingDir`), `0600` staged file creation, `symlinkMetadata` checks, and `IO.FS.rename`.
- Delete `withPrivateStagingDir`, `ensureRegularOrAbsentDestination`, and the Windows rejection branch in `saveRosettaBundle` once `IO.FS` provides portable atomic file publication.
