/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoManual
import VersoBlueprint.Informal.Block.Common
import VersoBlueprint.Informal.Block.Model
import VersoBlueprint.Informal.MetadataView
import VersoBlueprint.Lib.HoverRender

namespace Informal

open Verso.Output.Html

structure BlockKindRenderStyle where
  kindText : String
  showLabel : Bool := true
  kindCss : String
  wrapperCss : String
  headingCss : String
  captionCss : String
  labelCss : String
  contentCss : String

namespace BlockKindRenderStyle

def ofInProgressKind : Data.InProgressKind → BlockKindRenderStyle
  | .proof =>
    {
      kindText := "Proof"
      showLabel := false
      kindCss := "proof"
      wrapperCss := "proof_wrapper bp_kind_proof bp_style_proof"
      headingCss := "proof_heading"
      captionCss := "proof_caption"
      labelCss := "proof_label"
      contentCss := "proof_content"
    }
  | .statement nodeKind =>
    match nodeKind with
    | .definition =>
      {
        kindText := s!"{nodeKind}"
        kindCss := "definition"
        wrapperCss := "definition_thmwrapper theorem-style-definition bp_kind_definition bp_style_definition"
        headingCss := "definition_thmheading"
        captionCss := "definition_thmcaption"
        labelCss := "definition_thmlabel"
        contentCss := "definition_thmcontent"
      }
    | .proposition =>
      {
        kindText := s!"{nodeKind}"
        kindCss := "proposition"
        wrapperCss := "proposition_thmwrapper theorem-style-plain bp_kind_proposition bp_style_plain"
        headingCss := "proposition_thmheading"
        captionCss := "proposition_thmcaption"
        labelCss := "proposition_thmlabel"
        contentCss := "proposition_thmcontent"
      }
    | .theorem =>
      {
        kindText := s!"{nodeKind}"
        kindCss := "theorem"
        wrapperCss := "theorem_thmwrapper theorem-style-plain bp_kind_theorem bp_style_plain"
        headingCss := "theorem_thmheading"
        captionCss := "theorem_thmcaption"
        labelCss := "theorem_thmlabel"
        contentCss := "theorem_thmcontent"
      }
    | .lemma =>
      {
        kindText := s!"{nodeKind}"
        kindCss := "lemma"
        wrapperCss := "lemma_thmwrapper theorem-style-plain bp_kind_lemma bp_style_plain"
        headingCss := "lemma_thmheading"
        captionCss := "lemma_thmcaption"
        labelCss := "lemma_thmlabel"
        contentCss := "lemma_thmcontent"
      }
    | .corollary =>
      {
        kindText := s!"{nodeKind}"
        kindCss := "corollary"
        wrapperCss := "corollary_thmwrapper theorem-style-plain bp_kind_corollary bp_style_plain"
        headingCss := "corollary_thmheading"
        captionCss := "corollary_thmcaption"
        labelCss := "corollary_thmlabel"
        contentCss := "corollary_thmcontent"
      }

end BlockKindRenderStyle

private def blockKindRenderStyle (data : BlockData) : BlockKindRenderStyle :=
  BlockKindRenderStyle.ofInProgressKind (if data.isProof then .proof else .statement data.kind)

/-- Render the caption/label row shared by informal block shells. -/
def renderBlockTitleRow (style : BlockKindRenderStyle)
    (labelText numberText captionText : String) :
    Verso.Output.Html :=
  open Verso.Output.Html in
  let titleRowClass :=
    if style.showLabel then
      "bp_heading_title_row bp_heading_title_row_statement"
    else
      "bp_heading_title_row"
  let captionClass := s!"bp_caption bp_kind_{style.kindCss}_caption {style.captionCss}"
  let labelClass := s!"bp_label bp_kind_{style.kindCss}_label {style.labelCss}"
  {{
    <div class={{titleRowClass}}>
      <span class={{captionClass}} title={{labelText}}> {{.text captionText}} </span>
      {{ if style.showLabel then {{<span class={{labelClass}}> {{.text numberText}} </span>}} else .empty }}
    </div>
  }}

/-- Standard and custom Blueprint block header extra kinds. -/
inductive HeaderExtraKind where
  | source
  | group
  | uses
  | code
  | usedBy
  | markup
  | custom (key : Lean.Name)
