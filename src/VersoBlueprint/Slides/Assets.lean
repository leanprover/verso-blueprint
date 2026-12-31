/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Std.Data.HashMap
public import VersoSlides
public import VersoManual
public import VersoBlueprint.Commands.Assets
public import VersoBlueprint.Commands.Graph.Render
public import VersoBlueprint.Graft.Assets
public import VersoBlueprint.Html
public import VersoBlueprint.Informal.Block.Assets
public import VersoBlueprint.PreviewManifest
public import VersoBlueprint.Site.EmbeddedAssets

public section

namespace Informal.Slides

def blueprintSlidesCssFilename : String := "blueprint-slides.css"
def blueprintSlideRuntimeModuleFilename : String := "blueprint-slide-runtime.mjs"
def blueprintSlidesModulePath : String := "Slides/blueprint-slides.mjs"
def blueprintSlideRuntimeModulePath : String := "-verso-data/" ++ blueprintSlideRuntimeModuleFilename

private def slideNodeCss : String := Informal.Site.EmbeddedAssets.slideNodeCss
private def slideRuntimeModuleMjs : String := Informal.Site.EmbeddedAssets.slideRuntimeModuleMjs
private def slideNodeHydrationModuleMjs : String := Informal.Site.EmbeddedAssets.slideNodeHydrationModuleMjs

def blueprintSlidesAssetBundle : Informal.Commands.BlueprintAssetBundle :=
  { css :=
      (Informal.Commands.previewPanelCssAssetBundle
        [ Informal.Block.Assets.css,
          Informal.Graft.css,
          Verso.Genre.Manual.docstringStyle,
          Informal.Commands.graphCss,
          slideNodeCss]).css }

def blueprintSlidesCss : String :=
  String.intercalate "\n\n" blueprintSlidesAssetBundle.css

def blueprintSlidesCssFile : VersoSlides.CssFile where
  filename := blueprintSlidesCssFilename
  contents := ⟨blueprintSlidesCss⟩

private def blueprintSlideRuntimeHead : Verso.Output.Html :=
  html%{<script type="module" src={blueprintSlideRuntimeModulePath}></script>}

private def ensureParentDir (path : System.FilePath) : IO Unit := do
  let dir := path.parent.getD "."
  if !(← dir.pathExists) then
    IO.FS.createDirAll dir

private def writeTextFileWithDirs (path : System.FilePath) (content : String) : IO Unit := do
  ensureParentDir path
  IO.FS.writeFile path content

private def writeBinFileWithDirs (path : System.FilePath) (content : ByteArray) : IO Unit := do
  ensureParentDir path
  IO.FS.writeBinFile path content

inductive SlideAssetPayload where
  | text (body : String)
  | binary (bytes : ByteArray)

private def SlideAssetPayload.equal : SlideAssetPayload → SlideAssetPayload → Bool
  | .text a, .text b => a == b
  | .binary a, .binary b => a == b
  | _, _ => false

private def SlideAssetPayload.kind : SlideAssetPayload → String
  | .text _ => "text"
  | .binary _ => "binary"

structure SlideAssetPlan where
  assets : Std.HashMap String (String × SlideAssetPayload) := {}

private def recordSlideAsset
    (seen : Std.HashMap String (String × SlideAssetPayload))
    (filename source : String) (payload : SlideAssetPayload) :
    IO (Std.HashMap String (String × SlideAssetPayload)) := do
  match seen.get? filename with
  | none => pure <| seen.insert filename (source, payload)
  | some (prevSource, prev) =>
    if prev.equal payload then
      pure seen
    else
      throw <| IO.userError
        s!"Filename collision in config: \"{filename}\" is claimed by {prevSource} ({prev.kind}) and {source} ({payload.kind}) with different contents."

def collectSlideAssets (config : VersoSlides.Config) : IO SlideAssetPlan := do
  let mut seen : Std.HashMap String (String × SlideAssetPayload) := {}
  if let .custom theme := config.theme then
    seen ← recordSlideAsset seen theme.stylesheet.filename
      "theme stylesheet" (.text theme.stylesheet.contents.css)
    for asset in theme.assets do
      seen ← recordSlideAsset seen asset.filename
        "theme asset" (.binary asset.contents)
  seen ← recordSlideAsset seen config.highlightTheme.filename
    "highlight.js theme" (.text config.highlightTheme.contents.css)
  for css in config.extraCss do
    seen ← recordSlideAsset seen css.filename
      "extraCss" (.text css.contents.css)
  pure { assets := seen }

