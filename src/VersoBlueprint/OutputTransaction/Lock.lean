/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Std.Sync.Mutex
public import VersoBlueprint.Util.SHA256

public section

namespace VersoBlueprint.OutputTransaction

open System

/-- Read symlink metadata for `path`, returning `none` only when the path does
not exist and propagating permission or other I/O errors. -/
def symlinkMetadataIfExists (path : FilePath) : IO (Option IO.FS.Metadata) := do
  try
    return some (← path.symlinkMetadata)
  catch
    | .noFileOrDirectory .. => return none
    | err => throw err

private def joinNormalizedSegment (base : FilePath) (seg : String) (sep : Char := FilePath.pathSeparator) : FilePath :=
  let s := base.toString
  if s.endsWith sep.toString then
    FilePath.mk (s ++ seg)
  else
    FilePath.mk (s ++ sep.toString ++ seg)

/-- Reject Windows drive-relative paths (`C:`, `C:site`) and root-relative
drive-less paths (`\site`, `/site`) whose resolution depends on per-drive
working state rather than a single canonical destination. -/
def validateOutputPathSyntax (path : String) (isWin : Bool := System.Platform.isWindows) :
    Except String Unit := do
  if isWin then
    let normalized := path.map fun c => if c == '/' then '\\' else c
    if normalized.startsWith "\\" && !normalized.startsWith "\\\\" then
      throw s!"refusing Windows drive-relative build output path: {path}"
    match normalized.toList with
    | drive :: ':' :: rest =>
        if drive.isAlpha && rest.head? != some '\\' then
          throw s!"refusing Windows drive-relative build output path: {path}"
    | _ => pure ()

