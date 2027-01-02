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

/-- Canonical snippet lookup `(exports, snippet)` keyed by declaration `Name`. -/
abbrev DeclSnippetLookup :=
  Name → Option (VersoBlueprint.DeclSnippet.DenseSubVersoExport × VersoBlueprint.DeclSnippet.ManualDeclSnippet)

private abbrev RenderSnippet (m : Type → Type) :=
  VersoBlueprint.DeclSnippet.DenseSubVersoExport → VersoBlueprint.DeclSnippet.ManualDeclSnippet →
    Option VersoBlueprint.DeclSnippet.DeclHeaderBadge → Option VersoBlueprint.DeclSnippet.DeclHeaderOrigin → m Output.Html

/-- All static destinations use the shared declaration list. The page can
supply permanent anchors and name links. The hover table stays in `m`. -/
private def renderExternalDeclList [Monad m] (lookupSnippet : DeclSnippetLookup)
    (renderSnippet : RenderSnippet m)
    (decls : Array Data.ExternalRef)
    (getDeclHref : Name → Option String)
    (getDeclAnchorAttrs : Data.ExternalRef → Array (String × String))
    (adoptedDocstring? : Option Name) : m Output.Html := do
  if decls.isEmpty then return .empty
  let rows ← decls.mapM fun decl => do
    let linkName (name : Output.Html) := match decl.boundName?, decl.href? getDeclHref with
      | some selected, some href =>
        LeanCodeLink.renderResolved selected name "" (some href)
          (previewTitle := s!"{selected}")
      | _, _ => name
    (resolveDeclRow lookupSnippet decl).render htmlMarkup ""
      (fun (exports, snippet) => renderSnippet exports snippet)
      (fun impossible => nomatch impossible)
      { anchors := getDeclAnchorAttrs decl, linkName, adopted := decl.boundName?.any (adoptedDocstring? == some ·) }
  VersoBlueprint.DeclSnippet.DeclRow.renderList htmlMarkup rows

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
  Id.run <| renderExternalDeclList lookupSnippet
    (fun exports snippet badge origin =>
      pure <| DeclSnippet.renderDeclSnippetSelfContained exports snippet badge origin)
    externalDecls getDeclHref getDeclAnchorAttrs adoptedDocstring?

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
  (renderExternalDeclList (m := StateM (Verso.Code.Hover.State Output.Html))
    lookupSnippet DeclSnippet.renderDeclSnippetHtmlWithHovers externalDecls getDeclHref
    (fun _ => #[]) adoptedDocstring?).run hoverState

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
    let body ← renderExternalDeclList lookupSnippet DeclSnippet.renderDeclSnippetHtmlWithHovers
      externalDecls getDeclHref getDeclAnchorAttrs adoptedDocstring?
    pure <| mkCodePanel panelHeader summaryTitle indicator body (folded := folded)

end Informal.ExternalCode
