/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lake
public import Lake.Build.Module
public import Lake.CLI.Actions
public import VersoBlueprint.LakeWorkspace

public section

open Lean System

namespace VersoBlueprint.LakeCapture

/-- Prepared commands for a `vbp build` run: one `.private`-level capture command
writing `RenderModel` JSON to `VBP_CAPTURE_OUTPUT_FILE`, followed by the project
generator command (either a declared native `lean_exe` or `lean --run`). -/
structure PreparedBuild where
  captureSpawnArgs? : Option IO.Process.SpawnArgs
  generatorSpawnArgs : IO.Process.SpawnArgs
  tempFiles : Array FilePath := #[]

def cleanupTempFiles (paths : Array FilePath) : IO Unit := do
  for path in paths do
    try
      if ← path.pathExists then
        IO.FS.removeFile path
    catch _ =>
      pure ()

/-- Deduplicated direct module imports for the `.private`-level capture stub,
keeping the generator's own imports first and ensuring `VersoBlueprint.RenderModel`
is present (excluding implicit `Init`). -/
def captureModuleNames (header : Lean.ModuleHeader) : Array Name := Id.run do
  let mut mods : Array Name := #[]
  for imp in header.imports do
    if imp.module != `Init && !mods.contains imp.module then
      mods := mods.push imp.module
  if !mods.contains `VersoBlueprint.RenderModel then
    mods := mods.push `VersoBlueprint.RenderModel
  return mods

/-- Add a `{ imp with isMeta := true }` twin for each direct import so `lean --run`
loads `.ir` for a loose `module` generator without requiring user `meta import` lines. -/
def withMetaTwins (imports : Array Import) : Array Import := Id.run do
  let mut out : Array Import := #[]
  for imp in imports do
    unless out.contains imp do
      out := out.push imp
    let metaImp := { imp with isMeta := true }
    unless out.contains metaImp do
      out := out.push metaImp
  return out

private def captureStubSource (modules : Array Name) : String :=
  let importLines := modules.toList.map fun mod => s!"import {mod}"
  String.intercalate "\n" (importLines ++ ["", "run_cmd Informal.writeRenderModelFromEnv", ""])

private def captureHeader (modules : Array Name) : Lean.ModuleHeader where
  isModule := false
  imports :=
    #[{ module := `Init, isExported := true }, { module := `Init, isExported := true, isMeta := true }] ++
      modules.map fun m => { module := m, isExported := true }

private def writeTempFile (contents : String) : IO FilePath := do
  let (h, path) ← IO.FS.createTempFile
  h.putStr contents
  h.flush
  return path

/-- Resolve effective `LeanOptions` for capture: start from the root package's
`leanOptions` and merge any library-specific options from directly imported
root-package Blueprint libraries so `weak.verso.blueprint.*` set on a `lean_lib`
is honored alongside package-level options. -/
private def effectiveCaptureOptions (header : Lean.ModuleHeader) : Lake.FetchM Lean.LeanOptions := do
  let root ← Lake.getRootPackage
  let mut opts ← Lake.getLeanOptions
  let mut seenLibs : Array Name := #[]
  for imp in header.imports do
    if let some mod ← Lake.findModule? imp.module then
      if mod.pkg.keyName == root.keyName && !seenLibs.contains mod.lib.name then
        seenLibs := seenLibs.push mod.lib.name
        opts := opts ++ mod.lib.leanOptions
  return opts

private def findMatchingLeanExe? (workspace : Lake.Workspace) (absGenPath : FilePath) :
    IO (Option Lake.LeanExe) := do
  for exe in workspace.root.leanExes do
    try
      let exePath ← Informal.RosettaReplay.canonicalizePath exe.root.leanFile
      if exePath == absGenPath then
        return some exe
    catch _ =>
      pure ()
  return none

/-- Build both the `.private`-level capture setup and the generator invocation in
one Lake build session so workspace loading and artifact computation run once. -/
def prepareBuildCommands (workspace : Lake.Workspace) (generatorFile : FilePath)
    (generatorArgs : Array String) : IO PreparedBuild := do
  let absGenPath ← Informal.RosettaReplay.canonicalizePath generatorFile
  let genSource ← IO.FS.readFile absGenPath
  let header ← Lean.parseImports' genSource generatorFile.toString
  let hasBlueprintCapture := (workspace.findModule? `VersoBlueprint.RenderModel).isSome
  let tempRef ← IO.mkRef (#[] : Array FilePath)
  try
    let matchingExe? ← findMatchingLeanExe? workspace absGenPath
    let (captureSpawnArgs?, generatorSpawnArgs) ← workspace.runBuild do
      let captureCmdJob : Lake.Job (Option IO.Process.SpawnArgs) ←
        if hasBlueprintCapture then
          let modules := captureModuleNames header
          let captureStubPath ← writeTempFile (captureStubSource modules)
          tempRef.modify (·.push captureStubPath)
          let captureOpts ← effectiveCaptureOptions header
          let captureSetupJob ←
            Lake.setupServerModule captureStubPath.toString captureStubPath (some (captureHeader modules))
          captureSetupJob.mapM (sync := true) fun setup => do
            let setup := { setup with options := captureOpts }
            let setupFile ← writeTempFile (toJson setup).compress
            tempRef.modify (·.push setupFile)
            let leanArgs ← Lake.getLeanArgs
            let args := leanArgs ++ #[captureStubPath.toString, "--setup", setupFile.toString]
            return some {
              cmd := (← Lake.getLean).toString
              args
              env := ← Lake.getAugmentedEnv
            }
        else
          pure (.pure none)
      let generatorCmdJob : Lake.Job IO.Process.SpawnArgs ←
        match matchingExe? with
        | some exe =>
            let exeJob ← exe.fetch
            exeJob.mapM (sync := true) fun exePath => do
              return {
                cmd := exePath.toString
                args := generatorArgs
                env := ← Lake.getAugmentedEnv
              }
        | none =>
            if header.isModule then
              let genSetupJob ← Lake.setupServerModule generatorFile.toString absGenPath (some header)
              genSetupJob.mapM (sync := true) fun setup => do
                let setup := {
                  setup with
                    imports? := some (withMetaTwins header.imports)
                    options := ← Lake.getLeanOptions
                }
                let setupFile ← writeTempFile (toJson setup).compress
                tempRef.modify (·.push setupFile)
                let leanArgs ← Lake.getLeanArgs
                let args := leanArgs ++
                  #[absGenPath.toString, "--setup", setupFile.toString,
                    "--run", generatorFile.toString] ++ generatorArgs
                return {
                  cmd := (← Lake.getLean).toString
                  args
                  env := ← Lake.getAugmentedEnv
                }
            else
              Lake.prepareLeanCommand generatorFile
                (#["--run", generatorFile.toString] ++ generatorArgs)
      captureCmdJob.bindM (sync := true) fun capCmd? =>
        generatorCmdJob.mapM (sync := true) fun genCmd =>
          pure (capCmd?, genCmd)
    return {
      captureSpawnArgs?
      generatorSpawnArgs
      tempFiles := ← tempRef.get
    }
  catch err =>
    cleanupTempFiles (← tempRef.get)
    throw err

end VersoBlueprint.LakeCapture
