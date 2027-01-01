/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.LakeLayout

public section

namespace Informal.SourceResolution

open Lean System SourcePath VersoBlueprint.LakeWorkspace

/-- Only an existing leaf artifact can establish ownership. A directory for
a module prefix can exist even when Lake uses cache-in-place imports. -/
private def existingOLean? (moduleName : Name) : IO (Option FilePath) := do
  for dir in ← searchPathRef.get do
    let path := modToFilePath dir moduleName "olean"
    if (← path.pathExists) && !(← path.isDir) then return some path
  return none

/-- A stored package name can identify a dependency in another checkout.
Always verify the file itself in the receiving checkout. -/
private def capturedPackageRoot? (workspaceRoot : FilePath) (recorded : String) :
    IO (Option FilePath) := do
  let ".lake" :: "packages" :: pkg :: _ := recorded.splitOn "/" | return none
  if pkg.isEmpty || pkg == "." || pkg == ".." || pkg.contains '\\' then return none
  return some (← canonical (workspaceRoot / ".lake" / "packages" / pkg))

private def addFile (paths : Array FilePath) (file : FilePath)
    (owner? : Option FilePath := none) : IO (Array FilePath) := do
  unless (← file.pathExists) && !(← file.isDir) do return paths
  let path ← canonical file
  if paths.contains path || !owner?.all (isDirectDescendant · path) then return paths
  return paths.push path

/-- Outside a project build there is no Lake selection. Use the artifact owner
when available and refuse ambiguous paths. -/
private def resolveIn? (workspace : FilePath) (srcPath : Lean.SearchPath) (mod : Name)
    (recorded : String) : IO (Option FilePath) := do
  if mod.isAnonymous then return none
  let owner ← match ← existingOLean? mod with
    | some file => resolveOwnerFromOLean? srcPath file mod
    | none => pure none
  let root? ← match owner with
    | some none => return none
    | some (some root) => some <$> canonical (workspace / root)
    | none => capturedPackageRoot? workspace recorded
  let mut files := #[]
  for dir in srcPath do
    files ← addFile files (modToFilePath (workspace / dir) mod "lean") root?
  if root?.isNone || files.isEmpty then
    let root := root?.getD workspace
    let path := FilePath.mk recorded
    -- A known artifact root can anchor an explicitly recorded filename,
    -- even when the file has a different basename from the module.
    if root?.isSome || (moduleRelativeSourcePath? mod path).isSome then
      let base := if recorded.startsWith ".lake/packages/" then workspace else root
      files ← addFile files (base / path) root
    files ← addFile files (modToFilePath root mod "lean") root
  return if files.size == 1 then files[0]? else none

/-- Private input to one site build. Directory grouping is only for transport.
The keys are exactly the modules selected by Lake for this wrapper. -/
abbrev LakeSources := NameMap FilePath

private abbrev SourceGroups := Array (FilePath × Array Name)

/-- Group the wrapper's project imports by library directory for one transfer. -/
def writeLakeSources (file : FilePath) (setup : ModuleSetup)
    (sourceDir? : Name → Option FilePath) : IO Unit := do
  let mut groups : Std.HashMap FilePath (Array Name) := {}
  for (mod, _) in setup.importArts do
    if let some dir := sourceDir? mod then
      groups := groups.alter dir fun names => some <| (names.getD #[]).push mod
  IO.FS.writeFile file (toJson (groups.toArray : SourceGroups)).compress

def readLakeSources (file : FilePath) : IO LakeSources := do
  let rows : SourceGroups ←
    IO.ofExcept <| (Json.parse (← IO.FS.readFile file)).bind fromJson?
  let mut dirs : LakeSources := {}
  for (dir, names) in rows do
    for name in names do dirs := dirs.insert name dir
  return dirs

/-- In a Lake build the selected library owns the source. Never substitute
another library's file, even if the selected source is missing. Lean's own
modules are provided by the toolchain outside the workspace. -/
def resolve? (lakeSources? : Option LakeSources) (workspace : FilePath) (mod : Name)
    (recorded : String := "") : IO (Option FilePath) := do
  let some dirs := lakeSources?
    | return ← resolveIn? workspace (← getSrcSearchPath) mod recorded
  let dir ← match dirs.find? mod with
    | some dir => pure dir
    | none =>
      let some (sysroot, lib) ← activeToolchain? | return none
      unless ← (modToFilePath lib mod "olean").pathExists do return none
      let src := sysroot / "src" / "lean"
      pure (if mod.getRoot == `Lake then src / "lake" else src)
  let path := modToFilePath dir mod "lean"
  unless (← path.pathExists) && !(← path.isDir) do return none
  return some (← canonical path)

def resolveOwnedModuleSourceFileWith? (srcPath : Lean.SearchPath) (mod : Name)
    (recorded : FilePath) : IO (Option FilePath) := do
  resolveIn? (← IO.currentDir) srcPath mod recorded.toString

def resolveOwnedModuleSourceFile? (mod : Name) (recorded : FilePath) : IO (Option FilePath) := do
  resolveOwnedModuleSourceFileWith? (← getSrcSearchPath) mod recorded

def reconcileModuleRelativePath? (workspace : FilePath) (mod : Name) (recorded : String)
    (lakeSources? : Option LakeSources) : IO (Option String) := do
  let some file ← resolve? lakeSources? workspace mod recorded | return none
  relativizeWorkspacePath? workspace file

/-- Only use a module-relative display name for a verified toolchain source. -/
def toolchainSourcePath? (mod : Name) (file : FilePath) : IO (Option String) := do
  let some (sysroot, _) ← activeToolchain? | return none
  unless isDirectDescendant sysroot file do return none
  return moduleRelativeSourcePath? mod file

end Informal.SourceResolution
