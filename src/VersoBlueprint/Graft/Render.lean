/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Verso.Output.Html
import VersoBlueprint.Html
import VersoBlueprint.Graft.Node
import VersoBlueprint.PreviewManifest
import VersoBlueprint.PreviewManifest.BlockRender

namespace Informal.Graft

open Verso.Output
open Verso.Output.Html

/-- The facet owns the authored spellings, captured checks, and render status
for external declarations in its rendered panel, while preserving any missing-HTML
diagnostic synthesized on `facts`. -/
def withFacetExternalChecks (facts : Informal.BlockCodeData)
    (facet : Option Informal.BlockCodeData) : Informal.BlockCodeData :=
  let facetData := facet.getD {}
  let externalDecls := facts.externalDecls.map fun decl =>
    match facetData.externalDecls.find? (·.canonical == decl.canonical) with
    | some facetDecl =>
      { facetDecl with renderError? := facetDecl.renderError? <|> decl.renderError? }
    | none => decl
  let checks := facetData.externalChecks.filter fun (name, _) =>
    externalDecls.any (·.canonical == name)
  { facts with externalDecls, externalChecks := checks }

public structure RenderContext where
  manifestIndex? : Option Informal.PreviewManifest.Index := none
  htmlCacheIndex : Informal.PreviewManifest.HtmlCache.Index := {}
  logError : String → IO Unit := fun _ => pure ()

namespace RenderContext

public def ofPreviewData?
    (manifest? : Option Informal.PreviewManifest.File)
    (htmlCache? : Option Informal.PreviewManifest.HtmlCache.File := none)
    (logError : String → IO Unit := fun _ => pure ()) : RenderContext :=
  let htmlCache := htmlCache?.getD {}
  {
    manifestIndex? := manifest?.map (·.index)
    htmlCacheIndex := htmlCache.index
    logError
  }

public def renderedContent?
    (ctx : RenderContext)
    (node : BlueprintNode)
    (entry : Informal.PreviewManifest.Entry) :
    IO (Option Informal.PreviewManifest.BlockRender.RenderedContent) := do
  match ctx.htmlCacheIndex.findHtml? entry.key with
  | none =>
      ctx.logError s!"Blueprint HTML cache: missing rendered body for {entry.key}"
      pure none
  | some bodyHtml =>
      let codeEntries :=
        if node.compact then
          #[]
        else
          ctx.htmlCacheIndex.codeHtmlEntries entry
      let codeData := codeEntries.foldl (init := ({} : Informal.BlockCodeData)) fun facts (key, _) =>
        let data := ctx.manifestIndex?.bind (·.findEntry? key) |>.bind (·.codeData)
        facts.append (data.getD {})
      let facetDisplayDecls : Array Informal.Data.ExternalRef :=
        (entry.codeData.map (·.displayExternalDecls)).getD #[]
      let codeBodies := codeEntries.map fun (key, html) =>
        let override? : Option Html := do
          let codeEntry ← ctx.manifestIndex?.bind (·.findEntry? key)
          guard (codeEntry.targetKind == Informal.PreviewManifest.EntryKind.leanDecl)
          let facetDecl ← facetDisplayDecls.find? (·.canonical == codeEntry.label)
          if !facetDecl.present || facetDecl.renderError?.isSome then
            some (Informal.ExternalCode.renderPreviewHtml #[facetDecl] (fun _ => none))
          else
            some (Informal.PreviewManifest.BlockRender.htmlFragment
              (Informal.replaceExternalDeclHeaderBadge html
                (Informal.ExternalCode.headerBadgeForDecl facetDecl)))
        override?.getD (Informal.PreviewManifest.BlockRender.htmlFragment html)
      pure <| some {
        assessment := ctx.manifestIndex?.bind (·.nodesByLabel.get? entry.label) |>.bind (·.assessment)
        realizations := (ctx.manifestIndex?.bind (·.nodesByLabel.get? entry.label)).map (·.realizations) |>.getD {}
        body := Informal.PreviewManifest.BlockRender.htmlFragment bodyHtml
        codeBodies
        codeData := withFacetExternalChecks codeData entry.codeData
      }

end RenderContext

public def renderNotice (baseClass kind title detail : String) : Html :=
  {{
    <div class={{baseClass ++ " " ++ baseClass ++ "_" ++ kind}}>
      <strong>{{VersoBlueprint.Html.text title}}</strong><br/>
      {{VersoBlueprint.Html.text detail}}
    </div>
  }}

private def defaultRenderMissingNode (node : BlueprintNode) (title detail : String) : Html :=
  .element "div" node.renderedAttrs <|
    renderNotice "bp_graft_node_notice" "error" title detail

public structure ManifestRenderConfig where
  blockRenderConfig : Informal.PreviewManifest.BlockRender.RenderConfig := {}
  nodeAttrs : BlueprintNode → Array (String × String) := (·.renderedAttrs)
  renderMissingNode : BlueprintNode → String → String → Html := defaultRenderMissingNode
  manifestUnavailableDetail : String :=
    "Provide a Blueprint preview manifest and rendered-fragment cache before rendering graft nodes."

/--
Render a graft node when the semantic manifest entry and already-rendered body
content are both available.

This is the shared assembly point for same-document Manual grafts and
manifest/cache-backed generated consumers.
-/
public def renderNodeWithContent
    (cfg : ManifestRenderConfig)
    (node : BlueprintNode)
    (entry : Informal.PreviewManifest.Entry)
    (content : Informal.PreviewManifest.BlockRender.RenderedContent)
    (group? : Option Informal.PreviewManifest.GroupRelation := none)
    (statusOf : Informal.RelatedPanel.StatusLookup := fun _ => none) : Html :=
  .element "div" (cfg.nodeAttrs node) <|
    Informal.PreviewManifest.BlockRender.renderWithRenderedContent
      cfg.blockRenderConfig
      entry
      content
      group?
      {
        displayLabelOverride? := node.displayLabel?
        compact := node.compact
        showHeader := node.showHeader
      }
      statusOf

public def renderNodeFromManifestCache
    (cfg : ManifestRenderConfig)
    (ctx : RenderContext)
    (node : BlueprintNode) : IO Html := do
  match ctx.manifestIndex? with
  | none =>
    pure <| cfg.renderMissingNode node "Preview manifest unavailable"
      cfg.manifestUnavailableDetail
  | some index =>
    match index.findEntry? node.key with
    | none =>
        pure <| cfg.renderMissingNode node "Blueprint node not found" node.selectionDescription
    | some entry =>
        match ← ctx.renderedContent? node entry with
        | none =>
            pure <| cfg.renderMissingNode node "Blueprint HTML cache entry not found" entry.key
        | some content =>
            let blockRenderConfig :=
              { cfg.blockRenderConfig with sourceDocuments := index.sourceDocuments }
            pure <| renderNodeWithContent { cfg with blockRenderConfig } node entry content
              (index.groupOfEntry? entry) index.statusOf

public def readBlueprintManifest (path : System.FilePath) :
    IO Informal.PreviewManifest.File :=
  Informal.PreviewManifest.readFile path

public def readBlueprintHtmlCache (path : System.FilePath) :
    IO Informal.PreviewManifest.HtmlCache.File :=
  Informal.PreviewManifest.HtmlCache.readFile path

end Informal.Graft
