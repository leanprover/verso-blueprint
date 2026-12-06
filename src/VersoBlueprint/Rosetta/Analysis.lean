/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import RosettaProverProfiles
import VersoBlueprint.LakeWorkspace
import VersoBlueprint.Rosetta

open Lean
open Verso.Doc
open Verso.Genre (Manual)

namespace Informal.RosettaAnalysis

open Informal.RosettaReplay

private def toPackageSourceTarget (t : VersoBlueprint.LakeWorkspace.WorkspacePackageTarget) :
    Informal.ForeignCode.PackageSourceTarget := {
  packageId := t.packageId
  dir := t.srcDir.toString
  modulePrefixes := t.modulePrefixes
  submodulePrefixes := t.submodulePrefixes
  exactModules := t.exactModules
  isActiveTarget := t.isActiveTarget
  unrestricted := t.unrestricted
}

/-- Build a `VersoRosetta.SourceResolver` for `part` using explicit `srcDirs?`
and `packageSrcDirs?` when provided, or discovering all source directories and
target-scoped package ownership rules from the Lake workspace at
`workspaceRoot?` (defaulting to `IO.currentDir`). -/
def resolveSourceForPart (part : Part Manual)
    (srcDirs? : Option (Array System.FilePath) := none)
    (packageSrcDirs? : Option (Array (String × System.FilePath)) := none)
    (workspaceRoot? : Option System.FilePath := none)
    (model? : Option Informal.RenderModel := none) :
    IO (Except String VersoRosetta.SourceResolver) := do
  match srcDirs?, packageSrcDirs? with
  | some dirs, some pkgDirs =>
    let dirs ← defaultReplaySourceDirs dirs
    (resolveBlueprintModuleSources dirs part (packageSrcDirs := pkgDirs) (model? := model?)).run
  | _, _ =>
    match ← VersoBlueprint.LakeWorkspace.workspaceSourceTargets workspaceRoot? with
    | .ok (wsDirs, wsTargets) =>
      let dirs ← match srcDirs? with
        | some d => defaultReplaySourceDirs d
        | none => pure wsDirs
      match packageSrcDirs? with
      | some pkgDirs =>
        (resolveBlueprintModuleSources dirs part (packageSrcDirs := pkgDirs) (model? := model?)).run
      | none =>
        (resolveBlueprintModuleSources dirs part
          (packageTargets := wsTargets.map toPackageSourceTarget) (model? := model?)).run
    | .error err => return .error err

private def ownerReadWriteRights : IO.FileRight :=
  { user := { read := true, write := true } }

private def ownerDirRights : IO.FileRight :=
  { user := { read := true, write := true, execution := true } }

private def ensureRegularOrAbsentDestination (path : System.FilePath) : IO Unit := do
  let existingMeta? ← match ← path.symlinkMetadata.toBaseIO with
    | .ok fileMeta => pure (some fileMeta)
    | .error (.noFileOrDirectory ..) => pure none
    | .error err => throw err
  if let some fileMeta := existingMeta? then
    unless fileMeta.type == .file do
      throw <| IO.userError s!"refusing to overwrite non-regular Rosetta bundle destination '{path}'"

private def withPrivateStagingDir (parentDir : System.FilePath) (baseName : String)
    (action : System.FilePath → IO α) : IO α := do
  let stagingDir := parentDir / s!".{baseName}.tmp.{← IO.Process.getPID}.{← IO.monoNanosNow}"
  IO.FS.createDirAll parentDir
  IO.FS.createDir stagingDir
  try
    IO.setAccessRights stagingDir ownerDirRights
    action stagingDir
  finally
    try IO.FS.removeDirAll stagingDir catch _ => pure ()

/-- Validate and atomically write a Rosetta analysis `Bundle` as pretty-printed
JSON via a private `0700` staging directory and rename. Rejects symlink and
non-regular-file destinations, publishes owner-only (`0600`) permissions so
existing access restrictions or ACLs are never widened, and leaves any existing
bundle intact if writing fails. Currently Unix-only where owner-only file
permissions are enforced. -/
def saveRosettaBundle (path : System.FilePath) (bundle : Rosetta.Bundle) :
    IO (Except String Unit) := do
  if System.Platform.isWindows then
    return .error "saveRosettaBundle is currently unsupported on Windows (owner-only staging permissions require Unix)"
  let payload ← match bundle.toJsonString with
    | .ok text => pure text
    | .error err => return .error err
  try
    ensureRegularOrAbsentDestination path
    let parentDir := match path.parent with
      | some dir => if dir.toString.isEmpty then System.FilePath.mk "." else dir
      | none => System.FilePath.mk "."
    let baseName := path.fileName.getD "rosetta-bundle.json"
    withPrivateStagingDir parentDir baseName fun stagingDir => do
      let tmpPath := stagingDir / "bundle.json"
      IO.FS.withFile tmpPath .writeNew fun handle => do
        IO.setAccessRights tmpPath ownerReadWriteRights
        handle.putStr payload
        handle.flush
      ensureRegularOrAbsentDestination path
      IO.FS.rename tmpPath path
    return .ok ()
  catch err =>
    return .error (toString err)

