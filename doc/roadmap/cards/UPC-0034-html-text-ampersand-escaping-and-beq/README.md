# UPC-0034 Fix `Verso.Output.Html.text` Ampersand Escaping and Derive `BEq Html`

Status: open
Kind: bug
Priority: high
Origin: upstream-verso
Last reviewed: 2026-12-06
Owner: none
Issue: none linked
PR: none linked
Upstream timing: as soon as possible
Removal target: `src/VersoBlueprint/Html.lean` (`escapeText` + `.raw` workaround and `pushIfRenderedMissing` render-to-string dedup)
Related cards: UPC-0016

## Summary

Fix `Verso.Output.Html.text true` (or `Lean.Data.Html` text escaping where Verso delegates/wraps it) so `&` is escaped as `&amp;` alongside `<` and `>`, and provide a structural `BEq` instance on `Verso.Output.Html` so downstream code does not have to serialize `Html` trees to `String` just to deduplicate or compare them.

## Impact

Because `Verso.Output.Html.text true` does not escape `&`, ordinary text containing ampersands (such as `&` in titles, alt text, or prose) can emit malformed HTML or unintended HTML entity references unless callers manually escape `&` and wrap the result in `.raw`. In addition, the lack of `BEq` on `Verso.Output.Html` forces `pushIfRenderedMissing` in `src/VersoBlueprint/Html.lean` to render every `Html` element to a full `String` on every membership check.

## Roadmap Decision

Track upstream in `verso` as a high-priority bug fix. Keep `src/VersoBlueprint/Html.lean` until upstream fixes `&` escaping and exports `BEq` on `Verso.Output.Html`.

## Reproduction Status

Confirmed directly in `src/VersoBlueprint/Html.lean` (L1–40), which implements `escapeText` (escaping `&`, `<`, `>`, `"`, `'`) wrapped in `.raw` and `pushIfRenderedMissing` comparing `Html.render` strings.

## Preliminary Analysis

- `Verso.Output.Html.text` escapes `<` and `>` when `escape := true`, omitting `&`, which breaks round-tripping of literal `&` sequences (e.g. `A & B` or `&lt;` in code/prose).
- `Html` is a finite inductive tree whose structural equality (`deriving BEq`) avoids repeated string rendering during asset/fragment deduplication.
- This fix coordinates cleanly with `UPC-0016` (one-pass HTML escaping), though it is an independent correctness bug that can land immediately.

## Scope Boundary

- Owns fixing `&` escaping in Verso's `Html.text` serializer and deriving `BEq` for `Verso.Output.Html`.
- Does not own optimizing HTML serializer throughput (`UPC-0016`).

## Expected Behavior

- `Verso.Output.Html.text true` escapes `&` → `&amp;`, `<` → `&lt;`, and `>` → `&gt;` cleanly.
- `Verso.Output.Html` provides a structural `BEq` instance.

## Evidence

- `src/VersoBlueprint/Html.lean` (L1–40)

## Current Workaround

- `src/VersoBlueprint/Html.lean` manually escapes text into `.raw` nodes (`escapeText`) and deduplicates `Html` arrays by comparing rendered strings (`pushIfRenderedMissing`).
- Delete `src/VersoBlueprint/Html.lean` (or its escaping and render-dedup helpers) once upstream Verso fixes `Html.text` escaping and derives `BEq`.
