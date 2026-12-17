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

/-- Parse a Verso section route address into safe relative path segments and its
canonical `/seg1/seg2/` form. Rejects non-rooted addresses, `..`, backslashes,
drive-qualified or absolute components, and NUL bytes so raw `xref.json`
strings cannot escape the HTML root or misclassify equivalent routes like
`/./Current-Chapter/`. -/
private def canonicalizeRoute? (address : String) : Option (Array String × String) := Id.run do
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
  return some (segments, canonical)

/-- Current Verso section routes (canonicalized) also cover pages with no
Blueprint previews. Rejects any address that cannot be safely canonicalized. -/
private def currentSectionRouteEntries (xref : Json) : Except String (Array (Array String × String)) := do
  let domain ← xref.getObjVal? Verso.Genre.Manual.sectionDomain.toString
  let contents ← (← domain.getObjVal? "contents").getObj?
  let mut seen : Std.HashSet String := {}
  let mut entries : Array (Array String × String) := #[]
  for (_, targets) in contents.toList do
    for target in ← targets.getArr? do
      let raw ← target.getObjValAs? String "address"
      let some (segments, canonical) := canonicalizeRoute? raw
        | throw s!"unsafe or invalid Verso section route address: {raw}"
      unless seen.contains canonical do
        seen := seen.insert canonical
        entries := entries.push (segments, canonical)
  return entries

private def currentSectionRoutes (xref : Json) : Except String (Std.HashSet String) := do
  let entries ← currentSectionRouteEntries xref
  return entries.foldl (init := {}) fun acc (_, canonical) => acc.insert canonical

/-- Read symlink metadata for `path`, returning `none` only when the path does
not exist and propagating permission or other I/O errors. -/
def symlinkMetadataIfExists (path : FilePath) : IO (Option IO.FS.Metadata) := do
  try
    return some (← path.symlinkMetadata)
  catch
    | .noFileOrDirectory .. => return none
    | err => throw err

/-- Walk `segments` from `htmlRoot`, verifying that every segment is a safe
relative component and that `htmlRoot` and every intermediate directory are
real directories (never symlinks). Missing paths return `none`; permission and
other I/O errors propagate. -/
private def resolveContainedDir? (htmlRoot : FilePath) (segments : Array String) :
    IO (Option FilePath) := do
  if segments.any (!isSafeRouteSegment ·) then return none
  let some rootMeta ← symlinkMetadataIfExists htmlRoot | return none
  unless rootMeta.type == .dir do return none
  let mut current := htmlRoot
  for seg in segments do
    current := current / seg
    let some segMeta ← symlinkMetadataIfExists current | return none
    unless segMeta.type == .dir do return none
  return some current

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

/-- Verified stock Verso page owned by a previous successful multi-page build. -/
structure OwnedHtmlRoute where
  route : String
  segments : Array String
  byteSize : UInt64
  modifiedSec : Int
  modifiedNsec : UInt32
  contentSha256 : String
  deriving Repr, BEq

instance : ToJson OwnedHtmlRoute where
  toJson item := Json.mkObj [
    ("route", toJson item.route),
    ("segments", toJson item.segments),
    ("byteSize", toJson item.byteSize.toNat),
    ("modifiedSec", toJson item.modifiedSec),
    ("modifiedNsec", toJson item.modifiedNsec.toNat),
    ("contentSha256", toJson item.contentSha256)
  ]

instance : FromJson OwnedHtmlRoute where
  fromJson? json := do
    let route ← json.getObjValAs? String "route"
    let segments ← json.getObjValAs? (Array String) "segments"
    let some (canonSegments, canonRoute) := canonicalizeRoute? route
      | throw s!"invalid owned HTML route: {route}"
    unless canonRoute == route && canonSegments == segments &&
        !segments.isEmpty && route != "/find/" && route != "/search/" do
      throw s!"non-canonical or reserved owned HTML route: {route}"
    let byteSizeNat ← json.getObjValAs? Nat "byteSize"
    let modifiedSec ← json.getObjValAs? Int "modifiedSec"
    let modifiedNsecNat ← json.getObjValAs? Nat "modifiedNsec"
    unless byteSizeNat <= UInt64.size - 1 && modifiedNsecNat <= UInt32.size - 1 do
      throw s!"out-of-range metadata in owned HTML route: {route}"
    let contentSha256 ← json.getObjValAs? String "contentSha256"
    return {
      route, segments
      byteSize := byteSizeNat.toUInt64
      modifiedSec
      modifiedNsec := modifiedNsecNat.toUInt32
      contentSha256
    }

/-- Committed post-build ownership receipt listing verified stock Verso section
pages written by the last successful multi-page HTML build for an output
directory. Stored inside `<output>` only after multi-page HTML emission succeeds
so failed, rejected, single-page, or deferred builds never create `<output>` or
adopt unverified routes, and retries across `lake clean` or multiple workspaces
always see the same committed baseline. -/
def committedOwnedRoutesFilename : String := ".vbp-owned-html-routes.json"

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

