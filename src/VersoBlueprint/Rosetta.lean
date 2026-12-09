/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Rosetta.Document
import VersoRosetta
import VersoBlueprint.Attribute.Placement
import VersoBlueprint.ForeignCode
import VersoBlueprint.Informal.ForeignCodeBlock
import VersoBlueprint.RenderModel

open Lean
open Verso.Doc
open Verso.Genre (Manual)
open Verso.Genre.Manual

namespace Informal.RosettaReplay

/-- Normalize common language aliases for declared-vs-LSP `languageId` matching. -/
def canonicalLanguageId (raw : String) : String :=
  match raw.trimAscii.toString.toLower with
  | "rocq" | "coq" => "rocq"
  | "c++" | "cpp" | "cxx" => "cpp"
  | "rs" | "rust" => "rust"
  | "thy" | "isabelle" => "isabelle"
  | other => other

/-- Check whether an authored Blueprint foreign language name matches an LSP
`languageId` (e.g. `` `rocq `` matches `"coq"`, `` `isabelle `` matches `"isabelle"`). -/
def declaredLanguageMatchesLspId (declared : Name) (languageId : String) : Bool :=
  let decl := canonicalLanguageId (declared.toString (escape := false))
  let lsp := canonicalLanguageId languageId
  !decl.isEmpty && !lsp.isEmpty && decl == lsp

/-- Bottom-up monadic rewrite of every `Inline.other` and `Block.other` node
across a `Manual` part hierarchy. -/
private partial def mapPartM [Monad m]
    (onInline : Verso.Genre.Manual.Inline → Array (Verso.Doc.Inline Manual) →
      m (Verso.Doc.Inline Manual))
    (onBlock : Verso.Genre.Manual.Block → Array (Verso.Doc.Block Manual) →
      m (Verso.Doc.Block Manual))
    (part : Part Manual) : m (Part Manual) := do
  let inlineStep (recurse : Verso.Doc.Inline Manual → m (Verso.Doc.Inline Manual))
      (container : Verso.Genre.Manual.Inline) (children : Array (Verso.Doc.Inline Manual)) := do
    onInline container (← children.mapM recurse)
  let blockStep (_ : Verso.Doc.Inline Manual → m (Verso.Doc.Inline Manual))
      (recurse : Verso.Doc.Block Manual → m (Verso.Doc.Block Manual))
      (container : Verso.Genre.Manual.Block) (children : Array (Verso.Doc.Block Manual)) := do
    onBlock container (← children.mapM recurse)
  return { part with
    title := ← part.title.mapM (·.rewriteOtherM inlineStep)
    content := ← part.content.mapM (·.rewriteOtherM inlineStep blockStep)
    subParts := ← part.subParts.mapM (mapPartM onInline onBlock) }

private def keepInline [Pure m] (container : Verso.Genre.Manual.Inline)
    (children : Array (Verso.Doc.Inline Manual)) : m (Verso.Doc.Inline Manual) :=
  pure (Verso.Doc.Inline.other container children)

