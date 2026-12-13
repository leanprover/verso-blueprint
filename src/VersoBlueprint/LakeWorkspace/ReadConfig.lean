/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

import all Lake.Load.Lean.Elab
import Lake.Load.Lean.Eval
import Lake.Load.Toml
import Lake
import Lean

/-!
Run in a separate Lean process with Lake loaded at startup. Inspect existing
build layouts without updating a workspace, importing into the editor's
environment or changing its search path. The parent batches cold lookups.
-/
open Lean System

private def packageDirs (root : FilePath) : IO (NameMap FilePath) := do
  let some manifest ← Lake.Manifest.load? (root / Lake.defaultManifestFile) | return {}
  let packages := root / manifest.packagesDir?.getD Lake.defaultPackagesDir
  let mut dirs := {}
  for entry in manifest.packages do
    let checkout := packages / entry.dirName
    let dir := match entry.src with
      | .path path copy => if copy then checkout else root / path
      | .git _ _ _ subDir? => subDir?.map (checkout / ·) |>.getD checkout
    dirs := NameMap.insert dirs entry.name dir
  return dirs

private def libraryDir (root : FilePath) (cfg : Lake.LakefileConfig) : FilePath × FilePath :=
  let pkg := cfg.pkgDecl.config
  (root, root / pkg.buildDir.normalize / pkg.leanLibDir.normalize)

/-- Read exactly the artifact built with Lake's package options, even if its
source has since changed. Loading a workspace here can regenerate that file. -/
private def compiledConfig? (file : FilePath) : IO (Option Lake.LakefileConfig) := do
  let env ← Lake.importConfigFileCore file {}
  (Lake.LakefileConfig.loadFromEnv env {}).toBaseIO

private def layout (lakeEnv : Lake.Env) (root : FilePath) : IO (Array (FilePath × FilePath)) := do
  let mut dirs := #[]
  let mut hasDefault := false
  let configDir := root / Lake.defaultLakeDir / "config"
  if ← configDir.isDir then
    let packages ← try packageDirs root catch _ => pure {}
    for entry in ← configDir.readDir do
      unless ← entry.path.isDir do continue
      for file in ← entry.path.readDir do
        unless file.path.extension == some "olean" do continue
        try
          let some cfg ← compiledConfig? file.path | continue
          let isRoot := entry.fileName == "0"
          let some pkg := if isRoot then some root else packages.find? cfg.pkgDecl.baseName
            | continue
          let some stem := file.path.fileStem | continue
          unless ← (pkg / s!"{stem}.lean").pathExists do continue
          if isRoot && stem == "lakefile" then hasDefault := true
          dirs := dirs.push (libraryDir pkg cfg)
        catch _ => continue
  if hasDefault then return dirs
  let lean := root / Lake.defaultLeanConfigFile
  let toml := root / Lake.defaultTomlConfigFile
  let cfg? ←
    if ← lean.pathExists then
      (do
        let env ← Lake.elabConfigFile 0 .anonymous root {} {} lean
        Lake.LakefileConfig.loadFromEnv env {}).toBaseIO
    else if ← toml.pathExists then
      (Lake.loadTomlConfig { lakeEnv, wsDir := root, pkgDir := root, configFile := toml }).toBaseIO
    else pure none
  return match cfg? with
    | some cfg => dirs.push (libraryDir root cfg)
    | none => dirs

public def main (args : List String) : IO Unit := do
  let output :: roots := args | throw <| IO.userError "expected output file"
  let some lean ← Lake.findLeanInstall? | throw <| IO.userError "Lean installation unavailable"
  let lakeEnv ← IO.ofExcept (← (Lake.Env.compute (.ofLean lean) lean (← Lake.findElanInstall?)).toBaseIO)
  let results ← roots.mapM fun root => do
    try layout lakeEnv (FilePath.mk root) catch _ => pure #[]
  IO.FS.writeFile output (toJson results).compress
