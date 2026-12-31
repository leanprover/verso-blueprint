/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoBlueprint.Source.Path

public section

/-! Map materialized Lean libraries to their owning packages. Only custom
layouts require inspecting Lake configurations. -/
namespace VersoBlueprint.LakeWorkspace

open Lean System Informal SourcePath

private def sharedLibExtFor (isWindows isOSX : Bool) : String :=
  if isWindows then "dll"
  else if isOSX then "dylib"
  else "so"

private def leanExe (sysroot : FilePath) : FilePath :=
  sysroot / "bin" / "lean" |>.addExtension FilePath.exeExtension

/-- Shared selection between a Lake install co-located with `sysroot` and a
standalone `LAKE_HOME` checkout. Reused by both `LakeLayout` (which avoids
linking `libLake_shared`) and `LakeWorkspace.findLakeInstallForLean`. -/
inductive LakeInstallChoice where
  | colocated (sysroot : FilePath)
  | separate (home : FilePath)
  deriving BEq, Repr

/-- Pure env-precedence rule for resolving a Lake installation relative to a
Lean `sysroot`: explicit `LAKE_HOME` wins (co-located when equal to `sysroot`,
otherwise separate), followed by a co-located `lake` executable or shared
library. -/
def resolveLakeInstallChoice? (sysroot : FilePath) (lakeHome? : Option String)
    (hasColocatedLake hasColocatedSharedLib : Bool) : Option LakeInstallChoice :=
  match lakeHome? with
  | some home =>
      let homePath := FilePath.mk home
      if homePath == sysroot then
        some (.colocated sysroot)
      else
        some (.separate homePath)
  | none =>
      if hasColocatedLake || hasColocatedSharedLib then
        some (.colocated sysroot)
      else
        none

/-- Platform-aware shared-library path matching Lake 4.37.1's `LakeInstall`:
co-located installs ship `libLake_shared.{dll,dylib,so}` (in `bin/` on Windows,
`lib/lean/` on Unix), while a separate `LAKE_HOME` build uses `nameToSharedLib "Lake"`
(`Lake.dll` on Windows, `libLake.{dylib,so}` on Unix). -/
def lakeSharedLibPath (choice : LakeInstallChoice)
    (isWindows : Bool := System.Platform.isWindows)
    (isOSX : Bool := System.Platform.isOSX) : FilePath :=
  let ext := sharedLibExtFor isWindows isOSX
  match choice with
  | .colocated sysroot =>
      if isWindows then
        sysroot / "bin" / "libLake_shared.dll"
      else
        sysroot / "lib" / "lean" / s!"libLake_shared.{ext}"
  | .separate home =>
      let libName := if isWindows then "Lake.dll" else s!"libLake.{ext}"
      home / ".lake" / "build" / "lib" / "lean" / libName

/-!
Lean/Lake toolchain path discovery without importing `Lake.*`, so
`VersoBlueprintAuthoring` never links `libLake_shared`. Uses core
`Lean.findSysroot` and shares `LAKE_HOME` / co-located precedence with
`LakeWorkspace.findLakeInstallForLean` (in `VersoBlueprint/LakeWorkspace.lean`).
-/
def findLeanSysrootWith? (leanSysrootEnv? leanEnv? : Option String)
    (probeSysroot : String → IO (Option FilePath))
    (appDirFallback : BaseIO (Option FilePath)) : BaseIO (Option FilePath) := do
  if let some sysroot := leanSysrootEnv? then
    return some (FilePath.mk sysroot)
  let lean ← match leanEnv? with
    | some lean =>
        if lean.trimAscii.isEmpty then
          return none
        else
          pure lean
    | none => pure "lean"
  if let some sysroot ← (probeSysroot lean).catchExceptions (fun _ => pure none) then
    return some sysroot
  appDirFallback

