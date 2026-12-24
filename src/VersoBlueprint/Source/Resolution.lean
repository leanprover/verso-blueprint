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
def existingOLean? (moduleName : Name) : IO (Option FilePath) := do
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

/-- The shared search result before applying declaration-range evidence.
A missing or ambiguous known owner fails before consulting any path cache. -/
structure Search where
  owner? : Option FilePath
  candidates : Array FilePath

/-- Strict location lookups use only owner files. Declaration lookups can
compare against alternative files if there is owner source to contradict
a stale artifact. Only declaration lookups scan additional source roots. -/
def search? (workspace : FilePath) (srcPath : Lean.SearchPath) (olean? : Option FilePath)
    (mod : Name) (recorded : String := "") (declaration : Bool := false)
    (external : Bool := false) : IO (Option Search) := do
  if mod.isAnonymous then return none
  let owner ← match olean? with
    | some file => resolveOwnerFromOLean? srcPath file mod (includeRawDir := !declaration)
    | none => pure none
  let root? ← match owner with
    | some none => return none
    | some (some root) => some <$> canonical (workspace / root)
    | none => capturedPackageRoot? workspace recorded
  let root := root?.getD workspace
  let inRoot := isDirectDescendant root
  let mut files := #[]
  for dir in srcPath do
    files ← addFile files (modToFilePath (workspace / dir) mod "lean")
  if root?.isSome && files.any inRoot then
    return some ⟨root?, if declaration then files else files.filter inRoot⟩
  if declaration then
    if root?.isSome || files.isEmpty then
      files ← addFile files (modToFilePath root mod "lean") root
      let entries ← try root.readDir catch _ => pure #[]
      for entry in entries do
        if entry.fileName != ".lake" && entry.fileName != ".git" && (← entry.path.isDir) then
          files ← addFile files (modToFilePath entry.path mod "lean") root
    -- A second refresh of an unresolved dependency cannot promote a local shadow.
    if root?.isNone && external then files := files.filter (!inRoot ·)
  else
    if root?.isSome then files := #[]
    let path := FilePath.mk recorded
    if root?.isSome || (moduleRelativeSourcePath? mod path).isSome then
      let base := if recorded.startsWith ".lake/packages/" then workspace else root
      files ← addFile files (base / path) root
    files ← addFile files (modToFilePath root mod "lean") root
  if root?.isSome && !files.any inRoot then return none
  return some ⟨root?, files⟩

private def resolveIn? (workspace : FilePath) (srcPath : Lean.SearchPath) (mod : Name)
    (recorded : String) : IO (Option FilePath) := do
  let some search ← search? workspace srcPath (← existingOLean? mod) mod recorded | return none
  return if search.candidates.size == 1 then search.candidates[0]? else none

def resolveOwnedModuleSourceFileWith? (srcPath : Lean.SearchPath) (mod : Name)
    (recorded : FilePath) : IO (Option FilePath) := do
  resolveIn? (← IO.currentDir) srcPath mod recorded.toString

def resolveOwnedModuleSourceFile? (mod : Name) (recorded : FilePath) : IO (Option FilePath) := do
  resolveOwnedModuleSourceFileWith? (← getSrcSearchPath) mod recorded

def reconcileModuleRelativePath? (workspace : FilePath) (mod : Name) (recorded : String) :
    IO (Option String) := do
  let some file ← resolveIn? workspace (← getSrcSearchPath) mod recorded | return none
  relativizeWorkspacePath? workspace file

/-- Only use a module-relative display name for a verified toolchain source. -/
def toolchainSourcePath? (mod : Name) (file : FilePath) : IO (Option String) := do
  let some (sysroot, _) ← activeToolchain? | return none
  unless isDirectDescendant sysroot file do return none
  return moduleRelativeSourcePath? mod file

end Informal.SourceResolution
