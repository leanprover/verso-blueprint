/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias, Wojciech Nawrocki
-/

import Lean
import Lean.Server.Utils
import ProofWidgets.Component.Panel.Basic
import ProofWidgets.Component.GraphvizDisplay
import ProofWidgets.Component.Maximizable
import VersoBlueprint.Data
import VersoBlueprint.Environment
import VersoBlueprint.Graph
import VersoBlueprint.PreviewManifest
import VersoBlueprint.Realizations.Capture

namespace Informal.Widget

open Lean Elab Command Server
open ProofWidgets
open Informal Data Environment

register_option verso.blueprint.widget : Bool := {
  defValue := true
  descr := "Enable the live Blueprint dependency graph panel in the Lean Infoview."
}

/-- Whether the editor Infoview Blueprint graph widget is enabled for `opts`. -/
def widgetEnabled (opts : Options) : Bool :=
  verso.blueprint.widget.get opts

/-- Resolve effective Lean `Options` at `lspPos`, preferring the deepest `InfoTree`
elaboration context covering the cursor (so scoped `set_option ... in` applies inside
the declaration it governs) and falling back to `cmdState.scopes`. -/
def effectiveOptionsAt (infoTree : Elab.InfoTree) (cmdState : Command.State)
    (fileMap : FileMap) (lspPos : Lsp.Position) : Options :=
  let utf8Pos := fileMap.lspPosToUtf8Pos lspPos
  let fromInfo? :=
    (infoTree.deepestNodes fun ctxt info _arr =>
      if info.contains utf8Pos (includeStop := true) then
        some ctxt.options
      else
        none).head?
  fromInfo?.getD ((cmdState.scopes.head?.map (·.opts)).getD {})

/-- Default generated Blueprint manifest path inspected by the editor widget. -/
def defaultManifestPath : System.FilePath :=
  "_out" / "site" / "html-multi" / "-verso-data" / PreviewManifest.manifestFilename

/-- Candidate manifest locations checked in preference order (`html-multi`, then `html-single`). -/
def defaultManifestPaths : Array System.FilePath := #[
  defaultManifestPath,
  "_out" / "site" / "html-single" / "-verso-data" / PreviewManifest.manifestFilename
]

/-- Default hop radius used for neighborhood views in the editor widget. -/
def defaultNeighborhoodHops : Nat := 2

/-- All imported modules plus the current module. -/
def currentAndImportedModules (env : Lean.Environment) : NameSet :=
  let imported := env.header.moduleNames.foldl (init := ({} : NameSet)) fun acc moduleName =>
    acc.insert moduleName
  if env.mainModule.isAnonymous then imported else imported.insert env.mainModule

def lspRangeContains (range : Lsp.Range) (pos : Lsp.Position) : Bool :=
  range.start ≤ pos && pos ≤ range.end

def declarationRanges? (env : Lean.Environment) (decl : Name) : Option DeclarationRanges :=
  Lean.declRangeExt.find? (level := .exported) env decl <|>
    Lean.declRangeExt.find? (level := .server) env decl

/-- Resolve the Blueprint node label under the cursor from InfoTree entries and declaration ranges. -/
def findCursorLabel (env : Lean.Environment) (infoTree : Elab.InfoTree)
    (fileMap : FileMap) (lspPos : Lsp.Position) : Option Name :=
  let utf8Pos := fileMap.lspPosToUtf8Pos lspPos
  let nodeAtSyntax? :=
    (infoTree.deepestNodes fun _ctxt info _arr =>
      match info with
      | .ofCustomInfo ⟨stx, data⟩ => do
        let nodeInfo ← data.get? Data.NodeInfo
        guard (stx.getRange?.map (·.contains utf8Pos) |>.getD false)
        pure nodeInfo
      | _ => none).head?
  /- Info nodes for a `@[blueprint]` attribute are placed on the attribute's syntax only,
  so are not found by position-based lookup in `nodeAtSyntax?` when the cursor is inside
  the marked declaration itself. Fall back to declaration range lookup. -/
  let nodeAtDeclaration? :=
    (infoTree.deepestNodes fun _ctxt info _arr =>
      match info with
      | .ofCustomInfo ⟨_, data⟩ => do
        let nodeInfo ← data.get? Data.NodeInfo
        let decl ← nodeInfo.decl?
        let ranges ← declarationRanges? env decl
        guard (lspRangeContains ranges.range.toLspRange lspPos)
        pure nodeInfo
      | _ => none).head?
  (nodeAtSyntax? <|> nodeAtDeclaration?).map (·.label)

/-- Convert a recorded source location path into a canonical `file://` document URI,
returning `none` when an explicit owning module is recorded and its source cannot be
verified under that owner (avoiding fallback to an unrelated same-named file in `cwd`). -/
def sourceLocationToUri? (srcLoc : Informal.Data.SourceLocation)
    (moduleName? : Option Name := none) : IO (Option Lsp.DocumentUri) := do
  let path : System.FilePath := srcLoc.path
  if path.isAbsolute then
    return some (System.Uri.pathToUri path)
  match moduleName? with
  | some mod =>
      if mod.isAnonymous then
        let joined := (← IO.currentDir) / path
        let absPath ← try IO.FS.realPath joined catch _ => pure joined.normalize
        return some (System.Uri.pathToUri absPath)
      else
        return (← Informal.RuntimeCache.resolveOwnedModuleSourceFile? mod path).map System.Uri.pathToUri
  | none =>
      let joined := (← IO.currentDir) / path
      let absPath ← try IO.FS.realPath joined catch _ => pure joined.normalize
      return some (System.Uri.pathToUri absPath)

