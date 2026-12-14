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
.vbp-statement [role="status"] { color:var(--vscode-editorWarning-foreground, inherit) }
.vbp-statement p { margin-block:.35rem }
.vbp-statement pre, .vbp-statement math[display="block"] { overflow-x:auto }
"#

@[vir_export]
def createStatementPanel (math : @& Js.Any) : RuntimeM (FunctionComponent Props) := do
  let styles ← VersoCast.Renderer.Styles.create
  let highlighter ← VersoCast.Highlighting.Highlighter.create {}
  let renderers ← Manual.createBlueprintManualRenderers styles highlighter (← Manual.optionalMathComponent math)
  FunctionComponent.ofLean fun props => do
    let data : Statement ← LeanRef.fromJSL (JsHandleView.unsafeCast (← Js.Object.get props (← js#"statement")))
    let busy ← Js.Object.get props (← js#"busy")
    let reveal ← Js.Object.get props (← js#"onReveal")
    let mut items : Array Node := #[
      ← jsx%{<strong key="heading">{ProofWidgets.Html.text data.heading.title}</strong>},
      ← jsx%{<code key="label">{ProofWidgets.Html.text data.label}</code>}]
    for (decl, idx) in data.decls.zipIdx do
      let status := (decl.badge.map (·.title)).getD "Status unknown"
      let title := s!"{decl.name} — {status}"
      let text := s!"{(decl.badge.map (·.symbol)).getD "?"} {decl.name}"
      let attrs ← js%{
        "key" := (← JsValue.ofString s!"decl:{idx}"), "title" := (← JsValue.ofString title),
        "aria-label" := (← JsValue.ofString title), "className" := (← js#"decl")
      }
      if decl.canReveal then
        Js.Object.set attrs (← js#"type") (← js#"button")
        Js.Object.set attrs (← js#"value") (← JsValue.ofString (toString idx))
        Js.Object.set attrs (← js#"onClick") reveal
        Js.Object.set attrs (← js#"disabled") busy
        items := items.push (← jsx%{<button @props={attrs}>{ProofWidgets.Html.text text}</button>})
      else
        items := items.push (← jsx%{<span @props={attrs}>{ProofWidgets.Html.text text}</span>})
    let mut content : Array Node := #[
      ← jsx%{<style key="css">{ProofWidgets.Html.text statementCss}</style>},
      ← jsx%{<header key="header">{Js.Array.ofArray items}</header>}]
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
    let attrs ← js%{ "className" := (← js#"vbp-statement"), "aria-busy" := busy, "aria-label" := (← js#"Statement Preview") }
    jsx%{<section @props={attrs}>{Js.Array.ofArray content}</section>}

end VersoBlueprint.Vir.Widget
