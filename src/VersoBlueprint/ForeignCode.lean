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

def isRegularFilePath (path : System.FilePath) : IO Bool := do
  try
    return (← path.metadata).type == .file
  catch _ =>
    return false

/-- Return `true` when `dir` contains a Lake configuration file
(`lakefile.lean` or `lakefile.toml`). -/
def hasLakeConfigFile (dir : System.FilePath) : IO Bool := do
  if ← isRegularFilePath (dir / "lakefile.lean") then
    return true
  isRegularFilePath (dir / "lakefile.toml")

/-- Walk upwards from `dir` (including `dir` itself) to find the nearest
enclosing directory containing a Lake configuration file (`lakefile.lean` or
`lakefile.toml`). -/
partial def nearestLakeConfigDirSelf? (dir : System.FilePath) :
    IO (Option System.FilePath) := do
  let start ← try IO.FS.realPath dir catch _ => pure dir.normalize
  let rec loop (dir? : Option System.FilePath) : IO (Option System.FilePath) := do
    let some d := dir? | return none
    if ← hasLakeConfigFile d then
      return some d
    match d.parent with
    | some parent =>
      if parent == d then return none
      loop (some parent)
    | none => return none
  loop (some start)

/-- Walk upwards from `filePath.parent` to find the nearest enclosing directory
containing a Lake configuration file (`lakefile.lean` or `lakefile.toml`). -/
def nearestLakeConfigDir? (filePath : System.FilePath) :
    IO (Option System.FilePath) := do
  let start ← try IO.FS.realPath filePath catch _ => pure filePath.normalize
  match start.parent with
  | some parent => nearestLakeConfigDirSelf? parent
  | none => return none

/-- A package-owned source directory paired with Lake target module ownership
rules (`roots`, `globs`, and `lean_exe` roots), kept free of `Lake` imports so
`vbp build` and live analysis can pass exact target ownership into core
`VersoBlueprint` replay. -/
structure PackageSourceTarget where
  packageId : String
  dir : String
  /-- Module prefixes matching `root.isPrefixOf mod` (from `lib.roots` and `andSubmodules`). -/
  modulePrefixes : Array Name := #[]
  /-- Proper-submodule prefixes matching `n.isPrefixOf mod && n != mod` (from `submodules`). -/
  submodulePrefixes : Array Name := #[]
  /-- Exact module names matching `n == mod` (from `Glob.one` and `exe.config.root`). -/
  exactModules : Array Name := #[]
  /-- True for the active generator executable selected by `vbp build`,
  disambiguating its exact `(packageId, module)` over colliding libraries. -/
  isActiveTarget : Bool := false
  /-- True for unrestricted package source directories (manual CLI or targetless package). -/
  unrestricted : Bool := false
deriving Inhabited, Repr, BEq, ToJson, FromJson

def PackageSourceTarget.ofDir (packageId : String) (dir : System.FilePath) : PackageSourceTarget :=
  { packageId, dir := dir.toString, unrestricted := true }

def PackageSourceTarget.matchesModule (target : PackageSourceTarget) (mod : Name) : Bool :=
  target.unrestricted ||
    target.modulePrefixes.any (·.isPrefixOf mod) ||
    target.submodulePrefixes.any (fun p => p.isPrefixOf mod && p != mod) ||
    target.exactModules.contains mod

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
