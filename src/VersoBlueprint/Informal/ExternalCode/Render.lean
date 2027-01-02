/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Verso
public import VersoManual
public import VersoBlueprint.DeclSnippet.Render
public import VersoBlueprint.Informal.Block.Common
public import VersoBlueprint.Informal.ExternalCode.Data
public import VersoBlueprint.Informal.LeanCodeLink

public section

namespace Informal.ExternalCode

open Verso Doc
open Lean

private structure LinkedExternalDecl where
  decl : Data.ExternalRef
  href : Option String := none
  anchorAttrs : Array (String × String) := #[]

/-- Build the small render model used by both preview and panel rows. -/
private def linkedExternalDecl
    (getDeclHref : Name → Option String)
    (getDeclAnchorAttrs : Data.ExternalRef → Array (String × String))
    (decl : Data.ExternalRef) : LinkedExternalDecl :=
  {
    decl
    href := decl.href? getDeclHref
    anchorAttrs := getDeclAnchorAttrs decl
  }

/--
Status-derived rendering data for one linked external declaration.

The panel badge and rendered footer intentionally share one view so status
wording and CSS classification cannot drift between compact and expanded rows.
-/
private structure ExternalDeclStatusView where
  className : String
  panelText : String

private def renderFailedStatus : ExternalDeclStatusView :=
  { className := "bp_external_decl_error", panelText := "render failed" }

private def externalDeclStatusView (decl : Data.ExternalRef) : ExternalDeclStatusView :=
  if (externalRenderFailure? decl).isSome then renderFailedStatus
  else
    let statusView := declarationStatusPresentation decl.provedStatus decl.present
    { className := statusView.badge.className, panelText := statusView.externalPanelText }

private def externalDeclNode (item : LinkedExternalDecl) : Output.Html :=
  let declTxt := html%{<code>{Lean.Html.text s!"{item.decl.written}"}</code>}
  if let some href := item.href then
    Informal.LeanCodeLink.renderResolved
      item.decl.canonical declTxt "" (some href)
      (previewTitle := s!"{item.decl.canonical}")
  else
    declTxt

private structure ExternalDeclRowData where
  liAttrs : Array (String × String) := #[]
  head : Output.Html := .empty
  body : Output.Html := .empty
  footer : Output.Html := .empty

private def externalDeclHead (item : LinkedExternalDecl) (status : ExternalDeclStatusView) : Output.Html :=
  html%{
    <div class="bp_external_decl_head">
      {externalDeclNode item}
      <span class={status.className}>{Lean.Html.text status.panelText}</span>
    </div>
  }

private def renderFailureFooter (href? : Option String) : Output.Html :=
  html%{
    <div class="bp_external_decl_meta bp_external_decl_rendered_meta">
      <span class={s!"bp_external_status_badge bp_external_decl_footer_status {renderFailedStatus.className}"}>
        {Lean.Html.text renderFailedStatus.panelText}
      </span>
      {if let some href := href? then
        html%{<span class="bp_external_decl_rendered_source"><a class="bp_code_link" href={href}>open source</a></span>}
       else .empty}
    </div>
  }

/-- Canonical snippet lookup `(exports, snippet)` keyed by declaration `Name`. -/
abbrev DeclSnippetLookup :=
  Name → Option (VersoBlueprint.DeclSnippet.DenseSubVersoExport × VersoBlueprint.DeclSnippet.ManualDeclSnippet)

private abbrev RenderSnippet (m : Type → Type) :=
  VersoBlueprint.DeclSnippet.DenseSubVersoExport → VersoBlueprint.DeclSnippet.ManualDeclSnippet →
    Option VersoBlueprint.DeclSnippet.DeclHeaderBadge → Option VersoBlueprint.DeclSnippet.DeclHeaderOrigin → m Output.Html

private def renderWithHovers [Monad m] [MonadStateOf (Verso.Code.Hover.State Output.Html) m] :
    RenderSnippet m :=
  fun exports snippet badge origin =>
    Informal.DeclSnippet.renderDeclSnippetHtmlWithHovers exports snippet badge origin

private def missingExternalDeclBody : Output.Html :=
  html%{
    <pre class="bp_external_decl_stmt bp_code_hover_none">
      {Lean.Html.text s!"declaration not found ({Data.ExternalDeclLookupError.message .notPresentAtRegistration})"}
    </pre>
  }

/-- Said in place of a docstring that the block shows as its statement. -/
private def adoptedDocstringNote : Output.Html :=
  html%{<p class="bp_external_decl_adopted_note">Its docstring is the statement above.</p>}

/-- A row renders its declaration's docstring unless the block adopted it as its
statement (`adoptedDocstring?`), in which case a note stands in for it. -/
private def externalDeclRowDataWith [Monad m]
    (lookupSnippet : DeclSnippetLookup)
    (renderSnippet : RenderSnippet m)
    (adoptedDocstring? : Option Name)
    (item : LinkedExternalDecl) : m ExternalDeclRowData := do
  match resolveDeclRow lookupSnippet item.decl with
  | .inlineCode impossible => nomatch impossible
  | .missing _ =>
    pure {
      liAttrs := #[("class", "bp_external_decl_item")] ++ item.anchorAttrs
      head := externalDeclHead item (externalDeclStatusView item.decl)
      body := missingExternalDeclBody
    }
  | .renderError _ message href? =>
    pure {
      liAttrs := #[("class", "bp_external_decl_item")] ++ item.anchorAttrs
      head := externalDeclHead item renderFailedStatus
      body := .element "pre" #[("class", "bp_external_decl_stmt bp_external_decl_render_error")]
        (.text s!"Render failed: {message}")
      footer := renderFailureFooter href?
    }
  | .snippet (exports, snippet) badge origin =>
    let html ← renderSnippet exports snippet badge origin
    let body : Output.Html := .element "div" #[("class", "bp_external_decl_rendered")] html
    if adoptedDocstring? == some item.decl.canonical then
      pure {
        liAttrs := #[("class",
          "bp_external_decl_item bp_external_decl_item_rendered bp_external_decl_docstring_adopted")] ++
          item.anchorAttrs
        body
        footer := adoptedDocstringNote
      }
    else
      pure {
        liAttrs := #[("class", "bp_external_decl_item bp_external_decl_item_rendered")] ++ item.anchorAttrs
        body
      }

