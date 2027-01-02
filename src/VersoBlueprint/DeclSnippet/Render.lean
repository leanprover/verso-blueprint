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

private def docstringContent (blocks : Array (Verso.Doc.Block Verso.Genre.Manual)) : Html :=
  .seq (blocks.map renderManualDocstringBlock)

/-- Render a captured docstring without a surrounding declaration. -/
def renderDocstringBlocksHtml (blocks? : Option (Array (Verso.Doc.Block Verso.Genre.Manual))) : Html :=
  (renderDocstring (htmlMarkup (m := Id)) docstringContent blocks?).getD .empty

/-- Render a captured `(DenseSubVersoExport, ManualDeclSnippet)` directly into static HTML,
registering highlighted-code hovers straight into the destination `Verso.Code.Hover.State`
(zero intermediate hover markers or HTML comment slot splicing). -/
def renderDeclSnippetHtmlWithHovers [Monad m] [MonadStateOf (Verso.Code.Hover.State Html) m]
    (exports : DenseSubVersoExport)
    (snippet : ManualDeclSnippet)
    (badge? : Option DeclHeaderBadge := none)
    (origin? : Option DeclHeaderOrigin := none) : m Html := do
  let renderer : Renderer m Html (Verso.Doc.Block Verso.Genre.Manual) := {
    toMarkup := htmlMarkup
    signature := fun root => do
      return muteSignatureNamespace snippet.decl.toName (← highlightedRootToHtml exports root)
    parent := fun root => do
      return .element "code" #[("class", "hl lean inline")] (← highlightedRootToHtml exports root)
    member := fun member => highlightedRootToHtml exports member.signature
    blocks := fun blocks => pure (docstringContent blocks)
  }
  renderer.render snippet badge? origin?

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
    (badge? : Option DeclHeaderBadge := none)
    (origin? : Option DeclHeaderOrigin := none) : Html :=
  let (html, hoverState) :=
    (renderDeclSnippetHtmlWithHovers (m := StateM (Verso.Code.Hover.State Html))
      exports snippet badge? origin?).run {}
  inlineHoverPayloads html hoverState.dedup

end Informal.DeclSnippet
