/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoRosetta
public meta import VersoRosetta
public meta import VersoBlueprint.Data
public import VersoBlueprint.Data
public import Vir.Package.Name

public section

namespace Informal.ForeignCode

open Lean

def informalForeignCodeDomain : Name := Name.mkSimple "Informal.Block.informalForeignCode"

/-- Serialized payload for a Blueprint foreign-language code panel. -/
structure InlineCodeData where
  label : Data.Label
  origin : Name
  language : Name
  displayLanguage : String
  role : Name := `implementation
  raw : String
  foldCodeBlock : Bool := false
  rosetta? : Option VersoRosetta.PendingRequest := none
deriving Inhabited, ToJson, FromJson

public meta section
deriving instance Quote for InlineCodeData
end

/-- Normalize common foreign language aliases for display and Rosetta `languageId` matching. -/
def canonicalLanguageId (raw : String) : String :=
  match raw.trimAscii.toString.toLower with
  | "rocq" | "coq" => "rocq"
  | "c++" | "cpp" | "cxx" => "cpp"
  | "rs" | "rust" => "rust"
  | "thy" | "isabelle" => "isabelle"
  | other => other

/-- Check whether an authored Blueprint foreign language name matches an LSP
`languageId` (e.g. `` `rocq `` matches `"coq"`, `` `isabelle `` matches `"isabelle"`). -/
def declaredLanguageMatchesLspId (declared : Name) (languageId : String) : Bool :=
  let decl := canonicalLanguageId (declared.toString (escape := false))
  let lsp := canonicalLanguageId languageId
  !decl.isEmpty && !lsp.isEmpty && decl == lsp

/-- Validate that a Blueprint foreign code block's declared `language` matches
`languageId` for `context`. -/
def checkDeclaredLanguageMatchesProfile (label : Data.Label) (language : Name)
    (context languageId : String) : Except String Unit := do
  unless declaredLanguageMatchesLspId language languageId do
    throw s!"foreign code block '{label}' declares language '{language.toString (escape := false)}', which does not match Rosetta profile languageId '{languageId}' for context '{context}'"

/-- Default panel header label for a foreign language name. -/
def defaultDisplayLanguage (raw : String) : String :=
  match canonicalLanguageId raw with
  | "rust" => "Rust"
  | "rocq" => "Rocq"
  | "c" => "C"
  | "cpp" => "C++"
  | "isabelle" => "Isabelle"
  | _ => raw.trimAscii.toString

/-- Unique lossless traversal-index key for a foreign code block on a Blueprint node. -/
def indexKey (label origin language role : Name) : String :=
  (toJson (Vir.nameKey label, Vir.nameKey origin, Vir.nameKey language, Vir.nameKey role)).compress

end Informal.ForeignCode
