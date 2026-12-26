/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoManual
public import VersoBlueprint.Informal.Block.Assets
public import VersoBlueprint.Informal.Block.Splice
public import VersoBlueprint.Informal.Block.Traversal
public import VersoBlueprint.Informal.LeanCodePreview
public import VersoBlueprint.Attribute.Placement.Data
public import VersoBlueprint.Graft.Assets
public import VersoBlueprint.Graft.Node
public import VersoBlueprint.Graft.Render
public import VersoBlueprint.PreviewManifest.BlockRender
public import VersoBlueprint.PreviewRender
public import VersoBlueprint.Lib.ExtensionDecode
public import VersoBlueprint.Lib.PreviewResources
public import VersoBlueprint.Slides.Node.Attrs
public import VersoBlueprint.TeX

public meta import VersoManual
public meta import Verso.Doc.Elab
public meta import VersoBlueprint.Attribute.Placement
public meta import VersoBlueprint.Environment
public meta import VersoBlueprint.Graft.Node
public meta import VersoBlueprint.Slides.Node

public section

set_option doc.verso true

namespace Informal.Graft

open Lean
open Verso Doc Elab
open Verso.Genre Manual
open Verso.Output
open Verso.Output.Html

def manualGraftAssetBundle : Informal.Commands.BlueprintAssetBundle :=
  Informal.Block.Assets.blockAssetBundle.withCss Informal.Graft.cssAssets

private def manualNodeClass (node : Informal.Graft.BlueprintNode) : String :=
  if node.compact then
    "bp_graft_node bp_graft_manifest_node bp_graft_node_compact"
  else
    "bp_graft_node bp_graft_manifest_node"

private def manualNodeAttrs (node : Informal.Graft.BlueprintNode) :
    Array (String × String) :=
  setClassAttr node.renderedAttrs (manualNodeClass node)

private def graftIdPrefix (id : Verso.Multi.InternalId) : String :=
  s!"bp-graft-{(toJson id).compress}"

private def manualBlockRenderConfig (id : Verso.Multi.InternalId) :
    Informal.PreviewManifest.BlockRender.RenderConfig :=
  let idPrefix := graftIdPrefix id
  {
    wrapperClass := "bp_graft_node_blueprint"
    codeBodyClass := "bp_graft_code_body"
    relationPanels := {
      wrapClass := fun kind => "bp_relation_wrap bp_graft_" ++ kind.key ++ "_wrap"
      idPrefix := fun kind entry =>
        match kind with
        | .group => s!"{idPrefix}-group-{entry.label}"
        | .uses => s!"{idPrefix}-uses"
        | .usedBy => s!"{idPrefix}-used-by"
    }
  }

private def manualManifestRenderConfig (id : Verso.Multi.InternalId) :
    Informal.Graft.ManifestRenderConfig :=
  {
    blockRenderConfig := manualBlockRenderConfig id
    nodeAttrs := manualNodeAttrs
  }

private def renderManualBlocks
    [Monad m]
    (goB : Doc.Block Verso.Genre.Manual → Doc.Html.HtmlT Verso.Genre.Manual m Html)
    (blocks : Array (Doc.Block Verso.Genre.Manual)) :
    Doc.Html.HtmlT Verso.Genre.Manual m Html := do
  Html.seq <$> blocks.mapM goB

