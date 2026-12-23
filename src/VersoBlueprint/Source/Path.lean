/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.RuntimeCache

public section

/-! Portable file names for captured source metadata. No Lake configuration lookup. -/
namespace Informal.SourcePath

open Lean System

def canonical (path : FilePath) : IO FilePath := do
  try IO.FS.realPath path catch _ => pure path.normalize

private def hasWindowsDrivePrefix (s : String) : Bool :=
  match s.toList with
  | drive :: ':' :: _ => drive.isAlpha
  | _ => false

/-- True when `path` is an absolute filesystem path (POSIX or Windows) or a `file:` URI. -/
def isHostAbsoluteOrFileUri (path : String) : Bool :=
  let trimmed := path.trimAscii.toString
  trimmed.startsWith "/" ||
  trimmed.startsWith "\\" ||
  hasWindowsDrivePrefix trimmed ||
  trimmed.toLower.startsWith "file:"

private def normalizePathComponents (path : System.FilePath) : Option String × List String :=
  let cleaned := path.toString.replace "\\" "/"
  let (root?, body) :=
    if cleaned.startsWith "/" then
      (some "/", (cleaned.drop 1).toString)
    else if hasWindowsDrivePrefix cleaned then
      let drive := (cleaned.take 2).toString.toUpper
      let rest := (cleaned.drop 2).toString
      if rest.startsWith "/" then
        (some (drive ++ "/"), (rest.drop 1).toString)
      else
        (some drive, rest)
    else
      (none, cleaned)
  let stack := (body.splitOn "/").foldl (init := ([] : List String)) fun acc comp =>
    if comp.isEmpty || comp == "." then
      acc
    else if comp == ".." then
      match acc with
      | top :: rest =>
          if top != ".." then rest
          else if root?.isNone then ".." :: acc
          else acc
      | [] =>
          if root?.isNone then [".."] else []
    else
      comp :: acc
  (root?, stack.reverse)

private def isPrefixOf (pfx xs : List String) : Bool :=
  pfx.length <= xs.length && xs.take pfx.length == pfx

private def commonPrefixLen : List String → List String → Nat
  | x :: xs, y :: ys => if x == y then 1 + commonPrefixLen xs ys else 0
  | _, _ => 0

def relativeWithinRoot? (commonRoot base target : System.FilePath) : Option String :=
  let (rRoot?, rComps) := normalizePathComponents commonRoot
  let (bRoot?, bComps) := normalizePathComponents base
  let (tRoot?, tComps) := normalizePathComponents target
  if rRoot? == bRoot? && bRoot? == tRoot? && isPrefixOf rComps bComps && isPrefixOf rComps tComps then
    let k := commonPrefixLen bComps tComps
    let relComps := List.replicate (bComps.length - k) ".." ++ tComps.drop k
    if relComps.isEmpty then none else some (String.intercalate "/" relComps)
  else
    none

/-- A dependency may itself be a symlink. Verify containment under its
canonical directory before recording its local package name. -/
private def verifiedLakePackagesSuffix? (root target : FilePath) : IO (Option String) := do
  let packages := root / ".lake" / "packages"
  unless ← packages.isDir do return none
  let entries ← try packages.readDir catch _ => return none
  for entry in entries.qsort (fun a b => a.fileName < b.fileName) do
    let dir ← canonical entry.path
    if let some rel := relativeWithinRoot? dir dir target then
      return some s!".lake/packages/{entry.fileName}/{rel}"
  return none

def isDirectDescendant (rootCanon targetCanon : System.FilePath) : Bool :=
  match relativeWithinRoot? rootCanon rootCanon targetCanon with
  | none => false
  | some rel =>
      let comps := rel.splitOn "/"
      !comps.any (fun c => c == ".." || c == ".lake" || c == ".git")

def hasTrailingPathSuffix (path : System.FilePath) (suffix : List String) : Bool :=
  let (_, comps) := normalizePathComponents path
  if comps.length < suffix.length then
    false
  else
    comps.drop (comps.length - suffix.length) == suffix

/-- Portable module-relative `.lean` path (e.g. `Init/Prelude.lean`) for a non-anonymous
module name, using forward slashes with no leading separator. -/
def moduleRelativeLeanPath? (moduleName : Name) : Option String :=
  if moduleName.isAnonymous then
    none
  else
    let (_, comps) :=
      normalizePathComponents (Lean.modToFilePath (System.FilePath.mk "") moduleName "lean")
    if comps.isEmpty || comps.any (· == "..") then
      none
    else
      some (String.intercalate "/" comps)

/-- Portable module-relative `.lean` path when `filePath` ends with `moduleName`'s module
path components (for example when compiling a file outside `cwd` via `lean --root=...`). -/
def moduleRelativeSourcePath? (moduleName : Name) (filePath : System.FilePath) : Option String := do
  let rel ← moduleRelativeLeanPath? moduleName
  guard (hasTrailingPathSuffix filePath (rel.splitOn "/"))
  return rel

/-- Convert `target` into a portable relative path with forward slashes for capture and
manifest metadata, returning `none` when an absolute path lies outside `workspaceRoot`,
outside `workspaceRoot`'s Git repository, and outside this workspace's `.lake/packages/`. -/
def relativizeWorkspacePath? (workspaceRoot target : System.FilePath) : IO (Option String) := do
  let raw := target.toString.trimAscii.toString
  if raw.isEmpty then
    return none
  if raw.toLower.startsWith "file:" then
    return none
  let wsCanon ← canonical workspaceRoot
  let targetPath ←
    if isHostAbsoluteOrFileUri raw then
      pure target
    else
      let joined := wsCanon / raw
      if ← joined.pathExists then
        pure joined
      else
        let (_, comps) := normalizePathComponents target
        match comps with
        | [] => return none
        | ".." :: _ => pure (wsCanon / String.intercalate "/" comps)
        | _ => return some (String.intercalate "/" comps)
  let targetCanon ← canonical targetPath
  if let some rel := relativeWithinRoot? wsCanon wsCanon targetCanon then
    return some rel
  if let some wsGit ← RuntimeCache.cachedGitRoot? wsCanon (Git.toplevelAt? wsCanon) then
    let wsGitCanon ← canonical wsGit
    if let some rel := relativeWithinRoot? wsGitCanon wsCanon targetCanon then
      return some rel
  verifiedLakePackagesSuffix? wsCanon targetCanon

end Informal.SourcePath