/-- Split an absolute path into its platform root (preserving POSIX `/`, Windows
drive roots `C:\`, and Windows UNC roots `\\server\share`) and its remaining
non-empty, non-`.` path segments. -/
def splitAbsolutePathRoot (path : String) (isWin : Bool := System.Platform.isWindows) :
    String × Array String :=
  let sep : Char := if isWin then '\\' else '/'
  let normalized :=
    if isWin then path.map fun c => if c == '/' then '\\' else c else path
  let cleanSegs (rest : List String) : Array String :=
    (rest.filter fun (s : String) => !s.isEmpty && s != ".").toArray
  if isWin && normalized.startsWith "\\\\" then
    let parts := (normalized.drop 2).toString.splitOn "\\" |>.filter (!·.isEmpty)
    match parts with
    | server :: share :: rest => (s!"\\\\{server}\\{share}", cleanSegs rest)
    | _ => ("\\\\", cleanSegs parts)
  else if isWin then
    match normalized.toList with
    | drive :: ':' :: '\\' :: rest =>
        if drive.isAlpha then
          (s!"{drive.toUpper}:\\", cleanSegs ((String.ofList rest).splitOn "\\"))
        else
          (sep.toString, cleanSegs (normalized.splitOn sep.toString))
    | _ =>
        (sep.toString, cleanSegs (normalized.splitOn sep.toString))
  else
    let rest := normalized.splitOn sep.toString
    (sep.toString, cleanSegs rest)

/-- Resolve `outputDir` to a single canonical path left-to-right: validates
platform path syntax, resolves existing prefixes and symlinks via `realPath`,
collapses `..` across non-existing tails against the resolved prefix, rejects
dangling symlinks, and propagates permission errors. Callers must use this
resolved path consistently for locking and publication. -/
def resolveCanonicalOutputPath (outputDir : FilePath) : IO FilePath := do
  IO.ofExcept (validateOutputPathSyntax outputDir.toString)
  let cwd ← IO.currentDir
  let raw := if outputDir.isAbsolute then outputDir else cwd / outputDir
  let (rootStr, segs) := splitAbsolutePathRoot raw.toString
  let mut resolved ←
    match ← symlinkMetadataIfExists (FilePath.mk rootStr) with
    | some _ =>
        try IO.FS.realPath (FilePath.mk rootStr)
        catch | .noFileOrDirectory .. => pure (FilePath.mk rootStr) | err => throw err
    | none => pure (FilePath.mk rootStr)
  let mut existsSoFar := true
  let mut missingTail : Array String := #[]
  for seg in segs do
    if existsSoFar then
      if seg == ".." then
        resolved ← IO.FS.realPath (joinNormalizedSegment resolved "..")
      else
        let candidate := joinNormalizedSegment resolved seg
        match ← symlinkMetadataIfExists candidate with
        | some entryMeta =>
            try
              resolved ← IO.FS.realPath candidate
            catch
              | .noFileOrDirectory .. =>
                  if entryMeta.type == .symlink then
                    throw <| IO.userError s!"refusing to use dangling symlink in build output path: {candidate}"
                  else
                    existsSoFar := false
                    missingTail := missingTail.push seg
              | err => throw err
        | none =>
            existsSoFar := false
            missingTail := missingTail.push seg
    else
      if seg == ".." then
        if !missingTail.isEmpty then
          missingTail := missingTail.pop
          if missingTail.isEmpty then
            existsSoFar := true
        else
          resolved ← IO.FS.realPath (joinNormalizedSegment resolved "..")
          existsSoFar := true
      else
        missingTail := missingTail.push seg
  return missingTail.foldl (init := resolved) fun acc seg => joinNormalizedSegment acc seg

/-- Check whether a canonical path contains any non-ASCII code point (`>= 128`). -/
private def pathHasNonAscii (path : String) : Bool :=
  path.toList.any (·.val >= 128)

private def canonicalPathKeyOfResolved (canonicalPath : FilePath) : String :=
  let (rootStr, segs) := splitAbsolutePathRoot canonicalPath.toString
  let keyStr := rootStr.toLower ++ "\x00" ++ String.intercalate "\x00" (segs.map String.toLower).toList
  Informal.SHA256.digest keyStr.toUTF8

/-- Compute a case-folded SHA-256 key for `outputDir` after canonicalization.
Used for per-destination lock files (for pure-ASCII paths) and per-invocation
stage names and persistent TeX caches. -/
def canonicalOutputPathKey (outputDir : FilePath) : IO String := do
  return canonicalPathKeyOfResolved (← resolveCanonicalOutputPath outputDir)

private def readProcEffectiveUid? : IO (Option String) := do
  let .ok text ← (IO.FS.readFile "/proc/self/status").toBaseIO | return none
  for line in text.splitOn "\n" do
    if line.startsWith "Uid:" then
      let fields := (((line.drop 4).toString.replace " " "\t").splitOn "\t").filter (!·.isEmpty)
      if let some euid := fields[1]? then
        if !euid.isEmpty && euid.toList.all Char.isDigit then
          return some euid
  return none

private def posixEffectiveUid : IO String := do
  if let some uid ← readProcEffectiveUid? then
    return uid
  match ← (IO.Process.output { cmd := "/usr/bin/id", args := #["-u"] }).toBaseIO with
  | .ok out =>
      let uid := out.stdout.trimAscii.toString
      if out.exitCode == 0 && !uid.isEmpty && uid.toList.all Char.isDigit then
        return uid
      throw <| IO.userError s!"cannot determine numeric user ID for build lock directory (/usr/bin/id -u exited {out.exitCode})"
  | .error err =>
      throw <| IO.userError s!"cannot determine numeric user ID for build lock directory: {err}"

/-- Default shared lock directory outside `<output>`, `.lake/build/`, and
per-shell `TMPDIR` overrides, using one stable per-user identity (numeric
effective UID on POSIX; `LOCALAPPDATA` on Windows) and failing explicitly if
that identity cannot be determined rather than splitting locks across schemes. -/
def defaultBuildLockDir : IO FilePath := do
  if System.Platform.isWindows then
    match ← IO.getEnv "LOCALAPPDATA" with
    | some dir =>
        let trimmed := dir.trimAscii.toString
        if trimmed.isEmpty then
          throw <| IO.userError "LOCALAPPDATA is empty; cannot determine shared build lock directory"
        return FilePath.mk trimmed / "verso-blueprint-vbp-locks"
    | none =>
        throw <| IO.userError "LOCALAPPDATA is not set; cannot determine shared build lock directory"
  else
    let uid ← posixEffectiveUid
    return FilePath.mk "/tmp" / s!"verso-blueprint-vbp-locks-uid-{uid}"

/-- Shared/exclusive barrier lock path under `lockDir` coordinating pure-ASCII
per-destination locks (`exclusive := false`) against non-ASCII destinations
(`exclusive := true`), so cross-boundary Unicode normalization, case-folding,
and default-ignorable aliases (such as `K`/`K`, `site`/`ſite`, `ab`/`a\u200cb`,
or `École`/`école`/`e\u0301cole`) serialize unconditionally both before and
after creation while distinct pure-ASCII destinations run concurrently. -/
def buildNonAsciiBarrierLockPath (lockDir : FilePath) : FilePath :=
  lockDir / "non-ascii-barrier.lock"

/-- Derive the exclusive lock file path under `lockDir` for `outputDir`:
pure-ASCII destinations use `<sha256(lowercase(canonical))>.lock` (paired with a
shared barrier lock), while destinations containing any non-ASCII code point use
the exclusive barrier lock `non-ascii-barrier.lock`. -/
def buildLockPath (lockDir outputDir : FilePath) : IO FilePath := do
  let canonicalPath ← resolveCanonicalOutputPath outputDir
  if pathHasNonAscii canonicalPath.toString then
    return buildNonAsciiBarrierLockPath lockDir
  return lockDir / s!"{canonicalPathKeyOfResolved canonicalPath}.lock"

private def openValidatedLockHandle (lockDir lockPath : FilePath) : IO IO.FS.Handle := do
  if let some dirMeta ← symlinkMetadataIfExists lockDir then
    unless dirMeta.type == .dir do
      throw <| IO.userError s!"refusing to use non-directory build lock dir: {lockDir}"
  IO.FS.createDirAll lockDir
  if let some lockMeta ← symlinkMetadataIfExists lockPath then
    unless lockMeta.type == .file do
      throw <| IO.userError s!"refusing to lock non-regular build lock path: {lockPath}"
  IO.FS.Handle.mk lockPath .append

/-- A generator may synchronously start another build, including on a worker
task. Count actual critical sections across this process. Never hold this mutex
while waiting on a file lock or running user code. -/
private initialize activeWriters : Std.Mutex Nat ← Std.Mutex.new 0

private def withWriter (act : IO α) : IO α := do
  activeWriters.atomically (modify (· + 1))
  try act finally activeWriters.atomically (modify (· - 1))

/-- Take the barrier first. Non-ASCII paths need it exclusively because a
Unicode alias can coincide with an ASCII destination on some filesystems.
ASCII writers share the barrier and lock their own destination exclusively. -/
private def withOutputLocks (lockDir outputDir : FilePath)
    (withLock : IO.FS.Handle → Bool → IO α → IO α) (act : IO α) : IO α := do
  let hold (path : FilePath) (exclusive : Bool) (action : IO α) : IO α := do
    let handle ← openValidatedLockHandle lockDir path
    withLock handle exclusive action
  let barrier := buildNonAsciiBarrierLockPath lockDir
  let target ← buildLockPath lockDir outputDir
  if target == barrier then
    hold barrier true (withWriter act)
  else
    hold barrier false (hold target true (withWriter act))

/-- Return none immediately if another build holds a conflicting lock. -/
def tryWithBuildOutputLock (lockDir outputDir : FilePath) (act : IO α) : IO (Option α) :=
  withOutputLocks lockDir outputDir (act := some <$> act) fun handle exclusive action => do
    unless ← handle.tryLock exclusive do return none
    try action finally let _ ← handle.unlock.toBaseIO

/-- Top-level builds wait for competing writers. A nested build must never
wait on the process or parent that is waiting for it. Even distinct destinations
can conflict on the Unicode barrier. Always acquire the full set of locks. -/
def withBuildOutputLock (lockDir outputDir : FilePath) (act : IO α)
    (parentHoldsLock := false) : IO α := do
  if parentHoldsLock || (← activeWriters.atomically get) != 0 then
    let some result ← tryWithBuildOutputLock lockDir outputDir act
      | throw <| IO.userError s!"Another build holds a conflicting output lock for {outputDir}. Retry separately once that build finishes."
    return result
  withOutputLocks lockDir outputDir (act := act) fun handle exclusive action => do
    handle.lock exclusive
    try action finally let _ ← handle.unlock.toBaseIO

end VersoBlueprint.OutputTransaction
