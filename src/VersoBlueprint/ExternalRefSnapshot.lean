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
      -- `module` files cannot see imported `.olean.server`/`.olean.private` data;
      -- skip chapter-time snippet capture here so capture computes them once.
      if env.header.isModule || (externalDeclSnippetLookup? env canonical).isSome then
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

/-- Collect ordered, deduplicated canonical names of all present external Lean
references across `nodes`, including declarations whose snippet payload is already
cached in `externalDeclSnippetExt`. -/
def presentExternalCanonicals (nodes : Array Data.NodeInventory) : Array Name := Id.run do
  let mut out : Array Name := #[]
  let mut seen : Std.HashSet Name := {}
  for node in nodes do
    for ref in node.externalAssociationSnapshots do
      if !ref.present then continue
      let canonical := ref.canonical.eraseMacroScopes
      if seen.contains canonical then continue
      seen := seen.insert canonical
      out := out.push canonical
  return out

/-- Checked extraction and deterministic packing of canonical external declaration
snippet chunks for `RenderModel`, static page rendering, widget previews, and
`PreviewManifest`. Plain chapters contribute cached payloads via
`externalDeclSnippetExt`; any remaining declarations referenced only from
`module` files are captured once here in the live environment. -/
def checkedExternalDeclSnippetStore (canonicals : Array Name) :
    CoreM Informal.DeclSnippet.RenderExternalDeclSnippets := do
  let env ← getEnv
  let extState := externalDeclSnippetExt.getState env
  let conflicts := extState.conflicts
  unless conflicts.isEmpty do
    let lines := conflicts.map fun conflict =>
      s!"  - {conflict.decl}: differing declaration snippet payload between modules '{conflict.firstModule}' and '{conflict.secondModule}'"
    throwError m!"Conflicting canonical external declaration snippet payloads across imported modules:\n{String.intercalate "\n" lines.toList}"
  let mut payloads : Array (Name × VersoBlueprint.DeclSnippet.ManualDeclPayload) :=
    extState.groups.toArray.filterMap fun (decl, buckets) =>
      if buckets.size == 1 then some (decl, buckets[0]!.1) else none
  let mut seen : Std.HashSet Name := payloads.foldl (init := {}) fun acc (d, _) =>
    acc.insert d.eraseMacroScopes
  for raw in canonicals do
    let decl := raw.eraseMacroScopes
    if seen.contains decl then continue
    seen := seen.insert decl
    if let some cinfo := env.find? decl then
      match ← (Informal.DeclSnippet.captureDeclPayload decl cinfo).run' with
      | .ok payload => payloads := payloads.push (decl, payload)
      | .error err =>
        logWarning m!"Failed to capture external declaration snippet for '{decl}': {err.message}"
  match Informal.DeclSnippet.RenderExternalDeclSnippets.ofPayloads payloads with
  | .ok store => return store
  | .error err => throwError m!"Failed to pack external declaration snippet chunks: {err}"

end Informal
