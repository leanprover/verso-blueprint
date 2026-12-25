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

/-- Rosetta context and logical request key for an external foreign source excerpt. -/
structure SourceContext where
  context : String
  key : String
deriving BEq, Inhabited, ToJson, FromJson

public meta section
deriving instance Quote for SourceContext
end

/-- Serialized payload for an external foreign-language source excerpt attached
to a Blueprint node via `:::foreign_source`. `target` is stored once; any
`Rosetta.SourceExcerptRequest` is derived on read via `excerptRequest?`. -/
structure ExternalSourceData where
  label : Data.Label
  origin : Name
  language : Name
  displayLanguage : String
  role : Name := `statement
  foldCodeBlock : Bool := false
  target : Rosetta.SourceTarget
  rosetta? : Option SourceContext := none
deriving Inhabited, ToJson, FromJson

public meta section
deriving instance Quote for ExternalSourceData
end

/-- Derive the `Rosetta.SourceExcerptRequest` from `ExternalSourceData`'s single
authoritative `target` and optional `rosetta?` context/key metadata. -/
def ExternalSourceData.excerptRequest? (data : ExternalSourceData) :
    Option Rosetta.SourceExcerptRequest :=
  data.rosetta?.map fun ref => { key := ref.key, context := ref.context, target := data.target }

/-- Short human-readable summary of an external foreign source target for
fallback rendering and panel titles. -/
def ExternalSourceData.targetSummary (data : ExternalSourceData) : String :=
  match data.target with
  | .definition ref _ => ref
  | .symbol name (some container) => s!"{container}.{name}"
  | .symbol name none => name
  | .fileLines path startLine endLine =>
    if startLine == endLine then s!"{path}:{startLine}" else s!"{path}:{startLine}-{endLine}"
  | .file path (some range) =>
    let startLine := range.start.line + 1
    let endLine :=
      if range.end.character == 0 && range.end.line > range.start.line then
        range.end.line
      else
        range.end.line + 1
    if startLine == endLine then s!"{path}:{startLine}" else s!"{path}:{startLine}-{endLine}"
  | .file path none => path

/-- Canonical, tagged encoding of the external source selector and optional
Rosetta context for realization review bindings, distinct from presentation
summaries (`targetSummary`). -/
def ExternalSourceData.bindingPayload (data : ExternalSourceData) : String :=
  (Json.mkObj [
    ("kind", .str "foreign_source"),
    ("target", toJson data.target),
    ("context", match data.rosetta? with
      | some ref => .str ref.context
      | none => .null)
  ]).compress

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

/-- Validate that a Blueprint foreign code or foreign source panel's declared
`language` matches `languageId` for `context`. -/
def checkDeclaredLanguageMatchesProfile (label : Data.Label) (language : Name)
    (context languageId : String) (kindDesc : String := "foreign code block") :
    Except String Unit := do
  unless declaredLanguageMatchesLspId language languageId do
    throw s!"{kindDesc} '{label}' declares language '{language.toString (escape := false)}', which does not match Rosetta profile languageId '{languageId}' for context '{context}'"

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
source excerpt on a Blueprint node. -/
def indexKey (label origin language role : Name) (excerptKey? : Option String := none) : String :=
  match excerptKey? with
  | none =>
    (toJson (Vir.nameKey label, Vir.nameKey origin, Vir.nameKey language, Vir.nameKey role)).compress
  | some key =>
    (toJson (Vir.nameKey label, Vir.nameKey origin, Vir.nameKey language, Vir.nameKey role, key)).compress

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

.bp_foreign_source_body {
  padding: 0.5rem 0.8rem 0.65rem;
  border-top: 1px solid var(--bp-color-border, #e5e7eb);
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

/-- Fallback presentation for an external foreign source directive when no
Rosetta analysis bundle is replayed. -/
def renderExternalSourceFallbackHtml (data : ExternalSourceData) : Verso.Output.Html :=
  Lean.Html.element "pre"
    #[("class", s!"bp_external_decl_stmt hl {data.language} block bp_foreign_code bp_foreign_source_fallback")]
    (Lean.Html.element "code" #[] (Lean.Html.text data.targetSummary))

end Informal.ForeignCode
