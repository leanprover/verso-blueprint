# UPC-0008 Highlighted Docstring Performance

Status: resolved
Kind: performance
Priority: high
Origin: upstream-verso
Last reviewed: 2026-11-29
Owner: none
Issue: none linked
PR: https://github.com/leanprover/verso/pull/1103
Upstream timing: landed in Verso v4.36.0
Removal target: the required docstring rewrite in `patchHighlightedStartupJs` (removed on v4.36.0)
Related cards: UPC-0009

## Summary

Verso's highlighted-code startup should read hidden docstring markdown source
with `textContent` instead of layout-sensitive `innerText`.

## Impact

Blueprint generated pages exercise hidden hover payloads heavily. Reading
docstring source with `innerText` can trigger expensive layout work and can
return empty text for hidden payloads.

## Roadmap Decision

Track as an upstream Verso performance fix. Keep the local JavaScript rewrite
until the upstream highlighted-code asset uses the cheaper source read.

## Reproduction Status

Observed on the Noperthedron reference blueprint.

## Preliminary Analysis

The affected nodes contain raw markdown source and often live under hidden
`.hover-info` containers. `textContent || ""` is enough for the source read and
does not require layout-sensitive text extraction.

## Scope Boundary

This card owns only the `innerText` to `textContent` performance substitution.
The optional missing-tactic-state guards in the same local patch function are
tracked independently by UPC-0009 because either upstream change can land and
be removed on its own.

## Expected Behavior

Verso highlighted-code startup reads `code.docstring, pre.docstring` source via
`textContent || ""` before `marked.parse`.

## Evidence

- Observed Blueprint impact: the Noperthedron `The-Local-Theorem` reference page
  dropped from roughly 14 seconds of highlighted-code startup work to under 0.5
  seconds after the local rewrite.
- Upstream code points at Verso commit
  `7ae82ac2ae54ae5dcc9948a701669e9b596e5cae`:
  - `src/verso/Verso/Code/Highlighted.lean#L1377-L1384`
  - `src/verso/Verso/Code/Highlighted.lean#L1460-L1467`

## Resolution

Resolved upstream in [Verso #1103](https://github.com/leanprover/verso/pull/1103)
(shipped in Verso `v4.36.0`), which renders Markdown hover docstrings at build
time and removes the runtime `code.docstring, pre.docstring` `innerText` loop.
The local `d.innerText` rewrite in `PreviewManifest.patchHighlightedStartupJs`
was removed on `v4.36.0`; the remaining tactic-state guards remain tracked by
`UPC-0009`.