def writeSlideAssets (outputDir : System.FilePath) (plan : SlideAssetPlan) : IO Unit := do
  for (filename, _source, payload) in plan.assets.toList do
    match payload with
    | .text body => writeTextFileWithDirs (outputDir / filename) body
    | .binary bytes => writeBinFileWithDirs (outputDir / filename) bytes

def writeSlideImages
    (outputDir : System.FilePath)
    (imageFiles : Std.HashMap String String) : IO Unit := do
  unless imageFiles.isEmpty do
    let imagesDir := outputDir / "images"
    IO.FS.createDirAll imagesDir
    for (resolved, outputName) in imageFiles.toList do
      let contents ← IO.FS.readBinFile resolved
      writeBinFileWithDirs (imagesDir / outputName) contents

/-- Add the Blueprint slide CSS assets to a Verso Slides config. -/
public def withBlueprintSlidesAssets (config : VersoSlides.Config := {}) : VersoSlides.Config :=
  { config with
    extraCss := pushUnique config.extraCss blueprintSlidesCssFile
    extraHead := VersoBlueprint.Html.pushIfRenderedMissing config.extraHead
      blueprintSlideRuntimeHead }

/-- Write the slide-specific ESM runtime files under the deck's `-verso-data/`. -/
public def writeBlueprintSlidesRuntimeModules (outputDir : System.FilePath) : IO Unit := do
  let dataDir := outputDir / "-verso-data"
  writeTextFileWithDirs (dataDir / blueprintSlideRuntimeModuleFilename) slideRuntimeModuleMjs
  writeTextFileWithDirs (dataDir / blueprintSlidesModulePath) slideNodeHydrationModuleMjs

private def blueprintSlidesDataPath (outputDir relative : System.FilePath) : System.FilePath :=
  outputDir / "-verso-data" / relative

/-- Output path where slide decks expect the semantic Blueprint manifest. -/
public def blueprintSlidesManifestPath (outputDir : System.FilePath) : System.FilePath :=
  blueprintSlidesDataPath outputDir Informal.PreviewManifest.manifestFilename

/-- Output path where slide decks expect the rendered-fragment cache. -/
public def blueprintSlidesHtmlCachePath (outputDir : System.FilePath) : System.FilePath :=
  blueprintSlidesDataPath outputDir Informal.PreviewManifest.htmlCacheFilename

/-- Copy a generated site's data into a slide deck's `-verso-data/`: the manifest with the
chunk stores beside it, and the rendered-fragment cache, so the deck's previews load the
same records as the site. -/
public def copyBlueprintSiteData (outputDir : System.FilePath)
    (manifest? htmlCache? : Option System.FilePath) : IO Unit := do
  let copy (source relative : System.FilePath) : IO Unit := do
    writeTextFileWithDirs (blueprintSlidesDataPath outputDir relative) (← IO.FS.readFile source)
  if let some manifest := manifest? then
    copy manifest Informal.PreviewManifest.manifestFilename
    let dataDir := manifest.parent.getD "."
    for store in VersoBlueprint.chunkStores do
      let source := dataDir / store.directory
      let unsupported (what : String) : IO Unit :=
        throw <| IO.userError s!"Blueprint slides: chunk store {source} {what}; the deck keeps its previous chunks"
      -- A site without chunks of this kind has no store. Anything else that cannot be
      -- read as a plain directory of chunks stops publication of the new deck.
      match ← source.symlinkMetadata.toBaseIO with
      | .error (.noFileOrDirectory ..) => pure ()
      | .error error => unsupported s!"cannot be read: {error}"
      | .ok metadata =>
        unless metadata.type == .dir do unsupported "is not a plain directory"
        for file in ← source.readDir do
          unless store.isChunkName file.fileName do continue
          unless (← file.path.symlinkMetadata).type == .file do
            unsupported s!"holds {file.fileName}, which is not a plain file"
          copy file.path (store.directory / file.fileName)
  if let some htmlCache := htmlCache? then
    copy htmlCache Informal.PreviewManifest.htmlCacheFilename

end Informal.Slides
