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
import Verso.Doc.Concrete
import Verso.Doc.Name
import VersoManual.Basic
import VersoBlueprint.Data
import VersoBlueprint.Environment
import VersoBlueprint.Graph
import VersoBlueprint.Macros
import VersoBlueprint.PreviewManifest
import VersoBlueprint.Realizations.Capture
import VersoBlueprintVir.Widget.Resources
import Vir.Resources.Validate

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

/-- Convert a recorded source location path into a canonical `file://` document URI. -/
def sourceLocationToUri (srcLoc : Informal.Data.SourceLocation) : IO Lsp.DocumentUri := do
  let path : System.FilePath := srcLoc.path
  let absPath ←
    if path.isAbsolute then
      pure path
    else
      pure ((← IO.currentDir) / path)
  return System.Uri.pathToUri absPath.normalize

def moduleFromSourceLocation? (srcLoc : Informal.Data.SourceLocation) : IO (Option Name) := do
  let uri ← sourceLocationToUri srcLoc
  let moduleName ← Lean.Server.moduleFromDocumentUri uri
  if (toString moduleName).startsWith "external:" then
    return none
  return some moduleName

/-- Index earliest recorded fact source locations by label in a single pass. -/
def factSourceLocations (state : Environment.State) : NameMap Informal.Data.SourceLocation :=
  -- `factRecords` is stored newest-first; folding left leaves the earliest record per label.
  state.factRecords.foldl (init := ({} : NameMap Informal.Data.SourceLocation)) fun acc record =>
    match record.source with
    | some loc => acc.insert record.label loc
    | none => acc

