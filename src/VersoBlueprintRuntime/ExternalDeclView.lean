/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public section

/-!
Pure, dependency-free structured view IR and HTML renderer for external Lean
declarations.

Intentionally has zero `Verso`, `Lean.Elab`, `Lean.Json`, or `Std.HashMap`
dependencies so static Lean SSR, cache-backed grafts, and future browser VIR
consumers can share one canonical representation and rendering implementation.
-/

namespace VersoBlueprint.Runtime.ExternalDeclView

/-- A declaration row's status mark and tooltip. -/
structure HeaderBadge where
  /-- The declaration status class, such as `bp_external_decl_sorry`. -/
  className : String
  /-- The mark's status class suffix, such as `warning`. -/
  markSuffix : String
  symbol : String
  title : String
deriving Repr, Inhabited, DecidableEq

/-- Where a declaration comes from: a short origin label, source path tooltip,
and optional source link. -/
structure HeaderSource where
  /-- "source" for this project's code, otherwise the package that defines it. -/
  origin : String := "source"
  /-- The source path, shown as the link's tooltip. -/
  text : String
  href? : Option String := none
deriving Repr, Inhabited, DecidableEq

/-- Format of the declaration's main docstring before HTML rendering. -/
inductive DocstringFormat where
  | markdown
  | verso
deriving Repr, Inhabited, DecidableEq

/-- Rendered main docstring leaf, kept separate from member sections so an
adopted-docstring panel can omit the main docstring while keeping constructors,
fields, methods, and extends sections. -/
structure DocstringView where
  format : DocstringFormat := .markdown
  html : String
deriving Repr, Inhabited, DecidableEq

/-- One titled member section (`Constructor`, `Extends`, `Fields`, `Methods`,
`Constructors`) rendered inside a declaration card body. -/
structure SectionView where
  id : String
  label : String
  bodyHtml : String
deriving Repr, Inhabited, DecidableEq

/-- Declaration-intrinsic canonical presentation, keyed by scope-erased Lean
`Name`. Carries zero Blueprint node status, authored spelling, source link, or
realization context.

The HTML leaves (`signatureWideHtml`, `signatureNarrowHtml`, `docstring?.html`,
`sections[].bodyHtml`) contain either snippet-local hover markers (during
`.olean` capture) or final `data-verso-hover` ids (after hover-table transfer
at page/cache export). -/
structure CanonicalDeclView where
  decl : String
  kindClass : String
  kindMarker : String
  signatureWideHtml : String
  signatureNarrowHtml : String
  docstring? : Option DocstringView := none
  sections : Array SectionView := #[]
deriving Repr, Inhabited, DecidableEq

/-- Apply a leaf-level HTML transform (such as hover-id remapping or inlining)
across every HTML leaf in a canonical declaration view. -/
def CanonicalDeclView.mapHtmlLeaves (f : String → String)
    (view : CanonicalDeclView) : CanonicalDeclView := {
  view with
  signatureWideHtml := f view.signatureWideHtml
  signatureNarrowHtml := f view.signatureNarrowHtml
  docstring? := view.docstring?.map fun doc => { doc with html := f doc.html }
  sections := view.sections.map fun sec => { sec with bodyHtml := f sec.bodyHtml }
}

/-- Explicit row-level outcome for one external declaration occurrence. -/
inductive OccurrenceKind where
  | ok
  | missing
  | renderError
deriving Repr, Inhabited, DecidableEq

/-- Per-occurrence presentation record computed once in Lean from a facet's
`ExternalRef` (with `externalChecks` applied) and project context. -/
structure OccurrenceView where
  written : String
  kind : OccurrenceKind := .ok
  panelText : String := ""
  renderError? : Option String := none
  badge : HeaderBadge
  origin? : Option HeaderSource := none
  openSourceHref? : Option String := none
  adoptedDocstring : Bool := false
deriving Repr, Inhabited, DecidableEq

