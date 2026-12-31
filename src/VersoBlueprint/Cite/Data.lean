/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoManual.Bibliography
import Vir.Package.Name
public import VersoBlueprint.Commands.Common
public import VersoBlueprint.Data
public import VersoBlueprint.Informal.Block.Model
public import VersoBlueprint.Informal.Block.Store
public import VersoBlueprint.Lib.ExtensionDecode
public import VersoBlueprint.Lib.HoverRender
public import VersoBlueprint.TeX
public import VersoBlueprint.TraversalIndex

public section

open Lean Elab Command
open Verso Doc Elab
open Verso.Genre Manual
open Verso.ArgParse

namespace Informal.Cite

open Verso.Genre.Manual.Bibliography

def citeAssetBundle : Informal.Commands.BlueprintAssetBundle :=
  Informal.Commands.previewPanelAssetBundle

def parseBibLabel (s : String) : Name :=
  let s := s.trimAscii.toString
  let n := s.toName
  if n.isAnonymous then Name.mkSimple s else n

def normalizeLabel (label : String) : String :=
  (parseBibLabel label).toString

/-- Identity shared by the bibliography row and previews of a registered work.
Keep name components distinct and use a fragment-safe separator. -/
def citationAnchorId (label : String) : String :=
  (Vir.nameKey (parseBibLabel label)).replace "/" "_"

/-- The entry fragment shared by inline citations and their bibliography rows. -/
def bibliographyEntryId (label : String) : String :=
  s!"bp-bib-{citationAnchorId label}"

/-- A direct citation reserves its declaration name without adding a bibliography row.
Only an explicit attribute can promote that same declaration to a listed work. -/
private structure Binding where
  label : Name
  decl : Name
  listed : Bool

private structure Registry where
  byLabel : Lean.NameMap Binding := {}
  localEntries : Array Binding := #[]
deriving Inhabited

private def bindLabel (bindings : Lean.NameMap Binding) (entry : Binding) :
    Except String (Lean.NameMap Binding) := do
  if let some prev := bindings.find? entry.label then
    if prev.decl != entry.decl then
      throw s!"Conflicting bibliography label '{entry.label}' for '{prev.decl}' and '{entry.decl}'. Use distinct labels."
    if prev.listed || !entry.listed then return bindings
  return bindings.insert entry.label entry

private initialize bibExt : PersistentEnvExtension Binding Empty Registry ←
  registerPersistentEnvExtension {
    mkInitial := pure {}
    addImportedFn := fun modules => do
      let mut byLabel := {}
      for entries in modules do
        for entry in entries do
          byLabel ← IO.ofExcept (bindLabel byLabel entry)
      pure { byLabel }
    addEntryFn := fun _ impossible => nomatch impossible
    exportEntriesFn := fun st => st.localEntries
  }

/-- Reserve the label at elaboration so importing a chapter preserves exactly
the declaration its inline citation used, even without a bibliography block. -/
def registerBinding (label decl : Name) (listed : Bool) : CoreM Unit := do
  let entry : Binding := { label, decl, listed }
  let st := bibExt.getState (← getEnv)
  let byLabel ← ofExcept (bindLabel st.byLabel entry)
  modifyEnv fun env => bibExt.setState env { byLabel, localEntries := st.localEntries.push entry }

def lookupDecl? (env : Environment) (label : String) : Option Name :=
  ((bibExt.getState env).byLabel.find? (parseBibLabel label)).map (·.decl)

def allBibEntries (env : Environment) : List (String × Name) :=
  let entries := (bibExt.getState env).byLabel.toArray.filterMap fun (label, entry) =>
    if entry.listed then some (label.toString, entry.decl) else none
  let entries := Array.qsort entries (fun a b => a.1 < b.1)
  Array.toList entries

inductive CitePartKind where
  | chapter
  | section
  | theorem
  | proposition
  | lemma
  | corollary
  | page
  | equation
  | figure
deriving Inhabited, Repr, BEq, FromJson, ToJson, Quote

def CitePartKind.parse? (s : String) : Option CitePartKind :=
  match s.trimAscii.toString.toLower with
  | "chapter" | "ch" => some .chapter
  | "section" | "sec" => some .section
  | "theorem" | "thm" => some .theorem
  | "proposition" | "prop" => some .proposition
  | "lemma" | "lem" => some .lemma
  | "corollary" | "cor" => some .corollary
  | "page" | "p" | "pp" => some .page
  | "equation" | "eq" => some .equation
  | "figure" | "fig" => some .figure
  | _ => none

