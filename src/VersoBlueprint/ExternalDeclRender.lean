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
import VersoBlueprintRuntime.ExternalDeclView

open Lean Meta

deriving instance Lean.ToJson, Lean.FromJson for VersoBlueprint.Runtime.ExternalDeclView.HeaderBadge
deriving instance Lean.ToJson, Lean.FromJson for VersoBlueprint.Runtime.ExternalDeclView.HeaderSource
deriving instance Lean.ToJson, Lean.FromJson for VersoBlueprint.Runtime.ExternalDeclView.DocstringFormat
deriving instance Lean.ToJson, Lean.FromJson for VersoBlueprint.Runtime.ExternalDeclView.DocstringView
deriving instance Lean.ToJson, Lean.FromJson for VersoBlueprint.Runtime.ExternalDeclView.SectionView
deriving instance Lean.ToJson, Lean.FromJson for VersoBlueprint.Runtime.ExternalDeclView.CanonicalDeclView
deriving instance Lean.ToJson, Lean.FromJson for VersoBlueprint.Runtime.ExternalDeclView.OccurrenceKind
deriving instance Lean.ToJson, Lean.FromJson for VersoBlueprint.Runtime.ExternalDeclView.OccurrenceView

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

abbrev ExternalDeclHeaderBadge := VersoBlueprint.Runtime.ExternalDeclView.HeaderBadge
abbrev ExternalDeclHeaderSource := VersoBlueprint.Runtime.ExternalDeclView.HeaderSource
abbrev ExternalDeclDocstringFormat := VersoBlueprint.Runtime.ExternalDeclView.DocstringFormat
abbrev ExternalDeclDocstringView := VersoBlueprint.Runtime.ExternalDeclView.DocstringView
abbrev ExternalDeclSectionView := VersoBlueprint.Runtime.ExternalDeclView.SectionView
abbrev CanonicalExternalDeclView := VersoBlueprint.Runtime.ExternalDeclView.CanonicalDeclView
abbrev ExternalDeclOccurrenceKind := VersoBlueprint.Runtime.ExternalDeclView.OccurrenceKind
abbrev ExternalDeclOccurrenceView := VersoBlueprint.Runtime.ExternalDeclView.OccurrenceView

/--
Rendered external declaration view paired with snippet-local hover payloads.

`view` stores declaration-intrinsic presentation (canonical kind, wide/narrow
signatures, main docstring separate from member sections) with Blueprint-local
hover markers in its HTML leaves. Final page and generated-cache renderers
remap the local hover ids into Verso's destination hover table; isolated preview
paths inline the payloads at the markers to recover standalone leaves.

The local ids in `view` are not stable semantic ids. They are only positions in
the isolated highlighted-code hover table produced while rendering this snippet.
-/
structure ExternalDeclRenderedHtml where
  view : CanonicalExternalDeclView
  hoverPayloads : Array ExternalDeclHoverPayload
deriving Repr, Inhabited, DecidableEq, Lean.ToJson, Lean.FromJson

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