def escapeHtmlText (s : String) : String :=
  s.foldl (init := "") fun acc c =>
    match c with
    | '&' => acc ++ "&amp;"
    | '<' => acc ++ "&lt;"
    | '>' => acc ++ "&gt;"
    | _ => acc.push c

def escapeHtmlAttr (s : String) : String :=
  s.foldl (init := "") fun acc c =>
    match c with
    | '&' => acc ++ "&amp;"
    | '<' => acc ++ "&lt;"
    | '>' => acc ++ "&gt;"
    | '"' => acc ++ "&quot;"
    | '\'' => acc ++ "&#39;"
    | _ => acc.push c

def renderHeaderBadgeHtml (badge : HeaderBadge) : String :=
  "<span class=\"bp_external_status_badge bp_external_decl_header_status " ++
    escapeHtmlAttr badge.className ++
    " bp_code_link_status_" ++ escapeHtmlAttr badge.markSuffix ++
    "\" title=\"" ++ escapeHtmlAttr badge.title ++
    "\"><span class=\"bp_code_status_symbol\">" ++
    escapeHtmlText badge.symbol ++
    "</span></span>"

def renderHeaderOriginHtml (source : HeaderSource) : String :=
  match source.href? with
  | some href =>
    "<a class=\"bp_code_origin\" href=\"" ++ escapeHtmlAttr href ++
      "\" title=\"" ++ escapeHtmlAttr source.text ++ "\">" ++
      escapeHtmlText source.origin ++ "</a>"
  | none =>
    "<span class=\"bp_code_origin\" title=\"" ++ escapeHtmlAttr source.text ++ "\">" ++
      escapeHtmlText source.origin ++ "</span>"

def renderSectionHtml (sec : SectionView) : String :=
  "<div class=\"bp_external_decl_section\" role=\"group\" aria-labelledby=\"" ++
    escapeHtmlAttr sec.id ++
    "\"><p class=\"bp_external_decl_section_label\" id=\"" ++
    escapeHtmlAttr sec.id ++ "\">" ++
    escapeHtmlText sec.label ++ "</p>" ++ sec.bodyHtml ++ "</div>"

/-- Render one canonical declaration card with optional occurrence header badge,
optional resolved header origin, and optional main-docstring omission when the
enclosing statement block adopted the docstring. -/
def renderDeclCardHtml (view : CanonicalDeclView)
    (badge? : Option HeaderBadge := none)
    (origin? : Option HeaderSource := none)
    (omitDocstring : Bool := false) : String :=
  let badgeHtml := match badge? with
    | some badge => renderHeaderBadgeHtml badge
    | none => ""
  let originHtml := match origin? with
    | some source => renderHeaderOriginHtml source
    | none => ""
  let docHtml :=
    if omitDocstring then ""
    else (view.docstring?.map (·.html)).getD ""
  let sectionsHtml := String.join (view.sections.toList.map renderSectionHtml)
  "<div class=\"declaration decl " ++ escapeHtmlAttr view.kindClass ++
    "\" data-decl=\"" ++ escapeHtmlAttr view.decl ++
    "\" data-kind=\"" ++ escapeHtmlAttr view.kindMarker ++
    "\"><div class=\"bp_external_decl_line\">" ++
    "<div class=\"bp_external_decl_signature_wrap\">" ++
    "<div class=\"wide-only\">" ++ view.signatureWideHtml ++ "</div>" ++
    "<div class=\"narrow-only\">" ++ view.signatureNarrowHtml ++ "</div>" ++
    "</div><span class=\"bp_external_decl_end\">" ++
    badgeHtml ++ originHtml ++
    "</span></div><div class=\"bp_external_decl_body\">" ++
    docHtml ++ sectionsHtml ++ "</div></div>"

private def renderAttrs (attrs : Array (String × String)) : String :=
  attrs.foldl (init := "") fun acc (k, v) =>
    acc ++ " " ++ k ++ "=\"" ++ escapeHtmlAttr v ++ "\""

