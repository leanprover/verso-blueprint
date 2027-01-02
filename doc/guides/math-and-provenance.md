# Math, External Markup, Source Provenance, and Citations

Back to [Blueprint Manual](../MANUAL.md) · [Documentation Index](../README.md).

## Math, TeX, and external markup

Blueprint supports ordinary Verso math syntax inside the informal text.

Examples:

```md
Inline math: $`n + 0 = n`

Display math:
$$`\sum_{i=0}^{n} i = \frac{n(n+1)}{2}`
```

Projects can also define reusable TeX macros:

```lean
tex_prelude r#"\newcommand{\NatAdd}{\mathbin{+}}"#
```

After that, Blueprint math can use the macro in rendered pages:

```md
We write $`a \NatAdd b` for addition on natural numbers.
```

Authored Blueprint math and math converted from compiled docstrings share the
project's `tex_prelude` chunks in import order. `tex_prelude` is for math macro
definitions shared between HTML (KaTeX/MathJax) and TeX; custom TeX package
loads and options belong in the document's TeX preamble before the Blueprint
prelude, where Blueprint checks runtime availability of `amsmath`, `amssymb`,
and `mathtools` using LaTeX2e's `\IfPackageLoadedTF` (TeX Live 2022 or
later) before emitting the chunks verbatim. With the shared import order, a
later `\def` can redefine a macro used by an earlier chapter.

Blueprint also supports best-effort KaTeX linting during elaboration. KaTeX is
the renderer used by the generated HTML, so this helps catch math problems
before the final site render.

Blueprint nodes can also store raw external markup through `tex` and `md`
code blocks:

````md
:::theorem "addition_right_identity"
For every natural number $`n`, $`n + 0 = n`.
:::

```tex "addition_right_identity"
\begin{theorem}\label{thm:addition-right-identity}
For every natural number $n$, adding zero on the right leaves it unchanged.
\end{theorem}
```

```md "addition_right_identity" (slot := proof)
Imported Markdown proof sketch.
```
````

External markup attachments are intended for faithful import and comparison
workflows. They are stored on the associated Blueprint node, exported in the
Blueprint manifest, and do not replace an authored Verso body. Rendered node
headers show a small `MD` and/or `TeX` badge when external markup is attached;
the badge is only an attachment signal and does not display the raw source.

To keep an external markup witness without attaching it to a Blueprint node,
omit the label:

````md
```tex
\begin{theorem}
Unlabeled TeX witness kept in the source file while porting.
\end{theorem}
```
````

To start a port before writing the Verso statement, use a labeled standalone
witness block:

````md
```tex "raw_addition_right_identity"
\begin{theorem}\label{thm:addition-right-identity}
For every natural number $n$, adding zero on the right leaves it unchanged.
\end{theorem}
```
````

A bodyless Markdown-backed node can still keep Lean links by pairing a bodyless
Blueprint directive with a labeled Markdown witness. The directive contributes
the semantic Blueprint node and `(lean := ...)` declarations; the Markdown block
contributes the source-backed preview body:

````md
:::theorem "raw_addition_right_identity" (lean := "Nat.add_zero")
:::

```md "raw_addition_right_identity" (slot := statement)
# Addition right identity

For every natural number `n`, adding zero on the right leaves it unchanged.
```
````

The generated manifest entry is `targetKind: "externalMarkup"` with key
`externalMarkup:raw_addition_right_identity`. Its external-markup data records
the Markdown source, and its Lean preview keys and `codeData` still refer to
`Nat.add_zero`. Because the directive has no authored Verso body, rendered pages
and the HTML cache use a source-backed Markdown fragment for the visible body;
pass `"--external-markup-render", "source"` in your `<Lib>/Site.lean` call to
`Informal.buildSite` to force escaped source, or
`"--external-markup-render", "none"` to disable that fragment (`lake exe vbp build`
does not forward `--external-markup-render`).

If a label needs more than one external span, give each block a separate slot.
Common slots are `statement` and `proof`; importer-specific slots are also
allowed when they are stable and documented by the project.

