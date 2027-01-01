/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Verso.Output.Html
public import VersoBlueprint.Informal.Block.RelatedPanel
public import VersoBlueprint.Informal.Block.Render
public import VersoBlueprint.Informal.CodeSummary
public import VersoBlueprint.Informal.CardLinks
public import VersoBlueprint.Informal.OpenWork
public import VersoBlueprint.PreviewManifest.Index
public import VersoBlueprint.PreviewManifest.RelatedPanel

public section

namespace Informal.PreviewManifest.BlockRender

open Lean
open Verso.Output
open Verso.Output.Html

/-- Re-inject already-rendered HTML fragments as HTML, not escaped text. -/
def htmlFragment (html : String) : Html :=
  .raw html

/-- Related-entry panel positions available in a preview-data-backed block header. -/
inductive RelationPanelKind where
  | group
  | uses
  | usedBy
deriving Repr, Inhabited, BEq

namespace RelationPanelKind

def key : RelationPanelKind → String
  | .group => "group"
  | .uses => "uses"
  | .usedBy => "used-by"

end RelationPanelKind

/-- Genre-specific presentation for preview-data-backed related-entry panels. -/
structure RelationPanelsConfig where
  wrapClass : RelationPanelKind → String :=
    fun kind => s!"bp_relation_wrap bp_preview_data_{kind.key}_wrap"

private def RelationPanelsConfig.apply
    (cfg : RelationPanelsConfig)
    (kind : RelationPanelKind)
    (panelCfg : Informal.RelatedPanel.PanelConfig) :
    Informal.RelatedPanel.PanelConfig :=
  { panelCfg with wrapClass := cfg.wrapClass kind }

/-- Genre-specific presentation knobs for rendering a preview-data-backed Blueprint block. -/
structure RenderConfig where
  wrapperClass : String := "bp_preview_data_node_blueprint"
  codeBodyClass : String := "bp_preview_data_code_body"
  titleRowAttrs? :
    Entry → Option (Array (String × String)) := fun _ => none
  relationPanels : RelationPanelsConfig := {}
  /-- The site's source documents, so source popups name them by title. -/
  sourceDocuments : Array Informal.Source.Document := #[]
  /-- Declared project tags, for optional hover descriptions on tag chips. -/
  tags : Array Informal.Data.TagDeclaration := #[]

/-- Per-node render options for a preview-data-backed Blueprint block. -/
structure RenderOptions where
  displayLabelOverride? : Option String := none
  compact : Bool := false
  showHeader : Bool := true

/--
Rendered content for a Blueprint block shell.

The shell renderer intentionally receives already-rendered HTML here: file-mode
consumers can populate it from a rendered-preview cache, while same-toolchain
consumers can first render stored Manual blocks through the regular Manual/VBP
path and then pass the result through this same assembly path.
-/
structure RenderedContent where
  assessment : Option Validation.NodeAssessment := none
  completion : Option Realizations.Assessment.Completion.Counts := none
  body : Html
  codeBodies : Array Html := #[]
  /-- Facts about the included code bodies; heading facts come from the project entry. -/
  codeData : Informal.BlockCodeData := {}
  /-- The card's links. Detached manifest-backed consumers (such as Slides) leave them and the open work empty. -/
  links : Informal.CardLinks.CardList := {}
  openWork : Informal.OpenWork.CardList := {}

private def renderRelatedPanel
    (cfg : RelationPanelsConfig)
    (kind : RelationPanelKind)
    (panelCfg : Informal.RelatedPanel.PanelConfig)
    (owner : Informal.RelatedPanel.PanelOwner)
    (entries : Array RelatedEntry)
    (entry : Entry)
    (statusOf : Informal.RelatedPanel.StatusLookup) :
    Html :=
  let panelEntries := Informal.PreviewManifest.relatedPanelEntries entries statusOf
  Informal.RelatedPanel.renderPanel ((cfg.apply kind panelCfg).forBlock entry.blockData) owner panelEntries
    (currentLabel? := if kind == .group then some entry.label else none)

private def entryOwner (entry : Entry) : Informal.RelatedPanel.PanelOwner :=
  { title := entry.title, label := entry.label }

private def renderGroupExtra?
    (cfg : RelationPanelsConfig)
    (entry : Entry)
    (group? : Option GroupRelation)
    (statusOf : Informal.RelatedPanel.StatusLookup) : Option Informal.HeaderExtra := do
  let group ← group?
  if group.declared && group.entries.all (·.label == entry.label) then none else
    some <| Informal.HeaderExtra.group <| renderRelatedPanel cfg .group
      (Informal.RelatedPanel.groupPanelConfig group.label group.title group.declared)
      { title := group.title, label := group.label }
      group.entries entry statusOf

private def renderUsesExtra (cfg : RelationPanelsConfig) (entry : Entry) (panels : Panels)
    (statusOf : Informal.RelatedPanel.StatusLookup) : Informal.HeaderExtra :=
  Informal.HeaderExtra.uses <| renderRelatedPanel cfg .uses
    (Informal.RelatedPanel.usesPanelConfigForBlock entry.blockData)
    (entryOwner entry) (panels.usesForFacet entry.facet) entry statusOf

