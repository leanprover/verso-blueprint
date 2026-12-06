# UPC-0028 Reserve Retained Traversal IDs in `Manual.traverse`

Status: open
Kind: upstream-api
Priority: medium
Origin: upstream-verso
Last reviewed: 2026-12-06
Owner: none
Issue: none linked
PR: https://github.com/leanprover/verso-blueprint/pull/535
Upstream timing: next supported-toolchain bump
Removal target: `Informal.withTraversalIds`, `Informal.collectInlineIds`, `Informal.collectBlockIds`, `Informal.collectPartIds`, and the mirrored traversal loop in `src/VersoBlueprint/HtmlDocument.lean`
Related cards: UPC-0002

## Summary

Have `Verso.Genre.Manual.traverse` (and a small helper on `TraverseState` for reserving IDs) collect and reserve all `Multi.InternalId` values already present in the incoming `Part Manual` (part metadata, title inlines, blocks, and subparts) before pass 0 allocates any fresh IDs.

## Impact

When a document that already carries assigned `InternalId`s is re-traversed with a fresh `TraverseState` and an earlier block extension splices new child blocks or inlines (for example, Blueprint lazy `{blueprint_node}` placements or adopted docstring bodies), `TraverseState.freshId` can allocate an ID that belongs to a later sibling block or inline not yet visited in pass 0. That silently aliases two distinct nodes onto the same `InternalId` and redirects public xref anchors without triggering a convergence error.

## Roadmap Decision

Track upstream in `verso`. Keep the Blueprint-local reservation workaround until `Manual.traverse` reserves pre-existing IDs natively (or exposes a public `TraverseState.reserveIds` API).

## Reproduction Status

Reproduced and locked by regression tests in `tests/VersoBlueprintTests/BlueprintImportedContributions/LateRender.lean` (`section RetainedPlacementIds`):
- Re-traversing a `Part Manual` through `HtmlDocument.traverse .multi` when an earlier `{blueprint_node}` grows to splice a nested `{blueprint_node}` before a later sibling `{blueprint_node}`.
- Re-traversing block arrays with retained block and inline IDs through `PreviewRender.traverseManualBlocks`.

## Preliminary Analysis

- `Verso.Genre.Manual.TraverseState` keeps its constructor private, so downstream code cannot update `state.ids` directly without round-tripping through the `ToJson`/`FromJson` checkpoint codec.
- `Verso.Genre.Manual.traverse` initializes `TraverseState.ofConfig` with an empty `ids` set and immediately runs `traverseMulti`. During pass 0, blocks visited earlier can call `freshId` before later siblings' retained `container.id` values have been seen.
- Reserving all retained part, inline, and block IDs once before pass 0 is O(AST size), requires no new traversal passes, and is a no-op on fresh documents that carry no pre-assigned IDs.

## Scope Boundary

- Owns reserving pre-existing `InternalId`s on fresh `TraverseState` initialization in `Verso.Genre.Manual.traverse` (and exposing a clean `TraverseState.reserveIds` helper for block-array callers).
- Does not own changing Verso's pass-0 replacement traversal semantics or checkpoint format.

## Expected Behavior

- `Verso.Genre.Manual.traverse` seeds `state.ids` with all retained `InternalId`s found in `text` (after `removeDraftParts` when `!config.draft`) before running pass 0.
- `TraverseState` exposes a public helper (for example `TraverseState.reserveIds : TraverseState → Std.TreeSet Multi.InternalId → TraverseState`) to remove the JSON checkpoint round-trip, and an upstream block-array ID reservation/collection helper (for example `TraverseState.reserveBlockIds`) if downstream preview runners should also drop their local AST ID collectors.

## Evidence

- Landed workaround and regressions in PR #535 (`1b9f303c`).
- Regression fixture: `tests/VersoBlueprintTests/BlueprintImportedContributions/LateRender.lean` (`section RetainedPlacementIds`).

## Current Workaround

- `src/VersoBlueprint/PreviewRender.lean` defines `withTraversalIds` (patching `"ids"` through `ToJson`/`FromJson`), `collectInlineIds`, `collectBlockIds`, and `collectPartIds`.
- `src/VersoBlueprint/HtmlDocument.lean` mirrors `Verso.Genre.Manual.traverse`'s initialization and pass loop whenever `collectPartIds` is non-empty.
- `src/VersoBlueprint/Informal/Block/Splice.lean` reserves the parent block's own `id` before splicing replacement children for direct `TraverseM` callers.
- Once Verso provides native `Manual.traverse` reservation and a `TraverseState.reserveIds` setter, delete `withTraversalIds` and the mirrored traversal loop in `HtmlDocument.lean`; deleting the local `collectInlineIds` / `collectBlockIds` / `collectPartIds` helpers additionally requires an upstream block-array collector or reservation API.
