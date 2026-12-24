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
public import VersoBlueprint.Resolve
public import VersoBlueprint.Rust
public import Vir.Package.Name

public section

namespace Informal.ForeignCode

open Lean
open Verso.Output.Html

def informalForeignCodeDomain : Name := Resolve.informalForeignCodeDomainName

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

def css : String :=
  Informal.Rust.css ++ r##"

.bp_foreign_code {
  color: var(--bp-color-text-strong);
  background: var(--bp-color-surface-muted);
}

.bp_code_panel .lsp-panel {
  margin-block: 0;
}

.bp_code_panel .lsp-panel pre {
  margin: 0;
  background: var(--bp-color-surface-muted);
}
"##

/-- Fallback syntax presentation when no Rosetta analysis bundle is replayed. -/
def renderFallbackHtml (data : InlineCodeData) : Verso.Output.Html :=
  if data.language == `rust then
    Informal.Rust.highlightHtml data.raw
  else
    Lean.Html.element "pre"
      #[("class", s!"bp_external_decl_stmt hl {data.language} block bp_foreign_code")]
      (Lean.Html.element "code" #[] (Lean.Html.text data.raw))

end Informal.ForeignCode