def rewriteExternalDeclHoverHtml
    (html : String)
    (rewrites : Array ExternalDeclHoverRewrite) : String :=
  String.join <|
    (rewriteExternalDeclHoverTemplateLoop html rewrites html.startPos #[]).toList

def ExternalDeclRenderedHtml.rewriteHoversView
    (rendered : ExternalDeclRenderedHtml)
    (rewrites : Array ExternalDeclHoverRewrite) : CanonicalExternalDeclView :=
  rendered.view.mapHtmlLeaves (rewriteExternalDeclHoverHtml · rewrites)

def ExternalDeclRenderedHtml.selfContainedView
    (rendered : ExternalDeclRenderedHtml) : CanonicalExternalDeclView :=
  rendered.rewriteHoversView <|
    rendered.hoverPayloads.map fun payload => {
      localId := payload.localId
      attrReplacement := ""
      inlineReplacement := s!"<span class=\"hover-info\">{payload.html}</span>"
    }

def ExternalDeclRenderedHtml.selfContained
    (rendered : ExternalDeclRenderedHtml)
    (badge? : Option ExternalDeclHeaderBadge := none)
    (origin? : Option ExternalDeclHeaderSource := none)
    (omitDocstring : Bool := false) : String :=
  VersoBlueprint.Runtime.ExternalDeclView.renderDeclCardHtml
    rendered.selfContainedView badge? origin? omitDocstring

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

private structure RawDeclSection where
  id : String
  label : String
  body : ExternalDeclHtml

private structure RawDeclView where
  decl : Name
  kindClass : String
  kindMarker : String
  signatureWide : ExternalDeclHtml
  signatureNarrow : ExternalDeclHtml
  docstring? : Option (ExternalDeclDocstringFormat × ExternalDeclHtml) := none
  sections : Array RawDeclSection := #[]

/--
Run isolated highlighted-code rendering and produce a canonical declaration
view paired with snippet-local hover payloads.

Hover references stay local to the declaration snippet so repeated payloads can
be registered once in the destination page or generated-cache hover table while
still supporting self-contained standalone previews.
-/
private def renderWithHoverPayloads
    (build : ExternalDeclHighlightRender RawDeclView) : ExternalDeclRenderedHtml :=
  let (raw, hoverState) := build.run {}
  let dedup := hoverState.dedup
  let renderLeaf (h : ExternalDeclHtml) : String :=
    (templateVersoHoverAttrs h dedup).render
  {
    view := {
      decl := raw.decl.toString
      kindClass := raw.kindClass
      kindMarker := raw.kindMarker
      signatureWideHtml := renderLeaf raw.signatureWide
      signatureNarrowHtml := renderLeaf raw.signatureNarrow
      docstring? := raw.docstring?.map fun (format, doc) => {
        format
        html := renderLeaf doc
      }
      sections := raw.sections.map fun sec => {
        id := sec.id
        label := sec.label
        bodyHtml := renderLeaf sec.body
      }
    }
    hoverPayloads := hoverPayloads dedup
  }

private def highlightedToHtml (h : SubVerso.Highlighting.Highlighted) :
    ExternalDeclHighlightRender ExternalDeclHtml :=
  runHighlightedHtml (h.toHtml (g := Verso.Genre.Manual))

/-- The declaration's own name token, with its namespace muted: in a panel of
`A.B.foo` and `A.B.fooTwo`, the part that tells them apart stands out. The token
keeps its hover and binding, so the full name is still there. -/
private def muteSignatureNamespace (name : Name) (html : ExternalDeclHtml) : ExternalDeclHtml :=
  let full := name.toString
  let nsText := name.getPrefix.toString ++ "."
  if name.getPrefix.isAnonymous || !full.startsWith nsText then html else
  let binding := s!"const-{full}"
  -- A break opportunity after each dot, so a narrow popup wraps between namespace parts
  -- and before the name rather than inside a word.
  let nsParts := (nsText.splitOn ".").filter (!·.isEmpty)
  let nsHtml : ExternalDeclHtml := .seq <| nsParts.toArray.map fun part =>
    .seq #[.text (part ++ "."), .element "wbr" #[] .empty]
  let muted : ExternalDeclHtml :=
    .seq #[.element "span" #[("class", "bp_decl_namespace")] nsHtml,
      .text (full.drop nsText.length).toString]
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
    <pre class="bp_external_decl_signature signature hl lean block">
      <span class="keyword token">{{.text keywordText}}</span> " " {{signatureHtml}}
    </pre>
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
    .element "div" #[("class", "docstring")] <|
      Informal.Docstring.rewriteMathHtml texPrelude <|
        Verso.Output.Html.Markdown.toHtml docs (math := true) (topLevel := 7)

private def structuralDocstringHtml
    (doc : Lean.VersoDocString) (texPrelude : String) : ExternalDeclHtml :=
  .element "div" #[("class", "docstring")]
    (Informal.Docstring.versoDocstringToHtml doc texPrelude)

