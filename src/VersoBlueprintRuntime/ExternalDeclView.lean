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

/-- Escape a double-quoted HTML attribute value, matching `Lean.Html.render`. -/
def escapeHtmlAttr (s : String) : String :=
  s.foldl (init := "") fun acc c =>
    match c with
    | '&' => acc ++ "&amp;"
    | '"' => acc ++ "&quot;"
    | _ => acc.push c

/-- Pure, dependency-free HTML tree parameterized by an optional embedded node
type (`Empty` for string rendering, `Verso.Output.Html` for static Verso pages
so `VersoManual.Html.relativize` rewrites every `<a>` href cleanly). -/
inductive HtmlNode (α : Type := Empty) where
  | raw (html : String)
  | text (value : String)
  | elem (tag : String) (attrs : Array (String × String)) (children : Array (HtmlNode α))
  | seq (items : Array (HtmlNode α))
  | embed (value : α)
deriving Repr, Inhabited

private def renderAttrs (attrs : Array (String × String)) : String :=
  attrs.foldl (init := "") fun acc (k, v) =>
    acc ++ " " ++ k ++ "=\"" ++ escapeHtmlAttr v ++ "\""

partial def HtmlNode.toHtmlStringWith (renderEmbed : α → String) : HtmlNode α → String
  | .raw html => html
  | .text value => escapeHtmlText value
  | .elem tag attrs children =>
    "<" ++ tag ++ renderAttrs attrs ++ ">" ++
      String.join (children.toList.map (toHtmlStringWith renderEmbed)) ++
      "</" ++ tag ++ ">"
  | .seq items =>
    String.join (items.toList.map (toHtmlStringWith renderEmbed))
  | .embed value => renderEmbed value

def HtmlNode.toHtmlString (node : HtmlNode Empty) : String :=
  node.toHtmlStringWith (fun e => nomatch e)

def renderHeaderBadgeNode (badge : HeaderBadge) : HtmlNode α :=
  .elem "span" #[
    ("class", s!"bp_external_status_badge bp_external_decl_header_status {badge.className} bp_code_link_status_{badge.markSuffix}"),
    ("title", badge.title)
  ] #[
    .elem "span" #[("class", "bp_code_status_symbol")] #[.text badge.symbol]
  ]

def renderHeaderBadgeHtml (badge : HeaderBadge) : String :=
  (renderHeaderBadgeNode (α := Empty) badge).toHtmlString

def renderHeaderOriginNode (source : HeaderSource) : HtmlNode α :=
  match source.href? with
  | some href =>
    .elem "a" #[("class", "bp_code_origin"), ("href", href), ("title", source.text)] #[
      .text source.origin
    ]
  | none =>
    .elem "span" #[("class", "bp_code_origin"), ("title", source.text)] #[
      .text source.origin
    ]

def renderHeaderOriginHtml (source : HeaderSource) : String :=
  (renderHeaderOriginNode (α := Empty) source).toHtmlString

def renderSectionNode (sec : SectionView) : HtmlNode α :=
  .elem "div" #[
    ("class", "bp_external_decl_section"),
    ("role", "group"),
    ("aria-labelledby", sec.id)
  ] #[
    .elem "p" #[("class", "bp_external_decl_section_label"), ("id", sec.id)] #[.text sec.label],
    .raw sec.bodyHtml
  ]

def renderSectionHtml (sec : SectionView) : String :=
  (renderSectionNode (α := Empty) sec).toHtmlString

/-- Render one canonical declaration card as a structured `HtmlNode`. -/
def renderDeclCardNode (view : CanonicalDeclView)
    (badge? : Option HeaderBadge := none)
    (origin? : Option HeaderSource := none)
    (omitDocstring : Bool := false) : HtmlNode α :=
  let endChildren : Array (HtmlNode α) :=
    (badge?.map renderHeaderBadgeNode).toArray ++
      (origin?.map renderHeaderOriginNode).toArray
  let bodyChildren : Array (HtmlNode α) :=
    (if omitDocstring then #[] else (view.docstring?.map (fun doc => HtmlNode.raw doc.html)).toArray) ++
      view.sections.map renderSectionNode
  .elem "div" #[
    ("class", s!"declaration decl {view.kindClass}"),
    ("data-decl", view.decl),
    ("data-kind", view.kindMarker)
  ] #[
    .elem "div" #[("class", "bp_external_decl_line")] #[
      .elem "div" #[("class", "bp_external_decl_signature_wrap")] #[
        .elem "div" #[("class", "wide-only")] #[.raw view.signatureWideHtml],
        .elem "div" #[("class", "narrow-only")] #[.raw view.signatureNarrowHtml]
      ],
      .elem "span" #[("class", "bp_external_decl_end")] endChildren
    ],
    .elem "div" #[("class", "bp_external_decl_body")] bodyChildren
  ]