private def findLeanSysroot? : BaseIO (Option FilePath) := do
  findLeanSysrootWith?
    (← IO.getEnv "LEAN_SYSROOT")
    (← IO.getEnv "LEAN")
    (fun lean => do
      let sysroot ← Lean.findSysroot lean
      return if sysroot.toString.trimAscii.isEmpty then none else some sysroot)
    (do
      if let .ok appDir ← IO.appDir.toBaseIO then
        if let some parent := appDir.parent then
          if ← (leanExe parent).pathExists then
            return some parent
      return none)

private def findLakeSharedLibForSysroot? (sysroot : FilePath) : IO (Option FilePath) := do
  let lakeExe := FilePath.addExtension "lake" FilePath.exeExtension
  let hasColocatedLake ← (sysroot / "bin" / lakeExe).pathExists
  let colocatedLib := lakeSharedLibPath (.colocated sysroot)
  let hasColocatedSharedLib ← colocatedLib.pathExists
  let choice? := resolveLakeInstallChoice? sysroot (← IO.getEnv "LAKE_HOME")
    hasColocatedLake hasColocatedSharedLib
  return choice?.map lakeSharedLibPath

def activeToolchain? : IO (Option (System.FilePath × System.FilePath)) := RuntimeCache.cachedToolchain? do
  let some sysroot ← findLeanSysroot? | return none
  return some (← canonical sysroot, ← canonical (sysroot / "lib" / "lean"))

private def activeToolchainRootForLibDir? (libDir : System.FilePath) : IO (Option System.FilePath) := do
  let some (sysrootCanon, leanLibCanon) ← activeToolchain? | return none
  let libDirCanon ← canonical libDir
  if libDirCanon == leanLibCanon || (relativeWithinRoot? sysrootCanon sysrootCanon libDirCanon).isSome then
    return some sysrootCanon
  return none

/-- Cache the file metadata alongside the result. A new compilation, changed
manifest, or switch between Lean and TOML invalidates the old ownership. -/
private def layoutInputs (root : FilePath) : IO (Array (FilePath × IO.FS.SystemTime × UInt64)) := do
  let mut files := #[root / "lakefile.lean", root / "lakefile.toml", root / "lake-manifest.json"]
  let config := root / ".lake" / "config"
  if ← config.isDir then
    for entry in ← config.readDir do
      unless ← entry.path.isDir do continue
      for file in ← entry.path.readDir do
        if file.path.extension == some "olean" then
          files := files.push file.path
          if entry.fileName == "0" then
            files := files.push (root / file.fileName |>.withExtension "lean")
  let mut inputs := #[]
  for file in files.qsort (·.toString < ·.toString) do
    if let .ok info ← file.metadata.toBaseIO then
      inputs := inputs.push (file, info.modified, info.byteSize)
  return inputs

/-- Lake's configuration evaluator needs the native library at process startup.
Read all uncached workspaces in one invocation, independently of the caller's
Lean search path. Keep diagnostics separate from the result. -/
private def readLayouts (roots : Array FilePath) :
    IO (Array (Array (FilePath × FilePath))) := do
  let some sysroot ← findLeanSysroot? | throw <| IO.userError "Lean installation unavailable"
  let some lakeSharedLib ← findLakeSharedLibForSysroot? sysroot | throw <| IO.userError "Lake installation unavailable"
  IO.FS.withTempDir fun dir => do
    let reader := dir / "ReadConfig.lean"
    let output := dir / "layouts.json"
    IO.FS.writeFile reader (include_str "LakeWorkspace/ReadConfig.lean")
    let result ← IO.Process.output {
      cmd := (leanExe sysroot).toString
      args := #[s!"--load-dynlib={lakeSharedLib}", "--run", reader.toString, output.toString] ++
        roots.map (·.toString)
    }
    unless result.exitCode == 0 do throw <| IO.userError result.stderr
    IO.ofExcept <| (Json.parse (← IO.FS.readFile output)).bind fromJson?

