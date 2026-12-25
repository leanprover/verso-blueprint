/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Rosetta.Document
public import VersoRosetta
public import VersoBlueprint.Attribute.Placement
public import VersoBlueprint.ForeignCode
public import VersoBlueprint.Informal.ForeignCodeBlock
public import VersoBlueprint.RenderModel
public import VersoBlueprint.Rosetta.PackageTarget

public section

open Lean
open Verso.Doc
open Verso.Genre (Manual)
open Verso.Genre.Manual

namespace Informal.RosettaReplay

private partial def mapBlocksM [Monad m]
    (onOther : Array (Informal.Data.Label × String) → Verso.Genre.Manual.Block →
      Array (Verso.Doc.Block Manual) →
      (Array (Informal.Data.Label × String) → Array (Verso.Doc.Block Manual) →
        m (Array (Verso.Doc.Block Manual))) →
      m (Verso.Doc.Block Manual))
    (ancestors : Array (Informal.Data.Label × String)) (b : Verso.Doc.Block Manual) :
    m (Verso.Doc.Block Manual) :=
  let mapSeq (anc : Array (Informal.Data.Label × String)) (bs : Array (Verso.Doc.Block Manual)) :=
    bs.mapM (mapBlocksM onOther anc)
  match b with
  | .other container children => onOther ancestors container children mapSeq
  | .concat children => .concat <$> mapSeq ancestors children
  | .blockquote children => .blockquote <$> mapSeq ancestors children
  | .ul items => .ul <$> items.mapM fun item => return { item with contents := ← mapSeq ancestors item.contents }
  | .ol start items => .ol start <$> items.mapM fun item => return { item with contents := ← mapSeq ancestors item.contents }
  | .dl items => .dl <$> items.mapM fun item => return { item with desc := ← mapSeq ancestors item.desc }
  | .para inlines => pure (.para inlines)
  | .code content => pure (.code content)

