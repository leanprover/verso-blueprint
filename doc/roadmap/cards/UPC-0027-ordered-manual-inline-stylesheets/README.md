# UPC-0027 Ordered Manual Inline Stylesheets

Status: open
Kind: upstream-api
Priority: medium
Origin: upstream-verso
Last reviewed: 2026-12-19
Owner: none
Issue: none linked
PR: none linked
Upstream timing: next supported-toolchain bump
Removal target: local cascade ordering in `Informal.PreviewManifest.withBlueprintCascade` once upstream supports the same placement and sharing
Related cards: UPC-0004, BPC-0001

## Summary

Verso Manual should emit inline stylesheets in a deterministic order that
extensions can rely on, for example the order in which they were registered.

## Impact

`TraverseState.extraCss` is a `HashSet CSS`, and `Html.page` writes it with
`extraCss.toArray`. The cascade order of every inline stylesheet therefore
depends on string hashes. When rules tie in specificity, editing any stylesheet
can change which rule wins in unrelated stylesheets.

## Roadmap Decision

Keep tracking order upstream. Blueprint can already share its rules across
pages. A replacement must preserve ordering, file sharing and project overrides.

## Reproduction Status

Reproduced on `feat/visual-design`. Removing the style switcher's stylesheet
moved the Blueprint block stylesheet from tenth to first among 14 inline
blocks, ahead of Verso's docstring styles. Lean declaration panels then grew
from 0.86rem to 1rem without any rule for them changing. A computed-style diff
across 21 pages showed the effect.

## Preliminary Analysis

The same `HashSet` holds styles contributed by Verso features, by Blueprint
block and command descriptors, and by downstream projects. An insertion-ordered
collection that still removes duplicates would preserve the current
deduplication. The public `TraverseState.modifyHtmlAssets` lets an extension
remove its own rules before emission. It cannot order the remaining set.
Verso writes ordinary `extraCssFiles` before all inline rules, which would
let Verso rules win ties against Blueprint.

## Scope Boundary

UPC-0004 owns structured runtime asset files, including script and stylesheet
URLs and their dependency order. This card owns only the inline `extraCss`
order. The two can land independently.

## Expected Behavior

Inline stylesheets are emitted in a documented, deterministic order, and
duplicates are still removed.

## Evidence

- `feat/visual-design` commit 915dad9c: `fix: emit Blueprint styles in a fixed
  cascade order`.
- `VersoBlueprintTests.BlueprintAssets` pins the local order and project overrides.
- `test_manual_pages_share_the_ordered_blueprint_stylesheet` checks that root
  and nested pages load the same file without inline copies.

## Current Workaround

`PreparedRendererState.emit` uses `withBlueprintCascade` to move marked rules
into one content-addressed file via `extraDataFiles`. The first `extraHead`
entry links it after Verso's inline rules and before the project's own head
entries. Each HTML layout shares one stylesheet. Each additional page
needs only a link to it.
