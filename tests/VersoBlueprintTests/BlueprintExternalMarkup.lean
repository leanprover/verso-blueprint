/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint
import VersoBlueprintTests.Blueprint.Support
import VersoManual

open Lean
open Verso Genre Manual
open Informal
open Verso.VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintExternalMarkup

private def preparePreviewState (state : TraverseState) :
    Informal.PreviewManifest.PreparedPreviewState :=
  Informal.PreviewManifest.PreparedPreviewState.prepare state

private def externalMarkupRaw?
    (sources : Array Informal.Data.ExternalMarkup)
    (language : Informal.Data.ExternalMarkupLanguage)
    (slot : String) : Option String :=
  (Data.ExternalMarkupKey.mk language slot).find? sources |>.map (·.raw.trimAscii.toString)

private def externalMarkupLocation?
    (sources : Array Informal.Data.ExternalMarkup)
    (language : Informal.Data.ExternalMarkupLanguage)
    (slot : String) : Option Informal.Data.ExternalMarkupLocation :=
  (Data.ExternalMarkupKey.mk language slot).find? sources |>.bind (·.location)

private def previewEntry?
    (manifest : Informal.PreviewManifest.File) (key : String) :
    Option Informal.PreviewManifest.Entry :=
  manifest.previews.find? (fun entry => entry.key == key)

private def entryExternalDeclNames (entry : Informal.PreviewManifest.Entry) : Array Name :=
  match entry.codeData with
  | some code => code.externalDecls.map (·.canonical)
  | _ => #[]

private def originals (manifest : PreviewManifest.File) (entry : PreviewManifest.Entry) :
    Array Data.ExternalMarkup :=
  (manifest.findNodeRow? entry.label.toString).map (·.originals) |>.getD #[]

private def hasOriginal (manifest : PreviewManifest.File) (entry : PreviewManifest.Entry)
    (language : Data.ExternalMarkupLanguage) (slot : String) : Bool :=
  ((Data.ExternalMarkupKey.mk language slot).find? (originals manifest entry)).isSome

private def entryHasSourcePage
    (entry : Informal.PreviewManifest.Entry) (document page : String) : Bool :=
  entry.sources.any fun sourceRef =>
    sourceRef.document == document &&
      sourceRef.spans.any (fun span => span.page == some page)

private def htmlHasSourcePreview (html document pageText : String) : Bool :=
  hasSubstr html "bp_extra_slot_source" &&
    hasSubstr html "bp_source_ref_chip" &&
    hasSubstr html "bp_source_ref_panel" &&
    hasSubstr html "bp_source_ref_panel_list" &&
    hasSubstr html document &&
    hasSubstr html pageText

private def failedCheckLabels (checks : Array (String × Bool)) : Array String :=
  checks.filterMap fun (label, ok) =>
    if ok then none else some label

private def entryIsExternalMarkup (entry : Informal.PreviewManifest.Entry) : Bool :=
  match entry.targetKind with
  | .externalMarkup => true
  | _ => false

private def isSolePlacedStatement
    (files : PreviewManifest.Files) (entry : PreviewManifest.Entry) : Bool :=
  let markupKey := PreviewManifest.externalMarkupEntryKey entry.label
  entry.targetKind == .block && entry.facet == .statement &&
    (files.manifest.findEntry? markupKey).isNone && (files.htmlCache.findHtml? markupKey).isNone

private def renderCachedStatement
    (files : PreviewManifest.Files) (entry : PreviewManifest.Entry) : IO String := do
  let node := ({ label := entry.authoredLabel } : Graft.BlueprintNodeConfig).toNode
  let context ← Graft.RenderContext.ofFiles files
  return (← Graft.renderNodeFromManifestCache {} context node).render

#docs (Manual) externalMarkupDoc "External Markup" :=
:::::::
:::theorem "external.markup"
Statement body.
:::

```tex "external.markup" (slot := statement) (path := "imports/source.tex") (start_line := 4) (start_character := 2) (end_line := 8) (end_character := 0)
\begin{theorem}\label{thm:external-markup}
For every natural number $n$, adding zero on the right leaves it unchanged.
\end{theorem}
```

```md "external.markup" (slot := proof)
Imported **Markdown** proof witness.
```
:::::::

#docs (Manual) unlabeledExternalMarkupDoc "Unlabeled External Markup" :=
:::::::
:::theorem "external.unlabeled.anchor"
Anchor statement.
:::

```tex
\begin{theorem}
An unlabeled witness should stay hidden and should not create a Blueprint node.
\end{theorem}
```
:::::::

#docs (Manual) externalMarkupWitnessDoc "External Markup Witness" :=
:::::::
```tex "external.witness"
\begin{theorem}\label{thm:external-witness}
A source-backed witness can introduce a Blueprint node while porting.
\end{theorem}
```
:::::::

#docs (Manual) externalMarkdownWitnessDoc "External Markdown Witness" :=
:::::::
```md "external.markdown.witness" (slot := statement)
# Markdown witness

For every $n$, **source** text can back a Blueprint node.

- Review imported source

> Standard Markdown blockquote.

| Term | Meaning |
| --- | --- |
| `n` | natural number |

    #check Nat.add

<span>raw HTML stays text</span>
```
:::::::

#docs (Manual) externalBodylessLeanWitnessDoc "External Bodyless Lean Witness" :=
:::::::
:::theorem "external.bodyless.lean" (lean := "Nat.add, Nat.mul")
:::

```md "external.bodyless.lean" (slot := statement)
# Bodyless Lean-backed witness

The source body is imported from Markdown.
```
:::::::

#docs (Manual) externalPunctuationBodylessLeanWitnessDoc "External Punctuation Bodyless Lean Witness" :=
:::::::
:::theorem "Chapter4:Theorem4.2.1" (lean := "Nat.add")
:::

```md "Chapter4:Theorem4.2.1" (slot := statement)
# Punctuation-label witness

The source body is imported from Markdown.
```
:::::::

#docs (Manual) sourcedExternalMarkupWitnessDoc "Sourced External Markup Witness" :=
:::::::
:::source_document "external-paper"
%%%
title := "External Paper"
kind := .pdf
pdf := "source/external-paper.pdf"
textRoot := "tests/fixtures/source-texts/external-markup"
%%%
:::

:::theorem "external.sourced.witness"
%%%
source := {
  document := "external-paper"
  spans := #[
    {
      page := "7"
      pdf := some { path := "source/external-paper-page-7.pdf" }
    }
  ]
}
%%%
:::

```md "external.sourced.witness" (slot := statement)
Imported Markdown statement with source provenance.
```
:::::::

#docs (Manual) externalMarkupMultiLanguageDoc "External Markup Multi-language Slots" :=
:::::::
```tex "external.multi" (slot := statement)
TeX statement witness.
```

```md "external.multi" (slot := statement)
Markdown statement witness.
```
:::::::

/--
error: Label «external.duplicate» already has associated tex external markup in slot 'proof'
-/
#guard_msgs in
#docs (Manual) duplicateExternalMarkupSlotDoc "Duplicate External Markup Slot" :=
:::::::
```tex "external.duplicate" (slot := proof)
First proof witness.
```

```tex "external.duplicate" (slot := "proof")
Second proof witness.
```
:::::::

/--
error: External markup location requires all of '(path := ...)', '(start_line := ...)', '(start_character := ...)', '(end_line := ...)', and '(end_character := ...)'
-/
#guard_msgs in
#docs (Manual) incompleteExternalMarkupLocationDoc "Incomplete External Markup Location" :=
:::::::
```md "external.incomplete" (path := "imports/source.md") (start_line := 1)
Incomplete source location.
```
:::::::