deriving Repr, Inhabited, BEq

def HeaderExtraKind.defaultOrder : HeaderExtraKind → Nat
  | .source => 5
  | .group => 10
  | .uses => 20
  | .usedBy => 30
  | .markup => 35
  | .code => 40
  | .custom _ => 100

private def headerExtraCssSegment (raw : String) : String :=
  raw
    |>.replace "." "_"
    |>.replace ":" "_"
    |>.replace "/" "_"
    |>.replace " " "_"

def HeaderExtraKind.slotKey : HeaderExtraKind → String
  | .source => "source"
  | .group => "group"
  | .uses => "uses"
  | .code => "code"
  | .usedBy => "used_by"
  | .markup => "markup"
  | .custom key => s!"custom_{headerExtraCssSegment key.toString}"

def HeaderExtraKind.slotClass (kind : HeaderExtraKind) : String :=
  match kind with
  | .custom _ => s!"bp_extra_slot bp_extra_slot_custom bp_extra_slot_{kind.slotKey}"
  | _ => s!"bp_extra_slot bp_extra_slot_{kind.slotKey}"

/--
Rendered header content for a Blueprint block.

The block renderer owns layout and lifecycle-sensitive wrappers; callers provide
already-rendered content for standard extras or ordered project-specific extras.
-/
structure HeaderExtra where
  kind : HeaderExtraKind
  html : Verso.Output.Html
  order : Nat := kind.defaultOrder
  wrapperClass : String := ""

def HeaderExtra.ofHtml (kind : HeaderExtraKind) (html : Verso.Output.Html)
    (order : Nat := kind.defaultOrder) (wrapperClass : String := "") : HeaderExtra :=
  { kind, html, order, wrapperClass }

def HeaderExtra.source (html : Verso.Output.Html) : HeaderExtra :=
  HeaderExtra.ofHtml .source html

def HeaderExtra.group (html : Verso.Output.Html) : HeaderExtra :=
  HeaderExtra.ofHtml .group html

def HeaderExtra.uses (html : Verso.Output.Html) : HeaderExtra :=
  HeaderExtra.ofHtml .uses html

def HeaderExtra.code (html : Verso.Output.Html) : HeaderExtra :=
  HeaderExtra.ofHtml .code html

def HeaderExtra.usedBy (html : Verso.Output.Html) : HeaderExtra :=
  HeaderExtra.ofHtml .usedBy html

def HeaderExtra.markup (html : Verso.Output.Html) : HeaderExtra :=
  HeaderExtra.ofHtml .markup html

def HeaderExtra.custom (key : Lean.Name) (html : Verso.Output.Html)
    (order : Nat := HeaderExtraKind.defaultOrder (.custom key)) (wrapperClass : String := "") :
    HeaderExtra :=
  HeaderExtra.ofHtml (.custom key) html (order := order) (wrapperClass := wrapperClass)

/--
Standard Blueprint header extras plus a controlled extension point for
project-specific extras.
-/
structure HeaderExtras where
  source? : Option HeaderExtra := none
  group? : Option HeaderExtra := none
  uses? : Option HeaderExtra := none
  code? : Option HeaderExtra := none
  usedBy? : Option HeaderExtra := none
  markup? : Option HeaderExtra := none
  custom : Array HeaderExtra := #[]

/-- Choose the facet before constructing standard header extras. The uses control
belongs to both facets; the statement builder is never evaluated for a proof.
Callers may attach source/custom extras to the returned record explicitly. -/
def HeaderExtras.forFacet (isProof : Bool) (uses : HeaderExtra)
    (statementExtras : Unit → HeaderExtras) : HeaderExtras :=
  if isProof then { uses? := some uses }
  else { statementExtras () with uses? := some uses }

private def HeaderExtra.asStandard (kind : HeaderExtraKind) (extra : HeaderExtra) : HeaderExtra :=
  { extra with kind, order := kind.defaultOrder }