private def inventorySourceLocation? (state : Environment.State) (label : Name) :
    Option Informal.Data.SourceLocation := do
  let node ← state.inventory.get? label
  (node.defaultCuratedSource? `statement).bind (·.source.location) <|>
    (node.defaultCuratedSource? `proof).bind (·.source.location) <|>
    (node.sources.findSome? fun source =>
      if source.destination.role == some `statement then source.source.location else none) <|>
    node.sources.findSome? (·.source.location)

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
  let factLocs := factSourceLocations state
  let mut locs := #[]
  for node in nodes do
    let some srcLoc :=
      (inventorySourceLocation? state node.label <|> factLocs.get? node.label) <|>
        disk?.bind (diskSourceLocation? · node)
      | continue
    let uri ← sourceLocationToUri srcLoc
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

/-- Non-error informational note shown under the live Blueprint graph toolbar. -/
structure GraphNote where
  message : String
  detail : Option String := none
deriving FromJson, ToJson

/-- Document-level Blueprint graph state cached across cursor moves and hop-radius switches. -/
structure CachedGraphModel where
  model : Informal.Graph.GraphModel := {}
  nodeSet : NameSet := {}
  locations : NameMap (Lsp.DocumentUri × Lsp.Range) := {}
  fileNodes : Array Name := #[]
  warnings : Array String := #[]
  notes : Array GraphNote := #[]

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
  notes : Array GraphNote := #[]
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
  let mut notes : Array GraphNote := #[]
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
  | .error (err@(.noFileOrDirectory ..)) =>
    if !liveRoots.isEmpty || manifestStamp?.isSome then
      notes := notes.push {
        message := "Showing live nodes only — run `lake exe vbp build` for the whole blueprint."
        detail := some (toString err)
      }
  | .error err =>
    if !liveRoots.isEmpty || manifestStamp?.isSome then
      warnings := warnings.push <|
        s!"Could not load generated Blueprint data — run `lake exe vbp build` to see the whole graph. ({err})"

  let model := graphModel.canonicalize
  if model.nodes.isEmpty then
    return { warnings, notes }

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
  return { model, nodeSet, locations, fileNodes, warnings, notes }

/-- Project a cached full graph model into a k-hop neighborhood or full-graph view. -/
def projectGraphView (cached : CachedGraphModel) (params : GraphViewParams) : GraphView :=
  if cached.model.nodes.isEmpty then
    { warnings := cached.warnings, notes := cached.notes, hasNodes := false }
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
      notes := cached.notes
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

/-- Content-addressed identities of the embedded VIR widget runtime and program packs. -/
structure VirWidgetManifest where
  runtimeContentId : String
  programContentId : String
deriving FromJson, ToJson

/-- Full embedded VIR widget runtime + program bytes served once per Infoview webview. -/
structure VirWidgetBundle where
  runtimeContentId : String
  runtimeManifestJson : String
  wasmBase64 : String
  programContentId : String
  irPackagesBase64 : Array String
deriving FromJson, ToJson

/-- Parameters for the document-level Cast preview RPC. -/
structure PreviewDocumentParams where
  pos : Lsp.Position
  expectedVersion? : Option Nat := none
deriving FromJson, ToJson

/-- Timing phase matching `VersoCast.Debug.Phase`. -/
structure PreviewTimingPhase where
  key : String
  label : String
  nanos : Nat
deriving FromJson, ToJson

/-- Source-map entry matching `VersoCast.SourceMap.Entry`. -/
structure PreviewSourceMapEntry where
  path : String
  range : Lsp.Range
deriving FromJson, ToJson

/-- Source map matching `VersoCast.SourceMap`. -/
structure PreviewSourceMap where
  entries : Array PreviewSourceMapEntry := #[]
deriving FromJson, ToJson

/-- Live Cast Blueprint document preview reply (cleanly indicates `hasManualDoc := false`
on pure-Lean files so no error banner is shown). -/
structure PreviewDocumentReply where
  hasManualDoc : Bool := false
  uri : Lsp.DocumentUri := ""
  version : Nat := 0
  documentJson : String := ""
  sourceMapJson : String := ""
  texPrelude : String := ""
  hasErrors : Bool := false
  timing : Array PreviewTimingPhase := #[]
deriving FromJson, ToJson

private def base64Byte (n : Nat) : UInt8 :=
  if n < 26 then ('A'.toNat + n).toUInt8
  else if n < 52 then ('a'.toNat + (n - 26)).toUInt8
  else if n < 62 then ('0'.toNat + (n - 52)).toUInt8
  else if n == 62 then '+'.toNat.toUInt8
  else '/'.toNat.toUInt8

/-- Single-allocation ASCII base64 encoder for embedded VIR WASM and IR package bytes. -/
def base64Encode (bytes : ByteArray) : String := Id.run do
  let mut out := ByteArray.emptyWithCapacity (((bytes.size + 2) / 3) * 4)
  let eqByte : UInt8 := '='.toNat.toUInt8
  let mut i := 0
  while i + 2 < bytes.size do
    let b0 := bytes[i]!.toNat
    let b1 := bytes[i + 1]!.toNat
    let b2 := bytes[i + 2]!.toNat
    out := out.push (base64Byte (b0 / 4))
    out := out.push (base64Byte (((b0 % 4) * 16) + (b1 / 16)))
    out := out.push (base64Byte (((b1 % 16) * 4) + (b2 / 64)))
    out := out.push (base64Byte (b2 % 64))
    i := i + 3
  if i < bytes.size then
    let b0 := bytes[i]!.toNat
    out := out.push (base64Byte (b0 / 4))
    if i + 1 < bytes.size then
      let b1 := bytes[i + 1]!.toNat
      out := out.push (base64Byte (((b0 % 4) * 16) + (b1 / 16)))
      out := out.push (base64Byte ((b1 % 16) * 4))
      out := out.push eqByte
    else
      out := out.push (base64Byte ((b0 % 4) * 16))
      out := out.push eqByte
      out := out.push eqByte
  return String.fromUTF8! out

/-- Build the `VirWidgetManifest` for the given VIR widget resources.
Takes an explicit parameter so Lean does not lift work into the module initializer. -/
def virWidgetManifestOf (res : Vir.Resources.ResourceSet) : Except String VirWidgetManifest := do
  let some program := res.programs[0]?
    | throw "Missing embedded VersoBlueprintVir.Widget.Program bundle"
  return {
    runtimeContentId := res.runtime.contentId
    programContentId := program.contentId
  }

/-- Build the `VirWidgetBundle` (verified runtime envelope, WASM bytes, and ordered IR package
set bytes) on demand from `res`. Taking `res` as a parameter guarantees the 2+ MB base64
encoding never runs eagerly during module initialization on native importers or opted-out files. -/
def buildVirWidgetBundleOf (res : Vir.Resources.ResourceSet) : Except String VirWidgetBundle := do
  let runtime := res.runtime
  let some wasmPath := runtime.entryPath? "wasm"
    | throw "Embedded VIR runtime bundle is missing the 'wasm' role"
  let some wasmFile := runtime.file? wasmPath
    | throw s!"Embedded VIR runtime bundle is missing payload '{wasmPath}'"
  let some program := res.programs[0]?
    | throw "Missing embedded VersoBlueprintVir.Widget.Program bundle"
  let some setPath := program.entryPath? "programSet"
    | throw "Embedded VIR widget program bundle is missing the 'programSet' role"
  let some setFile := program.file? setPath
    | throw s!"Embedded VIR widget program bundle is missing payload '{setPath}'"
  let some setText := String.fromUTF8? setFile.bytes
    | throw s!"Invalid UTF-8 in '{setPath}'"
  let setJson ← Json.parse setText
  let packages ← (← setJson.getObjVal? "packages").getArr?
  let mut irPackagesBase64 : Array String := Array.mkEmpty packages.size
  for pkg in packages do
    let path ← pkg.getObjValAs? String "path"
    let some memberFile := program.file? path
      | throw s!"Embedded VIR widget program bundle is missing member '{path}'"
    irPackagesBase64 := irPackagesBase64.push (base64Encode memberFile.bytes)
  let descriptorText := String.fromUTF8! (Vir.Resources.encodeDescriptor runtime.descriptor)
  let runtimeManifestJson :=
    "{\"contentId\":\"" ++ runtime.contentId ++ "\",\"descriptor\":" ++ descriptorText ++ "}"
  return {
    runtimeContentId := runtime.contentId
    runtimeManifestJson
    wasmBase64 := base64Encode wasmFile.bytes
    programContentId := program.contentId
    irPackagesBase64
  }

/-- Request-time accessor for the embedded Blueprint widget VIR manifest (never lifted to init). -/
def embeddedVirWidgetManifest (_ : Unit := ()) : Except String VirWidgetManifest :=
  virWidgetManifestOf VersoBlueprintVir.widgetResources

/-- Request-time encoder for the embedded Blueprint widget VIR bundle (never lifted to init). -/
def buildEmbeddedVirWidgetBundle (_ : Unit := ()) : Except String VirWidgetBundle :=
  buildVirWidgetBundleOf VersoBlueprintVir.widgetResources

private initialize virBundleCacheMutexRef : IO.Ref (Option Std.BaseMutex) ← IO.mkRef none
private initialize virBundleCacheRef : IO.Ref (Option VirWidgetBundle) ← IO.mkRef none

/-- Whether `env` defines a `Verso.Doc.VersoDoc Verso.Genre.Manual` for `modName`. -/
def hasManualDocument (env : Environment) (modName : Name) : Bool :=
  match env.find? (Verso.Doc.docName modName) with
  | some decl => decl.type == mkApp (mkConst ``Verso.Doc.VersoDoc) (mkConst ``Verso.Genre.Manual)
  | none => false

private unsafe def evalManualPartUnsafe (env : Environment) (opts : Options)
    (name : Name) : Except String (Verso.Doc.Part Verso.Genre.Manual) := do
  let some decl := env.find? name | throw "This module has no Verso document"
  unless decl.type == mkApp (mkConst ``Verso.Doc.VersoDoc) (mkConst ``Verso.Genre.Manual) do
    throw "This document does not use the Manual genre"
  let doc ← env.evalConst (Verso.Doc.VersoDoc Verso.Genre.Manual) opts name (checkMeta := false)
  pure doc.toPart

@[implemented_by evalManualPartUnsafe]
private opaque evalManualPart (env : Environment) (opts : Options)
    (name : Name) : Except String (Verso.Doc.Part Verso.Genre.Manual)

private def renderPathChild (parent kind : String) (index : Nat) : String :=
  s!"{parent}-{kind}-{index}"

private partial def collectSourceMapEntries (text : FileMap) (part : Verso.Doc.Elab.FinishedPart)
    (path : String := "part-root") (acc : Array PreviewSourceMapEntry := #[]) :
    Array PreviewSourceMapEntry :=
  let push? (acc : Array PreviewSourceMapEntry) (entryPath : String) (stx : Syntax) :=
    match text.lspRangeOfStx? stx with
    | some range => acc.push { path := entryPath, range }
    | none => acc
  match part with
  | .included name => push? acc s!"{path}-heading" name.raw
  | .mk _ title _ _ _ blocks children _ =>
    let acc := push? acc s!"{path}-heading" title
    let acc := blocks.zipIdx.foldl (init := acc) fun acc (block, idx) =>
      push? acc (renderPathChild path "block" idx) block.raw
    children.zipIdx.foldl (init := acc) fun acc (child, idx) =>
      collectSourceMapEntries text child (renderPathChild path "part" idx) acc

/-- Build the `VersoCast.SourceMap`-compatible source map from Verso's retained finished part.
Kept local to `VersoBlueprint.Widget` until `verso-cast` splits its pure-native server modules
(`VersoCast.SourceMap.Concrete`, `VersoCast.Manual.Preview.Server`) out of browser-VIR
`lean_lib VersoCast` (which cannot be C-compiled under `precompileModules := true`). -/
def buildPreviewSourceMap (env : Environment) (text : FileMap) : PreviewSourceMap :=
  let source := Verso.Doc.Concrete.docEnvironmentExt.getState env
  { entries := collectSourceMapEntries text (source.partState.partContext.toPartFrame.close text.source.rawEndPos) }

/-- Lightweight content-ID check so the Infoview webview skips re-fetching WASM/IR bytes
when its cached VIR widget runtime already matches the active Lean server. -/
@[server_rpc_method]
def BlueprintWidget.virManifest (_params : Json) : RequestM (RequestTask VirWidgetManifest) := do
  RequestM.asTask do
    match embeddedVirWidgetManifest () with
    | .ok manifest => return manifest
    | .error err => throw ⟨.internalError, err⟩

/-- Serve the embedded VIR runtime WASM and `VersoBlueprintVir.Widget.Program` IR packages
directly from Lean's compiled `.olean` resources (zero end-user disk setup). -/
@[server_rpc_method]
def BlueprintWidget.virBundle (_params : Json) : RequestM (RequestTask VirWidgetBundle) := do
  RequestM.asTask do
    let cached? ← liftM (m := IO) <| withLazyMutex virBundleCacheMutexRef virBundleCacheRef.get
    match cached? with
    | some bundle => return bundle
    | none =>
      match buildEmbeddedVirWidgetBundle () with
      | .ok bundle =>
        liftM (m := IO) <| withLazyMutex virBundleCacheMutexRef do
          virBundleCacheRef.set (some bundle)
        return bundle
      | .error err => throw ⟨.internalError, err⟩

/-- Document-level live Cast preview RPC: checks `verso.blueprint.widget` at `pos` before
waiting on EOF, quietly returns `hasManualDoc := false` on pure-Lean files, and otherwise
evaluates the checked Verso `Manual` document + `SourceMap` + `tex_prelude` + server timings. -/
@[server_rpc_method]
def BlueprintWidget.previewDocument (params : PreviewDocumentParams) :
    RequestM (RequestTask PreviewDocumentReply) := do
  let doc ← RequestM.readDoc
  if let some expected := params.expectedVersion? then
    unless expected == doc.meta.version do
      throw .fileChanged
  let utf8Pos := doc.meta.text.lspPosToUtf8Pos params.pos
  RequestM.bindWaitFindSnap doc (·.endPos ≥ utf8Pos)
      (notFoundX := throw ⟨.invalidParams, s!"no snapshot found at {params.pos}"⟩) fun snapHere => do
    let opts := effectiveOptionsAt snapHere.infoTree snapHere.cmdState doc.meta.text params.pos
    if !widgetEnabled opts then
      return ← RequestM.asTask (pure { hasManualDoc := false, uri := doc.meta.uri, version := doc.meta.version })
    let started ← IO.monoNanosNow
    RequestM.bindWaitFindSnap doc (·.isAtEnd)
        (notFoundX := throw ⟨.invalidParams, "no snapshot found at EOF"⟩) fun snapEnd => do
      let elaborated ← IO.monoNanosNow
      if !hasManualDocument snapEnd.env doc.meta.mod then
        return ← RequestM.asTask (pure { hasManualDoc := false, uri := doc.meta.uri, version := doc.meta.version })
      RequestM.bindTaskCostly doc.reporter fun _ => do
        let checked : ServerTask Kernel.Environment := snapEnd.env.checked
        RequestM.mapTaskCostly checked fun _ => do
          let kernelChecked ← IO.monoNanosNow
          RequestM.checkCancelled
          if ← (← readThe RequestContext).cancelTk.wasCancelledByEdit then
            throw .fileChanged
          let current ← RequestM.readDoc
          unless doc.meta.uri == current.meta.uri && doc.meta.version == current.meta.version do
            throw .fileChanged
          let errors := (← doc.collectCurrentDiagnostics).any
            (fun diagnostic => diagnostic.severity? == some .error)
          let endOpts := (snapEnd.cmdState.scopes.head?.map (·.opts)).getD {}
          let part ← match evalManualPart snapEnd.env endOpts (Verso.Doc.docName doc.meta.mod) with
            | .ok part => pure part
            | .error msg => throw ⟨.invalidParams, msg⟩
          let evaluated ← IO.monoNanosNow
          RequestM.checkCancelled
          if ← (← readThe RequestContext).cancelTk.wasCancelledByEdit then
            throw .fileChanged
          let currentAfter ← RequestM.readDoc
          unless doc.meta.uri == currentAfter.meta.uri && doc.meta.version == currentAfter.meta.version do
            throw .fileChanged
          let documentJson := (toJson part).compress
          let sourceMapJson := (toJson (buildPreviewSourceMap snapEnd.env doc.meta.text)).compress
          let texPrelude := Informal.Macros.texPreludeOfEnv snapEnd.env
          let encoded ← IO.monoNanosNow
          let timing : Array PreviewTimingPhase := #[
            { key := "snapshot-wait", label := "Snapshot", nanos := elaborated - started },
            { key := "checked-wait", label := "Check", nanos := kernelChecked - elaborated },
            { key := "evaluate", label := "Evaluate", nanos := evaluated - kernelChecked },
            { key := "encode", label := "Encode", nanos := encoded - evaluated }
          ]
          return {
            hasManualDoc := true
            uri := doc.meta.uri
            version := doc.meta.version
            documentJson
            sourceMapJson
            texPrelude
            hasErrors := errors
            timing
          }

structure BlueprintGraph.Props extends PanelWidgetProps where
  deriving Server.RpcEncodable

@[widget_module]
def BlueprintGraph : Component BlueprintGraph.Props where
  javascript := (include_str "blueprint-widget-host.mjs")
    |>.replace "GRAPHVIZ_DISPLAY_HASH" (toString GraphvizDisplay.javascriptHash)
    |>.replace "MAXIMIZABLE_HASH" (toString Maximizable.javascriptHash)

end Informal.Widget

show_panel_widgets [Informal.Widget.BlueprintGraph]
