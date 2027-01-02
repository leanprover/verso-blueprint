/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.Manual

/-!
Browser-side React renderer for Blueprint external declaration snippets over
`VersoCast.Manual` and `VersoCast.Highlighting.Highlighter`.

Consumes revisioned `ManualDeclChunk` payloads decoded via VIR `json-safe-v1`
and renders them directly into React nodes using Blueprint's existing CSS
classes, VersoCast's zero-specificity `:where()` stylesheet, VersoCast token
hovers (`Highlighter.codeExport`), and the site's project-scoped KaTeX leaf.
-/

public section
namespace VersoBlueprint.Vir.DeclSnippet

open Lean.Vir Lean.Vir.React SubVerso.Highlighting
open VersoBlueprint.DeclSnippet
open VersoBlueprint.Vir.Manual (CastRenderState)
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

/-- Concrete dense `SubVerso.Highlighting.Export` table matching the generator. -/
abbrev DenseSubVersoExport :=
  DenseExport Token Export.MessageContents Export.Goal Export.Highlighted

/-- Concrete Blueprint declaration snippet types over `Verso.Doc.Block Verso.Genre.Manual`. -/
abbrev ManualDeclSnippet := DeclSnippet (Verso.Doc.Block Verso.Genre.Manual)
abbrev ManualDeclChunk := DeclChunk DenseSubVersoExport (Verso.Doc.Block Verso.Genre.Manual)

private def renderCode (cast : CastRenderState) (exports : DenseSubVersoExport)
    (root : Nat) (fallback : String := "") : ReactM Node := do
  let some node ← cast.highlighter.codeExport exports.tokens exports.code root (some "code")
    | return ← jsx%{<code key="code" className="hl lean">{ProofWidgets.Html.text fallback}</code>}
  return node

/-- Render one `ManualDeclSnippet` as a host-neutral React node using Blueprint's
CSS classes and `VersoCast` (`Highlighter.codeExport` + `Manual` + `:where()` sheet). -/
private def renderDeclSnippet
    (cast : CastRenderState)
    (exports : DenseSubVersoExport)
    (snippet : ManualDeclSnippet)
    (badge? : Option DeclHeaderBadge := none)
    (origin? : Option DeclHeaderOrigin := none) : ReactM Node := do
  let renderer : Renderer ReactM Node (Verso.Doc.Block Verso.Genre.Manual) := {
    toMarkup := VersoBlueprint.Vir.Manual.markup
    signature := fun root => renderCode cast exports root
    parent := fun root => renderCode cast exports root
    member := fun member => renderCode cast exports member.signature member.name
    blocks := cast.renderBlocks
  }
  renderer.render snippet badge? origin?

/-- A complete row ready for Cast. All chunk and record lookups have succeeded. -/
abbrev LoadedDeclRow := DeclRow (DenseSubVersoExport × ManualDeclSnippet) (Array (Verso.Doc.Block Verso.Genre.Manual) ⊕ String)

/-- Render one or more declaration rows (from `.leanDecl` or `codeOnlyPreview` statement popups)
into a `<ul class="bp_code_hover_list bp_external_decl_list">` React tree with one hoisted
VersoCast stylesheet and zero HTML string splicing. -/
def renderDeclList
    (cast : CastRenderState)
    (rows : Array LoadedDeclRow) : ReactM Node := do
  let mut items : Array Node := #[]
  for h : idx in [:rows.size] do
    let key := s!"row:{idx}"
    match rows[idx] with
    | .snippet (exports, snippet) badge? origin? =>
      let declNode ← renderDeclSnippet cast exports snippet badge? origin?
      items := items.push (← jsx%{
        <li key={← JsValue.ofString key} className="bp_external_decl_item bp_external_decl_item_rendered">
          <div className="bp_external_decl_rendered">{pure declNode}</div>
        </li>
      })
    | .inlineCode blocks =>
      let code ← match blocks with
        | .inl body => cast.renderBlocks body
        | .inr html => do
          let content ← js%{ "__html" := ← JsValue.ofString html }
          let props ← js%{ "dangerouslySetInnerHTML" := content }
          jsx%{<div @props={props}></div>}
      items := items.push (← jsx%{
        <li key={← JsValue.ofString key} className="bp_inline_code_item">{pure code}</li>
      })
    | .missing written =>
      items := items.push (← jsx%{
        <li key={← JsValue.ofString key} className="bp_external_decl_item">
          <div className="bp_external_decl_head">
            <code>{ProofWidgets.Html.text written}</code>
            <span className="bp_external_decl_missing">not found</span>
          </div>
          <pre className="bp_external_decl_stmt bp_code_hover_none">
            {ProofWidgets.Html.text "declaration not found (not present in Lean environment at registration)"}
          </pre>
        </li>
      })
    | .renderError written message sourceHref? =>
      let mut metaChildren : Array Node := #[
        ← jsx%{
          <span key="status" className="bp_external_status_badge bp_external_decl_footer_status bp_external_decl_error">
            render failed
          </span>
        }
      ]
      if let some href := sourceHref? then
        if !href.isEmpty then
          metaChildren := metaChildren.push (← jsx%{
            <span key="src" className="bp_external_decl_rendered_source">
              <a className="bp_code_link" href={← JsValue.ofString href}>open source</a>
            </span>
          })
      items := items.push (← jsx%{
        <li key={← JsValue.ofString key} className="bp_external_decl_item">
          <div className="bp_external_decl_head">
            <code>{ProofWidgets.Html.text written}</code>
            <span className="bp_external_decl_error">render failed</span>
          </div>
          <pre className="bp_external_decl_stmt bp_external_decl_render_error">
            {ProofWidgets.Html.text s!"Render failed: {message}"}
          </pre>
          <div className="bp_external_decl_meta bp_external_decl_rendered_meta">
            {Js.Array.ofArray metaChildren}
          </div>
        </li>
      })
  let sheet ← cast.stylesheet
  jsx%{
    <ul className="bp_code_hover_list bp_external_decl_list">
      {pure sheet}
      {Js.Array.ofArray items}
    </ul>
  }

end VersoBlueprint.Vir.DeclSnippet
