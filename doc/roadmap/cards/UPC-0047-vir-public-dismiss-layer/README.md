# UPC-0047 Public VIR Dismiss Layer Stack

Status: open
Kind: upstream-api
Priority: medium
Origin: upstream-lean-vir
Last reviewed: 2026-12-26
Owner: none
Issue: none linked
PR: none linked
Upstream timing: next supported-toolchain bump
Removal target: `isDismissEscape`, Cast DOM attribute probing, and the four `document` `keydown` / outside-press dismiss listeners across `src/VersoBlueprintVir/PageUi/{Surface,Placement,InlinePreview,RelationPanel,Template}.lean`
Related cards: UPC-0046

## Summary

Expose VIR's existing `Browser.Internal.addDismissLayer` stack as a public
`DomM` API so page UIs and embedded `verso-cast` tooltips participate in one
shared Escape / outside-press dismiss stack scoped by an `AbortSignal`.

## Impact

Blueprint currently registers four separate `document` `keydown` listeners
across `InlinePreview`, `Placement`, and `RelationPanel`, re-implements the
dismiss-key predicate (`isDismissEscape` in `Surface.lean`), and probes
`verso-cast` DOM attributes to guess whether Cast will consume Escape first.
In addition, typed `document` `keydown` listeners emit console `TypeError`s if
a third-party script dispatches a synthetic non-`KeyboardEvent` `"keydown"` on
`document`.

## Roadmap Decision

Track upstream with `lean-vir` (queued for VIR intake). Once exposed publicly
and confirmed that the Blueprint page program and `verso-cast` share one host
dismiss stack, register each open panel via the public API and delete the
local Escape/outside-press plumbing.

## Reproduction Status

Traced in `src/VersoBlueprintVir/PageUi/Surface.lean` (`isDismissEscape`),
`InlinePreview.lean`, `Placement.lean`, and `RelationPanel.lean`, and confirmed
in `tests/browser/test_vir_client.py` (synthetic `Event("keydown")` on
`document` logs a console error).

## Preliminary Analysis

VIR 26 already implements `Browser.Internal.addDismissLayer signal doc escape
outside` in `vir-active-host-bindings.js` with the exact predicate
(`key === "Escape" && !defaultPrevented && !isComposing && !repeat`), and
`verso-cast` tooltips already use it. Promoting this binding out of
`Browser.Internal` into the public browser API requires minimal host change.

## Scope Boundary

Owns public exposure of the shared dismiss stack in `lean-vir` and removing
Blueprint's duplicate Escape/outside-press handlers. Does not own unifying
listeners, timers, and promise settlement under `DomScope` (tracked in
`doc/ROADMAP.md` and `UPC-0046`).

## Expected Behavior

- Each open Blueprint panel registers a dismiss layer tied to its
  `AbortSignal`.
- The topmost open layer (whether a Blueprint panel or a `verso-cast` tooltip)
  handles the first Escape or outside press; disposing the panel's signal
  automatically unregisters its layer.
- Non-`KeyboardEvent` synthetic `"keydown"` events on `document` are ignored
  without console errors.

## Evidence

- Post-`#714`/`#725` browser probe in [the browser client tests](../../../../tests/browser/test_vir_client.py) (synthetic `Event("keydown")` on `document` emits one console error per registered typed listener).
- Local `document` `keydown` registrations in [InlinePreview.lean](../../../../src/VersoBlueprintVir/PageUi/InlinePreview.lean), [Placement.lean](../../../../src/VersoBlueprintVir/PageUi/Placement.lean), and [RelationPanel.lean](../../../../src/VersoBlueprintVir/PageUi/RelationPanel.lean), plus `isDismissEscape` in [Surface.lean](../../../../src/VersoBlueprintVir/PageUi/Surface.lean).

## Current Workaround

`Surface.isDismissEscape` manually checks `KeyboardEvent` flags and inspects
`verso-cast` DOM attributes to defer Escape handling across four separate
`document` listeners. Delete all of these once the public VIR dismiss layer is
available.
