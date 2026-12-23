/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean

public section

namespace Informal.RosettaReplay

open Lean

def pushUnique [BEq α] (xs : Array α) (x : α) : Array α :=
  if xs.contains x then xs else xs.push x

def canonicalizePath (path : System.FilePath) : IO System.FilePath := do
  try IO.FS.realPath path catch _ => pure path.normalize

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
  let start ← canonicalizePath dir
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
  let start ← canonicalizePath filePath
  match start.parent with
  | some parent => nearestLakeConfigDirSelf? parent
  | none => return none

/-- A package-owned source directory paired with Lake target module ownership
rules (`roots`, `globs`, and `lean_exe` roots), kept free of `Lake` imports so
`vbp build` and live analysis share one representation with core
`VersoBlueprint` replay. -/
structure PackageSourceTarget where
  packageId : String
  dir : String
  /-- Module prefixes matching `root.isPrefixOf mod` (from `lib.roots` gated by `globs`, and `andSubmodules`). -/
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

end Informal.RosettaReplay
