# UPC-0041 Clean Multi-Page HTML Emission and Stale Route Pruning

Status: open
Kind: upstream-api
Priority: medium
Origin: upstream-verso
Last reviewed: 2026-12-17
Owner: none
Issue: none linked
PR: none linked
Upstream timing: next supported-toolchain bump
Removal target: HTML-specific ownership and stale route detection in `src/VersoBlueprint/HtmlRoutes.lean` once Verso guarantees clean emission
Related cards: UPC-0015, UPC-0039, UPC-0043

## Summary

Give Verso's `Manual.emitHtmlMulti` a way to emit a complete, clean HTML
directory including assets declared through `extraFilesHtml`.

## Impact

When a manual renames or drops a chapter, emitting over the old tree can
leave a stale section page that still looks like part of the current manual.

## Roadmap Decision

Track clean HTML emission in Verso. Blueprint can retire its separate route
audit once Verso guarantees the same behavior. A whole project can still fail
after rendering, so the outer publication step remains independent.

## Reproduction Status

The tests render `originalRouteDoc`, add unmanaged pages, then rebuild as
`rebuiltRouteDoc`. They check that the old routes disappear, additions
produce warnings and `vbp check` accepts the replacement.

## Preliminary Analysis

Verso knows which sections and extra assets it emits. Building a fresh tree
avoids inferring ownership from HTML headers, file sizes or timestamps.

## Scope Boundary

- Owns clean multi-page HTML emission (preventing or pruning stale generated routes across rebuilds) in Verso's `Manual` genre.
- Does not own portable `IO.FS` atomic staging/temp-dir primitives (`UPC-0039`) or compact `xref.json` emission (`UPC-0015`), though both compose cleanly with this change.
- [`UPC-0043`](../UPC-0043-transactional-generated-directory-targets/README.md) covers locking and publication across the whole build, including checks that run after Verso returns.

## Expected Behavior

- Rebuilding a multi-page Verso manual into an existing destination after renaming or removing sections leaves no stale generated `<Section>/index.html` pages behind.
- Failed or partial builds preserve the previous working site.
- Project-configured `extraFilesHtml` and unrelated files outside `html-multi/` are preserved, and single-page-only or delayed builds do not disturb multi-page outputs.

## Evidence

- `leanprover/verso-blueprint#577` (`fede4a46`: `fix: prune stale generated HTML routes on vbp build`)
- `src/VersoBlueprint/HtmlRoutes.lean`
- `src/VersoBlueprint/PreviewManifest.lean` (`emitBlueprintHtml`, `blueprintMainCore`)
- `src/VersoBlueprint/VbpMain.lean` (`build`)
- `tests/VersoBlueprintTests/Vbp.lean` and `tests/integration/check_vbp_failure_protocol.py`

## Current Workaround

[Blueprint PR #643](https://github.com/leanprover/verso-blueprint/pull/643)
stages fresh HTML and replaces marked directories under the writer lock.
The marker lists relative paths so added files can be reported. The
read-only `vbp check` audit still detects stale manual pages.