private def HeaderExtras.renderable (extras : HeaderExtras) : Array HeaderExtra :=
  let standard : Array HeaderExtra :=
    #[
      extras.source?.map (·.asStandard .source),
      extras.group?.map (·.asStandard .group),
      extras.uses?.map (·.asStandard .uses),
      extras.usedBy?.map (·.asStandard .usedBy),
      extras.markup?.map (·.asStandard .markup),
      extras.code?.map (·.asStandard .code)
    ].filterMap id
  (standard ++ extras.custom).qsort fun a b =>
    a.order < b.order || (a.order == b.order && a.kind.slotKey < b.kind.slotKey)

private def HeaderExtras.wrapperClass (extras : HeaderExtras) : String :=
  let classes := Id.run do
    let mut classes := #["bp_extras", "thm_header_extras"]
    if extras.source?.isSome then
      classes := classes.push "bp_extras_with_source"
    if extras.group?.isSome then
      classes := classes.push "bp_extras_with_group"
    if extras.uses?.isSome then
      classes := classes.push "bp_extras_with_uses"
    if extras.usedBy?.isSome then
      classes := classes.push "bp_extras_with_used_by"
    if extras.markup?.isSome then
      classes := classes.push "bp_extras_with_markup"
    if extras.code?.isSome then
      classes := classes.push "bp_extras_with_code"
    if !extras.custom.isEmpty then
      classes := classes.push "bp_extras_with_custom"
    return classes
  String.intercalate " " classes.toList

private def renderHeaderExtraSlot (extra : HeaderExtra) : Verso.Output.Html :=
  open Verso.Output.Html in
  let slotClass :=
    if extra.wrapperClass.isEmpty then
      extra.kind.slotClass
    else
      s!"{extra.kind.slotClass} {extra.wrapperClass}"
  {{<span class={{slotClass}}>{{extra.html}}</span>}}

def renderHeaderExtras (extras : HeaderExtras) : Verso.Output.Html :=
  open Verso.Output.Html in
  let renderable := extras.renderable
  if renderable.isEmpty then
    .empty
  else
    {{
      <div class={{extras.wrapperClass}}>
        {{renderable.map renderHeaderExtraSlot}}
      </div>
    }}

private def externalMarkupBadgeText : Data.ExternalMarkupLanguage → String
  | .markdown => "MD"
  | .tex => "TeX"

private def trimmedOptionalString (value? : Option String) : Option String := do
  let rawValue ← value?
  let value := rawValue.trimAscii.toString
  if value.isEmpty then none else some value