/--
error: External markup location range must be non-empty and end-exclusive
-/
#guard_msgs in
#docs (Manual) emptyExternalMarkupLocationDoc "Empty External Markup Location" :=
:::::::
```md "external.empty.range" (path := "imports/source.md") (start_line := 1) (start_character := 2) (end_line := 1) (end_character := 2)
Empty source location.
```
:::::::

#docs (Manual) externalMarkupSummaryDisplayDoc "External Markup Summary Display" :=
:::::::
```md "external.summary" (slot := statement) (path := "imports/source.md") (start_line := 0) (start_character := 0) (end_line := 1) (end_character := 0) (display := summary)
Summary-only content should stay hidden.
```
:::::::

#docs (Manual) externalMarkupSourceDisplayDoc "External Markup Source Display" :=
:::::::
```md "external.source" (display := source)
<raw & source>
```
:::::::

#docs (Manual) externalMarkupShowcaseDoc "External Markup Source Showcase" :=
:::::::
This showcase models a Blueprint that is being migrated from an imported paper.
The visible text is the current informal Blueprint layer. The MD and TeX badges
in Blueprint headers mark original source markup that is attached to the same
label, even when that source is not shown inline.

There are three layers in play:

- the original source pages and extracted markup;
- the informal Blueprint node, which may already be native Verso or may still be
  bodyless;
- the Lean declarations attached with `(lean := ...)`.

:::source_document "imported-paper"
%%%
title := "Imported Paper"
kind := .pdf
pdf := "source/imported-paper.pdf"
pageRoot := "source/pages"
imageRoot := "source/pages/images"
textRoot := "tests/fixtures/source-texts/external-markup"
%%%
:::

# Native Blueprint text with imported witnesses

This first node has a normal Verso body. The source witnesses are review data:
the header advertises that Markdown and TeX are attached, while the body remains
the curated Blueprint text.

:::definition "showcase.visible.attachments" (lean := "Nat.add") (tags := "external-source,mixed-markup,native-body")
A native Verso Blueprint node can carry external Markdown and TeX witnesses. The
source markup remains available to the manifest and preview cache, but it does
not replace the authored Blueprint body.
:::

```md "showcase.visible.attachments" (slot := statement) (path := "source/pages/page-12.md") (start_line := 4) (start_character := 0) (end_line := 9) (end_character := 0)
**Imported statement.** This Markdown witness is attached to a native Blueprint
node, so the rendered header shows an MD badge while the visible body remains
the curated Verso text.
```

```tex "showcase.visible.attachments" (slot := proof) (path := "source/imported-paper.tex") (start_line := 42) (start_character := 0) (end_line := 46) (end_character := 0)
\begin{proof}
This proof witness is kept as imported TeX while the Blueprint statement is
being reviewed.
\end{proof}
```

# Bodyless Markdown statement with Lean declarations

This theorem is not native Verso yet. The theorem directive intentionally has no
body, but it still has source provenance, imported Markdown, and Lean
declarations. The preview manifest must therefore keep the source and Lean data
on the placed statement entry.

:::theorem "ImportedPaper:Theorem2.1" (lean := "Nat.add, Nat.mul") (tags := "external-source,markdown-only,bodyless")
%%%
source := {
  document := "imported-paper"
  spans := #[
    {
      page := "12"
      text := some {
        path := "source/pages/page-12.md"
        startLine := 4
        endLine := 15
      }
      pdf := some {
        path := "source/pages/page-12.pdf"
        image := some "source/pages/images/page-12.png"
      }
    }
  ]
}
%%%
:::

```md "ImportedPaper:Theorem2.1" (slot := statement) (path := "source/pages/page-12.md") (start_line := 4) (start_character := 0) (end_line := 15) (end_character := 0)
# Theorem 2.1

For every natural number $n$, the imported source states that addition and
multiplication have canonical recursive behavior.

- Source text is Markdown, not Verso.
- The Blueprint node is intentionally bodyless.
- Lean declarations are still attached to the manifest entry.
```

# Selected Markdown preview with TeX alongside

When a bodyless node has more than one source witness, the generator must choose
one witness for the rendered preview body. This example carries both Markdown
and TeX statement witnesses. The default render preference chooses Markdown for
the preview body, while the header badges still show that both source formats
are attached.

:::theorem "ImportedPaper:Theorem2.1.SelectedMarkdown" (lean := "Nat.add") (tags := "external-source,mixed-markup,selected-markdown,bodyless")
%%%
source := {
  document := "imported-paper"
  spans := #[
    {
      page := "12"
      text := some {
        path := "source/pages/page-12.md"
        startLine := 16
        endLine := 26
      }
      pdf := some {
        path := "source/pages/page-12.pdf"
        image := some "source/pages/images/page-12.png"
      }
    }
  ]
}
%%%
:::

```tex "ImportedPaper:Theorem2.1.SelectedMarkdown" (slot := statement) (path := "source/imported-paper.tex") (start_line := 52) (start_character := 0) (end_line := 58) (end_character := 0)
\begin{theorem}\label{thm:selected-markdown}
This TeX statement is attached, but it is not the selected rendered preview body
when Markdown is also available in the statement slot.
\end{theorem}
```

```md "ImportedPaper:Theorem2.1.SelectedMarkdown" (slot := statement) (path := "source/pages/page-12.md") (start_line := 16) (start_character := 0) (end_line := 26) (end_character := 0)
## Selected Markdown statement

This Markdown witness is selected for the rendered preview body even though a
TeX statement witness is attached to the same node.
```

# Authored labels with punctuation

Imported papers often carry labels such as `Chapter4:Theorem4.2.1` or
`ImportedPaper:Theorem2.2`. The canonical Lean `Name` is useful internally, but
the manifest also preserves the raw authored label for user interfaces.

:::theorem "ImportedPaper:Theorem2.2" (lean := "Nat.add") (tags := "external-source,markdown-only,raw-label")
%%%
source := {
  document := "imported-paper"
  spans := #[
    {
      page := "13"
      text := some {
        path := "source/pages/page-13.md"
        startLine := 1
        endLine := 8
      }
      pdf := some {
        path := "source/pages/page-13.pdf"
        image := some "source/pages/images/page-13.png"
      }
    }
  ]
}
%%%
:::

```md "ImportedPaper:Theorem2.2" (slot := statement) (path := "source/pages/page-13.md") (start_line := 1) (start_character := 0) (end_line := 8) (end_character := 0)
## Theorem 2.2

This second bodyless node uses a punctuation-heavy authored label. The manifest
keeps the raw label and the external Markdown source separately from the Lean
name used for generated declaration previews.
```

# Bodyless TeX statement

Some imports start from TeX rather than Markdown. This node has no native Verso
body and no Markdown witness, but it still gets a TeX badge, source provenance,
and a Lean declaration preview.

:::definition "ImportedPaper:Definition2.3" (lean := "Nat.mul") (tags := "external-source,tex-only,bodyless")
%%%
source := {
  document := "imported-paper"
  spans := #[
    {
      page := "14"
      text := some {
        path := "source/imported-paper.tex"
        startLine := 88
        endLine := 96
      }
      pdf := some {
        path := "source/pages/page-14.pdf"
        image := some "source/pages/images/page-14.png"
      }
    }
  ]
}
%%%
:::

