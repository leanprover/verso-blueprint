/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint
import VersoBlueprint.PreviewManifest
import VersoBlueprintTests.Blueprint.Support
import VersoManual

open Lean
open Verso Genre Manual
open Informal
open Verso.VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintSource

private def sourcedLabel : Name := Name.mkSimple "source.lemma"
private def secondSourcedLabel : Name := Name.mkSimple "source.second"

private def sourceRefHasPage (document page : String) (sourceRef : Informal.Source.Ref) : Bool :=
  sourceRef.document == document && sourceRef.spans.any (fun span => span.page == some page)

private def sourceRefHasAnchor (document anchor : String) (sourceRef : Informal.Source.Ref) : Bool :=
  sourceRef.document == document && sourceRef.spans.any (fun span => span.anchor == some anchor)

private def entryHasSourcePage
    (document page : String) (entry : Informal.PreviewManifest.Entry) : Bool :=
  entry.hasSourceDocument document && entry.sources.any (sourceRefHasPage document page)

private def entryOptionHasSourcePage
    (document page : String) (entry? : Option Informal.PreviewManifest.Entry) : Bool :=
  entry?.any fun entry => entryHasSourcePage document page entry

private def entryHasSourceAnchor
    (document anchor : String) (entry : Informal.PreviewManifest.Entry) : Bool :=
  entry.hasSourceDocument document && entry.sources.any (sourceRefHasAnchor document anchor)

private def entryOptionHasSourceAnchor
    (document anchor : String) (entry? : Option Informal.PreviewManifest.Entry) : Bool :=
  entry?.any fun entry => entryHasSourceAnchor document anchor entry

private def sourceRefHasRepresentationTheorySpan (sourceRef : Informal.Source.Ref) : Bool :=
  sourceRef.document == "paper" &&
    sourceRef.spans.any fun span =>
      let boxXMax := (span.pdf.bind (·.box)).map (·.xMax)
      span.page == some "12" &&
        span.anchor == some "lem:representation" &&
        span.citation == some "Lemma 4.2" &&
        span.text.map (·.path) == some "source/pages/page-12.md" &&
        span.text.map (·.startLine) == some 41 &&
        span.text.map (·.endLine) == some 45 &&
        span.pdf.map (·.path) == some "source/pages/page-12.pdf" &&
        span.pdf.bind (·.image) == some "source/pages/images/page-12.png" &&
        boxXMax == some 980

#docs (Manual) sourceProvenanceDoc "Source Provenance" :=
:::::::
:::source_document "paper"
%%%
title := "Representation Theory"
kind := .pdf
pdf := "source/paper.pdf"
pageRoot := "source/pages"
imageRoot := "source/pages/images"
%%%
:::

:::source_document "notes"
%%%
title := "Lecture Notes"
kind := .text
pageRoot := "source/notes"
%%%
:::

:::lemma_ "source.lemma" (lean := "Nat.add")
%%%
source := {
  document := "paper"
  spans := #[
    {
      page := "12"
      anchor := "lem:representation"
      citation := "Lemma 4.2"
      text := some {
        path := "source/pages/page-12.md"
        startLine := 41
        endLine := 45
      }
      pdf := some {
        path := "source/pages/page-12.pdf"
        image := "source/pages/images/page-12.png"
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
    }
  ]
}
%%%

A sourced statement.
:::

:::lemma_ "source.second" (lean := "Nat.add")
%%%
source := {
  document := "notes"
  spans := #[
    {
      anchor := "itm:addition-right-identity"
      citation := "Lemma 2.1(1)"
      text := some {
        path := "source/notes/addition.tex"
        startLine := 1
        endLine := 3
      }
    }
  ]
}
%%%

A second sourced statement using the same Lean declaration.
:::
:::::::

#docs (Manual) missingSourceProvenanceDoc "Missing Source Provenance" :=
:::::::
:::lemma_ "source.missing"
%%%
source := {
  document := "missing-paper"
  spans := #[
    {
      page := "1"
      pdf := some { path := "source/pages/missing-1.pdf" }
    }
  ]
}
%%%

