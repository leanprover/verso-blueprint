/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import Std.Data.HashSet
import VersoManual
import VersoBlueprint.Util.SHA256

namespace VersoBlueprint.HtmlRoutes

open Lean
open System

private def isSafeRouteSegment (seg : String) : Bool :=
  !seg.isEmpty &&
  seg != "." &&
  seg != ".." &&
  !seg.contains '/' &&
  !seg.contains '\\' &&
  !seg.contains ':' &&
  !seg.contains '\x00' &&
  !(FilePath.mk seg).isAbsolute

/-- Parse a Verso section route address into its canonical `/seg1/seg2/` form. Rejects non-rooted addresses, `..`, backslashes,
drive-qualified or absolute components, and NUL bytes so raw `xref.json`
strings cannot escape the HTML root or misclassify equivalent routes like
`/./Current-Chapter/`. -/
private def canonicalizeRoute? (address : String) : Option String := Id.run do
  if !address.startsWith "/" || address.contains '\\' || address.contains '\x00' then
    return none
  let mut segments : Array String := #[]
  for rawPart in address.splitOn "/" do
    if rawPart.isEmpty || rawPart == "." then
      continue
    if !isSafeRouteSegment rawPart then
      return none
    segments := segments.push rawPart
  let canonical :=
    if segments.isEmpty then "/"
    else "/" ++ String.intercalate "/" segments.toList ++ "/"
  return some canonical

/-- Current Verso section routes (canonicalized) also cover pages with no
Blueprint previews. Rejects any address that cannot be safely canonicalized. -/
private def currentSectionRoutes (xref : Json) : Except String (Std.HashSet String) := do
  let domain ← xref.getObjVal? Verso.Genre.Manual.sectionDomain.toString
  let contents ← (← domain.getObjVal? "contents").getObj?
  let mut seen : Std.HashSet String := {}
  for (_, targets) in contents.toList do
    for target in ← targets.getArr? do
      let raw ← target.getObjValAs? String "address"
      let some canonical := canonicalizeRoute? raw
        | throw s!"unsafe or invalid Verso section route address: {raw}"
      seen := seen.insert canonical
  return seen

/-- Read symlink metadata for `path`, returning `none` only when the path does
not exist and propagating permission or other I/O errors. -/
def symlinkMetadataIfExists (path : FilePath) : IO (Option IO.FS.Metadata) := do
  try
    return some (← path.symlinkMetadata)
  catch
    | .noFileOrDirectory .. => return none
    | err => throw err

private def findBytesFrom (haystack needle : ByteArray) (start : Nat) : Option Nat := Id.run do
  if needle.isEmpty then return some start
  if haystack.size < start + needle.size then return none
  let first := needle[0]!
  for offset in [start:haystack.size - needle.size + 1] do
    if haystack[offset]? == some first &&
        (haystack.extract offset (offset + needle.size)).data == needle.data then
      return some offset
  return none

/-- Identify a stock Verso manual page from its head and the relative base it
uses to address this site. Recognizes current (`v4.37.0-rc2+` with CSP meta tags),
`v4.37.0-rc1` (`Lean.Html.render`), and previous (`Verso.Output.Html`) stock headers
so obsolete pages left across a toolchain upgrade are still audited. The read is
bounded, including for user HTML. -/
private def hasVersoPageHeader (path : FilePath) (depth : Nat) : IO Bool := do
  let header ← IO.FS.withFile path .read (·.read 4096)
  let relativeRoot := "./" ++ String.join (List.replicate depth "../")
  let variants : Array (String × String × String) := #[
    ("<!DOCTYPE html>\n<html><head>",
     "<script>(function () {\n" ++
      "    const {\n        protocol: proto,\n        host: hostName,\n" ++
      "        pathname: path,\n        search: srch,\n        hash: hsh,\n" ++
      "    } = window.location;",
     s!"<base href=\"{relativeRoot}\"/>"),
    ("<!DOCTYPE html>\n<html><head>",
     "<script>(function(){\n" ++
      "  const {protocol:proto, host:hostName, pathname:path, search:srch, hash:hsh} = window.location;",
     s!"<base href=\"{relativeRoot}\"/>"),
    ("<!DOCTYPE html>\n<html>\n  <head>\n    ",
     "<script>\n      (function(){\n" ++
      "  const {protocol:proto, host:hostName, pathname:path, search:srch, hash:hsh} = window.location;",
     s!"<base href=\"{relativeRoot}\">")
  ]
  for (prefixStr, scriptStr, baseStr) in variants do
    let pfx := prefixStr.toUTF8
    if header.size >= pfx.size && (header.extract 0 pfx.size).data == pfx.data then
      let script := scriptStr.toUTF8
      if let some scriptPos := findBytesFrom header script pfx.size then
        let base := baseStr.toUTF8
        if (findBytesFrom header base (scriptPos + script.size)).isSome then
          return true
  return false