private def renderLeanCodePreviewBody?
    [Monad m]
    [MonadBuildLog (Doc.Html.HtmlT Verso.Genre.Manual m)]
    (goB : Doc.Block Verso.Genre.Manual → Doc.Html.HtmlT Verso.Genre.Manual m Html)
    (state : TraverseState)
    (id : Verso.Multi.InternalId)
    (resolved : RenderingResolution.Facet)
    (key : String) :
    Doc.Html.HtmlT Verso.Genre.Manual m (Option (Html × Informal.BlockCodeData)) := do
  let some panel ← ExtensionDecode.report? (RenderingResolution.codePanelByKey state key)
    | pure none
  let hasSnippet := Informal.TraversalIndex.ExternalDeclSnippets.hasSnippet state
  let lookupSnippet := Informal.TraversalIndex.ExternalDeclSnippets.lookupSnippet? state
  let (body, facts) ← match panel.preview.source with
    | .inlineBlocks _label blocks _sourceLocation =>
      pure (VersoBlueprint.Html.scopeIds (graftIdPrefix id) (← renderManualBlocks goB blocks), panel.facts)
    | .externalDecl decl =>
      let facetDecl :=
        (resolved.data.codeData.bind fun code =>
          code.displayExternalDecls.find? (·.canonical == decl.canonical)).getD decl
      let facetDecl := Informal.ExternalCode.withResolvedRenderError hasSnippet facetDecl
      let body := Informal.ExternalCode.renderPreviewHtml #[facetDecl]
        lookupSnippet
        (Informal.Resolve.resolveInformalDeclHref? state resolved.preview.label)
        (fun d => Informal.TraversalIndex.ExternalDeclAnchors.htmlIdAttrs state id d.canonical)
        resolved.data.shownAdoptedDocstring?
      pure (body, { externalDecls := #[facetDecl] })
  pure <| some (body, facts)

private def renderLeanCodeBodies
    [Monad m]
    [MonadBuildLog (Doc.Html.HtmlT Verso.Genre.Manual m)]
    (goB : Doc.Block Verso.Genre.Manual → Doc.Html.HtmlT Verso.Genre.Manual m Html)
    (state : TraverseState)
    (id : Verso.Multi.InternalId)
    (resolved : RenderingResolution.Facet) :
    Doc.Html.HtmlT Verso.Genre.Manual m (Array Html × Informal.BlockCodeData) := do
  let mut bodies := #[]
  let mut facts := {}
  for key in RenderingResolution.codePreviewKeys state resolved do
    match ← renderLeanCodePreviewBody? goB state id resolved key with
    | none => pure ()
    | some (body, codeData) =>
        if PreviewResources.htmlIsBlank body then
          pure ()
        else
          bodies := bodies.push body
          facts := facts.append codeData
  pure (bodies, facts)

private def renderManualGraftNode
    [Monad m]
    [MonadBuildLog (Doc.Html.HtmlT Verso.Genre.Manual m)]
    (goB : Doc.Block Verso.Genre.Manual → Doc.Html.HtmlT Verso.Genre.Manual m Html)
    (id : Verso.Multi.InternalId)
    (placement : Placement) :
    Doc.Html.HtmlT Verso.Genre.Manual m Html := do
  let node := placement.config.toNode
  let state ← Doc.Html.HtmlT.state
  let path := (← Doc.Html.HtmlT.context).path
  match RenderingResolution.facetByKey? state node.key with
  | .error error =>
      Verso.reportError error
      pure <| Lean.Html.element "div" (manualNodeAttrs node) <|
        renderNotice "bp_graft_node_notice" "error" "Invalid Blueprint node" error
  | .ok none =>
      pure <| Lean.Html.element "div" (manualNodeAttrs node) <|
        renderNotice "bp_graft_node_notice" "error" "Blueprint node not found"
          node.selectionDescription
  | .ok (some resolved) =>
      let preview := resolved.preview
      let entry := Informal.PreviewManifest.blockEntryOfFacet state resolved
      let entry := { entry with
        foldProofBlock := placement.foldProofBlock.getD entry.foldProofBlock
        foldCodeBlock := placement.foldCodeBlock.getD entry.foldCodeBlock
        relationPanelsOpenOnHover :=
          placement.relationPanelsOpenOnHover.getD entry.relationPanelsOpenOnHover }
      let originals (card : Bool) :=
        Informal.TraversalIndex.ExternalMarkup.bodiesFor state resolved.data preview.facet card
      let externalBody? := Informal.ExternalMarkupRender.previewBody? .card (originals true)
      -- An original the author keeps off the cards is content: its card is empty by choice.
      if !preview.hasRenderedBody && entry.leanCodePreviewKeys.isEmpty &&
          (Informal.ExternalMarkupRender.selected? .card (originals false)).isNone then
        pure <| Lean.Html.element "div" (manualNodeAttrs node) <|
          renderNotice "bp_graft_node_notice" "error"
            "Blueprint node has no cached content" node.key
      else
        let body ← if preview.hasRenderedBody then
            let rendered ← renderManualBlocks goB preview.blocks
            pure <| if PreviewResources.htmlIsBlank rendered then externalBody?.getD rendered
              else if preview.target == some id then rendered
              else VersoBlueprint.Html.scopeIds (graftIdPrefix id) rendered
          else pure (externalBody?.getD .empty)
        let (codeBodies, codeData) ←
          if !placement.showsCode then
            pure (#[], {})
          else
            renderLeanCodeBodies goB state id resolved
        let content : Informal.PreviewManifest.BlockRender.RenderedContent := {
          originals := resolved.data.originals
          assessment := resolved.data.assessment
          completion := resolved.data.completion
          body
          codeBodies
          codeData := withFacetExternalChecks codeData resolved.data.codeData
          openWork := .of state path id preview.label preview.facet
        }
        pure <| Informal.Graft.renderNodeWithContent
          { manualManifestRenderConfig id with
            blockRenderConfig := { manualBlockRenderConfig id with
              sourceDocuments := Informal.TraversalIndex.SourceDocuments.forRefs state entry.sources }
            nodeAttrs := fun node => state.htmlId id ++ manualNodeAttrs node }
          node
          entry
          content
          (Informal.PreviewManifest.traversalPanels state entry)
          (fun label => (Informal.TraversalIndex.Nodes.capturedData? state label).map
            Informal.CodeSummary.blockStatusVisual)

/- A placement registers only destinations emitted by its visible renderer. -/
open Verso Doc Elab Genre Manual in
block_extension Block.blueprintGraftNode (placement : Informal.Graft.Placement) where
  data := toJson placement
  usePackages := Informal.TeX.standardMathUsePackages
  traverse id data contents := do
    let some placement ← Informal.ExtensionDecode.decode?
        (α := Informal.Graft.Placement) data
        (fun err => s!"Malformed Blueprint placement ({err}): {data}")
      | pure none
    if let some occurrence := placement.statement then
      if occurrence.role == .defaultPlacement then
        if let some renderNode := Informal.TraversalIndex.Nodes.node? (← get) occurrence.label then
          let selected := Informal.TraversalIndex.DocstringBlocks.resolve? (← get) renderNode.defaultStatement
          let ancestors := placement.expandingAncestors.push (occurrence.label, placement.config.toNode.facet)
          if let some updated ← Informal.splicePreparedBlocksIfChanged id
              (Informal.Graft.Block.blueprintGraftNode placement) contents selected ancestors then
            return some updated
      Informal.registerTraversedBlock id occurrence contents
        (showsCode := placement.showsCode)
    if placement.showsCode then
      -- Forward placements can precede the selected facet during traversal.
      -- Required content is checked by the renderer after traversal completes.
      if let .ok (some resolved) :=
          RenderingResolution.facetByKey? (← get) placement.config.toNode.key then
        for key in RenderingResolution.codePreviewKeys (← get) resolved do
          if let .ok code := RenderingResolution.codePanelByKey (← get) key then
            if let .externalDecl decl := code.preview.source then
              Informal.registerExternalDeclAnchors id resolved.preview.label #[decl]
    pure none
  toTeX :=
    open Verso.Output.TeX in
    some <| fun _goI _goB _id _data _blocks =>
      pure <| .text "This Blueprint graft node is available in the HTML output."
  extraCss := manualGraftAssetBundle.css
  extraJs := manualGraftAssetBundle.js
  toHtml :=
    open Verso.Doc.Html in
    open Verso.Output.Html in
    some <| fun _goI goB id data _blocks => do
      let some placement ← Informal.ExtensionDecode.decode?
          (α := Informal.Graft.Placement) data
          (fun err => s!"Malformed Blueprint placement ({err}): {data}")
        | pure .empty
      renderManualGraftNode goB id placement

private meta def currentGenreIs (genreTerm : Term) : DocElabM Bool := do
  let current := (← readThe DocElabContext).genre
  let expected ← Lean.Elab.Term.elabTerm genreTerm (some (.const ``Verso.Doc.Genre []))
  Lean.Meta.isDefEq current expected

public meta def inManualGenre : DocElabM Bool := do
  currentGenreIs (← `(Verso.Genre.Manual))

private meta def inSlidesGenre : DocElabM Bool := do
  currentGenreIs (← Informal.Slides.slidesGenreTerm)

private meta def manualBlueprintNodeBlock
    (cfg : Informal.Graft.BlueprintNodeConfig) : DocElabM Term := do
  let placement ← elaboratePlacement cfg
  ``(Verso.Doc.Block.other
      (Informal.Graft.Block.blueprintGraftNode $(quote placement))
      #[])

public meta def blueprintNodeBlock (cfg : Informal.Graft.BlueprintNodeConfig) :
    DocElabM Term := do
  Informal.Environment.reportImportedConflicts
  if ← inManualGenre then
    manualBlueprintNodeBlock cfg
  else if ← inSlidesGenre then
    Informal.Slides.blueprintNodeBlock cfg
  else
    throwError "Blueprint graft nodes are only available in Manual and Slides documents"

public meta def blueprintSideBySide : DirectiveExpanderOf Informal.Slides.SideBySideConfig
  | cfg, stxs => do
      unless ← inSlidesGenre do
        throwError "`blueprint_side_by_side` is only available in Slides decks; \
          in Manual documents, place `\{blueprint_node}` commands one after another"
      let contents ← stxs.mapM elabBlock
      Informal.Slides.sideBySideBlock cfg contents

end Informal.Graft

open Verso Doc Elab

/--
Render a Blueprint preview node by label in either a Manual document or a Slides
deck.
-/
@[block_command]
public meta def blueprint_node : BlockCommandOf Informal.Graft.BlueprintNodeConfig
  | cfg => Informal.Graft.blueprintNodeBlock cfg

/--
Lay out Blueprint graft nodes side by side on a slide. Child blocks are ordinary
`{blueprint_node ...}` commands and keep their own options. Only Slides decks
accept this directive.
-/
@[directive]
public meta def blueprint_side_by_side : DirectiveExpanderOf Informal.Slides.SideBySideConfig :=
  Informal.Graft.blueprintSideBySide
