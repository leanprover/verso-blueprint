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

/-- Runtime facts stay local to one process. -/
structure State where
  gitRootsBySourceDir : Std.HashMap System.FilePath (Option System.FilePath) := {}
  gitRepoInfoByRoot : Std.HashMap System.FilePath (Option Git.RepositoryInfo) := {}
  gitSourceMatches : Std.HashMap System.FilePath (IO.FS.SystemTime × UInt64 × Bool) := {}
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

/-- Share the check across references to one source file, including negative
answers. The repository and commit are fixed for the lifetime of the cache. -/
private def matchesPinnedSource (repo : Git.RepositoryInfo) (relative : String) : IO Bool := do
  let file := repo.root / relative
  let .ok info ← file.metadata.toBaseIO | return false
  unless info.type matches .file do return false
  if let some (modified, size, result) := (← stateRef.get).gitSourceMatches[file]? then
    if modified == info.modified && size == info.byteSize then return result
  let result ← repo.matchesSource relative
  stateRef.modify fun s =>
    { s with gitSourceMatches := s.gitSourceMatches.insert file (info.modified, info.byteSize, result) }
  return result

/-- Pin a GitHub file link only when the working source matches the commit.
Directory links have no source range to verify. -/
def pinnedUrl? (path : System.FilePath) : IO (Option String) := do
  let path ← try IO.FS.realPath path catch _ => pure path
  let isDir ← path.isDir
  let dir := if isDir then path else path.parent.getD path
  let some gitRoot ← cachedGitRoot? dir (Git.toplevelAt? dir) | return none
  let some repo ← cachedGitRepoInfo? gitRoot (Git.repositoryInfoAtRoot? gitRoot)
    | return none
  let gitRoot := (← try IO.FS.realPath gitRoot catch _ => pure gitRoot).toString
  let pathText := path.toString
  let relative ←
    if pathText == gitRoot then pure ""
    else if pathText.startsWith (gitRoot ++ "/") then pure (pathText.drop (gitRoot.length + 1)).toString
    else return none
  unless isDir || (← matchesPinnedSource repo relative) do return none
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
