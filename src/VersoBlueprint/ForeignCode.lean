/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import VersoRosetta
import VersoBlueprint.Data
import VersoBlueprint.Resolve
import VersoBlueprint.Rust
import Vir.Package.Name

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
deriving Inhabited, ToJson, FromJson, Quote

/-- Serialized payload for an external foreign-language declaration attached to
a Blueprint node (for example `:::isabelle_decl "conditional_true" "HOL.if_True"`). -/
structure ExternalDeclData where
  label : Data.Label
  symbol : String
  origin : Name
  language : Name
  displayLanguage : String
  role : Name := `statement
  foldCodeBlock : Bool := false
  rosetta? : Option VersoRosetta.PendingRequest := none
  /-- Sanitized provenance label populated during offline Rosetta replay
  (for example `"HOL.thy:1149"`), never containing absolute host paths. -/
  resolvedLocation? : Option String := none
  /-- Sanitized diagnostic summary lines populated during offline Rosetta replay
  when symbol resolution produced diagnostics. -/
  diagnostics : Array String := #[]
deriving Inhabited, ToJson, FromJson, Quote

/-- Normalize common foreign language aliases for display and Rosetta `languageId` matching. -/
def canonicalLanguageId (raw : String) : String :=
  match raw.trimAscii.toString.toLower with
  | "rocq" | "coq" => "rocq"
  | "c++" | "cpp" | "cxx" => "cpp"
  | "rs" | "rust" => "rust"
  | "thy" | "isabelle" => "isabelle"
  | other => other

/-- Default panel header label for a foreign language name. -/
def defaultDisplayLanguage (raw : String) : String :=
  match canonicalLanguageId raw with
  | "rust" => "Rust"
  | "rocq" => "Rocq"
  | "c" => "C"
  | "cpp" => "C++"
  | "isabelle" => "Isabelle"
  | _ => raw.trimAscii.toString

/-- Unique lossless traversal-index key for a foreign code block or external
declaration on a Blueprint node. -/
def indexKey (label origin language role : Name) (symbol? : Option String := none) : String :=
  match symbol? with
  | none =>
    (toJson (Vir.nameKey label, Vir.nameKey origin, Vir.nameKey language, Vir.nameKey role)).compress
  | some symbol =>
    (toJson (Vir.nameKey label, Vir.nameKey origin, Vir.nameKey language, Vir.nameKey role, symbol)).compress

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

.bp_foreign_decl_header {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  gap: 0.5rem;
  padding: 0.55rem 0.8rem;
  background: var(--bp-color-surface-muted);
}

.bp_foreign_decl_header p {
  margin: 0;
}

.bp_foreign_decl_symbol {
  font-family: monospace;
  font-weight: 600;
  color: var(--bp-color-text-strong);
}

.bp_foreign_decl_location {
  font-family: monospace;
  font-size: 0.85em;
  color: var(--bp-color-text-muted, #6b7280);
}

.bp_foreign_decl_body {
  padding: 0.5rem 0.8rem 0.65rem;
  border-top: 1px solid var(--bp-color-border, #e5e7eb);
}

.bp_foreign_decl_diagnostics {
  margin: 0.4rem 0 0;
  padding: 0.4rem 0.8rem 0.4rem 1.8rem;
  border-left: 0.2em solid #b91c1c;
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

/-- Fallback presentation for an external foreign declaration when no Rosetta
analysis bundle is replayed. -/
def renderExternalDeclFallbackHtml (data : ExternalDeclData) : Verso.Output.Html :=
  Lean.Html.element "code"
    #[("class", s!"bp_foreign_decl_symbol hl {data.language}")]
    (Lean.Html.text data.symbol)

end Informal.ForeignCode