/-- Snapshot the verified stock Verso `index.html` pages currently listed in
`htmlRoot / "xref.json"` for the current multi-page build. Fresh builds
(missing `htmlRoot` or `xref.json`) and symlinked HTML roots return `#[]`. -/
def snapshotOwnedHtmlRoutes (htmlRoot : FilePath) : IO (Array OwnedHtmlRoute) := do
  let some rootMeta ← symlinkMetadataIfExists htmlRoot | return #[]
  unless rootMeta.type == .dir do return #[]
  let xrefPath := htmlRoot / "xref.json"
  let some xrefMeta ← symlinkMetadataIfExists xrefPath | return #[]
  unless xrefMeta.type == .file do return #[]
  let .ok entries := Json.parse (← IO.FS.readFile xrefPath) >>= currentSectionRouteEntries
    | throw <| IO.userError s!"cannot read Verso section routes from {xrefPath}"
  unless entries.any (·.2 == "/") do return #[]
  let mut owned : Array OwnedHtmlRoute := #[]
  for (segments, route) in entries do
    if segments.isEmpty || route == "/find/" || route == "/search/" then continue
    let some dir ← resolveContainedDir? htmlRoot segments | continue
    let indexPath := dir / "index.html"
    let some fileMeta ← symlinkMetadataIfExists indexPath | continue
    unless fileMeta.type == .file do continue
    if ← hasVersoPageHeader indexPath segments.size then
      let bytes ← IO.FS.readBinFile indexPath
      owned := owned.push {
        route, segments
        byteSize := fileMeta.byteSize
        modifiedSec := fileMeta.modified.sec
        modifiedNsec := fileMeta.modified.nsec
        contentSha256 := Informal.SHA256.digest bytes
      }
  return owned.qsort (·.route < ·.route)

/-- Compare the new xref with verified files in the last published tree without
modifying either. A missing section table leaves the old receipt in force. -/
private def retiredHtmlRoutes?
    (htmlRoot newRoot : FilePath) (previous : Array OwnedHtmlRoute) :
    IO (Option (Array OwnedHtmlRoute)) := do
  if previous.isEmpty then return some #[]
  let some rootMeta ← symlinkMetadataIfExists newRoot | return none
  unless rootMeta.type == .dir do return none
  let xrefPath := newRoot / "xref.json"
  let some xrefMeta ← symlinkMetadataIfExists xrefPath | return none
  unless xrefMeta.type == .file do return none
  let .ok currentRoutes := Json.parse (← IO.FS.readFile xrefPath) >>= currentSectionRoutes
    | throw <| IO.userError s!"cannot read Verso section routes from {xrefPath}"
  unless currentRoutes.contains "/" do return none
  let retired := previous.filter fun item => !currentRoutes.contains item.route
  let deepestFirst := retired.qsort fun a b =>
    a.segments.size > b.segments.size || (a.segments.size == b.segments.size && a.route < b.route)
  let mut verified : Array OwnedHtmlRoute := #[]
  for item in deepestFirst do
    let some dir ← resolveContainedDir? htmlRoot item.segments | continue
    let indexPath := dir / "index.html"
    let some fileMeta ← symlinkMetadataIfExists indexPath | continue
    unless fileMeta.type == .file do continue
    unless fileMeta.byteSize == item.byteSize &&
        fileMeta.modified.sec == item.modifiedSec &&
        fileMeta.modified.nsec == item.modifiedNsec do continue
    let bytes ← IO.FS.readBinFile indexPath
    unless Informal.SHA256.digest bytes == item.contentSha256 do continue
    verified := verified.push item
  return some verified

private def pruneRetiredHtmlRoutesCore
    (htmlRoot : FilePath) (previous : Array OwnedHtmlRoute) : IO (Option (Array String)) := do
  let some retired ← retiredHtmlRoutes? htmlRoot htmlRoot previous | return none
  let mut pruned := #[]
  for item in retired do
    let indexPath := item.segments.foldl (· / ·) htmlRoot / "index.html"
    IO.FS.removeFile indexPath
    pruned := pruned.push item.route
    let mut remaining := item.segments.size
    while remaining > 0 do
      let some ancestorDir ← resolveContainedDir? htmlRoot (item.segments.extract 0 remaining) | break
      let .ok entries ← ancestorDir.readDir.toBaseIO | break
      if !entries.isEmpty then break
      let .ok () ← (IO.FS.removeDir ancestorDir).toBaseIO | break
      remaining := remaining - 1
  return some (pruned.qsort (· < ·))

/-- Remove only verified previous-build Verso `index.html` pages that were
retired by the current build, returning the pruned canonical routes. -/
def pruneRetiredHtmlRoutes (htmlRoot : FilePath) (previous : Array OwnedHtmlRoute) : IO (Array String) := do
  return (← pruneRetiredHtmlRoutesCore htmlRoot previous).getD #[]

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
resolved path consistently for locking, receipt lookup, generation, and commit. -/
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

