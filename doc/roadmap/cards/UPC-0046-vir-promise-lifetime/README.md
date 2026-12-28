# UPC-0046 VIR Promise Lifetime

Status: resolved
Kind: upstream-api
Priority: medium
Origin: upstream-lean-vir
Last reviewed: 2026-12-28
Owner: none
Issue: none linked
PR: [lean-vir#407](https://github.com/leanprover/lean-vir/pull/407)
Upstream timing: available in the pinned VIR release
Removal target: the native callback construction in `HostBridge.onSettled` in `src/VersoBlueprintVir/PageUi/Dom.lean`
Related cards: UPC-0047

## Summary

VIR's `DomM.onSettled` accepts an optional browser `AbortSignal`. A page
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

## Resolution

[The page bridge](../../../../src/VersoBlueprintVir/PageUi/Dom.lean) passes
the mount signal to `DomM.onSettled`. VIR guards both native callbacks before
entry into Lean. [Page disposal](../../../../src/VersoBlueprintVir/PageUi.lean)
aborts that signal before tearing down surfaces.

## Reproduction Status

The page client test intercepts the actual native promise chain. It settles
both fulfilled and rejected requests on a live controller, a disposed
controller and a retired page.

## Scope Boundary

The signal controls callback entry. Fetch cancellation, request sharing,
cache policy and selection freshness belong to the caller. A late response
can be stale even when its program and mount are both alive.

## Expected Behavior

- With no signal, preserve existing settlement behavior.
- With an already aborted signal, or one aborted before the callback runs,
  neither arm may enter Lean. The returned promise fulfills with undefined.
- With a live signal, call just the selected arm. An exception thrown by the
  success callback rejects the returned chain without running the failure
  handler. Preserve the exact thrown value, including null and undefined.

## Evidence

Run `test_page_promise_guard_preserves_live_errors_and_drops_late_callbacks`
in [the browser client tests](../../../../tests/browser/test_vir_client.py).
Upstream, check both arms with an already aborted signal, abort between
settlement and the microtask, and dispose the program before settlement.