private def collectTrimmedUniqueBy {α : Type} (values : Array α)
    (value? : α → Option String) : Array String :=
  values.foldl
    (init := #[])
    fun collected item =>
      match trimmedOptionalString (value? item) with
      | some value => pushUnique collected value
      | none => collected

private def externalMarkupLanguages (markup : Array Data.ExternalMarkup) :
    Array Data.ExternalMarkupLanguage :=
  markup.foldl
    (init := #[])
    fun acc item =>
      if acc.any (fun current => decide (current = item.language)) then
        acc
      else
        acc.push item.language

private def externalMarkupSlotsFor
    (markup : Array Data.ExternalMarkup) (language : Data.ExternalMarkupLanguage) :
    Array String :=
  markup.foldl
    (init := #[])
    fun acc item =>
      if decide (item.language = language) then
        pushUnique acc item.slot
      else
        acc

private def externalMarkupBadgeTitle
    (language : Data.ExternalMarkupLanguage) (slots : Array String) : String :=
  let slotText :=
    if slots.isEmpty then
      ""
    else
      s!" ({String.intercalate ", " slots.toList})"
  s!"External {language.displayName} source markup attached{slotText}"

private def renderExternalMarkupBadge
    (language : Data.ExternalMarkupLanguage) (slots : Array String) :
    Verso.Output.Html :=
  let title := externalMarkupBadgeTitle language slots
  let cls := s!"bp_external_markup_badge bp_external_markup_badge_{language.key}"
  let slotAttr := String.intercalate "," slots.toList
  let prefixHtml :=
    Lean.Html.element "span"
      #[("class", "bp_external_markup_badge_prefix")]
      (.text "markup")
  let languageText :=
    Lean.Html.element "span"
      #[("class", "bp_external_markup_badge_language")]
      (.text (externalMarkupBadgeText language))
  Lean.Html.element "span"
    #[("class", cls),
      ("title", title),
      ("aria-label", title),
      ("data-bp-external-markup-language", language.key),
      ("data-bp-external-markup-slots", slotAttr)]
    (.seq #[prefixHtml, languageText])

def renderExternalMarkupBadges (markup : Array Data.ExternalMarkup) : Verso.Output.Html :=
  let languages := externalMarkupLanguages markup
  if languages.isEmpty then
    .empty
  else
    let badges := languages.map fun language =>
      renderExternalMarkupBadge language (externalMarkupSlotsFor markup language)
    Lean.Html.element "span"
      #[("class", "bp_external_markup_badges"),
        ("title", "External source markup attached")]
      (.seq badges)

def renderExternalMarkupHeaderExtra? (markup : Array Data.ExternalMarkup) :
    Option HeaderExtra :=
  if markup.isEmpty then
    none
  else
    some <| HeaderExtra.markup (renderExternalMarkupBadges markup)

private def renderMetadataItem (key : String) (value : Verso.Output.Html) (extraClass : String := "") :
    Verso.Output.Html :=
  open Verso.Output.Html in
  let itemClass :=
    if extraClass.isEmpty then
      "bp_metadata_item"
    else
      s!"bp_metadata_item {extraClass}"
  {{
    <span class={{itemClass}}>
      <span class="bp_metadata_key">{{.text key}}</span>
      {{value}}
    </span>
  }}

private def renderMetadataTextValue (value : String) : Verso.Output.Html :=
  {{<span class="bp_metadata_value">{{.text value}}</span>}}

private def renderMetadataLinkValue (href : String) (label : String) : Verso.Output.Html :=
  {{<a class="bp_metadata_link bp_metadata_value" href={{href}}>{{.text label}}</a>}}

private def renderMetadataCodeValue (value : Data.AuthorId) : Verso.Output.Html :=
  {{<span class="bp_metadata_value"><code>s!"{value}"</code></span>}}

private def renderMetadataCodeLinkValue (href : String) (value : Data.AuthorId) : Verso.Output.Html :=
  {{<a class="bp_metadata_link bp_metadata_value" href={{href}}><code>s!"{value}"</code></a>}}

private def sourceSpanPages (spans : Array Source.Span) : Array String :=
  collectTrimmedUniqueBy spans (·.page)

private def sourcePagesSummary (pages : Array String) : String :=
  match pages.toList with
  | [] => ""
  | [page] => s!"p. {page}"
  | _ => s!"pp. {String.intercalate ", " pages.toList}"

private def sourceTextRangeLabel (range : Source.TextRange) : String :=
  let lineSummary :=
    if range.startLine == range.endLine then
      s!"{range.startLine}"
    else
      s!"{range.startLine}-{range.endLine}"
  s!"{range.path}:{lineSummary}"

private def sourcePdfSpanSummary (span : Source.PdfSpan) : String :=
  match span.image with
  | Option.some image => s!"pdf {span.path}; image {image}"
  | Option.none => s!"pdf {span.path}"

private def pushOptionalSourceSummary (parts : Array String) (key : String)
    (value? : Option String) : Array String :=
  match trimmedOptionalString value? with
  | some value => parts.push s!"{key} {value}"
  | none => parts

/-- A span's parts in reading order. With its document's `textUrl?`, its text range
links to its lines. -/
private def sourceSpanParts (textUrl? : Option String) (span : Source.Span) :
    Array Verso.Output.Html :=
  open Verso.Output.Html in
  let parts := pushOptionalSourceSummary #[] "citation" span.citation
  let parts := pushOptionalSourceSummary parts "anchor" span.anchor
  let parts := pushOptionalSourceSummary parts "page" span.page
  let parts : Array Verso.Output.Html := parts.map .text
  let parts :=
    match span.text, textUrl? with
    | some range, some textUrl =>
      parts.push {{ "text " <a href={{range.url textUrl}}>{{.text (sourceTextRangeLabel range)}}</a> }}
    | some range, none => parts.push (.text s!"text {sourceTextRangeLabel range}")
    | none, _ => parts
  match span.pdf with
  | some pdf => parts.push (.text (sourcePdfSpanSummary pdf))
  | none => parts

private def commonSourceSpanCitation? (spans : Array Source.Span) : Option String := do
  let first ← spans[0]?
  let citation ← trimmedOptionalString first.citation
  if spans.all (fun span => trimmedOptionalString span.citation == some citation) then
    some citation
  else
    none

/-- A source document's registered title, or its id when it has none. -/
private def sourceDocumentName (documents : Array Source.Document) (id : String) : String :=
  match documents.find? (·.id == id) with
  | some document => if document.title.trimAscii.isEmpty then id else document.title
  | none => id

private def sourceDocumentTextUrl? (documents : Array Source.Document) (id : String) :
    Option String :=
  (documents.find? (·.id == id)).bind (·.textUrl)

private def sourceRefSummary (documents : Array Source.Document) (sourceRef : Source.Ref) : String :=
  let name := sourceDocumentName documents sourceRef.document
  let pages := sourceSpanPages sourceRef.spans
  let pageSummary := sourcePagesSummary pages
  if pageSummary.isEmpty then
    name
  else
    s!"{name} {pageSummary}"

private def sourceRefTitle (sourceRef : Source.Ref) : String :=
  s!"Source document {sourceRef.document}"

private def sourceRefsChipText (sourceRefs : Array Source.Ref) : String :=
  match sourceRefs.toList with
  | [sourceRef] =>
      match commonSourceSpanCitation? sourceRef.spans with
      | some citation => s!"source: {citation}"
      | none => "source 1"
  | _ => s!"sources {sourceRefs.size}"

/-- The popup's one-line header names what it lists: "Source · ‹document›" for one
document, "Sources · 2" for several. -/
private def sourceRefsPanelHeader (documents : Array Source.Document) (sourceRefs : Array Source.Ref) :
    String × String :=
  match sourceRefs.toList with
  | [sourceRef] => ("Source", sourceDocumentName documents sourceRef.document)
  | _ => (s!"Sources · {sourceRefs.size}", "")

private def sourceRefsChipTitle (documents : Array Source.Document) (sourceRefs : Array Source.Ref) : String :=
  let summaries := sourceRefs.map (sourceRefSummary documents) |>.toList
  if summaries.isEmpty then
    "Original source provenance"
  else
    s!"Original source provenance: {String.intercalate " | " summaries}"

private def renderSourceSpanPreview (textUrl? : Option String) (span : Source.Span) :
    Verso.Output.Html :=
  open Verso.Output.Html in
  let parts := sourceSpanParts textUrl? span
  let summary : Verso.Output.Html :=
    if parts.isEmpty then
      .text "Source span recorded without page, anchor, text, or PDF location"
    else
      .seq <| parts.foldl (init := #[]) fun acc part =>
        if acc.isEmpty then #[part] else acc ++ #[.text "; ", part]
  {{
    <li class="bp_source_ref_panel_span">
      <span class="bp_source_ref_panel_span_text">{{summary}}</span>
    </li>
  }}

/-- One document and its spans. With several documents each is named, by its registered
title when it has one; a single document is already named in the header. Its id stays
in the tooltip. -/
private def renderSourceRefPreviewItem (documents : Array Source.Document) (named : Bool)
    (sourceRef : Source.Ref) : Verso.Output.Html :=
  open Verso.Output.Html in
  let name := sourceDocumentName documents sourceRef.document
  let title := sourceRefTitle sourceRef
  let spanNodes :=
    if sourceRef.spans.isEmpty then
      #[{{
        <li class="bp_source_ref_panel_span bp_source_ref_panel_span_empty">
          "No source span recorded."
        </li>
      }}]
    else
      sourceRef.spans.map
        (renderSourceSpanPreview (sourceDocumentTextUrl? documents sourceRef.document))
  {{
    <li class="bp_source_ref_panel_item"
        title={{title}}
        data-bp-source-document={{sourceRef.document}}>
      {{if !named then .empty else
        {{<div class="bp_source_ref_panel_document">
          {{if name == sourceRef.document then {{<code>{{.text name}}</code>}} else .text name}}
        </div>}}}}
      <ul class="bp_source_ref_panel_spans">
        {{spanNodes}}
      </ul>
    </li>
  }}

