/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoManual.Bibliography
public import VersoBlueprint.Cite.Data
public import VersoBlueprint.Commands.Assets
public import VersoBlueprint.Informal.Block.Store
public import VersoBlueprint.Lib.ExtensionDecode
public import VersoBlueprint.Lib.HoverRender
public import VersoBlueprint.TeX
public import VersoBlueprint.TraversalIndex

public section

open Lean
open Verso Doc
open Verso.Genre Manual

namespace Informal.Cite

open Verso.Genre.Manual.Bibliography

def citeAssetBundle : Informal.Commands.BlueprintAssetBundle :=
  Informal.Commands.previewPanelAssetBundle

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

/-- The traversal index locates the bibliography. Readers of a citation
need the row identified by its exact label on that page. -/
def CiteItem.bibliographyHref? (item : CiteItem) (state : TraverseState) : Option String :=
  (TraversalIndex.Bibliography.href? state item.label).map fun href =>
    s!"{href.takeWhile (· != '#')}#{bibliographyEntryId item.label}"

/-- The text of one cited item and its bibliography destination, if the site has one. -/
def CiteItem.reference (item : CiteItem) (state : TraverseState) (style : CitationStyle) :
    String × Option String :=
  (pieceText style item.citation, item.bibliographyHref? state)

@[inline_extension Inline.bpCite]
public def Inline.bpCite.descr : InlineDescr where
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