def CitePartKind.text : CitePartKind → String
  | .chapter => "Chapter"
  | .section => "Section"
  | .theorem => "Theorem"
  | .proposition => "Proposition"
  | .lemma => "Lemma"
  | .corollary => "Corollary"
  | .page => "p."
  | .equation => "Equation"
  | .figure => "Figure"

inductive CitationStyle where
  | textual
  | parenthetical
  | here
deriving Inhabited, Repr, BEq, FromJson, ToJson, Quote

structure CiteItem where
  label : String
  citation : Citable
deriving FromJson, ToJson

/--
Serialized payload for one bibliography citation inline.

This keeps the citation targets plus any locator information (`kind` / `index`)
so traversal can later register reverse-usage metadata for the bibliography panel.
-/
structure CiteInlineData where
  citations : List CiteItem := []
  style : CitationStyle := .parenthetical
  kind : Option CitePartKind := none
  index : Option String := none
deriving Inhabited, FromJson, ToJson

/--
One numbered document location extracted from the current part-header stack.

`number` is already normalized to display text because the underlying Manual
numbering can be numeric or alphabetic (for example appendices).
-/
structure HeaderLocation where
  title : String
  number : Option String := none
deriving Inhabited, FromJson, ToJson

/--
Reference to the informal block surrounding a bibliography citation use site.

The label and facet identify the use site; its kind and number come from the
shared rendering registry when the citation summary is displayed.
-/
structure TheoremContext where
  label : Informal.Data.Label
  isProof : Bool := false
deriving Inhabited, FromJson, ToJson

/--
Structured location summary for a bibliography citation use.

This is intentionally stored as data rather than preformatted text so the final
"Cited from" panel can render numbering using the same block-numbering policy as
the main blueprint HTML.
-/
structure CitationSummary where
  chapter : Option HeaderLocation := none
  sectionLoc : Option HeaderLocation := none
  theoremCtx : Option TheoremContext := none
  documentName : Option String := none
deriving Inhabited, FromJson, ToJson

/-- One authored citation occurrence. Verso's external tag supplies its destination. -/
structure CitationUse where
  id : Verso.Multi.InternalId
  summary : CitationSummary
  kind : Option CitePartKind := none
  index : Option String := none
deriving FromJson, ToJson

/-- Traversal indexes each cited work by its registered label. The work supplies
one preview, even when the bibliography is absent. Its uses supply backlinks. -/
structure CitedWork where
  citation : Citable
  uses : Array CitationUse := #[]
deriving FromJson, ToJson

/-- Traversal may revisit an inline. Refresh its location instead of adding a backlink. -/
private def recordUse (citation : Citable) (site : CitationUse) (previous : Json) : Json :=
  let uses := match fromJson? (α := CitedWork) previous with
    | .ok work => work.uses
    | .error _ => #[]
  let uses := match uses.findFinIdx? (·.id == site.id) with
    | some i => uses.set i.val site i.isLt
    | none => uses.push site
  toJson ({ citation, uses } : CitedWork)

private def headerTitle (h : PartHeader) : String :=
  (h.metadata.bind (·.shortContextTitle) <|> h.metadata.bind (·.shortTitle)).getD h.titleString

private def headerLocations (headers : Array PartHeader) : Array HeaderLocation := Id.run do
  let mut out : Array HeaderLocation := #[]
  let mut nums : Array String := #[]
  for h in headers[1:] do
    if let some n := h.metadata.bind (·.assignedNumber) then
      nums := nums.push (toString n)
    let number? :=
      if nums.isEmpty then
        none
      else
        some (String.intercalate "." nums.toList)
    out := out.push { title := headerTitle h, number := number? }
  out

private def chapterText (h : HeaderLocation) : String :=
  match h.number with
  | some n => s!"Chapter {n}: {h.title}"
  | none => s!"Chapter: {h.title}"

private def sectionText (h : HeaderLocation) : String :=
  match h.number with
  | some n => s!"Section {n}: {h.title}"
  | none => s!"Section: {h.title}"

private def theoremContext? (ctxt : TraverseContext) : Option TheoremContext :=
  let rec go (ctx : List BlockContext) : Option TheoremContext :=
    match ctx with
    | [] => none
    | .other b :: rest =>
      if b.name.toString == "Informal.Block.informal" then
        match fromJson? (α := Informal.BlockOccurrence) b.data with
        | .ok d => some { label := d.label, isProof := d.isProof }
        | .error _ => go rest
      else
        go rest
    | _ :: rest => go rest
  go ctxt.blockContext.toList.reverse