private def renderFailedRowHtml (occ : OccurrenceView) (message : String)
    (declNodeHtml : String) (anchorAttrs : Array (String × String)) : String :=
  let liAttrs := #[("class", "bp_external_decl_item")] ++ anchorAttrs
  let openSourceHtml := match occ.openSourceHref? with
    | some href =>
      "<span class=\"bp_external_decl_rendered_source\"><a class=\"bp_code_link\" href=\"" ++
        escapeHtmlAttr href ++ "\">open source</a></span>"
    | none => ""
  "<li" ++ renderAttrs liAttrs ++ ">" ++
    "<div class=\"bp_external_decl_head\">" ++ declNodeHtml ++
    "<span class=\"bp_external_decl_error\">render failed</span></div>" ++
    "<pre class=\"bp_external_decl_stmt bp_external_decl_render_error\">Render failed: " ++
    escapeHtmlText message ++ "</pre>" ++
    "<div class=\"bp_external_decl_meta bp_external_decl_rendered_meta\">" ++
    "<span class=\"bp_external_status_badge bp_external_decl_footer_status bp_external_decl_error\">render failed</span>" ++
    openSourceHtml ++ "</div></li>"

/-- Render one external declaration list item (`<li>...</li>`) from a precomputed
occurrence record and optional canonical declaration view. Missing and explicit
render-error occurrences always take precedence over any stored canonical view. -/
def renderDeclRowHtml (occ : OccurrenceView) (view? : Option CanonicalDeclView)
    (declNodeHtml? : Option String := none)
    (anchorAttrs : Array (String × String) := #[]) : String :=
  let declNodeHtml := declNodeHtml?.getD ("<code>" ++ escapeHtmlText occ.written ++ "</code>")
  match occ.kind with
  | .missing =>
    let liAttrs := #[("class", "bp_external_decl_item")] ++ anchorAttrs
    let panelText := if occ.panelText.isEmpty then "missing declaration" else occ.panelText
    "<li" ++ renderAttrs liAttrs ++ ">" ++
      "<div class=\"bp_external_decl_head\">" ++ declNodeHtml ++
      "<span class=\"" ++ escapeHtmlAttr occ.badge.className ++ "\">" ++
      escapeHtmlText panelText ++ "</span></div>" ++
      "<pre class=\"bp_external_decl_stmt bp_code_hover_none\">" ++
      "declaration not found (not present in Lean environment at registration)</pre></li>"
  | .renderError =>
    let msg := occ.renderError?.getD "render failed"
    renderFailedRowHtml occ msg declNodeHtml anchorAttrs
  | .ok =>
    match view? with
    | none =>
      let msg := occ.renderError?.getD s!"module unavailable for {occ.written}"
      renderFailedRowHtml occ msg declNodeHtml anchorAttrs
    | some view =>
      let cardHtml := renderDeclCardHtml view (some occ.badge) occ.origin?
        (omitDocstring := occ.adoptedDocstring)
      if occ.adoptedDocstring then
        let liAttrs :=
          #[("class", "bp_external_decl_item bp_external_decl_item_rendered bp_external_decl_docstring_adopted")] ++
            anchorAttrs
        "<li" ++ renderAttrs liAttrs ++ ">" ++
          "<div class=\"bp_external_decl_rendered\">" ++ cardHtml ++ "</div>" ++
          "<p class=\"bp_external_decl_adopted_note\">Its docstring is the statement above.</p></li>"
      else
        let liAttrs := #[("class", "bp_external_decl_item bp_external_decl_item_rendered")] ++ anchorAttrs
        "<li" ++ renderAttrs liAttrs ++ ">" ++
          "<div class=\"bp_external_decl_rendered\">" ++ cardHtml ++ "</div></li>"

def renderDeclListHtml (rows : Array String) : String :=
  if rows.isEmpty then ""
  else
    "<ul class=\"bp_code_hover_list bp_external_decl_list\">" ++
      String.join rows.toList ++ "</ul>"

end VersoBlueprint.Runtime.ExternalDeclView