````md
```tex "raw_addition_right_identity" (slot := statement)
\begin{theorem}\label{thm:addition-right-identity}
For every natural number $n$, adding zero on the right leaves it unchanged.
\end{theorem}
```

```tex "raw_addition_right_identity" (slot := "proof")
\begin{proof}
Raw proof witness kept near the imported source.
\end{proof}
```
````

External markup can also carry a project-relative file location. Locations use
LSP-compatible ranges: zero-based `line` and `character`, inclusive `start`,
exclusive `end`, and a non-empty range. The manifest stores the range using
Lean's standard `Lean.Lsp.Range` JSON shape.

````md
```md "raw_addition_right_identity" (slot := statement) (path := "imported/addition.md") (start_line := 12) (start_character := 0) (end_line := 17) (end_character := 0)
Imported Markdown statement.
```
````

Current behavior:

- unlabeled `tex` and `md` blocks are accepted as hidden source witnesses and do not
  create Blueprint nodes
- labeled external-markup block labels are parsed like labeled `lean` blocks
- a labeled block stores raw source on the associated Blueprint node
  under slot `"default"` unless `(slot := ...)` is provided
- a labeled standalone external-markup block is exported to the semantic
  manifest as `targetKind: "externalMarkup"` with key `externalMarkup:<label>`;
  by default the generated HTML cache also gets a source-backed rendered
  fragment for that key
- a bodyless statement directive with external markup uses the same
  source-backed rendering path for the ordinary generated page body
- manifest entries include `authoredLabel` alongside the canonical `label` so
  clients can display and round-trip punctuation-heavy authored labels without
  parsing Lean pretty-name quoting
- source-backed rendered fragments choose Markdown `statement`, Markdown
  `default`, TeX `statement`, then TeX `default` when multiple source slots are
  available; Markdown is rendered by MD4Lean with raw HTML disabled and falls
  back to escaped source if MD4Lean cannot render the fragment, while TeX
  sources are escaped
- if a bodyless directive for the same label carried `(lean := ...)`, the
  external-markup manifest entry keeps the corresponding Lean preview keys and
  `codeData`
- generation emits a non-fatal warning if traversal recorded Lean preview
  metadata for a bodyless/source-backed node but the exported manifest entry no
  longer carries it
- In `<Lib>/Site.lean`, pass `"--external-markup-render", "source"` to
  `Informal.buildSite` to render escaped source text, or use
  `"none"` to omit the source-backed HTML cache body. `vbp build` does
  not forward this flag. If a mode is missing or unknown, the site function
  returns 2. `vbp build` reports that code, exits 1 and preserves the previous
  output.
- if the same label also has a rendered statement or proof, the external markup
  is attached to that block's manifest entry instead of creating a separate
  external-markup entry
- uniqueness is by label, language, and slot, so `tex`/`statement` and
  `md`/`statement` can coexist
- repeating the same label/language/slot key is an error
- locations are all-or-nothing: provide `path`, `start_line`,
  `start_character`, `end_line`, and `end_character`, or omit the location
- the block is not displayed in the rendered output unless `(display := summary)`
  or `(display := source)` is provided, or the file sets
  `set_option verso.blueprint.externalMarkup.display "summary"` or `"source"`
- display and source-backed cache rendering are intentionally a preview path:
  Markdown cache fragments use MD4Lean with escaped-source fallback, while
  richer converters can still replace this path when projects need TeX or
  native Blueprint structure

## Original Source Provenance

Blueprint can record a three-level source provenance chain for audit tooling:
original source document, Verso Blueprint node, and associated Lean material.
This phase stores the source-document catalog and source spans for each
statement/proof facet.
Generated Blueprint node shells show a compact source chip when a node has
source provenance. The chip opens a lightweight source preview whose header
names the document (`Source · Lecture Notes`, or `Sources · 2` for several),
followed by the recorded span details. Fuller source review interfaces such as
PDF page viewers, crop overlays, and side-by-side text review remain interface
work for clients or later Blueprint UI.

