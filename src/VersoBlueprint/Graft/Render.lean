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
  /-- Prose and highlighted inline code use the same body store. -/
  typedBodies : Std.HashMap String (Array Informal.PreviewSource.ManualBlock) := {}
  snippets : DeclSnippet.Lookup := { locator? := fun _ => none, chunk? := fun _ => none }
  /-- A render pass owns its hover table. Slides continues it after expanding the grafts. -/
  hovers? : Option (IO.Ref (Verso.Code.Hover.State Html)) := none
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

open Informal.PreviewManifest

private def loadTyped (manifest : File) (cache : HtmlCache.File)
    (loadBody : String → IO String)
    (loadSnippet : VersoBlueprint.ChunkLocator → IO DeclSnippet.EmittedDeclChunk)
    (logError : String → IO Unit) : IO RenderContext := do
  let mut bodies := #[]
  let mut locators : Lean.NameMap VersoBlueprint.ChunkLocator := {}
  let mut chunks := #[]
  let mut seen : Std.HashSet String := {}
  for entry in manifest.previews do
    if let some loc := entry.typedBody then bodies := bodies.push loc
    match entry.declPopupItems with
    | #[.inlineCode loc] => bodies := bodies.push loc
    | #[.snippet loc ..] =>
      locators := locators.insert entry.label loc
      unless seen.contains loc.chunkName do
        chunks := chunks.push (← loadSnippet loc)
        seen := seen.insert loc.chunkName
    | _ => pure ()
  let typedBodies ← PreviewBody.loadBodies bodies loadBody
  let snippets := DeclSnippet.Lookup.ofChunks locators.find? chunks
  let hovers ← IO.mkRef cache.hoverState
  return { ofPreviewData? manifest cache typedBodies logError with snippets, hovers? := some hovers }

/-- Read the stores next to the selected manifest, including custom Slides paths. -/
public def ofSite (dataDir : System.FilePath) (manifest : File) (cache : HtmlCache.File)
    (logError : String → IO Unit := fun _ => pure ()) : IO RenderContext :=
  loadTyped manifest cache
    (fun name => IO.FS.readFile (dataDir / VersoBlueprint.previewBodyStore.directory / name))
    (fun loc => do
      let path := dataDir / VersoBlueprint.declSnippetStore.directory / loc.chunkName
      let bytes ← IO.FS.readFile path
      let chunk ← IO.ofExcept <| (Lean.Json.parse bytes >>= VersoBlueprint.DeclSnippet.readDeclChunk).mapError
        (s!"Blueprint declaration chunk {path}: " ++ ·)
      IO.ofExcept <| VersoBlueprint.DeclSnippet.validateManualChunk chunk
      return { chunkName := loc.chunkName, revision := loc.revision, chunk }) logError

public def ofDataDirectory (dataDir : System.FilePath)
    (logError : String → IO Unit := fun _ => pure ()) : IO RenderContext := do
  let manifest ← PreviewManifest.readFile (dataDir / manifestFilename)
  let cache ← HtmlCache.readFile (dataDir / htmlCacheFilename)
  ofSite dataDir manifest cache logError

/-- Reuse already decoded declaration chunks when generating and rendering in process. -/
public def ofFiles (files : Files) (manifest : File := files.manifest)
    (htmlCache : HtmlCache.File := files.htmlCache)
    (logError : String → IO Unit := fun _ => pure ()) : IO RenderContext := do
  let bodies := Std.HashMap.ofArray (files.bodyChunks.map fun c => (c.chunkName, c.json))
  let snippets := Std.HashMap.ofArray (files.declSnippetChunks.map fun c => (c.chunkName, c))
  loadTyped manifest htmlCache
    (fun name => do
      let some json := bodies[name]? | throw <| IO.userError s!"Missing Blueprint body chunk {name}"
      return json)
    (fun loc => do
      let some chunk := snippets[loc.chunkName]?
        | throw <| IO.userError s!"Missing Blueprint declaration chunk {loc.chunkName}"
      return chunk) logError

