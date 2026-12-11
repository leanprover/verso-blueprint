/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintRuntime.DeclSnippet
public import VersoCast.Manual
public import VersoCast.Manual.Codec
public import VersoCast.Highlighting
public import VersoCast.Renderer
public import Vir.React
public import Vir.ProofWidgets.Jsx

/-!
Browser-side React renderer for Blueprint external declaration snippets over
`VersoCast.Manual` and `VersoCast.Highlighting.renderExport`.

Consumes revisioned `ManualDeclChunk` payloads decoded via VIR `json-safe-v1`
and renders them directly into React nodes using Blueprint's existing CSS
classes, VersoCast's zero-specificity `:where()` stylesheet, and the site's
project-scoped KaTeX leaf (`createMathComponent`).
-/

public section
namespace VersoBlueprint.Vir.DeclSnippet

open Lean.Vir Lean.Vir.React SubVerso.Highlighting
open VersoBlueprint.DeclSnippet
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

/-- Concrete dense `SubVerso.Highlighting.Export` table matching the generator. -/
abbrev DenseSubVersoExport :=
  DenseExport Token Export.MessageContents Export.Goal Export.Highlighted

/-- Concrete Blueprint declaration snippet types over `Verso.Doc.Block Verso.Genre.Manual`. -/
abbrev ManualDeclMember := DeclMember (Verso.Doc.Block Verso.Genre.Manual)
abbrev ManualDeclSection := DeclSection (Verso.Doc.Block Verso.Genre.Manual)
abbrev ManualDeclSnippet := DeclSnippet (Verso.Doc.Block Verso.Genre.Manual)
abbrev ManualDeclChunk := DeclChunk DenseSubVersoExport (Verso.Doc.Block Verso.Genre.Manual)

/-- Occurrence-specific status badge passed as a typed React prop (no HTML slot splicing). -/
structure DeclHeaderBadge where
  className : String
  markSuffix : String
  symbol : String
  title : String
deriving Repr, Inhabited, DecidableEq

/-- Occurrence-specific source origin link passed as a typed React prop. -/
structure DeclHeaderOrigin where
  origin : String := "source"
  text : String
  href? : Option String := none
deriving Repr, Inhabited, DecidableEq

/-- Effective presentation kind/keyword respecting `#549` body-hidden recovery. -/
private def presentationOf (snippet : ManualDeclSnippet) : String × String × String :=
  let effectiveKind := snippet.originalKind?.getD snippet.declKind
  let safetyPrefix :=
    if snippet.modifiers.contains .«unsafe» then "unsafe "
    else if snippet.modifiers.contains .«partial» then "partial "
    else ""
  match effectiveKind with
  | .«theorem» => ("theorem", "theorem", "theorem")
  | .«abbrev» => ("def abbrev", "abbrev", s!"{safetyPrefix}abbrev")
  | .«def» => ("def", "def", s!"{safetyPrefix}def")
  | .«opaque» => ("opaque", "opaque", "opaque")
  | .«axiom» => ("axiom", "axiom", "axiom")
  | .«structure» => ("structure", "structure", "structure")
  | .«class» => ("class", "class", "class")
  | .«inductive» => ("inductive", "inductive", "inductive")
  | .ctor => ("constructor", "constructor", "constructor")
  | .recursor => ("recursor", "recursor", "recursor")
  | .primitive => ("primitive", "primitive", "primitive")