/-- Source provenance is static: its list ships in a template, and the page runtime
shows it in the shared panel shell, placed beside the chip, while the chip is hovered
or focused. -/
private def renderSourceRefPreview (documents : Array Source.Document) (sourceRefs : Array Source.Ref) :
    Verso.Output.Html :=
  open Verso.Output.Html in
  let chipText := sourceRefsChipText sourceRefs
  let chipTitle := sourceRefsChipTitle documents sourceRefs
  let (eyebrow, panelTitle) := sourceRefsPanelHeader documents sourceRefs
  let previewItems := sourceRefs.map (renderSourceRefPreviewItem documents (sourceRefs.size > 1))
  Informal.HoverRender.templatePreviewRoot
    "bp_source_ref_wrap"
    "bp_source_ref_trigger"
    "bp_source_ref_trigger_active"
    "bp_source_ref_tpl"
    "data-bp-preview-id"
    "bp-source-provenance"
    panelTitle
    "bp_source_ref_panel"
    (titleAttr? := some "data-bp-preview-title")
    {{
      <button type="button" class="bp_relation_chip bp_source_ref_chip" title={{chipTitle}}>
        {{.text chipText}}
      </button>
    }}
    {{
      <ul class="bp_source_ref_panel_list">
        {{previewItems}}
      </ul>
    }}
    (eyebrow := eyebrow)
    (closeLabel := "Close source provenance")

