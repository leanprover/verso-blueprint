/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Verso
public import VersoManual
public import VersoBlueprint.DeclSnippet.Data
public import VersoBlueprint.ExternalDeclRender.Render
public import VersoBlueprint.Lib.HoverRender

public section

namespace Informal.DeclSnippet

open Lean
open Verso.Output (Html)
open VersoBlueprint.DeclSnippet

private def highlightedHtmlContext : Verso.Code.HighlightHtmlM.Context Verso.Genre.Manual := {
  linkTargets := {}
  traverseContext := {}
  definitionIds := {}
  options := {}
}

private def highlightedRootToHtml [Monad m] [MonadStateOf (Verso.Code.Hover.State Html) m]
    (exports : DenseSubVersoExport) (root : Nat) : m Html := do
  match exports.toHighlighted root with
  | .error _ => pure .empty
  | .ok hl =>
    let hoverState ← get
    let (html, hoverState) := ((hl.toHtml (g := Verso.Genre.Manual)).run highlightedHtmlContext).run hoverState
    set hoverState
    pure html

private def bpMathClasses (mode : Lean.Doc.MathMode) : String :=
  match mode with
  | .inline => "bp_math inline"
  | .display => "bp_math display"

private partial def renderManualDocstringInline :
    Verso.Doc.Inline Verso.Genre.Manual → Html
  | .text s => .text s
  | .emph xs => .element "em" #[] (.seq (xs.map renderManualDocstringInline))
  | .bold xs => .element "strong" #[] (.seq (xs.map renderManualDocstringInline))
  | .code s => .element "code" #[] (.text s)
  | .math mode s =>
    .element "code" #[("class", bpMathClasses mode), ("data-bp-tex-prelude-id", "default")] (.text s)
  | .linebreak _ => .element "br" #[] .empty
  | .link xs url => .element "a" #[("href", url)] (.seq (xs.map renderManualDocstringInline))
  | .footnote _ xs => .seq (xs.map renderManualDocstringInline)
  | .image alt url => .element "img" #[("src", url), ("alt", alt)] .empty
  | .concat xs => .seq (xs.map renderManualDocstringInline)
  | .other ext xs =>
    if ext.name == VersoBlueprint.PreviewBody.mathExtension then
      match ext.data.getObjValAs? Lean.Doc.MathMode "mode", ext.data.getObjValAs? String "source" with
      | .ok mode, .ok source =>
        .element "code" #[("class", bpMathClasses mode), ("data-bp-tex-prelude-id", "default")] (.text source)
      | _, _ => .seq (xs.map renderManualDocstringInline)
    else if ext.name == `Informal.Docstring.Inline.bpExternalImage then
      match ext.data.getObjValAs? String "url", ext.data.getObjValAs? String "alt" with
      | .ok url, .ok alt => .element "img" #[("src", url), ("alt", alt)] .empty
      | _, _ => .seq (xs.map renderManualDocstringInline)
    else if ext.name == VersoBlueprint.PreviewBody.resolvedReferenceExtension then
      let children := xs.map renderManualDocstringInline
      match VersoBlueprint.PreviewBody.ResolvedReference.decode ext.data with
      | .ok reference => HoverRender.referenceHtml reference children
      | .error _ => .seq children
    else if ext.name == `Informal.Inline.informal then
      if xs.isEmpty then
        match ext.data.getObjValAs? Lean.Name "label" with
        | .ok label => .element "code" #[] (.text (label.toString (escape := false)))
        | .error _ =>
          match ext.data.getObjValAs? String "label" with
          | .ok label => .element "code" #[] (.text label)
          | .error _ => .empty
      else
        .seq (xs.map renderManualDocstringInline)
    else
      .seq (xs.map renderManualDocstringInline)