/-- Convert an unowned or local source location path into a canonical `file://` document URI. -/
def sourceLocationToUri (srcLoc : Informal.Data.SourceLocation) : IO Lsp.DocumentUri := do
  let path : System.FilePath := srcLoc.path
  let absPath ←
    if path.isAbsolute then
      pure path
    else
      let joined := (← IO.currentDir) / path
      try IO.FS.realPath joined catch _ => pure joined.normalize
  return System.Uri.pathToUri absPath

def moduleFromSourceLocation? (srcLoc : Informal.Data.SourceLocation) : IO (Option Name) := do
  let uri ← sourceLocationToUri srcLoc
  let moduleName ← Lean.Server.moduleFromDocumentUri uri
  if (toString moduleName).startsWith "external:" then
    return none
  return some moduleName

private def factSourceLocationsWithModule (state : Environment.State) :
    NameMap (Informal.Data.SourceLocation × Option Name) :=
  -- `factRecords` is stored newest-first; folding left leaves the earliest record per label.
  state.factRecords.foldl (init := ({} : NameMap (Informal.Data.SourceLocation × Option Name))) fun acc record =>
    match record.source with
    | some loc =>
        let mod? := if record.id.moduleName.isAnonymous then none else some record.id.moduleName
        acc.insert record.label (loc, mod?)
    | none => acc

/-- Index earliest recorded fact source locations by label in a single pass. -/
def factSourceLocations (state : Environment.State) : NameMap Informal.Data.SourceLocation :=
  (factSourceLocationsWithModule state).map fun _ entry => entry.1

private def factModules (state : Environment.State) : NameMap Name :=
  state.factRecords.foldl (init := ({} : NameMap Name)) fun acc record =>
    if record.id.moduleName.isAnonymous then acc else acc.insert record.label record.id.moduleName

private def insertModulePath (acc : Std.HashMap String Name) (mod : Name) :
    Std.HashMap String Name :=
  if mod.isAnonymous then acc else acc.insert (Informal.SourceData.modulePath mod) mod

private def modulesByDocumentPath (state : Environment.State) : Std.HashMap String Name := Id.run do
  let mut acc : Std.HashMap String Name := {}
  for (_, regs) in state.nodeRegistrations do
    acc := insertModulePath acc regs.ownerModule
    for mod in regs.contributors do
      acc := insertModulePath acc mod
    if let some mod := regs.conceptIntroducer? then
      acc := insertModulePath acc mod
    for (_, mod) in regs.authoredOwners do
      acc := insertModulePath acc mod
  for record in state.factRecords do
    acc := insertModulePath acc record.id.moduleName
  for (mod, _) in state.projectsByModule do
    acc := insertModulePath acc mod
  for (mod, _) in state.blueprintAttributeLabelsByModule do
    acc := insertModulePath acc mod
  return acc

