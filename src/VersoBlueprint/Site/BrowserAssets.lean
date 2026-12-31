/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
import VersoBlueprint.Commands.GraphvizBundle
public import VersoBlueprintVir.ExternalMarkup
public import VersoBlueprintVir.Resources

public section

/-!
Site-only leaf owning embedded browser `.mjs` runtime modules, the bundled
offline Graphviz assets (`Commands.GraphvizBundle`), and the compiled VIR page
resource pack written into `-verso-data/`.

Keeping all `include_str` browser asset embeds out of `PreviewManifest.lean`
prevents browser asset edits from forcing re-elaboration of authoring, widget,
CLI, or site manifest-assembly modules.
-/

namespace Informal.Site.BrowserAssets

open _root_.Lean

def pageRuntimeModuleFilename : String := "blueprint-page-runtime.mjs"

def graphCoreModuleFilename : String := "blueprint-graph-core.mjs"

def previewCoreModuleFilename : String := "blueprint-preview-core.mjs"

def previewRuntimeModuleDirname : String := "Commands"

-- Keep this leaf rebuilt when the bundled browser modules change.
private def graphCoreModuleMjs : String := include_str "../blueprint-graph-core.mjs"

private def previewCoreModuleMjs : String := include_str "../blueprint-preview-core.mjs"

private def pageRuntimeModuleMjs : String := include_str "../blueprint-page-runtime.mjs"

private def pageUiVirModuleMjs : String := include_str "../Commands/page-ui-vir.mjs"

private def graphRuntimeCoreModuleMjs : String := include_str "../Commands/graph-runtime-core.mjs"

private def graphRuntimeModuleMjs : String := include_str "../Commands/graph.mjs"

private def previewRuntimeBaseModuleFilename : String := "preview-runtime-base.mjs"

private def previewRuntimeDataModuleFilename : String := "preview-runtime-data.mjs"

private def previewRuntimeHydrationModuleFilename : String := "preview-runtime-hydration.mjs"

private def previewRuntimeApiModuleFilename : String := "preview-runtime-api.mjs"

private def previewRuntimeBaseModuleMjs : String := include_str "../Commands/preview-runtime-base.mjs"

private def previewRuntimeDataModuleMjs : String := include_str "../Commands/preview-runtime-data.mjs"

private def previewRuntimeHydrationModuleMjs : String := include_str "../Commands/preview-runtime-hydration.mjs"

private def previewRuntimeApiModuleMjs : String := include_str "../Commands/preview-runtime-api.mjs"

private def virClientModuleMjs : String := include_str "../Commands/blueprint-vir-client.mjs"

private def reactHostModuleMjs : String := include_str "../Commands/blueprint-react-host.mjs"

private def previewRuntimeModules : Array (String × String) := #[
  (previewRuntimeBaseModuleFilename, previewRuntimeBaseModuleMjs),
  (previewRuntimeDataModuleFilename, previewRuntimeDataModuleMjs),
  (previewRuntimeHydrationModuleFilename, previewRuntimeHydrationModuleMjs),
  (previewRuntimeApiModuleFilename, previewRuntimeApiModuleMjs),
  ("page-ui-vir.mjs", pageUiVirModuleMjs),
  ("blueprint-vir-client.mjs", virClientModuleMjs),
  ("blueprint-react-host.mjs", reactHostModuleMjs)
]

private def pageRuntimeModules : Array (String × String) := #[
  (pageRuntimeModuleFilename, pageRuntimeModuleMjs),
  ("Commands/graph-runtime-core.mjs", graphRuntimeCoreModuleMjs),
  ("Commands/graph.mjs", graphRuntimeModuleMjs),
  ("Commands/blueprint-graphviz-bundle.mjs", Informal.Commands.graphvizBundleMjs),
  ("Commands/blueprint-graphviz-bundle.LICENSES.txt", Informal.Commands.graphvizBundleLicensesTxt)
]

private def writeDataFile (dataDir : System.FilePath) (relativePath contents : String) : IO Unit := do
  let path := dataDir / relativePath
  IO.FS.createDirAll (path.parent.getD ".")
  IO.FS.writeFile path contents

private def writePageRuntimeModules (dataDir : System.FilePath) : IO Unit := do
  for module in pageRuntimeModules do
    writeDataFile dataDir module.fst module.snd

private def writePreviewRuntimeModules (dataDir : System.FilePath) : IO Unit := do
  let runtimeDir := dataDir / previewRuntimeModuleDirname
  IO.FS.createDirAll runtimeDir
  for module in previewRuntimeModules do
    IO.FS.writeFile (runtimeDir / module.fst) module.snd

/-- Write the private browser runtime under `-verso-data/`. -/
public def writeBlueprintRuntimeModules (dataDir : System.FilePath) : IO Unit := do
  IO.FS.createDirAll dataDir
  IO.FS.writeFile (dataDir / graphCoreModuleFilename) graphCoreModuleMjs
  IO.FS.writeFile (dataDir / previewCoreModuleFilename) previewCoreModuleMjs
  writePageRuntimeModules dataDir
  writePreviewRuntimeModules dataDir
  let site ← IO.ofExcept <|
    (VersoBlueprintVir.resources.forSite "vir").mapError reprStr
  unless site.programPacks.size == 1 do
    throw <| IO.userError "Blueprint clients require exactly one VIR program"
  for file in site.files do
    let path := dataDir / file.path
    IO.FS.createDirAll (path.parent.getD dataDir)
    IO.FS.writeBinFile path file.bytes
  let config := Json.mkObj [
    ("runtimeModule", toJson ("../" ++ site.runtimeModule)),
    ("runtimeManifest", toJson ("../" ++ site.runtimeManifest)),
    ("programPack", toJson ("../" ++ site.programPacks[0]!)),
    ("entries", Json.mkObj [
      ("externalMarkup", toJson (`VersoBlueprint.ExternalMarkup.selectMarkup).toString),
      -- Browser-only bindings must not enter the native generator's imports.
      ("manifestResolveLabel", toJson "VersoBlueprint.Manifest.resolveLabel")])]
  writeDataFile dataDir "Commands/blueprint-vir.mjs" ("export default " ++ config.compress ++ ";\n")

end Informal.Site.BrowserAssets
