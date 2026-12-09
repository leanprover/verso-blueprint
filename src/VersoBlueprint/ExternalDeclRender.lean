/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import Verso
import VersoManual
import VersoBlueprint.Docstring
import Verso.Output.Html.Markdown
import VersoBlueprint.Lib.HtmlId
import VersoBlueprintRuntime.ExternalDeclDom

open Lean Meta
open VersoBlueprint.Runtime

namespace Informal

namespace Data

/-- Recover a declaration's original `ConstantKind` across exported module
imports, where body-hidden theorems, definitions, and opaques appear as
`.axiomInfo`. Non-axiom constants keep `ConstantKind.ofConstantInfo info`;
exported `.axiomInfo` consults `Lean.getOriginalConstKind? env info.name`. -/
def ConstantInfo.originalKind (env : Environment) (info : ConstantInfo) : Option ConstantKind :=
  if info.isAxiom then
    Lean.getOriginalConstKind? env info.name
  else
    some (ConstantKind.ofConstantInfo info)

/-- The CSS class, kind marker and keyword shown for a Lean declaration. -/
structure ExternalDeclPresentation where
  kindClass : String
  kindMarker : String
  keywordText : String
deriving Repr, DecidableEq, Inhabited

/-- Recover the presentation of a declaration exported as an `.axiomInfo` view. -/
def ConstantKind.exportedAxiomPresentation? : ConstantKind → Option ExternalDeclPresentation
  | .thm => some { kindClass := "theorem", kindMarker := "theorem", keywordText := "theorem" }
  | .defn => some { kindClass := "def", kindMarker := "def", keywordText := "def" }
  | .opaque => some { kindClass := "opaque", kindMarker := "opaque", keywordText := "opaque" }
  | .axiom => some { kindClass := "axiom", kindMarker := "axiom", keywordText := "axiom" }
  | _ => none

end Data

abbrev ExternalDeclHtml := Verso.Output.Html

inductive ExternalDeclRenderError where
  | moduleUnavailable (decl : Name)
  | exception (decl : Name) (message : String)
  deriving Repr, Inhabited, DecidableEq, Lean.ToJson, Lean.FromJson, Lean.Quote

def ExternalDeclRenderError.message : ExternalDeclRenderError → String
  | .moduleUnavailable decl => s!"module unavailable for {decl}"
  | .exception decl message => s!"{decl}: {message}"

/--
One hover payload captured while rendering an external declaration snippet.

External declarations are rendered before the final page `Html.State` exists, so
their highlighted-code hovers cannot be inserted into Verso's page hover table
immediately. Each payload records the snippet-local id plus the hover body that
the page renderer can later deduplicate against all other page hovers.
-/
structure ExternalDeclHoverPayload where
  localId : Nat
  html : String
deriving Repr, Inhabited, DecidableEq, Lean.ToJson, Lean.FromJson, Lean.Quote

/--
Rendered external declaration HTML in both forms needed by Blueprint.

`html` is a compact template: it uses Blueprint-local hover ids, carries hover
bodies separately in `hoverPayloads`, and contains a tiny marker where the
standalone hover body should be reinserted. The final page and generated-cache
renderers rewrite the local ids into Verso hover ids and remove the markers;
isolated preview paths inline the payloads at the markers to recover standalone
HTML.

The local ids in `html` are not stable semantic ids. They are only positions in
the isolated highlighted-code hover table produced while rendering this snippet.
The page renderer must therefore translate them before emitting normal
`data-verso-hover` attributes.
-/
structure ExternalDeclRenderedHtml where
  html : String
  hoverPayloads : Array ExternalDeclHoverPayload
deriving Repr, Inhabited, DecidableEq, Lean.ToJson, Lean.FromJson, Lean.Quote

/-- Canonical project-scoped store of rendered external declaration HTML keyed by
scope-erased declaration `Name`. -/
structure RenderExternalDeclHtml where
  entries : Array (Name × ExternalDeclRenderedHtml) := #[]
deriving Repr, Inhabited, DecidableEq, Lean.ToJson, Lean.FromJson

def RenderExternalDeclHtml.ofEntries
    (entries : Array (Name × ExternalDeclRenderedHtml)) : RenderExternalDeclHtml := Id.run do
  let mut seen : NameMap ExternalDeclRenderedHtml := {}
  for (decl, html) in entries do
    seen := seen.insert decl.eraseMacroScopes html
  let sorted := seen.toArray.qsort fun a b => a.1.toString < b.1.toString
  return { entries := sorted }

def RenderExternalDeclHtml.lookup?
    (store : RenderExternalDeclHtml) (decl : Name) : Option ExternalDeclRenderedHtml :=
  let key := decl.eraseMacroScopes
  (store.entries.find? (·.1 == key)).map (·.2)