private def libraryDirs (roots : Array FilePath) : IO (Array (FilePath × FilePath)) := do
  let mut dirs := #[]
  let mut pending := #[]
  for root in roots do
    let inputs ← layoutInputs root
    if let some layout ← RuntimeCache.lakeLayout? root then
      if layout.inputs == inputs then
        dirs := dirs ++ layout.directories
        continue
    pending := pending.push (root, inputs)
  if pending.isEmpty then return dirs
  let layouts ← readLayouts (pending.map Prod.fst)
  unless layouts.size == pending.size do throw <| IO.userError "Incomplete Lake layout results"
  for (root, inputs) in pending, directories in layouts do
    let directories ← directories.mapM fun (pkg, lib) => do
      return (← canonical pkg, ← canonical lib)
    RuntimeCache.storeLakeLayout root { inputs, directories }
    dirs := dirs ++ directories
  return dirs

private def isLakeWorkspaceDir (dir : System.FilePath) : IO Bool := do
  pure ((← (dir / "lakefile.toml").pathExists) ||
    (← (dir / "lakefile.lean").pathExists) ||
    (← (dir / ".lake" / "config").isDir))

private def nearestLakeWorkspaceDir? (start : System.FilePath)
    (stopAbove? : Option System.FilePath := none) : IO (Option System.FilePath) := do
  let mut cur ← canonical start
  let stopCanon? ← match stopAbove? with
    | some stop => pure (some (← canonical stop))
    | none => pure none
  while true do
    if let some stopCanon := stopCanon? then
      if cur != stopCanon && (relativeWithinRoot? stopCanon stopCanon cur).isNone then
        return none
    if ← isLakeWorkspaceDir cur then
      return some cur
    if let some stopCanon := stopCanon? then
      if cur == stopCanon then
        return none
    match cur.parent with
    | some parent =>
        if parent == cur then return none
        cur := parent
    | none => return none
  return none

private def findLakePkgForLibDir? (srcPath : Lean.SearchPath) (libDir : FilePath) :
    IO (Option (Option FilePath)) := do
  let lib ← canonical libDir
  let cwd ← canonical (← IO.currentDir)
  let mut roots := #[]
  for dir in cwd :: srcPath do
    if let some root ← nearestLakeWorkspaceDir? dir then
      unless roots.contains root do roots := roots.push root
  if roots.isEmpty then
    if let some root ← nearestLakeWorkspaceDir? lib (some cwd) then roots := #[root]
  -- An unreadable layout cannot establish a unique owner.
  let layouts ← try libraryDirs roots catch _ => return some none
  let mut owner := none
  for (pkg, dir) in layouts do
    if dir == lib then
      if owner.any (· != pkg) then return some none
      owner := some pkg
  return owner.map some

private def stripTrailingPathComponents (path : FilePath) (suffix : List String) :
    Option FilePath := do
  let comps := path.components
  let n := comps.length - suffix.length
  guard (n > 0 && comps.drop n == suffix)
  return System.mkFilePath (comps.take n)

/-- Derive the owning package or toolchain root from an existing `.olean` path, preserving
the three-state distinction: `some (some root)` for a unique verified owner root,
`some none` when ownership is ambiguous across multiple packages sharing a custom Lean
library directory, and `none` when no `.olean` ownership evidence applies. -/
def resolveOwnerFromOLean? (srcPath : Lean.SearchPath) (oleanPath : System.FilePath)
    (moduleName : Name) (includeRawDir : Bool := true) :
    IO (Option (Option System.FilePath)) := do
  let oleanSuffix :=
    (Lean.modToFilePath (System.FilePath.mk "") moduleName "olean").components.filter (!·.isEmpty)
  if oleanSuffix.isEmpty then
    return none
  let some libDir := stripTrailingPathComponents oleanPath oleanSuffix
    | return none
  if let some pkgRoot := stripTrailingPathComponents libDir [".lake", "build", "lib", "lean"] then
    return some (some pkgRoot)
  if let some toolchainRoot ← activeToolchainRootForLibDir? libDir then
    return some (some toolchainRoot)
  match ← findLakePkgForLibDir? srcPath libDir with
  | some pkgRoot? => return some pkgRoot?
  | none =>
      if let some buildRoot := stripTrailingPathComponents libDir ["lib", "lean"] then
        return some (some buildRoot)
      if includeRawDir then
        return some (some libDir)
      return none

end VersoBlueprint.LakeWorkspace