```tex "ImportedPaper:Definition2.3" (slot := statement) (path := "source/imported-paper.tex") (start_line := 88) (start_character := 0) (end_line := 96) (end_character := 0)
\begin{definition}\label{def:imported-multiplication}
The imported TeX source defines the multiplication operation used by the later
results in this section.
\end{definition}
```

# Multi-page source provenance

Source provenance may point at more than one page. The external markup witness
is a compact Markdown extraction, while the source metadata records both PDF
pages that reviewers should inspect.

:::theorem "ImportedPaper:Proposition2.4" (lean := "Nat.add, Nat.mul") (uses := "ImportedPaper:Theorem2.1") (tags := "external-source,multi-page,bodyless")
%%%
source := {
  document := "imported-paper"
  spans := #[
    {
      page := "15"
      text := some {
        path := "source/pages/page-15.md"
        startLine := 20
        endLine := 39
      }
      pdf := some {
        path := "source/pages/page-15.pdf"
        image := some "source/pages/images/page-15.png"
      }
    },
    {
      page := "16"
      text := some {
        path := "source/pages/page-16.md"
        startLine := 1
        endLine := 8
      }
      pdf := some {
        path := "source/pages/page-16.pdf"
        image := some "source/pages/images/page-16.png"
      }
    }
  ]
}
%%%
:::

```md "ImportedPaper:Proposition2.4" (slot := statement) (path := "source/pages/page-15.md") (start_line := 20) (start_character := 0) (end_line := 39) (end_character := 0)
### Proposition 2.4

The imported Markdown extraction summarizes a result whose source spans two
pages. The manifest keeps both source spans, while this witness records the
textual extraction used for review.
```

# Native rewrite after review

After review, an imported item can be rewritten as normal Blueprint prose while
keeping the original source witness attached for auditability.

:::theorem "showcase.native.rewrite" (lean := "Nat.add") (uses := "ImportedPaper:Theorem2.1") (tags := "external-source,native-body,reviewed")
%%%
source := {
  document := "imported-paper"
  spans := #[
    {
      page := "17"
      text := some {
        path := "source/pages/page-17.md"
        startLine := 11
        endLine := 20
      }
      pdf := some {
        path := "source/pages/page-17.pdf"
        image := some "source/pages/images/page-17.png"
      }
    }
  ]
}
%%%

The reviewed theorem is now expressed directly in Verso. Its Markdown badge
shows that the imported source is still connected to the node for comparison and
future audits.
:::

```md "showcase.native.rewrite" (slot := statement) (path := "source/pages/page-17.md") (start_line := 11) (start_character := 0) (end_line := 20) (end_character := 0)
## Reviewed theorem

This is the original Markdown extraction for a theorem that now has native
Blueprint prose.
```

# Summary surface

The summary below is included so the showcase has a review surface as well as
individual node headers. It should retain labels, source-backed nodes, Lean
status, and relationships for nodes whose visible body still comes from
external markup.

{blueprint_summary}
:::::::

#test_blueprint "external-markup-source"
  externalMarkupShowcaseDoc.toPart

