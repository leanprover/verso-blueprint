/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoManual
public import VersoBlueprint.Macros
public import VersoBlueprint.TeX

public section

namespace Informal.TeX.Cleanup

open Verso

private def insertChunk (items : Array String) (item : String) : Array String :=
  let item := item.trimAscii.toString
  if item.isEmpty || items.contains item then items else items.push item

private def standardMathPackageChecks : List String :=
  Informal.TeX.standardMathPackages.map fun pkg =>
    "\\IfPackageLoadedTF{" ++ pkg ++ "}{}{" ++ Informal.TeX.usePackage pkg ++ "}"

private def blueprintTeXPreambleInsertion (projectPreludeChunks : Array String) : String :=
  let chunks := projectPreludeChunks.foldl insertChunk #[]
  let projectPrelude := Macros.joinChunks chunks
  let packageChecks := if chunks.isEmpty then [] else standardMathPackageChecks
  String.intercalate "\n" <| ["% Blueprint TeX prelude"] ++ packageChecks ++ [
    Informal.TeX.withStandardMathFallbacks projectPrelude,
    "% End Blueprint TeX prelude"]

def insertBeforeFirst (source marker insertion : String) : Option String :=
  match source.splitOn marker with
  | before :: after :: rest =>
      some <| before ++ insertion ++ marker ++ String.intercalate marker (after :: rest)
  | _ => none

private def lineMatches (line marker : String) : Bool :=
  line.trimAscii.toString == marker

private def beginsEnvironment (line env : String) : Bool :=
  let line := line.trimAscii.toString
  let marker := "\\begin{" ++ env ++ "}"
  line == marker || line.startsWith (marker ++ "[")

private def verbatimEndMarker? (line : String) : Option String :=
  if beginsEnvironment line "LeanVerbatim" then
    some "\\end{LeanVerbatim}"
  else if beginsEnvironment line "FileVerbatim" then
    some "\\end{FileVerbatim}"
  else if beginsEnvironment line "verbatim" then
    some "\\end{verbatim}"
  else if beginsEnvironment line "Verbatim" then
    some "\\end{Verbatim}"
  else
    none

private def isWhitespaceLine (line : String) : Bool :=
  line.trimAscii.isEmpty

def trimWhitespaceEdgeLines (lines : List String) : List String :=
  let lines := lines.dropWhile isWhitespaceLine
  (lines.reverse.dropWhile isWhitespaceLine).reverse

private partial def takeThroughLine (marker : String) :
    List String → Option (List String × String × List String)
  | [] => none
  | line :: rest =>
      if lineMatches line marker then
        some ([], line, rest)
      else
        match takeThroughLine marker rest with
        | none => none
        | some (body, endLine, rest) => some (line :: body, endLine, rest)

private partial def stripLineStartDisplayFencesLines : List String → List String
  | [] => []
  | line :: rest =>
      match verbatimEndMarker? line with
      | some endMarker =>
          match takeThroughLine endMarker rest with
          | some (body, endLine, after) =>
              line :: body ++ endLine :: stripLineStartDisplayFencesLines after
          | none =>
              line :: rest
      | none =>
          let line := if line.startsWith "$$" then (line.drop 2).toString else line
          line :: stripLineStartDisplayFencesLines rest

def stripLineStartDisplayFences (source : String) : String :=
  String.intercalate "\n" <| stripLineStartDisplayFencesLines (source.splitOn "\n")

private def compactVerbatimBegin? (line : String) : Option String :=
  if lineMatches line "\\begin{LeanVerbatim}" then
    some "\\end{LeanVerbatim}"
  else if lineMatches line "\\begin{FileVerbatim}" then
    some "\\end{FileVerbatim}"
  else
    none

private partial def compactVerbatimBlocksLines : List String → List String
  | [] => []
  | line :: rest =>
      match compactVerbatimBegin? line with
      | some endMarker =>
          match takeThroughLine endMarker rest with
          | some (body, endLine, after) =>
              line :: trimWhitespaceEdgeLines body ++ endLine :: compactVerbatimBlocksLines after
          | none =>
              line :: compactVerbatimBlocksLines rest
      | none =>
          line :: compactVerbatimBlocksLines rest

def compactVerbatimBlocks (source : String) : String :=
  String.intercalate "\n" <| compactVerbatimBlocksLines (source.splitOn "\n")

private def diagnosticDecorationDefinitionReplacements : List (String × String) := [
  (
    "\\newcommand{\\errorDecorate}[1]{\\coloredwave{errorColor}{#1}}",
    "\\newcommand{\\errorDecorate}[1]{#1}"
  ),
  (
    "\\newcommand{\\infoDecorate}[1]{\\coloredwave{infoColor}{#1}}",
    "\\newcommand{\\infoDecorate}[1]{#1}"
  ),
  (
    "\\newcommand{\\warningDecorate}[1]{\\coloredwave{warningColor}{#1}}",
    "\\newcommand{\\warningDecorate}[1]{#1}"
  )
]

def simplifyDiagnosticDecorations (source : String) : String :=
  diagnosticDecorationDefinitionReplacements.foldl
    (fun source replacement => source.replace replacement.1 replacement.2)
    source

def patchSourceBase (source : String) : String :=
  simplifyDiagnosticDecorations <| compactVerbatimBlocks <| stripLineStartDisplayFences source

private def patchSourceWithPreamble (source insertion : String) : String × Option String :=
  let source := patchSourceBase source
  let insertion := "\n" ++ insertion
  let documentStart := "\n\\begin{document}"
  let updated := match source.splitOn documentStart with
    | preamble :: body :: rest =>
      let preamble := (insertBeforeFirst preamble "\n\\title{" insertion).getD (preamble ++ insertion)
      some (preamble ++ documentStart ++ String.intercalate documentStart (body :: rest))
    | _ => insertBeforeFirst source "\n\\title{" insertion
  match updated with
  | some updated => (updated, none)
  | none => (source, some "marker not found")

def patchSource (source : String) (projectPreludeChunks : Array String := #[]) : String × Option String :=
  patchSourceWithPreamble source (blueprintTeXPreambleInsertion projectPreludeChunks)

def patchFile (cfg : Verso.Genre.Manual.Config)
    (projectPreludeChunks : Array String := #[]) : BuildLogT IO Unit := do
  let texPath := cfg.destination / "tex" / "main.tex"
  unless ← texPath.pathExists do
    return
  let original ← IO.FS.readFile texPath
  let (updated, error?) := patchSource original projectPreludeChunks
  if let some error := error? then
    Verso.reportError s!"Could not insert Blueprint TeX prelude in {texPath}: {error}"
  unless updated == original do
    IO.FS.writeFile texPath updated

end Informal.TeX.Cleanup
