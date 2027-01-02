/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

meta import Vir.Attributes
public import VersoBlueprintRuntime.Statement
public import VersoBlueprintVir.Manual

public section
namespace VersoBlueprint.Vir.Widget

open Lean.Vir Lean.Vir.React Informal.Widget
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

abbrev Statement := StatementPanelData (Verso.Doc.Block Verso.Genre.Manual)

/-- Keep the decoded Manual blocks alive for the lifetime of the host's reply. -/
@[vir_export]
def decodeStatement (data : Statement) : RuntimeM Js.Any :=
  Js.erase <$> LeanRef.toJSL data

private def statementCss := r#"
.vbp-statement {
  border-inline-start: 2px solid var(--vscode-textLink-foreground, currentColor);
  padding: .25rem .55rem;
  margin-block: .4rem .8rem;
  overflow-wrap: anywhere;
}
.vbp-statement header { display:flex; flex-wrap:wrap; gap:.3rem; align-items:baseline }
.vbp-statement header > * { min-width:0; max-width:100%; overflow-wrap:anywhere }
.vbp-statement button, .vbp-statement .decl {
  font: inherit; white-space: normal; border-radius: .3em; padding: .1em .45em;
  color: var(--vscode-button-secondaryForeground, inherit);
  background: var(--vscode-button-secondaryBackground, transparent);
  border: 1px solid var(--vscode-contrastBorder, transparent);
}
.vbp-statement button:not(:disabled) { cursor:pointer }
.vbp-statement button:hover:not(:disabled) { background:var(--vscode-button-secondaryHoverBackground) }
.vbp-statement button:focus-visible { outline: 2px solid var(--vscode-focusBorder, currentColor) }
.vbp-statement [role="status"], .vbp-document > [role="status"] { color:var(--vscode-editorWarning-foreground, inherit) }
.vbp-statement p { margin-block:.35rem }
.vbp-statement pre, .vbp-statement math[display="block"] { overflow-x:auto }
"#

/-- React 19 retains a shared sheet across unmounts. Different versions of
the widget can coexist in one editor, so derive the resource ID from its CSS. -/
private def statementSheetId := s!"vbp-statement-{hash statementCss}"