/-- info: #[] -/
#guard_msgs in
#eval
  withCapturedModel fun model => do
    let (showcaseHtml, showcaseState) ←
      renderManualDocHtmlStringAndState extension_impls% externalMarkupShowcaseDoc
        (model := model)
    let showcaseFiles ←
      Informal.PreviewManifest.buildPreviewDataFiles extension_impls% (fun _ => pure ())
        (preparePreviewState showcaseState)
    let manifest := showcaseFiles.manifest
    let index := manifest.index
    let nativeKey := Informal.PreviewCache.statementKey (Name.mkSimple "showcase.visible.attachments")
    let theorem21Key := Informal.PreviewCache.statementKey (Name.mkSimple "ImportedPaper:Theorem2.1")
    let selectedMarkdownKey :=
      Informal.PreviewCache.statementKey (Name.mkSimple "ImportedPaper:Theorem2.1.SelectedMarkdown")
    let theorem22Key := Informal.PreviewCache.statementKey (Name.mkSimple "ImportedPaper:Theorem2.2")
    let definition23Key := Informal.PreviewCache.statementKey (Name.mkSimple "ImportedPaper:Definition2.3")
    let proposition24Key := Informal.PreviewCache.statementKey (Name.mkSimple "ImportedPaper:Proposition2.4")
    let theorem21PreviewKey := Informal.PreviewKey.ofString? theorem21Key
    let proposition24PreviewKey := Informal.PreviewKey.ofString? proposition24Key
    let rewriteKey := Informal.PreviewCache.statementKey (Name.mkSimple "showcase.native.rewrite")
    let some nativeEntry := previewEntry? manifest nativeKey
      | return #["missing native entry"]
    let some theorem21Entry := previewEntry? manifest theorem21Key
      | return #["missing theorem 2.1 entry"]
    let some selectedMarkdownEntry := previewEntry? manifest selectedMarkdownKey
      | return #["missing selected Markdown entry"]
    let some theorem22Entry := previewEntry? manifest theorem22Key
      | return #["missing theorem 2.2 entry"]
    let some definition23Entry := previewEntry? manifest definition23Key
      | return #["missing definition 2.3 entry"]
    let some proposition24Entry := previewEntry? manifest proposition24Key
      | return #["missing proposition 2.4 entry"]
    let some rewriteEntry := previewEntry? manifest rewriteKey
      | return #["missing native rewrite entry"]
    let some nativeHtml := (← previewBodyHtml? showcaseFiles nativeKey)
      | return #["missing native HTML"]
    let some theorem21Html := showcaseFiles.htmlCache.findHtml? theorem21Key
      | return #["missing theorem 2.1 HTML"]
    let some selectedMarkdownHtml := showcaseFiles.htmlCache.findHtml? selectedMarkdownKey
      | return #["missing selected Markdown HTML"]
    let some definition23Html := showcaseFiles.htmlCache.findHtml? definition23Key
      | return #["missing definition 2.3 HTML"]
    let some proposition24Html := showcaseFiles.htmlCache.findHtml? proposition24Key
      | return #["missing proposition 2.4 HTML"]
    let theorem21Shell ← renderCachedStatement showcaseFiles theorem21Entry
    let selectedMarkdownShell ← renderCachedStatement showcaseFiles selectedMarkdownEntry
    let definition23Shell ← renderCachedStatement showcaseFiles definition23Entry
    let proposition24Shell ← renderCachedStatement showcaseFiles proposition24Entry
    let theorem21Refs := entryExternalDeclNames theorem21Entry
    let selectedMarkdownRefs := entryExternalDeclNames selectedMarkdownEntry
    let theorem22Refs := entryExternalDeclNames theorem22Entry
    let definition23Refs := entryExternalDeclNames definition23Entry
    let proposition24Refs := entryExternalDeclNames proposition24Entry
    let rewriteRefs := entryExternalDeclNames rewriteEntry
    let selectedMarkup? :=
      Informal.ExternalMarkupRender.selected?
        ({} : Informal.ExternalMarkupRender.Config)
        (originals manifest selectedMarkdownEntry)
    let narrativeChecks : Array (String × Bool) := #[
      ("visible intro", hasSubstr showcaseHtml "This showcase models a Blueprint that is being migrated"),
      ("native scenario text", hasSubstr showcaseHtml "The source witnesses are review data"),
      ("bodyless markdown scenario text", hasSubstr showcaseHtml "This theorem is not native Verso yet"),
      ("selected markdown scenario text", hasSubstr showcaseHtml "more than one source witness"),
      ("selected Markdown page rendered body", hasSubstr showcaseHtml "<h2>Selected Markdown statement</h2>"),
      ("selected Markdown page did not render tex body", !hasSubstr showcaseHtml "thm:selected-markdown"),
      ("bodyless tex scenario text", hasSubstr showcaseHtml "Some imports start from TeX rather than Markdown"),
      ("multi-page scenario text", hasSubstr showcaseHtml "Source provenance may point at more than one page"),
      ("summary scenario text", hasSubstr showcaseHtml "The summary below is included"),
      ("source document", manifest.sourceDocuments.any (fun document =>
        document.id == "imported-paper" &&
          document.title == "Imported Paper" &&
          document.kind == .pdf &&
          document.pdf == some "source/imported-paper.pdf" &&
          document.pageRoot == some "source/pages" &&
          document.imageRoot == some "source/pages/images"))
    ]
    let nativeChecks : Array (String × Bool) := #[
      ("native entry is block", nativeEntry.targetKind == .block),
      ("native authored label", nativeEntry.authoredLabel == "showcase.visible.attachments"),
      ("native markdown attachment", hasOriginal manifest nativeEntry .markdown "statement"),
      ("native tex attachment", hasOriginal manifest nativeEntry .tex "proof"),
      ("native Lean preview", nativeEntry.leanCodePreviewKeys.any (hasSubstr · "Nat.add")),
      ("page markdown badge", hasSubstr showcaseHtml "bp_external_markup_badge_markdown"),
      ("page tex badge", hasSubstr showcaseHtml "bp_external_markup_badge_tex"),
      ("native rendered body", hasSubstr nativeHtml "source markup remains available")
    ]
    let theorem21Checks : Array (String × Bool) := #[
      ("theorem 2.1 sole placed statement", isSolePlacedStatement showcaseFiles theorem21Entry),
      ("theorem 2.1 authored label", theorem21Entry.authoredLabel == "ImportedPaper:Theorem2.1"),
      ("theorem 2.1 markdown attachment", hasOriginal manifest theorem21Entry .markdown "statement"),
      ("theorem 2.1 Nat.add key", theorem21Entry.leanCodePreviewKeys.any (hasSubstr · "Nat.add")),
      ("theorem 2.1 Nat.mul key", theorem21Entry.leanCodePreviewKeys.any (hasSubstr · "Nat.mul")),
      ("theorem 2.1 Nat.add data", theorem21Refs.contains `Nat.add),
      ("theorem 2.1 Nat.mul data", theorem21Refs.contains `Nat.mul),
      ("theorem 2.1 source page", entryHasSourcePage theorem21Entry "imported-paper" "12"),
      ("theorem 2.1 markdown badge", hasSubstr theorem21Shell "bp_external_markup_badge_markdown"),
      ("theorem 2.1 source preview", htmlHasSourcePreview theorem21Shell "imported-paper" "p. 12"),
      ("theorem 2.1 used-by code-backed preview key",
        (index.panels theorem21Entry.label).usedBy.any (fun entry =>
          entry.label == Name.mkSimple "ImportedPaper:Proposition2.4" &&
            entry.previewKey == proposition24PreviewKey)),
      ("theorem 2.1 rendered markdown", hasSubstr theorem21Html "<h1>Theorem 2.1</h1>"),
      ("theorem 2.1 cached source body",
        hasSubstr theorem21Html "data-bp-source-backed" &&
        !hasSubstr theorem21Html "bp_extra_slot_markup")
    ]
    let selectedMarkdownChecks : Array (String × Bool) := #[
      ("selected Markdown sole placed statement", isSolePlacedStatement showcaseFiles selectedMarkdownEntry),
      ("selected Markdown authored label", selectedMarkdownEntry.authoredLabel == "ImportedPaper:Theorem2.1.SelectedMarkdown"),
      ("selected Markdown markdown attachment", hasOriginal manifest selectedMarkdownEntry .markdown "statement"),
      ("selected Markdown tex attachment", hasOriginal manifest selectedMarkdownEntry .tex "statement"),
      ("selected Markdown selected by preference",
        selectedMarkup?.any fun markup =>
          markup.language == .markdown &&
            markup.slot == "statement" &&
            hasSubstr markup.raw "Selected Markdown statement"),
      ("selected Markdown Nat.add data", selectedMarkdownRefs.contains `Nat.add),
      ("selected Markdown source page", entryHasSourcePage selectedMarkdownEntry "imported-paper" "12"),
      ("selected Markdown markdown badge", hasSubstr selectedMarkdownShell "bp_external_markup_badge_markdown"),
      ("selected Markdown tex badge", hasSubstr selectedMarkdownShell "bp_external_markup_badge_tex"),
      ("selected Markdown source preview", htmlHasSourcePreview selectedMarkdownShell "imported-paper" "p. 12"),
      ("selected Markdown rendered body", hasSubstr selectedMarkdownHtml "<h2>Selected Markdown statement</h2>"),
      ("selected Markdown did not render tex body", !hasSubstr selectedMarkdownHtml "thm:selected-markdown")
    ]
    let theorem22Checks : Array (String × Bool) := #[
      ("theorem 2.2 sole placed statement", isSolePlacedStatement showcaseFiles theorem22Entry),
      ("theorem 2.2 authored label", theorem22Entry.authoredLabel == "ImportedPaper:Theorem2.2"),
      ("theorem 2.2 Nat.add data", theorem22Refs.contains `Nat.add),
      ("theorem 2.2 source page", entryHasSourcePage theorem22Entry "imported-paper" "13")
    ]
    let definition23Checks : Array (String × Bool) := #[
      ("definition 2.3 sole placed statement", isSolePlacedStatement showcaseFiles definition23Entry),
      ("definition 2.3 kind", definition23Entry.kind == some .definition),
      ("definition 2.3 authored label", definition23Entry.authoredLabel == "ImportedPaper:Definition2.3"),
      ("definition 2.3 tex attachment", hasOriginal manifest definition23Entry .tex "statement"),
      ("definition 2.3 Nat.mul data", definition23Refs.contains `Nat.mul),
      ("definition 2.3 source page", entryHasSourcePage definition23Entry "imported-paper" "14"),
      ("definition 2.3 tex badge", hasSubstr definition23Shell "bp_external_markup_badge_tex"),
      ("definition 2.3 rendered tex", hasSubstr definition23Html "\\begin{definition}")
    ]
    let proposition24Checks : Array (String × Bool) := #[
      ("proposition 2.4 sole placed statement", isSolePlacedStatement showcaseFiles proposition24Entry),
      ("proposition 2.4 authored label", proposition24Entry.authoredLabel == "ImportedPaper:Proposition2.4"),
      ("proposition 2.4 markdown attachment", hasOriginal manifest proposition24Entry .markdown "statement"),
      ("proposition 2.4 Nat.add data", proposition24Refs.contains `Nat.add),
      ("proposition 2.4 Nat.mul data", proposition24Refs.contains `Nat.mul),
      ("proposition 2.4 source page 15", entryHasSourcePage proposition24Entry "imported-paper" "15"),
      ("proposition 2.4 source page 16", entryHasSourcePage proposition24Entry "imported-paper" "16"),
      ("proposition 2.4 source preview", htmlHasSourcePreview proposition24Shell "imported-paper" "pp. 15, 16"),
      ("proposition 2.4 statement use", proposition24Entry.statementUses.any (fun use => use.label == Name.mkSimple "ImportedPaper:Theorem2.1")),
      ("proposition 2.4 use preview key",
        (index.panels proposition24Entry.label).uses.any (fun entry =>
          entry.label == Name.mkSimple "ImportedPaper:Theorem2.1" &&
            entry.previewKey == theorem21PreviewKey)),
      ("proposition 2.4 rendered markdown", hasSubstr proposition24Html "<h3>Proposition 2.4</h3>")
    ]
    let rewriteChecks : Array (String × Bool) := #[
      ("rewrite entry is block", rewriteEntry.targetKind == .block),
      ("rewrite authored label", rewriteEntry.authoredLabel == "showcase.native.rewrite"),
      ("rewrite markdown attachment", hasOriginal manifest rewriteEntry .markdown "statement"),
      ("rewrite Nat.add data", rewriteRefs.contains `Nat.add),
      ("rewrite source page", entryHasSourcePage rewriteEntry "imported-paper" "17"),
      ("rewrite source preview", htmlHasSourcePreview showcaseHtml "imported-paper" "p. 17"),
      ("rewrite statement use", rewriteEntry.statementUses.any (fun use => use.label == Name.mkSimple "ImportedPaper:Theorem2.1")),
      ("rewrite use preview key",
        (index.panels rewriteEntry.label).uses.any (fun entry =>
          entry.label == Name.mkSimple "ImportedPaper:Theorem2.1" &&
            entry.previewKey == theorem21PreviewKey))
    ]
    pure <| failedCheckLabels <|
      narrativeChecks ++ nativeChecks ++ theorem21Checks ++ selectedMarkdownChecks ++ theorem22Checks ++
        definition23Checks ++ proposition24Checks ++ rewriteChecks

