/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import Std.Data.HashSet
import VersoManual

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

end VersoBlueprint.HtmlRoutes
