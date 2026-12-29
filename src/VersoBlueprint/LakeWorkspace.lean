/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lake.Load.Workspace
public import VersoBlueprint.Rosetta.PackageTarget
public import VersoBlueprint.LakeLayout

public section

namespace VersoBlueprint.LakeWorkspace

open System
open Informal.RosettaReplay

/-- Resolve Lake relative to the Lean installation selected for the project.
Keep `LAKE_HOME` and co-located install precedence in sync with the Lake-free
fallback in `VersoBlueprint/LakeLayout.lean` (`findLeanSysroot?` and
`findLakeSharedLibForSysroot?`), which avoids linking `libLake_shared` into
`VersoBlueprintAuthoring`. -/
def findLakeInstallForLean
    (leanInstall : Lake.LeanInstall) : BaseIO (Option Lake.LakeInstall) := do
  if let some home ← IO.getEnv "LAKE_HOME" then
    let home := System.FilePath.mk home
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
      return pushUnique dirs (← canonicalizePath dir)
    else
      return dirs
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
and root ownership for `lean_exe` targets. When `includeExes` is `false` (e.g.
library-based `vbp build`), unrelated `lean_exe` targets are excluded so decoy
executables cannot collide with library modules; when `activeLibrary?` is set,
the matching root-package library is marked `isActiveTarget`. -/
def packageTargetsOfWorkspace (workspace : Lake.Workspace)
    (includeExes : Bool := true)
    (activeLibrary? : Option Lean.Name := none) : IO (Array PackageSourceTarget) := do
  let mut out : Array PackageSourceTarget := #[]
  let pushTarget (out : Array PackageSourceTarget) (srcDir : FilePath)
      (target : PackageSourceTarget) : IO (Array PackageSourceTarget) := do
    if ← isDirectoryPath srcDir then
      let resolved ← canonicalizePath srcDir
      return pushUnique out { target with dir := resolved.toString }
    else
      return out
  for pkg in workspace.packages do
    if let some pkgId := pkg.id? then
      let isRootPkg := pkg.baseName == workspace.root.baseName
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
            | .one n => exactModules := pushUnique exactModules n
            | .submodules n => submodulePrefixes := pushUnique submodulePrefixes n
            | .andSubmodules n => modulePrefixes := pushUnique modulePrefixes n
          let isActiveTarget := isRootPkg && activeLibrary? == some lib.name
          out ← pushTarget out lib.srcDir {
            packageId := pkgId
            dir := ""
            modulePrefixes
            submodulePrefixes
            exactModules
            isActiveTarget
          }
        if includeExes then
          for exe in pkg.leanExes do
            out ← pushTarget out exe.toLeanLib.srcDir {
              packageId := pkgId
              dir := ""
              exactModules := #[exe.config.root]
              isActiveTarget := false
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
