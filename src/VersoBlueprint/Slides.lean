/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoSlides
public import Verso.Doc.Elab
public import VersoBlueprint.Macros
public import VersoBlueprint.Macros.Render
public import VersoBlueprint.PreviewManifest
import VersoBlueprint.Site.BrowserAssets
public import VersoBlueprint.Slides.Assets
public import VersoBlueprint.Slides.Node
public import VersoBlueprint.Slides.Render

public section

namespace Informal.Slides

open Verso Doc Elab

@[reducible] private def defaultSlidesTraverse :
    Verso.Doc.Traverse VersoSlides.Slides VersoSlides.TraverseM :=
  inferInstance

/--
During the normal Verso Slides traversal, turn `{blueprint_node}` placeholders
into already-rendered HTML blocks.

`blueprint_node` elaboration only knows the requested label/options, so it emits
a `BlockExt.wrap` placeholder. At `slidesMainWithBlueprintPreviews` time we also
have the Blueprint manifest/cache and can render that placeholder to static
Blueprint HTML. `BlockExt.ofHtml` hands the result back to the normal Slides
renderer.
-/
@[reducible] private def blueprintSlidesTraverse
    (renderContext : Informal.Graft.RenderContext) :
    Verso.Doc.Traverse VersoSlides.Slides VersoSlides.TraverseM :=
  { defaultSlidesTraverse with
    genreBlock := fun container contents => do
      match container with
      | .wrap attrs =>
          match Informal.Graft.BlueprintNode.fromAttrs? attrs with
          | some node =>
              let html ← renderBlueprintSlideNode renderContext node
              pure <| some <| .other (VersoSlides.BlockExt.ofHtml html) #[]
          | none =>
              defaultSlidesTraverse.genreBlock container contents
      | _ =>
          defaultSlidesTraverse.genreBlock container contents
  }

private def withBlueprintSlideTexPrelude
    (config : VersoSlides.Config)
    (manifest? : Option Informal.PreviewManifest.File) : VersoSlides.Config :=
  match manifest?.map (·.texPrelude) with
  | some prelude =>
    if prelude.trimAscii.isEmpty then
      config
    else
      let script : Verso.Output.Html :=
        .element "script" #[] (.raw (Informal.Macros.texPreludeTableJs prelude))
      { config with
        extraHead := VersoBlueprint.Html.pushIfRenderedMissing config.extraHead script }
  | none => config

/--
Render Blueprint slide-node carriers to `VersoSlides.BlockExt.ofHtml` during
the normal Verso Slides traversal.