private def renderCastStylesheet (styles : VersoCast.Renderer.Styles) : ReactM Node := do
  let props ← Js.Object.empty
  Js.Object.set props styles.strings.keys.href styles.sheetId
  Js.Object.set props styles.strings.keys.precedence styles.sheetId
  Node.createElement (← ElementType.tag styles.strings.values.styleTag) props
    (← Js.Array.ofArray #[← Node.text styles.sheet])

private def mathModeOfJson? (j : Lean.Json) : Option Lean.Doc.MathMode :=
  match j.getStr? with
  | .ok "inline" => some .inline
  | .ok "display" => some .display
  | _ => none

/-- Extend `VersoCast.Manual.createRenderers` with Blueprint docstring inline
extensions (`bpMath`, `bpExternalImage`, and `Informal.Inline.informal`) and
the project's KaTeX math leaf. -/
def createBlueprintManualRenderers
    (styles : VersoCast.Renderer.Styles)
    (mathComponent? : Option (FunctionComponent Props)) :
    ReactM (VersoCast.Renderer.Renderers Verso.Genre.Manual) := do
  let base ← VersoCast.Manual.createRenderers styles
  return { base with
    mathComponent?
    renderInline? := fun key ext children => do
      if ext.name == `Informal.Math.Inline.bpMath then
        let .ok modeJson := ext.data.getObjVal? "mode" | return none
        let some mode := mathModeOfJson? modeJson | return none
        let .ok source := ext.data.getObjValAs? String "source" | return none
        return some (← VersoCast.Renderer.renderMath styles key mode source #[] mathComponent?)
      else if ext.name == `Informal.Docstring.Inline.bpExternalImage then
        let .ok url := ext.data.getObjValAs? String "url" | return none
        let .ok alt := ext.data.getObjValAs? String "alt" | return none
        return some (← jsx%{<img key={← JsValue.ofString key}
          src={← JsValue.ofString url} alt={← JsValue.ofString alt}/>})
      else if ext.name == `Informal.Inline.informal then
        let label? : Option String :=
          match ext.data.getObjValAs? Lean.Name "label" with
          | .ok n => some (n.toString (escape := false))
          | .error _ => (ext.data.getObjValAs? String "label").toOption
        let some label := label? | return none
        let renderedChildren ← children ()
        let body ← if renderedChildren.isEmpty then
          pure #[← jsx%{<code key="lbl">{ProofWidgets.Html.text label}</code>}]
        else
          pure renderedChildren
        let props ← js%{
          "key" := (← JsValue.ofString key),
          "className" := (← js#"bp_inline_preview_ref"),
          "data-bp-preview-id" := (← JsValue.ofString label),
          "data-bp-preview-key" := (← JsValue.ofString s!"{label}--statement")
        }
        return some (← jsx%{<span @props={props}>{Js.Array.ofArray body}</span>})
      else
        base.renderInline? key ext children
  }

private def renderSignaturePre
    (exports : DenseSubVersoExport)
    (keywordText : String)
    (codeRoot : Nat)
    (key : String) : ReactM Node := do
  let highlighted ← match ← VersoCast.Highlighting.renderExport exports.tokens exports.code codeRoot s!"{key}:hl" with
    | some node => pure node
    | none => Node.text (← js#"")
  jsx%{
    <pre key={← JsValue.ofString key} className="bp_external_decl_signature signature hl lean block">
      <code className="hl lean">
        <span className="keyword token">{ProofWidgets.Html.text keywordText}</span>
        {ProofWidgets.Html.text " "}
        {pure highlighted}
      </code>
    </pre>
  }

private def renderSignatureWrap
    (exports : DenseSubVersoExport)
    (keywordText : String)
    (snippet : ManualDeclSnippet) : ReactM Node := do
  let wide ← renderSignaturePre exports keywordText snippet.signatureWide "sig-wide"
  match snippet.signatureNarrow? with
  | none =>
    jsx%{
      <div key="sig" className="bp_external_decl_signature_wrap">
        {pure wide}
      </div>
    }
  | some narrowId =>
    let narrow ← renderSignaturePre exports keywordText narrowId "sig-narrow"
    jsx%{
      <div key="sig" className="bp_external_decl_signature_wrap">
        <div key="wide" className="wide-only">{pure wide}</div>
        <div key="narrow" className="narrow-only">{pure narrow}</div>
      </div>
    }

private def renderBadge? (badge? : Option DeclHeaderBadge) : ReactM (Option Node) := do
  let some badge := badge? | return none
  let cls := s!"bp_external_status_badge bp_external_decl_header_status {badge.className} bp_code_link_status_{badge.markSuffix}"
  return some (← jsx%{
    <span key="badge" className={← JsValue.ofString cls} title={← JsValue.ofString badge.title}>
      <span className="bp_code_status_symbol">{ProofWidgets.Html.text badge.symbol}</span>
    </span>
  })

private def renderOrigin? (origin? : Option DeclHeaderOrigin) : ReactM (Option Node) := do
  let some origin := origin? | return none
  match origin.href? with
  | some href =>
    return some (← jsx%{
      <a key="origin" className="bp_code_origin"
        href={← JsValue.ofString href}
        title={← JsValue.ofString origin.text}>
        {ProofWidgets.Html.text origin.origin}
      </a>
    })
  | none =>
    return some (← jsx%{
      <span key="origin" className="bp_code_origin" title={← JsValue.ofString origin.text}>
        {ProofWidgets.Html.text origin.origin}
      </span>
    })

private def renderDocBlocks?
    (styles : VersoCast.Renderer.Styles)
    (renderers : VersoCast.Renderer.Renderers Verso.Genre.Manual)
    (key : String)
    (blocks? : Option (Array (Verso.Doc.Block Verso.Genre.Manual)))
    (wrapDocs : Bool := false) :
    ReactM (Option Node) := do
  let some blocks := blocks? | return none
  if blocks.isEmpty then return none
  let body ← VersoCast.Renderer.renderBlocks styles blocks { chrome := .bare } renderers
  let inner ← jsx%{<div key={← JsValue.ofString s!"{key}:ds"} className="docstring">{pure body}</div>}
  if wrapDocs then
    return some (← jsx%{<div key={← JsValue.ofString key} className="docs">{pure inner}</div>})
  else
    return some (← jsx%{<div key={← JsValue.ofString key} className="docstring">{pure body}</div>})

private def renderMember
    (styles : VersoCast.Renderer.Styles)
    (renderers : VersoCast.Renderer.Renderers Verso.Genre.Manual)
    (exports : DenseSubVersoExport)
    (sectionKind : DeclSectionKind)
    (key : String)
    (member : ManualDeclMember) : ReactM Node := do
  let sigNode ← match ← VersoCast.Highlighting.renderExport exports.tokens exports.code member.signature s!"{key}:sig" with
    | some node => pure node
    | none => Node.text (← JsValue.ofString member.name)
  let docs? ← renderDocBlocks? styles renderers s!"{key}:docs" member.docstring? (wrapDocs := true)
  match sectionKind with
  | .constructors =>
    let mut children : Array Node := #[
      ← jsx%{<pre key="sig" className="name-and-type hl lean"><code className="hl lean">{pure sigNode}</code></pre>}
    ]
    if let some docs := docs? then children := children.push docs
    jsx%{<div key={← JsValue.ofString key} className="constructor">{Js.Array.ofArray children}</div>}
  | _ =>
    let visNodes : Array Node ← match member.visibility with
      | .«private» => pure #[
          ← jsx%{<span key="vis" className="keyword token">private</span>},
          ← Node.text (← js#" ")
        ]
      | _ => pure #[]
    let mut sigChildren := visNodes
    sigChildren := sigChildren.push sigNode
    let mut children : Array Node := #[
      ← jsx%{<pre key="sig" className="name-and-type hl lean"><code className="hl lean">{Js.Array.ofArray sigChildren}</code></pre>}
    ]
    if !member.inheritedFrom.isEmpty then
      let parentItems ← member.inheritedFrom.mapIdxM fun idx parent => do
        jsx%{<li key={← JsValue.ofString s!"p:{idx}"}><code>{ProofWidgets.Html.text parent}</code></li>}
      children := children.push (← jsx%{
        <div key="inh" className="inheritance docs">
          {ProofWidgets.Html.text "Inherited from "}
          <ol>{Js.Array.ofArray parentItems}</ol>
        </div>
      })
    if let some docs := docs? then children := children.push docs
    jsx%{<section key={← JsValue.ofString key} className="subdocs">{Js.Array.ofArray children}</section>}

private def renderSection
    (styles : VersoCast.Renderer.Styles)
    (renderers : VersoCast.Renderer.Renderers Verso.Genre.Manual)
    (exports : DenseSubVersoExport)
    (decl : String)
    (idx : Nat)
    (sec : ManualDeclSection) : ReactM (Option Node) := do
  let key := s!"sec:{idx}"
  let labelId := s!"bp-decl-sec-{decl}-{idx}"
  let mut rows : Array Node := #[]
  if !sec.parents.isEmpty then
    let mut parentItems : Array Node := #[]
    for pIdx in [:sec.parents.size] do
      let rootId := sec.parents[pIdx]!
      let parentNode ← match ← VersoCast.Highlighting.renderExport exports.tokens exports.code rootId s!"{key}:parent:{pIdx}" with
        | some node => pure node
        | none => Node.text (← js#"")
      parentItems := parentItems.push (← jsx%{
        <li key={← JsValue.ofString s!"parent:{pIdx}"}>
          <code className="hl lean inline">{pure parentNode}</code>
        </li>
      })
    rows := rows.push (← jsx%{<ul key="extends" className="extends">{Js.Array.ofArray parentItems}</ul>})
  for mIdx in [:sec.members.size] do
    let m := sec.members[mIdx]!
    rows := rows.push (← renderMember styles renderers exports sec.kind s!"{key}:m:{mIdx}" m)
  if rows.isEmpty then return none
  let groupProps ← js%{
    "key" := (← JsValue.ofString key),
    "className" := (← js#"bp_external_decl_section"),
    "role" := (← js#"group"),
    "aria-labelledby" := (← JsValue.ofString labelId)
  }
  return some (← jsx%{
    <div @props={groupProps}>
      <p key="label" className="bp_external_decl_section_label" id={← JsValue.ofString labelId}>{ProofWidgets.Html.text sec.label}</p>
      {Js.Array.ofArray rows}
    </div>
  })

/-- Render one `ManualDeclSnippet` as a host-neutral React node using Blueprint's
CSS classes and `VersoCast` (`renderExport` + `Manual` + hoisted `:where()` sheet). -/
def renderDeclSnippet
    (styles : VersoCast.Renderer.Styles)
    (renderers : VersoCast.Renderer.Renderers Verso.Genre.Manual)
    (exports : DenseSubVersoExport)
    (snippet : ManualDeclSnippet)
    (badge? : Option DeclHeaderBadge := none)
    (origin? : Option DeclHeaderOrigin := none)
    (includeStylesheet : Bool := true) : ReactM Node := do
  let (kindClass, kindMarker, keywordText) := presentationOf snippet
  let sigWrap ← renderSignatureWrap exports keywordText snippet
  let mut endChildren : Array Node := #[]
  if let some badgeNode ← renderBadge? badge? then
    endChildren := endChildren.push badgeNode
  if let some originNode ← renderOrigin? origin? then
    endChildren := endChildren.push originNode
  let mut bodyChildren : Array Node := #[]
  if let some docNode ← renderDocBlocks? styles renderers "doc" snippet.docstring? (wrapDocs := false) then
    bodyChildren := bodyChildren.push docNode
  for idx in [:snippet.sections.size] do
    if let some secNode ← renderSection styles renderers exports snippet.decl idx snippet.sections[idx]! then
      bodyChildren := bodyChildren.push secNode
  let rootProps ← js%{
    "className" := (← JsValue.ofString s!"declaration decl {kindClass}"),
    "data-decl" := (← JsValue.ofString snippet.decl),
    "data-kind" := (← JsValue.ofString kindMarker)
  }
  let lineNode ← jsx%{
    <div key="line" className="bp_external_decl_line">
      {pure sigWrap}
      <span key="end" className="bp_external_decl_end">{Js.Array.ofArray endChildren}</span>
    </div>
  }
  let bodyNode ← jsx%{
    <div key="body" className="bp_external_decl_body">{Js.Array.ofArray bodyChildren}</div>
  }
  let mut rootChildren : Array Node := #[]
  if includeStylesheet then
    rootChildren := rootChildren.push (← renderCastStylesheet styles)
  rootChildren := rootChildren.push lineNode
  rootChildren := rootChildren.push bodyNode
  jsx%{<div @props={rootProps}>{Js.Array.ofArray rootChildren}</div>}

/-- One item in a declaration-snippet popup list (rendered snippet, missing declaration,
or render-error diagnostic). -/
inductive DeclListSpec where
  | rendered (handle : Js.Any) (recordKey : String)
      (badge? : Option DeclHeaderBadge := none)
      (origin? : Option DeclHeaderOrigin := none)
  | missing (written : String)
  | renderError (written : String) (message : String) (sourceHref? : Option String := none)

private def getOrCreateStyles
    (stylesRef : RuntimeRef (Option VersoCast.Renderer.Styles)) :
    ReactM VersoCast.Renderer.Styles := do
  match ← stylesRef.get with
  | some s => pure s
  | none =>
    let s ← VersoCast.Renderer.Styles.create
    stylesRef.set (some s)
    pure s

/-- Look up a declaration record inside a `ManualDeclChunk` by canonical `recordKey`. -/
def findRecord? (chunk : ManualDeclChunk) (recordKey : String) : Option ManualDeclSnippet :=
  (chunk.records.find? (·.1 == recordKey)).map (·.2)

/-- Wrap a decoded `ManualDeclChunk` in a self-owning `JSL` handle so JS can
cache it in a bounded LRU map without globals or re-decoding. -/
def toChunkHandle (chunk : ManualDeclChunk) : RuntimeM Js.Any :=
  Js.erase <$> LeanRef.toJSL chunk

/-- Unwrap a cached `JSL ManualDeclChunk` handle in O(1). -/
def fromChunkHandle (handle : @& Js.Any) : RuntimeM ManualDeclChunk :=
  LeanRef.fromJSL (JsHandleView.unsafeCast handle)

def optionalMathComponent (mathFn : @& Js.Any) : RuntimeM (Option (FunctionComponent Props)) := do
  if ← Js.UndefinedOr.isUndefined (Js.UndefinedOr.ofJs mathFn) then
    return none
  if (Js.Nullable.ofJs mathFn).isNull then
    return none
  return some (JsHandleView.unsafeCast mathFn)

/-- Render one declaration from a cached `JSL ManualDeclChunk` handle into a React `Node`,
using cached `VersoCast.Renderer.Styles` from `stylesRef`. -/
def renderFromHandle?
    (stylesRef : RuntimeRef (Option VersoCast.Renderer.Styles))
    (handle : @& Js.Any)
    (recordKey : String)
    (badge? : Option DeclHeaderBadge := none)
    (origin? : Option DeclHeaderOrigin := none)
    (mathFn : @& Js.Any) : ReactM (Option Node) := do
  let chunk ← fromChunkHandle handle
  let some snippet := findRecord? chunk recordKey | return none
  let styles ← getOrCreateStyles stylesRef
  let mathComponent? ← optionalMathComponent mathFn
  let renderers ← createBlueprintManualRenderers styles mathComponent?
  return some (← renderDeclSnippet styles renderers chunk.exports snippet badge? origin?)

/-- Render one or more declaration rows (from `.leanDecl` or `codeOnlyPreview` statement popups)
into a `<ul class="bp_code_hover_list bp_external_decl_list">` React tree with one hoisted
VersoCast stylesheet and zero HTML string splicing. Returns `none` if any `.rendered` item's
`recordKey` is missing from its chunk. -/
def renderDeclListFromSpecs?
    (stylesRef : RuntimeRef (Option VersoCast.Renderer.Styles))
    (specs : Array DeclListSpec)
    (mathFn : @& Js.Any) : ReactM (Option Node) := do
  if specs.isEmpty then return none
  let styles ← getOrCreateStyles stylesRef
  let mathComponent? ← optionalMathComponent mathFn
  let renderers ← createBlueprintManualRenderers styles mathComponent?
  let mut items : Array Node := #[]
  for h : idx in [:specs.size] do
    let key := s!"row:{idx}"
    match specs[idx] with
    | .rendered handle recordKey badge? origin? =>
      let chunk ← fromChunkHandle handle
      let some snippet := findRecord? chunk recordKey | return none
      let declNode ← renderDeclSnippet styles renderers chunk.exports snippet badge? origin?
        (includeStylesheet := false)
      items := items.push (← jsx%{
        <li key={← JsValue.ofString key} className="bp_external_decl_item bp_external_decl_item_rendered">
          <div className="bp_external_decl_rendered">{pure declNode}</div>
        </li>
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
  let sheet ← renderCastStylesheet styles
  return some (← jsx%{
    <ul className="bp_code_hover_list bp_external_decl_list">
      {pure sheet}
      {Js.Array.ofArray items}
    </ul>
  })

/-- Direct stateless render helper for SSR / browser / unit tests. -/
def renderChunkDirect?
    (chunk : ManualDeclChunk)
    (recordKey : String)
    (badge? : Option DeclHeaderBadge := none)
    (origin? : Option DeclHeaderOrigin := none)
    (mathFn : @& Js.Any) : ReactM (Option Node) := do
  let some snippet := findRecord? chunk recordKey | return none
  let styles ← VersoCast.Renderer.Styles.create
  let mathComponent? ← optionalMathComponent mathFn
  let renderers ← createBlueprintManualRenderers styles mathComponent?
  return some (← renderDeclSnippet styles renderers chunk.exports snippet badge? origin?)

end VersoBlueprint.Vir.DeclSnippet