private def inventorySourceLocationWithModule? (state : Environment.State)
    (modByDocPath : Std.HashMap String Name) (label : Name) :
    Option (Informal.Data.SourceLocation × Option Name) := do
  let node ← state.inventory.get? label
  let ownerFallback? := do
    let regs ← state.nodeRegistrations.get? label
    let owner := regs.resolvedOwnerModule
    if owner.isAnonymous then none else some owner
  let fromSelection (sel : Informal.SourceData.SourceSelection) :=
    sel.source.location.map fun loc =>
      (loc, modByDocPath.get? sel.document.path <|> ownerFallback?)
  (node.defaultCuratedSource? `statement).bind fromSelection <|>
    (node.defaultCuratedSource? `proof).bind fromSelection <|>
    (node.sources.findSome? fun source =>
      if source.destination.role == some `statement then fromSelection source else none) <|>
    node.sources.findSome? fromSelection

private def inventorySourceLocation? (state : Environment.State) (label : Name) :
    Option Informal.Data.SourceLocation :=
  (inventorySourceLocationWithModule? state (modulesByDocumentPath state) label).map (·.1)

/-- Prefer live elaborated source locations from the current environment and imports. -/
def liveSourceLocation? (state : Environment.State) (label : Name) :
    Option Informal.Data.SourceLocation :=
  inventorySourceLocation? state label <|> (factSourceLocations state).get? label

/-- Minimal disk-manifest projection retained by the editor widget.

Projects directly to a semantic `GraphModel` and source-location tables so
neither `PreviewManifest.File` nor finalized `GraphData.variants` DOT strings
stay pinned in every Lean file worker's heap. Works identically whether the
generated site contains zero, one, or multiple `{blueprint_graph}` blocks. -/
structure DiskGraphSnapshot where
  model : Informal.Graph.GraphModel := {}
  locationsByKey : Std.HashMap String Informal.Data.SourceLocation := {}
  locationsByLabel : Std.HashMap Name Informal.Data.SourceLocation := {}
deriving Inhabited

def DiskGraphSnapshot.ofFile (file : PreviewManifest.File) : DiskGraphSnapshot :=
  let index := file.index
  let locationsByKey := file.previews.foldl (init := {}) fun acc entry =>
    match entry.sourceLocation.location with
    | some loc => acc.insert entry.key loc
    | none => acc
  let locationsByLabel := file.nodes.foldl (init := {}) fun acc row =>
    match (index.primaryEntry? row).bind (·.sourceLocation.location) with
    | some loc => acc.insert row.label loc
    | none => acc
  let model :=
    match file.graphs with
    | #[single] =>
      let m := single.toModel
      if m.nodes.isEmpty then file.toGraphModel else m
    | _ => file.toGraphModel
  { model, locationsByKey, locationsByLabel }

/-- Fallback source location from the projected disk manifest snapshot. -/
def diskSourceLocation? (disk : DiskGraphSnapshot)
    (node : Informal.Graph.NodeData) : Option Informal.Data.SourceLocation :=
  (node.previewKey.bind fun key => disk.locationsByKey.get? (toString key)) <|>
    disk.locationsByLabel.get? node.label

/-- Collect click-navigation targets, preferring live source locations over disk fallbacks. -/
def collectNodeLocations (state : Environment.State)
    (disk? : Option DiskGraphSnapshot)
    (nodes : Array Informal.Graph.NodeData) :
    IO (Array (Name × (Lsp.DocumentUri × Lsp.Range))) := do
  let factLocs := factSourceLocationsWithModule state
  let mods := factModules state
  let modByDocPath := modulesByDocumentPath state
  let mut locs := #[]
  for node in nodes do
    let some (srcLoc, mod?) :=
      ((inventorySourceLocationWithModule? state modByDocPath node.label).map fun (loc, selMod?) =>
        (loc, selMod? <|> mods.get? node.label)) <|>
        factLocs.get? node.label <|>
        (disk?.bind (diskSourceLocation? · node)).map (·, mods.get? node.label)
      | continue
    let some uri ← sourceLocationToUri? srcLoc mod? | continue
    locs := locs.push (node.label, (uri, srcLoc.range))
  return locs

/-- Merge disk-based and environment-based Blueprint graph models.

The live model is preferred, except that a disk node from outside the current
module's import closure replaces its live unresolved forward reference. A disk
node whose module cannot be resolved is retained only when absent from the live
model. Edges, group children, and render variants are derived later from the
merged model. Live group metadata is preferred, while declared metadata still
wins over an undeclared fallback. -/
def mergeGraphModelWith
    (diskModel : Informal.Graph.GraphModel)
    (live : Informal.Graph.GraphModel)
    (importedMods : NameSet)
    (modOfNode? : Informal.Graph.NodeData → IO (Option Name)) :
    IO Informal.Graph.GraphModel := do
  let liveLabels := live.nodes.foldl (init := ({} : NameSet)) fun acc node => acc.insert node.label
  let mut preferredNodes := #[]
  for node in diskModel.nodes do
    match ← modOfNode? node with
    | some moduleName =>
      if !importedMods.contains moduleName then
        -- Outside the current import closure: any copy in `live` can only be a
        -- forward reference carrying less data than the generated disk node.
        preferredNodes := preferredNodes.push node
    | none =>
      if !liveLabels.contains node.label then
        preferredNodes := preferredNodes.push node
  let preferred : Informal.Graph.GraphModel := {
    nodes := preferredNodes
    groupMetadata := live.groupMetadata
  }
  let fallback : Informal.Graph.GraphModel := {
    nodes := live.nodes
    groupMetadata := diskModel.groupMetadata
  }
  return preferred.mergePreferLeft fallback

/-- File metadata stamp used to avoid re-parsing an unchanged manifest on every request. -/
structure ManifestStamp where
  modified : IO.FS.SystemTime
  byteSize : UInt64
deriving BEq

private structure CachedDiskGraph where
  path : System.FilePath
  stamp : ManifestStamp
  snapshot : DiskGraphSnapshot

private def manifestStamp? (path : System.FilePath) : IO (Option ManifestStamp) := do
  try
    let fileMeta ← path.metadata
    return some { modified := fileMeta.modified, byteSize := fileMeta.byteSize }
  catch _ =>
    return none

/-- Select the first existing generated manifest path, defaulting to the `html-multi` path. -/
def resolveManifestPath (candidates : Array System.FilePath := defaultManifestPaths) :
    IO System.FilePath := do
  for path in candidates do
    if (← manifestStamp? path).isSome then
      return path
  return candidates[0]?.getD defaultManifestPath

private def withLazyMutex (mutexRef : IO.Ref (Option Std.BaseMutex)) (action : IO α) : IO α := do
  -- Create lazily so module initializers remain safe in the Lean interpreter.
  let mutex ←
    match ← mutexRef.get with
    | some mutex => pure mutex
    | none =>
      let fresh ← Std.BaseMutex.new
      mutexRef.modifyGet fun
        | some existing => (existing, some existing)
        | none => (fresh, some fresh)
  mutex.lock
  try
    action
  finally
    mutex.unlock

private initialize manifestCacheMutexRef : IO.Ref (Option Std.BaseMutex) ← IO.mkRef none
private initialize manifestCacheRef : IO.Ref (Option CachedDiskGraph) ← IO.mkRef none

/-- Read and project a generated Blueprint manifest, reusing the cached snapshot when unchanged. -/
def readDiskGraphCached (path : System.FilePath) :
    IO (Option ManifestStamp × Except IO.Error DiskGraphSnapshot) :=
  withLazyMutex manifestCacheMutexRef do
    let stamp? ← manifestStamp? path
    if let some stamp := stamp? then
      if let some cached ← manifestCacheRef.get then
        if cached.path == path && cached.stamp == stamp then
          return (some stamp, .ok cached.snapshot)
    try
      let file ← PreviewManifest.readFile path
      let snapshot := DiskGraphSnapshot.ofFile file
      if let some stamp := stamp? then
        manifestCacheRef.set (some { path, stamp, snapshot })
      return (stamp?, .ok snapshot)
    catch err =>
      if let some cached ← manifestCacheRef.get then
        if cached.path == path then
          manifestCacheRef.set none
      return (stamp?, .error err)

/-- Document-level Blueprint graph state cached across cursor moves and hop-radius switches. -/
structure CachedGraphModel where
  model : Informal.Graph.GraphModel := {}
  nodeSet : NameSet := {}
  locations : NameMap (Lsp.DocumentUri × Lsp.Range) := {}
  fileNodes : Array Name := #[]
  warnings : Array String := #[]

/-- Parameters for the fast, cursor-local InfoTree lookup RPC (`BlueprintGraph.cursorInfo`). -/
structure CursorInfoParams where
  pos : Lsp.Position
deriving FromJson, ToJson

/-- Lightweight cursor lookup result (does not wait on EOF or serialize graph payloads). -/
structure CursorInfo where
  label : Option Name := none
  svgId : Option String := none
  docVersion : Nat := 0
  enabled : Bool := true
deriving FromJson, ToJson

/-- Parameters for the document-level graph view RPC (`BlueprintGraph.graphView`). -/
structure GraphViewParams where
  /-- Cursor position used to check the effective `verso.blueprint.widget` option before EOF/capture. -/
  pos : Lsp.Position
  /-- Focus node label for k-hop neighborhood filtering. -/
  focus : Option Name := none
  /-- When `true`, render the full graph (including disconnected components), ignoring hop bounds. -/
  fullGraph : Bool := false
  /-- Upstream (prerequisite) hop bound (`none` = unbounded upstream reachability). -/
  upstreamHops : Option Nat := some defaultNeighborhoodHops
  /-- Downstream (dependent) hop bound (`none` = unbounded downstream reachability). -/
  downstreamHops : Option Nat := some defaultNeighborhoodHops
deriving FromJson, ToJson

/-- Rendered Blueprint graph view returned by `BlueprintGraph.graphView`. -/
structure GraphView where
  dot : String := ""
  locs : Array (Name × (Lsp.DocumentUri × Lsp.Range)) := #[]
  warnings : Array String := #[]
  hasNodes : Bool := false
  totalNodes : Nat := 0
  shownNodes : Nat := 0
  focusInGraph : Bool := false
deriving FromJson, ToJson

private structure GraphCacheKey where
  uri : Lsp.DocumentUri
  version : Nat
  endPosByteIdx : Nat
  manifestPath : System.FilePath
  manifestStamp : Option ManifestStamp
deriving BEq

private initialize graphCacheMutexRef : IO.Ref (Option Std.BaseMutex) ← IO.mkRef none
private initialize graphCacheRef : IO.Ref (Option (GraphCacheKey × CachedGraphModel)) ← IO.mkRef none

/-- Combine live capture results and disk manifest state into a cached document graph model. -/
def computeGraphModel
    (state : Environment.State)
    (importedMods : NameSet)
    (liveCapture? : Option (Except (Array Realizations.Diagnostic) Realizations.Capture.Snapshot))
    (manifestStamp? : Option ManifestStamp)
    (disk? : Except IO.Error DiskGraphSnapshot)
    (docUri? : Option Lsp.DocumentUri := none)
    (modOfNode? : Option (DiskGraphSnapshot → Informal.Graph.NodeData → IO (Option Name)) := none) :
    IO CachedGraphModel := do
  let liveRoots := state.inventory.toArray.map (·.1)
  let mut warnings : Array String := #[]
  let mut liveGraphModel : Informal.Graph.GraphModel := {}
  match liveCapture? with
  | none => pure ()
  | some (.ok snapshot) =>
    liveGraphModel :=
      Informal.Graph.buildModel snapshot liveRoots (groupTitles := state.groups.toArray)
  | some (.error issues) =>
    let reasons := String.intercalate "; " (issues.toList.map fun issue =>
      s!"{issue.code}: {issue.message}")
    warnings := warnings.push
      s!"Live Blueprint validation capture failed; showing generated graph if available. {reasons}"

  let mut graphModel := liveGraphModel
  let mut diskSnapshot? : Option DiskGraphSnapshot := none

  match disk? with
  | .ok disk =>
    diskSnapshot? := some disk
    if !disk.model.nodes.isEmpty then
      if liveGraphModel.nodes.isEmpty then
        graphModel := disk.model
      else
        let resolveMod := modOfNode?.getD fun snap node => do
          let some srcLoc := diskSourceLocation? snap node | return none
          moduleFromSourceLocation? srcLoc
        graphModel ← mergeGraphModelWith disk.model liveGraphModel importedMods (resolveMod disk)
  | .error err =>
    if !liveRoots.isEmpty || manifestStamp?.isSome then
      warnings := warnings.push <|
        s!"Could not load generated Blueprint data — run `lake exe vbp build` to see the whole graph. ({err})"

  let model := graphModel.canonicalize
  if model.nodes.isEmpty then
    return { warnings }

  let nodeSet := model.nodes.foldl (init := ({} : NameSet)) fun acc node => acc.insert node.label
  let locsArr ← collectNodeLocations state diskSnapshot? model.nodes
  let locations := locsArr.foldl (init := ({} : NameMap (Lsp.DocumentUri × Lsp.Range)))
    fun acc (label, loc) => acc.insert label loc
  let fileNodes :=
    match docUri? with
    | none => #[]
    | some uri =>
      model.nodes.filterMap fun node =>
        match locations.get? node.label with
        | some (nodeUri, _) => if nodeUri == uri then some node.label else none
        | none => none
  return { model, nodeSet, locations, fileNodes, warnings }

/-- Project a cached full graph model into a k-hop neighborhood or full-graph view. -/
def projectGraphView (cached : CachedGraphModel) (params : GraphViewParams) : GraphView :=
  if cached.model.nodes.isEmpty then
    { warnings := cached.warnings, hasNodes := false }
  else
    let totalNodes := cached.model.nodes.size
    let focusInGraph := params.focus.any cached.nodeSet.contains
    let viewModel :=
      if params.fullGraph then
        cached.model
      else
        let up := params.upstreamHops.getD totalNodes
        let down := params.downstreamHops.getD totalNodes
        match params.focus.filter cached.nodeSet.contains with
        | some focus => cached.model.neighborhoodOf #[focus] up down
        | none =>
          if !cached.fileNodes.isEmpty then
            cached.model.neighborhoodOf cached.fileNodes up down
          else
            cached.model
    let locs := viewModel.nodes.filterMap fun node =>
      (cached.locations.get? node.label).map fun loc => (node.label, loc)
    let dot := viewModel.toDotWith { direction := .TB }
      (style := { bgcolor := "transparent" }) (includeLinks := false)
    {
      dot
      locs
      warnings := cached.warnings
      hasNodes := true
      totalNodes
      shownNodes := viewModel.nodes.size
      focusInGraph
    }

/-- Fast cursor-local RPC: resolves the Blueprint label at `pos` using only `snapHere`. -/
@[server_rpc_method]
def BlueprintGraph.cursorInfo (params : CursorInfoParams) : RequestM (RequestTask CursorInfo) := do
  let doc ← RequestM.readDoc
  let utf8Pos := doc.meta.text.lspPosToUtf8Pos params.pos
  RequestM.bindWaitFindSnap doc (·.endPos ≥ utf8Pos)
      (notFoundX := throw ⟨.invalidParams, s!"no snapshot found at {params.pos}"⟩) fun snapHere => do
    let opts := effectiveOptionsAt snapHere.infoTree snapHere.cmdState doc.meta.text params.pos
    let enabled := widgetEnabled opts
    let label :=
      if enabled then
        findCursorLabel snapHere.env snapHere.infoTree doc.meta.text params.pos
      else
        none
    let svgId := label.map Informal.Graph.graphNodeSvgId
    RequestM.asTask (pure { label, svgId, docVersion := doc.meta.version, enabled })

/-- Document-level graph RPC: returns a k-hop or full graph view from the cached merged model. -/
@[server_rpc_method]
def BlueprintGraph.graphView (params : GraphViewParams) : RequestM (RequestTask GraphView) := do
  let doc ← RequestM.readDoc
  let utf8Pos := doc.meta.text.lspPosToUtf8Pos params.pos
  RequestM.bindWaitFindSnap doc (·.endPos ≥ utf8Pos)
      (notFoundX := throw ⟨.invalidParams, s!"no snapshot found at {params.pos}"⟩) fun snapHere => do
    let opts := effectiveOptionsAt snapHere.infoTree snapHere.cmdState doc.meta.text params.pos
    if !widgetEnabled opts then
      return ← RequestM.asTask (pure {})
    RequestM.bindWaitFindSnap doc (·.isAtEnd)
        (notFoundX := throw ⟨.invalidParams, "no snapshot found at EOF"⟩) fun snapEnd => do
      let manifestTask ← ServerTask.IO.asTask do
        let path ← resolveManifestPath
        let (stamp?, disk?) ← readDiskGraphCached path
        return (path, stamp?, disk?)
      RequestM.mapTaskCostly manifestTask fun manifestTaskRes => do
        RequestM.checkCancelled
        let (manifestPath, stamp?, disk?) := match manifestTaskRes with
          | .ok triple => triple
          | .error err => (defaultManifestPath, none, .error err)
        let key : GraphCacheKey := {
          uri := doc.meta.uri
          version := doc.meta.version
          endPosByteIdx := snapEnd.endPos.byteIdx
          manifestPath
          manifestStamp := stamp?
        }
        let cached? ← liftM (m := IO) <| withLazyMutex graphCacheMutexRef do
          return (← graphCacheRef.get).bind fun (cachedKey, cachedModel) =>
            if cachedKey == key then some cachedModel else none
        let cached ← match cached? with
          | some cachedModel => pure cachedModel
          | none =>
            let state := informalExt.getState snapEnd.env
            let importedMods := currentAndImportedModules snapEnd.env
            let liveCapture? ←
              if state.inventory.isEmpty then
                pure none
              else
                liftM (m := IO) do
                  match ← (snapEnd.runTermElabM doc.meta Informal.Realizations.Capture.capture).toBaseIO with
                  | .ok result => pure (some result)
                  | .error err =>
                    let msg ← err.toMessageData.toString
                    pure (some (.error #[{
                      code := "widget-capture-error"
                      subject := doc.meta.uri
                      message := msg
                    }]))
            RequestM.checkCancelled
            let model ← computeGraphModel state importedMods liveCapture? stamp? disk?
              (docUri? := some doc.meta.uri)
            liftM (m := IO) <| withLazyMutex graphCacheMutexRef do
              graphCacheRef.set (some (key, model))
            pure model
        return projectGraphView cached params

structure BlueprintGraph.Props extends PanelWidgetProps where
  deriving Server.RpcEncodable

@[widget_module]
def BlueprintGraph : Component BlueprintGraph.Props where
  javascript := r#"
    import * as React from 'react'
    import { EditorContext, mapRpcError, useRpcSession } from '@leanprover/infoview'
    import GraphvizDisplay from 'widget_module:hash,GRAPHVIZ_DISPLAY_HASH'
    import Maximizable from 'widget_module:hash,MAXIMIZABLE_HASH'

    const CURSOR_INFO_RPC = 'Informal.Widget.BlueprintGraph.cursorInfo'
    const GRAPH_VIEW_RPC = 'Informal.Widget.BlueprintGraph.graphView'
    const DEFAULT_HOPS = 2
    const HOP_OPTIONS = [
      { label: '1', title: '1-hop neighborhood', value: 1 },
      { label: '2', title: '2-hop neighborhood', value: 2 },
      { label: '3', title: '3-hop neighborhood', value: 3 },
      { label: 'All', title: 'Full dependency graph', value: null },
    ]
    const CONE_OPTIONS = [
      { label: 'Both', title: 'Prerequisites and dependents', value: 'both' },
      { label: 'Deps', title: 'Prerequisites only (upstream)', value: 'up' },
      { label: 'Used', title: 'Dependents only (downstream)', value: 'down' },
    ]
    const GRAPHVIZ_OPTIONS = { useWorker: false }
    const EMPTY_LOCS = []

    const WIDGET_CSS = `
      .vbp-live-graph-panel {
        margin: 0.25rem 0;
      }
      .vbp-live-graph-summary {
        cursor: pointer;
        user-select: none;
        font-weight: 600;
        margin-bottom: 0.25rem;
      }
      .vbp-live-graph-toolbar {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 0.35rem;
        margin: 0.25rem 0 0.35rem 0;
        font-size: 0.85em;
        color: var(--vscode-descriptionForeground, inherit);
      }
      .vbp-live-graph-hops {
        display: inline-flex;
        gap: 0.2rem;
      }
      .vbp-live-graph-btn {
        border: 1px solid var(--vscode-panel-border, rgba(128, 128, 128, 0.35));
        background: var(--vscode-editor-background, transparent);
        color: var(--vscode-editor-foreground, inherit);
        border-radius: 3px;
        padding: 1px 6px;
        font-size: 0.9em;
        cursor: pointer;
      }
      .vbp-live-graph-btn:hover {
        background: var(--vscode-toolbar-hoverBackground, rgba(128, 128, 128, 0.18));
      }
      .vbp-live-graph-btn[aria-pressed="true"] {
        background: var(--vscode-button-background, #0e639c);
        color: var(--vscode-button-foreground, #ffffff);
        border-color: var(--vscode-button-background, #0e639c);
      }
      .vbp-live-graph-meta {
        opacity: 0.85;
      }
      .vbp-live-graph-focus {
        font-family: var(--vscode-editor-font-family, monospace);
        max-width: 24ch;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .vbp-live-graph {
        background: var(--vscode-editor-background, transparent);
      }
      .vbp-live-graph svg g.graph > polygon:first-of-type {
        fill: transparent;
        stroke: none;
      }
      .vbp-live-graph svg g.cluster > text {
        fill: var(--vscode-editor-foreground, currentColor);
      }
      .vbp-live-graph svg g.cluster > polygon,
      .vbp-live-graph svg g.cluster > path {
        stroke: var(--vscode-editorWidget-border, var(--vscode-panel-border, #94a3b8));
      }
      .vbp-live-graph svg g.edge > path {
        stroke: var(--vscode-descriptionForeground, #6b7280);
      }
      .vbp-live-graph svg g.edge > polygon {
        fill: var(--vscode-descriptionForeground, #6b7280);
        stroke: var(--vscode-descriptionForeground, #6b7280);
      }
    `

    const SAFE_SVG_ID_RE = /^[A-Za-z0-9_-]+$/

    function formatLabel(name) {
      if (!name) return ''
      return name.startsWith('«') && name.endsWith('»') ? name.slice(1, -1) : name
    }

    function toDotDecodedKey(name) {
      if (!name) return name
      return name
        .replace(/\\+"/g, m => '\\'.repeat((m.length - 1) * 2) + '"')
        .replace(/\\+$/g, m => '\\'.repeat(m.length * 2))
    }

    function renderButtonGroup(ariaLabel, options, activeValue, onSelect) {
      return React.createElement(
        'span',
        { className: 'vbp-live-graph-hops', role: 'group', 'aria-label': ariaLabel },
        options.map(opt => React.createElement(
          'button',
          {
            key: String(opt.label),
            type: 'button',
            className: 'vbp-live-graph-btn',
            title: opt.title,
            'aria-pressed': activeValue === opt.value ? 'true' : 'false',
            onClick: () => onSelect(opt.value),
          },
          opt.label,
        )),
      )
    }

    export default function BlueprintGraphPanel(props) {
      const ec = React.useContext(EditorContext)
      const rs = useRpcSession()
      const rsRef = React.useRef(rs)
      rsRef.current = rs
      const rawPanelId = React.useId()
      const panelId = 'vbp-lg-' + rawPanelId.replace(/[^A-Za-z0-9_-]/g, '')

      const uri = props.pos?.uri ?? ''
      const line = props.pos?.line ?? 0
      const character = props.pos?.character ?? 0
      const posKey = `${uri}:${line}:${character}`

      const [cursorState, setCursorState] = React.useState({
        uri: '',
        checkedPosKey: '',
        ready: false,
        enabled: false,
        docVersion: 0,
        currLabel: null,
        currSvgId: null,
        focusLabel: null,
        focusSvgId: null,
      })
      const [hops, setHops] = React.useState(DEFAULT_HOPS)
      const [cone, setCone] = React.useState('both')
      const [refreshSeq, setRefreshSeq] = React.useState(0)
      const [docEventSeq, setDocEventSeq] = React.useState(0)
      const [cursorRetrySeq, setCursorRetrySeq] = React.useState(0)
      const cursorRetryCountRef = React.useRef(0)
      const [graphState, setGraphState] = React.useState({
        loading: true,
        error: null,
        view: null,
      })

      // Reset bounded cursor retry counter when navigating to a new location.
      React.useEffect(() => {
        cursorRetryCountRef.current = 0
      }, [rs, uri, line, character, refreshSeq, docEventSeq])

      // Re-evaluate cursor options and document version when edits finish at a stationary cursor.
      React.useEffect(() => {
        if (!uri || !ec?.api?.subscribeServerNotifications || !ec?.events?.gotServerNotification) return
        let active = true
        ec.api.subscribeServerNotifications('$/lean/fileProgress').catch(() => {})
        const sub = ec.events.gotServerNotification.on(([method, params]) => {
          if (!active || method !== '$/lean/fileProgress') return
          if (params?.textDocument?.uri !== uri) return
          const processing = params?.processing ?? []
          if (processing.length === 0) {
            setDocEventSeq(n => n + 1)
          }
        })
        return () => {
          active = false
          sub?.dispose?.()
          ec.api.unsubscribeServerNotifications?.('$/lean/fileProgress')?.catch?.(() => {})
        }
      }, [ec, uri])

      // Fast cursor-local lookup: only waits on snapHere and returns ~70 bytes.
      React.useEffect(() => {
        if (!props.pos) return
        const ac = new AbortController()
        let retryTimer = null
        rs.call(CURSOR_INFO_RPC, { pos: { line, character } }, { abortSignal: ac.signal })
          .then(info => {
            if (ac.signal.aborted) return
            cursorRetryCountRef.current = 0
            const nextEnabled = info?.enabled !== false
            const nextLabel = nextEnabled ? (info?.label ?? null) : null
            const nextSvgId = nextEnabled ? (info?.svgId ?? null) : null
            const nextVersion = info?.docVersion ?? 0
            setCursorState(prev => {
              const sameFile = prev.uri === uri
              const nextFocus = nextLabel !== null ? nextLabel : (sameFile && nextEnabled ? prev.focusLabel : null)
              const nextFocusSvgId = nextLabel !== null ? nextSvgId : (sameFile && nextEnabled ? prev.focusSvgId : null)
              if (prev.ready && sameFile && prev.checkedPosKey === posKey
                  && prev.enabled === nextEnabled && prev.docVersion === nextVersion
                  && prev.currLabel === nextLabel && prev.currSvgId === nextSvgId
                  && prev.focusLabel === nextFocus && prev.focusSvgId === nextFocusSvgId) {
                return prev
              }
              return {
                uri,
                checkedPosKey: posKey,
                ready: true,
                enabled: nextEnabled,
                docVersion: nextVersion,
                currLabel: nextLabel,
                currSvgId: nextSvgId,
                focusLabel: nextFocus,
                focusSvgId: nextFocusSvgId,
              }
            })
          })
          .catch(() => {
            if (ac.signal.aborted) return
            // Invalidate previous option/cursor state on lookup failure so neither rendering
            // nor graphView proceeds for an unverified position; schedule bounded retry.
            setCursorState(prev => ({
              ...prev,
              uri,
              checkedPosKey: '',
              ready: false,
              enabled: false,
              currLabel: null,
              currSvgId: null,
            }))
            if (cursorRetryCountRef.current < 3) {
              cursorRetryCountRef.current += 1
              retryTimer = setTimeout(() => setCursorRetrySeq(n => n + 1), 1000)
            }
          })
        return () => {
          ac.abort()
          if (retryTimer !== null) clearTimeout(retryTimer)
        }
      }, [rs, uri, line, character, posKey, refreshSeq, docEventSeq, cursorRetrySeq])

      // Document-level graph fetch: only re-runs when cursor option is verified enabled AND
      // a graph-affecting input actually changed (ordinary cursor moves inside the same node skip graphView).
      const fullGraph = hops === null
      const effectiveFocus = fullGraph ? null : cursorState.focusLabel
      const upstreamHops = fullGraph ? null : (cone === 'down' ? 0 : hops)
      const downstreamHops = fullGraph ? null : (cone === 'up' ? 0 : hops)
      const posRef = React.useRef({ line, character })
      posRef.current = { line, character }
      const lastFetchedKeyRef = React.useRef(null)
      const optionVerified = cursorState.ready && cursorState.enabled && cursorState.uri === uri && cursorState.checkedPosKey === posKey
      const graphRequestKey = JSON.stringify([uri, cursorState.docVersion, effectiveFocus, fullGraph, upstreamHops, downstreamHops, refreshSeq])
      React.useEffect(() => {
        if (!optionVerified) return
        if (lastFetchedKeyRef.current === graphRequestKey) return
        const ac = new AbortController()
        setGraphState(prev => ({ ...prev, loading: prev.view === null, error: null }))
        rsRef.current.call(
          GRAPH_VIEW_RPC,
          { pos: posRef.current, focus: effectiveFocus, fullGraph, upstreamHops, downstreamHops },
          { abortSignal: ac.signal },
        )
          .then(view => {
            if (ac.signal.aborted) return
            lastFetchedKeyRef.current = graphRequestKey
            setGraphState({ loading: false, error: null, view })
          })
          .catch(err => {
            if (ac.signal.aborted) return
            lastFetchedKeyRef.current = null
            setGraphState(prev => ({ loading: false, error: mapRpcError(err).message, view: prev.view }))
          })
        return () => ac.abort()
      }, [optionVerified, graphRequestKey])

      const view = graphState.view
      const locs = view?.locs ?? EMPTY_LOCS
      const locMap = React.useMemo(() => {
        const m = new Map()
        for (const [label, loc] of locs) {
          m.set(toDotDecodedKey(label), loc)
        }
        return m
      }, [locs])

      // Scope focus highlight via CSS on Graphviz's emitted node id so it survives resizes and async re-renders.
      const activeSvgId = cursorState.currSvgId ?? cursorState.focusSvgId
      const focusCss = activeSvgId && SAFE_SVG_ID_RE.test(activeSvgId)
        ? `
            #${panelId} svg g.node#${activeSvgId} {
              filter: drop-shadow(0 0 4px var(--vscode-focusBorder, #007fd4));
            }
            #${panelId} svg g.node#${activeSvgId} ellipse,
            #${panelId} svg g.node#${activeSvgId} polygon {
              stroke-width: 3.2px;
            }
          `
        : ''

      const attributer = React.useCallback(function(d) {
        if (!d || typeof d !== 'object' || d.tag !== 'g' || !d.attributes
          || !String(d.attributes.class ?? '').split(/\s+/).includes('node')
          || !('key' in d) || !locMap.has(d.key)) return
        d.attributes.cursor = 'pointer'
      }, [locMap])

      const onClickNode = React.useCallback((_ev, d) => {
        if (!d || typeof d !== 'object' || !('key' in d) || !locMap.has(d.key)) return
        const [targetUri, range] = locMap.get(d.key)
        ec.revealLocation({ uri: targetUri, range })
      }, [ec, locMap])

      const countText = view && view.hasNodes
        ? (view.shownNodes < view.totalNodes
            ? `${view.shownNodes} / ${view.totalNodes} nodes`
            : `${view.totalNodes} nodes`)
        : ''

      const warnings = view?.warnings ?? []
      const warningElems = warnings.length > 0
        ? React.createElement(
            'div',
            null,
            warnings.map((w, i) => React.createElement('p', { key: i, className: 'warning' }, w)),
          )
        : null

      if (!cursorState.ready || !cursorState.enabled) {
        return null
      }
      if (!view && !graphState.error) {
        return null
      }
      if (view && !view.hasNodes && warnings.length === 0 && !graphState.error) {
        return null
      }

      let body
      if (graphState.error && !view) {
        body = React.createElement('p', { style: { color: 'var(--vscode-errorForeground, red)' } }, graphState.error)
      } else if (!view || !view.hasNodes) {
        body = React.createElement(
          React.Fragment,
          null,
          warningElems,
          graphState.error
            ? React.createElement('p', { style: { color: 'var(--vscode-errorForeground, red)' } }, graphState.error)
            : null,
        )
      } else {
        const toolbar = React.createElement(
          'div',
          { className: 'vbp-live-graph-toolbar' },
          React.createElement('span', { className: 'vbp-live-graph-meta' }, 'Hops:'),
          renderButtonGroup('Neighborhood hops', HOP_OPTIONS, hops, setHops),
          !fullGraph ? renderButtonGroup('Dependency direction', CONE_OPTIONS, cone, setCone) : null,
          React.createElement(
            'button',
            {
              type: 'button',
              className: 'vbp-live-graph-btn',
              title: 'Reload generated Blueprint data',
              'aria-label': 'Reload generated Blueprint data',
              onClick: () => setRefreshSeq(n => n + 1),
            },
            '↻',
          ),
          countText ? React.createElement('span', { className: 'vbp-live-graph-meta' }, countText) : null,
          !fullGraph && cursorState.focusLabel
            ? React.createElement(
                'span',
                {
                  className: 'vbp-live-graph-focus',
                  title: `Focused on ${formatLabel(cursorState.focusLabel)}`,
                },
                formatLabel(cursorState.focusLabel),
              )
            : null,
        )

        body = React.createElement(
          React.Fragment,
          null,
          toolbar,
          React.createElement(
            Maximizable,
            null,
            React.createElement(
              'div',
              { id: panelId, className: 'vbp-live-graph' },
              React.createElement(GraphvizDisplay, {
                dot: view.dot,
                options: GRAPHVIZ_OPTIONS,
                renderDebounceMs: 200,
                centerOnVertex: cursorState.currLabel ? toDotDecodedKey(cursorState.currLabel) : undefined,
                attributer,
                onClickNode,
              }),
            ),
            warningElems,
          ),
          graphState.error
            ? React.createElement('p', { style: { color: 'var(--vscode-errorForeground, red)' } }, graphState.error)
            : null,
        )
      }

      return React.createElement(
        'details',
        { open: true, hidden: !optionVerified, className: 'vbp-live-graph-panel' },
        React.createElement('style', null, WIDGET_CSS + focusCss),
        React.createElement(
          'summary',
          { className: 'vbp-live-graph-summary' },
          countText ? `Blueprint Graph (${countText})` : 'Blueprint Graph',
        ),
        body,
      )
    }
  "#
    |>.replace "GRAPHVIZ_DISPLAY_HASH" (toString GraphvizDisplay.javascriptHash)
    |>.replace "MAXIMIZABLE_HASH" (toString Maximizable.javascriptHash)

end Informal.Widget

show_panel_widgets [Informal.Widget.BlueprintGraph]