private def validateForeignLanguageAgainstProfiles (profiles : Array Rosetta.ContextProfile)
    (label : Informal.Data.Label) (language : Name) (pending : VersoRosetta.PendingRequest) :
    Except String Unit := do
  let matching := profiles.filter (·.key == pending.context)
  match matching.toList with
  | [profile] =>
    unless declaredLanguageMatchesLspId language profile.languageId do
      throw s!"foreign code block '{label}' declares language '{language.toString (escape := false)}', which does not match Rosetta profile languageId '{profile.languageId}' for context '{pending.context}'"
  | _ =>
    throw s!"expected one profile for context {pending.context}"

/-- Collect Rosetta analysis requests from a Manual or Blueprint `Part` and
analyze them with caller-supplied `ContextProfile`s, checking declared foreign
code panel languages against the selected profile `languageId` before starting
any server. -/
def analyzeBlueprintWithRosetta (profiles : Array Rosetta.ContextProfile)
    (part : Part Manual)
    (options : Rosetta.AnalysisOptions := {})
    (srcDirs? : Option (Array System.FilePath) := none)
    (packageSrcDirs? : Option (Array (String × System.FilePath)) := none)
    (workspaceRoot? : Option System.FilePath := none)
    (model? : Option Informal.RenderModel := none) :
    IO (Except String Rosetta.Bundle) := do
  if let some token := options.cancel? then
    if ← token.isCancelled then
      return .error (toString (Rosetta.ClientError.cancelled "analysis"))
  if let .error err := validateForeignBlocks (validateForeignLanguageAgainstProfiles profiles) part model? then
    return .error err
  let resolveSource ← match ← resolveSourceForPart part srcDirs? packageSrcDirs? workspaceRoot? model? with
    | .ok r => pure r
    | .error err => return .error err
  let requests ← match collectRosettaRequests resolveSource part model? with
    | .ok reqs => pure reqs
    | .error err => return .error err
  match ← (Rosetta.analyze profiles requests options).toBaseIO with
  | .ok bundle => return .ok bundle
  | .error err => return .error (toString err)

/-- Collect and analyze Isabelle Rosetta requests from a Manual or Blueprint
`Part` in a single `isabelle vscode_server` session via
`Rosetta.ProverProfiles.analyzeIsabelleRequests`, checking declared Blueprint
foreign languages before starting Isabelle. -/
def analyzeIsabelleBlueprint (part : Part Manual)
    (cfg : Rosetta.ProverProfiles.IsabelleSessionConfig := {})
    (options : Rosetta.AnalysisOptions := {})
    (srcDirs? : Option (Array System.FilePath) := none)
    (packageSrcDirs? : Option (Array (String × System.FilePath)) := none)
    (workspaceRoot? : Option System.FilePath := none)
    (model? : Option Informal.RenderModel := none) :
    IO (Except String Rosetta.Bundle) := do
  if let some token := options.cancel? then
    if ← token.isCancelled then
      return .error (toString (Rosetta.ClientError.cancelled "analysis"))
  let (factCtx, termCtx?) ← match cfg.validateContexts with
    | .ok pair => pure pair
    | .error err => return .error err
  let validateIsabelleForeign (label : Informal.Data.Label) (language : Name)
      (pending : VersoRosetta.PendingRequest) : Except String Unit := do
    if pending.context == factCtx || termCtx? == some pending.context then
      unless declaredLanguageMatchesLspId language "isabelle" do
        throw s!"foreign code block '{label}' declares language '{language.toString (escape := false)}', which does not match Rosetta profile languageId 'isabelle' for context '{pending.context}'"
  if let .error err := validateForeignBlocks validateIsabelleForeign part model? then
    return .error err
  let resolveSource ← match ← resolveSourceForPart part srcDirs? packageSrcDirs? workspaceRoot? model? with
    | .ok r => pure r
    | .error err => return .error err
  let requests ← match collectRosettaRequests resolveSource part model? with
    | .ok reqs => pure reqs
    | .error err => return .error err
  match ← (Rosetta.ProverProfiles.analyzeIsabelleRequests requests cfg options workspaceRoot?).toBaseIO with
  | .ok bundle => return .ok bundle
  | .error err => return .error (toString err)

end Informal.RosettaAnalysis