private def statementStyle : ReactM Node := do
  let id ← JsValue.ofString statementSheetId
  let props ← js%{ "key" := (← js#"css"), "href" := id, "precedence" := id }
  jsx%{<style @props={props}>{ProofWidgets.Html.text statementCss}</style>}

private def renderHeading (title label : String) (decls : Array StatementDecl)
    (reveal busy : Js.Any) (offset : Nat) (authoredTitle? : Option String := none) : ReactM Node := do
  let mut items : Array Node := #[
    ← jsx%{<strong key="heading">{ProofWidgets.Html.text title}</strong>}]
  if let some authoredTitle := authoredTitle? then
    let trimmed := authoredTitle.trimAscii.toString
    if !trimmed.isEmpty then items := items.push (
      ← jsx%{<span key="authored-title" className="vbp-authored-title">{ProofWidgets.Html.text trimmed}</span>})
  if !label.isEmpty then items := items.push (
    ← jsx%{<code key="label">{ProofWidgets.Html.text label}</code>})
  for (decl, idx) in decls.zipIdx do
    let status := (decl.badge.map (·.title)).getD "Status unknown"
    let title := s!"{decl.name} — {status}"
    let symbol := (decl.badge.map (·.mark.symbol)).getD "?"
    let attrs ← js%{
      "key" := (← JsValue.ofString s!"decl:{idx}"), "title" := (← JsValue.ofString title),
      "className" := (← js#"decl")
    }
    if decl.canReveal then
      Js.Object.set attrs (← js#"aria-label") (← JsValue.ofString title)
      Js.Object.set attrs (← js#"type") (← js#"button")
      Js.Object.set attrs (← js#"value") (← JsValue.ofString (toString (offset + idx)))
      Js.Object.set attrs (← js#"onClick") reveal
      Js.Object.set attrs (← js#"disabled") busy
      items := items.push (← jsx%{<button @props={attrs}>{ProofWidgets.Html.text s!"{symbol} {decl.name}"}</button>})
    else
      let mark ← js%{ "role" := (← js#"img"), "aria-label" := (← JsValue.ofString status) }
      let badge ← jsx%{<span @props={mark}>{ProofWidgets.Html.text symbol}</span>}
      items := items.push (← jsx%{<span @props={attrs}>{pure badge}{ProofWidgets.Html.text s!" {decl.name}"}</span>})
  jsx%{<header key="header">{Js.Array.ofArray items}</header>}

private def previewRenderers (styles : VersoCast.Renderer.Styles)
    (highlighter : VersoCast.Highlighting.Highlighter) (math : Js.Any) :
    ReactM (VersoCast.Renderer.Renderers Verso.Genre.Manual) := do
  let base ← Manual.createBlueprintManualRenderers styles highlighter (← Manual.optionalMathComponent math)
  return { base with
    renderLink? := fun key href children => do
      let text ← children ()
      let key ← JsValue.ofString key
      let url := href.trimAscii.toString
      if ["https://", "http://", "mailto:"].any (url.toLower.startsWith ·) then
        return some (← jsx%{<a key={key} href={← JsValue.ofString url}
          target="_blank" rel="noopener noreferrer">{Js.Array.ofArray text}</a>})
      return some (← jsx%{<span key={key}>{Js.Array.ofArray text}</span>})
  }

@[vir_export]
def createStatementPanel (math : @& Js.Any) : RuntimeM (FunctionComponent Props) := do
  let styles ← VersoCast.Renderer.Styles.create
  let highlighter ← VersoCast.Highlighting.Highlighter.create {}
  let renderers ← previewRenderers styles highlighter math
  FunctionComponent.ofLean fun props => do
    let data : Statement ← LeanRef.fromJSL (JsHandleView.unsafeCast (← Js.Object.get props (← js#"statement")))
    let busy ← Js.Object.get props (← js#"busy")
    let reveal ← Js.Object.get props (← js#"onReveal")
    let title := data.heading.title.trimAscii.toString
    let label := data.label.trimAscii.toString
    -- An unnumbered heading can already contain the authored label.
    let chip :=
      if title == label || data.heading.displayLabel.trimAscii.toString == label then "" else label
    let name := s!"{title} {chip}".trimAscii.toString
    let heading ← renderHeading title chip data.decls reveal busy 0 data.heading.authoredTitle?
    let mut content : Array Node := #[
      ← statementStyle,
      heading]
    if let some warning := data.warning then
      content := content.push (← jsx%{<p key="warning" role="status">{ProofWidgets.Html.text warning}</p>})
    if !data.blocks.isEmpty then
      let body ← VersoCast.Renderer.renderBlocks styles data.blocks { chrome := .bare } renderers
      content := content.push (← jsx%{<div key="body">{pure body}</div>})
    else if data.canOpen then
      let attrs ← js%{ "onClick" := reveal, "disabled" := busy, "key" := (← js#"open"),
        "type" := (← js#"button"), "value" := (← js#"statement") }
      content := content.push (← jsx%{<button @props={attrs}>Open statement</button>})
    else if data.warning.isNone then
      content := content.push (← jsx%{<p key="empty">No statement available in this file or its imports.</p>})
    let attrs ← js%{
      "className" := (← js#"vbp-statement"), "aria-busy" := busy,
      "aria-label" := (← JsValue.ofString (if name.isEmpty then "Statement Preview" else name))
    }
    jsx%{<section @props={attrs}>{Js.Array.ofArray content}</section>}


abbrev Document := DocumentPanelData (Verso.Doc.Part Verso.Genre.Manual)

@[vir_export]
def decodeDocument (data : Document) : RuntimeM Js.Any :=
  Js.erase <$> LeanRef.toJSL data

private def documentCss := r#"
.vbp-document { margin-block:.45rem .8rem; overflow-wrap:anywhere; }
.vbp-document-body {
  max-height:52vh; overflow:auto; resize:vertical; min-height:6rem;
  padding:.35rem .55rem; margin-block:.35rem;
  border:1px solid var(--vscode-panel-border, currentColor); border-radius:.3rem;
}
.vbp-document-body > fieldset { border:0; margin:0; padding:0; min-inline-size:0; }
.vbp-document-body [tabindex]:focus-visible { outline:2px solid var(--vscode-focusBorder, currentColor); }
.vbp-document-body .vbp-current {
  outline:1px solid var(--vscode-focusBorder, currentColor); outline-offset:2px;
  background:var(--vscode-editor-rangeHighlightBackground, transparent);
}
.vbp-document-body .vbp-card-proof { border-color:var(--vscode-descriptionForeground); }
.vbp-document-body summary { cursor:pointer; }
.vbp-document-body summary header { display:inline-flex; }
.vbp-document-body :is(pre, math[display="block"]) { overflow-x:auto; }
.vbp-document-body :is(img,svg) { max-width:100%; }
.vbp-document-body :is(h1,h2,h3,h4) { font-size:1.15em; line-height:1.35; }
.vbp-document-body .vbp-note { color:var(--vscode-descriptionForeground, inherit); font-style:italic; }
"#

private def heading? (data : Document) (ext : Verso.Genre.Manual.Block) : Option DocumentHeading := do
  guard (ext.name == `Informal.Block.informal)
  let index ← ext.data.getNat?.toOption
  data.headings[index]?

private def placeholder? (name : Lean.Name) : Option String :=
  if name == `Informal.Commands.Block.graph then some "Dependency graph · see Blueprint Graph"
  else if name == `Informal.Commands.Block.summary then some "Status summary · generated during the site build"
  else if name == `Informal.Commands.Block.bibliography then some "Bibliography · generated during the site build"
  else if name == `Informal.Graft.Block.blueprintGraftNode then some "Grafted node · expanded during the site build"
  else none

private def documentRenderers (base : VersoCast.Renderer.Renderers Verso.Genre.Manual)
    (data : Document) (reveal : Js.Any) (plain : Props) :
    VersoCast.Renderer.Renderers Verso.Genre.Manual := { base with
  blockIdentity? := fun ext =>
    if let some h := heading? data ext then some s!"blueprint:{h.label}:{h.proof}"
    else if ext.name == `Informal.Block.informalCode then
      (ext.data.getObjValAs? String "blockId").toOption.map ("code:" ++ ·)
    else base.blockIdentity? ext
  renderBlock? := fun key attrs ext children => do
    if let some h := heading? data ext then
      let props ← attrs (if h.proof then "blueprint-proof" else "blueprint-statement") plain
      let suffix ← if h.proof then js#" vbp-statement vbp-card-proof" else js#" vbp-statement vbp-card-statement"
      VersoCast.Renderer.appendClass props (← js#"className") suffix
      Js.Object.set props (← js#"data-bp-label") (← JsValue.ofString h.label)
      let head ← renderHeading h.title (if h.proof then "" else h.label) h.decls reveal
        (Js.erase (← JsValue.ofBool false)) h.targetOffset
      let body ← children.render ()
      if h.folded then
        return some (← jsx%{<details @props={props}>
          <summary>{pure head}</summary>{Js.Array.ofArray body}</details>})
      return some (← jsx%{<section @props={props}>{pure head}{Js.Array.ofArray body}</section>})
    if ext.name == `Informal.Block.groupMetadata || ext.name == `Informal.Source.Block.sourceDocument ||
        (ext.name == `Informal.Block.externalMarkup && ext.data == .null) then
      return some (← Node.fragment (← js%{ "key" := (← JsValue.ofString key) }) (← Js.Array.ofArray (#[] : Array Node)))
    if ext.name == `Informal.Block.informalCode then
      let props ← attrs "blueprint-code" plain
      return some (← jsx%{<div @props={props}>{Js.Array.ofArray (← children.render ())}</div>})
    if ext.name == `Informal.Block.informalForeignCode || ext.name == `Informal.Block.externalMarkup then
      let field := if ext.name == `Informal.Block.externalMarkup then "title" else "displayLanguage"
      let title := (ext.data.getObjValAs? String field).toOption.getD "Source"
      let raw := (ext.data.getObjValAs? String "raw").toOption.getD ""
      let props ← attrs "blueprint-source" plain
      return some (← jsx%{<details @props={props}><summary>{ProofWidgets.Html.text title}</summary>
        <pre><code>{ProofWidgets.Html.text raw}</code></pre></details>})
    if let some note := placeholder? ext.name then
      let props ← attrs "blueprint-note" plain
      return some (← jsx%{<div @props={props}><span className="vbp-note">{ProofWidgets.Html.text note}</span></div>})
    base.renderBlock? key attrs ext children
}

@[vir_export]
def createDocumentPanel (math : @& Js.Any) : RuntimeM (FunctionComponent Props) := do
  let styles ← VersoCast.Renderer.Styles.create
  let highlighter ← VersoCast.Highlighting.Highlighter.create {}
  let base ← previewRenderers styles highlighter math
  let plain ← Js.Object.empty
  FunctionComponent.ofLean fun props => do
    let data : Document ← LeanRef.fromJSL (JsHandleView.unsafeCast (← Js.Object.get props (← js#"document")))
    let reveal ← Js.Object.get props (← js#"onReveal")
    let renderers := documentRenderers base data reveal plain
    let body ← VersoCast.Renderer.render styles data.page { chrome := .bare } renderers
    jsx%{<div>
      {← statementStyle}
      <style>{ProofWidgets.Html.text documentCss}</style>
      {pure body}</div>}

end VersoBlueprint.Vir.Widget
