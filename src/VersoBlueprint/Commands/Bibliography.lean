/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Verso
public import VersoManual
public import VersoBlueprint.Cite.Data
public import VersoBlueprint.Commands.Common
public import VersoBlueprint.Lib.ExtensionDecode
public import VersoBlueprint.PreviewCache
public import VersoBlueprint.Resolve
public import VersoBlueprint.TeX
public import VersoBlueprint.TraversalIndex
public import VersoBlueprint.Stylesheet

public meta import Lean
public meta import Verso
public meta import VersoManual
public meta import VersoBlueprint.Cite.Data
public meta import VersoBlueprint.Commands.Common

public section

namespace Informal.Commands

open Lean Elab Command
open Verso.Genre.Manual.Bibliography

structure BibliographyEntry where
  label : String
  citation : Citable
deriving FromJson, ToJson

structure BibliographyData where
  entries : List BibliographyEntry := []
deriving FromJson, ToJson

def bibliographyCss : String := Informal.Stylesheet.mark Informal.Stylesheet.featureRank (include_str "bibliography.css")

def bibliographyAssetBundle : BlueprintAssetBundle :=
  previewPanelAssetBundle (cssExtras := [bibliographyCss])

open Verso Doc Elab Genre Manual in
block_extension Block.bibliography (biblio : BibliographyData) where
  data := toJson biblio
  usePackages := Informal.TeX.standardMathUsePackages
  traverse id data _contents := do
    let some biblio ← Informal.ExtensionDecode.decode? (α := BibliographyData) data
        (fun _ => "Malformed data in Block.bibliography.traverse")
      | return none
    let path ← (·.path) <$> read
    let _ ← Verso.Genre.Manual.externalTag id path s!"--bp-bibliography"
    for entry in biblio.entries do
      modify fun st =>
        Informal.TraversalIndex.Bibliography.saveId st entry.label id
    return none
  toTeX :=
    open Verso.Output.TeX in
    some <| fun goI _goB _id data _blocks => do
      let .ok data := fromJson? (α := BibliographyData) data
        | Verso.reportError s!"Malformed data in Block.bibliography.toTeX: {data}"
          pure .empty
      let entries := data.entries.toArray.qsort (fun a b => a.citation.sortKey < b.citation.sortKey)
      let items ← entries.mapM fun entry => do
        let rendered ← entry.citation.bibTeX goI
        pure \TeX{\item[\Lean{entry.label}] \Lean{rendered} s!"\n"}
      pure \TeX{\begin{description}\Lean{items}\end{description}}
  toHtml :=
    open Verso.Doc.Html in
    some <| fun goI _goB id data _blocks => do
      let some data ← Informal.ExtensionDecode.decode? (α := BibliographyData) data
          (fun _ => "Malformed data in Block.bibliography.toHtml")
        | pure .empty
      let st ← HtmlT.state
      let entries := data.entries.toArray.qsort (fun a b => a.citation.sortKey < b.citation.sortKey)
      let rows ← entries.mapM fun entry => do
        let rendered ← entry.citation.bibHtml goI
        let itemId := Informal.Cite.bibliographyEntryId entry.label
        let usageHrefs := Informal.TraversalIndex.CitationUsages.hrefs st entry.label
        let usageData : Informal.Cite.CitationUsageData :=
          (Informal.TraversalIndex.CitationUsages.data? st entry.label).getD {}
        let usageDetails := usageData.uses.toArray.qsort (fun a b => a.href < b.href)
        let usageRows : Array Output.Html :=
          if usageDetails.isEmpty then
            usageHrefs.foldl (init := #[]) fun out href =>
              out.push html%{<li><a href={href}>{s!"Citation use {out.size + 1}"}</a></li>}
          else
            usageDetails.map fun use =>
              let summaryText := use.summary.text st
              let inlineMeta : Output.Html :=
                let index? :=
                  match use.index.map (·.trimAscii.toString) with
                  | some i =>
                    if i.isEmpty then Option.none else some i
                  | Option.none => Option.none
                let detailText? : Option String :=
                  match use.kind, index? with
                  | some .page, some i => some s!"Cites page {i}"
                  | some k, some i => some s!"Cites {k.text} {i}"
                  | some .page, Option.none => some "Cites a page"
                  | some k, Option.none => some s!"Cites {k.text}"
                  | Option.none, some i => some s!"Cites reference {i}"
                  | Option.none, Option.none => Option.none
                match detailText? with
                | some detail =>
                  html%{<span class="bp_bibliography_use_inline_meta">
                    {.text s!" - {detail}"}
                  </span>}
                | Option.none => .empty
              let lineNode : Output.Html := html%{
                <a href={use.href} class="bp_bibliography_use_line">
                  {.text summaryText}
                  {inlineMeta}
                </a>}
              let previewLine : Output.Html :=
                match use.summary.theoremCtx with
                | some theoremCtx =>
                  let previewKey :=
                    PreviewCache.key theoremCtx.label (if theoremCtx.isProof then .proof else .statement)
                  let previewId :=
                    s!"bp-bib-use-{Informal.HoverRender.previewKey use.href}"
                  let previewTarget := { Informal.HoverRender.InlinePreviewTarget.withLookupKey
                    previewId summaryText previewKey with eyebrow? := some "Cited in" }
                  Informal.HoverRender.inlinePreviewTargetNode lineNode previewTarget
                | Option.none => lineNode
              html%{<li class="bp_bibliography_use_item">
                {previewLine}
              </li>}
        let usageCount := if usageDetails.isEmpty then usageHrefs.size else usageDetails.size
        pure html%{
          <li id={itemId}>
            {rendered}
            <details class="bp_bibliography_uses">
              <summary>{s!"Cited from ({usageCount})"}</summary>
              <ul class="bp_bibliography_uses_list">
                {if usageRows.isEmpty then html%{<li class="bp_bibliography_empty">No citation uses recorded.</li>} else usageRows}
              </ul>
            </details>
          </li>
        }
      pure html%{
        <div class="bp_bibliography" {...st.htmlId id}>
          <details class="bp_bibliography_section" open>
            <summary>{s!"Bibliography ({entries.size})"}</summary>
            <ul class="bp_bibliography_list">
              {if rows.isEmpty then html%{<li class="bp_bibliography_empty">No bibliography entries registered.</li>} else rows}
            </ul>
          </details>
        </div>
      }
  extraCss := bibliographyAssetBundle.css
  extraJs := bibliographyAssetBundle.js

end Informal.Commands

end

public meta section

namespace Informal.Commands

open Lean Elab Command

open Verso Doc Elab Syntax in
def mkBibliographyPart (stx : Syntax) (endPos : String.Pos.Raw) : PartElabM FinishedPart := do
  let titlePreview := "Blueprint Bibliography"
  let titleText ← Lean.Doc.mkVersoTextFromRef "Blueprint Bibliography"
  let titleInlines : Lean.Doc.VersoInline ←
    `(Lean.Doc.Parser.Inline.text| $titleText:versoText)
  let expandedTitle ← #[titleInlines].mapM (elabInline ·)
  let metadata : Option (TSyntax `term) := some (← `(term| { number := false }))
  let entries := Informal.Cite.allBibEntries (← getEnv)
  if verso.blueprint.debug.commands.get (← Lean.getOptions) then
    logInfo m!"Blueprint bibliography for {entries.length} entries"
  let refs : Array (TSyntax `term) ← entries.toArray.mapM fun (label, decl) =>
    `(BibliographyEntry.mk $(quote label) $(mkIdent decl))
  let block ← ``(Verso.Doc.Block.other
    (Informal.Commands.Block.bibliography
      (BibliographyData.mk (entries := ([$refs,*] : List BibliographyEntry)))) #[])
  let subParts := #[]
  pure <| FinishedPart.mk stx stx expandedTitle titlePreview metadata #[block] subParts endPos

open Verso Doc Elab Syntax PartElabM in
@[part_command Lean.Doc.Parser.Block.command]
def blueprintBibliographyCmd : PartCommand
  | .command v => do
    if v.name.getId != `blueprint_bibliography || !v.args.isEmpty then
      Lean.Elab.throwUnsupportedSyntax
    let stx := v.stx.raw
    let endPos := stx.getTailPos?.get!
    closePartsUntil 1 endPos
    addPart (← mkBibliographyPart stx endPos)
  | _ => (Lean.Elab.throwUnsupportedSyntax : PartElabM Unit)

end Informal.Commands