This source document is intentionally not declared.
:::
:::::::

#docs (Manual) conflictingSourceDocumentDoc "Conflicting Source Document" :=
:::::::
:::source_document "paper"
%%%
title := "Representation Theory"
kind := .pdf
pdf := "source/paper.pdf"
%%%
:::

:::source_document "paper"
%%%
title := "Different Metadata"
kind := .pdf
pdf := "source/other-paper.pdf"
%%%
:::
:::::::

/--
error: Source document 'paper' has unexpected body content; source_document directives accept exactly one metadata block and no visible body
-/
#guard_msgs in
#docs (Manual) sourceDocumentBodyDoc "Source Document Body" :=
:::::::
:::source_document "paper"
%%%
title := "Representation Theory"
kind := .pdf
pdf := "source/paper.pdf"
%%%

Source document declarations do not render visible body content.
:::
:::::::

/--
error: Source document 'paper' has an extra metadata block; source_document directives accept exactly one leading metadata block
-/
#guard_msgs in
#docs (Manual) sourceDocumentExtraMetadataDoc "Source Document Extra Metadata" :=
:::::::
:::source_document "paper"
%%%
title := "Representation Theory"
kind := .pdf
pdf := "source/paper.pdf"
%%%

%%%
title := "Duplicate Metadata"
%%%
:::
:::::::

/--
error: Label late_source has a metadata block after visible content; Blueprint source metadata must be the first block inside the directive
-/
#guard_msgs in
#docs (Manual) lateSourceMetadataDoc "Late Source Metadata" :=
:::::::
:::lemma_ "late_source"
Visible content comes first.

%%%
source := {
  document := "paper"
}
%%%
:::
:::::::

/--
error: Source document '' is invalid: source document id must be non-empty
---
error: Source document '' is invalid: PDF source documents require a pdf path
-/
#guard_msgs in
#docs (Manual) invalidSourceDocumentDoc "Invalid Source Document" :=
:::::::
:::source_document ""
%%%
title := "Invalid"
kind := .pdf
%%%
:::
:::::::

/--
error: Label invalid_source has invalid source metadata: source metadata must include at least one source span
-/
#guard_msgs in
#docs (Manual) invalidSourceMetadataDoc "Invalid Source Metadata" :=
:::::::
:::lemma_ "invalid_source"
%%%
source := {
  document := "paper"
}
%%%

Invalid source metadata.
:::
:::::::

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let documentErrors :=
      Informal.Source.Document.validationErrors
        ({ id := "", kind := .pdf } : Informal.Source.Document)
    let refErrors :=
      Informal.Source.Ref.validationErrors
        ({ document := "paper" } : Informal.Source.Ref)
    let expectedDocumentErrors : Array Informal.Source.ValidationError := #[
      .emptyField "source document id",
      .pdfDocumentMissingPath
    ]
    let expectedRefErrors : Array Informal.Source.ValidationError := #[.refMissingSpan]
    documentErrors == expectedDocumentErrors && refErrors == expectedRefErrors

private def checkSpanValidation (name : String) (span : Informal.Source.Span)
    (expected : Array Informal.Source.ValidationError) : IO Unit := do
  let actual := span.validationErrors
  unless actual == expected do
    throw <| IO.userError s!"{name}: expected {repr expected}, got {repr actual}"