/-- Environment variable carrying the per-invocation route-emission handoff file
from `vbp build` to the generator process while `vbp build` holds the output
lock. -/
def routeHandoffEnvVar : String := "VBP_ROUTE_HANDOFF_FILE"

/-- Handoff record exchanged between `vbp build` (which holds the output lock
until the full generator process exits) and `blueprintMainCore` (which knows
whether multi-page HTML emission succeeded). -/
structure RouteHandoff where
  lockedDestination : String
  stagingDirectory : String
  emittedMultiHtml : Bool := false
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

/-- Acquire OS file lock(s) for `outputDir` under `lockDir` across receipt load,
generation, retired-route pruning, and receipt commit so concurrent builds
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

/-- Read the committed ownership receipt written by the last successful
multi-page build inside `outputDir`. Returns `#[]` when no receipt exists yet
(without creating `outputDir` or adopting routes from unverified `xref.json`). -/
def loadCommittedOwnedHtmlRoutes (outputDir : FilePath) : IO (Array OwnedHtmlRoute) := do
  let path := outputDir / committedOwnedRoutesFilename
  let some fileMeta ← symlinkMetadataIfExists path | return #[]
  unless fileMeta.type == .file do
    throw <| IO.userError s!"refusing to read non-regular owned HTML route receipt: {path}"
  let text ← IO.FS.readFile path
  match Json.parse text >>= fromJson? with
  | .ok routes => pure routes
  | .error err =>
      throw <| IO.userError s!"cannot read owned HTML routes from {path}: {err}"

private def saveCommittedOwnedHtmlRoutes (outputDir : FilePath) (routes : Array OwnedHtmlRoute) : IO Unit := do
  IO.FS.createDirAll outputDir
  let target := outputDir / committedOwnedRoutesFilename
  if let some fileMeta ← symlinkMetadataIfExists target then
    unless fileMeta.type == .file do
      throw <| IO.userError s!"refusing to overwrite non-regular owned HTML route receipt: {target}"
  let pid ← IO.Process.getPID
  let tmp := FilePath.mk s!"{target}.{pid}.tmp"
  if let some tmpMeta ← symlinkMetadataIfExists tmp then
    unless tmpMeta.type == .file do
      throw <| IO.userError s!"refusing to overwrite non-regular temporary route receipt: {tmp}"
    IO.FS.removeFile tmp
  writeNewRegularFile tmp (toJson routes).compress
  IO.FS.rename tmp target

/-- Prepare the receipt beside the staged HTML. The publisher retires the returned
paths together with the rest of the build, including a now-empty receipt. -/
def stageHtmlRoutes (destination stage : FilePath) : IO (Array FilePath) := do
  let previous ← loadCommittedOwnedHtmlRoutes destination
  let some retired ← retiredHtmlRoutes? (destination / "html-multi") (stage / "html-multi") previous
    | throw <| IO.userError "cannot publish multi-page HTML without a root section table"
  let current ← snapshotOwnedHtmlRoutes (stage / "html-multi")
  let paths := retired.map fun item =>
    item.segments.foldl (· / ·) (FilePath.mk "html-multi") / "index.html"
  if current.isEmpty then
    return paths.push ⟨committedOwnedRoutesFilename⟩
  saveCommittedOwnedHtmlRoutes stage current
  return paths

private def removeCommittedOwnedHtmlRoutesIfExists (outputDir : FilePath) : IO Unit := do
  let target := outputDir / committedOwnedRoutesFilename
  let some fileMeta ← symlinkMetadataIfExists target | return ()
  unless fileMeta.type == .file do
    throw <| IO.userError s!"refusing to remove non-regular owned HTML route receipt: {target}"
  IO.FS.removeFile target

/-- Prune retired routes from `previous` after a successful multi-page HTML
build, then commit the new build's verified owned HTML routes to
`<output>/.vbp-owned-html-routes.json` (or remove any stale receipt when the
new build has no owned sub-routes). If route comparison skips (missing
`xref.json` or missing root `/`) or fails, the prior committed receipt is
preserved untouched for retry. -/
def commitRetiredAndOwnedHtmlRoutes
    (outputDir htmlRoot : FilePath) (previous : Array OwnedHtmlRoute) : IO (Array String) := do
  match ← pruneRetiredHtmlRoutesCore htmlRoot previous with
  | some pruned =>
      let current ← snapshotOwnedHtmlRoutes htmlRoot
      if current.isEmpty then
        removeCommittedOwnedHtmlRoutesIfExists outputDir
      else
        saveCommittedOwnedHtmlRoutes outputDir current
      return pruned
  | none =>
      return #[]

end VersoBlueprint.HtmlRoutes
