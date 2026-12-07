# UPC-0029 Standalone Declaration and Docstring Rendering APIs

Status: open
Kind: upstream-api
Priority: high
Origin: upstream-verso
Last reviewed: 2026-12-06
Owner: none
Issue: none linked
PR: none linked
Upstream timing: next supported-toolchain bump
Removal target: declaration-layout rendering in `src/VersoBlueprint/ExternalDeclRender.lean`, dummy `elaboratedDocstringGenre` in `src/VersoBlueprint/Docstring.lean`, and mirrored URL sanitizer / `Inline.bpExternalImage` in `src/VersoBlueprint/Docstring/Manual.lean`
Related cards: UPC-0014, UPC-0017

## Summary

Expose standalone `MetaM` rendering and conversion APIs in Verso for Lean declarations and compiled docstrings: (1) rendering a Lean declaration (`DeclType` + `Signature` + docstrings + nested constructors/fields/parents) to portable HTML outside `DocElabM`/`Manual.Block.docstring`, (2) converting `Lean.VersoDocString` and `MD4Lean.Document` to HTML or `Verso.Genre.Manual` blocks while preserving standard `Lean.Doc.Data.*` extensions, (3) making Verso's Markdown URL-scheme sanitizer (`allowedUrl?`, `linkSchemes`, `imageSchemes`) public, and (4) handling non-file image URLs (`data:`, `http:`, `https:`, `//...`, query/fragment paths) safely in `Manual` TeX emission instead of passing raw URIs to `\includegraphics`.

## Impact

Blueprint currently maintains ~580 LOC across three modules duplicating VersoManual's declaration HTML structure, constructing a dummy `Verso.Doc.Genre` just to render `Lean.VersoDocString` to HTML, and mirroring Verso's private Markdown URL sanitizer. That duplicated surface drifts from VersoManual's `.declaration`/`.subdocs`/`.inheritance` markup, silently strips standard `Lean.Doc.Data.*` highlighting/links in external declaration panels, and required a custom `Inline.bpExternalImage` extension to keep LuaLaTeX PDF builds from failing on embedded PNG or remote docstring images.

## Roadmap Decision

Track upstream in `verso`. Keep the Blueprint-local declaration renderer and total Markdown/Verso docstring adapter until Verso exposes standalone declaration and docstring conversion APIs.

## Reproduction Status

Confirmed directly in the repository across:
- `src/VersoBlueprint/ExternalDeclRender.lean` (L286–384, L454–724) reimplementing VersoManual's declaration HTML layout.
- `src/VersoBlueprint/Docstring.lean` (L22–93) defining `elaboratedDocstringGenre : Verso.Doc.Genre` and `GenreHtml elaboratedDocstringGenre Id`.
- `src/VersoBlueprint/Docstring/Manual.lean` (L24–158) mirroring `Verso.Output.Html.Markdown`'s private URL scheme filter and adding `Inline.bpExternalImage` to avoid `\includegraphics{data:...}` / `\includegraphics{//...}` failures in `Verso/Doc/TeX.lean:224`.
- Regression coverage in `tests/VersoBlueprintTests/BlueprintTexMacros.lean` (7-case HTML + LuaLaTeX docstring image controls) and `tests/VersoBlueprintTests/ExternalDeclRender.lean`.

## Preliminary Analysis

- `Verso.Genre.Manual` already exposes `Block.Docstring.DeclType.ofName` and `Signature.forName`, but the HTML rendering of those structures is coupled to `Block.docstring` (`DocElabM` + `TraverseState`).
- `Verso.Output.Html.Markdown` already defines `allowedUrl?`, `linkSchemes`, and `imageSchemes`, but marks them private, forcing downstream Markdown-to-Manual converters to mirror security-sensitive scheme filtering.
- `Verso.Genre.Manual.Markdown.blockFromMarkdown'` is partial (failing whole blocks on images, HTML entities, or tables) and does not apply `allowedUrl?`, whereas `Verso.Output.Html.Markdown` is total and enforces `allowedUrl?`.
- `Verso.Doc.TeX.Inline.toTeX` lowers every `.image _alt dest` directly to `\includegraphics{repr dest}`, which fails under LuaLaTeX for `data:`, `http:`, `https:`, scheme-relative `//...`, and query/fragment URLs.

## Scope Boundary

- Owns standalone declaration-docstring HTML rendering, `Lean.VersoDocString` / `MD4Lean` → `Html`/`Manual` conversion, public Markdown URL sanitization, and TeX-safe image handling for non-file URLs.
- Does not own portable hover-table attachment (`UPC-0014`) or layout-independent signature highlighting cache (`UPC-0017`).

## Expected Behavior

- Verso provides a reusable `MetaM` declaration renderer returning portable HTML (combinable with `UPC-0014` hover payloads) and a reusable `Lean.VersoDocString → Html` / `Manual` converter that preserves `Lean.Doc.Data.*` extensions.
- `Verso.Output.Html.Markdown.allowedUrl?`, `linkSchemes`, and `imageSchemes` are public, and `Verso.Genre.Manual.Markdown` shares the same total/safe policy.
- `Manual` TeX emission preserves `\includegraphics` for plain local asset paths and emits readable escaped alt-text (or local asset handling) for non-file URLs.

## Evidence

- `src/VersoBlueprint/ExternalDeclRender.lean` (L286–384, L454–724)
- `src/VersoBlueprint/Docstring.lean` (L22–93)
- `src/VersoBlueprint/Docstring/Manual.lean` (L24–158)
- `tests/VersoBlueprintTests/BlueprintTexMacros.lean` (L419–455)

## Current Workaround

- `ExternalDeclRender.lean` rebuilds VersoManual's declaration HTML wrappers, constructor/field/parent sections, and docstring containers by hand.
- `Docstring.lean` constructs a dummy `elaboratedDocstringGenre` to render `Lean.VersoDocString` to HTML and post-rewrites `<code class="math ...">`.
- `Docstring/Manual.lean` mirrors `urlScheme?`/`linkSchemes`/`imageSchemes`, lowers Markdown blocks/inlines totally, and routes non-file image URLs through `Inline.bpExternalImage`.
- Delete those local renderers, the dummy genre, the mirrored URL sanitizer, and `Inline.bpExternalImage` once upstream Verso provides standalone declaration and docstring conversion APIs.
