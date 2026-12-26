# UPC-0046 VIR Promise Lifetime

Status: open
Kind: upstream-api
Priority: medium
Origin: upstream-lean-vir
Last reviewed: 2026-12-26
Owner: none
Issue: none linked
PR: https://github.com/leanprover/lean-vir/pull/407
Upstream timing: landed on lean-vir main (`9d230f7f`, compat-26); awaiting next `lean_vir` pin bump in `verso-blueprint`
Removal target: the native callback construction in `HostBridge.onSettled` in `src/VersoBlueprintVir/PageUi/Dom.lean` (and the matching manual guard in `verso-cast`'s `VersoCast/Manual/Preview/Client.lean`)
Related cards: UPC-0047

## Summary

Allow an optional browser `AbortSignal` on VIR's `DomM.onSettled`. A page
can close while a request is pending. Both native callbacks must check the
signal before entering the program that created them.

## Impact

A manifest, fragment or chunk can finish after the page controller has
unmounted. Checking the current surface inside Lean is too late when the
program itself has been disposed. The owner can also retire a single mount
while keeping the program alive for another mount. `verso-cast`
(`VersoCast/Manual/Preview/Client.lean`) currently builds the exact same
`thenVoidWithRejection` + `unlessAborted` guard by hand, making this a
two-consumer contract.

## Roadmap Decision

Upstream support landed in `lean-vir` PR #407 (`9d230f7f`, Lean-only on
compat-26; `#406`, `#408`, `#410`, and `#411` at `10de3ab0` have also landed).
Keep the local guard until `verso-blueprint` bumps its `lean_vir` pin past
`9d230f7f`, then pass the existing mount signal (independently of or together
with the unified `DomScope` refactor in `ROADMAP.md`) directly to
`DomM.onSettled` and delete the local callback wrappers.

## Reproduction Status

The page client test intercepts the actual native promise chain. It settles
both fulfilled and rejected requests on a live controller, a disposed
controller and a retired page.

## Preliminary Analysis

VIR already provides `AbortSignal.unlessAborted` and `DomM.onSettled`.
Compose them where the latter builds the two native callbacks. Preserve
the native two-argument `then` so an exception thrown by the success
callback rejects the returned chain without running the failure handler.

## Scope Boundary

The signal controls callback entry. Fetch cancellation, request sharing,
cache policy and selection freshness belong to the caller. A late response
can be stale even when its program and mount are both alive.

## Expected Behavior

- With no signal, preserve existing settlement behavior.
- With an already aborted signal, or one aborted before the callback runs,
  neither arm may enter Lean. The returned promise fulfills with undefined.
- With a live signal, call just the selected arm. Preserve the exact thrown
  JavaScript value on rejection, including null and undefined.

## Evidence

Run `test_page_promise_guard_preserves_live_errors_and_drops_late_callbacks`
in [the browser client tests](../../../../tests/browser/test_vir_client.py).
Upstream, check both arms with an already aborted signal, abort between
settlement and the microtask, and dispose the program before settlement.

## Current Workaround

[The page bridge](../../../../src/VersoBlueprintVir/PageUi/Dom.lean) applies
`unlessAborted` to both callbacks before passing them to
`thenVoidWithRejection`. [Page disposal](../../../../src/VersoBlueprintVir/PageUi.lean)
aborts that signal before tearing down surfaces.