/-- Report known Verso manual pages outside the current section routes under
`htmlRoot`. This audit reads regular index files in `htmlRoot` and leaves the
tree untouched. Artifact-only directories have no Verso cross-reference table. -/
def checkHtmlRoutesInDir (html : FilePath) : IO (Array String) := do
  let .ok rootMeta ← html.symlinkMetadata.toBaseIO | return #[]
  unless rootMeta.type == .dir do return #[]
  let xrefPath := html / "xref.json"
  let .ok metadata ← xrefPath.symlinkMetadata.toBaseIO | return #[]
  unless metadata.type == .file do return #[]
  let .ok routes := Json.parse (← IO.FS.readFile xrefPath) >>= currentSectionRoutes
    | throw <| IO.userError s!"cannot read Verso section routes from {xrefPath}"
  -- A current root entry distinguishes a manual from an unrelated xref table.
  unless routes.contains "/" do return #[]
  let mut pending := #[(html, "/", 0)]
  let mut stale : Array String := #[]
  repeat
    let some (directory, route, depth) := pending.back? | break
    pending := pending.pop
    for entry in ← directory.readDir do
      if depth == 0 && #["-verso-data", "-verso-search"].contains entry.fileName then continue
      let fileType := (← entry.path.symlinkMetadata).type
      if fileType == .dir then
        pending := pending.push (entry.path, route ++ entry.fileName ++ "/", depth + 1)
      else if fileType == .file && entry.fileName == "index.html" &&
          !routes.contains route && route != "/find/" && route != "/search/" then
        if ← hasVersoPageHeader entry.path depth then
          stale := stale.push s!"stale generated HTML route: {route}"
  return stale.qsort (· < ·)

private def ensureParentDir (path : FilePath) : IO Unit := do
  if let some parent := path.parent then
    IO.FS.createDirAll parent

private def writeNewRegularFile (path : FilePath) (content : String) : IO Unit := do
  let handle ← IO.FS.Handle.mk path .writeNew
  handle.putStr content
  handle.flush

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
handoff filenames. -/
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

/-- Environment variable carrying the per-invocation build handoff file
from `vbp build` to the generator process while `vbp build` holds the output
lock. -/
def routeHandoffEnvVar : String := "VBP_ROUTE_HANDOFF_FILE"

/-- Handoff record exchanged between `vbp build` (which holds the output lock
until the full generator process exits) and `blueprintMainCore` (which writes
only to the staging directory). -/
structure RouteHandoff where
  lockedDestination : String
  stagingDirectory : String
  workspaceRoot : String
  deriving Repr, BEq, ToJson, FromJson

def writeRouteHandoff (path : FilePath) (handoff : RouteHandoff) : IO Unit := do
  ensureParentDir path
  if let some fileMeta ← symlinkMetadataIfExists path then
    unless fileMeta.type == .file do
      throw <| IO.userError s!"refusing to overwrite non-regular route handoff file: {path}"
  let pid ← IO.Process.getPID
  let tmp := FilePath.mk s!"{path}.{pid}.tmp"
  if let some tmpMeta ← symlinkMetadataIfExists tmp then
    unless tmpMeta.type == .file do
      throw <| IO.userError s!"refusing to overwrite non-regular temporary route handoff file: {tmp}"
    IO.FS.removeFile tmp
  writeNewRegularFile tmp (toJson handoff).compress
  IO.FS.rename tmp path

