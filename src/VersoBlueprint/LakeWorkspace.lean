/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lake.Load.Workspace
import VersoBlueprint.Rosetta.PackageTarget

namespace VersoBlueprint.LakeWorkspace

open System
open Informal.RosettaReplay

/--
Resolve Lake relative to the Lean installation selected for the project.

Unlike the `lake` executable, tools built inside a project cannot discover a
co-located Lean installation from `IO.appPath`. In an Elan toolchain,
`LAKE_HOME` can also name Lean's sysroot, whose Lake layout is represented by
`LakeInstall.ofLean` rather than the standalone Lake build layout.
-/
def findLakeInstallForLean
    (leanInstall : Lake.LeanInstall) : BaseIO (Option Lake.LakeInstall) := do
  if let some home ← IO.getEnv "LAKE_HOME" then
    let home := FilePath.mk home
    if home == leanInstall.sysroot then
      return some <| Lake.LakeInstall.ofLean leanInstall
    else
      return some { home }
  let colocatedLake := leanInstall.binDir / Lake.lakeExe
  if ← colocatedLake.pathExists then
    return some <| Lake.LakeInstall.ofLean leanInstall
  Lake.findLakeInstall?

def isDirectoryPath (path : FilePath) : IO Bool := do
  try
    return (← path.metadata).type == .dir
  catch _ =>
    return false

private def canonicalizePath (path : FilePath) : IO FilePath := do
  try IO.FS.realPath path catch _ => pure path.normalize

/-- Load the Lake workspace rooted at `workspaceRoot?` (defaulting to
`IO.currentDir`) without triggering toolchain updates. -/
def loadWorkspace (workspaceRoot? : Option FilePath := none) :
    IO (Except String Lake.Workspace) := do
  let workspaceRoot ← match workspaceRoot? with
    | some dir => pure dir
    | none => IO.currentDir
  unless ← workspaceRoot.pathExists do
    return .error s!"cannot load Lake workspace '{workspaceRoot}': directory does not exist"
  let root ← canonicalizePath workspaceRoot
  let elanInstall? ← Lake.findElanInstall?
  let some leanInstall ← Lake.findLeanInstall?
    | return .error "could not detect a Lean installation"
  let some lakeInstall ← findLakeInstallForLean leanInstall
    | return .error "could not detect the configuration of the Lake installation"
  match ← (Lake.Env.compute lakeInstall leanInstall elanInstall?).toBaseIO with
  | .error err => return .error s!"could not compute Lake environment for '{root}': {err}"
  | .ok lakeEnv =>
      let config : Lake.LoadConfig := {
        lakeEnv
        wsDir := root
        updateToolchain := false
      }
      match ← (Lake.loadWorkspace config).toBaseIO with
      | some workspace => return .ok workspace
      | none => return .error s!"could not load Lake workspace at '{root}'"

/-- Collect unique existing absolute source directories for all Lake library and
executable targets in `workspace` (falling back to `pkg.srcDir` only when a
package declares neither libraries nor executables). -/
def sourceDirsOfWorkspace (workspace : Lake.Workspace) : IO (Array FilePath) := do
  let mut dirs : Array FilePath := #[]
  let pushDir (dirs : Array FilePath) (dir : FilePath) : IO (Array FilePath) := do
    if ← isDirectoryPath dir then
      let resolved ← canonicalizePath dir
      if dirs.contains resolved then pure dirs else pure (dirs.push resolved)
    else
      pure dirs
  for pkg in workspace.packages do
    if pkg.leanLibs.isEmpty && pkg.leanExes.isEmpty then
      dirs ← pushDir dirs pkg.srcDir
    else
      for lib in pkg.leanLibs do
        dirs ← pushDir dirs lib.srcDir
      for exe in pkg.leanExes do
        dirs ← pushDir dirs exe.toLeanLib.srcDir
  return dirs

/-- Collect unique existing target-owned source directories keyed by compiler
package ID for all Lake packages in `workspace`, encoding Lake's exact
`isBuildableModule` semantics for `lean_lib` targets (`roots` gated by `globs`)
and root ownership for `lean_exe` targets. When `activeExeFile?` is given (e.g.
the generator file executed by `vbp build`), only the matching `lean_exe` target
is included alongside libraries so unrelated executables cannot collide. -/
def packageTargetsOfWorkspace (workspace : Lake.Workspace)
    (activeExeFile? : Option FilePath := none) : IO (Array PackageSourceTarget) := do
  let activeExePath? ← match activeExeFile? with
    | some path =>
      let abs ← if path.isAbsolute then pure path else pure ((← IO.currentDir) / path)
      pure (some (← canonicalizePath abs))
    | none => pure none
  let mut out : Array PackageSourceTarget := #[]
  let pushTarget (out : Array PackageSourceTarget) (srcDir : FilePath)
      (target : PackageSourceTarget) : IO (Array PackageSourceTarget) := do
    if ← isDirectoryPath srcDir then
      let resolved ← canonicalizePath srcDir
      let entry := { target with dir := resolved.toString }
      if out.contains entry then pure out else pure (out.push entry)
    else
      pure out
  for pkg in workspace.packages do
    if let some pkgId := pkg.id? then
      if pkg.leanLibs.isEmpty && pkg.leanExes.isEmpty then
        out ← pushTarget out pkg.srcDir { packageId := pkgId, dir := "", unrestricted := true }
      else
        for lib in pkg.leanLibs do
          let mut modulePrefixes := lib.config.roots.filter fun root =>
            lib.config.globs.any fun glob => glob.matches root
          let mut submodulePrefixes : Array Lean.Name := #[]
          let mut exactModules : Array Lean.Name := #[]
          for glob in lib.config.globs do
            match glob with
            | .one n =>
              unless exactModules.contains n do exactModules := exactModules.push n
            | .submodules n =>
              unless submodulePrefixes.contains n do submodulePrefixes := submodulePrefixes.push n
            | .andSubmodules n =>
              unless modulePrefixes.contains n do modulePrefixes := modulePrefixes.push n
          out ← pushTarget out lib.srcDir {
            packageId := pkgId
            dir := ""
            modulePrefixes
            submodulePrefixes
            exactModules
          }
        for exe in pkg.leanExes do
          let (includeExe, isActiveTarget) ← match activeExePath? with
            | none => pure (true, false)
            | some activePath =>
              let hit := (← canonicalizePath exe.root.leanFile) == activePath
              pure (hit, hit)
          if includeExe then
            out ← pushTarget out exe.toLeanLib.srcDir {
              packageId := pkgId
              dir := ""
              exactModules := #[exe.config.root]
              isActiveTarget
            }
  return out

/-- Load the Lake workspace at `workspaceRoot?` (defaulting to `IO.currentDir`)
and return all unique existing absolute source directories and target-scoped
package ownership entries. -/
def workspaceSourceTargets (workspaceRoot? : Option FilePath := none) :
    IO (Except String (Array FilePath × Array PackageSourceTarget)) := do
  match ← loadWorkspace workspaceRoot? with
  | .ok workspace =>
      return .ok (← sourceDirsOfWorkspace workspace, ← packageTargetsOfWorkspace workspace)
  | .error err => return .error err

end VersoBlueprint.LakeWorkspace