#guard_msgs in
#eval show IO Unit from do
  let text : Informal.Source.TextRange := { path := "source.tex", startLine := 1, endLine := 3 }
  let cases : Array (String × Informal.Source.Span × Array Informal.Source.ValidationError) := #[
    ("empty span", {}, #[.spanMissingLocation]),
    ("citation only", { citation := "Lemma 2.1(1)" }, #[.spanMissingLocation]),
    ("page only", { page := "12" }, #[]),
    ("anchor only", { anchor := "itm:addition-right-identity" }, #[]),
    ("text only", { text := some text }, #[]),
    ("PDF only", { pdf := some { path := "source.pdf" } }, #[]),
    ("anchored text", {
      anchor := "itm:addition-right-identity"
      citation := "Lemma 2.1(1)"
      text := some text
    }, #[])
  ]
  for (name, span, expected) in cases do
    checkSpanValidation name span expected
  -- A blank optional field is invalid even when another field supplies a location.
  for blank in #["", " \t\n "] do
    let fields : Array (String × Informal.Source.Span) := #[
      ("page", { page := some blank }),
      ("anchor", { anchor := some blank }),
      ("citation", { citation := some blank })
    ]
    for (field, span) in fields do
      let emptyField := Informal.Source.ValidationError.emptyField s!"source span {field}"
      checkSpanValidation s!"blank {field} ({repr blank})" span #[emptyField, .spanMissingLocation]
      checkSpanValidation s!"blank {field} with text ({repr blank})"
        { span with text := some text } #[emptyField]

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let sharedCitation := "Lemma 2.1(1)"
    let paperSource : Informal.Source.Ref := {
      document := "paper"
      spans := #[{ page := "12", citation := sharedCitation }]
    }
    let notesSource : Informal.Source.Ref := {
      document := "notes"
      spans := #[{ anchor := "itm:addition-right-identity", citation := sharedCitation }]
    }
    let uncitedSource : Informal.Source.Ref := {
      document := "paper"
      spans := #[{ page := "12" }]
    }
    let ambiguousSource : Informal.Source.Ref := {
      document := "paper"
      spans := #[
        { page := "12", citation := sharedCitation },
        { page := "13", citation := "Lemma 2.1(2)" }
      ]
    }
    let singleHtml? :=
      (Informal.renderSourceHeaderExtra? #[paperSource]).map (·.html.render)
    let multipleHtml? :=
      (Informal.renderSourceHeaderExtra? #[paperSource, notesSource]).map (·.html.render)
    let uncitedHtml? :=
      (Informal.renderSourceHeaderExtra? #[uncitedSource]).map (·.html.render)
    let ambiguousHtml? :=
      (Informal.renderSourceHeaderExtra? #[ambiguousSource]).map (·.html.render)
    singleHtml?.any (hasSubstr · s!"source: {sharedCitation}") &&
      multipleHtml?.any (hasSubstr · "sources 2") &&
      !multipleHtml?.any (hasSubstr · s!"source: {sharedCitation}") &&
      uncitedHtml?.any (hasSubstr · "source 1") &&
      !uncitedHtml?.any (hasSubstr · "source:") &&
      ambiguousHtml?.any (hasSubstr · "source 1") &&
      !ambiguousHtml?.any (hasSubstr · "source:")

-- A popup's one-line header names its document by registered title ("Source · Lecture
-- Notes"), keeping the id only in the tooltip; the spans follow with no card around
-- them, and a text span links to its lines when the document has a pinned URL. With
-- several documents, the header counts them and each is named above its spans.
#eval show IO Unit from do
  let notes : Informal.Source.Document := {
    id := "notes", title := "Lecture Notes", kind := .text
    textRoot := some "notes", textUrl := some "https://github.com/owner/notes/blob/abc123" }
  let untitled : Informal.Source.Document := { id := "untitled", kind := .text }
  let span : Informal.Source.Span := { text := some { path := "src/Main.lean", startLine := 14, endLine := 17 } }
  let some linked := Informal.renderSourceHeaderExtra? #[{ document := "notes", spans := #[span] }] #[notes]
    | throw <| IO.userError "source chip missing"
  let linked := linked.html.render
  unless hasSubstr linked "data-bp-template-preview-eyebrow=\"Source\"" &&
      hasSubstr linked "data-bp-preview-title=\"Lecture Notes\"" &&
      !hasSubstr linked "bp_source_ref_panel_document" && !hasSubstr linked "<code>notes</code>" &&
      hasSubstr linked "title=\"Source document notes\"" &&
      hasSubstr linked "href=\"https://github.com/owner/notes/blob/abc123/src/Main.lean#L14-L17\"" &&
      hasSubstr linked ">src/Main.lean:14-17</a>" do
    throw <| IO.userError s!"titled document with a pinned URL rendered wrongly: {linked}"
  let some plain := Informal.renderSourceHeaderExtra? #[{ document := "untitled", spans := #[span] }] #[untitled]
    | throw <| IO.userError "source chip missing"
  let plain := plain.html.render
  unless hasSubstr plain "data-bp-preview-title=\"untitled\"" && hasSubstr plain "text src/Main.lean:14-17" &&
      !hasSubstr plain "<a href" do
    throw <| IO.userError s!"untitled document without a pinned URL rendered wrongly: {plain}"
  let some both := Informal.renderSourceHeaderExtra?
      #[{ document := "notes", spans := #[span] }, { document := "untitled", spans := #[span] }] #[notes, untitled]
    | throw <| IO.userError "source chip missing"
  let both := both.html.render
  unless hasSubstr both "data-bp-template-preview-eyebrow=\"Sources · 2\"" &&
      hasSubstr both "data-bp-preview-title>" &&
      hasSubstr both "<div class=\"bp_source_ref_panel_document\">Lecture Notes</div>" &&
      hasSubstr both "<code>untitled</code>" do
    throw <| IO.userError s!"two documents rendered wrongly: {both}"
  unless ({ path := "a.lean", startLine := 3, endLine := 3 } : Informal.Source.TextRange).url "https://x/" ==
      "https://x/a.lean#L3" do
    throw <| IO.userError "single-line text URL is wrong"

#eval show IO Unit from do
  let cited : Informal.Source.Span := { page := "12", citation := "Lemma 2.1(1)" }
  let uncited : Informal.Source.Span := { page := "13" }
  let cases : Array (String × Array Informal.Source.Span × String) := #[
    ("partially cited", #[cited, uncited], "source 1"),
    ("uncited first", #[uncited, cited], "source 1"),
    ("blank citation", #[cited, { uncited with citation := some "  " }], "source 1"),
    ("same citation across pages", #[cited, { uncited with citation := cited.citation }],
      "source: Lemma 2.1(1)"),
    ("trimmed citation", #[cited, { uncited with citation := some " Lemma 2.1(1) " }],
      "source: Lemma 2.1(1)")
  ]
  for (name, spans, expected) in cases do
    let some extra := Informal.renderSourceHeaderExtra? #[{ document := "paper", spans }]
      | throw <| IO.userError s!"{name}: source chip missing"
    let html := extra.html.render
    unless hasSubstr html s!">{expected}<" && hasSubstr html "page 12" && hasSubstr html "page 13" do
      throw <| IO.userError s!"{name}: wrong summary or a recorded region was lost"

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let (html, st) ← renderManualDocHtmlStringAndState extension_impls% sourceProvenanceDoc (model := model)
    let sourceDocument? := Informal.TraversalIndex.SourceDocuments.data? st "paper"
    let .ok (some sourcedLabelFacet) := RenderingResolution.facetByKey? st (PreviewCache.statementKey sourcedLabel)
      | return false
    let sourceRef? := sourcedLabelFacet.preview.sourceRef
    let .ok (some secondSourcedLabelFacet) := RenderingResolution.facetByKey? st (PreviewCache.statementKey secondSourcedLabel)
      | return false
    let secondSourceRef? := secondSourcedLabelFacet.preview.sourceRef
    let storageOk :=
      match sourceDocument?, sourceRef?, secondSourceRef? with
      | some sourceDocument, some sourceRef, some secondSourceRef =>
          sourceDocument.id == "paper" &&
            sourceDocument.title == "Representation Theory" &&
            sourceDocument.kind == .pdf &&
            sourceDocument.pdf == some "source/paper.pdf" &&
            sourceDocument.pageRoot == some "source/pages" &&
            sourceDocument.imageRoot == some "source/pages/images" &&
            sourceRefHasRepresentationTheorySpan sourceRef &&
            sourceRefHasAnchor "notes" "itm:addition-right-identity" secondSourceRef &&
            secondSourceRef.spans.any (fun span =>
              span.page.isNone && span.citation == some "Lemma 2.1(1)")
      | _, _, _ => false
    pure <|
      hasSubstr html "A sourced statement." &&
      !hasSubstr html "source/paper.pdf" &&
      storageOk

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let files ← buildManualPreviewDataFiles extension_impls% sourceProvenanceDoc (model := model)
    let entry? := files.manifest.previews.find? fun entry => entry.label == sourcedLabel
    let secondEntry? := files.manifest.previews.find? fun entry => entry.label == secondSourcedLabel
    let codeKey := Informal.TraversalIndex.LeanCodePreviews.lookupKey `Nat.add
    let codeEntry? := files.manifest.previews.find? fun entry => entry.key == codeKey
    let sourceDocument? := files.manifest.sourceDocument? "paper"
    let notesDocument? := files.manifest.sourceDocument? "notes"
    let entriesWithSource := files.manifest.entriesWithSource
    let paperEntries := files.manifest.entriesForSourceDocument "paper"
    let notesEntries := files.manifest.entriesForSourceDocument "notes"
    pure <|
      sourceDocument?.map (·.pdf) == some (some "source/paper.pdf") &&
      notesDocument?.map (·.kind) == some .text &&
      entriesWithSource.any (fun entry =>
        entry.label == sourcedLabel && entry.hasSourceDocument "paper") &&
      entriesWithSource.any (fun entry =>
        entry.label == secondSourcedLabel && entry.hasSourceDocument "notes") &&
      paperEntries.any (fun entry => entry.label == sourcedLabel) &&
      paperEntries.any (fun entry => entry.key == codeKey) &&
      notesEntries.any (fun entry => entry.label == secondSourcedLabel) &&
      notesEntries.any (fun entry => entry.key == codeKey) &&
      entry?.any (fun entry => entry.leanCodePreviewKeys.contains codeKey) &&
      secondEntry?.any (fun entry => entry.leanCodePreviewKeys.contains codeKey) &&
      codeEntry?.any (fun entry =>
        entry.targetKind == .leanDecl &&
          entry.sources.size == 2 &&
          entryHasSourcePage "paper" "12" entry &&
          entryHasSourceAnchor "notes" "itm:addition-right-identity" entry) &&
      entryOptionHasSourcePage "paper" "12" entry? &&
      entryOptionHasSourceAnchor "notes" "itm:addition-right-identity" secondEntry?

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let logged ← IO.mkRef #[]
    let _ ← traverseManualDocBlocksAndState extension_impls% conflictingSourceDocumentDoc
      (fun message => logged.modify (·.push message)) (model := model)
    let messages ← logged.get
    pure <|
      messages.any fun message =>
        hasSubstr message "Source document 'paper' was declared more than once with conflicting metadata"

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let logged ← IO.mkRef #[]
    let _files ← buildManualPreviewDataFiles extension_impls% missingSourceProvenanceDoc
      (fun message => logged.modify (·.push message)) (model := model)
    let messages ← logged.get
    pure <|
      messages.any fun message =>
        hasSubstr message "source ref for facet «source.missing»--statement references unknown source document 'missing-paper'"

end Verso.VersoBlueprintTests.BlueprintSource

-- Text paths and textRoot must be relative and stay inside their root.
#eval show IO Unit from do
  for path in #["/abs/main.lean", "../outside.lean", "src/../../outside.lean"] do
    let range : Informal.Source.TextRange := { path, startLine := 1, endLine := 1 }
    unless range.validationErrors == #[.pathNotRelative "source text path" path] do
      throw <| IO.userError s!"text path {path} was accepted"
  let document : Informal.Source.Document := { id := "notes", kind := .text, textRoot := some "../notes" }
  unless document.validationErrors == #[.pathNotRelative "source document textRoot" "../notes"] do
    throw <| IO.userError "a textRoot outside the project was accepted"
  let inside : Informal.Source.Document := { id := "notes", kind := .text, textRoot := some "vendor/notes" }
  unless inside.validationErrors.isEmpty do
    throw <| IO.userError "a relative textRoot was rejected"
