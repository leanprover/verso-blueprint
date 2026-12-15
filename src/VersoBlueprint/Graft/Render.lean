/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Verso.Output.Html
import VersoBlueprint.Html
import VersoBlueprint.Graft.Node
import VersoBlueprint.PreviewBody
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
  /-- Typed prose bodies by preview key, as `PreviewBody.readBodies` reads them. -/
  typedBodies : Std.HashMap String (Array Informal.PreviewSource.ManualBlock) := {}
  /-- Whether the generating site has a project TeX prelude. -/
  hasTexPrelude : Bool := false
  logError : String → IO Unit := fun _ => pure ()

namespace RenderContext

public def ofPreviewData?
    (manifest? : Option Informal.PreviewManifest.File)
    (htmlCache? : Option Informal.PreviewManifest.HtmlCache.File := none)
    (typedBodies : Std.HashMap String (Array Informal.PreviewSource.ManualBlock) := {})
    (logError : String → IO Unit := fun _ => pure ()) : RenderContext :=
  let htmlCache := htmlCache?.getD {}
  {
    manifestIndex? := manifest?.map (·.index)
    htmlCacheIndex := htmlCache.index
    typedBodies
    hasTexPrelude := manifest?.any (!·.texPrelude.trimAscii.isEmpty)
    logError
  }

/-- The context of a generated site's data directory: its manifest, HTML cache and the
typed bodies the manifest locates. -/
public def ofDataDirectory (dataDir : System.FilePath)
    (logError : String → IO Unit := fun _ => pure ()) : IO RenderContext := do
  let manifest ← Informal.PreviewManifest.readFile (dataDir / Informal.PreviewManifest.manifestFilename)
  let htmlCache ← Informal.PreviewManifest.HtmlCache.readFile
    (dataDir / Informal.PreviewManifest.htmlCacheFilename)
  let typedBodies ← Informal.PreviewBody.readBodies dataDir (manifest.previews.filterMap (·.typedBody))
  return ofPreviewData? manifest htmlCache typedBodies logError

/-- The context of preview data generated in this process, optionally with a replaced
manifest or HTML cache. -/
public def ofFiles (files : Informal.PreviewManifest.Files)
    (manifest : Informal.PreviewManifest.File := files.manifest)
    (htmlCache : Informal.PreviewManifest.HtmlCache.File := files.htmlCache)
    (logError : String → IO Unit := fun _ => pure ()) : IO RenderContext := do
  let mut typedBodies := {}
  for chunk in files.bodyChunks do
    let json ← IO.ofExcept (Lean.Json.parse chunk.json)
    for (key, blocks) in (← IO.ofExcept (Informal.PreviewBody.readChunk json)).records do
      typedBodies := typedBodies.insert key blocks
  return ofPreviewData? manifest htmlCache typedBodies logError

/-- An entry's prose or rendered body as HTML: its typed body rendered natively, else
its rendered fragment. -/
public def bodyHtml? (ctx : RenderContext) (entry : Informal.PreviewManifest.Entry) :
    IO (Option String) := do
  if entry.typedBody.isNone then return ctx.htmlCacheIndex.findHtml? entry.key
  let some blocks := ctx.typedBodies[entry.key]? | return none
  return some (← Informal.PreviewBody.renderHtml blocks ctx.hasTexPrelude).render

private structure ContentDiagnostic where
  title : String
  detail : String

/-- Use the same selected panels as the graft. Only inspect the cache again to
explain why the collector omitted a required member. -/
private def codeOnlyGroupProblem?
    (ctx : RenderContext) (entry : Informal.PreviewManifest.Entry)
    (panels : Array (String × String)) : Option String := Id.run do
  if entry.leanCodePreviewKeys.isEmpty then return some "no Lean code preview keys"
  for key in entry.leanCodePreviewKeys do
    if Informal.PreviewResources.textIsBlank key then return some "empty code preview key"
    if key == entry.key then return some s!"{key} (references itself)"
    if let some index := ctx.manifestIndex? then
      let some member := index.findEntry? key | return some s!"{key} (missing from manifest)"
      unless member.targetKind == .leanDecl || member.targetKind == .inlineLeanCode do
        return some s!"{key} (not a Lean code preview entry)"
    unless panels.any (·.1 == key) do
      let some body := ctx.htmlCacheIndex.findHtml? key
        | return some s!"{key} (missing from HTML cache)"
      if Informal.PreviewResources.textIsBlank body then
        return some s!"{key} (blank in HTML cache)"
      return some s!"{key} (blank code override)"
  return none

private def resolveRenderedContent
    (ctx : RenderContext)
    (node : BlueprintNode)
    (entry : Informal.PreviewManifest.Entry) :
    IO (Except ContentDiagnostic Informal.PreviewManifest.BlockRender.RenderedContent) := do
  let bodyHtml ←
    match ← ctx.bodyHtml? entry with
    | none =>
        ctx.logError s!"Blueprint HTML cache: missing rendered body for {entry.key}"
        return .error {
          title := "Blueprint HTML cache entry not found"
          detail := entry.key
        }
    | some bodyHtml => pure bodyHtml
  if Informal.PreviewResources.textIsBlank bodyHtml then
    ctx.logError s!"Blueprint HTML cache: blank rendered body for {entry.key}"
    return .error {
      title := "Blueprint HTML cache entry not found"
      detail := s!"{entry.key} (blank rendered body)"
    }
  let codeEntries := if node.compact then #[] else ctx.htmlCacheIndex.codeHtmlEntries entry
  if !node.compact && entry.codeOnlyPreview then
    if let some problem := ctx.codeOnlyGroupProblem? entry codeEntries then
      ctx.logError s!"Blueprint HTML cache: incomplete code-only group for {entry.key}: {problem}"
      return .error {
        title := "Blueprint code-only group incomplete"
        detail := s!"{entry.key}: {problem}"
      }
  let codeData := codeEntries.foldl (init := ({} : Informal.BlockCodeData)) fun facts (key, _) =>
    let data := ctx.manifestIndex?.bind (·.findEntry? key) |>.bind (·.codeData)
    facts.append (data.getD {})
  let codeBodies := codeEntries.map fun (_, html) =>
    Informal.PreviewManifest.BlockRender.htmlFragment html
  let row := ctx.manifestIndex?.bind (·.nodesByLabel.get? entry.label)
  return .ok {
    assessment := row.bind (·.assessment)
    completion := row.bind (·.completion)
    realizations := (row.map (·.realizations)).getD {}
    body := Informal.PreviewManifest.BlockRender.htmlFragment bodyHtml
    codeBodies
    codeData := withFacetExternalChecks codeData entry.codeData
  }

public def renderedContent?
    (ctx : RenderContext)
    (node : BlueprintNode)
    (entry : Informal.PreviewManifest.Entry) :
    IO (Option Informal.PreviewManifest.BlockRender.RenderedContent) := do
  match ← ctx.resolveRenderedContent node entry with
  | .ok content => pure (some content)
  | .error _ => pure none

end RenderContext

public def renderNotice (baseClass kind title detail : String) : Html :=
  html%{
    <div class={baseClass ++ " " ++ baseClass ++ "_" ++ kind}>
      <strong>{VersoBlueprint.Html.text title}</strong><br/>
      {VersoBlueprint.Html.text detail}
    </div>
  }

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
        match ← ctx.resolveRenderedContent node entry with
        | .error diag =>
            pure <| cfg.renderMissingNode node diag.title diag.detail
        | .ok content =>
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
