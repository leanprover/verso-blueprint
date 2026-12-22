/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.OutputTransaction.Handoff
public import Std.Data.HashSet

public section

namespace VersoBlueprint.OutputTransaction

open System Lean

def markerName : String := ".vbp-generated.json"

private def stageOwnerName := ".vbp-stage"
private def backupName := "old"

/-- Inventory paths relative to one generated directory. A trailing slash denotes
a directory. Links are leaves, including links to other directories. -/
private def inventory (root : FilePath) : IO (Array String) := do
  let mut pending := #[(root, "")]
  let mut paths := #[]
  while let some (dir, base) := pending.back? do
    pending := pending.pop
    for entry in ← dir.readDir do
      let name := base ++ entry.fileName
      if (← entry.path.symlinkMetadata).type == .dir then
        pending := pending.push (entry.path, name ++ "/")
        paths := paths.push (name ++ "/")
      else
        paths := paths.push name
  return paths.qsort (· < ·)

/-- Mark only freshly generated output. Include the marker itself so the file
list describes exactly what will be published. -/
private def mark (fresh : FilePath) : IO Unit := do
  let marker := fresh / markerName
  if (← symlinkMetadataIfExists marker).isSome then
    throw <| IO.userError s!"Reserved generator marker already exists at {marker}"
  IO.FS.writeFile marker ""
  IO.FS.writeFile marker (toJson (← inventory fresh)).compress

private def additions (live : FilePath) : IO (Array String) := do
  let marker := live / markerName
  let refuse := IO.userError s!"Refusing to replace {live} without a valid {markerName}. Move or delete this folder after saving your files, or choose a different output directory."
  let some metadata ← symlinkMetadataIfExists marker | throw refuse
  unless metadata.type == .file do throw refuse
  let .ok paths := Json.parse (← IO.FS.readFile marker) >>= fromJson? (α := Array String)
    | throw refuse
  let known := Std.HashSet.ofArray paths
  unless known.contains markerName do throw refuse
  return (← inventory live).filter fun path => !known.contains path

/-- Undo completed moves in reverse order. If the new output could not be
moved aside, leave its backup alone. Other formats can still be restored. -/
private def rollback (rename : FilePath → FilePath → IO Unit)
    (moves : List (FilePath × FilePath)) : IO (Array String) := do
  let mut failures := #[]
  for (source, target) in moves do
    try
      if (← symlinkMetadataIfExists source).isSome then
        failures := failures.push s!"Kept {target} because {source} is occupied"
      else
        rename target source
    catch failure =>
      failures := failures.push s!"Could not restore {source} from {target}: {failure}"
  return failures

/-- Site formats are independent. A slide deck owns its entire directory.
Check every destination before the first rename. -/
private def publish (move : FilePath → FilePath → IO Unit)
    (destination fresh backup : FilePath)
    (deck : Bool) : IO (Array String) := do
  let mut outputs := #[]
  if deck then
    outputs := #[(fresh, destination, backup)]
  else
    for entry in (← fresh.readDir).qsort (·.fileName < ·.fileName) do
      outputs := outputs.push (entry.path, destination / entry.fileName, backup / entry.fileName)
  if outputs.isEmpty then return #[]
  let mut warnings := #[]
  for (source, live, _) in outputs do
    unless (← source.symlinkMetadata).type == .dir do
      throw <| IO.userError s!"Expected a generated directory at {source}. Write site files inside a format directory."
    mark source
    if let some previous ← symlinkMetadataIfExists live then
      unless previous.type == .dir do
        throw <| IO.userError s!"Refusing to replace incompatible existing output at {live}"
      let added ← additions live
      unless added.isEmpty do
        let listed := String.intercalate "\n" (added.toList.map fun name => "  " ++ (toJson name).compress)
        warnings := warnings.push s!"WARNING: Blueprint owns {live} and removed these added paths:\n{listed}\nDeclare files in the document or add them during deployment."
  if (← symlinkMetadataIfExists destination).isNone then
    IO.FS.createDirAll (destination.parent.getD ".")
    move fresh destination
  else
    unless deck do IO.FS.createDir backup
    for (source, live, old) in outputs do
      if (← symlinkMetadataIfExists live).isSome then move live old
      move source live
  return warnings

