# UPC-0036 Deterministic Snippet-Local Binder IDs in Highlighted Signatures

Status: open
Kind: upstream-api
Priority: high
Origin: upstream-verso
Last reviewed: 2026-12-09
Owner: none
Issue: none linked
PR: none linked
Upstream timing: next supported-toolchain bump
Removal target: `withDeterministicDeclNameGen` in `src/VersoBlueprint/ExternalDeclRender.lean`
Related cards: UPC-0014, UPC-0017, UPC-0029

## Summary

`SubVerso.Highlighting` and `Verso.Genre.Manual.Signature.forName` should assign
deterministic, snippet-scoped binder identifiers to bound-variable tokens
(`Token.Kind.var` / `data-binding`) rather than exposing raw `FVarId` names
allocated from Lean's ambient `Core.State.ngen` counter, while keeping binders
from unrelated declarations on the same page distinct on hover.

## Impact

Because serialized `Token.Kind.var` values retain raw `FVarId`s allocated from
Lean's ambient `Core.State.ngen` counter and `Token.Kind.binding` derives
`"var-" ++ toString v` directly for HTML `data-binding` attributes:

- Two chapters referencing the same Lean declaration produce different
  `Highlighted` payloads and different `data-binding` HTML attributes depending
  on ambient elaboration history (`Core.State.ngen.namePrefix` and `idx`), breaking
  cross-chapter deduplication and structural equality unless callers mutate and
  restore `Core.State.ngen` around every declaration render.
- In `UPC-0017` (layout-independent `SigCache` reuse between wide and narrow
  signature layouts, measured as a 3x speedup on the second layout in Carleson),
  sharing `SigCache` caused cache hits to consume fewer `Core.State.ngen` fresh
  names and shift serialized `FVarId` values (for example `_uniq.3599` to
  `_uniq.3597`). Removing ambient `Core.State.ngen` dependence removes the
  observed token-identity blocker for `UPC-0017`.
- Unrelated edits earlier in a Lean module shift downstream `data-binding`
  attributes across rendered HTML and cached snapshots.

## Roadmap Decision

Track upstream in `subverso` / `verso`. Keep `withDeterministicDeclNameGen` in
`src/VersoBlueprint/ExternalDeclRender.lean` until upstream assigns
deterministic snippet-scoped binder IDs independent of `Core.State.ngen`, at
which point the local `Core.State.ngen` reset workaround can be removed and the
observed token-identity blocker for `UPC-0017` is lifted.

## Reproduction Status

Reproduced directly in `verso-blueprint`:

- `canonicalOptionAndScopeInvarianceTest` in
  `tests/VersoBlueprintTests/ExternalDeclRender.lean` renders `List.map` twice
  within one module while varying pretty-printer options, namespace, and open
  declarations, exercising `withCanonicalDeclRenderContext` (which includes
  `withDeterministicDeclNameGen` in `src/VersoBlueprint/ExternalDeclRender.lean`
  so fresh-name generation is isolated from ambient `Core.State.ngen`).
- In `UPC-0017` (Carleson reference workload), sharing `SubVerso.Highlighting.SigCache`
  across wide and narrow layouts caused identical signature text to emit shifted
  local binder IDs (`_uniq.3599` vs `_uniq.3597`).

## Preliminary Analysis

The raw `FVarId` flows from Lean delaboration into serialized `Highlighted` and
HTML through four steps:

1. Blueprint calls `Verso.Genre.Manual.Signature.forName`
   (`VersoManual/Docstring.lean`), which invokes `Block.Docstring.ppSignature`
   (`VersoManual/Docstring/PrettyPrint.lean`) and Lean's `delabConstWithSignature`,
   allocating fresh `FVarId`s from Lean's ambient `Core.State.ngen` while
   delaborating and tagging both wide and narrow layouts.
2. `SubVerso/Highlighting/Code.lean` (`findKind` on `Expr.fvar id`) stores the
   raw `FVarId` directly inside serialized `Token.Kind.var id tyStr ...`.
3. `SubVerso/Highlighting/Highlighted.lean` (`Token.Kind.binding`) derives the
   HTML binding string `"var-" ++ toString v` from that `FVarId`, and
   `Verso/Code/Highlighted.lean` (`Token.Kind.data`) serializes it verbatim into
   `<span ... data-binding=...>`.