/-- Materialize (or reset) pending `VersoRosetta` children inside every
Rosetta-tagged Blueprint foreign code block so `VersoRosetta.resolveModuleSources`,
`VersoRosetta.collect`, and `VersoRosetta.enrich` handle standalone
`lspCode`/`lspRef` and inline foreign code panels uniformly and idempotently. -/
def materializePendingForeignBlocks (part : Part Manual) : Except String (Part Manual) :=
  mapPartM keepInline (fun container children => do
    if container.name == ``Informal.Block.informalForeignCode then
      let cdata ← fromJson? (α := Informal.ForeignCode.InlineCodeData) container.data
      if let some pending := cdata.rosetta? then
        return Verso.Doc.Block.other container #[.other (VersoRosetta.Block.lspCode pending) #[]]
    return Verso.Doc.Block.other container children) part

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
              match model.nodes.find? (fun n => n.label == occurrence.label) with
              | some renderNode =>
                match renderNode.defaultStatement with
                | .authored prepared => (some (.inl renderNode.label), prepared.blocks)
                | .docstring docKey =>
                  (some (.inr docKey),
                    ((model.docstringBlocks.lookup? docKey).map
                      Informal.Realizations.Capture.PreparedBlocks.blocks).getD #[])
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
          match model.nodes.find? (fun n => n.label == occurrence.label) with
          | some renderNode =>
            match renderNode.adoptedStatement with
            | some adopted =>
              (some (.inr adopted.key),
                ((model.docstringBlocks.lookup? adopted.key).map
                  Informal.Realizations.Capture.PreparedBlocks.blocks).getD #[])
            | none => (none, #[])
          | none => (none, #[])
        some (nextAncestors, target?, blocks)
      else none
    | .error _ => none
  else none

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

/-- Validate every Rosetta-tagged Blueprint foreign code block in `part` (and in
any reachable spliced statements from `model?`) using `check`. -/
def validateForeignBlocks
    (check : Informal.Data.Label → Name → VersoRosetta.PendingRequest → Except String Unit)
    (part : Part Manual)
    (model? : Option Informal.RenderModel := none) : Except String Unit := do
  let expanded := partWithModelStatements part model?
  discard <| mapPartM keepInline (fun container children => do
    if container.name == ``Informal.Block.informalForeignCode then
      let cdata ← fromJson? (α := Informal.ForeignCode.InlineCodeData) container.data
      if let some pending := cdata.rosetta? then
        check cdata.label cdata.language pending
    return Verso.Doc.Block.other container children) expanded

private def validateForeignLanguageAgainstBundle (bundle : Rosetta.Bundle)
    (label : Informal.Data.Label) (language : Name) (snapshot : Rosetta.RequestSnapshot) :
    Except String Unit := do
  unless declaredLanguageMatchesLspId language snapshot.languageId do
    throw s!"foreign code block '{label}' declares language '{language.toString (escape := false)}', which does not match Rosetta analysis languageId '{snapshot.languageId}' for context '{snapshot.context}'"
  if let some ctx := bundle.contexts.find? (·.key == snapshot.context) then
    unless declaredLanguageMatchesLspId language ctx.languageId do
      throw s!"foreign code block '{label}' declares language '{language.toString (escape := false)}', which does not match Rosetta context '{ctx.key}' languageId '{ctx.languageId}'"

private def isWithinDir (root file : System.FilePath) : Bool :=
  let parts := root.components
  let parts := if parts.getLast? == some "" then parts.dropLast else parts
  parts.isPrefixOf file.components

private def collectForeignPanelModules (part : Part Manual) :
    Except String (Std.HashSet Name) := do
  let (_, mods) ← (mapPartM (m := StateT (Std.HashSet Name) (Except String))
    keepInline
    (fun container children => do
      if container.name == ``Informal.Block.informalForeignCode then
        let cdata ← fromJson? (α := Informal.ForeignCode.InlineCodeData) container.data
        if let some pending := cdata.rosetta? then
          if let some src := pending.source? then
            modify (·.insert src.module)
      return Verso.Doc.Block.other container children) part).run {}
  return mods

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
      let dirLakeRoot? ← Informal.ForeignCode.nearestLakeConfigDirSelf? dir
      let fileLakeRoot? ← Informal.ForeignCode.nearestLakeConfigDir? resolved
      unless fileLakeRoot? == dirLakeRoot? do
        let actualDesc := match fileLakeRoot? with
          | some root => s!"'{root}'"
          | none => "none"
        let expectedDesc := match dirLakeRoot? with
          | some root => s!"'{root}'"
          | none => "none"
        throw s!"authored source for {mod} belongs to Lake package {actualDesc}, not {expectedDesc}"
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
    (packageTargets : Array Informal.ForeignCode.PackageSourceTarget := #[])
    (model? : Option Informal.RenderModel := none) :
    ExceptT String IO VersoRosetta.SourceResolver := do
  let expanded := partWithModelStatements part model?
  let foreignPanelModules ← ExceptT.mk (pure <| collectForeignPanelModules expanded)
  let attached ← ExceptT.mk (pure <| materializePendingForeignBlocks expanded)
  let cwd ← IO.currentDir
  let absPath (dir : System.FilePath) : System.FilePath :=
    if dir.isAbsolute then dir else cwd / dir
  let mut canonicalSrcDirs : Array System.FilePath := #[]
  for dir in srcDirs do
    let abs := absPath dir
    let canonical ← match ← (IO.FS.realPath abs).toBaseIO with
      | .ok p => pure p
      | .error err => throw s!"cannot resolve authored source path {abs}: {err}"
    unless ← canonical.isDir do
      throw s!"authored source path is not a directory: {abs}"
    unless canonicalSrcDirs.contains canonical do
      canonicalSrcDirs := canonicalSrcDirs.push canonical
  let rawTargets := packageTargets ++ packageSrcDirs.map fun (pkgId, dir) =>
    Informal.ForeignCode.PackageSourceTarget.ofDir pkgId dir
  let mut canonicalTargets : Array (Informal.ForeignCode.PackageSourceTarget × System.FilePath) := #[]
  for target in rawTargets do
    if target.packageId.trimAscii.isEmpty || target.packageId.contains '\x00' then
      throw s!"invalid package source directory id: {repr target.packageId}"
    let abs := absPath (System.FilePath.mk target.dir)
    let canonical ← match ← (IO.FS.realPath abs).toBaseIO with
      | .ok p => pure p
      | .error err => throw s!"cannot resolve package source directory path {abs}: {err}"
    unless ← canonical.isDir do
      throw s!"package source path for '{target.packageId}' is not a directory: {abs}"
    let normalized := { target with dir := canonical.toString }
    unless canonicalTargets.contains (normalized, canonical) do
      canonicalTargets := canonicalTargets.push (normalized, canonical)
  let selectDirs (targets : Array (Informal.ForeignCode.PackageSourceTarget × System.FilePath)) :
      Array System.FilePath :=
    targets.foldl (init := #[]) fun dirs (_, dir) =>
      if dirs.contains dir then dirs else dirs.push dir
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
      let candidates := #[cwd, cwd / "src", cwd / "tests"]
      let mut existing := #[]
      for dir in candidates do
        if ← dir.isDir then
          existing := existing.push dir
      pure existing
  let mut out := #[]
  for dir in rawDirs do
    let resolved ← try IO.FS.realPath dir catch _ => pure dir.normalize
    unless out.contains resolved do
      out := out.push resolved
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

/-- Replay a validated Rosetta `Bundle` into standalone `lspCode`/`lspRef`
nodes and Rosetta-tagged Blueprint foreign code panels, verifying declared
foreign languages and delegating per-context ordering, sanitization, and
enrichment to `VersoRosetta.enrich`. -/
def enrichWithRosetta (resolveSource : VersoRosetta.SourceResolver)
    (bundle : Rosetta.Bundle) (part : Part Manual) : Except String (Part Manual) := do
  bundle.validate
  let byKey := bundle.requests.foldl (init := ({} : Std.HashMap String Rosetta.RequestSnapshot))
    fun map snap => map.insert snap.key snap
  validateForeignBlocks (fun label language pending => do
    if let some snap := byKey[pending.key]? then
      validateForeignLanguageAgainstBundle bundle label language snap) part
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