Backport note: the supported 4.30 branch keeps its older
`GenreHtml.block` override because `verso-slides` 4.30 does not provide
`BlockExt.ofHtml`. The current implementation uses `BlockExt.ofHtml` while
still mirroring the small `slidesMain` output loop so `quiet := true` remains
supported and the rendered-fragment cache can seed the generated hover table.
-/
private def slidesMainWithBlueprintRenderer
    (config : VersoSlides.Config)
    (manifest? : Option Informal.PreviewManifest.File)
    (htmlCache? : Option Informal.PreviewManifest.HtmlCache.File)
    (dataDir? : Option System.FilePath)
    (doc : Verso.Doc.Part VersoSlides.Slides) : IO UInt32 := do
  let config := withBlueprintSlideTexPrelude config manifest?
  let assetPlan ← collectSlideAssets config
  let hasError ← IO.mkRef false
  let logError (msg : String) : IO Unit := do
    hasError.set true
    IO.eprintln msg
  let logger : Verso.Logger IO := {
    log severity text loc := do
      match severity with
      | .error => hasError.set true
      | .warning => pure ()
      IO.eprintln (Verso.LogMessage.format { severity, text, loc })
    errors := pure #[]
    warnings := pure #[]
  }
  let renderContext ← match manifest?, dataDir? with
    | some manifest, some dataDir =>
      Graft.RenderContext.ofSite dataDir manifest (htmlCache?.getD {}) logError
    | _, _ => pure (Graft.RenderContext.ofPreviewData? manifest? htmlCache? (logError := logError))
  let traverseDoc : VersoSlides.TraverseM (Verso.Doc.Part VersoSlides.Slides) :=
    let _ : Verso.Doc.Traverse VersoSlides.Slides VersoSlides.TraverseM :=
      blueprintSlidesTraverse renderContext
    VersoSlides.Slides.traverse doc
  let (doc, traverseState) ← traverseDoc () {}
  let ctx : Verso.Doc.Html.HtmlT.Context VersoSlides.Slides := {
    options := {}
    traverseContext := ()
    traverseState := traverseState
    definitionIds := {}
    linkTargets := {}
    codeOptions := {}
  }
  let initialHoverState ← match renderContext.hovers? with
    | some hovers => hovers.get
    | none => pure (htmlCache?.map (·.hoverState) |>.getD {})
  let render : Verso.Doc.Html.HtmlT VersoSlides.Slides (Verso.BuildLogT IO) Verso.Output.Html :=
    VersoSlides.renderDocument config doc
  let (slidesHtml, hoverState) ←
    ((render.run ctx) initialHoverState).run logger
  let title := VersoSlides.inlinesToPlainText doc.title
  let fullHtml := VersoSlides.renderFullHtml config title slidesHtml traverseState.cssBlocks
  let dir := config.outputDir
  if !(← dir.pathExists) then
    IO.FS.createDirAll dir
  let indexPath := dir / "index.html"
  IO.FS.writeFile indexPath ("<!doctype html>\n" ++ fullHtml.render)
  IO.FS.writeFile (dir / "-verso-docs.json") (toString hoverState.dedup.docJson)
  VersoSlides.writeVendoredAssets dir config.theme
  writeSlideAssets dir assetPlan
  writeSlideImages dir traverseState.imageFiles
  if ← hasError.get then
    IO.eprintln "Errors were encountered!"
    pure 1
  else
    pure 0

/--
Generate a slide deck with Blueprint preview-node assets enabled.

When `previewManifest?` and `previewHtmlCache?` are provided, the manifest and
rendered-fragment cache are read during slide generation so `{blueprint_node}`
blocks render as static Blueprint shells. Both files are also copied to the
deck's `-verso-data/` directory after the deck is written, alongside the ESM
runtime modules used to hydrate the deck in the browser.
-/
public def slidesMainWithBlueprintPreviews
    (config : VersoSlides.Config := {})
    (previewManifest? : Option System.FilePath := none)
    (doc : Verso.Doc.Part VersoSlides.Slides)
    (previewHtmlCache? : Option System.FilePath := none)
    (quiet : Bool := false) : IO UInt32 := do
  let config := withBlueprintSlidesAssets config
  let htmlCachePath? := previewHtmlCache? <|> previewManifest?.map (fun path =>
    path.parent.getD "." / Informal.PreviewManifest.htmlCacheFilename)
  let manifest? ← previewManifest?.mapM Informal.Graft.readBlueprintManifest
  let htmlCache? ← htmlCachePath?.mapM Informal.Graft.readBlueprintHtmlCache
  let dataDir? := previewManifest?.map fun path => path.parent.getD "."
  if let some metadata ← VersoBlueprint.OutputTransaction.symlinkMetadataIfExists config.outputDir then
    unless metadata.type == .dir do
      throw <| IO.userError s!"Expected a plain slide output directory at {config.outputDir}"
  let destination ← VersoBlueprint.OutputTransaction.resolveCanonicalOutputPath config.outputDir
  let rc ← VersoBlueprint.OutputTransaction.run destination (deck := true) fun stage => pure do
    let rc ← slidesMainWithBlueprintRenderer { config with outputDir := stage }
      manifest? htmlCache? dataDir? doc
    if rc == 0 then
      Informal.Site.BrowserAssets.writeBlueprintRuntimeModules (stage / "-verso-data")
      writeBlueprintSlidesRuntimeModules stage
      copyBlueprintSiteData stage previewManifest? htmlCachePath?
    return rc
  if rc == 0 && !quiet then
    IO.println s!"Slides written to {config.outputDir / "index.html"}"
  pure rc

end Informal.Slides