private def panelHtml? (ctx : RenderContext) (facet panel : Entry) : IO (Option String) := do
  let some hovers := ctx.hovers? | return ctx.htmlCacheIndex.findHtml? panel.key
  let state ← hovers.get
  match panel.declPopupItems with
  | #[.inlineCode loc] =>
    let some blocks := ctx.typedBodies[loc.recordKey]? | return none
    let impls := ({} : Verso.Genre.Manual.ExtensionImpls)
      |>.insertBlock ``Verso.Genre.Manual.InlineLean.Block.lean Verso.Genre.Manual.InlineLean.Block.lean.descr
      |>.insertBlock ``Verso.Genre.Manual.Block.lean Verso.Genre.Manual.Block.lean.descr
    let rendered ← renderManualBlocksHtmlWithStateAndHovers blocks impls
      (Verso.Genre.Manual.TraverseState.initialize {}) (logError := ctx.logError) (hoverState := state)
    hovers.set rendered.hoverState
    return some rendered.html.render
  | #[] => return ctx.htmlCacheIndex.findHtml? panel.key
  | _ =>
    let some decl := facet.declarationFor? panel <|> panel.declarationFor? panel | return none
    let adopted := if facet.codeOnlyPreview || facet.sourceBackedPreview then none
      else facet.codeData.bind (·.adoptedDocstring)
    let (html, next) := ExternalCode.renderPreviewHtmlWithCacheHovers #[decl] state
      ctx.snippets.snippet? (adoptedDocstring? := adopted)
    hovers.set next
    return some html.render

def codeHtmlEntries (ctx : RenderContext) (entry : Entry) : IO (Array (String × String)) := do
  let mut result := #[]
  for key in entry.leanCodePreviewKeys do
    if result.any (·.1 == key) then continue
    let some panel := ctx.manifestIndex?.bind (·.findEntry? key) | continue
    let some html ← ctx.panelHtml? entry panel | continue
    unless PreviewResources.textIsBlank html do result := result.push (key, html)
  return result

/-- An entry's prose or rendered body as HTML: its typed body rendered natively, else
its rendered fragment. -/
public def bodyHtml? (ctx : RenderContext) (entry : Informal.PreviewManifest.Entry) :
    IO (Option String) := do
  if entry.isLeanCodePreview then return ← ctx.panelHtml? entry entry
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
      unless member.isLeanCodePreview do
        return some s!"{key} (not a Lean code preview entry)"
    unless panels.any (·.1 == key) do
      let some body := ctx.htmlCacheIndex.findHtml? key
        | return some s!"{key} (missing from HTML cache)"
      if Informal.PreviewResources.textIsBlank body then
        return some s!"{key} (blank in HTML cache)"
      return some s!"{key} (unavailable code panel)"
  return none

private def resolveRenderedContent
    (ctx : RenderContext)
    (node : BlueprintNode)
    (entry : Informal.PreviewManifest.Entry) :
    IO (Except ContentDiagnostic Informal.PreviewManifest.BlockRender.RenderedContent) := do
  let mut body := Html.empty
  unless entry.codeOnlyPreview do
    let some html ← ctx.bodyHtml? entry
      | ctx.logError s!"Blueprint HTML cache: missing rendered body for {entry.key}"
        return .error { title := "Blueprint HTML cache entry not found", detail := entry.key }
    if Informal.PreviewResources.textIsBlank html then
      ctx.logError s!"Blueprint HTML cache: blank rendered body for {entry.key}"
      return .error {
        title := "Blueprint HTML cache entry not found"
        detail := s!"{entry.key} (blank rendered body)"
      }
    body := Informal.PreviewManifest.BlockRender.htmlFragment html
  let codeEntries ← if node.compact then pure #[] else ctx.codeHtmlEntries entry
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
    body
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
    (panels : Informal.PreviewManifest.Panels)
    (statusOf : Informal.RelatedPanel.StatusLookup := fun _ => none) : Html :=
  .element "div" (cfg.nodeAttrs node) <|
    Informal.PreviewManifest.BlockRender.renderWithRenderedContent
      cfg.blockRenderConfig
      entry
      content
      panels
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
              { cfg.blockRenderConfig with sourceDocuments := index.file.sourceDocuments }
            pure <| renderNodeWithContent { cfg with blockRenderConfig } node entry content
              (index.panels entry.label) index.statusOf

public def readBlueprintManifest (path : System.FilePath) :
    IO Informal.PreviewManifest.File :=
  Informal.PreviewManifest.readFile path

public def readBlueprintHtmlCache (path : System.FilePath) :
    IO Informal.PreviewManifest.HtmlCache.File :=
  Informal.PreviewManifest.HtmlCache.readFile path

end Informal.Graft
