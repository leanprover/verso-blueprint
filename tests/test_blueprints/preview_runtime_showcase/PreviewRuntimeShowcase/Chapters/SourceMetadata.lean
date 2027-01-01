import Verso
import VersoManual
import VersoBlueprint

open Verso
open Verso.Genre
open Verso.Genre.Manual

#doc (Manual) "Source Metadata" =>

:::Informal.group "custom_client_external_metadata_group"
Custom render external metadata group.
:::

:::Informal.tag "external"
:::

:::Informal.tag "markdown"
:::

:::Informal.source_document "custom-client-paper"
%%%
title := "Representation Theory"
kind := .pdf
pdf := "source/paper.pdf"
pageRoot := "source/pages"
imageRoot := "source/pages/images"
textRoot := "source"
%%%
:::

:::Informal.theorem "custom_client_external_markdown_metadata" (parent := "custom_client_external_metadata_group") (uses := "used_target") (tags := "external, markdown") (effort := "small") (priority := "medium")
%%%
source := {
  document := "custom-client-paper"
  spans := #[
    {
      page := "42"
      anchor := "thm:custom-client"
      citation := "Theorem 4.2"
      text := some {
        path := "pages/page-42.md"
        startLine := 10
        endLine := 12
      }
      pdf := some {
        path := "source/pages/page-42.pdf"
        image := "source/pages/images/page-42.png"
        box := some {
          scale := 2
          pageWidth := 1600
          pageHeight := 2200
          xMin := 120
          yMin := 240
          xMax := 980
          yMax := 520
        }
      }
    },
    {
      anchor := "itm:custom-client"
      citation := "Theorem 4.2"
      text := some {
        path := "custom-client.tex"
        startLine := 80
        endLine := 82
      }
    }
  ]
}
%%%
:::

:::Informal.lemma_ "custom_client_external_metadata_consumer" (uses := "custom_client_external_markdown_metadata")
%%%
source := { document := "custom-client-paper", spans := #[
  { page := "42", citation := "Remark A" },
  { page := "43" }
] }
%%%
Consumer node that gives the Markdown fallback target a used-by relation.
:::

```Informal.md "custom_client_external_markdown_metadata" (slot := original)
# External Markdown with metadata
This fallback keeps **manifest metadata** such as uses, used-by, group, tags, priority, and effort.
```

```Informal.md "custom_client_external_markdown" (slot := original)
# External Markdown source
This witness has **only Markdown** attached and no generated Blueprint node shell, so diagnostics can exercise source-only external markup.
```
