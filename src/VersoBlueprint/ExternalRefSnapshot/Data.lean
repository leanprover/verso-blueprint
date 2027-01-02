/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoBlueprint.Data
public import VersoBlueprint.ProvedStatus
public import VersoBlueprint.ExternalDeclRender
public import VersoBlueprint.DeclSnippet
public import VersoBlueprint.ExternalModuleSource
public import VersoBlueprint.Git
public import VersoBlueprint.Source.Resolution

public section

namespace Informal

open Lean

/--
Template used to build source links for external declarations.
Supported placeholders are: path, relpath, repoRelpath, module, line, column, endLine, endColumn.

Empty template uses automatic GitHub source link generation when the source file
belongs to a Git checkout with a GitHub `origin` remote.
-/
register_option verso.blueprint.externalCode.sourceLinkTemplate : String := {
  defValue := ""
  descr := "Template for external declaration source links ({path},{relpath},{repoRelpath},{module},{line},{column},{endLine},{endColumn}); empty uses automatic GitHub links when available"
}

private def externalSourceLinkTemplate (opts : Lean.Options) : String :=
  opts.get
    verso.blueprint.externalCode.sourceLinkTemplate.name
    verso.blueprint.externalCode.sourceLinkTemplate.defValue

private def instantiateSourceLinkTemplate (template : String) (vars : Array (String × String)) : String :=
  vars.foldl (init := template) fun acc kv =>
    acc.replace ("{" ++ kv.1 ++ "}") kv.2

private def sourceLineFragment? (range? : Option Lean.Lsp.Range) : Option String := do
  let range ← range?
  let startLine := range.start.line + 1
  let endLine := range.end.line + 1
  if endLine > startLine then
    some s!"#L{startLine}-L{endLine}"
  else
    some s!"#L{startLine}"

private def gitRootForSource? (sourcePath : System.FilePath) : IO (Option System.FilePath) := do
  let sourceDir := sourcePath.parent.getD sourcePath
  RuntimeCache.cachedGitRoot? sourceDir (Git.toplevelAt? sourceDir)

private def gitHubSourceHref? (workspaceRoot sourcePath : System.FilePath)
    (range? : Option Lean.Lsp.Range) : IO (Option String) := do
  let fragment := sourceLineFragment? range? |>.getD ""
  return (← RuntimeCache.pinnedUrl? (workspaceRoot / sourcePath)).map (· ++ fragment)

def sourceLinkHref? (opts : Lean.Options) (workspaceRoot : System.FilePath)
    (moduleName? : Option Lean.Name) (sourcePath? : Option System.FilePath)
    (range? : Option Lean.Lsp.Range) : IO (Option String) := do
  let some sourcePath := sourcePath? | return none
  let template := (externalSourceLinkTemplate opts).trimAscii.toString
  if template.isEmpty then
    gitHubSourceHref? workspaceRoot sourcePath range?
  else
    let needsRelPath := template.contains "{path}" || template.contains "{relpath}"
    let needsRepoRelPath := template.contains "{repoRelpath}"
    let needsModule := template.contains "{module}"
    if needsModule && moduleName?.isNone then
      return none
    let resolved ← SourcePath.canonical (workspaceRoot / sourcePath)
    let relPath? ← SourcePath.relativizeWorkspacePath? workspaceRoot resolved
    if needsRelPath && relPath?.isNone then return none
    let mut repoRelPath? := relPath?
    if needsRepoRelPath then
      if let some gitRoot ← gitRootForSource? resolved then
        let root ← SourcePath.canonical gitRoot
        repoRelPath? := SourcePath.relativeWithinRoot? root root resolved <|> relPath?
    if needsRepoRelPath && repoRelPath?.isNone then
      return none
    let relPath := relPath?.getD ""
    let repoRelPath := repoRelPath?.getD ""
    let line := (range?.map (fun r => toString (r.start.line + 1))).getD ""
    let column := (range?.map (fun r => toString r.start.character)).getD ""
    let endLine := (range?.map (fun r => toString (r.end.line + 1))).getD ""
    let endColumn := (range?.map (fun r => toString r.end.character)).getD ""
    let href :=
      instantiateSourceLinkTemplate template #[
        ("path", relPath),
        ("relpath", relPath),
        ("repoRelpath", repoRelPath),
        ("module", (moduleName?.map toString).getD ""),
        ("line", line),
        ("column", column),
        ("endLine", endLine),
        ("endColumn", endColumn)
      ]
    let href := href.trimAscii.toString
    if href.isEmpty then pure none else pure (some href)