/-- Render a stored citation-summary payload using the current traversal state. -/
def CitationSummary.text (summary : CitationSummary) (state : TraverseState) : String := Id.run do
  let mut parts : Array String := #[]
  if let some chapter := summary.chapter then
    parts := parts.push (chapterText chapter)
  if let some sectionLoc := summary.sectionLoc then
    parts := parts.push (sectionText sectionLoc)
  if let some theoremCtx := summary.theoremCtx then
    let title := match Informal.TraversalIndex.Nodes.display? state theoremCtx.label with
      | some display => if theoremCtx.isProof then display.proofTitle else display.title
      | none => theoremCtx.label.toString
    parts := parts.push title
  if parts.isEmpty then
    summary.documentName.getD "Document root"
  else
    String.intercalate ", " parts.toList

private def usageSummary (ctxt : TraverseContext) : CitationSummary := Id.run do
  let hs := headerLocations ctxt.headers
  {
    chapter := hs[0]?
    sectionLoc := if hs.size > 1 then hs.back? else none
    theoremCtx := theoremContext? ctxt
    documentName := ctxt.path.back?
  }

private partial def inlineToPlain : Doc.Inline Manual → String
  | .text s | .code s | .math _ s => s
  | .bold xs | .emph xs | .concat xs | .other _ xs | .link xs _ =>
    xs.toList.foldl (init := "") fun acc x => acc ++ inlineToPlain x
  | .linebreak .. => " "
  | .footnote _ xs => xs.toList.foldl (init := "") fun acc x => acc ++ inlineToPlain x
  | .image alt _ => alt

private def authorText (c : Citable) : String :=
  let last (x : Doc.Inline Manual) := inlineToPlain (Bibliography.lastName x)
  match c.authors.toList with
  | [] => "?"
  | [a] => last a
  | [a, b] => s!"{last a} and {last b}"
  | a :: _ => s!"{last a} et al."

def normalizedLocatorIndex (index : Option String) : Option String :=
  match index.map (·.trimAscii.toString) with
  | some i =>
    if i.isEmpty then Option.none else some i
  | Option.none => Option.none

def locatorText (kind : Option CitePartKind) (index : Option String) : Option String :=
  let index := normalizedLocatorIndex index
  match kind, index with
  | Option.none, Option.none => Option.none
  | some k, Option.none => some k.text
  | Option.none, some i => some i
  | some k, some i =>
    some s!"{k.text} {i}"

/-- Arrange citation pieces, the locator and an authored note in the order every
output uses. `group` wraps a composite part, such as an HTML span; text outputs
pass `id`. -/
def CiteInlineData.layout [Append α] (cfg : CiteInlineData) (text : String → α) (group : α → α)
    (pieces : List α) (note? : Option α) : α :=
  let body := match pieces with
    | [] => text ""
    | first :: rest => rest.foldl (init := first) fun acc piece => acc ++ group (text "; ") ++ piece
  let core := match locatorText cfg.kind cfg.index with
    | some loc => group (body ++ text ", " ++ group (text loc))
    | none => body
  match cfg.style, note? with
  | .parenthetical, none => group (text "(" ++ core ++ text ")")
  | .parenthetical, some note => group (text "(" ++ core ++ text ", " ++ note ++ text ")")
  | .textual, none | .here, none => core
  | .textual, some note | .here, some note => group (core ++ text ", " ++ note)

private def pieceText (style : CitationStyle) (c : Citable) : String :=
  let who := authorText c
  let year := c.year
  match style with
  | .textual => s!"{who} ({year})"
  | .parenthetical | .here => s!"{who}, {year}"

/-- The traversal index locates the bibliography. Readers of a citation
need the row identified by its exact label on that page. -/
def CiteItem.bibliographyHref? (item : CiteItem) (state : TraverseState) : Option String :=
  (TraversalIndex.Bibliography.href? state item.label).map fun href =>
    s!"{href.takeWhile (· != '#')}#{bibliographyEntryId item.label}"

/-- The text of one cited item and its bibliography destination, if the site has one. -/
def CiteItem.reference (item : CiteItem) (state : TraverseState) (style : CitationStyle) :
    String × Option String :=
  (pieceText style item.citation, item.bibliographyHref? state)

/-- The work determines the body and its destination. Style and notes stay
inline, and the trigger supplies the locator for this occurrence. -/
def CiteItem.previewKey (item : CiteItem) : String :=
  s!"bp-cite-{citationAnchorId item.label}"

def CiteItem.previewTitle (item : CiteItem) : String :=
  s!"Bibliography: {item.label}"

