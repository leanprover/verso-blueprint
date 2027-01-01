/-
Copyright (c) 2025 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias, David Thrane Christiansen
-/

module

public import VersoManual
public import VersoBlueprint.Commands.Assets
public import VersoBlueprint.Data
public import VersoBlueprint.Informal.Block
public import VersoBlueprint.Informal.Block.Assets
public import VersoBlueprint.Informal.Block.Common
public import VersoBlueprint.Informal.Block.RelatedPanel
public import VersoBlueprint.Informal.Block.Render
public import VersoBlueprint.Informal.Block.Splice
public import VersoBlueprint.Informal.Block.Store
public import VersoBlueprint.Informal.Block.Traversal
public import VersoBlueprint.Informal.CardLinks
public import VersoBlueprint.Informal.CodeSummary
public import VersoBlueprint.Informal.ExternalCode.Data
public import VersoBlueprint.Informal.ExternalCode.Render
public import VersoBlueprint.Informal.ExternalMarkupRender
public import VersoBlueprint.Informal.OpenWork
public import VersoBlueprint.Lib.ExtensionDecode
public import VersoBlueprint.RenderingResolution
public import VersoBlueprint.Resolve
public import VersoBlueprint.TeX
public import VersoBlueprint.TraversalIndex

public section

open Verso Doc Elab
open Verso.Genre Manual
open Verso.Output.Html
open Lean

namespace Informal
open CodeSummary

private def hasEnclosingCustomBlock
    (id : Verso.Multi.InternalId) (blockContext : Array Manual.BlockContext) : Bool :=
  let ancestors :=
    match blockContext.back? with
    | some (.other container) =>
      if container.id == some id then blockContext.pop else blockContext
    | _ => blockContext
  ancestors.any fun
    | .other _ => true
    | _ => false

