/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.HtmlRoutes
import VersoBlueprint.TeX.Pdf
import VersoBlueprintRuntime.Chunk

namespace VersoBlueprint.OutputTransaction

open System HtmlRoutes

/-- Stage on the destination filesystem, without creating a missing output parent
on a failed first build. Exclusive creation also keeps concurrent preparations apart. -/
private partial def workspace (parent : FilePath) : IO FilePath := do
  unless ← parent.isDir do
    let some next := parent.parent | throw <| IO.userError s!"no output parent for {parent}"
    return ← workspace next
  let dir := parent / s!".vbp-build-{← IO.Process.getPID}-{← IO.rand 0 1000000000}"
  try
    IO.FS.createDir dir
    return dir
  catch
    | .alreadyExists .. => workspace parent
    | error => throw error

/-- Each rename is reversible until the entire publication has succeeded.
Every target is vacant, including on the reverse path. -/
private abbrev Moves := IO.Ref (List (FilePath × FilePath))

private def move (moves : Moves) (source target : FilePath) : IO Unit := do
  IO.FS.rename source target
  moves.modify ((source, target) :: ·)

/-- The `-verso-data/` subdirectory holding the VIR runtime and program pack. -/
def virOutputPrefix : String := "vir"

private def generatedData (path : FilePath) (kind : IO.FS.FileType) : Bool := Id.run do
  let some dir := path.parent | return false
  let some name := path.fileName | return false
  return if dir.fileName == some virOutputPrefix then
    let contentId (id : String) := id.length == 64 && isLowerHex id
    match kind, name.splitOn "." with
    | .file, [id, "virres"] => contentId id
    | .dir, [id] => contentId id
    | _, _ => false
  else
    kind == .file && [declSnippetStore, previewBodyStore].any fun store =>
      dir.fileName == some store.directory && store.isChunkName name

private def parentDirs (paths : Std.HashSet FilePath) : Std.HashSet FilePath := Id.run do
  let mut dirs : Std.HashSet FilePath := {}
  for path in paths do
    let mut next := path.parent
    while let some dir := next do
      if dirs.contains dir then break
      dirs := dirs.insert dir
      next := dir.parent
  return dirs

/-- Keep unrelated files, including symlinks, without ever following them. Move
whole unshared subtrees unless a retired page or data store lies inside. -/
private partial def carryForward (moves : Moves) (retired parents : Std.HashSet FilePath)
    (data? : Option FilePath) (old fresh relative : FilePath) : IO Unit := do
  let previous ← old.symlinkMetadata
  let current? ← symlinkMetadataIfExists fresh
  if let some current := current? then
    unless previous.type == current.type && (current.type == .dir || current.type == .file) do
      throw <| IO.userError s!"incompatible existing output at {relative}"
    if current.type == .file then return
  else
    if previous.type == .file && retired.contains relative then return
    let mut needsVisit := parents.contains relative
    if let some data := data? then
      if relative.parent.bind (·.parent) == some data && generatedData relative previous.type then
        return
      needsVisit := needsVisit || relative == data || relative.parent == some data
    if previous.type != .dir || !needsVisit then
      move moves old fresh
      return
    IO.FS.createDir fresh
  let entries ← old.readDir
  for entry in entries do
    carryForward moves retired parents data? entry.path (fresh / entry.fileName) (relative / entry.fileName)
  if current?.isNone && !entries.isEmpty && (← fresh.readDir).isEmpty then
    IO.FS.removeDir fresh

private def install (moves : Moves) (retired : Std.HashSet FilePath) (data? : Option FilePath)
    (live fresh backup relative : FilePath) : IO Unit := do
  if (← symlinkMetadataIfExists live).isSome then
    carryForward moves retired (parentDirs retired) data? live fresh relative
    move moves live backup
  move moves fresh live

private def publish (moves : Moves) (destination fresh backup : FilePath)
    (deck multi : Bool) : IO Unit := do
  let entries ← fresh.readDir
  if entries.isEmpty then return
  let mut retired : Std.HashSet FilePath := {}
  if multi then
    retired := .ofArray (← stageHtmlRoutes destination fresh)
  if (← symlinkMetadataIfExists destination).isNone then
    IO.FS.createDirAll (destination.parent.getD ".")
    move moves fresh destination
  else if deck then
    install moves {} (some (FilePath.mk "." / "-verso-data")) destination fresh backup "."
  else
    -- A site can share its parent with other outputs, including deferred formats.
    IO.FS.createDir backup
    if retired.contains ⟨committedOwnedRoutesFilename⟩ then
      let receipt := destination / committedOwnedRoutesFilename
      if (← symlinkMetadataIfExists receipt).isSome then
        move moves receipt (backup / committedOwnedRoutesFilename)
    for entry in (← fresh.readDir).qsort (·.fileName < ·.fileName) do
      let name := entry.fileName
      if name == "pdf" then
        for file in Informal.TeX.Pdf.generatedFilenames do
          retired := retired.insert (FilePath.mk name / file)
      let data? := if name == "html-multi" || name == "html-single" then
          some (FilePath.mk name / "-verso-data")
        else none
      install moves retired data?
        (destination / name) entry.path (backup / name) name

/-- Prepare imports before locking. Run the entire generator under the output lock,
including any post-render checks, then publish only on success. A failed rollback
leaves the backup in place for recovery. Directory renames do not provide crash
atomicity or a snapshot for readers racing the commit. -/
def run (destination : FilePath)
    (prepare : FilePath → IO (IO (UInt32 × Bool))) (deck := false) : IO UInt32 := do
  let some parent := destination.parent | throw <| IO.userError "invalid output root"
  if deck then
    let cwd ← IO.FS.realPath (← IO.currentDir)
    if cwd == destination || (parentDirs {cwd}).contains destination then
      throw <| IO.userError "select a separate output directory for the slide deck"
  let dir ← workspace parent
  let fresh := dir / "new"
  let cleanup ← IO.mkRef true
  try
    unless System.Platform.isWindows do
      IO.setAccessRights dir { user := { read := true, write := true, execution := true } }
    IO.FS.createDir fresh
    let generate ← prepare fresh
    let lockDir ← defaultBuildLockDir
    withBuildOutputLock lockDir destination do
      let (code, multi) ← generate
      if code != 0 then return code
      let moves ← IO.mkRef []
      try
        publish moves destination fresh (dir / "old") deck multi
      catch error =>
        for (source, target) in ← moves.get do
          try IO.FS.rename target source
          catch failure =>
            cleanup.set false
            throw <| IO.userError s!"{error}\nRollback failed. Recover outputs in {dir}: {failure}"
        throw error
      return 0
  finally
    if ← cleanup.get then
      if let .error err ← (IO.FS.removeDirAll dir).toBaseIO then
        IO.eprintln s!"Could not clean build directory {dir}: {err}"

end VersoBlueprint.OutputTransaction
