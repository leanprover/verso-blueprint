/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoBlueprint.Git

public section

namespace Informal.RuntimeCache

open Lean

/-- A snapshot of the inputs used to discover custom Lake output directories. -/
structure LakeLayout where
  inputs : Array (System.FilePath × IO.FS.SystemTime × UInt64)
  directories : Array (System.FilePath × System.FilePath)

/-- Runtime facts stay local to one process. A module path is only a hint.
Revalidate it against live source files before reuse. -/
structure State where
  moduleSourcePaths : Std.HashMap (System.FilePath × Name) System.FilePath := {}
  gitRootsBySourceDir : Std.HashMap System.FilePath (Option System.FilePath) := {}
  gitRepoInfoByRoot : Std.HashMap System.FilePath (Option Git.RepositoryInfo) := {}
  lakeLayouts : Std.HashMap System.FilePath LakeLayout := {}
  activeToolchain? : Option (Option (System.FilePath × System.FilePath)) := none
deriving Inhabited

initialize stateRef : IO.Ref State ← IO.mkRef {}

/--
Clear the in-process runtime cache.

This is mainly useful for tests and for future long-lived tooling that wants to
start a new logical build without restarting the Lean process.
-/
def clear : IO Unit :=
  stateRef.set {}

/-- Missing source files may reappear, so only store successful resolutions. -/
def storeModuleSourcePath (workspaceRoot : System.FilePath) (moduleName : Name)
    (path : System.FilePath) : IO Unit :=
  stateRef.modify fun s =>
    { s with moduleSourcePaths := s.moduleSourcePaths.insert (workspaceRoot, moduleName) path }

def lookupModuleSourcePath? (workspaceRoot : System.FilePath) (moduleName : Name) :
    IO (Option System.FilePath) := do
  return (← stateRef.get).moduleSourcePaths[(workspaceRoot, moduleName)]?

/--
Cache the nearest Git root for a source directory.

This cache is directory-scoped rather than file-scoped because `git -C dir
rev-parse --show-toplevel` answers a directory question.
-/
def cachedGitRoot?
    (sourceDir : System.FilePath)
    (resolve : IO (Option System.FilePath)) : IO (Option System.FilePath) := do
  if let some cached := (← stateRef.get).gitRootsBySourceDir[sourceDir]? then
    return cached
  let resolved ← resolve
  stateRef.modify fun state =>
    { state with gitRootsBySourceDir := state.gitRootsBySourceDir.insert sourceDir resolved }
  pure resolved

/--
Cache repository metadata for one Git root.

The commit is part of the cached value. This is process-local, so it assumes the
checkout does not move during a single Lean elaboration process.
-/
def cachedGitRepoInfo?
    (gitRoot : System.FilePath)
    (resolve : IO (Option Git.RepositoryInfo)) : IO (Option Git.RepositoryInfo) := do
  if let some cached := (← stateRef.get).gitRepoInfoByRoot[gitRoot]? then
    return cached
  let resolved ← resolve
  stateRef.modify fun state =>
    { state with gitRepoInfoByRoot := state.gitRepoInfoByRoot.insert gitRoot resolved }
  pure resolved

/-- The pinned GitHub URL of a file or directory: `{repository}/blob/{commit}/{path}`, or `none`
when `path` is not inside a GitHub checkout. Callers add a line fragment or a trailing `/`. -/
def pinnedUrl? (path : System.FilePath) : IO (Option String) := do
  let path ← try IO.FS.realPath path catch _ => pure path
  let dir := if ← path.isDir then path else path.parent.getD path
  let some gitRoot ← cachedGitRoot? dir (Git.toplevelAt? dir) | return none
  let some repo ← cachedGitRepoInfo? gitRoot (Git.repositoryInfoAtRoot? gitRoot)
    | return none
  let gitRoot := (← try IO.FS.realPath gitRoot catch _ => pure gitRoot).toString
  let pathText := path.toString
  let relative ←
    if pathText == gitRoot then pure ""
    else if pathText.startsWith (gitRoot ++ "/") then pure (pathText.drop (gitRoot.length + 1)).toString
    else return none
  return some s!"{repo.githubUrl}/blob/{repo.commit}/{relative}"

/-- Retain only the most recent layout for each workspace. -/
def lakeLayout? (root : System.FilePath) : IO (Option LakeLayout) := do
  return (← stateRef.get).lakeLayouts[root]?

def storeLakeLayout (root : System.FilePath) (layout : LakeLayout) : IO Unit :=
  stateRef.modify fun s => { s with lakeLayouts := s.lakeLayouts.insert root layout }

def cachedToolchain? (resolve : IO (Option (System.FilePath × System.FilePath))) :
    IO (Option (System.FilePath × System.FilePath)) := do
  if let some cached := (← stateRef.get).activeToolchain? then return cached
  let result ← resolve
  stateRef.modify fun s => { s with activeToolchain? := some result }
  return result

end Informal.RuntimeCache