private def moduleSourcePathText (moduleName : Lean.Name) : String :=
  (toString moduleName).replace "." "/" ++ ".lean"

private def dropFirstPathComponent? (pathText : String) : Option String :=
  match pathText.splitOn "/" with
  | _pkg :: next :: rest => some (String.intercalate "/" (next :: rest))
  | _ => none

private def dropLakePackagesPrefix? (pathText : String) : Option String :=
  match pathText.splitOn ".lake/packages/" with
  | _ :: rest :: _ => dropFirstPathComponent? rest
  | _ => none

private def canonicalCurrentSourcePath? (workspaceRoot : System.FilePath)
    (fileName : String) : IO (Option System.FilePath) := do
  if fileName.isEmpty || fileName.startsWith "<" then
    pure none
  else
    return some (← SourcePath.canonical (workspaceRoot / fileName))

private abbrev EnvLookup := StateT Environment IO

private instance : MonadEnv EnvLookup where
  getEnv := get
  modifyEnv := modify

private structure ModuleSources where
  env : Environment
  workspaceRoot : System.FilePath
  currentSourcePath? : Option System.FilePath
  lakeSources? : Option SourceResolution.LakeSources

private def ModuleSources.resolve? (sources : ModuleSources) (moduleName canonical : Name) :
    IO (Option System.FilePath) := do
  unless ExternalModuleSource.moduleNameForDecl? sources.env canonical == some moduleName do
    return none
  if (sources.env.getModuleIdxFor? canonical).isNone then
    return if sources.env.contains canonical then sources.currentSourcePath? else none
  SourceResolution.resolve? sources.lakeSources? sources.workspaceRoot moduleName

/-- The package a declaration comes from: its `.lake/packages` directory, "Lean core" for the
toolchain's own modules, and "source" for this project. -/
private def externalDeclOriginFromParts (inWorkspace : Bool) (moduleName? : Option Lean.Name)
    (sourcePath? : Option String) : String :=
  let package? := sourcePath?.bind fun path =>
    match path.splitOn ".lake/packages/" with
    | _ :: rest :: _ => (rest.splitOn "/").head?
    | _ => none
  match package? with
  | some package => package
  | none =>
    let root := (moduleName?.map (·.getRoot)).getD .anonymous
    if [`Init, `Std, `Lean, `Lake].contains root then "Lean core"
    else if inWorkspace then "source"
    else if root.isAnonymous then "source" else root.toString

/-- Derive header origin display metadata purely from an `ExternalRef`'s captured
provenance and project-resolved `sourceHref?`. -/
def externalDeclHeaderOriginOfRef? (ref : Data.ExternalRef) :
    Option VersoBlueprint.DeclSnippet.DeclHeaderOrigin :=
  if !ref.present then
    none
  else
    match ref.provenance with
    | .unknown => none
    | .inWorkspace moduleName sourcePath =>
      let text :=
        match dropLakePackagesPrefix? sourcePath with
        | some path => path
        | none => moduleSourcePathText moduleName
      some {
        origin := externalDeclOriginFromParts true (some moduleName) (some sourcePath)
        text
        href? := ref.sourceHref?
      }
    | .outWorkspace moduleName sourcePath? =>
      let text :=
        match sourcePath?.bind dropLakePackagesPrefix? with
        | some path => path
        | none => moduleSourcePathText moduleName
      some {
        origin := externalDeclOriginFromParts false (some moduleName) sourcePath?
        text
        href? := ref.sourceHref?
      }

