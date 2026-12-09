# UPC-0038 HTML Fragment ID-Scoping Helper in `Verso.Output.Html`

Status: open
Kind: upstream-api
Priority: low
Origin: upstream-verso
Last reviewed: 2026-12-08
Owner: none
Issue: none linked
PR: none linked
Upstream timing: next supported-toolchain bump
Removal target: `VersoBlueprint.Html.scopeIds` in `src/VersoBlueprint/Html.lean`
Related cards: UPC-0034

## Summary

Provide a standard fragment ID-scoping combinator on `Verso.Output.Html` that prefixes element `id` attributes within a rendered fragment and rewrites internal fragment references (`href="#..."`) and IDREF/IDREFS attributes (`aria-labelledby`, `aria-describedby`, `aria-controls`, `for`, `headers`) when the same content is rendered more than once on one HTML page, while leaving external links to canonical targets outside the fragment untouched.

## Impact

When Blueprint grafts a node or re-renders an extension block (such as Rosetta `lsp-panel` / `lsp-reference` snippets) onto a page that already contains the canonical occurrence, duplicate HTML `id` attributes produce invalid HTML and break ARIA/label associations. Without a Verso-level helper, Blueprint maintains its own AST-rewriting pass (`VersoBlueprint.Html.scopeIds`) over `Verso.Output.Html`.

## Roadmap Decision

Track upstream in `verso` as a low-priority utility alongside `UPC-0034`. Keep `VersoBlueprint.Html.scopeIds` in `src/VersoBlueprint/Html.lean` until Verso ships an equivalent fragment-scoping helper.

## Reproduction Status

Confirmed directly in `src/VersoBlueprint/Html.lean` (`scopeIds`), `src/VersoBlueprint/Graft.lean`, `tests/VersoBlueprintTests/BlueprintGraft.lean`, and the `GraftHtmlAudit` check in `tests/lsp/check_vbp_replay.py`.

## Preliminary Analysis

- Collecting all `id` attributes inside a rendered `Verso.Output.Html` subtree and rewriting `id`, `for`, `aria-labelledby`, `aria-describedby`, `aria-controls`, `headers`, and same-fragment `href="#<id>"` references is a pure ~60-line tree transformation with no Blueprint-specific dependencies.
- Preserving `href="#<external>"` for IDs not defined inside the scoped subtree ensures grafted `{lspRef}` links still jump to the single canonical definition on the page.

## Scope Boundary

- Owns a pure `Verso.Output.Html` fragment ID-scoping utility.
- Does not own `Html.text` `&` escaping or `BEq Html` (`UPC-0034`).

## Expected Behavior

- `Verso.Output.Html` provides a pure `scopeIds (prefix : String) (html : Html) : Html` helper that scopes fragment-local `id` and IDREF/IDREFS attributes and internal `#id` links while preserving links to IDs outside the fragment.

## Evidence

- `src/VersoBlueprint/Html.lean` (`scopeIds`)
- `src/VersoBlueprint/Graft.lean`
- `tests/VersoBlueprintTests/BlueprintGraft.lean`
- `tests/lsp/check_vbp_replay.py` (`GraftHtmlAudit`)

## Current Workaround

- `src/VersoBlueprint/Html.lean` implements `scopeIds` locally and `src/VersoBlueprint/Graft.lean` applies it to grafted HTML fragments.
- Delete `VersoBlueprint.Html.scopeIds` once upstream Verso exports an equivalent helper.
