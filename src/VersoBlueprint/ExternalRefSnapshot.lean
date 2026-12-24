/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.ExternalRefSnapshot.Data
public meta import Lean
public meta import VersoBlueprint.Data
public meta import VersoBlueprint.DeclSnippet
public meta import VersoBlueprint.ExternalModuleSource
public meta import VersoBlueprint.ExternalRefSnapshot.Data

public meta section

open Lean

namespace Informal

/-- Register source and presentation information for a native attachment.
Canonical structured declaration snippets are stored once per declaration in
`externalDeclSnippetExt`; current proof inspection belongs to capture. -/
def registerExternalRef (opts : Lean.Options) (workspaceRoot : System.FilePath)
    (ref : Data.ExternalRef) : Lean.CoreM Data.ExternalRef := do
  let env ← getEnv
  let canonical := ref.canonical.eraseMacroScopes
  match env.find? canonical with
  | none =>
    pure {
      ref with
      canonical
      present := false
      provedStatus := some .missing
      renderError? := some (.moduleUnavailable canonical)
    }
  | some cinfo =>
    unless (Informal.Data.ConstantInfo.externalBlueprintNodeKind? env cinfo .definition).isSome do
      throwError m!"Unsupported external Lean reference '{ref.written}' (canonical '{canonical}') with kind '{Informal.Data.ConstantInfo.blueprintKindText cinfo}'. Only definition-like declarations, theorems, and axiom-like placeholders are currently supported."
    let ref : Data.ExternalRef := {
      ref with
      canonical
      present := true
      provedStatus := none
      kind := Data.DeclarationKind.ofConstantInfo env cinfo
    }
    let ranges? ← findDeclarationRanges? canonical
    let range? := ranges?.map (·.range.toLspRange)
    let selectionRange? := ranges?.map (·.selectionRange.toLspRange)
    let moduleName? := ExternalModuleSource.moduleNameForDecl? env canonical
    let sourcePath? ←
      match moduleName? with
      | some moduleName =>
          sourcePathForModule? workspaceRoot moduleName (env.getModuleIdxFor? canonical)
            canonical selectionRange?
      | none => pure none
    let provenance ← liftM <| mkProvenance workspaceRoot moduleName? sourcePath?
    let sourceHref? ←
      liftM <| sourceLinkHref? opts workspaceRoot moduleName? sourcePath? range?
    let renderError? ←
      if (externalDeclSnippetLookup? env canonical).isSome then
        pure none
      else do
        match ← (Informal.DeclSnippet.captureDeclPayload canonical cinfo).run' with
        | .ok payload =>
          recordExternalDeclSnippet canonical payload
          pure none
        | .error err =>
          pure (some err)
    pure {
      ref with
      provenance
      range?
      selectionRange?
      sourceHref?
      renderError?
    }

def registerExternalRefAtCurrentDir (opts : Lean.Options)
    (ref : Data.ExternalRef) : Lean.CoreM Data.ExternalRef := do
  registerExternalRef opts (← workspaceRoot) ref

/-- Record chapter references in their authoring environment, deferring proof
inspection to the project capture that can see the selected import view. -/
def registerExternalRefsAtCurrentDir (opts : Lean.Options)
    (refs : Array Data.ExternalRef) : Lean.CoreM (Array Data.ExternalRef) := do
  let root ← workspaceRoot
  refs.mapM fun ref => registerExternalRef opts root ref

end Informal