/-- The source chip and its popup. `documents` supplies registered titles. -/
def renderSourceHeaderExtra? (sourceRefs : Array Source.Ref)
    (documents : Array Source.Document := #[]) : Option HeaderExtra :=
  if sourceRefs.isEmpty then
    none
  else
    some <| HeaderExtra.source (renderSourceRefPreview documents sourceRefs)

private def HeaderExtras.withSourceRefs (extras : HeaderExtras) (sourceRefs : Array Source.Ref)
    (documents : Array Source.Document) : HeaderExtras :=
  match extras.source? with
  | some _ => extras
  | none => { extras with source? := renderSourceHeaderExtra? sourceRefs documents }

private def renderOwnerMetadataItem (data : BlockData) : Verso.Output.Html :=
  open Verso.Output.Html in
  let avatar : Verso.Output.Html :=
    match data.ownerImageUrl with
    | some href => {{ <img class="bp_metadata_avatar" src={{href}} alt="" /> }}
    | none => .empty
  match data.ownerDisplayName, data.owner, data.ownerUrl with
  | some displayName, _, some href =>
    renderMetadataItem "Owner" (.seq #[avatar, renderMetadataLinkValue href displayName]) "bp_metadata_owner"
  | some displayName, _, none =>
    renderMetadataItem "Owner" (.seq #[avatar, renderMetadataTextValue displayName]) "bp_metadata_owner"
  | none, some owner, some href =>
    renderMetadataItem "Owner" (.seq #[avatar, renderMetadataCodeLinkValue href owner]) "bp_metadata_owner"
  | none, some owner, none =>
    renderMetadataItem "Owner" (.seq #[avatar, renderMetadataCodeValue owner]) "bp_metadata_owner"
  | _, _, _ => .empty

private def renderStatementMetadataPanel (data : BlockData) : Verso.Output.Html :=
  open Verso.Output.Html in
  let metadata := data.metadataPresentation
  let ownerItem := renderOwnerMetadataItem data
  let effortNode : Verso.Output.Html :=
    match metadata.effort with
    | some effort => renderMetadataItem "Effort" (renderMetadataTextValue effort)
    | none => .empty
  let priorityNode : Verso.Output.Html :=
    match metadata.priority with
    | some priority => renderMetadataItem "Priority" (renderMetadataTextValue priority)
    | none => .empty
  let prNode : Verso.Output.Html :=
    match metadata.prUrl with
    | some href => renderMetadataItem "PR" (renderMetadataLinkValue href "link")
    | none => .empty
  let issueNode : Verso.Output.Html :=
    match metadata.issueUrl with
    | some href => renderMetadataItem "Issue" (renderMetadataLinkValue href (issueLinkText href))
    | none => .empty
  let tagNodes : Verso.Output.Html :=
    if metadata.tags.isEmpty then
      .empty
    else
      renderMetadataItem "Tags" {{
        <span class="bp_metadata_tags">
          {{metadata.tags.map (fun tag => {{ <span class="bp_metadata_tag">{{.text tag}}</span> }})}}
        </span>
      }}
  if metadata.hasAny then
    {{
      <div class="bp_metadata_panel">
        {{ownerItem}}
        {{effortNode}}
        {{priorityNode}}
        {{tagNodes}}
        {{prNode}}
        {{issueNode}}
      </div>
    }}
  else
    .empty

/--
Context needed to render the reusable HTML shell for an informal Blueprint block.

Manual traversal remains responsible for resolving the values in this context:
HTML IDs, header extras, and the resolved display number.
-/
structure InformalBlockRenderContext where
  numberText : String
  captionText? : Option String := none
  /-- For a proof, the title of the statement it proves. -/
  proofOf? : Option String := none
  attrs : Array (String × String) := #[]
  titleRowAttrs? : Option (Array (String × String)) := none
  headerExtras : HeaderExtras := {}
  sourceRefs : Array Source.Ref := #[]
  /-- The source documents these refs name, for their registered titles. -/
  sourceDocuments : Array Source.Document := #[]
  folded : Bool := false

/--
Build shell context for a concrete informal block.

Statements are captioned by their kind; a proof names the statement it proves
(`proofOf?`), as in "Proof of Theorem 1.1.4". This helper keeps that policy out
of phase-specific renderers: callers provide both, and the shared renderer uses
the one that matches the block.
-/
def InformalBlockRenderContext.forBlock
    (data : BlockData)
    (numberText : String)
    (statementCaption? : Option String := none)
    (proofOf? : Option String := none)
    (attrs : Array (String × String) := #[])
    (titleRowAttrs? : Option (Array (String × String)) := none)
    (headerExtras : HeaderExtras := {})
    (sourceRefs : Array Source.Ref := #[])
    (sourceDocuments : Array Source.Document := #[])
    (folded : Bool := false) :
    InformalBlockRenderContext :=
  let captionText? := if data.isProof then none else statementCaption?
  let proofOf? := if data.isProof then proofOf? else none
  let sourceRefs :=
    if sourceRefs.isEmpty then
      match data.sourceRef with
      | Option.some sourceRef => #[sourceRef]
      | Option.none => #[]
    else
      sourceRefs
  {
    numberText
    captionText?
    proofOf?
    attrs
    titleRowAttrs?
    headerExtras
    sourceRefs
    sourceDocuments
    folded
  }

/--
Complete render model for one informal Blueprint block.

The block shell is shared by normal Manual rendering and manifest-backed
renderers such as slides. Phase-specific callers still own data lookup and body
rendering, but the final assembly order is centralized here: the informal block
shell first, followed by any rendered companion panels, optionally wrapped for a
particular embedding surface.
-/
structure InformalBlockRenderModel where
  data : BlockData
  context : InformalBlockRenderContext
  content : Array Verso.Output.Html := #[]
  companionPanels : Array Verso.Output.Html := #[]
  wrapperClass? : Option String := none
  showHeader : Bool := true
  partJoin : BlockPartJoin := {}

/--
Genre-neutral inputs for the reusable Blueprint informal-block shell.

Callers own phase-specific data lookup and body rendering. This shell owns the
stable Blueprint wrapper, heading, title row, extras slot, metadata slot, and
content container assembly.
-/
structure InformalBlockShell where
  style : BlockKindRenderStyle
  labelText : String
  numberText : String
  captionText : String
  attrs : Array (String × String) := #[]
  titleRowAttrs? : Option (Array (String × String)) := none
  headerExtras : HeaderExtras := {}
  metadataPanel : Verso.Output.Html := .empty
  folded : Bool := false
  showHeader : Bool := true
  /-- Set for a proof: the title of the statement it proves. -/
  proofOf? : Option String := none

/-- A proof is titled LaTeX style, "Proof of Theorem 1.1.4.". When it directly
follows its statement, the page joins the two and CSS hides "of Theorem 1.1.4",
leaving "Proof.". -/
private def renderProofTitleRow (shell : InformalBlockShell) (proofOf : String) : Verso.Output.Html :=
  open Verso.Output.Html in
  let style := shell.style
  let captionClass := s!"bp_caption bp_kind_{style.kindCss}_caption {style.captionCss}"
  {{
    <div class="bp_heading_title_row">
      <span class={{captionClass}} title={{shell.labelText}}>
        "Proof"<span class="bp_proof_of">{{.text s!" of {proofOf}"}}</span>"."
      </span>
    </div>
  }}

private def renderShellTitleRow (shell : InformalBlockShell) : Verso.Output.Html :=
  let titleRow := match shell.proofOf? with
    | some proofOf => renderProofTitleRow shell proofOf
    | none => renderBlockTitleRow shell.style shell.labelText shell.numberText shell.captionText
  match shell.titleRowAttrs? with
  | some attrs => .element "a" attrs titleRow
  | none => titleRow

def renderInformalBlockShell (shell : InformalBlockShell)
    (content : Verso.Output.Html) : Verso.Output.Html :=
  open Verso.Output.Html in
  let style := shell.style
  let wrapperClass := s!"bp_wrapper bp_kind_{style.kindCss}_wrapper {style.kindCss}_thmwrapper {style.wrapperCss}"
  let headingClass := s!"bp_heading bp_kind_{style.kindCss}_heading {style.headingCss}"
  let contentClass := s!"bp_content bp_kind_{style.kindCss}_content {style.contentCss}"
  let titleRow := renderShellTitleRow shell
  let extras := renderHeaderExtras shell.headerExtras
  -- The page joins a proof or code panel to the block just before it when both
  -- carry the same owner, so the parts of one node read as one card.
  let attrs := shell.attrs.push ("data-bp-owner", shell.labelText)
  if !shell.showHeader then
    {{
      <div class={{wrapperClass}} title={{shell.labelText}} {{attrs}}>
        {{shell.metadataPanel}}
        <div class={{contentClass}}> {{content}} </div>
      </div>
    }}
  else if shell.folded then
    {{
      <details class={{wrapperClass}} title={{shell.labelText}} {{attrs}}>
        <summary class={{headingClass}}>
          {{titleRow}}
          {{extras}}
        </summary>
        {{shell.metadataPanel}}
        <div class={{contentClass}}> {{content}} </div>
      </details>
    }}
  else
    {{
      <div class={{wrapperClass}} title={{shell.labelText}} {{attrs}}>
        <div class={{headingClass}}>
          {{titleRow}}
          {{extras}}
        </div>
        {{shell.metadataPanel}}
        <div class={{contentClass}}> {{content}} </div>
      </div>
    }}

/--
Render the reusable HTML shell for an informal Blueprint block.

This deliberately has no dependency on Manual traversal state. Callers provide
already-rendered content plus the resolved metadata in
{name}`InformalBlockRenderContext`.
-/
def renderInformalBlockHtml (data : BlockData) (ctx : InformalBlockRenderContext)
    (content : Array Verso.Output.Html) (showHeader : Bool := true) : Verso.Output.Html :=
  open Verso.Output.Html in
  let style := blockKindRenderStyle data
  let labelText := s!"{data.label}"
  let metadataPanel : Verso.Output.Html :=
    match data.isProof with
    | true => .empty
    | false => renderStatementMetadataPanel data
  let headerExtras := ctx.headerExtras.withSourceRefs ctx.sourceRefs ctx.sourceDocuments
  renderInformalBlockShell
    {
      style
      labelText
      numberText := ctx.numberText
      captionText := ctx.captionText?.getD style.kindText
      attrs := ctx.attrs
      titleRowAttrs? := ctx.titleRowAttrs?
      headerExtras
      metadataPanel
      folded := ctx.folded
      showHeader
      proofOf? := ctx.proofOf?
    }
    (.seq content)

/-- HTML attributes for an optional CSS class string. -/
def htmlClassAttrs (className : String) : Array (String × String) :=
  if className.isEmpty then #[] else #[("class", className)]

/-- Render a complete informal block model, including companion panels. -/
def renderInformalBlockModel (model : InformalBlockRenderModel) : Verso.Output.Html :=
  let blockHtml := renderInformalBlockHtml model.data model.context model.content
    (showHeader := model.showHeader)
  let html := joinAdjacentHtmlParts
    (Verso.Output.Html.seq (#[blockHtml] ++ model.companionPanels))
    (outer := model.partJoin)
  match model.wrapperClass? with
  | some className => Lean.Html.element "div" (htmlClassAttrs className) html
  | none => html

end Informal