Declare source documents with `:::source_document`. The directive body must
contain exactly one Verso metadata block:

````md
:::source_document "paper"
%%%
title := "Representation Theory"
kind := .pdf
pdf := "source/paper.pdf"
pageRoot := "source/pages"
imageRoot := "source/pages/images"
textRoot := "source/pages"
%%%
:::
````

A span may give a text range: a file path and its lines. Such spans require
their document to set `textRoot`, the directory, relative to the project root,
that the paths are relative to, for example a checkout of the source's
repository:

````md
:::source_document "grh-public-theorems"
%%%
title := "Public GRH theorems"
kind := .text
textRoot := "riemann-hypothesis"
%%%
:::
````

Paths and `textRoot` must be relative and may not leave their root with `..`.
The build checks that each file exists under `textRoot` and that its line
range lies within it. When `textRoot` is inside a GitHub checkout, the source
popup links each text span to its lines at the checkout's current commit,
using GitHub's `#L<start>-L<end>` fragment; otherwise the span is shown
without a link.

Attach source provenance to a Blueprint node with a leading metadata block
inside the node directive. The metadata block must be the first block in the
directive body; a later metadata block is rejected so that provenance is easy to
find and strip before rendering the visible statement.

A statement and its proof can cite different pages or different source
documents. Each facet's generated preview retains its own provenance. When
several facets share a Lean-code preview, that preview lists their combined
source references.

````md
:::lemma_ "addition_right_identity"
%%%
source := {
  document := "paper"
  spans := #[
    {
      page := "12"
      anchor := "lem:addition-right-identity"
      citation := "Lemma 2.1(1)"
      text := some {
        path := "page-12.md"
        startLine := 41
        endLine := 45
      }
      pdf := some {
        path := "source/pages/page-12.pdf"
        image := "source/pages/images/page-12.png"
      }
    }
  ]
}
%%%

For every natural number $`n`, $`n + 0 = n`.
:::
````

The generated manifest exports declared documents in `sourceDocuments` and each
manifest entry's original-source refs in `entry.sources`. Normal generated node
shells also show a compact source chip when source provenance is present; open
it to inspect the source document id, source-native anchor and citation, page
summary, and recorded text/PDF span details.

When an entry has exactly one source ref and every span has the same nonempty
citation, the chip displays that citation as `source: ...`. Repeating a citation
across several pages is supported. A single ref with uncited spans or differing
citations uses `source 1`; entries that aggregate several refs use `sources N`
so the compact label does not hide additional provenance. The expanded panel preserves
every span in its recorded order, regardless of the compact label.

`anchor` is a stable identifier in the original source, such as a TeX
`\label`; `citation` is the corresponding human-readable source identity, such
as `Lemma 2.1(1)` or `Equation (2.4)`. These fields do not replace the
Blueprint node's label or generated heading number. A node may therefore remain
`Lemma 2.2` in the Blueprint while its source chip explicitly reads
`source: Lemma 2.1(1)`. Keeping the identities separate avoids silently
changing graph keys, Blueprint references, or site-local numbering to imitate
the source document.

Source-native identity is qualified by the source-document id: the same anchor
in two documents denotes two different origins. Citations are display text,
not join keys. Several regions may legitimately share one anchor or citation.

Provenance is not a promise of a renderable original excerpt. An anchor-only
reference remains useful without a published asset or an anchor-to-location
mapping. Keep that metadata visible; an informal Markdown/TeX attachment is not
an original-source excerpt merely because it can be rendered. `sourceLocation`
locates authored Blueprint or Lean code, whereas `sources` records its
original-source provenance.

Each source span must supply at least one location: a page, source anchor, text
range, or PDF location. Any one of these is sufficient; a `citation` alone is
not a location. Supplied `page`, `anchor`, and `citation` strings must be
nonblank (not empty or whitespace-only). Omit optional fields instead of using
blank strings; supplied text ranges and PDF locations must also be valid.

For a text source such as the TeX input itself, omit `page` and use a source
anchor, a text line range, or both:

````md
:::source_document "paper-tex"
%%%
title := "Representation Theory (TeX source)"
kind := .text
textRoot := "source"
%%%
:::

:::lemma_ "addition_right_identity"
%%%
source := {
  document := "paper-tex"
  spans := #[{
    anchor := "itm:addition-right-identity"
    citation := "Lemma 2.1(1)"
    text := some {
      path := "paper.tex"
      startLine := 439
      endLine := 440
    }
  }]
}
%%%

For every natural number $`n`, $`n + 0 = n`.
:::
````

Manifest clients should read `entry.sources`; there is no singular
`entry.source` field. Lean code preview entries may contain multiple refs when
several sourced Blueprint nodes share the same rendered Lean preview. A
selected external declaration has a preview keyed by its canonical name.
Unresolved requests share a separate preview by spelling. Inline code
previews are keyed by the source code-block identity and use
`targetKind: "inlineLeanCode"`. Declaration-specific inline identity is the
source code-block identity plus the declaration's position in the owning block
entry's ordered inline code metadata (`definedDefs` followed by
`definedTheorems`).
Manifest entries also include `sourceLocation`, a lookup result for the authored
Blueprint label/facet location or Lean declaration source. A module name and
declaration range alone do not identify a source file. If an imported package's
source is missing, a same-named local declaration cannot supply its location.
In that case `sourceLocation.ok` is false and the declaration has no source
link. Verified Lean toolchain files use module-relative paths.

The generated site resolves labels and declarations through Lean running in
VIR. Code-only previews show the associated Lean fragments in source order.
Use `lake exe vbp query` to inspect the generated data offline.
The built-in source preview is intentionally lightweight; richer PDF page
viewers and crop overlays remain Blueprint/Verso interface work.

## Citations and Bibliography

Tag `Verso.Genre.Manual.Bibliography.Citable` declarations with `@[bib "key"]`
and cite them inline. When a macro generates a tagged declaration, pass its
Lean name to the macro explicitly. The bibliography key alone cannot identify
a hidden, macro-generated declaration.

Because `Verso.Genre.Manual` also exports `citep`,
`citet`, and `citehere`, qualify Blueprint citation roles with `Informal.` when
`Verso.Genre.Manual` is open:

- `{Informal.citep "key"}[]` — parenthetical citation
- `{Informal.citet "key"}[]` — textual citation
- `{Informal.citehere "key"}[]` — inline citation marker

Citations also accept optional locators such as `(kind := theorem) (index := "4.2")`
and multiple keys. Render the collected `@[bib "..."]` entries with
`{blueprint_bibliography}`:

```lean
open Verso.Genre.Manual.Bibliography

@[bib "knuth"]
def knuthBib : Book where
  title := inlines!"The Art of Computer Programming"
  authors := #[inlines!"Donald E. Knuth"]
  year := 1968

-- Inside a chapter:
-- See {Informal.citet "knuth" (kind := theorem) (index := "1")}[] for background.
-- Inside the top-level Blueprint file:
-- {blueprint_bibliography}
```

A label must identify one Lean declaration across all imported chapters.
Repeated imports of that declaration are fine. Labels are case-sensitive,
so `Books.Test` and `books.test` can refer to distinct works.

If no label is registered, a citation can name a Lean declaration directly.
This reserves its name for that work without adding a bibliography row.
To list it, add `@[bib "Books.Test"]` to `Books.Test` itself. Give a different
work its own label.

Hover over a citation or focus it with the keyboard to preview the
work. The heading shows the locator for that particular use.
When the bibliography includes the work, the citation links to its row
and **Cited from** links back to each occurrence.
A public citation lookup
through `find/` opens the bibliography containing the entry.

If your site used the older lowercase fragments, rebuild it and copy fresh
links for bookmarks to bibliography rows or individual citations. In Lean,
`Informal.Cite.bibliographyEntryId` returns a row fragment without the leading `#`.

You can omit `{blueprint_bibliography}` even when you cite works.
Previews still work, but there are no bibliography links or backlinks.