private def mkProvenance (workspaceRoot : System.FilePath)
    (moduleName : Name) (sourcePath? : Option System.FilePath) :
    IO Data.ExternalDeclProvenance := do
  let some sourcePath := sourcePath? | return .outWorkspace moduleName none
  let some relPath ← SourcePath.relativizeWorkspacePath? workspaceRoot sourcePath
    | return .outWorkspace moduleName (← SourceResolution.toolchainSourcePath? moduleName sourcePath)
  if !relPath.startsWith "../" && relPath != ".." && !relPath.startsWith ".lake/packages/" then
    return .inWorkspace moduleName relPath
  else
    return .outWorkspace moduleName (some relPath)

private structure SourceRequest where
  canonical : Name
  range? : Option Lean.Lsp.Range
  owner? : Option Name
deriving BEq, Hashable

private def ModuleSources.finalize (sources : ModuleSources) (opts : Options)
    (request : SourceRequest) : IO (Data.ExternalDeclProvenance × Option String) := do
  let some owner := request.owner? | return (.unknown, none)
  let path? ← sources.resolve? owner request.canonical
  let provenance ← mkProvenance sources.workspaceRoot owner path?
  let href? ← sourceLinkHref? opts sources.workspaceRoot owner path? request.range?
  return (provenance, href?)

abbrev ExternalRefRefresher := Data.ExternalRef → IO Data.ExternalRef

/-- Bind one capture's options, environment and source caches. A declaration's
live ranges depend only on its name. Provenance and links also depend on the
reference's recorded origin and any ranges we have to retain. -/
def makeExternalRefRefresher (opts : Lean.Options) (workspaceRoot : System.FilePath)
    (lakeSources? : Option SourceResolution.LakeSources) : CoreM ExternalRefRefresher := do
  let sources : ModuleSources := {
    env := ← getEnv, workspaceRoot, lakeSources?
    currentSourcePath? := ← canonicalCurrentSourcePath? workspaceRoot (← Lean.getFileName)
  }
  let ranges ← IO.mkRef ({} : Std.HashMap Lean.Name (Option Lean.DeclarationRanges))
  let links ← IO.mkRef ({} : Std.HashMap SourceRequest (Data.ExternalDeclProvenance × Option String))
  return fun ref => do
    let some binding := ref.binding? | return ref
    let canonical := binding.canonical
    let ranges? ← match (← ranges.get)[canonical]? with
      | some cached => pure cached
      | none =>
        let live ← (findDeclarationRanges? (m := EnvLookup) canonical).run' sources.env
        ranges.modify (·.insert canonical live)
        pure live
    let range? := ranges?.map (·.range.toLspRange) <|> ref.range?
    let selectionRange? := ranges?.map (·.selectionRange.toLspRange) <|> ref.selectionRange?
    let request : SourceRequest := { canonical, range?, owner? := ref.provenance.moduleName? }
    let (provenance, sourceHref?) ← match (← links.get)[request]? with
      | some cached => pure cached
      | none =>
        let resolved ← sources.finalize opts request
        links.modify (·.insert request resolved)
        pure resolved
    return { ref with binding? := some { binding with range?, selectionRange?, provenance, sourceHref? } }

structure ExternalDeclSnippetConflict where
  decl : Name
  firstModule : Name
  secondModule : Name
deriving Repr, Inhabited, DecidableEq