/-- info: #[] -/
#guard_msgs in
#eval
  withCapturedModel fun model => do
    let (_showcaseHtml, showcaseState) ←
      renderManualDocHtmlStringAndState extension_impls% externalMarkupShowcaseDoc
        (model := model)
    let showcaseFiles ←
      Informal.PreviewManifest.buildPreviewDataFiles extension_impls% (fun _ => pure ())
        (preparePreviewState showcaseState)
        ({ mode := .none } : Informal.ExternalMarkupRender.Config)
    let index := showcaseFiles.manifest.index
    let theorem21Label := Name.mkSimple "ImportedPaper:Theorem2.1"
    let proposition24Label := Name.mkSimple "ImportedPaper:Proposition2.4"
    let rewriteLabel := Name.mkSimple "showcase.native.rewrite"
    let theorem21Key := Informal.PreviewCache.statementKey theorem21Label
    let proposition24Key := Informal.PreviewCache.statementKey proposition24Label
    let rewriteKey := Informal.PreviewCache.statementKey rewriteLabel
    let some theorem21Entry := previewEntry? showcaseFiles.manifest theorem21Key
      | return #["missing theorem 2.1 no-render entry"]
    let some proposition24Entry := previewEntry? showcaseFiles.manifest proposition24Key
      | return #["missing proposition 2.4 no-render entry"]
    let some rewriteEntry := previewEntry? showcaseFiles.manifest rewriteKey
      | return #["missing native rewrite no-render entry"]
    let checks : Array (String × Bool) := #[
      ("theorem 2.1 sole placed statement", isSolePlacedStatement showcaseFiles theorem21Entry),
      ("proposition 2.4 sole placed statement", isSolePlacedStatement showcaseFiles proposition24Entry),
      ("unrendered attachments retained as metadata",
        hasOriginal showcaseFiles.manifest theorem21Entry .markdown "statement" &&
          hasOriginal showcaseFiles.manifest proposition24Entry .markdown "statement"),
      ("code-backed statements retain only their code previews",
        theorem21Entry.codeOnlyPreview && proposition24Entry.codeOnlyPreview &&
          #[theorem21Key, proposition24Key].all (fun key =>
            (showcaseFiles.htmlCache.findHtml? key).isNone)),
      ("theorem 2.1 keeps Lean keys",
        theorem21Entry.leanCodePreviewKeys.any (hasSubstr · "Nat.add") &&
          theorem21Entry.leanCodePreviewKeys.any (hasSubstr · "Nat.mul")),
      ("proposition 2.4 use preview retained",
        (index.panels proposition24Entry.label).uses.any (fun entry =>
          entry.label == theorem21Label &&
            entry.previewKey == Informal.PreviewKey.ofString? theorem21Key)),
      ("theorem 2.1 used-by preview retained",
        (index.panels theorem21Entry.label).usedBy.any (fun entry =>
          entry.label == proposition24Label &&
            entry.previewKey == Informal.PreviewKey.ofString? proposition24Key)),
      ("native rewrite external use preview retained",
        (index.panels rewriteEntry.label).uses.any (fun entry =>
          entry.label == theorem21Label &&
            entry.previewKey == Informal.PreviewKey.ofString? theorem21Key))
    ]
    pure <| failedCheckLabels checks

/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let state := Informal.Environment.informalExt.getState (← getEnv)
    let some node := state.inventory.get? (Name.mkSimple "external.markup")
      | pure false
    let some unlabeledAnchor := state.inventory.get? (Name.mkSimple "external.unlabeled.anchor")
      | pure false
    let some witness := state.inventory.get? (Name.mkSimple "external.witness")
      | pure false
    let some multi := state.inventory.get? (Name.mkSimple "external.multi")
      | pure false
    let nodeMarkup := node.originals
    let witnessMarkup := witness.originals
    let multiMarkup := multi.originals
    let texStatement := externalMarkupRaw? nodeMarkup .tex "statement" |>.getD ""
    let mdProof := externalMarkupRaw? nodeMarkup .markdown "proof" |>.getD ""
    let witnessSource := externalMarkupRaw? witnessMarkup .tex Informal.Data.defaultExternalMarkupSlot |>.getD ""
    let multiTex := externalMarkupRaw? multiMarkup .tex "statement" |>.getD ""
    let multiMd := externalMarkupRaw? multiMarkup .markdown "statement" |>.getD ""
    let some loc := externalMarkupLocation? nodeMarkup .tex "statement"
      | pure false
    pure <|
      node.kind == .theorem &&
      (node.proseView `blueprintFixtures `verso `statement).isSome &&
      hasSubstr texStatement "\\begin{theorem}" &&
      hasSubstr texStatement "\\label{thm:external-markup}" &&
      hasSubstr mdProof "Imported **Markdown** proof witness." &&
      loc.path == "imports/source.tex" &&
      loc.range.start.line == 4 &&
      loc.range.start.character == 2 &&
      loc.range.«end».line == 8 &&
      loc.range.«end».character == 0 &&
      unlabeledAnchor.kind == .theorem &&
      (unlabeledAnchor.proseView `blueprintFixtures `verso `statement).isSome &&
      unlabeledAnchor.originals.isEmpty && witness.sources.isEmpty && multi.sources.isEmpty &&
      (witness.proseView `blueprintFixtures `verso `statement).isNone &&
      (witness.proseView `blueprintFixtures `verso `proof).isNone &&
      hasSubstr witnessSource "\\begin{theorem}" &&
      hasSubstr witnessSource "\\label{thm:external-witness}" &&
      (multi.proseView `blueprintFixtures `verso `statement).isNone &&
      (multi.proseView `blueprintFixtures `verso `proof).isNone &&
      hasSubstr multiTex "TeX statement witness." &&
      hasSubstr multiMd "Markdown statement witness."

