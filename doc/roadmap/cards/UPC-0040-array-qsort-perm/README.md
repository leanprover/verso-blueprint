# UPC-0040 Array quicksort preserves permutations

Status: open
Kind: upstream-api
Priority: medium
Origin: upstream-lean
Last reviewed: 2026-12-09
Owner: none
Issue: none linked
PR: none linked
Upstream timing: next supported-toolchain bump
Removal target: `src/VersoBlueprint/Util/QSortLaws.lean` and its `import all Init.Data.Array.QSort.Basic`
Related cards: none

## Summary

Expose `Array.qsort_perm` from Lean core's public `Init.Data.Array.QSort` import. The theorem relates the entire result to the original input array, for any Boolean comparator and explicit range endpoints.

## Impact

`Informal.Realizations.canonical` sorts through `Array.qsort` and deduplicates adjacent elements. The verification lane's `Informal.Realizations.mem_canonical` proves exact membership preservation for that production function. It currently needs a downstream quicksort proof that imports the implementation internals and unfolds the actual sorting and partitioning code. A public Lean theorem supplies the contract and lets Blueprint drop that proof and its exposure to private implementation details.

## Roadmap Decision

Track the theorem in Lean core's `Init.Data.Array.QSort` API. Keep the local proof on toolchains that lack it. When a supported pin exposes it, use the public import, remove `QSortLaws` from the audit’s `auditModules` inventory, and retire the local proof module on that release line. The audited canonicalization laws then check their dependency on `Array.qsort_perm` transitively. Update the roadmap card before retiring the workaround.

## Reproduction Status

The installed Lean `v4.37.0-rc1` source matching both Blueprint references, and the root's `v4.35.0` Array library, lack a `qsort_perm` theorem. In `v4.37.0-rc1`, `Init/Data/Array/QSort.lean` only re-exports `QSort.Basic`. The latter defines `Array.qpartition`, its local partition loop, and `Array.qsort` with a local recursive sort. `Init/Data/Array/Sort/Lemmas.lean` already exposes `Array.mergeSort_perm` for a different algorithm. The downstream proof is ported from the audited verification checkpoint `2cb4148e` onto `91ea923c`. This card targets the pinned toolchain; it does not claim a survey of later upstream revisions.

## Preliminary Analysis

The existing proof lifts `Vector.swap_perm` through functional induction on `Array.qpartition.loop`, composes the initial pivot swaps with the partition result, then composes the recursive results via `Vector.Perm.trans` in `Array.qsort.sort`. The empty-array case is reflexive. The nonempty case reduces to vector sorting and uses `Vector.Perm.toArray`. `QSort/Basic.lean:79–84` clamps range endpoints before sorting. The wrapper proof does not need separate caller bounds or any assumption on `lt`, including for empty arrays and inverted or out-of-range endpoints.

Upstream can follow the existing split between `Sort.Basic` and `Sort.Lemmas`: add a `QSort.Lemmas` module with a public permutation-theory import and private proof-only access to `QSort.Basic`'s local helpers, then re-export the theorem from `Init.Data.Array.QSort`. `Init.Data.Vector.Perm` provides swap and transitivity, and its import chain includes `Init.Data.Array.Perm`. Keep `QSort.Basic`'s dependency surface small. `Sort/Lemmas.lean` gives an Init-layer precedent for `fun_induction` and `import all` of sorting implementations. Check the new module’s prelude imports and bootstrap order. The upstream proof must use Init-layer dependencies. This polish pass has already removed the unnecessary downstream `Lean` import and checked the file on the pinned toolchain.

## Scope Boundary

The card owns the public whole-array permutation contract and the local workaround removal. Sortedness, stability, partition ordering, qsort performance, use of alternative sort implementations, and Blueprint's adjacent-dedup proof are outside its scope.

## Expected Behavior

A caller with the ordinary `import Init.Data.Array.QSort` can use a theorem with the following shape. Binder style can follow upstream conventions.

```lean
theorem Array.qsort_perm (xs : Array α) (lt : α → α → Bool) (lo hi : Nat) :
    Array.Perm (xs.qsort lt lo hi) xs
```

Validate the public import on the upstream toolchain, including a downstream-style use of `.mem_iff` on the theorem with arbitrary `lt`, `lo` and `hi`. Keep implementation helpers outside the public interface. Once the theorem is available on Blueprint's supported pin, rebuild `Realizations/Laws.lean`, run the module-complete axiom audits and record their declaration-kind counts, and verify that no Blueprint source imports `QSortLaws` or uses `import all Init.Data.Array.QSort.Basic`.

## Evidence

- Production Blueprint reference `84c5a3a977c47cacd0689eeb98e19f0104ef47da`, `src/VersoBlueprint/Realizations.lean:337–345` (`canonical`).
- Slice 1 `e38df1d4e399841dc117075b6fd29d20df99e7b8` on production base `75668a78`, `src/VersoBlueprint/Util/QSortLaws.lean:7–54`, `src/VersoBlueprint/Realizations/Laws.lean:47–60`, and `tests/verification/LeafValidationAxiomAudit.lean`.
- Pinned Lean `v4.37.0-rc1` sources `Init/Data/Array/QSort.lean`, `Init/Data/Array/QSort/Basic.lean:37–91`, `Init/Data/Vector/Perm.lean`, and `Init/Data/Array/Sort/Lemmas.lean:162`.

## Current Workaround

`Informal.QSortLaws.qsort_perm` proves the contract locally with `import all Init.Data.Array.QSort.Basic`. `Realizations/Laws.lean` imports it and consumes its `Array.Perm.mem_iff`. Replace that call with `Array.qsort_perm` when the theorem is available and remove the local module. The canonicalization implementation and its independently needed deduplication laws keep their existing ownership.