private partial def mapPartBlocksM [Monad m]
    (onOther : Array (Informal.Data.Label × String) → Verso.Genre.Manual.Block →
      Array (Verso.Doc.Block Manual) →
      (Array (Informal.Data.Label × String) → Array (Verso.Doc.Block Manual) →
        m (Array (Verso.Doc.Block Manual))) →
      m (Verso.Doc.Block Manual))
    (part : Part Manual) : m (Part Manual) := do
  return { part with
    content := ← part.content.mapM (mapBlocksM onOther #[])
    subParts := ← part.subParts.mapM (mapPartBlocksM onOther) }

private def stripSourceExcerptChildren (children : Array (Verso.Doc.Block Manual)) :
    Array (Verso.Doc.Block Manual) :=
  children.filter fun
    | .other child _ => child.name != ``Informal.Block.informalForeignSourceExcerpt
    | _ => true

private def decodeForeignPanel? (container : Verso.Genre.Manual.Block) :
    Except String (Option (Sum (Informal.ForeignCode.InlineCodeData × VersoRosetta.PendingRequest)
      (Informal.ForeignCode.ExternalSourceData × Option Rosetta.SourceExcerptRequest))) := do
  if container.name == ``Informal.Block.informalForeignCode then
    let cdata ← fromJson? (α := Informal.ForeignCode.InlineCodeData) container.data
    return cdata.rosetta?.map fun pending => .inl (cdata, pending)
  else if container.name == ``Informal.Block.informalForeignSource then
    let sdata ← fromJson? (α := Informal.ForeignCode.ExternalSourceData) container.data
    return some (.inr (sdata, sdata.excerptRequest?))
  else
    return none

private def mapForeignPanelsM [Monad m] [MonadExcept String m]
    (onCode : Informal.ForeignCode.InlineCodeData → VersoRosetta.PendingRequest →
      Array (Verso.Doc.Block Manual) → m (Array (Verso.Doc.Block Manual)))
    (onSource : Informal.ForeignCode.ExternalSourceData → Option Rosetta.SourceExcerptRequest →
      Array (Verso.Doc.Block Manual) → m (Array (Verso.Doc.Block Manual)))
    (part : Part Manual) : m (Part Manual) :=
  mapPartBlocksM (fun ancestors container children recurse => do
    match ← MonadExcept.ofExcept (decodeForeignPanel? container) with
    | some (.inl (cdata, pending)) =>
      let children ← recurse ancestors children
      .other container <$> onCode cdata pending children
    | some (.inr (sdata, excerpt?)) =>
      let children ← recurse ancestors (stripSourceExcerptChildren children)
      .other container <$> onSource sdata excerpt? children
    | none =>
      .other container <$> recurse ancestors children) part

/-- Materialize (or reset) pending `VersoRosetta` children inside every
Rosetta-tagged Blueprint foreign code and foreign source panel so
`VersoRosetta.resolveModuleSourcesWith`, `VersoRosetta.collect`,
`VersoRosetta.collectExcerpts`, and `VersoRosetta.enrich` handle standalone
`lspCode`/`lspRef`/`lspSource` blocks and Blueprint foreign panels uniformly
and idempotently. -/
def materializePendingForeignBlocks (part : Part Manual) : Except String (Part Manual) :=
  mapForeignPanelsM
    (onCode := fun _ pending _ =>
      pure #[.other (VersoRosetta.Block.lspCode pending) #[]])
    (onSource := fun _ excerpt? children =>
      match excerpt? with
      | some exReq =>
        let excerptChild : Verso.Doc.Block Manual :=
          .other Informal.Block.informalForeignSourceExcerpt
            #[.other (VersoRosetta.Block.lspSource exReq) #[]]
        pure (#[excerptChild] ++ children)
      | none => pure children)
    part

private def lookupDocstringBlocks (model : Informal.RenderModel) (docKey : String) :
    Array (Verso.Doc.Block Manual) :=
  ((model.docstringBlocks.lookup? docKey).map
    Informal.Realizations.Capture.PreparedBlocks.blocks).getD #[]

/-- Decode a `Block.other` node that traversal splices from `RenderModel`
(`Block.blueprintGraftNode` with `.defaultPlacement`, or `Block.informal` with
`.adoptedStatement`). Returns `none` for ordinary containers; returns
`some (nextAncestors, target?, selectedBlocks)` for spliced containers, where
`target?` identifies the `RenderModel` slot (`Sum.inl label` for an authored
`defaultStatement`, `Sum.inr docKey` for a `docstringBlocks` entry, or `none`
when cyclic or cleared). -/
private def resolveModelPlacement? (model : Informal.RenderModel)
    (ancestors : Array (Informal.Data.Label × String)) (container : Verso.Genre.Manual.Block) :
    Option (Array (Informal.Data.Label × String) × Option (Sum Informal.Data.Label String) ×
      Array (Verso.Doc.Block Manual)) :=
  if container.name == `Informal.Graft.Block.blueprintGraftNode then
    match fromJson? (α := Informal.Graft.Placement) container.data with
    | .ok placement =>
      match placement.statement with
      | some occurrence =>
        if occurrence.role == Informal.OccurrenceRole.defaultPlacement then
          let activeAncestors := ancestors ++ placement.expandingAncestors
          let key := (Informal.LabelNameParsing.parse placement.config.label, placement.config.toNode.facet)
          if activeAncestors.contains key then
            some (activeAncestors, none, #[])
          else
            let nextAncestors := activeAncestors.push (occurrence.label, placement.config.toNode.facet)
            let (target?, blocks) :=
              match model.nodes.find? (·.label == occurrence.label) with
              | some renderNode =>
                match renderNode.defaultStatement with
                | .authored prepared => (some (.inl renderNode.label), prepared.blocks)
                | .docstring docKey => (some (.inr docKey), lookupDocstringBlocks model docKey)
                | .none => (none, #[])
              | none => (none, #[])
            some (nextAncestors, target?, blocks)
        else none
      | none => none
    | .error _ => none
  else if container.name == `Informal.Block.informal then
    match fromJson? (α := Informal.BlockOccurrence) container.data with
    | .ok occurrence =>
      if occurrence.role == Informal.OccurrenceRole.adoptedStatement then
        let nextAncestors := ancestors.push (occurrence.label, "statement")
        let (target?, blocks) :=
          match model.nodes.find? (·.label == occurrence.label) with
          | some renderNode =>
            match renderNode.adoptedStatement with
            | some adopted => (some (.inr adopted.key), lookupDocstringBlocks model adopted.key)
            | none => (none, #[])
          | none => (none, #[])
        some (nextAncestors, target?, blocks)
      else none
    | .error _ => none
  else none

private def expandModelStatementsPart (model : Informal.RenderModel) (part : Part Manual) :
    Part Manual := Id.run do
  mapPartBlocksM (fun ancestors container children recurse =>
    match resolveModelPlacement? model ancestors container with
    | some (nextAncestors, _, selectedBlocks) =>
      .other container <$> recurse nextAncestors selectedBlocks
    | none =>
      .other container <$> recurse ancestors children) part

private def partWithModelStatements (part : Part Manual) (model? : Option Informal.RenderModel) :
    Part Manual :=
  match model? with
  | none => part
  | some model => expandModelStatementsPart model part

private def collectEnrichedModelUpdatesPart (model : Informal.RenderModel) (part : Part Manual) :
    NameMap Informal.Realizations.Capture.PreparedBlocks ×
      Std.HashMap String Informal.Realizations.Capture.PreparedBlocks :=
  (mapPartBlocksM (m := StateM (NameMap Informal.Realizations.Capture.PreparedBlocks ×
      Std.HashMap String Informal.Realizations.Capture.PreparedBlocks))
    (fun ancestors container children recurse => do
      match resolveModelPlacement? model ancestors container with
      | some (nextAncestors, target?, _) =>
        match target? with
        | some (.inl label) =>
          modify fun (authored, docs) =>
            if authored.contains label then (authored, docs)
            else (authored.insert label (Informal.Realizations.Capture.PreparedBlocks.ofBlocks children), docs)
        | some (.inr docKey) =>
          modify fun (authored, docs) =>
            if docs.contains docKey then (authored, docs)
            else (authored, docs.insert docKey (Informal.Realizations.Capture.PreparedBlocks.ofBlocks children))
        | none => pure ()
        discard <| recurse nextAncestors children
      | none =>
        discard <| recurse ancestors children
      return .other container children) part |>.run ({}, {})).2

/-- Validate every Rosetta-tagged Blueprint foreign code and foreign source panel
in `part` (and in any reachable spliced statements from `model?`) using `check`,
passing the panel kind description, Blueprint label, declared language, and
Rosetta context key. -/
def validateForeignPanels
    (check : String → Informal.Data.Label → Name → String → Except String Unit)
    (part : Part Manual)
    (model? : Option Informal.RenderModel := none) : Except String Unit := do
  let expanded := partWithModelStatements part model?
  discard <| mapForeignPanelsM
    (onCode := fun cdata pending children => do
      check "foreign code block" cdata.label cdata.language pending.context
      return children)
    (onSource := fun sdata excerpt? children => do
      if let some exReq := excerpt? then
        check "foreign source block" sdata.label sdata.language exReq.context
      return children)
    expanded

private def validateForeignLanguageAgainstBundle (bundle : Rosetta.Bundle)
    (kindDesc : String) (label : Informal.Data.Label) (language : Name)
    (context languageId : String) : Except String Unit := do
  unless Informal.ForeignCode.declaredLanguageMatchesLspId language languageId do
    throw s!"{kindDesc} '{label}' declares language '{language.toString (escape := false)}', which does not match Rosetta analysis languageId '{languageId}' for context '{context}'"
  if let some ctx := bundle.contexts.find? (·.key == context) then
    unless Informal.ForeignCode.declaredLanguageMatchesLspId language ctx.languageId do
      throw s!"{kindDesc} '{label}' declares language '{language.toString (escape := false)}', which does not match Rosetta context '{ctx.key}' languageId '{ctx.languageId}'"

private def isWithinDir (root file : System.FilePath) : Bool :=
  let parts := root.components
  let parts := if parts.getLast? == some "" then parts.dropLast else parts
  parts.isPrefixOf file.components

private def collectForeignPanelModules (part : Part Manual) :
    Except String (Std.HashSet Name) := do
  let (_, mods) ← (mapForeignPanelsM (m := StateT (Std.HashSet Name) (Except String))
    (onCode := fun _ pending children => do
      if let some src := pending.source? then
        modify (·.insert src.module)
      return children)
    (onSource := fun _ _ children => pure children) part).run {}
  return mods

private def canonicalizeExistingDir (cwd dir : System.FilePath) (errPrefix notDirDesc : String) :
    ExceptT String IO System.FilePath := do
  let abs := if dir.isAbsolute then dir else cwd / dir
  let canonical ← match ← (IO.FS.realPath abs).toBaseIO with
    | .ok p => pure p
    | .error err => throw s!"cannot resolve {errPrefix} {abs}: {err}"
  unless ← canonical.isDir do
    throw s!"{notDirDesc} is not a directory: {abs}"
  return canonical

private def findModuleSourceInDirs (dirs : Array System.FilePath) (mod : Name) :
    ExceptT String IO System.FilePath := do
  let mut match? : Option System.FilePath := none
  for dir in dirs do
    let candidate := Lean.modToFilePath dir mod "lean"
    match ← candidate.metadata.toBaseIO with
    | .ok fileMeta =>
      unless fileMeta.type == .file do continue
      let resolved ← match ← (IO.FS.realPath candidate).toBaseIO with
        | .ok p => pure p
        | .error err => throw s!"cannot resolve authored source path {candidate}: {err}"
      unless isWithinDir dir resolved do
        throw s!"authored source for {mod} escapes source directory {dir}: {resolved}"
      let dirLakeRoot? ← nearestLakeConfigDirSelf? dir
      let fileLakeRoot? ← nearestLakeConfigDir? resolved
      unless fileLakeRoot? == dirLakeRoot? do
        let describe (root? : Option System.FilePath) := match root? with
          | some root => s!"'{root}'"
          | none => "none"
        throw s!"authored source for {mod} belongs to Lake package {describe fileLakeRoot?}, not {describe dirLakeRoot?}"
      if let some previous := match? then
        unless previous == resolved do
          throw s!"ambiguous authored source for {mod}: {previous} and {resolved}"
      match? := some resolved
    | .error (.noFileOrDirectory ..) => pure ()
    | .error err => throw s!"cannot inspect authored source {candidate}: {err}"
  let some resolved := match?
    | throw s!"missing authored source for {mod}"
  return resolved

/-- Resolve all Lean source modules referenced by standalone `VersoRosetta`
blocks/references, Blueprint foreign code blocks, and reachable spliced
`RenderModel` statements in `part`, scoping lookup to each compiled module's
`packageId?` and Lake target ownership (`roots`, `globs`, and `lean_exe` roots)
whenever `packageTargets` or `packageSrcDirs` is supplied, requiring a verified
package mapping for package-owned Blueprint foreign code panels, rejecting
symlink escapes, nested Lake packages, and ambiguity, and delegating metadata
consistency and `sourceContentHash` verification to
`VersoRosetta.resolveModuleSourcesWith`. -/
def resolveBlueprintModuleSources (srcDirs : Array System.FilePath) (part : Part Manual)
    (packageSrcDirs : Array (String × System.FilePath) := #[])
    (packageTargets : Array PackageSourceTarget := #[])
    (model? : Option Informal.RenderModel := none) :
    ExceptT String IO VersoRosetta.SourceResolver := do
  let expanded := partWithModelStatements part model?
  let foreignPanelModules ← ExceptT.mk (pure <| collectForeignPanelModules expanded)
  let attached ← ExceptT.mk (pure <| materializePendingForeignBlocks expanded)
  let cwd ← IO.currentDir
  let mut canonicalSrcDirs : Array System.FilePath := #[]
  for dir in srcDirs do
    let canonical ← canonicalizeExistingDir cwd dir "authored source path" "authored source path"
    canonicalSrcDirs := pushUnique canonicalSrcDirs canonical
  let rawTargets := packageTargets ++ packageSrcDirs.map fun (pkgId, dir) =>
    PackageSourceTarget.ofDir pkgId dir
  let mut canonicalTargets : Array (PackageSourceTarget × System.FilePath) := #[]
  for target in rawTargets do
    if target.packageId.trimAscii.isEmpty || target.packageId.contains '\x00' then
      throw s!"invalid package source directory id: {repr target.packageId}"
    let canonical ← canonicalizeExistingDir cwd (System.FilePath.mk target.dir)
      "package source directory path" s!"package source path for '{target.packageId}'"
    canonicalTargets := pushUnique canonicalTargets ({ target with dir := canonical.toString }, canonical)
  let selectDirs (targets : Array (PackageSourceTarget × System.FilePath)) : Array System.FilePath :=
    targets.foldl (init := #[]) fun dirs (_, dir) => pushUnique dirs dir
  VersoRosetta.resolveModuleSourcesWith (fun src => do
    let isForeignPanel := foreignPanelModules.contains src.module
    match src.packageId? with
    | some pkgId =>
      if !canonicalTargets.isEmpty then
        let pkgTargets := canonicalTargets.filter (·.1.packageId == pkgId)
        if pkgTargets.isEmpty then
          throw s!"missing verified source directory for compiler package '{pkgId}' (module '{src.module}')"
        let activeDirs := selectDirs <| pkgTargets.filter fun (t, _) =>
          t.isActiveTarget && t.matchesModule src.module
        let matchingDirs :=
          if !activeDirs.isEmpty then activeDirs
          else selectDirs <| pkgTargets.filter fun (t, _) => t.matchesModule src.module
        if !matchingDirs.isEmpty then
          findModuleSourceInDirs matchingDirs src.module
        else
          throw s!"missing authored source for {src.module}"
      else if isForeignPanel then
        throw s!"missing verified source directory for compiler package '{pkgId}' (module '{src.module}')"
      else
        findModuleSourceInDirs canonicalSrcDirs src.module
    | none =>
      if isForeignPanel then
        throw s!"foreign code module '{src.module}' has no owning compiler package identity"
      else
        findModuleSourceInDirs canonicalSrcDirs src.module) attached

/-- Compute absolute source directories for offline Rosetta replay. When
`explicit` is non-empty, each directory is resolved against the current working
directory. Otherwise defaults to existing standard directories (`cwd`, `src`,
`tests`). -/
def defaultReplaySourceDirs (explicit : Array System.FilePath := #[]) : IO (Array System.FilePath) := do
  let cwd ← IO.currentDir
  let rawDirs ← if !explicit.isEmpty then
      pure <| explicit.map fun dir => if dir.isAbsolute then dir else cwd / dir
    else
      #[cwd, cwd / "src", cwd / "tests"].filterM (·.isDir)
  let mut out := #[]
  for dir in rawDirs do
    out := pushUnique out (← canonicalizePath dir)
  return out

/-- Collect all Rosetta analysis requests from a Manual or Blueprint part
(including standalone `lspCode`/`lspRef` nodes, Rosetta-tagged Blueprint foreign
code blocks, and any reachable spliced statements from `model?`). -/
def collectRosettaRequests (resolveSource : VersoRosetta.SourceResolver) (part : Part Manual)
    (model? : Option Informal.RenderModel := none) :
    Except String (Array Rosetta.Request) := do
  let expanded := partWithModelStatements part model?
  let attached ← materializePendingForeignBlocks expanded
  VersoRosetta.collect resolveSource attached

/-- Collect all compiled `VersoRosetta.Block.lspSource` external source excerpt
requests from a Manual or Blueprint part (including any reachable spliced
statements from `model?`) in document order. -/
def collectRosettaExcerpts (part : Part Manual)
    (model? : Option Informal.RenderModel := none) :
    Except String (Array Rosetta.SourceExcerptRequest) := do
  let expanded := partWithModelStatements part model?
  let attached ← materializePendingForeignBlocks expanded
  VersoRosetta.collectExcerpts attached

/-- Replay a validated Rosetta `Bundle` into standalone `lspCode`/`lspRef`
nodes, `lspSource` excerpts, and Rosetta-tagged Blueprint foreign code and
foreign source panels, verifying declared foreign languages and delegating
per-context ordering, sanitization, and enrichment to `VersoRosetta.enrich`. -/
def enrichWithRosetta (resolveSource : VersoRosetta.SourceResolver)
    (bundle : Rosetta.Bundle) (part : Part Manual) : Except String (Part Manual) := do
  bundle.validate
  let byKey := bundle.requests.foldl (init := ({} : Std.HashMap String Rosetta.RequestSnapshot))
    fun map snap => map.insert snap.key snap
  let byExcerptKey := bundle.excerpts.foldl
    (init := ({} : Std.HashMap String Rosetta.SourceExcerptSnapshot))
    fun map ex => map.insert ex.key ex
  discard <| mapForeignPanelsM
    (onCode := fun cdata pending children => do
      if let some snap := byKey[pending.key]? then
        validateForeignLanguageAgainstBundle bundle "foreign code block"
          cdata.label cdata.language snap.context snap.languageId
      return children)
    (onSource := fun sdata excerpt? children => do
      if let some exReq := excerpt? then
        if let some exSnap := byExcerptKey[exReq.key]? then
          validateForeignLanguageAgainstBundle bundle "foreign source block"
            sdata.label sdata.language exSnap.context exSnap.snapshot.languageId
      return children)
    part
  let attached ← materializePendingForeignBlocks part
  VersoRosetta.enrich resolveSource bundle attached

/-- Replay a validated Rosetta `Bundle` into both `part` and any reachable
attribute-backed or adopted statements in `model` that traversal will splice
into `part` (such as `{blueprint_node}` placements), expanding placements
in-place so request ordering and current-model replacements match traversal. -/
def enrichBlueprintWithRosetta (resolveSource : VersoRosetta.SourceResolver)
    (bundle : Rosetta.Bundle) (part : Part Manual) (model : Informal.RenderModel) :
    Except String (Part Manual × Informal.RenderModel) := do
  let expanded := expandModelStatementsPart model part
  let enrichedPart ← enrichWithRosetta resolveSource bundle expanded
  let (authoredUpdates, docstringUpdates) :=
    collectEnrichedModelUpdatesPart model enrichedPart
  let nodes := if authoredUpdates.isEmpty then model.nodes else
    model.nodes.map fun node =>
      match authoredUpdates.get? node.label with
      | some prepared => { node with defaultStatement := .authored prepared }
      | none => node
  let docstringBlocks := if docstringUpdates.isEmpty then model.docstringBlocks else
    let entries := model.docstringBlocks.selections.filterMap fun (key, bodyIdx) =>
      match docstringUpdates[key]? with
      | some prepared => some (key, prepared)
      | none => model.docstringBlocks.bodies[bodyIdx]?.map (key, ·)
    Informal.Realizations.Capture.RenderDocstrings.ofSelections entries
  return (enrichedPart, { model with nodes, docstringBlocks })

/-- Load and validate a saved Rosetta analysis `Bundle` from JSON on disk. -/
def loadRosettaBundle (path : System.FilePath) : IO (Except String Rosetta.Bundle) := do
  try
    let raw ← IO.FS.readFile path
    return Rosetta.Bundle.parseJson raw
  catch err =>
    return .error (toString err)

end Informal.RosettaReplay
