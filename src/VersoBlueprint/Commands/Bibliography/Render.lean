/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Verso
public import VersoManual
public import VersoBlueprint.Cite.Render
public import VersoBlueprint.Commands.Assets
public import VersoBlueprint.Commands.Bibliography
public import VersoBlueprint.Lib.ExtensionDecode
public import VersoBlueprint.PreviewCache
public import VersoBlueprint.Resolve
public import VersoBlueprint.Site.EmbeddedAssets
public import VersoBlueprint.Stylesheet
public import VersoBlueprint.TeX
public import VersoBlueprint.TraversalIndex

public section

namespace Informal.Commands

open Lean
open Verso.Genre.Manual.Bibliography

def bibliographyCss : String := Informal.Site.EmbeddedAssets.bibliographyCss

def bibliographyAssetBundle : BlueprintAssetBundle :=
  previewPanelAssetBundle (cssExtras := [bibliographyCss])

open Verso Doc Elab Genre Manual in
@[block_extension Block.bibliography]
public def Block.bibliography.descr : BlockDescr where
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
        let usageRows := (Informal.TraversalIndex.CitationUsages.backlinks st entry.label).map
          fun (href, use) =>
            let summaryText := use.summary.text st
            let inlineMeta : Output.Html :=
              let detailText? : Option String :=
                match use.kind, use.index with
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
              <a href={href} class="bp_bibliography_use_line">
                {.text summaryText}
                {inlineMeta}
              </a>}
            let previewLine : Output.Html :=
              match use.summary.theoremCtx with
              | some theoremCtx =>
                let previewKey :=
                  PreviewCache.key theoremCtx.label (if theoremCtx.isProof then .proof else .statement)
                let previewId :=
                  s!"bp-bib-use-{Informal.HoverRender.previewKey href}"
                let previewTarget := { Informal.HoverRender.InlinePreviewTarget.withLookupKey
                  previewId summaryText previewKey with eyebrow? := some "Cited in" }
                Informal.HoverRender.inlinePreviewTargetNode lineNode previewTarget
              | Option.none => lineNode
            html%{<li class="bp_bibliography_use_item">
              {previewLine}
            </li>}
        pure html%{
          <li id={itemId}>
            {rendered}
            <details class="bp_bibliography_uses">
              <summary>{s!"Cited from ({usageRows.size})"}</summary>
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