open Verso.Doc.Html in
/-- Render this occurrence with relation previews restricted to the resources
prepared for its output. Semantic resolution and numbering remain occurrence-owned. -/
private def informalBlockToHtml
    (renderPreview : PreviewResources.Render := PreviewResources.immediate)
    (groupTables? : Option RelatedPanel.GroupTableSession := none) :
    BlockToHtml Manual (ReaderT Multi.AllRemotes (ReaderT ExtensionImpls (BuildLogT IO))) :=
    fun _goI goB id data blocks => do
      match ← ExtensionDecode.decode? (α := BlockOccurrence) data
          (fun err => s!"Malformed data ({err}): {data}") with
      | none =>
        pure .empty
      | some occurrence =>
        let s ← HtmlT.state
        let ctxt ← HtmlT.context
        let some data ← ExtensionDecode.report? (RenderingResolution.occurrence s occurrence (some ctxt))
          | pure .empty
        let markup :=
          (Informal.TraversalIndex.ExternalMarkup.data? s data.label).map (·.markup.toArray) |>.getD #[]
        let selectedMarkupAndContent? :=
          match data.isProof with
          | false =>
              if blocks.isEmpty then
                Informal.ExternalMarkupRender.selectedContent? {} markup
              else
                none
          | true => none
        let sourceBackedAttrs :=
          match selectedMarkupAndContent? with
          | some (selectedMarkup, _) => Informal.ExternalMarkupRender.sourceBackedAttrs selectedMarkup
          | none => #[]
        let attrs := s.htmlId id ++ sourceBackedAttrs
        let hasSnippet := Informal.TraversalIndex.ExternalDeclSnippets.hasSnippet s
        let lookupSnippet := Informal.TraversalIndex.ExternalDeclSnippets.lookupSnippet? s
        let codeHint? := data.codeData.map fun code =>
          { code with externalDecls := code.externalDecls.map (ExternalCode.withResolvedRenderError hasSnippet) }
        let externalDecls := codeHint?.map (·.displayExternalDecls) |>.getD #[]
        let getDeclHref (decl : Name) : Option String :=
          Resolve.resolveInformalDeclHref? s data.label decl
        let getDeclAnchorAttrs (decl : Data.ExternalRef) : Array (String × String) :=
          (decl.boundName?.map (Informal.TraversalIndex.ExternalDeclAnchors.htmlIdAttrs s id)).getD #[]
        let facet : PreviewCache.Facet := if data.isProof then .proof else .statement
        let openWork := OpenWork.CardList.of s ctxt.path id data.label facet
        let links := CardLinks.CardList.of s id data.label facet
        let headingParts? : Option CodeSummary.RenderParts :=
          match data.isProof with
          | false => some <| CodeSummary.renderParts data {
              codeHref := Informal.TraversalIndex.InlineCode.firstHref? s data.label
              source := codeHint?
              inlineBlocks := Informal.TraversalIndex.InlineCode.blocks s data.label
            } getDeclHref openWork.link?
          | true => none
        let display := data.display s
        let externalPanel : Output.Html ← do
          if externalDecls.isEmpty then
            pure .empty
          else
            let externalCdata : CodeSummary.ComputedData := {
              source := some { externalDecls := externalDecls }
            }
            let externalSummary := CodeSummary.renderPanelIndicator data.label externalCdata getDeclHref
            let panelHeader := if data.isProof then proofReferencesPanelHeader (some s!"{data.label}")
              else codePanelHeader display
            ExternalCode.renderPanelWithPageHovers
              panelHeader
              externalSummary.summaryTitle
              externalSummary.indicator
              externalDecls
              lookupSnippet
              getDeclHref
              getDeclAnchorAttrs
              (folded := data.foldCodeBlock)
              (adoptedDocstring? := data.shownAdoptedDocstring?)
        let content ←
          match selectedMarkupAndContent? with
          | some (_, selectedContent) => pure selectedContent
          | none => blocks.mapM goB
        let codeEntry := (headingParts?.map (·.codeEntry)).getD .empty
        let usesEntry := RelatedPanel.renderUsesExtra s data renderPreview
        -- Only top-level (or built-in container) blocks can reliably claim a page's
        -- shared group-table slot; a custom enclosing block extension may discard
        -- this child's rendered HTML, so nested occurrences stay self-contained
        -- while still reusing the cached prepared table.
        let pagePath? :=
          if hasEnclosingCustomBlock id ctxt.blockContext then none
          else s.externalTags[id]?.map (·.path)
        let groupExtra? ← RelatedPanel.renderGroupExtra s data pagePath? groupTables? renderPreview
        let headerExtras := HeaderExtras.forFacet data.isProof (HeaderExtra.uses usesEntry) fun _ => {
          group? := groupExtra?.map HeaderExtra.group
          usedBy? := some (HeaderExtra.usedBy (RelatedPanel.renderUsedByExtra s data renderPreview))
          markup? := renderExternalMarkupHeaderExtra? markup
          code? := some (HeaderExtra.code codeEntry)
        }
        let declaredTags : Array Data.TagDeclaration ←
          if data.isProof || data.tags.isEmpty then pure #[]
          else
            match Informal.TraversalIndex.RenderOverviews.required s `tags with
            | .ok tags => pure tags
            | .error message => Verso.reportError message; pure #[]
        let tagDescription? (id : String) : Option String :=
          (declaredTags.find? (·.id == id)).bind (·.description)
        return renderInformalBlockModel {
          data
          context := InformalBlockRenderContext.forBlock data
            (display.numberedHeading?.getD { caption := toString data.kind, displayLabel := data.label.toString })
            (proofOf? := some display.title)
            (attrs := attrs)
            (headerExtras := headerExtras)
            (sourceDocuments :=
              Informal.TraversalIndex.SourceDocuments.forRefs s data.sourceRef.toArray)
            (tagDescription? := tagDescription?)
            (folded := data.foldInformalShell)
          content := content ++ #[links.render, openWork.render]
          companionPanels := #[externalPanel]
          partJoin := Informal.TraversalIndex.BlockPartJoins.joinOf s id
        }

@[block_extension Block.informal]
public def Block.informal.descr : BlockDescr where
  usePackages := Informal.TeX.standardMathUsePackages
  traverse id data contents := do
    match ← ExtensionDecode.decode? (α := BlockOccurrence) data
        (fun err => s!"Malformed data ({err}): {data}") with
    | none =>
      pure none
    | some occurrence =>
      if occurrence.role == .adoptedStatement then
        let state ← get
        let adopted := (TraversalIndex.Nodes.node? state occurrence.label).bind (·.adoptedStatement)
        let selected := adopted.bind fun adopted => TraversalIndex.DocstringBlocks.lookup? state adopted.key
        if let some updated ← splicePreparedBlocksIfChanged id
            (Block.informal occurrence) contents selected #[(occurrence.label, "statement")] then
          return some updated
      registerTraversedBlock id occurrence contents
      return none
  toTeX := some <| fun _goI goB _id data blocks => do
      let .ok occurrence := fromJson? (α := BlockOccurrence) data
        | Verso.reportError s!"Malformed data in Block.informal.toTeX: {data}"
          pure .empty
      let st ← Verso.Doc.TeX.state
      let some data ← ExtensionDecode.report? (RenderingResolution.occurrence st occurrence)
        | pure .empty
      let title := data.displayTitle st
      let body ← blocks.mapM goB
      pure <| Informal.TeX.quotedBlock title body
  extraCss := Informal.Block.Assets.blockCssAssets
  extraJs := Informal.Block.Assets.blockJsAssets
  toHtml := some (informalBlockToHtml PreviewResources.immediate)

/-- Bind the standard block HTML renderer's relation presentation hook.
Traversal, TeX, and other supplied extension hooks are retained. -/
def Block.withPreviewRendering (impls : ExtensionImpls)
    (renderPreview : PreviewResources.Render)
    (groupTables? : Option RelatedPanel.GroupTableSession := none) : ExtensionImpls :=
  match impls.getBlock? ``Block.informal with
  | none => impls
  | some descriptor =>
    impls.insertBlock ``Block.informal
      { descriptor with toHtml := some (informalBlockToHtml renderPreview groupTables?) }

/-- Resolve page relation previews immediately against prepared resources. -/
def Block.withPreviewAvailability (impls : ExtensionImpls)
    (available : PreviewKey → Bool) : ExtensionImpls :=
  Block.withPreviewRendering impls (PreviewResources.immediate available)

end Informal
