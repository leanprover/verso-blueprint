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

private def renderDeclSnippet (cast : CastRenderState)
    (payload : DenseSubVersoExport × ManualDeclSnippet)
    (badge? : Option DeclHeaderBadge) (origin? : Option DeclHeaderOrigin) : ReactM Node := do
  let (exports, snippet) := payload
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
into a `<ul class="bp_code_hover_list bp_external_decl_list">` in the popup's Cast context.
Only inline extensions outside Cast's subset use a generated HTML fragment. -/
def renderDeclList
    (cast : CastRenderState)
    (rows : Array LoadedDeclRow) : ReactM Node := do
  let renderInline : Array (Verso.Doc.Block Verso.Genre.Manual) ⊕ String → ReactM Node
    | .inl body => cast.renderBlocks body
    | .inr html => do
      let content ← js%{ "__html" := ← JsValue.ofString html }
      let props ← js%{ "dangerouslySetInnerHTML" := content }
      jsx%{<div @props={props}></div>}
  let out := VersoBlueprint.Vir.Manual.markup
  let items ← rows.mapIdxM fun i row =>
    row.render out s!"row:{i}" (renderDeclSnippet cast) renderInline
  DeclRow.renderList out items

end VersoBlueprint.Vir.DeclSnippet