private def insertCanonicalDeclBucket [BEq α]
    (groups : NameMap (Array (α × Array Name))) (decl moduleName : Name) (payload : α) :
    NameMap (Array (α × Array Name)) := Id.run do
  let decl := decl.eraseMacroScopes
  let buckets := groups.getD decl #[]
  for h : idx in [:buckets.size] do
    let (existing, mods) := buckets[idx]
    if existing == payload then
      let mods := if mods.contains moduleName then mods else mods.push moduleName
      return groups.insert decl (buckets.set idx (existing, mods))
  return groups.insert decl (buckets.push (payload, #[moduleName]))

private def collectCanonicalDeclConflicts
    (groups : NameMap (Array (α × Array Name))) : Array ExternalDeclSnippetConflict := Id.run do
  let mut conflicts : Array ExternalDeclSnippetConflict := #[]
  for (decl, buckets) in groups.toArray do
    if buckets.size > 1 then
      let reps := buckets.filterMap (fun (_, mods) =>
        (mods.qsort (fun a b => a.toString < b.toString))[0]?)
        |>.qsort (fun a b => a.toString < b.toString)
      if h : reps.size > 1 then
        let anchor := reps[0]
        for idx in [1:reps.size] do
          conflicts := conflicts.push { decl, firstModule := anchor, secondModule := reps[idx]! }
  return conflicts.qsort fun a b =>
    if a.decl.toString != b.decl.toString then a.decl.toString < b.decl.toString
    else if a.firstModule.toString != b.firstModule.toString then a.firstModule.toString < b.firstModule.toString
    else a.secondModule.toString < b.secondModule.toString

structure ExternalDeclSnippetEntry where
  decl : Name
  moduleName : Name
  payload : VersoBlueprint.DeclSnippet.ManualDeclPayload
deriving Inhabited

structure ExternalDeclSnippetState where
  /-- Distinct declaration snippet payloads for each declaration paired with every
  contributing module name, so conflict diagnostics are independent of import order
  even with three or more contributors. -/
  groups : NameMap (Array (VersoBlueprint.DeclSnippet.ManualDeclPayload × Array Name)) := {}
deriving Inhabited

def ExternalDeclSnippetState.insert (state : ExternalDeclSnippetState)
    (entry : ExternalDeclSnippetEntry) : ExternalDeclSnippetState :=
  { state with groups := insertCanonicalDeclBucket state.groups entry.decl entry.moduleName entry.payload }

def ExternalDeclSnippetState.conflicts (state : ExternalDeclSnippetState) :
    Array ExternalDeclSnippetConflict :=
  collectCanonicalDeclConflicts state.groups

initialize externalDeclSnippetExt :
    SimplePersistentEnvExtension ExternalDeclSnippetEntry ExternalDeclSnippetState ←
  registerSimplePersistentEnvExtension {
    name := `Informal.externalDeclSnippetExt
    addEntryFn := ExternalDeclSnippetState.insert
    addImportedFn := fun imported =>
      imported.foldl (init := {}) fun acc modEntries =>
        modEntries.foldl ExternalDeclSnippetState.insert acc
  }

def recordExternalDeclSnippet (decl : Name) (payload : VersoBlueprint.DeclSnippet.ManualDeclPayload) :
    CoreM Unit := do
  let env ← getEnv
  let entry : ExternalDeclSnippetEntry := {
    decl := decl.eraseMacroScopes
    moduleName := env.mainModule
    payload
  }
  modifyEnv fun env => externalDeclSnippetExt.addEntry env entry

def externalDeclSnippetLookup? (env : Environment) (decl : Name) :
    Option VersoBlueprint.DeclSnippet.ManualDeclPayload :=
  match (externalDeclSnippetExt.getState env).groups.get? decl.eraseMacroScopes with
  | some buckets =>
    if buckets.size == 1 then some buckets[0]!.1 else none
  | none => none

def externalDeclSnippetPairLookup? (env : Environment) (decl : Name) :
    Option (VersoBlueprint.DeclSnippet.DenseSubVersoExport × VersoBlueprint.DeclSnippet.ManualDeclSnippet) :=
  (externalDeclSnippetLookup? env decl).map fun p => (p.exports, p.snippet)

def workspaceRoot : Lean.CoreM System.FilePath := do
  let cwd ← liftM <| IO.currentDir
  liftM <| IO.FS.realPath cwd


end Informal