/-- Render one canonical declaration card with optional occurrence header badge,
optional resolved header origin, and optional main-docstring omission when the
enclosing statement block adopted the docstring. -/
def renderDeclCardHtml (view : CanonicalDeclView)
    (badge? : Option HeaderBadge := none)
    (origin? : Option HeaderSource := none)
    (omitDocstring : Bool := false) : String :=
  (renderDeclCardNode (α := Empty) view badge? origin? omitDocstring).toHtmlString

private def renderFailedRowNode (occ : OccurrenceView) (message : String)
    (declNode : HtmlNode α) (anchorAttrs : Array (String × String)) : HtmlNode α :=
  let liAttrs := #[("class", "bp_external_decl_item")] ++ anchorAttrs
  let openSourceNodes : Array (HtmlNode α) := match occ.openSourceHref? with
    | some href => #[
        .elem "span" #[("class", "bp_external_decl_rendered_source")] #[
          .elem "a" #[("class", "bp_code_link"), ("href", href)] #[.text "open source"]
        ]
      ]
    | none => #[]
  .elem "li" liAttrs #[
    .elem "div" #[("class", "bp_external_decl_head")] #[
      declNode,
      .elem "span" #[("class", "bp_external_decl_error")] #[.text "render failed"]
    ],
    .elem "pre" #[("class", "bp_external_decl_stmt bp_external_decl_render_error")] #[
      .text ("Render failed: " ++ message)
    ],
    .elem "div" #[("class", "bp_external_decl_meta bp_external_decl_rendered_meta")] (#[
      .elem "span" #[("class", "bp_external_status_badge bp_external_decl_footer_status bp_external_decl_error")] #[
        .text "render failed"
      ]
    ] ++ openSourceNodes)
  ]

/-- Render one external declaration list item (`<li>...</li>`) as a structured
`HtmlNode` from a precomputed occurrence record and optional canonical view.
Missing and explicit render-error occurrences always take precedence over any
stored canonical view. -/
def renderDeclRowNode (occ : OccurrenceView) (view? : Option CanonicalDeclView)
    (declNode? : Option (HtmlNode α) := none)
    (anchorAttrs : Array (String × String) := #[]) : HtmlNode α :=
  let declNode := declNode?.getD (.elem "code" #[] #[.text occ.written])
  match occ.kind with
  | .missing =>
    let liAttrs := #[("class", "bp_external_decl_item")] ++ anchorAttrs
    let panelText := if occ.panelText.isEmpty then "missing declaration" else occ.panelText
    .elem "li" liAttrs #[
      .elem "div" #[("class", "bp_external_decl_head")] #[
        declNode,
        .elem "span" #[("class", occ.badge.className)] #[.text panelText]
      ],
      .elem "pre" #[("class", "bp_external_decl_stmt bp_code_hover_none")] #[
        .text "declaration not found (not present in Lean environment at registration)"
      ]
    ]
  | .renderError =>
    let msg := occ.renderError?.getD "render failed"
    renderFailedRowNode occ msg declNode anchorAttrs
  | .ok =>
    match view? with
    | none =>
      let msg := occ.renderError?.getD s!"module unavailable for {occ.written}"
      renderFailedRowNode occ msg declNode anchorAttrs
    | some view =>
      let cardNode := renderDeclCardNode view (some occ.badge) occ.origin?
        (omitDocstring := occ.adoptedDocstring)
      if occ.adoptedDocstring then
        let liAttrs :=
          #[("class", "bp_external_decl_item bp_external_decl_item_rendered bp_external_decl_docstring_adopted")] ++
            anchorAttrs
        .elem "li" liAttrs #[
          .elem "div" #[("class", "bp_external_decl_rendered")] #[cardNode],
          .elem "p" #[("class", "bp_external_decl_adopted_note")] #[
            .text "Its docstring is the statement above."
          ]
        ]
      else
        let liAttrs := #[("class", "bp_external_decl_item bp_external_decl_item_rendered")] ++ anchorAttrs
        .elem "li" liAttrs #[
          .elem "div" #[("class", "bp_external_decl_rendered")] #[cardNode]
        ]

def renderDeclRowHtml (occ : OccurrenceView) (view? : Option CanonicalDeclView)
    (declNodeHtml? : Option String := none)
    (anchorAttrs : Array (String × String) := #[]) : String :=
  (renderDeclRowNode (α := Empty) occ view? (declNodeHtml?.map HtmlNode.raw) anchorAttrs).toHtmlString

def renderDeclListNode (rows : Array (HtmlNode α)) : HtmlNode α :=
  if rows.isEmpty then .seq #[]
  else .elem "ul" #[("class", "bp_code_hover_list bp_external_decl_list")] rows

def renderDeclListHtml (rows : Array String) : String :=
  (renderDeclListNode (α := Empty) (rows.map HtmlNode.raw)).toHtmlString

end VersoBlueprint.Runtime.ExternalDeclView