4. In the browser, Verso's `static-web/highlighted-code.js` gathers matching
   tokens across every `.hl.lean` element sharing the same `data-lean-context`
   (Blueprint's external declaration signature panels omit `data-lean-context`).

Because `highlighted-code.js` matches `data-binding` across sibling `.hl.lean`
elements with no `data-lean-context`, bare snippet-local integers (`0, 1, 2, ...`)
would collide across unrelated declarations on the same page. Canonicalization
therefore needs either declaration-scoped deterministic binder IDs (e.g., keyed
by canonical declaration name plus traversal-order index) or explicit per-snippet
browser context scoping (`data-lean-context`) alongside traversal-order local IDs,
while keeping matching binders consistent across a declaration's own wide and
narrow layouts.

## Scope Boundary

- Owns deterministic, snippet-scoped binder ID assignment (`Token.Kind.var` and
  `Token.Kind.binding` / `data-binding`) in `SubVerso.Highlighting` and
  `Verso.Genre.Manual.Signature`, including non-collision across unrelated
  declarations rendered on one page.
- Does not own sharing layout-independent `SigCache` entries between wide and
  narrow signature layouts (`UPC-0017`, for which this card removes the observed
  token-identity blocker), portable hover fragment transfer (`UPC-0014`), or
  standalone declaration/docstring rendering entry points (`UPC-0029`).

## Expected Behavior

- Highlighting a declaration signature assigns canonical binder IDs determined
  solely by the declaration's binding structure, independent of ambient
  `Core.State.ngen` prefix or counter state and independent of `SigCache` hit
  counts.
- Distinct occurrences of the same binder share the same `data-binding` ID, and
  wide and narrow layouts of the same declaration match consistently.
- Two unrelated declarations rendered on the same page keep distinct binder
  hover scopes: hovering a binder in declaration A highlights matching
  occurrences across declaration A's own wide and narrow layouts only, never
  unrelated binders in declaration B.
- Upstream acceptance tests verify (a) rendering the same declaration under two
  distinct `Core.State.ngen` seeds/prefixes (or independent modules) produces
  identical `Highlighted` values and HTML without mutating `Core.State.ngen`,
  and (b) two declarations on one page do not cross-highlight binders on hover.

## Evidence

- PR `#548` (`dc4317ca`): introduced `withDeterministicDeclNameGen` in
  `src/VersoBlueprint/ExternalDeclRender.lean` (RAII save/reset/restore of
  `Core.State.ngen`) and `canonicalOptionAndScopeInvarianceTest` in
  `tests/VersoBlueprintTests/ExternalDeclRender.lean`.
- `UPC-0017` (`doc/roadmap/cards/UPC-0017-layout-independent-signature-highlighting-cache/README.md`):
  documented `_uniq.3599` -> `_uniq.3597` binder ID drift under `SigCache` reuse
  as the observed token-identity blocker (alongside open cache-content and
  browser-validation decisions).
- Upstream code locations observed on `v4.37.0-rc1`:
  - `VersoManual/Docstring.lean` (`Signature.forName`)
  - `VersoManual/Docstring/PrettyPrint.lean` (`ppSignature` -> `delabConstWithSignature`)
  - `SubVerso/Highlighting/Code.lean` (`Expr.fvar` -> `Token.Kind.var`)
  - `SubVerso/Highlighting/Highlighted.lean` (`Token.Kind.binding`)
  - `Verso/Code/Highlighted.lean` (`Token.Kind.data` -> `data-binding`)
  - `Verso/static-web/highlighted-code.js` (`data-lean-context` token matching)

## Current Workaround

`withCanonicalDeclRenderContext` in `src/VersoBlueprint/ExternalDeclRender.lean`
calls `withDeterministicDeclNameGen`, which temporarily replaces
`Core.State.ngen` with `{ namePrefix := Name.str `_bp_render decl.eraseMacroScopes.toString, idx := 1 }`
and restores the caller's generator in a `finally` block. Once upstream assigns
deterministic snippet-scoped binder IDs without cross-declaration hover
collisions, delete `withDeterministicDeclNameGen` and add/retain a two-seed
determinism regression test to guard the contract.