def CiteInlineData.previewEyebrow (cfg : CiteInlineData) : String :=
  match locatorText cfg.kind cfg.index with
  | none => "Citation"
  | some loc => s!"Citation · {loc}"

open Verso Doc Elab Genre Manual in
inline_extension Inline.bpCite (citations : List CiteItem) (style : CitationStyle := .parenthetical)
    (kind : Option CitePartKind := none) (index : Option String := none) where
  data := toJson ({ citations, style, kind, index } : CiteInlineData)
  traverse id data _contents := do
    let some cfg ← Informal.ExtensionDecode.decode? (α := CiteInlineData) data
        (fun _ => "Malformed data in Inline.bpCite.traverse")
      | return none
    let ctxt ← read
    let path := ctxt.path
    let tagBase :=
      match cfg.citations with
      | [] => "--bp-cite"
      | first :: _ => s!"--bp-cite-{citationAnchorId first.label}"
    let _ ← Verso.Genre.Manual.externalTag id path tagBase
    let site : CitationUse := {
      id, summary := usageSummary ctxt, kind := cfg.kind, index := normalizedLocatorIndex cfg.index
    }
    for item in cfg.citations do
      modify fun st =>
        Informal.TraversalIndex.CitationUsages.modifyData st item.label (recordUse item.citation site)
    pure none
  extraCss := citeAssetBundle.css
  extraJs := citeAssetBundle.js
  usePackages := Informal.TeX.standardMathUsePackages
  toTeX :=
    open Verso.Output.TeX in
    some <| fun go _id data content => do
      let some cfg ← Informal.ExtensionDecode.decode? (α := CiteInlineData) data
          (fun _ => "Malformed data in Inline.bpCite.toTeX")
        | pure .empty
      let pieces := cfg.citations.map fun item => Output.TeX.raw (pieceText cfg.style item.citation)
      let note? ← if content.isEmpty then pure none else some <$> content.mapM go
      pure <| cfg.layout .raw id pieces (note?.map Output.TeX.seq)
  toHtml :=
    open Verso.Doc.Html in
    some <| fun goI id data content => do
      let some cfg ← Informal.ExtensionDecode.decode? (α := CiteInlineData) data
          (fun _ => "Malformed data in Inline.bpCite.toHtml")
        | pure .empty
      let st ← HtmlT.state
      let inPreviewRender ← Informal.HoverRender.inInlinePreviewRender
      let mkLink (item : CiteItem) := do
        let (txt, href?) := item.reference st cfg.style
        let linkNode : Output.Html :=
          match href? with
          | some href => html%{<a href={href}>{.text txt}</a>}
          | Option.none => .text txt
        if inPreviewRender then
          pure linkNode
        else
          let previewTarget := { Informal.HoverRender.InlinePreviewTarget.manifestBacked
            item.previewKey item.previewTitle with eyebrow? := some cfg.previewEyebrow }
          -- A linked citation already has a keyboard stop on the anchor.
          pure <| Informal.HoverRender.inlinePreviewTargetNode linkNode previewTarget
            (focusable := href?.isNone)
      let links ← cfg.citations.mapM mkLink
      let note? ← if content.isEmpty then pure none else some <$> content.mapM goI
      let span (h : Output.Html) : Output.Html := html%{<span>{h}</span>}
      let inline := cfg.layout .text span links (note?.map Output.Html.seq)
      -- Only the original occurrence owns the backlink destination.
      if inPreviewRender then return inline
      let some tag := st.externalTags[id]? | return inline
      return html%{<span id={tag.htmlId.toString}>{inline}</span>}

end Informal.Cite

namespace Informal.TraversalIndex.CitationUsages

/-- Enumerate one work per label, preserving per-work decode errors. -/
def entries (state : Verso.Genre.Manual.TraverseState) :
    Array (Except Informal.TraversalIndex.DecodeError
      (Informal.TraversalIndex.StoredEntry Informal.Cite.CitedWork)) :=
  Informal.TraversalIndex.decodeStoreEntries state domainName

/-- Resolve links from the final traversal state, in document URL order. -/
def backlinks (state : Verso.Genre.Manual.TraverseState) (label : String) :
    Array (String × Informal.Cite.CitationUse) := Id.run do
  let some obj := object? state label | return #[]
  let .ok work := Lean.fromJson? (α := Informal.Cite.CitedWork) obj.data | return #[]
  return (work.uses.filterMap fun site =>
    state.externalTags[site.id]?.map fun tag => (tag.relativeLink, site)).qsort (·.1 < ·.1)

end Informal.TraversalIndex.CitationUsages