private def renderExternalDeclRow (row : ExternalDeclRowData) : Output.Html :=
  html%{
    <li {...row.liAttrs}>
      {row.head}
      {row.body}
      {row.footer}
    </li>
  }

/--
Render external declaration rows while leaving the declaration body strategy
abstract.

Isolated preview rendering passes the self-contained body renderer. Normal page
rendering and graft rendering pass direct hover-table body renderers,
but all paths share the row status, anchors, and footer layout.
-/
private def renderExternalDeclRowsWith [Monad m]
    (lookupSnippet : DeclSnippetLookup)
    (renderSnippet : RenderSnippet m)
    (linkedDecls : Array LinkedExternalDecl)
    (adoptedDocstring? : Option Name := none) : m (Array Output.Html) :=
  linkedDecls.mapM fun item => do
    let rowData ← externalDeclRowDataWith lookupSnippet renderSnippet adoptedDocstring? item
    pure <| renderExternalDeclRow rowData

private def renderExternalDeclRows
    (lookupSnippet : DeclSnippetLookup)
    (linkedDecls : Array LinkedExternalDecl)
    (adoptedDocstring? : Option Name) : Array Output.Html :=
  Id.run <| renderExternalDeclRowsWith lookupSnippet
    (fun exports snippet badge origin =>
      pure <| Informal.DeclSnippet.renderDeclSnippetSelfContained exports snippet badge origin)
    linkedDecls adoptedDocstring?

private def renderExternalDeclList (rows : Array Output.Html) : Output.Html :=
  html%{<ul class="bp_code_hover_list bp_external_decl_list">{Output.Html.seq rows}</ul>}

private abbrev ExternalDeclHoverRender :=
  StateM (Verso.Code.Hover.State Output.Html)

/--
Render the canonical hover-preview body for external Lean code references.

Callers with a destination hover table use `renderPreviewHtmlWithHovers`.
This standalone variant embeds the hovers. `adoptedDocstring?` names a declaration
whose docstring the block shows as its statement.
-/
def renderPreviewHtml
    (externalDecls : Array Data.ExternalRef)
    (lookupSnippet : DeclSnippetLookup)
    (getDeclHref : Name → Option String := fun _ => none)
    (getDeclAnchorAttrs : Data.ExternalRef → Array (String × String) := fun _ => #[])
    (adoptedDocstring? : Option Name := none) : Output.Html :=
  if externalDecls.isEmpty then
    .empty
  else
    let linkedDecls := externalDecls.map (linkedExternalDecl getDeclHref getDeclAnchorAttrs)
    renderExternalDeclList <| renderExternalDeclRows lookupSnippet linkedDecls adoptedDocstring?

/--
Register highlighted-code hovers in the destination document's `hoverState`.
Grafts and Slides continue the same table across panels and rendered fragments.
Canonical entries retain the docstring. A facet that shows it as prose can
request a separate panel with the adoption note.
-/
def renderPreviewHtmlWithHovers
    (externalDecls : Array Data.ExternalRef)
    (hoverState : Verso.Code.Hover.State Output.Html)
    (lookupSnippet : DeclSnippetLookup)
    (getDeclHref : Name → Option String := fun _ => none)
    (adoptedDocstring? : Option Name := none) :
    Output.Html × Verso.Code.Hover.State Output.Html :=
  if externalDecls.isEmpty then
    (.empty, hoverState)
  else
    let linkedDecls := externalDecls.map (linkedExternalDecl getDeclHref (fun _ => #[]))
    let (rows, hoverState) :=
      (renderExternalDeclRowsWith (m := ExternalDeclHoverRender) lookupSnippet
        renderWithHovers linkedDecls adoptedDocstring?).run hoverState
    (renderExternalDeclList rows, hoverState)

/--
Render an external-code panel into a real page `Html.State`.

This is the normal page-rendering path for `(lean := ...)` references. It renders
directly from canonical `DeclSnippet` payloads into Verso's page hover table, so
repeated external declaration docstrings are emitted once per page without any
intermediate hover-marker rewriting.
-/
def renderPanelWithPageHovers [Monad m] (panelHeader : CodePanelHeader)
    (summaryTitle : String) (indicator : Output.Html)
    (externalDecls : Array Data.ExternalRef)
    (lookupSnippet : DeclSnippetLookup)
    (getDeclHref : Name → Option String)
    (getDeclAnchorAttrs : Data.ExternalRef → Array (String × String) := fun _ => #[])
    (folded : Bool := false)
    (adoptedDocstring? : Option Name := none) :
    Verso.Doc.Html.HtmlT Verso.Genre.Manual m Output.Html := do
  if externalDecls.isEmpty then
    pure .empty
  else
    let linkedDecls := externalDecls.map (linkedExternalDecl getDeclHref getDeclAnchorAttrs)
    let rows ← renderExternalDeclRowsWith lookupSnippet
      renderWithHovers linkedDecls adoptedDocstring?
    pure <| mkCodePanel panelHeader summaryTitle indicator
      (renderExternalDeclList rows)
      (folded := folded)

end Informal.ExternalCode