private def internalDocstringWithFormat
    (doc? : Option (String ⊕ Lean.VersoDocString))
    (fallback? : Option String)
    (texPrelude : String) : Option (ExternalDeclDocstringFormat × ExternalDeclHtml) :=
  match doc? with
  | some (.inl doc) => some (.markdown, plainDocstringHtml (some doc) texPrelude)
  | some (.inr doc) => some (.verso, structuralDocstringHtml doc texPrelude)
  | none => fallback?.map fun doc => (.markdown, plainDocstringHtml (some doc) texPrelude)

private def docstringHtmlForDecl
    (env : Lean.Environment) (decl : Name)
    (fallback? : Option String) (texPrelude : String) :
    MetaM ExternalDeclHtml := do
  let doc? ← liftM <| findInternalDocString? env decl
  pure <| match internalDocstringWithFormat doc? fallback? texPrelude with
    | some (_, html) => html
    | none => .empty

private def docstringWithFormatForDecl
    (env : Lean.Environment) (decl : Name)
    (fallback? : Option String) (texPrelude : String) :
    MetaM (Option (ExternalDeclDocstringFormat × ExternalDeclHtml)) := do
  let doc? ← liftM <| findInternalDocString? env decl
  pure <| internalDocstringWithFormat doc? fallback? texPrelude

private def docsHtml (doc : ExternalDeclHtml) : ExternalDeclHtml :=
  open Verso.Output.Html in
  {{<div class="docs">{{doc}}</div>}}

private def externalDeclSectionLabelId (decl : Name) (title : String) : String :=
  Informal.HtmlId.prefixed "bp-external-decl-section" s!"{decl.toString}:{title}"

private def rawTitledSection? (decl : Name) (title : String) (rows : Array ExternalDeclHtml) :
    Option RawDeclSection :=
  if rows.isEmpty then
    none
  else
    some {
      id := externalDeclSectionLabelId decl title
      label := title
      body := .seq rows
    }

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
  .raw <| VersoBlueprint.Runtime.ExternalDeclView.renderHeaderOriginHtml { origin, text := path, href? }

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
    <div class="constructor">
      <pre class="name-and-type hl lean">{{signatureHtml}}</pre>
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
        <div class="inheritance docs">
          "Inherited from "
          <ol>{{inheritedRows}}</ol>
        </div>
      }}
  let fieldNameHtml ← highlightedToHtml field.fieldName
  let fieldTypeHtml ← highlightedToHtml field.type
  pure {{
    <section class="subdocs">
      <pre class="name-and-type hl lean">
        {{visibilityHtml field.visibility}}{{fieldNameHtml}} " : " {{fieldTypeHtml}}
      </pre>
      {{inheritedInfo}}
      {{docsHtml docstring}}
    </section>
  }}

