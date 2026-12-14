# UPC-0014 Portable Hover Fragment Transfer

Status: resolved
Kind: upstream-api
Priority: medium
Origin: upstream-verso
Last reviewed: 2026-12-14
Owner: none
Issue: none linked
PR: [#587](https://github.com/leanprover/verso-blueprint/pull/587)
Upstream timing: none
Removal target: `ExternalDeclRenderedHtml` marker/rewrite machinery and `renderedHtmlWithHoverTable` (retired)
Related cards: UPC-0017

## Summary

Blueprint used to capture declaration HTML before a destination hover table
existed. The original proposal was a portable Verso fragment carrying local
hover IDs and payloads that a destination could register and rewrite.

## Impact

Page output, cached fragments and standalone previews each had to transfer
hover data while keeping references to the correct declaration tokens.

## Roadmap Decision

Resolved in Blueprint by deferring HTML rendering until the destination is
known. The proposed upstream fragment API is no longer needed for this use case.

## Reproduction Status

External declaration and slide rendering tests cover page, cache and isolated
hover rendering. The regression tests check that retired markers stay absent.

## Preliminary Analysis

A structured declaration can be reused across destinations. Each renderer
allocates its own hover IDs, avoiding a second pass over serialized HTML.

## Scope Boundary

This card concerns hover payload transfer. [UPC-0017](../UPC-0017-layout-independent-signature-highlighting-cache/README.md)
covers signature highlighting reuse. The separate cache-backed graft badge
replacement is tracked in the [Blueprint roadmap](../../../ROADMAP.md#declaration-previews-after-587).

## Expected Behavior

Each destination registers highlighted tokens in its own hover table or
renders self-contained hover content.

## Evidence

- `src/VersoBlueprint/DeclSnippet.lean` handles capture and native HTML output.
- `src/VersoBlueprintVir/DeclSnippet.lean` renders interactive declarations.
- `tests/VersoBlueprintTests/ExternalDeclRender.lean` covers the retired markers.

## Current Workaround

Retired: Blueprint now captures canonical structured `ManualDeclPayload`
(`DenseSubVersoExport` + Verso Manual docstring blocks) once per declaration,
renders static page and cache HTML directly into the destination
`Verso.Code.Hover.State` (`Informal.DeclSnippet.renderDeclSnippetHtmlWithHovers`),
and renders browser popups directly via `VersoCast` React from
`-verso-data/snippets/`. `ExternalDeclRenderedHtml`,
`data-bp-external-hover-local`, `data-bp-external-hover-inline-local`,
`rewriteHovers`, and `renderedHtmlWithHoverTable` have been deleted.