/-- Stage beside the destination without creating missing output parents on failure. -/
private partial def existingParent (path : FilePath) : IO FilePath := do
  let some parent := path.parent | throw <| IO.userError s!"Invalid output path {path}"
  if ← parent.isDir then return parent
  existingParent parent

/-- Only this destination's writer can create a stage under the lock. Never
reclaim a lookalike, a link, or a stage that may still contain the old output. -/
private def reclaim (parent : FilePath) (tag : String) (destination : FilePath) : IO Unit := do
  for entry in ← parent.readDir do
    unless entry.fileName.startsWith tag do continue
    unless (← entry.path.symlinkMetadata).type == .dir do continue
    if (← symlinkMetadataIfExists (entry.path / backupName)).isSome then continue
    let owner := entry.path / stageOwnerName
    let some metadata ← symlinkMetadataIfExists owner | continue
    unless metadata.type == .file do continue
    unless (← IO.FS.readFile owner) == destination.toString do continue
    IO.FS.removeDirAll entry.path

/-- Expose the rename operation for deterministic failure tests. -/
def Internal.runWithRename (rename : FilePath → FilePath → IO Unit)
    (destination : FilePath) (prepare : FilePath → IO (IO UInt32))
    (deck := false) : IO UInt32 := do
  if deck then
    let cwd ← IO.FS.realPath (← IO.currentDir)
    if cwd == destination || cwd.toString.startsWith (destination.toString ++ FilePath.pathSeparator.toString) then
      throw <| IO.userError "Select a separate output directory for the slide deck"
  let parent ← existingParent destination
  let tag := s!".vbp-build-{← canonicalOutputPathKey destination}-"
  let dir := parent / s!"{tag}{← IO.Process.getPID}-{← IO.monoNanosNow}"
  let fresh := dir / "new"
  let generate ← prepare fresh
  withBuildOutputLock (← defaultBuildLockDir) destination
      (parentHoldsLock := (← advertisedHandoff?).isSome) do
    if let some previous ← symlinkMetadataIfExists destination then
      unless previous.type == .dir do
        throw <| IO.userError s!"Expected an output directory at {destination}"
    reclaim parent tag destination
    IO.FS.createDir dir
    let cleanup ← IO.mkRef true
    try
      unless System.Platform.isWindows do
        IO.setAccessRights dir { user := { read := true, write := true, execution := true } }
      -- A first build may stage outside an ignored output parent. Keep Git
      -- provenance clean during generation without hiding recovery backups.
      IO.FS.writeFile (dir / ".gitignore") s!"/*\n!/{backupName}/\n"
      IO.FS.writeFile (dir / stageOwnerName) destination.toString
      IO.FS.createDir fresh
      let code ← generate
      if code != 0 then return code
      let moves ← IO.mkRef []
      let move (source target : FilePath) := do
        rename source target
        moves.modify ((source, target) :: ·)
      let warnings ← try
          publish move destination fresh (dir / backupName) deck
        catch error =>
          let failures ← rollback rename (← moves.get)
          if failures.isEmpty then throw error
          cleanup.set false
          let details := String.intercalate "\n" failures.toList
          throw <| IO.userError s!"{error}\nRollback failed. Recover outputs in {dir}\n{details}"
      for warning in warnings do IO.eprintln warning
      return 0
    finally
      if ← cleanup.get then
        if let .error err ← (IO.FS.removeDirAll dir).toBaseIO then
          IO.eprintln s!"Could not clean build directory {dir}: {err}"

/-- Pass the resolved canonical destination used by the generator handoff.
Prepare imports before locking. Run the entire generator under the output lock,
including any post-render checks, then publish only on success. A failed rollback
leaves the backup in place for recovery. Directory renames do not provide crash
atomicity or a snapshot for readers racing the commit. -/
def run (destination : FilePath) (prepare : FilePath → IO (IO UInt32))
    (deck := false) : IO UInt32 :=
  Internal.runWithRename IO.FS.rename destination prepare deck

end VersoBlueprint.OutputTransaction