private def nestedDocstrings
    (env : Lean.Environment)
    (declType : Verso.Genre.Manual.Block.Docstring.DeclType)
    (texPrelude : String) :
    MetaM (NameMap ExternalDeclHtml) := do
  let nested : Array (Name × Option String) :=
    match declType with
    | .structure _ ctor? _ fields _ _ =>
      let ctorDocs :=
        (ctor?.map fun ctor => #[(ctor.name, ctor.docstring?)]).getD #[]
      ctorDocs ++ fields.map fun field => (field.projFn, field.docString?)
    | .inductive ctors _ _ =>
      ctors.map fun ctor => (ctor.name, ctor.docstring?)
    | _ => #[]
  nested.foldlM (init := {}) fun docs (decl, fallback?) => do
    let html ← docstringHtmlForDecl env decl fallback? texPrelude
    return docs.insert decl html

private def renderParentsSection
    (decl : Name)
    (parents : Array Verso.Genre.Manual.Block.Docstring.ParentInfo) :
    ExternalDeclHighlightRender (Option RawDeclSection) :=
  open Verso.Output.Html in do
  if parents.isEmpty then
    pure none
  else
    let rows ← parents.mapM fun parent => do
      let parentHtml ← highlightedToHtml parent.parent
      pure {{<li><code class="hl lean inline">{{parentHtml}}</code></li>}}
    let labelId := externalDeclSectionLabelId decl "Extends"
    pure <| some {
      id := labelId
      label := "Extends"
      body := {{<ul class="extends">{{rows}}</ul>}}
    }

private def renderDeclHtmlDocstringFromInfoE
    (decl : Name) (cinfo : ConstantInfo) : MetaM ExternalDeclRenderResult := do
  let env ← getEnv
  let declType ←
    withOptions (verso.docstring.allowMissing.set · true) <|
      Verso.Genre.Manual.Block.Docstring.DeclType.ofName decl (hideStructureConstructor := true)
  let signature ← Verso.Genre.Manual.Signature.forName decl
  -- External declaration math selects the project-wide macro table via
  -- `data-bp-tex-prelude-id="default"`; do not bake chapter-local preludes.
  let texPrelude := ""
  let docstring? ← docstringWithFormatForDecl env decl none texPrelude
  let nestedDocstrings ← nestedDocstrings env declType texPrelude

  let rendered := renderWithHoverPayloads <| do
    let ctorSection? : Option RawDeclSection ←
      match declType with
      | .structure isClass ctor? _ _ _ _ =>
        match ctor? with
        | some ctor =>
          let title := if isClass then "Instance Constructor" else "Constructor"
          let ctorHtml ← renderDocNameCtor decl ctor <|
            nestedDocstrings.getD ctor.name (plainDocstringHtml ctor.docstring? texPrelude)
          pure <| rawTitledSection? decl title #[ctorHtml]
        | none => pure none
      | _ => pure none

    let methodsOrFieldsSection? : Option RawDeclSection ←
      match declType with
      | .structure isClass _ _ fieldInfo _ _ =>
        let rows ←
          fieldInfo.filter (fun f => f.subobject?.isNone) |>.mapM fun field =>
            renderFieldSignature field <|
              nestedDocstrings.getD field.projFn (plainDocstringHtml field.docString? texPrelude)
        pure <| rawTitledSection? decl (if isClass then "Methods" else "Fields") rows
      | _ => pure none

    let parentsSection? : Option RawDeclSection ←
      match declType with
      | .structure _ _ _ _ parents _ => renderParentsSection decl parents
      | _ => pure none

    let inductiveCtorsSection? : Option RawDeclSection ←
      match declType with
      | .inductive ctors _ _ =>
        let rows ← ctors.mapM fun ctor =>
          renderDocNameCtor decl ctor <|
            nestedDocstrings.getD ctor.name (plainDocstringHtml ctor.docstring? texPrelude)
        pure <| rawTitledSection? decl "Constructors" rows
      | _ => pure none

    let mut sections : Array RawDeclSection := #[]
    if let some s := ctorSection? then
      sections := sections.push s
    if let some s := parentsSection? then
      sections := sections.push s
    if let some s := methodsOrFieldsSection? then
      sections := sections.push s
    if let some s := inductiveCtorsSection? then
      sections := sections.push s

    let presentation := externalDeclPresentation env declType cinfo
    let signatureWide ← renderExternalDeclSignatureVariant decl presentation.keywordText signature.wide
    let signatureNarrow ← renderExternalDeclSignatureVariant decl presentation.keywordText signature.narrow

    pure {
      decl
      kindClass := presentation.kindClass
      kindMarker := presentation.kindMarker
      signatureWide
      signatureNarrow
      docstring?
      sections
    }
  pure <| .ok rendered

/--
Render one declaration directly from known declaration facts in a canonical
pretty-printing and name-generation context.
Errors represent rendering failures only; declaration lookup is handled by callers.
-/
def renderDeclHtmlDirectFromInfoE
    (decl : Name) (cinfo : ConstantInfo) : MetaM ExternalDeclRenderResult := do
  try
    withCanonicalDeclRenderContext decl <|
      renderDeclHtmlDocstringFromInfoE decl cinfo
  catch ex =>
    return .error (.exception decl (← ex.toMessageData.toString))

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