private partial def renderManualDocstringBlock :
    Verso.Doc.Block Verso.Genre.Manual → Html
  | .para xs => .element "p" #[] (.seq (xs.map renderManualDocstringInline))
  | .code s => .element "pre" #[] (.element "code" #[] (.text s))
  | .ul items =>
    .element "ul" #[] <| .seq <| items.map fun item =>
      .element "li" #[] (.seq (item.contents.map renderManualDocstringBlock))
  | .ol start items =>
    let attrs := if start == 1 then #[] else #[("start", toString start)]
    .element "ol" attrs <| .seq <| items.map fun item =>
      .element "li" #[] (.seq (item.contents.map renderManualDocstringBlock))
  | .dl items =>
    .element "dl" #[] <| .seq <| items.flatMap fun item =>
      #[.element "dt" #[] (.seq (item.term.map renderManualDocstringInline)),
        .element "dd" #[] (.seq (item.desc.map renderManualDocstringBlock))]
  | .blockquote xs => .element "blockquote" #[] (.seq (xs.map renderManualDocstringBlock))
  | .concat xs | .other _ xs => .seq (xs.map renderManualDocstringBlock)

/-- Render captured Manual docstring blocks into `<div class="docstring">...</div>`
(or `.empty` when absent/empty), using project-wide `data-bp-tex-prelude-id="default"`. -/
def renderDocstringBlocksHtml (blocks? : Option (Array (Verso.Doc.Block Verso.Genre.Manual))) : Html :=
  match blocks? with
  | none => .empty
  | some blocks =>
    if blocks.isEmpty then .empty
    else .element "div" #[("class", "docstring")] (.seq (blocks.map renderManualDocstringBlock))

private def renderSignatureVariant [Monad m] [MonadStateOf (Verso.Code.Hover.State Html) m]
    (exports : DenseSubVersoExport) (declName : Name) (keywordText : String) (codeRoot : Nat) :
    m Html := do
  let raw ← highlightedRootToHtml exports codeRoot
  let signatureHtml := Informal.muteSignatureNamespace declName raw
  pure <| .element "pre" #[("class", "bp_external_decl_signature signature hl lean block")] <|
    .seq #[
      .element "span" #[("class", "keyword token")] (.text keywordText),
      .text " ",
      signatureHtml
    ]

private def renderSignatureHtml [Monad m] [MonadStateOf (Verso.Code.Hover.State Html) m]
    (exports : DenseSubVersoExport) (declName : Name) (keywordText : String)
    (snippet : ManualDeclSnippet) : m Html := do
  let wide ← renderSignatureVariant exports declName keywordText snippet.signatureWide
  let narrow ← renderSignatureVariant exports declName keywordText
    (snippet.signatureNarrow?.getD snippet.signatureWide)
  pure <| .element "div" #[("class", "bp_external_decl_signature_wrap")] <|
    .seq #[
      .element "div" #[("class", "wide-only")] wide,
      .element "div" #[("class", "narrow-only")] narrow
    ]

private def renderMemberHtml [Monad m] [MonadStateOf (Verso.Code.Hover.State Html) m]
    (exports : DenseSubVersoExport) (kind : DeclSectionKind) (member : ManualDeclMember) : m Html := do
  let sigHtml ← highlightedRootToHtml exports member.signature
  let docs : Html := .element "div" #[("class", "docs")] (renderDocstringBlocksHtml member.docstring?)
  match kind with
  | .constructors =>
    pure <| .element "div" #[("class", "constructor")] <|
      .seq #[
        .element "pre" #[("class", "name-and-type hl lean")] sigHtml,
        docs
      ]
  | _ =>
    let visHtml : Html := match member.visibility with
      | .«private» => .seq #[.element "span" #[("class", "keyword")] (.text "private"), .text " "]
      | .«public» | .«protected» => .empty
    let inheritedInfo : Html :=
      if member.inheritedFrom.isEmpty then
        .empty
      else
        let rows : Array Html := member.inheritedFrom.map fun parent =>
          .element "li" #[] (.element "code" #[] (.text parent))
        .element "div" #[("class", "inheritance docs")] <|
          .seq #[.text "Inherited from ", .element "ol" #[] (.seq rows)]
    pure <| .element "section" #[("class", "subdocs")] <|
      .seq #[
        .element "pre" #[("class", "name-and-type hl lean")] (.seq #[visHtml, sigHtml]),
        inheritedInfo,
        docs
      ]