/-- info: true -/
#guard_msgs in
#eval
  withCapturedModel fun model => do
    let (externalOut, externalState) ← renderManualDocHtmlStringAndState extension_impls% externalMarkupDoc (model := model)
    let unlabeledOut ← renderManualDocHtmlString extension_impls% unlabeledExternalMarkupDoc (model := model)
    let witnessOut ← renderManualDocHtmlString extension_impls% externalMarkupWitnessDoc (model := model)
    let multiOut ← renderManualDocHtmlString extension_impls% externalMarkupMultiLanguageDoc (model := model)
    let summaryOut ← renderManualDocHtmlString extension_impls% externalMarkupSummaryDisplayDoc (model := model)
    let sourceOut ← renderManualDocHtmlString extension_impls% externalMarkupSourceDisplayDoc (model := model)
    let some anchors := externalState.getDomainObject? TraversalIndex.ExternalMarkup.domainName
        (Name.mkSimple "external.markup").toString | return false
    let externalFiles ← Informal.PreviewManifest.buildPreviewDataFiles extension_impls% (fun _ => pure ())
      (preparePreviewState externalState)
    let externalBlockKey := Informal.PreviewCache.statementKey (Name.mkSimple "external.markup")
    let externalMarkupOnlyKey := Informal.PreviewManifest.externalMarkupEntryKey (Name.mkSimple "external.markup")
    let some externalBlockEntry := externalFiles.manifest.previews.find? (fun entry => entry.key == externalBlockKey)
      | return false
    let (_witnessOut, witnessState) ← renderManualDocHtmlStringAndState extension_impls% externalMarkupWitnessDoc (model := model)
    let preparedWitnessState := preparePreviewState witnessState
    let witnessFiles ← Informal.PreviewManifest.buildPreviewDataFiles extension_impls% (fun _ => pure ()) preparedWitnessState
    let witnessFilesNoRender ← Informal.PreviewManifest.buildPreviewDataFiles extension_impls% (fun _ => pure ()) preparedWitnessState
      ({ mode := .none } : Informal.ExternalMarkupRender.Config)
    let witnessFilesNoNotice ← Informal.PreviewManifest.buildPreviewDataFiles extension_impls% (fun _ => pure ()) preparedWitnessState
      ({ showSourceNotice := false } : Informal.ExternalMarkupRender.Config)
    let witnessKey := Informal.PreviewManifest.externalMarkupEntryKey (Name.mkSimple "external.witness")
    let some witnessEntry := witnessFiles.manifest.previews.find? (fun entry => entry.key == witnessKey)
      | return false
    -- Captured source-only nodes retain their semantics without inventing a
    -- document number or structured numbered heading.
    unless witnessEntry.title == "external.witness" && witnessEntry.displayCaption.isNone &&
        witnessEntry.displayLabel.isNone && witnessEntry.kind.isSome do
      throw <| IO.userError s!"Source-only preview invented a numbered heading: {toJson witnessEntry}"
    let some witnessMetadata := witnessFilesNoRender.manifest.findEntry? witnessKey
      | return false
    let some witnessHtml := witnessFiles.htmlCache.findHtml? witnessKey
      | return false
    let some witnessHtmlNoNotice := witnessFilesNoNotice.htmlCache.findHtml? witnessKey
      | return false
    let (_markdownOut, markdownState) ← renderManualDocHtmlStringAndState extension_impls% externalMarkdownWitnessDoc (model := model)
    let markdownFiles ← Informal.PreviewManifest.buildPreviewDataFiles extension_impls% (fun _ => pure ())
      (preparePreviewState markdownState)
    let markdownKey := Informal.PreviewManifest.externalMarkupEntryKey (Name.mkSimple "external.markdown.witness")
    let some markdownHtml := markdownFiles.htmlCache.findHtml? markdownKey
      | return false
    let (_bodylessOut, bodylessState) ← renderManualDocHtmlStringAndState extension_impls% externalBodylessLeanWitnessDoc (model := model)
    let bodylessFiles ← Informal.PreviewManifest.buildPreviewDataFiles extension_impls% (fun _ => pure ())
      (preparePreviewState bodylessState)
    let bodylessKey := Informal.PreviewCache.statementKey (Name.mkSimple "external.bodyless.lean")
    let some bodylessEntry := bodylessFiles.manifest.previews.find? (fun entry => entry.key == bodylessKey)
      | return false
    let some bodylessHtml := bodylessFiles.htmlCache.findHtml? bodylessKey
      | return false
    let bodylessShell ← renderCachedStatement bodylessFiles bodylessEntry
    let (_punctuationOut, punctuationState) ←
      renderManualDocHtmlStringAndState extension_impls% externalPunctuationBodylessLeanWitnessDoc (model := model)
    let punctuationFiles ←
      Informal.PreviewManifest.buildPreviewDataFiles extension_impls% (fun _ => pure ())
        (preparePreviewState punctuationState)
    let punctuationLabel := Name.mkSimple "Chapter4:Theorem4.2.1"
    let punctuationKey := Informal.PreviewCache.statementKey punctuationLabel
    let some punctuationEntry := punctuationFiles.manifest.previews.find? (fun entry => entry.key == punctuationKey)
      | return false
    let bodylessExternalRefs : Array Name :=
      match bodylessEntry.codeData with
      | some code => code.externalDecls.map (·.canonical)
      | _ => #[]
    let punctuationExternalRefs : Array Name :=
      match punctuationEntry.codeData with
      | some code => code.externalDecls.map (·.canonical)
      | _ => #[]
    let (_sourcedWitnessOut, sourcedWitnessState) ← renderManualDocHtmlStringAndState extension_impls% sourcedExternalMarkupWitnessDoc (model := model)
    let sourcedWitnessFiles ← Informal.PreviewManifest.buildPreviewDataFiles extension_impls% (fun _ => pure ())
      (preparePreviewState sourcedWitnessState)
    let sourcedWitnessKey :=
      Informal.PreviewCache.statementKey (Name.mkSimple "external.sourced.witness")
    let some sourcedWitnessEntry :=
        sourcedWitnessFiles.manifest.previews.find? (fun entry => entry.key == sourcedWitnessKey)
      | return false
    let some sourcedWitnessHtml := sourcedWitnessFiles.htmlCache.findHtml? sourcedWitnessKey
      | return false
    let sourcedWitnessShell ← renderCachedStatement sourcedWitnessFiles sourcedWitnessEntry
    pure <|
      !anchors.ids.isEmpty && anchors.data == toJson
        (#[{ label := .mkSimple "external.markup", key := ⟨.tex, "statement"⟩, supplies? := some `statement },
          { label := .mkSimple "external.markup", key := ⟨.markdown, "proof"⟩ }] : Array ExternalMarkupBlockData) &&
      (originals externalFiles.manifest externalBlockEntry).size == 2 &&
      !externalFiles.manifest.previews.any (fun entry => entry.key == externalMarkupOnlyKey) &&
      entryIsExternalMarkup witnessEntry &&
      witnessEntry.label == Name.mkSimple "external.witness" &&
      witnessEntry.authoredLabel == "external.witness" &&
      (originals witnessFiles.manifest witnessEntry).size == 1 &&
      hasSubstr witnessHtml "bp_external_markup_notice" &&
      hasSubstr witnessHtml "Rendered from external TeX source" &&
      hasSubstr witnessHtml "bp_extra_slot_markup" &&
      hasSubstr witnessHtml "bp_external_markup_badge_tex" &&
      hasSubstr witnessHtml "bp_external_markup_badge_prefix" &&
      hasSubstr witnessHtml "External TeX source markup attached" &&
      hasSubstr witnessHtml "\\begin{theorem}" &&
      entryIsExternalMarkup witnessMetadata &&
      hasOriginal witnessFilesNoRender.manifest witnessMetadata .tex Informal.Data.defaultExternalMarkupSlot &&
      !witnessMetadata.defaultPreview &&
      (witnessFilesNoRender.htmlCache.findHtml? witnessKey).isNone &&
      !hasSubstr witnessHtmlNoNotice "bp_external_markup_notice" &&
      hasSubstr witnessHtmlNoNotice "\\begin{theorem}" &&
      hasSubstr markdownHtml "bp_external_markdown_body" &&
      hasSubstr markdownHtml "bp_external_markup_badge_markdown" &&
      hasSubstr markdownHtml "<h1>Markdown witness</h1>" &&
      hasSubstr markdownHtml "<strong>source</strong>" &&
      hasSubstr markdownHtml "<li>Review imported source</li>" &&
      hasSubstr markdownHtml "<blockquote>" &&
      hasSubstr markdownHtml "<table>" &&
      hasSubstr markdownHtml "<pre><code>#check Nat.add" &&
      hasSubstr markdownHtml "&lt;span&gt;raw HTML stays text&lt;/span&gt;" &&
      hasSubstr markdownHtml "For every <code class=\"bp_math inline\" data-bp-tex-prelude-id=\"default\">n</code>" &&
      isSolePlacedStatement bodylessFiles bodylessEntry &&
      hasOriginal bodylessFiles.manifest bodylessEntry .markdown "statement" &&
      bodylessEntry.authoredLabel == "external.bodyless.lean" &&
      bodylessEntry.leanCodePreviewKeys.any (hasSubstr · "Nat.add") &&
      bodylessEntry.leanCodePreviewKeys.any (hasSubstr · "Nat.mul") &&
      bodylessExternalRefs.contains `Nat.add &&
      bodylessExternalRefs.contains `Nat.mul &&
      isSolePlacedStatement punctuationFiles punctuationEntry &&
      hasOriginal punctuationFiles.manifest punctuationEntry .markdown "statement" &&
      punctuationEntry.label == punctuationLabel &&
      punctuationEntry.authoredLabel == "Chapter4:Theorem4.2.1" &&
      punctuationEntry.leanCodePreviewKeys.any (hasSubstr · "Nat.add") &&
      punctuationExternalRefs.contains `Nat.add &&
      bodylessEntry.leanCodePreviewKeys.any (hasSubstr · "Nat.add") &&
      bodylessEntry.leanCodePreviewKeys.any (hasSubstr · "Nat.mul") &&
      hasSubstr bodylessHtml "Bodyless Lean-backed witness" &&
      hasSubstr bodylessShell "bp_external_markup_badge_markdown" &&
      isSolePlacedStatement sourcedWitnessFiles sourcedWitnessEntry &&
      (originals sourcedWitnessFiles.manifest sourcedWitnessEntry).size == 1 &&
      sourcedWitnessEntry.sources.any (fun sourceRef =>
        sourceRef.document == "external-paper" &&
          sourceRef.spans.size == 1 &&
          sourceRef.spans[0]!.page == some "7") &&
      hasSubstr sourcedWitnessHtml "Imported Markdown statement with source provenance." &&
      htmlHasSourcePreview sourcedWitnessShell "external-paper" "p. 7" &&
      hasSubstr externalOut "bp_extra_slot_markup" &&
      hasSubstr externalOut "bp_external_markup_badge_markdown" &&
      hasSubstr externalOut "bp_external_markup_badge_tex" &&
      hasSubstr externalOut "External Markdown source markup attached (proof)" &&
      hasSubstr externalOut "External TeX source markup attached (statement)" &&
      !hasSubstr externalOut "\\begin{theorem}" &&
      !hasSubstr externalOut "thm:external-markup" &&
      !hasSubstr externalOut "Imported **Markdown** proof witness" &&
      !hasSubstr unlabeledOut "bp_extra_slot_markup" &&
      !hasSubstr unlabeledOut "\\begin{theorem}" &&
      !hasSubstr unlabeledOut "unlabeled witness should stay hidden" &&
      !hasSubstr witnessOut "\\begin{theorem}" &&
      !hasSubstr witnessOut "thm:external-witness" &&
      !hasSubstr multiOut "TeX statement witness." &&
      !hasSubstr multiOut "Markdown statement witness." &&
      hasSubstr summaryOut "External Markdown markup (statement): imports/source.md:0:0-1:0" &&
      !hasSubstr summaryOut "Summary-only content should stay hidden" &&
      hasSubstr sourceOut "External Markdown markup (default)" &&
      hasSubstr sourceOut "&lt;raw &amp; source&gt;"

-- A rejected stored facet must not become an absent-facet markup fallback.
#eval withCapturedModel fun model => do
  let (_, state) ← renderManualDocHtmlStringAndState extension_impls% externalMarkupWitnessDoc
    (model := model)
  let label := Name.mkSimple "external.witness"
  let key := PreviewCache.statementKey label
  let errors ← IO.mkRef (#[] : Array String)
  let invalid := TraversalIndex.TraversalPreviews.saveData state key (Json.str "broken")
  let files ← PreviewManifest.buildPreviewDataFiles extension_impls%
    (fun message => errors.modify (·.push message)) (preparePreviewState invalid)
  unless (← errors.get).size == 1 &&
      (files.manifest.findEntry? key).isNone &&
      (files.manifest.findEntry? (PreviewManifest.externalMarkupEntryKey label)).isNone do
    throw <| IO.userError "Rejected facet was diagnosed twice or recreated through markup fallback"

-- End-to-end manifest privacy check: captured `sourceLocation` and `externalDecls`
-- provenance must never emit absolute host filesystem paths or `file:` URIs.
#eval withCapturedModel fun model => do
  let (_, state) ← renderManualDocHtmlStringAndState extension_impls% externalMarkupShowcaseDoc
    (model := model)
  let files ← PreviewManifest.buildPreviewDataFiles extension_impls%
    (fun _ => pure ()) (preparePreviewState state)
  let wsDir ← IO.currentDir
  let json := (toJson files.manifest).compress
  if hasSubstr json wsDir.toString || hasSubstr json "file://" then
    throw <| IO.userError s!"Generated manifest leaked host path or file URI: {wsDir}"
  for entry in files.manifest.previews do
    if let some loc := entry.sourceLocation.location then
      if Informal.SourcePath.isHostAbsoluteOrFileUri loc.path then
        throw <| IO.userError s!"Entry {entry.key} emitted non-relative sourceLocation.path: {loc.path}"
    if let some cd := entry.codeData then
      for decl in cd.externalDecls do
        if let some path := decl.provenance.sourcePath? then
          if Informal.SourcePath.isHostAbsoluteOrFileUri path then
            throw <| IO.userError s!"Decl {decl.canonical} emitted non-relative provenance path: {path}"

/-- error: External markup location path must be project-relative -/
#guard_msgs in
#docs (Manual) rejectedFileUriExternalMarkupDoc "Rejected External Markup" :=
:::::::
```md "rejected.file.uri" (slot := statement) (path := "file:///home/alice/doc.md") (start_line := 1) (start_character := 0) (end_line := 2) (end_character := 0)
Rejected body.
```
:::::::

-- Capture sees both chapters, but only the second one is in this site.
#docs (Manual) omittedOriginals "Omitted chapter" :=
:::::::
```md "bodyless" (slot := statement)
OMITTED statement.
```

:::theorem "proofonly"
The statement lives in this chapter.
:::

```md "proofonly"
OMITTED original.
```

```md "splitOriginal"
OMITTED preferred language.
```

```tex "splitOriginal" (slot := statement)
OMITTED preferred slot.
```
:::::::

#docs (Manual) includedOriginals "Included chapter" :=
:::::::
:::theorem "bodyless" (lean := "Nat.add_zero")
:::

:::proof "proofonly"
A proof on this site.
:::

:::theorem "splitOriginal"
:::

```tex "splitOriginal"
Included text.
```

See {bpref "bodyless"}[] and {bpref "proofonly"}[].
:::::::

#eval withCapturedModel fun model => do
  let (page, state) ← renderManualDocHtmlStringAndState extension_impls% includedOriginals model
  let files ← PreviewManifest.buildPreviewDataFiles extension_impls% (fun msg => throw <| IO.userError msg)
    (preparePreviewState state)
  let manifest := files.manifest
  let some proof := manifest.findNodeRow? "proofonly"
    | throw <| IO.userError "Missing proof-only node"
  unless proof.primaryKey == some (PreviewCache.proofKey `proofonly) && proof.reference?.isNone &&
      (manifest.findEntry? (PreviewManifest.externalMarkupEntryKey `proofonly)).isNone do
    throw <| IO.userError "An omitted original displaced the included proof"
  let some blank := manifest.findEntry? (PreviewCache.statementKey `bodyless)
    | throw <| IO.userError "Missing code-only statement"
  unless blank.codeOnlyPreview && !blank.sourceBackedPreview do
    throw <| IO.userError "An omitted original supplied a bodyless statement"
  let some split := manifest.findEntry? (PreviewCache.statementKey `splitOriginal)
    | throw <| IO.userError "Missing statement with a local original"
  let popup := (files.htmlCache.findHtml? split.key).getD ""
  unless split.sourceBackedPreview && page.contains "Included text." && popup.contains "Included text." &&
      !page.contains "OMITTED" && !popup.contains "OMITTED" do
    throw <| IO.userError "Cards and popups must choose among visited originals before applying preferences"
  unless proof.originals.size == 1 && (originals manifest blank).size == 1 &&
      (originals manifest split).size == 3 && hasOriginal manifest split .markdown "default" &&
      hasOriginal manifest split .tex "statement" do
    throw <| IO.userError "Node queries lost captured originals from the omitted chapter"

#docs (Manual) statementElsewhere "Statement in an omitted chapter" :=
:::::::
:::theorem "body.omitted"
The statement is elsewhere.
:::
:::::::

#docs (Manual) originalBodies "Cards with only an original" :=
:::::::
:::theorem "body.enclosed"
```md "body.enclosed" (slot := original)
ENCLOSED text and a formula:

$$x < y$$
```
:::

{blueprint_node "body.enclosed"}

:::theorem "body.hidden"
```md "body.hidden" (display := hidden)
HIDDEN text.
```
:::

{blueprint_node "body.hidden"}

:::theorem "body.outside"
:::

```md "body.outside" (display := hidden)
OUTSIDE text.
```

{blueprint_node "body.outside"}

:::theorem "body.nothing"
:::

{blueprint_node "body.nothing"}

:::theorem "body.prose"
Written prose.

```md "body.prose"
PROSE original.
```
:::

:::proof "body.prose"
```md "body.prose" (slot := original)
PROOF text.
```
:::

:::definition "body.proofonly" (lean := "Nat.add")
:::

:::proof "body.proofonly"
```md "body.proofonly"
ELSEWHERE text.
```
:::

:::theorem "body.blank"
:::

:::proof "body.blank"
```md "body.blank"
BLANK proof.
```
:::

:::proof "body.omitted"
```md "body.omitted" (slot := proof)
OMITTED proof.
```
:::

```md "body.proofslot" (slot := proof)
SLOT proof.
```
:::::::

set_option verso.blueprint.externalMarkup.display "hidden" in
#docs (Manual) originalsHiddenByOption "Originals hidden by the project" :=
:::::::
:::theorem "body.option"
```md "body.option"
OPTION text.
```
:::
:::::::

-- A card shows an original that belongs to its part when it has nothing else, unless the
-- author hides it. A popup shows a hidden one too.
#eval withCapturedModel fun model => do
  let build (doc : Doc.VersoDoc Genre.Manual) := do
    let (page, state) ← renderManualDocHtmlStringAndState extension_impls% doc model
    let files ← PreviewManifest.buildPreviewDataFiles extension_impls% (fun msg => throw <| IO.userError msg)
      (preparePreviewState state)
    return (page, files)
  let (page, files) ← build originalBodies
  let popup (files : PreviewManifest.Files) (key : String) := (files.htmlCache.findHtml? key).getD ""
  let statement (label : String) := PreviewCache.statementKey (.mkSimple label)
  let proof (label : String) := PreviewCache.proofKey (.mkSimple label)
  -- Where each text shows on the page, with one card and one placement for the first two.
  for (text, count) in [("ENCLOSED", 2), ("HIDDEN", 0), ("OUTSIDE", 0), ("PROSE", 0), ("PROOF", 1), ("ELSEWHERE", 1)] do
    unless countSubstr page text == count do
      throw <| IO.userError s!"{text} shows {countSubstr page text} times on the page, not {count}"
  for (key, text) in [(statement "body.enclosed", "ENCLOSED"), (statement "body.hidden", "HIDDEN"),
      (statement "body.outside", "OUTSIDE"),
      (proof "body.prose", "PROOF"), (proof "body.proofonly", "ELSEWHERE")] do
    unless (popup files key).contains text do throw <| IO.userError s!"The popup {key} lost {text}"
  for key in [statement "body.prose", statement "body.proofonly"] do
    if ["PROSE", "PROOF", "ELSEWHERE"].any fun text => (popup files key).contains text then
      throw <| IO.userError s!"The popup {key} shows another part's original, or one beside its prose"
  unless countSubstr page "has no cached content" == 1 do
    throw <| IO.userError "Only a placement of a node without any content reports an error"
  -- The external-markup fallback also selects by part. An attached Lean declaration
  -- would make the empty statement a code preview and skip this fallback.
  for (label, text) in [("body.blank", "BLANK proof."), ("body.omitted", "OMITTED proof.")] do
    let some node := files.manifest.findNodeRow? label
      | throw <| IO.userError s!"Missing node {label}"
    unless node.primaryKey == some (proof label) && (popup files (proof label)).contains text &&
        (files.manifest.findEntry? (PreviewManifest.externalMarkupEntryKey node.label)).isNone do
      throw <| IO.userError s!"A statement preview displaced the proof of {label}"
  let some proofSlot := files.manifest.findNodeRow? "body.proofslot"
    | throw <| IO.userError "Lost a standalone proof attachment"
  unless proofSlot.originals.size == 1 &&
      !(popup files (PreviewManifest.externalMarkupEntryKey proofSlot.label)).contains "SLOT proof." do
    throw <| IO.userError "Keep the attachment without showing its proof as the statement"
  let formula := "<code class=\"bp_math display\" data-bp-tex-prelude-id=\"default\">x &lt; y</code>"
  unless countSubstr page formula == 2 && (popup files (statement "body.enclosed")).contains formula do
    throw <| IO.userError "A formula in an original must be typeset like the page's own"
  let notice := "bp_external_markup_notice\" role"
  unless countSubstr page notice == 0 && (popup files (statement "body.enclosed")).contains notice do
    throw <| IO.userError "Only a popup needs the notice: a card's header names the original"
  let (page, files) ← build originalsHiddenByOption
  unless !page.contains "OPTION" && (popup files (statement "body.option")).contains "OPTION" do
    throw <| IO.userError "A project that hides originals must keep them off its cards"

end Verso.VersoBlueprintTests.BlueprintExternalMarkup