private def renderCodeExtra (entry : Entry) (blockData : Informal.BlockData)
    (openWork : Informal.OpenWork.CardList) : Informal.HeaderExtra :=
  let parts := Informal.CodeSummary.renderParts
    blockData { source := entry.codeData } (fun _ => none) openWork.link?
  Informal.HeaderExtra.code parts.codeEntry

private def renderUsedByExtra (cfg : RelationPanelsConfig) (entry : Entry) (panels : Panels)
    (statusOf : Informal.RelatedPanel.StatusLookup) : Informal.HeaderExtra :=
  Informal.HeaderExtra.usedBy <| renderRelatedPanel cfg .usedBy
    (Informal.RelatedPanel.usedByPanelConfig (some entry.label))
    (entryOwner entry) panels.usedBy entry statusOf

private def renderHeaderExtras
    (cfg : RelationPanelsConfig)
    (entry : Entry)
    (blockData : Informal.BlockData)
    (panels : Panels)
    (statusOf : Informal.RelatedPanel.StatusLookup)
    (openWork : Informal.OpenWork.CardList) :
    Informal.HeaderExtras :=
  Informal.HeaderExtras.forFacet blockData.isProof (renderUsesExtra cfg entry panels statusOf) fun _ => {
    group? := renderGroupExtra? cfg entry panels.group? statusOf
    code? := some (renderCodeExtra entry blockData openWork)
    usedBy? := some (renderUsedByExtra cfg entry panels statusOf)
    markup? := Informal.renderExternalMarkupHeaderExtra? entry.externalMarkup
  }

private def renderCodePanel
    (cfg : RenderConfig)
    (heading : BlockHeading)
    (entry : Entry)
    (content : RenderedContent) :
    Html :=
  if content.codeBodies.isEmpty then
    .empty
  else
    let panelSummary := Informal.CodeSummary.renderPanelIndicator
      entry.label
      { source := content.codeData.nonempty? }
      (fun _ => none)
    let codeHtml := .seq content.codeBodies
    let body := Lean.Html.element "div" (Informal.htmlClassAttrs cfg.codeBodyClass) codeHtml
    let ownerLabel? := some s!"{entry.label}"
    let header := if entry.facet == .proof then Informal.proofReferencesPanelHeader ownerLabel? else
      { owner? := some heading.title, ownerLabel? }
    Informal.mkCodePanel
      header
      panelSummary.summaryTitle
      panelSummary.indicator
      body
      (folded := entry.blockData.foldCodeBlock)

/-- Related blocks' status marks, from the same assessment and Lean code their
headings are drawn from: the statement entry, else the node's primary entry, else a
bodyless node's own metadata, which has no Lean code to show. -/
def _root_.Informal.PreviewManifest.Index.statusOf (index : Informal.PreviewManifest.Index) :
    Informal.RelatedPanel.StatusLookup := fun label => do
  let row? := index.nodesByLabel.get? label
  let assessment := row?.bind (·.assessment)
  let entry? := index.findEntry? (PreviewCache.statementKey label) <|> row?.bind index.primaryEntry?
  let data ← match entry?, row?.bind (·.bodyless) with
    | some entry, _ => some (entry.blockData assessment)
    | none, some node => some {
        toBlockMetadata := node.toBlockMetadata
        kind := node.kind.getD .theorem
        assessment
        count := 0 }
    | none, none => none
  some (Informal.CodeSummary.blockStatusVisual data)

/-- Render a Blueprint block shell from semantic entry data and rendered content.
`statusOf` gives related blocks' status marks for relation popups. -/
def renderWithRenderedContent
    (cfg : RenderConfig)
    (entry : Entry)
    (content : RenderedContent)
    (panels : Panels := {})
    (opts : RenderOptions := {})
    (statusOf : Informal.RelatedPanel.StatusLookup := fun _ => none) :
    Html :=
    let blockData := entry.blockData content.assessment content.completion
    let heading := entry.heading opts.displayLabelOverride?
    let codePanel :=
      if opts.compact || (entry.facet == .proof &&
          !entry.codeData.any (! ·.externalDecls.isEmpty)) then
        .empty
      else
        renderCodePanel cfg heading entry content
    Informal.renderInformalBlockModel {
      data := blockData
      context := Informal.InformalBlockRenderContext.forBlock blockData heading
        (proofOf? := some heading.title)
        (titleRowAttrs? := cfg.titleRowAttrs? entry)
        (headerExtras := renderHeaderExtras cfg.relationPanels entry blockData panels statusOf content.openWork)
        (sourceRefs := entry.sources)
        (sourceDocuments := cfg.sourceDocuments)
        (tagDescription? := fun id => (cfg.tags.find? (·.id == id)).bind (·.description))
        (folded := blockData.foldInformalShell)
      content := #[content.body, content.links.render, content.openWork.render]
      companionPanels := #[codePanel]
      wrapperClass? := some cfg.wrapperClass
      showHeader := opts.showHeader
    }

end Informal.PreviewManifest.BlockRender