private def renderSectionHtml? [Monad m] [MonadStateOf (Verso.Code.Hover.State Html) m]
    (exports : DenseSubVersoExport) (declName : Name) (sec : ManualDeclSection) :
    m (Option Html) := do
  let labelId := Informal.externalDeclSectionLabelId declName sec.label
  let heading : Html :=
    .element "p" #[("class", "bp_external_decl_section_label"), ("id", labelId)] (.text sec.label)
  let groupAttrs := #[("class", "bp_external_decl_section"), ("role", "group"), ("aria-labelledby", labelId)]
  if !sec.parents.isEmpty then
    let rows ← sec.parents.mapM fun rootId => do
      let parentHtml ← highlightedRootToHtml exports rootId
      pure <| .element "li" #[] (.element "code" #[("class", "hl lean inline")] parentHtml)
    pure <| some <| .element "div" groupAttrs <|
      .seq #[heading, .element "ul" #[("class", "extends")] (.seq rows)]
  else if sec.members.isEmpty then
    pure none
  else
    let rows ← sec.members.mapM (renderMemberHtml exports sec.kind)
    pure <| some <| .element "div" groupAttrs <| .seq (#[heading] ++ rows)

/-- Render a captured `(DenseSubVersoExport, ManualDeclSnippet)` directly into static HTML,
registering highlighted-code hovers straight into the destination `Verso.Code.Hover.State`
(zero intermediate hover markers or HTML comment slot splicing). -/
def renderDeclSnippetHtmlWithHovers [Monad m] [MonadStateOf (Verso.Code.Hover.State Html) m]
    (exports : DenseSubVersoExport)
    (snippet : ManualDeclSnippet)
    (badge? : Option Informal.ExternalDeclHeaderBadge := none)
    (origin? : Option Informal.ExternalDeclHeaderSource := none) : m Html := do
  let declName := snippet.decl.toName
  let pres := snippet.presentation
  let signatureHtml ← renderSignatureHtml exports declName pres.keywordText snippet
  let docstring := renderDocstringBlocksHtml snippet.docstring?
  let mut sections : Array Html := #[]
  for sec in snippet.sections do
    if let some secHtml ← renderSectionHtml? exports declName sec then
      sections := sections.push secHtml
  let badgeHtml : Html := match badge? with
    | some badge => badge.renderHtml
    | none => .empty
  let originHtml : Html := match origin? with
    | some src => Informal.codeOriginHtml src.origin src.text src.href?
    | none => .empty
  let body : Html :=
    if sections.isEmpty then docstring else .seq (#[docstring] ++ sections)
  pure <| .element "div" #[
      ("class", s!"declaration decl {pres.kindClass}"),
      ("data-decl", snippet.decl),
      ("data-kind", pres.kindMarker)
    ] <| .seq #[
      .element "div" #[("class", "bp_external_decl_line")] <| .seq #[
        signatureHtml,
        .element "span" #[("class", "bp_external_decl_end")] (.seq #[badgeHtml, originHtml])
      ],
      .element "div" #[("class", "bp_external_decl_body")] body
    ]

/-- Inline hover payloads directly into an `Output.Html` tree for isolated callers that have
no surrounding page or cache hover table. -/
private def inlineHoverPayloads (html : Html) (dedup : Verso.Code.Hover.Dedup Html) : Html :=
  Id.run <| html.rewritePostM fun
    | .element name attrs contents => do
      let mut hover? : Option Html := none
      let mut attrs' : Array (String × String) := #[]
      for attr in attrs do
        match attr with
        | ("data-verso-hover", value) =>
          match value.toNat?.bind dedup.get? with
          | some payload => hover? := some payload
          | none => attrs' := attrs'.push attr
        | other => attrs' := attrs'.push other
      let contents := match hover? with
        | some payload => contents ++ .element "span" #[("class", "hover-info")] payload
        | none => contents
      pure <| .element name attrs' contents
    | other => pure other

/-- Render a captured `(DenseSubVersoExport, ManualDeclSnippet)` as self-contained HTML
with inlined `<span class="hover-info">` tooltips (for isolated previews without a hover table). -/
def renderDeclSnippetSelfContained
    (exports : DenseSubVersoExport)
    (snippet : ManualDeclSnippet)
    (badge? : Option Informal.ExternalDeclHeaderBadge := none)
    (origin? : Option Informal.ExternalDeclHeaderSource := none) : Html :=
  let (html, hoverState) :=
    (renderDeclSnippetHtmlWithHovers (m := StateM (Verso.Code.Hover.State Html))
      exports snippet badge? origin?).run {}
  inlineHoverPayloads html hoverState.dedup

end Informal.DeclSnippet