def readRouteHandoff (path : FilePath) : IO RouteHandoff := do
  let some fileMeta ← symlinkMetadataIfExists path
    | throw <| IO.userError s!"missing route handoff file: {path}"
  unless fileMeta.type == .file do
    throw <| IO.userError s!"refusing to read non-regular route handoff file: {path}"
  let text ← IO.FS.readFile path
  match Json.parse text >>= fromJson? with
  | .ok handoff => pure handoff
  | .error err =>
      throw <| IO.userError s!"cannot read route handoff from {path}: {err}"

def removeRouteHandoffIfExists (path : FilePath) : IO Unit := do
  let some fileMeta ← symlinkMetadataIfExists path | return ()
  unless fileMeta.type == .file do return ()
  IO.FS.removeFile path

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
  ensureParentDir lockPath
  if let some lockMeta ← symlinkMetadataIfExists lockPath then
    unless lockMeta.type == .file do
      throw <| IO.userError s!"refusing to lock non-regular build lock path: {lockPath}"
  IO.FS.Handle.mk lockPath .append

/-- Acquire OS file lock(s) for `outputDir` under `lockDir` across
generation and publication so concurrent builds
(including first builds before `<output>` exists, case/Unicode aliases such as
`K`/`K`, and builds from multiple workspaces) serialize cleanly without creating
`<output>`. Lock ordering is always `non-ascii-barrier.lock` first, then (for
pure-ASCII destinations) the per-destination lock, so deadlocks cannot occur and
distinct pure-ASCII destinations run concurrently. -/
def withBuildOutputLock (lockDir outputDir : FilePath) (act : IO α) : IO α := do
  let canonicalPath ← resolveCanonicalOutputPath outputDir
  let barrierHandle ← openValidatedLockHandle lockDir (buildNonAsciiBarrierLockPath lockDir)
  if pathHasNonAscii canonicalPath.toString then
    barrierHandle.lock (exclusive := true)
    try
      act
    finally
      let _ ← barrierHandle.unlock.toBaseIO
  else
    barrierHandle.lock (exclusive := false)
    try
      let destLockPath := lockDir / s!"{canonicalPathKeyOfResolved canonicalPath}.lock"
      let destHandle ← openValidatedLockHandle lockDir destLockPath
      destHandle.lock (exclusive := true)
      try
        act
      finally
        let _ ← destHandle.unlock.toBaseIO
    finally
      let _ ← barrierHandle.unlock.toBaseIO

/-- Non-blocking variant of `withBuildOutputLock`; returns `none` immediately if
another build holds a conflicting lock. -/
def tryWithBuildOutputLock (lockDir outputDir : FilePath) (act : IO α) : IO (Option α) := do
  let canonicalPath ← resolveCanonicalOutputPath outputDir
  let barrierHandle ← openValidatedLockHandle lockDir (buildNonAsciiBarrierLockPath lockDir)
  if pathHasNonAscii canonicalPath.toString then
    if !(← barrierHandle.tryLock (exclusive := true)) then
      return none
    try
      some <$> act
    finally
      let _ ← barrierHandle.unlock.toBaseIO
  else
    if !(← barrierHandle.tryLock (exclusive := false)) then
      return none
    try
      let destLockPath := lockDir / s!"{canonicalPathKeyOfResolved canonicalPath}.lock"
      let destHandle ← openValidatedLockHandle lockDir destLockPath
      if !(← destHandle.tryLock (exclusive := true)) then
        return none
      try
        some <$> act
      finally
        let _ ← destHandle.unlock.toBaseIO
    finally
      let _ ← barrierHandle.unlock.toBaseIO

end VersoBlueprint.HtmlRoutes
