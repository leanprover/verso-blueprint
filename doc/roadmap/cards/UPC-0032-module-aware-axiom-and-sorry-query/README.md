# UPC-0032 Module-Aware Coverage-Checked Axiom and Sorry Query

Status: open
Kind: upstream-api
Priority: high
Origin: upstream-lean
Last reviewed: 2026-12-23
Owner: none
Issue: none linked
PR: none linked
Upstream timing: next supported-toolchain bump
Removal target: `src/VersoBlueprint/SorryAnalysis.lean`, `SorryInspectionSession` and `analyzeDeclarationIn` in `src/VersoBlueprint/ProvedStatus.lean`, body-access guards in `src/VersoBlueprint/Validation/Lean.lean`, and `ConstantInfo.originalKind` / `exportedAxiomPresentation?` in `src/VersoBlueprint/ExternalDeclRender.lean`
Related cards: none

## Summary

Expose a module-system-aware axiom and `sorry` dependency query in Lean 4 core that (1) distinguishes genuine axioms from body-hidden exported constants imported under `experimental.module` (`.axiomInfo` with hidden body), (2) explicitly reports whether transitive body inspection was complete vs. truncated at a hidden/unavailable body, and (3) exposes original declaration kind cleanly without requiring every downstream consumer to pair `.axiomInfo` checks with `Lean.getOriginalConstKind?`.

## Impact

Under Lean's module system (`experimental.module`), body-hidden theorems, definitions, and opaques appear as `.axiomInfo`, and `Lean.collectAxioms` does not report whether transitive bodies were actually inspectable. To avoid falsely marking hidden-body theorems as proved or misclassifying them as axioms, Blueprint maintains ~440 LOC of custom BFS sorry-closure analysis (`SorryAnalysis.lean` + soundness proofs), `ProvedStatus.lean`'s `SorryInspectionSession` (which uses `unsafe ptrEq` on `Environment` for caching because `Environment` carries no identity token), body-access checks in `Validation/Lean.lean`, and `.axiomInfo` original-kind recovery in `ExternalDeclRender.lean`.

## Roadmap Decision

Track upstream in Lean 4. Keep Blueprint's certified sorry-closure analyzer and `.axiomInfo` recovery until Lean core provides a coverage-checked, module-aware axiom/sorry query.

## Reproduction Status

Confirmed directly across:
- `src/VersoBlueprint/SorryAnalysis.lean` (L1–215): `ConstantInfo.blueprintBodyAccess`, `certifiedNoSorry`, `inspectDeclaration`, `inspectSorryDependencies`.
- `src/VersoBlueprint/ProvedStatus.lean` (L269–424): `analyzeDeclarationIn`, `inspectBatch`, `SorryInspectionSession` (`unsafe ptrEq` on `Environment`).
- `src/VersoBlueprint/Validation/Lean.lean` (L122–163): `declarationClassification`, `prepareDeclarations`.
- `src/VersoBlueprint/ExternalDeclRender.lean` (L21–45, L440–446): `ConstantInfo.originalKind`, `exportedAxiomPresentation?`.

## Preliminary Analysis

- **Upstream Lean 4 `master` update (Dec 2026 — PRs `#15556` and `#17137`):**
  Lean core deliberately **removed `exportedAxiomsExt` from `.olean` files**
  (`#15556`) so proof axiom changes do not invalidate downstream `.olean`
  builds, and made `Lean.collectAxioms` error by default on unloaded imported
  bodies (`#17137`, returning `CollectedAxioms { axioms, unresolved }`). For
  display-only editor queries (`onUnresolved := .interactive`), Lean invokes
  `lake collect-axioms` as an external process that loads `.olean.private`
  (`importModules ... (level := .private) (loadExts := false)`).
  - This confirms Blueprint's out-of-`Main.lean` `.private`-level capture
    architecture (`vbp build` capturing outside `module` elaboration) aligns
    with upstream Lean's module-system model.
  - Once Blueprint bumps to a toolchain containing `#15556`/`#17137`,
    `Lean.collectAxiomsCore` directly provides `{ axioms, unresolved }`
    coverage reporting (removing most of `SorryAnalysis.lean`'s custom
    body-access/coverage machinery), though Blueprint still needs
    `.olean.private` + `.olean.server` at capture time for semantic
    fingerprinting, `autoDeps`, `declarationRangesExt`, and docstrings.
- Blueprint's verification contract requires distinguishing: (a) completely inspected declarations with zero `sorryAx` and only standard axioms, (b) declarations with a direct or transitive `sorryAx`, (c) genuine non-standard axioms, and (d) declarations whose transitive closure crosses a body-hidden module boundary (unverified/incomplete coverage).
- `Lean.collectAxioms` returns only an `Array Name` of axioms with no coverage status, and callers inspecting `ConstantInfo` directly see `.axiomInfo` for body-hidden theorems/defs/opaques unless they explicitly consult `Lean.getOriginalConstKind?`.
- Caching transitive inspection across many declarations in a single `Environment` also currently relies on `unsafe ptrEq` on `Environment` (`ProvedStatus.lean`, `Validation/Semantic.lean:161`) because `Environment` exposes no cheap identity/generation key.

## Scope Boundary

- Owns a module-aware, coverage-checked axiom/sorry dependency query (and clean original-kind access) in Lean 4 core.
- Does not own Blueprint's status badges, graph coloring, or proof-vs-statement node semantics.

## Expected Behavior

- Lean core provides an API returning transitive axioms/`sorryAx` together with explicit coverage status (complete vs. hidden/unavailable body dependencies) and distinguishing genuine axioms from body-hidden exported constants.
- Optionally, `Environment` exposes a lightweight identity/generation token so downstream memoized analyzers do not rely on `unsafe ptrEq`.

## Evidence

- `src/VersoBlueprint/SorryAnalysis.lean` (L1–215)
- `src/VersoBlueprint/ProvedStatus.lean` (L269–424)
- `src/VersoBlueprint/Validation/Lean.lean` (L122–163)
- `src/VersoBlueprint/ExternalDeclRender.lean` (L21–45, L440–446)

## Current Workaround

- Blueprint implements its own certified transitive BFS (`SorryAnalysis.lean`), caches results per `Environment` via `unsafe ptrEq` (`ProvedStatus.lean`), checks `blueprintBodyAccess` during validation (`Validation/Lean.lean`), and recovers declaration keywords from `getOriginalConstKind?` (`ExternalDeclRender.lean`).
- Delete the local transitive sorry-closure BFS and `unsafe ptrEq` environment pinning once Lean core exposes a coverage-checked module-aware query.
