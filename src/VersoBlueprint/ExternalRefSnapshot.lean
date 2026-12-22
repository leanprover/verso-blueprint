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

/-- Build the canonical external declaration snippet store at capture time,
upgrading any snippets recorded inside exported-only `module` chapters
(`bodyHidden = true` or missing `.olean.server` docstrings) from the richer
capture environment while still rejecting genuine cross-module payload conflicts. -/
def refreshCheckedExternalDeclSnippetStore :
    CoreM Informal.DeclSnippet.RenderExternalDeclSnippets := do
  let env ← getEnv
  let groups := (externalDeclSnippetExt.getState env).groups
  let mut payloads : Array (Name × VersoBlueprint.DeclSnippet.ManualDeclPayload) := #[]
  let mut conflicts : Array ExternalDeclSnippetConflict := #[]
  for (decl, buckets) in groups.toArray do
    let isExportedOnly (p : VersoBlueprint.DeclSnippet.ManualDeclPayload) : Bool :=
      p.snippet.bodyHidden || p.snippet.docstring?.isNone
    let maybeRefreshed? : Option VersoBlueprint.DeclSnippet.ManualDeclPayload ←
      if buckets.any (fun (p, _) => isExportedOnly p) then
        match env.find? decl with
        | some cinfo =>
          let doc? ← liftM <| findInternalDocString? env decl
          if !cinfo.isAxiom || doc?.isSome then
            match ← (Informal.DeclSnippet.captureDeclPayload decl cinfo).run' with
            | .ok refreshed => pure (some refreshed)
            | .error _ => pure none
          else pure none
        | none => pure none
      else pure none
    if buckets.size == 1 then
      payloads := payloads.push (decl, maybeRefreshed?.getD buckets[0]!.1)
    else
      let reconciled := match maybeRefreshed? with
        | some refreshed =>
          if buckets.all (fun (p, _) => isExportedOnly p || p == refreshed) then
            some refreshed
          else
            none
        | none => none
      match reconciled with
      | some payload =>
        payloads := payloads.push (decl, payload)
      | none =>
        let reps := buckets.filterMap (fun (_, mods) =>
          (mods.qsort (fun a b => a.toString < b.toString))[0]?)
          |>.qsort (fun a b => a.toString < b.toString)
        if h : reps.size > 1 then
          let anchor := reps[0]
          for idx in [1:reps.size] do
            conflicts := conflicts.push { decl, firstModule := anchor, secondModule := reps[idx]! }
  unless conflicts.isEmpty do
    let sortedConflicts := conflicts.qsort fun a b =>
      if a.decl.toString != b.decl.toString then a.decl.toString < b.decl.toString
      else if a.firstModule.toString != b.firstModule.toString then a.firstModule.toString < b.firstModule.toString
      else a.secondModule.toString < b.secondModule.toString
    let lines := sortedConflicts.map fun conflict =>
      s!"  - {conflict.decl}: differing declaration snippet payload between modules '{conflict.firstModule}' and '{conflict.secondModule}'"
    throwError m!"Conflicting canonical external declaration snippet payloads across imported modules:\n{String.intercalate "\n" lines.toList}"
  match Informal.DeclSnippet.RenderExternalDeclSnippets.ofPayloads payloads with
  | .ok store => return store
  | .error err => throwError m!"Failed to pack external declaration snippet chunks: {err}"

end Informal