/-- Run a declaration render with deterministic snippet-local binder names (`_uniq.<N>`)
and restore the caller's `Core.State.ngen` afterwards (RAII). -/
private def withDeterministicDeclNameGen (decl : Name) (k : MetaM α) : MetaM α := do
  let saved ← getNGen
  setNGen { namePrefix := Name.str `_bp_render decl.eraseMacroScopes.toString, idx := 1 }
  try
    k
  finally
    setNGen saved

/-- Pin options, namespace, open declarations, and fresh-name generation so rendering
a declaration depends only on `(decl, ConstantInfo)` in the environment and never on
chapter-local `pp.*` options, `open` directives, or earlier elaboration state.
Setting `currNamespace` to the declaration's own defining namespace keeps sibling
and self-references (such as inductive constructor return types) concise while
remaining purely a function of `decl`. -/
private def withCanonicalDeclRenderContext (decl : Name) (k : MetaM α) : MetaM α := do
  let currentOpts ← getOptions
  let mut canonicalOpts : Options := {}
  if let some maxHb := currentOpts.find? `maxHeartbeats then
    canonicalOpts := canonicalOpts.insert `maxHeartbeats maxHb
  if let some maxRd := currentOpts.find? `maxRecDepth then
    canonicalOpts := canonicalOpts.insert `maxRecDepth maxRd
  let declNs := decl.eraseMacroScopes.getPrefix
  withOptions (fun _ => canonicalOpts) <|
    withTheReader Core.Context
      (fun ctx => { ctx with currNamespace := declNs, openDecls := [] }) <|
      withDeterministicDeclNameGen decl k

def externalDeclHoverLocalAttrName : String := "data-bp-external-hover-local"

def externalDeclHoverInlineMarkerAttrName : String := "data-bp-external-hover-inline-local"

/--
Replacement pair for one snippet-local external-declaration hover id.
-/
structure ExternalDeclHoverRewrite where
  localId : Nat
  attrReplacement : String
  inlineReplacement : String
deriving Repr, Inhabited

private def externalDeclHoverLocalAttrPrefix : String :=
  s!"{externalDeclHoverLocalAttrName}=\""

private def externalDeclHoverInlineMarkerPrefix : String :=
  s!"<span {externalDeclHoverInlineMarkerAttrName}=\""

private def externalDeclHoverInlineMarkerSuffix : String :=
  "></span>"

private def externalDeclHoverMarkerNamePrefix : String :=
  "data-bp-external-hover-"

private inductive ExternalDeclHoverMarkerKind where
  | attr
  | inline

private def findExternalDeclHoverRewrite?
    (rewrites : Array ExternalDeclHoverRewrite) (localId : Nat) :
    Option ExternalDeclHoverRewrite :=
  rewrites.find? (fun rewrite => rewrite.localId == localId)

private def parseExternalDeclHoverMarker?
    (html : String) (markerPrefix : String) (start : html.Pos) :
    Option (Nat × html.Pos) := do
  let idStart := start.nextn markerPrefix.length
  let quotePos ← idStart.find? "\""
  let localId ← (html.extract idStart quotePos).toNat?
  let afterQuote ← quotePos.next?
  some (localId, afterQuote)

private def parseExternalDeclHoverInlineMarker?
    (html : String) (start : html.Pos) : Option (Nat × html.Pos) := do
  let (localId, afterQuote) ←
    parseExternalDeclHoverMarker? html externalDeclHoverInlineMarkerPrefix start
  let markerEnd := afterQuote.nextn externalDeclHoverInlineMarkerSuffix.length
  if html.extract afterQuote markerEnd == externalDeclHoverInlineMarkerSuffix then
    some (localId, markerEnd)
  else
    none

private partial def findNextExternalDeclHoverMarker?
    (html : String) (pos : html.Pos) :
    Option (ExternalDeclHoverMarkerKind × html.Pos) := do
  let markerNamePos ← pos.find? externalDeclHoverMarkerNamePrefix
  if (html.sliceFrom markerNamePos).startsWith externalDeclHoverLocalAttrPrefix then
    some (.attr, markerNamePos)
  else
    let inlinePos := markerNamePos.prevn "<span ".length
    if (html.sliceFrom inlinePos).startsWith externalDeclHoverInlineMarkerPrefix then
      some (.inline, inlinePos)
    else
      markerNamePos.next?.bind (findNextExternalDeclHoverMarker? html)

private partial def rewriteExternalDeclHoverTemplateLoop
    (html : String)
    (rewrites : Array ExternalDeclHoverRewrite)
    (pos : html.Pos)
    (parts : Array String) : Array String :=
  match findNextExternalDeclHoverMarker? html pos with
  | none =>
      parts.push (html.extract pos html.endPos)
  | some (kind, markerPos) =>
      let parts := parts.push (html.extract pos markerPos)
      let fallback : Unit → Array String := fun _ =>
        match markerPos.next? with
        | some nextPos =>
            rewriteExternalDeclHoverTemplateLoop html rewrites nextPos
              (parts.push (html.extract markerPos nextPos))
        | none =>
            parts.push (html.extract markerPos html.endPos)
      let parsed? :=
        match kind with
        | .attr =>
            parseExternalDeclHoverMarker? html externalDeclHoverLocalAttrPrefix markerPos
        | .inline =>
            parseExternalDeclHoverInlineMarker? html markerPos
      match parsed? with
      | none => fallback ()
      | some (localId, nextPos) =>
          match findExternalDeclHoverRewrite? rewrites localId with
          | none => fallback ()
          | some rewrite =>
              let replacement :=
                match kind with
                | .attr => rewrite.attrReplacement
                | .inline => rewrite.inlineReplacement
              let parts :=
                if replacement.isEmpty then parts else parts.push replacement
              rewriteExternalDeclHoverTemplateLoop html rewrites nextPos parts

def ExternalDeclRenderedHtml.rewriteHovers
    (rendered : ExternalDeclRenderedHtml)
    (rewrites : Array ExternalDeclHoverRewrite) : String :=
  String.join <|
    (rewriteExternalDeclHoverTemplateLoop rendered.html rewrites rendered.html.startPos #[]).toList

def ExternalDeclRenderedHtml.selfContained (rendered : ExternalDeclRenderedHtml) : String :=
  rendered.rewriteHovers <|
    rendered.hoverPayloads.map fun payload => {
      localId := payload.localId
      attrReplacement := ""
      inlineReplacement := s!"<span class=\"hover-info\">{payload.html}</span>"
    }

abbrev ExternalDeclRenderResult := Except ExternalDeclRenderError ExternalDeclRenderedHtml

private abbrev ExternalDeclHighlightRender :=
  StateT (Verso.Code.Hover.State ExternalDeclHtml) Id

private def highlightedHtmlContext : Verso.Code.HighlightHtmlM.Context Verso.Genre.Manual := {
  linkTargets := {}
  traverseContext := {}
  definitionIds := {}
  options := {}
}

private def runHighlightedHtml
    (html : Verso.Code.HighlightHtmlM Verso.Genre.Manual ExternalDeclHtml) :
    ExternalDeclHighlightRender ExternalDeclHtml := do
  let hoverState ← get
  let (html, hoverState) := ((html.run highlightedHtmlContext).run hoverState)
  set hoverState
  pure html

private def templateVersoHoverAttrs
    (html : ExternalDeclHtml) (hoverDedup : Verso.Code.Hover.Dedup ExternalDeclHtml) :
    ExternalDeclHtml :=
  Id.run <|
    html.rewritePostM fun
      | .element name attrs contents => do
        let mut marker? : Option Nat := none
        let mut attrs' : Array (String × String) := #[]
        for attr in attrs do
          match attr with
          | ("data-verso-hover", value) =>
              match value.toNat? with
              | some localId =>
                  if (hoverDedup.get? localId).isSome then
                    marker? := some localId
                    attrs' := attrs'.push (externalDeclHoverLocalAttrName, value)
                  else
                    attrs' := attrs'.push attr
              | none => attrs' := attrs'.push attr
          | attr => attrs' := attrs'.push attr
        let contents :=
          match marker? with
          | some localId =>
              contents ++ .element "span" #[(externalDeclHoverInlineMarkerAttrName, toString localId)] .empty
          | none => contents
        pure <| .element name attrs' contents
      | other => pure other

private def hoverPayloads
    (hoverDedup : Verso.Code.Hover.Dedup ExternalDeclHtml) : Array ExternalDeclHoverPayload :=
  hoverDedup.contentId.fold (init := #[]) (fun out localId html =>
    out.push { localId, html := html.render })
  |>.qsort (fun a b => a.localId < b.localId)

/--
Run isolated highlighted-code rendering and preserve both useful outcomes.

The compact template is what normal pages should use: hover references are kept
as local ids so repeated payloads can be registered once in the page hover
table. The same template also reconstructs self-contained snippets for isolated
previews, where there is no surrounding page table to consult. Keeping one template avoids
holding both full HTML forms for every external declaration while a large
blueprint page is generated.

We do not assign final Verso hover ids here because there is no final page
`Html.State` yet. Assigning stable ids would require a separate Blueprint hover
lookup scheme for every highlighted token payload, duplicating Verso's page
dedup table instead of using it.
-/
private def renderWithHoverPayloads
    (html : ExternalDeclHighlightRender ExternalDeclHtml) : ExternalDeclRenderedHtml :=
  let (html, hoverState) := html.run {}
  {
    html := (templateVersoHoverAttrs html hoverState.dedup).render
    hoverPayloads := hoverPayloads hoverState.dedup
  }

private def highlightedToHtml (h : SubVerso.Highlighting.Highlighted) :
    ExternalDeclHighlightRender ExternalDeclHtml :=
  runHighlightedHtml (h.toHtml (g := Verso.Genre.Manual))

/-- The declaration's own name token, with its namespace muted: in a panel of
`A.B.foo` and `A.B.fooTwo`, the part that tells them apart stands out. The token
keeps its hover and binding, so the full name is still there. -/
private def muteSignatureNamespace (name : Name) (html : ExternalDeclHtml) : ExternalDeclHtml :=
  let full := name.toString
  match ExternalDeclDom.splitDeclNamespace? full with
  | none => html
  | some (nsParts, shortName) =>
    let binding := s!"const-{full}"
    -- A break opportunity after each dot, so a narrow popup wraps between namespace parts
    -- and before the name rather than inside a word.
    let nsHtml : ExternalDeclHtml := .seq <| nsParts.map fun part =>
      .seq #[.text (part ++ "."), .element "wbr" #[] .empty]
    let muted : ExternalDeclHtml :=
      .seq #[.element "span" #[("class", ExternalDeclDom.declNamespaceClass)] nsHtml,
        .text shortName]
    Id.run <| html.rewritePostM fun
      | .element "span" attrs (.text t) =>
        pure <| if t == full && attrs.contains ("data-binding", binding) then
          .element "span" attrs muted
        else .element "span" attrs (.text t)
      | other => pure other

private def renderExternalDeclSignatureVariant (name : Name)
    (keywordText : String) (signature : SubVerso.Highlighting.Highlighted) :
    ExternalDeclHighlightRender ExternalDeclHtml :=
  open Verso.Output.Html in do
  let signatureHtml := muteSignatureNamespace name (← highlightedToHtml signature)
  pure {{
    <pre class={{ExternalDeclDom.signaturePreClass}}>
      <span class="keyword token">{{.text keywordText}}</span> " " {{signatureHtml}}
    </pre>
  }}

private def signatureToHtml (name : Name) (keywordText : String)
    (sig : Verso.Genre.Manual.Signature) : ExternalDeclHighlightRender ExternalDeclHtml :=
  open Verso.Output.Html in do
  let wide ← renderExternalDeclSignatureVariant name keywordText sig.wide
  let narrow ← renderExternalDeclSignatureVariant name keywordText sig.narrow
  pure {{
    <div class={{ExternalDeclDom.signatureWrapClass}}>
      <div class={{ExternalDeclDom.wideOnlyClass}}>{{wide}}</div>
      <div class={{ExternalDeclDom.narrowOnlyClass}}>{{narrow}}</div>
    </div>
  }}

/--
Render a Markdown docstring at build time, as Verso does for hovers. Since Verso v4.36 no page
script converts `pre.docstring` elements, so raw Markdown would stay visible.
`topLevel := 7` renders Markdown headings as `<p><strong>...</strong></p>`, matching
`versoDocstringToHtml` and avoiding stray `<h1>` elements inside declaration panels.
`rewriteMathHtml` attaches Blueprint math classes and `texPrelude` so math renders in
both static declaration panels and dynamically hydrated web previews.
-/
private def plainDocstringHtml
    (docs? : Option String) (texPrelude : String) : ExternalDeclHtml :=
  match docs? with
  | none => .empty
  | some docs =>
    .element "div" #[("class", ExternalDeclDom.docstringClass)] <|
      Informal.Docstring.rewriteMathHtml texPrelude <|
        Verso.Output.Html.Markdown.toHtml docs (math := true) (topLevel := 7)

private def structuralDocstringHtml
    (doc : Lean.VersoDocString) (texPrelude : String) : ExternalDeclHtml :=
  .element "div" #[("class", ExternalDeclDom.docstringClass)]
    (Informal.Docstring.versoDocstringToHtml doc texPrelude)

private def internalDocstringHtml
    (doc? : Option (String ⊕ Lean.VersoDocString))
    (fallback? : Option String)
    (texPrelude : String) : ExternalDeclHtml :=
  match doc? with
  | some (.inl doc) => plainDocstringHtml (some doc) texPrelude
  | some (.inr doc) => structuralDocstringHtml doc texPrelude
  | none => plainDocstringHtml fallback? texPrelude

private def docsHtml (doc : ExternalDeclHtml) : ExternalDeclHtml :=
  open Verso.Output.Html in
  {{<div class={{ExternalDeclDom.docsWrapClass}}>{{doc}}</div>}}

private def externalDeclSectionLabelId (decl : Name) (title : String) : String :=
  Informal.HtmlId.prefixed "bp-external-decl-section" s!"{decl.toString}:{title}"

private def renderTitledSection? (decl : Name) (title : String) (rows : Array ExternalDeclHtml) :
    Option ExternalDeclHtml :=
  open Verso.Output.Html in
  if rows.isEmpty then
    none
  else
    let labelId := externalDeclSectionLabelId decl title
    some {{
      <div class={{ExternalDeclDom.sectionClass}} role="group" aria-labelledby={{labelId}}>
        <p class={{ExternalDeclDom.sectionLabelClass}} id={{labelId}}>{{.text title}}</p>
        {{rows}}
      </div>
    }}

private def kindMarkerOfDeclType : Verso.Genre.Manual.Block.Docstring.DeclType → String
  | .theorem => "theorem"
  | .axiom _ => "axiom"
  | .opaque _ => "opaque"
  | .def _ => "def"
  | .structure true .. => "class"
  | .structure false .. => "structure"
  | .inductive .. => "inductive"
  | .ctor .. => "constructor"
  | .recursor _ => "recursor"
  | .quotPrim _ => "primitive"
  | .other => "def"

/-- A declaration row's status: its mark, as headings and the Lean code popup show it,
and a tooltip saying what the mark means. -/
structure ExternalDeclHeaderBadge where
  /-- The declaration status class, such as `bp_external_decl_sorry`. -/
  className : String
  /-- The mark's status class suffix, such as `warning`. -/
  markSuffix : String
  symbol : String
  title : String

private def externalDeclHeaderBadgeSlot := "<!--bp-external-declaration-status-->"

def ExternalDeclHeaderBadge.renderHtml (badge : ExternalDeclHeaderBadge) : ExternalDeclHtml :=
  open Verso.Output.Html in
  {{<span class={{ExternalDeclDom.statusBadgeClass badge.className badge.markSuffix}} title={{badge.title}}><span class={{ExternalDeclDom.statusSymbolClass}}>{{.text badge.symbol}}</span></span>}}

/-- Fill the declaration header owned by the snippet wrapper. The wrapper's
slot precedes the signature and any rendered documentation. -/
def ExternalDeclRenderedHtml.withHeaderBadge (rendered : ExternalDeclRenderedHtml)
    (badge : ExternalDeclHeaderBadge) : ExternalDeclRenderedHtml :=
  let html := rendered.html
  match html.startPos.find? externalDeclHeaderBadgeSlot with
  | none => rendered
  | some slot =>
    { rendered with html := html.extract html.startPos slot ++ badge.renderHtml.render ++
        html.extract (slot.nextn externalDeclHeaderBadgeSlot.length) html.endPos }

/-- Replace an already-filled header status badge inside cached external
declaration HTML with a facet-specific badge while keeping the shared body. -/
def replaceExternalDeclHeaderBadge (html : String) (badge : ExternalDeclHeaderBadge) : String :=
  let startNeedle := s!"<span class=\"{ExternalDeclDom.statusBadgePrefix} "
  let innerSpan := s!"<span class=\"{ExternalDeclDom.statusSymbolClass}\">"
  let closeSpan := "</span>"
  match html.startPos.find? startNeedle with
  | none => html
  | some startPos =>
    let searchInner := startPos.nextn startNeedle.length
    match searchInner.find? innerSpan with
    | none => html
    | some innerPos =>
      let searchClose1 := innerPos.nextn innerSpan.length
      match searchClose1.find? closeSpan with
      | none => html
      | some close1Pos =>
        let searchClose2 := close1Pos.nextn closeSpan.length
        match searchClose2.find? closeSpan with
        | none => html
        | some close2Pos =>
          let afterEnd := close2Pos.nextn closeSpan.length
          html.extract html.startPos startPos ++ badge.renderHtml.render ++
            html.extract afterEnd html.endPos

/-- Where a declaration comes from: a short origin label, its source path and its link. -/
structure ExternalDeclHeaderSource where
  /-- "source" for this project's code, otherwise the package that defines it. -/
  origin : String := "source"
  /-- The source path, shown as the link's tooltip. -/
  text : String
  href? : Option String := none
deriving Repr, Inhabited, DecidableEq, Lean.ToJson, Lean.FromJson

def externalDeclHeaderOriginSlot : String :=
  "<!--bp-external-decl-header-origin-->"

private def keywordTextOfDefinitionSafety (safety : DefinitionSafety) (base : String) : String :=
  match safety with
  | .unsafe => s!"unsafe {base}"
  | .partial => s!"partial {base}"
  | .safe => base

private def externalDeclPresentation
    (env : Environment)
    (declType : Verso.Genre.Manual.Block.Docstring.DeclType) (cinfo : ConstantInfo) :
    Data.ExternalDeclPresentation :=
  let kindMarker := kindMarkerOfDeclType declType
  match cinfo with
  | .defnInfo defn =>
    if defn.hints.isAbbrev then
      {
        kindClass := s!"{kindMarker} abbrev"
        kindMarker := "abbrev"
        keywordText := keywordTextOfDefinitionSafety defn.safety "abbrev"
      }
    else
      {
        kindClass := kindMarker
        kindMarker
        keywordText := keywordTextOfDefinitionSafety defn.safety "def"
      }
  | .axiomInfo _ =>
    -- Exported module imports expose body-hidden theorems, definitions, and
    -- opaques as `.axiomInfo`; recover their original declaration presentation
    -- while keeping genuine axioms and unrecovered views conservative.
    match (Data.ConstantInfo.originalKind env cinfo).bind Data.ConstantKind.exportedAxiomPresentation? with
    | some presentation => presentation
    | none => { kindClass := kindMarker, kindMarker, keywordText := kindMarker }
  | _ =>
      {
        kindClass := kindMarker
        kindMarker
        keywordText := kindMarker
      }

/-- Where a piece of Lean code comes from, for the end of its first line: "source", a package
name or "Lean core", linked to the pinned lines when there is a link, with the path in the
tooltip. Shared by environment declarations and code written in the blueprint. -/
def codeOriginHtml (origin path : String) (href? : Option String) : ExternalDeclHtml :=
  open Verso.Output.Html in
  match href? with
  | some href => {{<a class={{ExternalDeclDom.codeOriginClass}} href={{href}} title={{path}}>{{.text origin}}</a>}}
  | none => {{<span class={{ExternalDeclDom.codeOriginClass}} title={{path}}>{{.text origin}}</span>}}

/-- Splice a declaration's resolved origin link into the deferred header slot,
or strip the slot when no origin is available. -/
def ExternalDeclRenderedHtml.withHeaderOrigin (rendered : ExternalDeclRenderedHtml)
    (origin? : Option ExternalDeclHeaderSource) : ExternalDeclRenderedHtml :=
  let html := rendered.html
  match html.startPos.find? externalDeclHeaderOriginSlot with
  | none => rendered
  | some slot =>
    let replacement :=
      match origin? with
      | some source => (codeOriginHtml source.origin source.text source.href?).render
      | none => ""
    { rendered with html := html.extract html.startPos slot ++ replacement ++
        html.extract (slot.nextn externalDeclHeaderOriginSlot.length) html.endPos }

/-- One declaration: its signature line, ending in the declaration's origin and, when the
panel calls for it, its status; then its documentation. The kind is the signature's own
keyword, so it is not repeated; `data-kind` keeps it for tools. -/
private def renderExternalDeclWrapper
    (decl : Name) (kindClass : String) (kindMarker : String)
    (signature : ExternalDeclHtml) (body : ExternalDeclHtml)
    (hasHeaderBadge : Bool := false)
    (headerSource? : Option ExternalDeclHeaderSource := none)
    (hasHeaderOriginSlot : Bool := false) : ExternalDeclHtml :=
  open Verso.Output.Html in
  let originHtml : ExternalDeclHtml :=
    match headerSource? with
    | some source => codeOriginHtml source.origin source.text source.href?
    | none => if hasHeaderOriginSlot then .raw externalDeclHeaderOriginSlot else .empty
  {{
    <div class={{ExternalDeclDom.declWrapperClass kindClass}} data-decl={{decl.toString}} data-kind={{kindMarker}}>
      <div class={{ExternalDeclDom.declLineClass}}>
        {{signature}}
        <span class={{ExternalDeclDom.declEndClass}}>
          {{if hasHeaderBadge then .raw externalDeclHeaderBadgeSlot else .empty}}
          {{originHtml}}
        </span>
      </div>
      <div class={{ExternalDeclDom.declBodyClass}}>{{body}}</div>
    </div>
  }}

private def visibilityHtml (v : Verso.Genre.Manual.Block.Docstring.Visibility) : ExternalDeclHtml :=
  open Verso.Output.Html in
  match v with
  | .public => .empty
  | .private => {{<span class="keyword">"private"</span>" "}}
  | .protected => .empty

/-- `name` written relative to `parent` wherever a token spells it out in full. The token
keeps its hover, so the full name is one hover away. -/
private partial def relativeConstName (parent name : Name) :
    SubVerso.Highlighting.Highlighted → SubVerso.Highlighting.Highlighted
  | .token tok =>
    if tok.content == name.toString then
      .token { tok with content := (name.replacePrefix parent .anonymous).toString }
    else .token tok
  | .seq hs => .seq (hs.map (relativeConstName parent name))
  | .span info h => .span info (relativeConstName parent name h)
  | .tactics info startPos endPos h => .tactics info startPos endPos (relativeConstName parent name h)
  | h => h

/-- A constructor of `parent`, named relative to it. -/
private def renderDocNameCtor
    (parent : Name) (docName : Verso.Genre.Manual.Block.Docstring.DocName)
    (docstring : ExternalDeclHtml) :
    ExternalDeclHighlightRender ExternalDeclHtml :=
  open Verso.Output.Html in do
  let signatureHtml ← highlightedToHtml (relativeConstName parent docName.name docName.signature)
  pure {{
    <div class={{ExternalDeclDom.constructorClass}}>
      <pre class={{ExternalDeclDom.nameAndTypeClass}}>{{signatureHtml}}</pre>
      {{docsHtml docstring}}
    </div>
  }}

private def renderFieldSignature
    (field : Verso.Genre.Manual.Block.Docstring.FieldInfo)
    (docstring : ExternalDeclHtml) :
    ExternalDeclHighlightRender ExternalDeclHtml :=
  open Verso.Output.Html in do
  let inheritedInfo : ExternalDeclHtml :=
    if field.fieldFrom.isEmpty then
      .empty
    else
      let inheritedRows : Array ExternalDeclHtml :=
        field.fieldFrom.toArray.map fun parent =>
          {{<li><code>{{.text parent.name.toString}}</code></li>}}
      {{
        <div class={{ExternalDeclDom.inheritanceClass}}>
          "Inherited from "
          <ol>{{inheritedRows}}</ol>
        </div>
      }}
  let fieldNameHtml ← highlightedToHtml field.fieldName
  let fieldTypeHtml ← highlightedToHtml field.type
  pure {{
    <section class={{ExternalDeclDom.subdocsClass}}>
      <pre class={{ExternalDeclDom.nameAndTypeClass}}>
        {{visibilityHtml field.visibility}}{{fieldNameHtml}} " : " {{fieldTypeHtml}}
      </pre>
      {{inheritedInfo}}
      {{docsHtml docstring}}
    </section>
  }}

private def captureNestedDocstrings
    (env : Lean.Environment)
    (declType : Verso.Genre.Manual.Block.Docstring.DeclType) :
    MetaM (NameMap (Option (String ⊕ Lean.VersoDocString))) := do
  let nested : Array Name :=
    match declType with
    | .structure _ ctor? _ fields _ _ =>
      let ctorNames := (ctor?.map fun ctor => #[ctor.name]).getD #[]
      ctorNames ++ fields.map (·.projFn)
    | .inductive ctors _ _ =>
      ctors.map (·.name)
    | _ => #[]
  nested.foldlM (init := {}) fun docs decl => do
    let doc? ← liftM <| findInternalDocString? env decl
    return docs.insert decl doc?

private def renderParentsSection
    (decl : Name)
    (parents : Array Verso.Genre.Manual.Block.Docstring.ParentInfo) :
    ExternalDeclHighlightRender (Option ExternalDeclHtml) :=
  open Verso.Output.Html in do
  if parents.isEmpty then
    pure none
  else
    let rows ← parents.mapM fun parent => do
      let parentHtml ← highlightedToHtml parent.parent
      pure {{<li><code class="hl lean inline">{{parentHtml}}</code></li>}}
    let labelId := externalDeclSectionLabelId decl ExternalDeclDom.sectionTitleExtends
    pure <| some {{
      <div class={{ExternalDeclDom.sectionClass}} role="group" aria-labelledby={{labelId}}>
        <p class={{ExternalDeclDom.sectionLabelClass}} id={{labelId}}>{{.text ExternalDeclDom.sectionTitleExtends}}</p>
        <ul class={{ExternalDeclDom.extendsListClass}}>{{rows}}</ul>
      </div>
    }}

/-- Canonical semantic capture of one Lean declaration obtained inside
`withCanonicalDeclRenderContext`, independent of HTML/TeX/React emission.
Both static HTML rendering and future `VersoCast.DocIR.DeclSnippet` lowering
consume this single capture so declaration metadata, signatures, docstrings,
and member sections cannot drift across backends. -/
structure CapturedExternalDecl where
  decl : Name
  declType : Verso.Genre.Manual.Block.Docstring.DeclType
  presentation : Data.ExternalDeclPresentation
  originalKind? : Option ConstantKind := none
  bodyHidden : Bool := false
  safety : DefinitionSafety := .safe
  isNoncomputable : Bool := false
  signature : Verso.Genre.Manual.Signature
  docstring? : Option (String ⊕ Lean.VersoDocString) := none
  nestedDocstrings : NameMap (Option (String ⊕ Lean.VersoDocString)) := {}

private def definitionSafetyOfConstantInfo : ConstantInfo → DefinitionSafety
  | .defnInfo d => d.safety
  | .opaqueInfo o => if o.isUnsafe then .unsafe else .safe
  | .axiomInfo a => if a.isUnsafe then .unsafe else .safe
  | .inductInfo i => if i.isUnsafe then .unsafe else .safe
  | .ctorInfo c => if c.isUnsafe then .unsafe else .safe
  | .recInfo r => if r.isUnsafe then .unsafe else .safe
  | .thmInfo _ | .quotInfo _ => .safe

private def captureExternalDeclInContext
    (decl : Name) (cinfo : ConstantInfo) : MetaM CapturedExternalDecl := do
  let env ← getEnv
  let declType ←
    withOptions (verso.docstring.allowMissing.set · true) <|
      Verso.Genre.Manual.Block.Docstring.DeclType.ofName decl (hideStructureConstructor := true)
  let signature ← Verso.Genre.Manual.Signature.forName decl
  let docstring? ← liftM <| findInternalDocString? env decl
  let nestedDocstrings ← captureNestedDocstrings env declType
  let presentation := externalDeclPresentation env declType cinfo
  let originalKind? := Data.ConstantInfo.originalKind env cinfo
  let bodyHidden := cinfo.isAxiom && originalKind?.any (· != .axiom)
  let safety := definitionSafetyOfConstantInfo cinfo
  let isNoncomputable := Lean.isNoncomputable env decl
  return {
    decl := decl.eraseMacroScopes
    declType
    presentation
    originalKind?
    bodyHidden
    safety
    isNoncomputable
    signature
    docstring?
    nestedDocstrings
  }

/-- Capture one declaration semantically in a canonical pretty-printing and
name-generation context, decoupled from HTML/snippet emission. -/
def captureExternalDeclDirectFromInfoE
    (decl : Name) (cinfo : ConstantInfo) :
    MetaM (Except ExternalDeclRenderError CapturedExternalDecl) := do
  try
    return .ok (← withCanonicalDeclRenderContext decl <| captureExternalDeclInContext decl cinfo)
  catch ex =>
    return .error (.exception decl (← ex.toMessageData.toString))

/-- Pure static HTML rendering from a canonical `CapturedExternalDecl` using the
shared `ExternalDeclDom` contract. -/
def CapturedExternalDecl.renderHtml
    (captured : CapturedExternalDecl)
    (hasHeaderBadge : Bool := false)
    (headerSource? : Option ExternalDeclHeaderSource := none)
    (hasHeaderOriginSlot : Bool := false) : ExternalDeclRenderedHtml :=
  open Verso.Output.Html in
  -- External declaration math selects the project-wide macro table via
  -- `data-bp-tex-prelude-id="default"`; do not bake chapter-local preludes.
  let texPrelude := ""
  let docstring := internalDocstringHtml captured.docstring? none texPrelude
  let nestedDocHtml (memberDecl : Name) (fallback? : Option String) : ExternalDeclHtml :=
    internalDocstringHtml (captured.nestedDocstrings.find? memberDecl |>.join) fallback? texPrelude
  renderWithHoverPayloads <| do
    let ctorSection? : Option ExternalDeclHtml ←
      match captured.declType with
      | .structure isClass ctor? _ _ _ _ =>
        match ctor? with
        | some ctor =>
          let title :=
            if isClass then ExternalDeclDom.sectionTitleInstanceConstructor
            else ExternalDeclDom.sectionTitleConstructor
          let ctorHtml ← renderDocNameCtor captured.decl ctor <|
            nestedDocHtml ctor.name ctor.docstring?
          pure <| renderTitledSection? captured.decl title #[ctorHtml]
        | none => pure none
      | _ => pure none

    let methodsOrFieldsSection? : Option ExternalDeclHtml ←
      match captured.declType with
      | .structure isClass _ _ fieldInfo _ _ =>
        let rows ←
          fieldInfo.filter (fun f => f.subobject?.isNone) |>.mapM fun field =>
            renderFieldSignature field <|
              nestedDocHtml field.projFn field.docString?
        let title :=
          if isClass then ExternalDeclDom.sectionTitleMethods
          else ExternalDeclDom.sectionTitleFields
        pure <| renderTitledSection? captured.decl title rows
      | _ => pure none

    let parentsSection? : Option ExternalDeclHtml ←
      match captured.declType with
      | .structure _ _ _ _ parents _ => renderParentsSection captured.decl parents
      | _ => pure none

    let inductiveCtorsSection? : Option ExternalDeclHtml ←
      match captured.declType with
      | .inductive ctors _ _ =>
        let rows ← ctors.mapM fun ctor =>
          renderDocNameCtor captured.decl ctor <|
            nestedDocHtml ctor.name ctor.docstring?
        pure <| renderTitledSection? captured.decl ExternalDeclDom.sectionTitleConstructors rows
      | _ => pure none

    let mut sections : Array ExternalDeclHtml := #[]
    if let some s := ctorSection? then
      sections := sections.push s
    if let some s := parentsSection? then
      sections := sections.push s
    if let some s := methodsOrFieldsSection? then
      sections := sections.push s
    if let some s := inductiveCtorsSection? then
      sections := sections.push s

    let signatureHtml ← signatureToHtml captured.decl captured.presentation.keywordText captured.signature

    let body : ExternalDeclHtml :=
      if sections.isEmpty then
        docstring
      else
        {{ {{docstring}} {{sections}} }}
    pure <| renderExternalDeclWrapper
      captured.decl captured.presentation.kindClass captured.presentation.kindMarker signatureHtml body
      (hasHeaderBadge := hasHeaderBadge) (headerSource? := headerSource?)
      (hasHeaderOriginSlot := hasHeaderOriginSlot)

/--
Render one declaration directly from known declaration facts in a canonical
pretty-printing and name-generation context.
Errors represent rendering failures only; declaration lookup is handled by callers.
-/
def renderDeclHtmlDirectFromInfoE
    (decl : Name) (cinfo : ConstantInfo)
    (hasHeaderBadge : Bool := false)
    (headerSource? : Option ExternalDeclHeaderSource := none)
    (hasHeaderOriginSlot : Bool := false) : MetaM ExternalDeclRenderResult := do
  match ← captureExternalDeclDirectFromInfoE decl cinfo with
  | .ok captured =>
    return .ok (captured.renderHtml
      (hasHeaderBadge := hasHeaderBadge) (headerSource? := headerSource?)
      (hasHeaderOriginSlot := hasHeaderOriginSlot))
  | .error err =>
    return .error err

/-- Render one declaration directly from the in-memory `Environment` (no database, no source parsing). -/
def renderDeclHtmlNodeDirect? (decl : Name) : MetaM (Option ExternalDeclHtml) := do
  let decl := decl.eraseMacroScopes
  try
    let env ← getEnv
    let some cinfo := env.find? decl
      | return none
    match ← renderDeclHtmlDirectFromInfoE decl cinfo with
    | .ok html => return some (.raw html.selfContained)
    | .error err =>
      logError m!"External declaration rendering failed for {decl}: {err.message}"
      return none
  catch ex =>
    logError m!"External declaration rendering failed for {decl}: {← ex.toMessageData.toString}"
    return none

end Informal
