# UPC-0033 Structural Proof-Body Spans in Highlighted Lean Code

Status: open
Kind: upstream-api
Priority: medium
Origin: upstream-verso
Last reviewed: 2026-12-06
Owner: none
Issue: none linked
PR: none linked
Upstream timing: next supported-toolchain bump
Removal target: `installProofHider` DOM token scanner in `src/VersoBlueprint/PageBehavior.lean` (L22–186)
Related cards: UPC-0009

## Summary

Emit structural syntax markers (or dedicated wrapper spans) in `SubVerso.Highlighting.Highlighted` / Verso's Lean HTML renderer distinguishing declaration headers/statements from tactic or term proof bodies (`by ...` / `:= ...`), so downstream consumers can fold or toggle proofs without client-side heuristic DOM token scanning.

## Impact

Blueprint currently ships ~165 LOC of fragile client-side JavaScript (`installProofHider` in `src/VersoBlueprint/PageBehavior.lean`) that walks `.token` and `.keyword.token` spans inside `code.hl.lean.block`, computes absolute text offsets with `document.createRange()` (O(N²) DOM range serialization per code block), hardcodes 30 Lean command-start keywords, tracks line indentation, hunts for `by`, and surgically extracts live DOM ranges via `Range.extractContents()`. It misses term-mode proofs (`:= ...`), `where` clauses, and `@[attr]`-prefixed declarations, can misfire on `by` inside a theorem's type, and can split Verso hover/tactic spans across range cuts.

## Roadmap Decision

Track upstream in `verso` / `subverso`. Keep the local proof-folding script (or replace its client side during VIR-4) until `Highlighted` emits structural declaration-header vs. proof-body spans.

## Reproduction Status

Confirmed directly in `src/VersoBlueprint/PageBehavior.lean` (L22–186) and exercised by Blueprint's rendered literate/external code blocks with `foldProofBlock`.

## Preliminary Analysis

- `SubVerso.Highlighting.Highlighted` emits flat token spans and tactic-info wrappers, discarding the syntactic boundary between a theorem/lemma's signature and its proof term or `by` tactic block.
- Because the elaborator and SubVerso already have the parsed command `Syntax` and `InfoTree` when constructing `Highlighted`, marking proof-body spans during highlighting is exact and O(N), whereas reconstructing them from flat HTML tokens in the browser is heuristic and O(N²).

## Scope Boundary

- Owns structural proof-body span emission in `SubVerso.Highlighting.Highlighted` / Verso's Lean code HTML renderer.
- Does not own Blueprint's collapse/expand UI controls or CSS styling.

## Expected Behavior

- Highlighted Lean declarations emitted by SubVerso/Verso mark proof bodies (`by ...` and theorem `:= ...` proof terms) with a clean structural wrapper or class/data attribute so consumers can collapse or toggle proofs directly without DOM range surgery.

## Evidence

- `src/VersoBlueprint/PageBehavior.lean` (L22–186)

## Current Workaround

- `src/VersoBlueprint/PageBehavior.lean` embeds a 165-line JS DOM scanner (`installProofHider`) that finds `by` tokens heuristically and moves DOM nodes with `Range.extractContents()`.
- Delete `installProofHider` and replace it with a minimal toggle on the upstream proof-body span once SubVerso/Verso emits structural proof-body markers.
