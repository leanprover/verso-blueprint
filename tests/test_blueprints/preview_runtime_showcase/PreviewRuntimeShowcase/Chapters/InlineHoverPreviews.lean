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

:::lemma_ "bibliography_hover"
See {Informal.citet preview.showcase.cite (kind := lemma) (index := 1)}[] for a
bibliography-backed inline preview. Compare
{Informal.citet Preview.showcase.cite (kind := lemma) (index := 1)}[].
:::

:::definition "typed_native_only"
An {index}[indexed term] keeps its rendered body.
:::

:::theorem "typed_section_link"
Read the {ref "issue-130-external-decl-heading-repro"}[nested heading example].
:::

:::lemma_ "typed_body_user"
Hover {uses "typed_section_link"}[] and {uses "typed_native_only"}[].
:::

{blueprint_bibliography}
