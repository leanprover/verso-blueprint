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
import VersoBlueprintRuntime.BlockHeader
import VersoBlueprint.Data
import VersoBlueprint.Docstring.Compiled
import VersoBlueprint.Docstring.Manual
import VersoBlueprint.Environment
import VersoBlueprint.Graph
import VersoBlueprint.Informal.Block.Render
import VersoBlueprint.Informal.ExternalCode
import VersoBlueprint.Macros
import VersoBlueprint.PreviewManifest
import VersoBlueprint.ProvedStatus
import VersoBlueprint.Realizations.Capture
import VersoBlueprintVir.Widget.Resources
import Vir.Resources.Validate

namespace Informal.Widget

open Lean Elab Command Server
open ProofWidgets
open Informal Data Environment

deriving instance Lean.ToJson, Lean.FromJson for
  VersoBlueprint.BlockHeader.BlockKind,
  VersoBlueprint.BlockHeader.BlockHeaderLocation,
  VersoBlueprint.BlockHeader.BlockHeaderDecl,
  VersoBlueprint.BlockHeader.BlockHeader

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

private def findCursorLabelCore (env : Lean.Environment) (infoTree : Elab.InfoTree)
    (fileMap : FileMap) (lspPos : Lsp.Position) (requireDecl : Bool) : Option Name :=
  let utf8Pos := fileMap.lspPosToUtf8Pos lspPos
  let nodeAtSyntax? :=
    (infoTree.deepestNodes fun _ctxt info _arr =>
      match info with
      | .ofCustomInfo ⟨stx, data⟩ => do
        let nodeInfo ← data.get? Data.NodeInfo
        guard (!requireDecl || nodeInfo.decl?.isSome)
        guard (stx.getRange?.map (fun r => r.start ≤ utf8Pos && utf8Pos ≤ r.stop) |>.getD false)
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

/-- Resolve the Blueprint node label under the cursor from InfoTree entries and declaration ranges. -/
def findCursorLabel (env : Lean.Environment) (infoTree : Elab.InfoTree)
    (fileMap : FileMap) (lspPos : Lsp.Position) : Option Name :=
  findCursorLabelCore env infoTree fileMap lspPos (requireDecl := false)

/-- Resolve the Blueprint node label for a Lean declaration (`@[blueprint]`) under the cursor,
requiring declaration-bearing `NodeInfo` so non-canonical `#docs` directives stay excluded. -/
def findCursorDeclLabel (env : Lean.Environment) (infoTree : Elab.InfoTree)
    (fileMap : FileMap) (lspPos : Lsp.Position) : Option Name :=
  findCursorLabelCore env infoTree fileMap lspPos (requireDecl := true)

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
  statementLocationsByLabel : Std.HashMap Name Informal.Data.SourceLocation := {}
  numbersByLabel : Std.HashMap Name String := {}
  captionsByLabel : Std.HashMap Name String := {}
  kindsByLabel : Std.HashMap Name Informal.Data.NodeKind := {}
  texPrelude : String := ""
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
  let statementLocationsByLabel := file.previews.foldl (init := {}) fun acc entry =>
    if entry.targetKind == .block && entry.facet == .statement && !acc.contains entry.label then
      match entry.sourceLocation.location with
      | some loc => acc.insert entry.label loc
      | none => acc
    else
      acc
  let numbersByLabel := file.nodes.foldl (init := {}) fun acc row =>
    match (index.primaryEntry? row).bind (·.displayLabel) with
    | some display =>
      let trimmed := display.trimAscii.toString
      if trimmed.isEmpty then acc else acc.insert row.label trimmed
    | none => acc
  let captionsByLabel := file.nodes.foldl (init := {}) fun acc row =>
    match (index.primaryEntry? row).bind (·.displayCaption) with
    | some cap =>
      let trimmed := cap.trimAscii.toString
      if trimmed.isEmpty then acc else acc.insert row.label trimmed
    | none => acc
  let kindsByLabel := file.nodes.foldl (init := {}) fun acc row =>
    match (index.primaryEntry? row).bind (·.kind) <|> row.bodyless.bind (·.kind) with
    | some kind => acc.insert row.label kind
    | none => acc
  let model :=
    match file.graphs with
    | #[single] =>
      let m := single.toModel
      if m.nodes.isEmpty then file.toGraphModel else m
    | _ => file.toGraphModel
  { model, locationsByKey, locationsByLabel, statementLocationsByLabel, numbersByLabel,
    captionsByLabel, kindsByLabel, texPrelude := file.texPrelude }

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
  snapEndPos : Nat := 0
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
  /-- Color theme requested by the editor (`light`, `dark`, or `hc`). -/
  theme : Option VersoBlueprint.GraphTheme := none
deriving FromJson, ToJson

/-- Canonical public display label for a Blueprint node `Name`, matching `Renderer.lean`. -/
def publicNodeLabel (label : Name) : String :=
  let raw := label.toString (escape := false)
  if raw.startsWith "«" && raw.endsWith "»" && raw.length ≥ 2 then
    ((raw.drop 1).dropEnd 1).toString
  else
    raw

/-- Clickable node location entry returned by `BlueprintGraph.graphView`. -/
structure GraphNodeLoc where
  label : Name
  publicLabel : String
  uri : Lsp.DocumentUri
  range : Lsp.Range
deriving FromJson, ToJson

/-- Rendered Blueprint graph view returned by `BlueprintGraph.graphView`. -/
structure GraphView where
  dot : String := ""
  locs : Array GraphNodeLoc := #[]
  warnings : Array String := #[]
  notes : Array GraphNote := #[]
  hasNodes : Bool := false
  totalNodes : Nat := 0
  shownNodes : Nat := 0
  focusInGraph : Bool := false
  docVersion : Nat := 0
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
      (cached.locations.get? node.label).map fun (uri, range) =>
        { label := node.label, publicLabel := publicNodeLabel node.label, uri, range }
    let dot := viewModel.toDotWith { direction := .TB }
      (style := { bgcolor := "transparent", theme := params.theme.getD .light }) (includeLinks := false)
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

/-- Snapshot selection predicate for cursor-anchored widget RPCs:
- Inside the document (`utf8Pos < sourceEndPos`), require strict `snapEndPos > utf8Pos` so cursor
  position `(line, 0)` at the start of a command/block selects that command's snapshot instead of
  the preceding command's trailing boundary.
- At exact EOF (`utf8Pos ≥ sourceEndPos`), use inclusive `snapEndPos ≥ utf8Pos` so files without a
  trailing newline select the final substantive declaration/block snapshot instead of the empty
  terminal EOI snapshot. -/
def snapshotMatchesCursor
    (sourceEndPos utf8Pos snapEndPos : String.Pos.Raw) (isAtEnd : Bool) : Bool :=
  if utf8Pos ≥ sourceEndPos then
    snapEndPos ≥ utf8Pos || isAtEnd
  else
    snapEndPos > utf8Pos || isAtEnd

/-- Fast cursor-local RPC: resolves the Blueprint label at `pos` using only `snapHere`. -/
@[server_rpc_method]
def BlueprintGraph.cursorInfo (params : CursorInfoParams) : RequestM (RequestTask CursorInfo) := do
  let doc ← RequestM.readDoc
  let utf8Pos := doc.meta.text.lspPosToUtf8Pos params.pos
  let sourceEndPos : String.Pos.Raw := ⟨doc.meta.text.source.utf8ByteSize⟩
  RequestM.bindWaitFindSnap doc (fun s => snapshotMatchesCursor sourceEndPos utf8Pos s.endPos s.isAtEnd)
      (notFoundX := throw ⟨.invalidParams, s!"no snapshot found at {params.pos}"⟩) fun snapHere => do
    let opts := effectiveOptionsAt snapHere.infoTree snapHere.cmdState doc.meta.text params.pos
    let enabled := widgetEnabled opts
    let label :=
      if enabled then
        findCursorLabel snapHere.env snapHere.infoTree doc.meta.text params.pos
      else
        none
    let svgId := label.map Informal.Graph.graphNodeSvgId
    RequestM.asTask (pure {
      label, svgId, docVersion := doc.meta.version, snapEndPos := snapHere.endPos.byteIdx, enabled
    })

/-- Document-level graph RPC: returns a k-hop or full graph view from the cached merged model. -/
@[server_rpc_method]
def BlueprintGraph.graphView (params : GraphViewParams) : RequestM (RequestTask GraphView) := do
  let doc ← RequestM.readDoc
  let utf8Pos := doc.meta.text.lspPosToUtf8Pos params.pos
  let sourceEndPos : String.Pos.Raw := ⟨doc.meta.text.source.utf8ByteSize⟩
  RequestM.bindWaitFindSnap doc (fun s => snapshotMatchesCursor sourceEndPos utf8Pos s.endPos s.isAtEnd)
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
        return { projectGraphView cached params with docVersion := doc.meta.version }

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
  nodeHeadersJson : String := "[]"
  texPrelude : String := ""
  hasErrors : Bool := false
  timing : Array PreviewTimingPhase := #[]
deriving FromJson, ToJson

/-- Parameters for the cursor-local Blueprint statement card RPC (plain `.lean` files). -/
structure CursorCardParams where
  pos : Lsp.Position
  label : Name
  expectedVersion? : Option Nat := none
deriving FromJson, ToJson

/-- Live Blueprint statement card reply for a `@[blueprint]` declaration in a plain `.lean` file. -/
structure CursorCardReply where
  found : Bool := false
  uri : Lsp.DocumentUri := ""
  version : Nat := 0
  headerJson : String := ""
  statementDocumentJson : Option String := none
  texPrelude : String := ""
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

private def filePathToUri (pathStr : String) : IO Lsp.DocumentUri := do
  let path : System.FilePath := pathStr
  let absPath ←
    if path.isAbsolute then
      pure path
    else
      pure ((← IO.currentDir) / path)
  return System.Uri.pathToUri absPath.normalize

/-- Remap a recorded `SourceLocation` into the active checkout when possible:
1. Prefer `Lean.Server.documentUriFromModule?` for an explicit `moduleName?` (e.g. from live
   inventory/document metadata).
2. Otherwise, if `srcLoc.path` points outside `IO.currentDir` (for instance, a manifest built in
   another worktree), check longest-to-shortest relative path suffixes under `IO.currentDir`.
3. Fall back to the canonical `file://` URI for `srcLoc.path`. -/
private def resolveActiveSourceUri (srcLoc : Informal.Data.SourceLocation)
    (moduleName? : Option Name := none) : IO Lsp.DocumentUri := do
  if let some modName := moduleName? then
    if !modName.isAnonymous then
      if let some uri ← Lean.Server.documentUriFromModule? modName then
        return uri
  let path : System.FilePath := srcLoc.path
  let cwd ← IO.currentDir
  let normCwd := cwd.normalize
  let absPath := (if path.isAbsolute then path else cwd / path).normalize
  let sep := System.FilePath.pathSeparator.toString
  let cwdPrefix := normCwd.toString ++ sep
  let worktreesPrefix := cwdPrefix ++ ".worktrees" ++ sep
  if absPath.toString.startsWith cwdPrefix && !absPath.toString.startsWith worktreesPrefix then
    return System.Uri.pathToUri absPath
  let comps := absPath.components.filter fun c => !c.isEmpty && c != "/" && c != "\\"
  let mut i := 0
  while i < comps.length do
    let rel := System.mkFilePath (comps.drop i)
    let candidate := (normCwd / rel).normalize
    if !candidate.toString.startsWith worktreesPrefix then
      if ← candidate.pathExists then
        return System.Uri.pathToUri candidate
    i := i + 1
  return System.Uri.pathToUri absPath

private def sourceLocationToHeaderLoc (srcLoc : Informal.Data.SourceLocation)
    (moduleName? : Option Name := none) :
    IO VersoBlueprint.BlockHeader.BlockHeaderLocation := do
  let uri ← resolveActiveSourceUri srcLoc moduleName?
  let r := srcLoc.range
  return {
    uri
    line := r.start.line
    character := r.start.character
    endLine := r.end.line
    endCharacter := r.end.character
  }

private def declHeaderLocation? (env : Environment) (currentDocUri? : Option Lsp.DocumentUri)
    (decl : Data.ExternalRef) : IO (Option VersoBlueprint.BlockHeader.BlockHeaderLocation) := do
  let range? := (declarationRanges? env decl.canonical).map (·.selectionRange)
    <|> decl.selectionRange? <|> decl.range?
  let some range := range? | return none
  let r := range.toLspRange
  -- Prefer active-workspace module URI resolution over `.olean`-recorded source paths so
  -- imported artifacts built in another worktree always open the current checkout's file.
  let fromEnvMod? : Option String ←
    if env.contains decl.canonical then
      match env.getModuleIdxFor? decl.canonical with
      | some idx => Lean.Server.documentUriFromModule? (env.header.moduleNames[idx.toNat]!)
      | none => pure currentDocUri?
    else
      pure none
  let uri? : Option String ←
    match fromEnvMod? with
    | some uri => pure (some uri)
    | none =>
      let fromProvMod? ← match decl.provenance.moduleName? with
        | some modName => Lean.Server.documentUriFromModule? modName
        | none => pure none
      match fromProvMod? with
      | some uri => pure (some uri)
      | none =>
        match decl.provenance.sourcePath? with
        | some p => some <$> filePathToUri p
        | none => pure none
  return uri?.map fun uri => {
    uri
    line := r.start.line
    character := r.start.character
    endLine := r.end.line
    endCharacter := r.end.character
  }

/-- Batch-inspect checked `ProvedStatus` for declarations referenced by the widget so
badges accurately distinguish proved (`✓`) from sorry/incomplete (`⚠`) declarations. -/
private def checkDeclProvedStatuses (env : Environment) (names : Array Name) :
    IO (Std.HashMap Name Data.ProvedStatus) := do
  if names.isEmpty then
    return {}
  try
    let (statuses, _) ← (do
      let session ← Data.newSorryInspectionSession
      session.prepare names
      let mut out : Std.HashMap Name Data.ProvedStatus := {}
      for name in names do
        let status ← session.analyzeDeclaration name
        out := out.insert name status
      return out : CoreM (Std.HashMap Name Data.ProvedStatus)).toIO
        { fileName := "<widget>", fileMap := default } { env }
    return statuses
  catch _ =>
    return {}

private partial def flattenWidgetBlocks (blocks : Array (Verso.Doc.Block Verso.Genre.Manual))
    (acc : Array (Verso.Doc.Block Verso.Genre.Manual) := #[]) :
    Array (Verso.Doc.Block Verso.Genre.Manual) :=
  blocks.foldl (fun a block =>
    match block with
    | .concat children => flattenWidgetBlocks children a
    | other => a.push other) acc

private def isTransparentWidgetBlock (extName : Name) (data : Json) : Bool :=
  if extName == ``Informal.Block.groupMetadata then
    true
  else if extName == `Informal.Block.externalMarkup then
    match data.getObjValAs? String "display" with
    | .ok "hidden" => true
    | .ok _ => false
    | .error _ => true
  else
    false

private partial def collectPartInformalUsage (part : Verso.Doc.Part Verso.Genre.Manual) :
    Array Name × Std.HashMap Name (Array Nat) := Id.run do
  let pushLabel (labels : Array Name) (seen : NameSet) (label : Name) : Array Name × NameSet :=
    if seen.contains label then (labels, seen) else (labels.push label, seen.insert label)
  let recordDetached (m : Std.HashMap Name (Array Nat)) (label : Name) (occIdx : Nat) :
      Std.HashMap Name (Array Nat) :=
    let cur := m.getD label #[]
    if cur.contains occIdx then m else m.insert label (cur.push occIdx)
  let rec visitBlocks (blocks : Array (Verso.Doc.Block Verso.Genre.Manual))
      (labels : Array Name) (seen : NameSet)
      (proofCounts : Std.HashMap Name Nat) (detachedProofs : Std.HashMap Name (Array Nat)) :
      Array Name × NameSet × Std.HashMap Name Nat × Std.HashMap Name (Array Nat) := Id.run do
    let flat := flattenWidgetBlocks blocks
    let mut labels := labels
    let mut seen := seen
    let mut proofCounts := proofCounts
    let mut detachedProofs := detachedProofs
    let mut prevStmtLabel? : Option Name := none
    for block in flat do
      match block with
      | .other ext children =>
        if isTransparentWidgetBlock ext.name ext.data then
          -- Hidden markup and group metadata are invisible in rendered output and preserve adjacency.
          pure ()
        else if ext.name == `Informal.Block.informal then
          let label? : Option Name :=
            match ext.data.getObjValAs? Name "label" with
            | .ok n => some n
            | .error _ => (ext.data.getObjValAs? String "label").toOption.map Name.mkSimple
          let role? := (ext.data.getObjValAs? String "role").toOption
          let isProof := role? == some "proof"
          if let some label := label? then
            let (l', s') := pushLabel labels seen label
            labels := l'
            seen := s'
            if isProof then
              let occIdx := proofCounts.getD label 0
              proofCounts := proofCounts.insert label (occIdx + 1)
              if prevStmtLabel? != some label then
                detachedProofs := recordDetached detachedProofs label occIdx
              prevStmtLabel? := some label
            else
              prevStmtLabel? := some label
          else
            prevStmtLabel? := none
        else if ext.name == `Informal.Block.informalCode ||
            ext.name == `Informal.Block.informalForeignCode then
          let label? : Option Name :=
            match ext.data.getObjValAs? Name "label" with
            | .ok n => some n
            | .error _ => (ext.data.getObjValAs? String "label").toOption.map Name.mkSimple
          prevStmtLabel? := label?
        else
          prevStmtLabel? := none
        let (l', s', pc', d') := visitBlocks children labels seen proofCounts detachedProofs
        labels := l'; seen := s'; proofCounts := pc'; detachedProofs := d'
      | .blockquote children =>
        prevStmtLabel? := none
        let (l', s', pc', d') := visitBlocks children labels seen proofCounts detachedProofs
        labels := l'; seen := s'; proofCounts := pc'; detachedProofs := d'
      | .ul items | .ol _ items =>
        prevStmtLabel? := none
        for item in items do
          let (l', s', pc', d') := visitBlocks item.contents labels seen proofCounts detachedProofs
          labels := l'; seen := s'; proofCounts := pc'; detachedProofs := d'
      | .dl items =>
        prevStmtLabel? := none
        for item in items do
          let (l', s', pc', d') := visitBlocks item.desc labels seen proofCounts detachedProofs
          labels := l'; seen := s'; proofCounts := pc'; detachedProofs := d'
      | _ =>
        prevStmtLabel? := none
    return (labels, seen, proofCounts, detachedProofs)
  let rec visitPart (p : Verso.Doc.Part Verso.Genre.Manual)
      (labels : Array Name) (seen : NameSet)
      (proofCounts : Std.HashMap Name Nat) (detachedProofs : Std.HashMap Name (Array Nat)) :
      Array Name × NameSet × Std.HashMap Name Nat × Std.HashMap Name (Array Nat) := Id.run do
    let (l1, s1, pc1, d1) := visitBlocks p.content labels seen proofCounts detachedProofs
    let mut labels := l1
    let mut seen := s1
    let mut proofCounts := pc1
    let mut detachedProofs := d1
    for sub in p.subParts do
      let (l2, s2, pc2, d2) := visitPart sub labels seen proofCounts detachedProofs
      labels := l2; seen := s2; proofCounts := pc2; detachedProofs := d2
    return (labels, seen, proofCounts, detachedProofs)
  let (outLabels, _, _, outDetached) := visitPart part #[] {} {} {}
  return (outLabels, outDetached)

private def buildHeaderDeclPills (env : Environment) (currentDocUri? : Option Lsp.DocumentUri)
    (statuses : Std.HashMap Name Data.ProvedStatus) (refs : Array Data.ExternalRef) :
    IO (Array VersoBlueprint.BlockHeader.BlockHeaderDecl) := do
  let mut decls : Array VersoBlueprint.BlockHeader.BlockHeaderDecl := Array.mkEmpty refs.size
  for decl in refs do
    let checkedDecl :=
      match decl.provedStatus with
      | some _ => decl
      | none =>
        match statuses.get? decl.canonical with
        | some st => { decl with provedStatus := some st }
        | none => decl
    let badge := Informal.ExternalCode.headerBadgeForDecl checkedDecl
    let location? ← declHeaderLocation? env currentDocUri? checkedDecl
    decls := decls.push {
      name := checkedDecl.canonical.toString (escape := false)
      badge? := some badge
      location?
    }
  return decls

/-- Build the shared `VersoBlueprint.BlockHeader.BlockHeader` for `label` from live
environment state, checked declaration statuses, and an optional cached disk snapshot. -/
def buildBlockHeaderForLabel (env : Environment) (state : Environment.State)
    (disk? : Option DiskGraphSnapshot) (currentDocUri? : Option Lsp.DocumentUri)
    (label : Name)
    (checkedStatuses? : Option (Std.HashMap Name Data.ProvedStatus) := none)
    (detachedProofIndices : Array Nat := #[]) : IO (Option VersoBlueprint.BlockHeader.BlockHeader) := do
  let inv? := state.inventory.get? label
  let diskKind? := disk?.bind (·.kindsByLabel.get? label)
  let diskStmtLoc? := disk?.bind (·.statementLocationsByLabel.get? label)
  let diskAnyLoc? := disk?.bind (·.locationsByLabel.get? label)
  if inv?.isNone && diskKind?.isNone && diskStmtLoc?.isNone && diskAnyLoc?.isNone then
    return none
  -- Explicit live kind edits beat disk metadata; an inferred `@[blueprint]` kind defers to
  -- the authored manifest kind when present.
  let explicitLiveKind? := inv?.bind fun node => if node.kindIsExplicit then some node.kind else none
  let inferredLiveKind? := inv?.map (·.kind)
  let kind : VersoBlueprint.BlockHeader.BlockKind :=
    match explicitLiveKind? <|> diskKind? <|> inferredLiveKind? with
    | some nodeKind => Informal.BlockKindRenderStyle.ofNodeKind nodeKind
    | none => .lemma
  let labelStr := Data.Label.publicString label
  let numberText? := disk?.bind (·.numbersByLabel.get? label)
  -- Derive caption from an explicit live kind edit so stale manifest captions never stick.
  let captionText? :=
    if explicitLiveKind?.isSome then none else disk?.bind (·.captionsByLabel.get? label)
  -- Populate `statementLocation?` strictly from a real Blueprint statement occurrence
  -- (excluding `.ownDocstring` attribute registrations, proofs, and arbitrary facts),
  -- falling back to an empty statement directive's recorded `blueprint.directive` fact,
  -- and resolving each location from its own provenance (never substituting an attribute's `ownerModule`).
  let liveStmtSrc? : Option (Informal.Data.SourceLocation × Option Name) :=
    let fromSources? :=
      inv?.bind fun node =>
        let fromCurated? :=
          match node.defaultCuratedSource? `statement with
          | some src =>
            if src.payload matches .ownDocstring _ then none
            else src.source.location.map (·, none)
          | none => none
        fromCurated? <|>
          node.sources.findSome? fun src =>
            if src.destination.role == some `statement && !(src.payload matches .ownDocstring _) then
              src.source.location.map (·, none)
            else
              none
    let fromDirectiveFact? :=
      -- `factRecords` is newest-first; fold left so the earliest statement directive wins.
      state.factRecords.foldl (init := (none : Option (Informal.Data.SourceLocation × Option Name))) fun acc rec =>
        if rec.label == label && rec.id.producer == `blueprint.directive &&
            rec.nativeAssociations.any (·.placement == `statement) then
          match rec.source with
          | some loc => some (loc, some rec.id.moduleName)
          | none => acc
        else
          acc
    fromSources? <|> fromDirectiveFact?
  let stmtSrc? : Option (Informal.Data.SourceLocation × Option Name) :=
    liveStmtSrc? <|> (diskStmtLoc?.map (·, none))
  let statementLocation? ← match stmtSrc? with
    | some (loc, modName?) => some <$> sourceLocationToHeaderLoc loc modName?
    | none => pure none
  let (stmtRefs, proofRefs) :=
    match inv? with
    | some node => (node.nativeRefsOn `statement, node.nativeRefsOn `proof)
    | none => (#[], #[])
  let statuses ← match checkedStatuses? with
    | some s => pure s
    | none =>
      let mut toCheck : Array Name := #[]
      let mut seen : NameSet := {}
      for d in stmtRefs ++ proofRefs do
        if d.provedStatus.isNone && d.present && env.contains d.canonical && !seen.contains d.canonical then
          seen := seen.insert d.canonical
          toCheck := toCheck.push d.canonical
      checkDeclProvedStatuses env toCheck
  let decls ← buildHeaderDeclPills env currentDocUri? statuses stmtRefs
  let proofDecls ← buildHeaderDeclPills env currentDocUri? statuses proofRefs
  let baseHeader : VersoBlueprint.BlockHeader.BlockHeader := {
    label := labelStr
    kind
    numberText?
    captionText?
    statementLocation?
    decls
    proofDecls
  }
  let (proofOf?, detachedProofIndices?) :=
    if detachedProofIndices.isEmpty then
      (none, none)
    else
      (some (if numberText?.isSome then baseHeader.displayTitle else labelStr),
        some detachedProofIndices)
  return some { baseHeader with proofOf?, detachedProofIndices? }

/-- Collect shared `BlockHeader` records only for the Blueprint labels actually rendered
by `part`, computing checked `ProvedStatus` once per document. -/
def collectDocumentBlockHeaders (env : Environment) (state : Environment.State)
    (disk? : Option DiskGraphSnapshot) (currentDocUri? : Option Lsp.DocumentUri)
    (part : Verso.Doc.Part Verso.Genre.Manual) :
    IO (Array VersoBlueprint.BlockHeader.BlockHeader) := do
  let (labels, detachedProofs) := collectPartInformalUsage part
  if labels.isEmpty then
    return #[]
  let mut declsToCheck : Array Name := #[]
  let mut seenDecls : NameSet := {}
  for label in labels do
    if let some node := state.inventory.get? label then
      for decl in node.nativeRefsOn `statement ++ node.nativeRefsOn `proof do
        if decl.provedStatus.isNone && decl.present && env.contains decl.canonical && !seenDecls.contains decl.canonical then
          seenDecls := seenDecls.insert decl.canonical
          declsToCheck := declsToCheck.push decl.canonical
  let statuses ← checkDeclProvedStatuses env declsToCheck
  let mut headers : Array VersoBlueprint.BlockHeader.BlockHeader := Array.mkEmpty labels.size
  for label in labels do
    let detachedIndices := detachedProofs.getD label #[]
    if let some header ← buildBlockHeaderForLabel env state disk? currentDocUri? label
        (checkedStatuses? := some statuses)
        (detachedProofIndices := detachedIndices) then
      headers := headers.push header
  return headers

/-- Read a declaration's own direct compiled docstring matching `expectedFormat`, rejecting
`@[inherit_doc]` targets and format mismatches (matching `Realizations.Capture`). -/
private def directOwnDocstring? (env : Environment) (canonical : Name) (expectedFormat : Name) :
    IO (Option (String ⊕ Lean.VersoDocString)) := do
  let .ok direct := Informal.Docstring.directCompiled env canonical | return none
  unless Informal.Docstring.isNonEmpty direct do return none
  let actualFormat := match direct with
    | .inl _ => `docstring
    | .inr _ => `versodocstring
  unless actualFormat == expectedFormat do return none
  let effective? ← Lean.findInternalDocString? env canonical (includeBuiltin := false)
  match direct, effective? with
  | .inl markdown, some (.inl effective) =>
    if unsafe ptrEq markdown effective then return some direct else return none
  | .inr verso, some (.inr effective) =>
    if unsafe ptrEq verso effective then return some direct else return none
  | _, _ => return none

/-- Build a minimal `Verso.Doc.Part Verso.Genre.Manual` for a node's statement body
(selecting the unique curated statement source via `defaultCuratedSource?` so ambiguous
authored editions do not fall back to an unrelated docstring) for cursor-local preview. -/
def buildCursorStatementPart? (env : Environment) (node : Data.NodeInventory) :
    IO (Option (Verso.Doc.Part Verso.Genre.Manual)) := do
  let blocks? : Option (Array (Verso.Doc.Block Verso.Genre.Manual)) ←
    match node.defaultCuratedSource? `statement with
    | none => pure none
    | some src =>
      match src.payload with
      | .prose body =>
        pure (if body.hasBody then some body.blocks else none)
      | .attachedDocstring sel =>
        match ← directOwnDocstring? env sel.canonical src.format with
        | some doc =>
          let blocks := Informal.Docstring.manualBlocks doc
          pure (if blocks.isEmpty then none else some blocks)
        | none => pure none
      | .ownDocstring owner =>
        match ← directOwnDocstring? env owner.canonical src.format with
        | some doc =>
          let blocks := Informal.Docstring.manualBlocks doc
          pure (if blocks.isEmpty then none else some blocks)
        | none => pure none
      | _ => pure none
  return blocks?.map fun blocks =>
    { title := #[], titleString := "", metadata := none, content := blocks, subParts := #[] }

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
  let sourceEndPos : String.Pos.Raw := ⟨doc.meta.text.source.utf8ByteSize⟩
  RequestM.bindWaitFindSnap doc (fun s => snapshotMatchesCursor sourceEndPos utf8Pos s.endPos s.isAtEnd)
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
          let manifestPath ← resolveManifestPath
          let (_, diskRes) ← readDiskGraphCached manifestPath
          let disk? := diskRes.toOption
          let bpState := informalExt.getState snapEnd.env
          let nodeHeaders ← collectDocumentBlockHeaders snapEnd.env bpState disk? (some doc.meta.uri) part
          let documentJson := (toJson part).compress
          let sourceMapJson := (toJson (buildPreviewSourceMap snapEnd.env doc.meta.text)).compress
          let nodeHeadersJson := (toJson nodeHeaders).compress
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
            nodeHeadersJson
            texPrelude
            hasErrors := errors
            timing
          }

/-- Cursor-local Blueprint statement card RPC for plain `.lean` files: returns the shared
`BlockHeader` (kind, number, status badges, clickable statement/decl locations) plus any
available Verso statement body (`statementDocumentJson`) without waiting on EOF. -/
@[server_rpc_method]
def BlueprintWidget.cursorCard (params : CursorCardParams) :
    RequestM (RequestTask CursorCardReply) := do
  let doc ← RequestM.readDoc
  if let some expected := params.expectedVersion? then
    unless expected == doc.meta.version do
      throw .fileChanged
  let utf8Pos := doc.meta.text.lspPosToUtf8Pos params.pos
  let sourceEndPos : String.Pos.Raw := ⟨doc.meta.text.source.utf8ByteSize⟩
  RequestM.bindWaitFindSnap doc (fun s => snapshotMatchesCursor sourceEndPos utf8Pos s.endPos s.isAtEnd)
      (notFoundX := throw ⟨.invalidParams, s!"no snapshot found at {params.pos}"⟩) fun snapHere => do
    let opts := effectiveOptionsAt snapHere.infoTree snapHere.cmdState doc.meta.text params.pos
    if !widgetEnabled opts then
      return ← RequestM.asTask (pure { found := false, uri := doc.meta.uri, version := doc.meta.version })
    RequestM.asTask do
      RequestM.checkCancelled
      if ← (← readThe RequestContext).cancelTk.wasCancelledByEdit then
        throw .fileChanged
      let current ← RequestM.readDoc
      unless doc.meta.uri == current.meta.uri && doc.meta.version == current.meta.version do
        throw .fileChanged
      -- Verify the requested label actually matches a `@[blueprint]` declaration at `pos`
      -- on this snapshot so edits cannot bind a stale label and `#docs` directives stay excluded.
      unless findCursorDeclLabel snapHere.env snapHere.infoTree doc.meta.text params.pos == some params.label do
        return { found := false, uri := doc.meta.uri, version := doc.meta.version }
      let manifestPath ← resolveManifestPath
      let (_, diskRes) ← readDiskGraphCached manifestPath
      let disk? := diskRes.toOption
      let bpState := informalExt.getState snapHere.env
      let some header ← buildBlockHeaderForLabel snapHere.env bpState disk? (some doc.meta.uri) params.label
        | return { found := false, uri := doc.meta.uri, version := doc.meta.version }
      let stmtPart? ← match bpState.inventory.get? params.label with
        | some node => buildCursorStatementPart? snapHere.env node
        | none => pure none
      RequestM.checkCancelled
      let currentAfter ← RequestM.readDoc
      unless doc.meta.uri == currentAfter.meta.uri && doc.meta.version == currentAfter.meta.version do
        throw .fileChanged
      let texPrelude :=
        let livePrelude := Informal.Macros.texPreludeOfEnv snapHere.env
        if livePrelude.isEmpty then (disk?.map (·.texPrelude)).getD "" else livePrelude
      return {
        found := true
        uri := doc.meta.uri
        version := doc.meta.version
        headerJson := (toJson header).compress
        statementDocumentJson := stmtPart?.map fun part => (toJson part).compress
        texPrelude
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
