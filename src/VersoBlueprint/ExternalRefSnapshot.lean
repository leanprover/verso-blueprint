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
public meta import VersoBlueprint.ExternalRefSnapshot.Data

public meta section

open Lean

namespace Informal

/-- Register source and presentation information for a native attachment.
Canonical structured declaration snippets are stored once per declaration in
`externalDeclSnippetExt`; current proof inspection belongs to capture. -/
def registerExternalRef (ref : Data.ExternalRef) : Lean.CoreM Data.ExternalRef := do
  let some binding := ref.binding? | return ref
  let canonical := binding.canonical
  -- A public alias can still select a macro-scoped constant. Removing its
  -- scopes here could register an unrelated declaration as proof evidence.
  if canonical.hasMacroScopes then
    throwError m!"External Lean reference '{ref.written}' selects a hidden macro-generated declaration. Pass an explicit declaration name to the macro."
  let env ← getEnv
  match env.find? canonical with
  | none => pure (Data.ExternalRef.missing ref.written ref.origin)
  | some cinfo =>
    unless (Informal.Data.ConstantInfo.externalBlueprintNodeKind? env cinfo .definition).isSome do
      throwError m!"Unsupported external Lean reference '{ref.written}' (canonical '{canonical}') with kind '{Informal.Data.ConstantInfo.blueprintKindText cinfo}'. Only definition-like declarations, theorems, and axiom-like placeholders are currently supported."
    -- At registration even a local declaration has only a known owner.
    -- Capture classifies its location relative to the consuming workspace.
    let ranges? ← findDeclarationRanges? canonical
    let binding : Data.DeclarationBinding := {
      canonical
      range? := ranges?.map (·.range.toLspRange)
      selectionRange? := ranges?.map (·.selectionRange.toLspRange)
      provenance := match ExternalModuleSource.moduleNameForDecl? env canonical with
        | some owner => .outWorkspace owner none
        | none => .unknown
      sourceHref? := none
      provedStatus := none
      kind := Data.DeclarationKind.ofConstantInfo env cinfo
    }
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
    pure { ref with binding? := some { binding with renderError? } }

/-- Checked extraction and deterministic packing of canonical external declaration
snippet chunks for `RenderModel`, static page rendering, widget previews, and
`PreviewManifest`. Plain chapters contribute cached payloads via
`externalDeclSnippetExt`; any remaining declarations referenced only from
`module` files are captured once here in the live environment. -/
def checkedExternalDeclSnippetStore (inventory : NameMap Data.NodeInventory) :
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
      match buckets with
      | #[(payload, _)] => some (decl, payload)
      | _ => none
  let mut seen : Std.HashSet Name := {}
  for (_, node) in inventory do
    for ref in node.externalAssociationSnapshots do
      let some decl := ref.boundName? | continue
      if extState.groups.contains decl || seen.contains decl then continue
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
