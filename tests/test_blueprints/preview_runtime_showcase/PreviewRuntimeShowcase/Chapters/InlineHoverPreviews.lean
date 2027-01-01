import Verso
import VersoManual
import VersoBlueprint
import VersoManual.Bibliography

open Verso
open Verso.Genre
open Verso.Genre.Manual
open Informal

@[bib "preview.showcase.cite"]
def preview.showcase.cite : Verso.Genre.Manual.Bibliography.Citable := .arXiv
  { title := inlines!"Preview showcase citation"
  , authors := #[inlines!"A. Author", inlines!"B. Author"]
  , year := 2026
  , id := "preview.showcase.cite"
  }

@[bib "Preview.showcase.cite"]
def Preview.showcase.cite : Verso.Genre.Manual.Bibliography.Citable := .arXiv
  { title := inlines!"Case-sensitive companion work"
  , authors := #[inlines!"C. Companion"]
  , year := 2025
  , id := "2501.00001"
  }

-- Without a bib attribute this work has a preview but no bibliography row.
def preview.showcase.unlisted : Verso.Genre.Manual.Bibliography.Citable := .arXiv
  { title := inlines!"Unlisted preview work"
  , authors := #[inlines!"D. Reader"]
  , year := 2024
  , id := "2401.00001"
  }

#doc (Manual) "Inline Hover Previews" =>

:::definition "nested_inner"
Nested inner preview definition.
:::

:::theorem "nested_outer"
Outer theorem refers to {uses "nested_inner"}[].
:::

:::lemma_ "nested_user"
This page references {uses "nested_outer"}[] so the inline preview contains a
second hover target.
:::

Follow {bpref "nested_user"}[the chain of nested previews] through both references.

:::lemma_ "bibliography_hover"
See {Informal.citet preview.showcase.cite (kind := lemma) (index := 1)}[] for a
bibliography-backed inline preview. Return to the same work with a page number
{Informal.citep preview.showcase.cite (kind := page) (index := 42)}[] and
{Informal.citehere preview.showcase.cite}[without a locator]. Compare
{Informal.citet Preview.showcase.cite (kind := lemma) (index := 1)}[].
See also {Informal.citet preview.showcase.unlisted}[].
:::

:::::definition "typed_native_only"
::::paragraph
An indexed term{index}[native excerpt] keeps its rendered body.{margin}[Native margin note.]

:::table (tag := "native-preview-table")
*
  * Native cell
:::
::::
:::::

:::::theorem "typed_section_link"
::::paragraph
Read the {ref "issue-130-external-decl-heading-repro"}[nested heading example].{index}[typed excerpt]

:::table +header (align := center) (tag := "typed-preview-table")
*
  * Example
  * Formula
*
  * {bpref "nested_inner"}[Inner definition]
  * $`n + 1`
:::

:::table (align := left)
*
  * Left
:::

:::table (align := right)
*
  * Right
:::
::::
:::::

:::lemma_ "typed_lean_terms"
A {deftech}[typed widget] extends {InlineLean.name}`Nat.succ` by {tactic}`rfl`.
:::

:::lemma_ "typed_lean_code"
The term {InlineLean.lean}`Nat.pred 3` is small.

```InlineLean.lean
example : Nat.pred 3 = 2 := rfl
```
:::

:::lemma_ "typed_term_use"
Every {tech}[typed widget] counts.
:::

:::lemma_ "typed_body_user"
Hover {uses "typed_section_link"}[] and {uses "typed_native_only"}[].
Compare {bpref "typed_lean_terms"}[Lean in prose], {bpref "typed_lean_code"}[Lean code]
and {bpref "typed_term_use"}[a term].
:::

{blueprint_bibliography}
