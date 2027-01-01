/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias, Wojciech Nawrocki
-/

module

public import Lean
public import ProofWidgets.Component.Panel.Basic
public import ProofWidgets.Component.GraphvizDisplay
public import ProofWidgets.Component.Maximizable
public import Verso.Output.Html.KaTeX
public import VersoBlueprint.Widget.Codec
public meta import Lean
public meta import Lean.Server.Utils
public meta import ProofWidgets.Component.Panel.Basic
public meta import ProofWidgets.Component.GraphvizDisplay
public meta import ProofWidgets.Component.Maximizable
public meta import VersoBlueprint.Lib.VersoCast
public meta import VersoUtil.Base64
public meta import Verso.Output.Html.KaTeX
public meta import VersoBlueprint.Cite.Data
public meta import VersoBlueprint.Data
public meta import VersoBlueprint.Source.Resolution
public meta import VersoBlueprint.Environment
public meta import VersoBlueprint.Graph
public meta import VersoBlueprint.Informal.ExternalCode.Data
public meta import VersoBlueprint.RenderModel.Data
public meta import VersoBlueprint.Informal.ExternalMarkupView
public meta import VersoBlueprint.PreviewManifest.Index
public meta import VersoBlueprint.Realizations.Assessment
public meta import VersoBlueprintRuntime.Widget
public meta import VersoBlueprintRuntime.Statement
public meta import VersoBlueprint.Lib.PreviewSource.Env
public meta import VersoBlueprint.Macros.Data
public meta import VersoBlueprint.Widget.Codec
public meta import VersoBlueprintVir.Widget.Resources
public meta import Vir.Resources.Validate

public meta section

namespace Informal.Widget

open Lean Elab Command Server
open ProofWidgets
open Informal Data Environment

register_option verso.blueprint.widget : Bool := {
  defValue := true
  descr := "Enable the Blueprint graph and previews in the Lean Infoview."
}

/-- Whether the Blueprint Infoview panels are enabled for `opts`. -/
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

/-- Resolve the Blueprint node under the cursor from InfoTree entries and declaration ranges. -/
def findCursorNode (env : Lean.Environment) (infoTree : Elab.InfoTree)
    (fileMap : FileMap) (lspPos : Lsp.Position) : Option Data.NodeInfo :=
  let utf8Pos := fileMap.lspPosToUtf8Pos lspPos
  let nodeAtSyntax? :=
    (infoTree.deepestNodes fun _ctxt info _arr =>
      match info with
      | .ofCustomInfo ⟨stx, data⟩ => do
        let nodeInfo ← data.get? Data.NodeInfo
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
  nodeAtSyntax? <|> nodeAtDeclaration?

/-- Convert an unowned or local source location path into a canonical `file://` document URI. -/
def sourceLocationToUri (srcLoc : Informal.Data.SourceLocation) : IO Lsp.DocumentUri := do
  let path : System.FilePath := srcLoc.path
  if path.isAbsolute then return System.Uri.pathToUri path
  return System.Uri.pathToUri (← SourcePath.canonical ((← IO.currentDir) / path))

/-- Convert a recorded source location path into a canonical `file://` document URI,
returning `none` when an explicit owning module is recorded and its source cannot be
verified under that owner (avoiding fallback to an unrelated same-named file in `cwd`). -/
def sourceLocationToUri? (srcLoc : Informal.Data.SourceLocation)
    (moduleName? : Option Name := none) : IO (Option Lsp.DocumentUri) := do
  let path : System.FilePath := srcLoc.path
  if !path.isAbsolute then
    if let some mod := moduleName? then
      unless mod.isAnonymous do
        return (← SourceResolution.resolveOwnedModuleSourceFile? mod path).map System.Uri.pathToUri
  return some (← sourceLocationToUri srcLoc)

/-- Resolve a recorded source location to its Lean module name using
`Lean.searchModuleNameOfFileName` against `srcPath` (requiring an existing `.lean`
file inside `srcPath`, avoiding `external:` URI fallbacks or accepting stale/foreign
paths outside `srcPath`). -/
def moduleFromSourceLocationWith? (srcPath : Lean.SearchPath) (cwd : System.FilePath)
    (srcLoc : Informal.Data.SourceLocation) : IO (Option Name) := do
  if srcLoc.path.trimAscii.isEmpty then
    return none
  let path : System.FilePath := srcLoc.path
  let candidate := if path.isAbsolute then path else cwd / path
  if !(← candidate.pathExists) || (← candidate.isDir) then
    return none
  let realCandidate ← IO.FS.realPath candidate
  if realCandidate.extension != some "lean" then
    return none
  let absSrcPath := srcPath.map fun root => if root.isAbsolute then root else cwd / root
  Lean.searchModuleNameOfFileName realCandidate absSrcPath

def moduleFromSourceLocation? (srcLoc : Informal.Data.SourceLocation) : IO (Option Name) := do
  moduleFromSourceLocationWith? (← Lean.getSrcSearchPath) (← IO.currentDir) srcLoc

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

def DiskGraphSnapshot.ofIndex (index : PreviewManifest.Index) : DiskGraphSnapshot :=
  let file := index.file
  let locationsByKey := file.previews.foldl (init := {}) fun acc entry =>
    match entry.sourceLocation.location with
    | some loc => acc.insert entry.key.trimAscii.toString loc
    | none => acc
  let locationsByLabel := file.nodes.foldl (init := {}) fun acc row =>
    match (index.primaryEntry? row).bind (·.sourceLocation.location) with
    | some loc => acc.insert row.label loc
    | none => acc
  { model := index.toGraphModel, locationsByKey, locationsByLabel }

def DiskGraphSnapshot.ofFile (file : PreviewManifest.File) : DiskGraphSnapshot :=
  DiskGraphSnapshot.ofIndex file.index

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
      let index ← PreviewManifest.readIndex path
      let snapshot := DiskGraphSnapshot.ofIndex index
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
  notes : Array GraphNote := #[]

/-- Parameters for the fast, cursor-local InfoTree lookup RPC (`BlueprintGraph.cursorInfo`). -/
structure CursorInfoParams where
  pos : Lsp.Position
deriving FromJson, ToJson

/-- Lightweight cursor lookup result (does not wait on EOF or serialize graph payloads). -/
structure CursorInfo where
  label : Option Name := none
  svgId : Option String := none
  /-- Present only at a marked declaration, never inherited from graph focus. -/
  declaration : Option Name := none
  manual : Bool := false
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
  docVersion : Nat := 0
  dot : String := ""
  locs : Array (Name × (Lsp.DocumentUri × Lsp.Range)) := #[]
  panel : GraphPanelData := {}

/-- Format node count summary text (`3 / 10 nodes` or `10 nodes`). -/
def graphCountText (shownNodes totalNodes : Nat) : String :=
  if shownNodes == 0 then
    ""
  else if shownNodes < totalNodes then
    s!"{shownNodes} / {totalNodes} nodes"
  else
    s!"{totalNodes} nodes"

private def hasGraphContent (nodes : Nat) (notes : Array GraphNote) (warnings : Array String) : Bool :=
  nodes > 0 || !notes.isEmpty || !warnings.isEmpty

private def CachedGraphModel.hasContent (g : CachedGraphModel) : Bool :=
  hasGraphContent g.model.nodes.size g.notes g.warnings

/-- Only the panel metadata crosses the VIR boundary. The host can skip loading
the program for an empty document without knowing how to decode that metadata. -/
def GraphView.toRpcJson (view : GraphView) : Json :=
  let panel := view.panel
  let visible := hasGraphContent panel.shownNodes panel.notes panel.warnings
  Json.mkObj [
    ("docVersion", toJson view.docVersion),
    ("panel", if visible then writeGraphPanelJson panel else Json.null),
    ("dot", toJson view.dot),
    ("count", toJson (graphCountText panel.shownNodes panel.totalNodes)),
    ("locs", .arr <| view.locs.map fun (name, uri, range) => Json.mkObj [
      ("key", toJson name), ("label", toJson (Data.Label.publicString name)),
      ("uri", toJson uri), ("range", toJson range)])
  ]

/-- Combine live capture results and disk manifest state into a cached document graph model. -/
def computeGraphModel
    (state : Environment.State)
    (importedMods : NameSet)
    (liveCapture? : Option (Except (Array Realizations.Diagnostic) Realizations.Assessment.Snapshot))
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
        message := "Showing live nodes only — run lake exe vbp build for the whole blueprint."
        detail := some (toString err)
      }
  | .error err =>
    if !liveRoots.isEmpty || manifestStamp?.isSome then
      warnings := warnings.push <|
        s!"Could not load generated Blueprint data — run lake exe vbp build to see the whole graph. ({err})"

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

/-- A theme change only restyles existing SVG. The DOT and graph cache are theme independent. -/
private def graphNodeClasses (node : Graph.NodeData) : String :=
  if node.warnings.unknownRef then GraphLegend.unknown.1
  else
    let border := match node.statementStatus with
      | .unassessed => GraphLegend.unassessed
      | .blocked => GraphLegend.blocked
      | .ready => GraphLegend.ready
      | .formalized => GraphLegend.checked
    let fill := match node.proofStatus with
      | .unassessed | .none => GraphLegend.neutral
      | .incomplete => GraphLegend.incomplete
      | .formalized => GraphLegend.complete
      | .formalizedWithAncestors => GraphLegend.dependencies
    border.1 ++ " " ++ fill.1

/-- Project a cached full graph model into a k-hop neighborhood or full-graph view. -/
def projectGraphView (cached : CachedGraphModel) (params : GraphViewParams) : GraphView :=
  if cached.model.nodes.isEmpty then
    { panel := { warnings := cached.warnings, notes := cached.notes } }
  else
    let totalNodes := cached.model.nodes.size
    let focus := if params.fullGraph then none else params.focus.filter cached.nodeSet.contains
    let viewModel :=
      if params.fullGraph then
        cached.model
      else
        let up := params.upstreamHops.getD totalNodes
        let down := params.downstreamHops.getD totalNodes
        match focus with
        | some focus => cached.model.neighborhoodOf #[focus] up down
        | none =>
          if !cached.fileNodes.isEmpty then
            cached.model.neighborhoodOf cached.fileNodes up down
          else
            cached.model
    let locs := viewModel.nodes.filterMap fun node =>
      (cached.locations.get? node.label).map fun loc => (node.label, loc)
    let dot := viewModel.toDotWith { direction := .TB }
      (bgcolor := "transparent") (includeLinks := false) (nodeClass? := some graphNodeClasses)
    {
      dot
      locs
      panel := {
        totalNodes
        shownNodes := viewModel.nodes.size
        focus := focus.map Data.Label.publicString
        warnings := cached.warnings
        notes := cached.notes
      }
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

/-- Use the same command boundary and scoped option for all cursor-based RPCs. The standard
`withWaitFindSnapAtPos` uses an inclusive boundary even inside a document. -/
private def withWidgetCursor (doc : FileWorker.EditableDocument) (pos : Lsp.Position)
    (k : Snapshots.Snapshot → Bool → RequestM (RequestTask α)) : RequestM (RequestTask α) := do
  let text := doc.meta.text
  let matchesPos := snapshotMatchesCursor text.source.rawEndPos (text.lspPosToUtf8Pos pos)
  RequestM.bindWaitFindSnap doc (fun s => matchesPos s.endPos s.isAtEnd)
      (notFoundX := throw ⟨.invalidParams, s!"no snapshot found at {pos}"⟩) fun snap => do
    k snap (widgetEnabled (effectiveOptionsAt snap.infoTree snap.cmdState text pos))

/-- Fast cursor-local RPC: resolves the Blueprint label at `pos` using only `snapHere`. -/
@[server_rpc_method]
def BlueprintGraph.cursorInfo (params : CursorInfoParams) : RequestM (RequestTask CursorInfo) := do
  let doc ← RequestM.readDoc
  withWidgetCursor doc params.pos fun snapHere enabled => do
    let hit :=
      if enabled then
        findCursorNode snapHere.env snapHere.infoTree doc.meta.text params.pos
      else
        none
    let label := hit.map (·.label)
    let declaration := hit.bind (·.decl?)
    let svgId := label.map Informal.Graph.graphNodeSvgId
    RequestM.asTask (pure {
      label, svgId, declaration, manual := enabled && inManual snapHere.env
      docVersion := doc.meta.version, enabled })

/-- Retain statement data only for labels introduced by attributes in this file.
Manual chapters also keep the validation snapshot for included declarations. -/
structure LocalStatement where
  node : RenderNode
  blocks : Array PreviewSource.ManualBlock
  checked : Bool

private structure WidgetDocument where
  graph : CachedGraphModel
  statements : NameMap LocalStatement
  /-- Only a Manual can request nodes from included parts. Share the existing
  validation result with that request for the lifetime of this document version. -/
  manualCapture? : Option Realizations.Assessment.Snapshot

def localStatements (env : Lean.Environment) (mod : Name)
    (snapshot? : Option Realizations.Assessment.Snapshot) : NameMap LocalStatement := Id.run do
  let state := informalExt.getState env
  let labels := (state.blueprintAttributeLabelsByModule.getD mod {}).labels
  if labels.isEmpty then return {}
  let mut inventory : NameMap Data.NodeInventory := {}
  for label in labels do
    if let some node := state.inventory.get? label then
      inventory := inventory.insert label node
  let nodes := RenderNode.capture { state with inventory } snapshot?
  let mut result : NameMap LocalStatement := {}
  for node in nodes do
    let selection? := match snapshot? with
      | some snapshot => PreviewSource.capturedSelection? env node.label snapshot (some .statement)
      | none => (PreviewSource.environmentSelection? env node.label (some .statement)).filter
          (!·.unverifiedDocstring)
    result := result.insert node.label {
      node, blocks := (selection?.map (·.blocks)).getD #[], checked := snapshot?.isSome }
  return result

private def captureDocument (doc : FileWorker.EditableDocument) (snapEnd : Snapshots.Snapshot)
    (stamp? : Option ManifestStamp) (disk? : Except IO.Error DiskGraphSnapshot) :
    IO WidgetDocument := do
  let state := informalExt.getState snapEnd.env
  let liveCapture? ←
    if state.inventory.isEmpty then pure none
    else
      match ← (snapEnd.runTermElabM doc.meta Informal.Realizations.Assessment.run).toBaseIO with
      | .ok result => pure (some result)
      | .error err =>
        let msg ← err.toMessageData.toString
        pure (some (.error #[{
          code := "widget-capture-error", subject := doc.meta.uri, message := msg }]))
  let graph ← computeGraphModel state (currentAndImportedModules snapEnd.env) liveCapture? stamp? disk?
    (docUri? := some doc.meta.uri)
  let snapshot? := liveCapture?.bind (·.toOption)
  let statements := localStatements snapEnd.env doc.meta.mod snapshot?
  return { graph, statements, manualCapture? := if inManual snapEnd.env then snapshot? else none }

private structure DocumentCacheKey where
  uri : Lsp.DocumentUri
  version : Nat
  endPosByteIdx : Nat
  manifestPath : System.FilePath
  manifestStamp : Option ManifestStamp
deriving BEq

private initialize documentCacheMutexRef : IO.Ref (Option Std.BaseMutex) ← IO.mkRef none
private abbrev DocumentTask := ServerTask (Except IO.Error WidgetDocument)
private initialize documentCacheRef : IO.Ref (Option (DocumentCacheKey × DocumentTask)) ← IO.mkRef none

/-- The two panels can open simultaneously. Share the in-flight capture as well as
its result. Cancellation drops a subscriber without cancelling the other panel. -/
private def withWidgetDocument (doc : FileWorker.EditableDocument)
    (project : Snapshots.Snapshot → Option DiskGraphSnapshot → WidgetDocument → RequestM α) :
    RequestM (RequestTask α) :=
  RequestM.bindWaitFindSnap doc (·.isAtEnd)
      (notFoundX := throw ⟨.invalidParams, "no snapshot found at EOF"⟩) fun snapEnd => do
    let manifestTask ← ServerTask.IO.asTask do
      let path ← resolveManifestPath
      let (stamp?, disk?) ← readDiskGraphCached path
      return (path, stamp?, disk?)
    RequestM.bindTaskCostly manifestTask fun manifestTaskRes => do
      RequestM.checkCancelled
      let (manifestPath, stamp?, disk?) := match manifestTaskRes with
        | .ok triple => triple
        | .error err => (defaultManifestPath, none, .error err)
      let key : DocumentCacheKey := {
        uri := doc.meta.uri, version := doc.meta.version, endPosByteIdx := snapEnd.endPos.byteIdx
        manifestPath, manifestStamp := stamp? }
      let task ← liftM (m := IO) <| withLazyMutex documentCacheMutexRef do
        if let some (previous, task) ← documentCacheRef.get then
          if previous == key then return task
        let task ← ServerTask.IO.asTask (captureDocument doc snapEnd stamp? disk?)
        documentCacheRef.set (some (key, task))
        return task
      RequestM.mapTaskCostly task fun result => do
        RequestM.checkCancelled
        match result with
        | .ok model => project snapEnd disk?.toOption model
        | .error err =>
          liftM (m := IO) <| withLazyMutex documentCacheMutexRef do
            if (← documentCacheRef.get).any (·.1 == key) then documentCacheRef.set none
          throw ⟨.internalError, toString err⟩

/-- A collapsed plain file needs only the disclosure decision for this version.
Do not project a neighborhood, emit DOT or load the rendering runtime. -/
@[server_rpc_method]
def BlueprintGraph.availability (params : CursorInfoParams) : RequestM (RequestTask Json) := do
  let doc ← RequestM.readDoc
  let reply (visible : Bool) := Json.mkObj [
    ("docVersion", toJson doc.meta.version), ("hasGraph", toJson visible)]
  withWidgetCursor doc params.pos fun _ enabled => do
    if !enabled then return ← RequestM.asTask (pure (reply false))
    withWidgetDocument doc fun _ _ model => pure (reply model.graph.hasContent)

@[server_rpc_method]
def BlueprintGraph.graphView (params : GraphViewParams) : RequestM (RequestTask Json) := do
  let doc ← RequestM.readDoc
  withWidgetCursor doc params.pos fun _ enabled => do
    if !enabled then
      return ← RequestM.asTask (pure ({ docVersion := doc.meta.version } : GraphView).toRpcJson)
    withWidgetDocument doc fun _ _ model =>
      return ({ projectGraphView model.graph params with docVersion := doc.meta.version } : GraphView).toRpcJson

abbrev Target := Lsp.DocumentUri × Lsp.Range

private def declTarget? (env : Lean.Environment) (uri : Lsp.DocumentUri) (name : Name) :
    IO (Option Target) := do
  let some ranges := declarationRanges? env name | return none
  let target? ← match env.getModuleIdxFor? name with
    | some idx => Lean.Server.documentUriFromModule? env.header.moduleNames[idx.toNat]!
    | none => pure (if env.contains name then some uri else none)
  return target?.map (·, ranges.selectionRange.toLspRange)

/-- Resolve the statement navigation target for a declaration's Blueprint node.
Prefers the live curated statement source in `env`; falls back to a generated
`disk?` manifest location only when no local prose/docstring candidate exists,
the recorded path maps to a real module in the workspace search path (rejecting
stale host-absolute or unowned paths), and that module is not already loaded in
`env` (preventing stale disk data from overriding a live loaded module). -/
def statementTargetWith? (env : Lean.Environment) (disk? : Option DiskGraphSnapshot)
    (label : Name)
    (resolveModule? : Informal.Data.SourceLocation → IO (Option Name) := moduleFromSourceLocation?)
    (resolveUri? : Informal.Data.SourceLocation → Option Name → IO (Option Lsp.DocumentUri) :=
      fun loc mod? => sourceLocationToUri? loc mod?) :
    IO (Option Target) := do
  let state := informalExt.getState env
  let some node := state.inventory.get? label | return none
  let source? := node.defaultCuratedSource? `statement
  if source?.any (·.ownDocstring.isSome) then return none
  if let some source := source? then
    if let some loc := source.source.location then
      let mod? := (modulesByDocumentPath state).get? source.document.path
      if !System.FilePath.isAbsolute loc.path && mod?.isNone then return none
      let uri? ← resolveUri? loc mod?
      return uri?.map (·, loc.range)
  -- A generated location cannot resolve a local ambiguity or override a local source.
  if !(node.defaultProseCandidates `statement).isEmpty ||
      !node.attachedDocstringCandidates.isEmpty || !node.ownDocstringCandidates.isEmpty then
    return none
  let some loc := disk?.bind (·.locationsByKey.get? (PreviewCache.statementKey label)) | return none
  let some mod ← resolveModule? loc | return none
  if (currentAndImportedModules env).contains mod then return none
  return (← resolveUri? loc (some mod)).map (·, loc.range)

private def statementTarget? (env : Lean.Environment) (disk? : Option DiskGraphSnapshot)
    (label : Name) : IO (Option Target) :=
  statementTargetWith? env disk? label

private def declarationLinks (env : Lean.Environment) (uri : Lsp.DocumentUri)
    (refs : Array Data.ExternalRef) (checks : ExternalDeclarationChecks) (hasErrors : Bool) :
    IO (Array StatementDecl × Array (Option Target)) := do
  let mut decls : Array StatementDecl := #[]
  let mut targets : Array (Option Target) := #[]
  for decl in refs do
    let target? ← declTarget? env uri decl.canonical
    let status := checks.findSome? fun (name, status) =>
      if name == decl.canonical then status else none
    let badge := if hasErrors then none else
      status.map fun checked => ExternalCode.headerBadgeForDecl { decl with provedStatus := some checked }
    decls := decls.push { name := decl.canonical.toString, badge, canReveal := target?.isSome }
    targets := targets.push target?
  return (decls, targets)

def statementView (env : Lean.Environment) (uri : Lsp.DocumentUri) (version : Nat)
    (statement : LocalStatement) (disk? : Option DiskGraphSnapshot) (hasErrors : Bool) : IO Json := do
  let node := statement.node
  let source? ← if statement.blocks.isEmpty then statementTarget? env disk? node.label else pure none
  let (decls, targets) ← declarationLinks env uri node.externalRefs node.statementExternalChecks hasErrors
  let panel : StatementData := {
    heading := { caption := toString node.kind, displayLabel := "" }
    label := Data.Label.publicString node.label
    decls, blocks := statement.blocks, canOpen := source?.isSome
    warning := if hasErrors then some "Lean reported errors in this file. Declaration status is unavailable."
      else if !statement.checked then some "Blueprint validation failed. Showing authored text only."
      else none }
  return Json.mkObj [
    ("docVersion", toJson version), ("panel", writeStatementJson panel),
    ("targets", toJson targets), ("source", toJson source?),
    ("prelude", toJson (Macros.texPreludeOfEnv env)) ]

/-- Resolve the declaration again at the requested position. The client cannot
substitute a stale label or turn an informal directive into a declaration. -/
@[server_rpc_method]
def BlueprintWidget.statementView (params : CursorInfoParams) : RequestM (RequestTask Json) := do
  let doc ← RequestM.readDoc
  let empty := Json.mkObj [("docVersion", toJson doc.meta.version), ("panel", Json.null)]
  withWidgetCursor doc params.pos fun snap enabled => do
    if !enabled then return ← RequestM.asTask (pure empty)
    let some hit := findCursorNode snap.env snap.infoTree doc.meta.text params.pos
      | return ← RequestM.asTask (pure empty)
    if hit.decl?.isNone then return ← RequestM.asTask (pure empty)
    withWidgetDocument doc fun snapEnd disk? model => do
      let some statement := model.statements.get? hit.label | return empty
      let errors := (← doc.collectCurrentDiagnostics).any (·.severity? == some .error)
      liftM (m := IO) <| Informal.Widget.statementView snapEnd.env doc.meta.uri doc.meta.version
        statement disk? errors

private structure Placement where
  occurrence : BlockOccurrence
  attached : Bool

private abbrev Blocks := Array PreviewSource.ManualBlock
private abbrev Placements := ReaderT (Name → Option Blocks) (StateM (Array Placement))

/-- The site resolves citations against the bibliography. The live document
keeps the keys, typed locator and any inline note without a site traversal. -/
private def previewInline : Verso.Doc.Inline Verso.Genre.Manual → Verso.Doc.Inline Verso.Genre.Manual :=
  Verso.Doc.Inline.rewriteOther (genre1 := Verso.Genre.Manual) (genre2 := Verso.Genre.Manual)
    fun visit ext children => Id.run do
      let children := children.map visit
      if ext.name == `Informal.Cite.Inline.bpCite then
        if let .ok cite := fromJson? (α := Informal.Cite.CiteInlineData) ext.data then
          let keys := cite.citations.map (·.label)
          let locator := Informal.Cite.locatorText cite.kind cite.index
          let body := String.intercalate ", " (keys ++ locator.toList)
          let note := if children.isEmpty then #[] else #[.text ", "] ++ children
          return .concat (#[.text ("[" ++ body)] ++ note ++ #[.text "]"])
      return .other ext children

/-- Keep the original tree shape for Cast's source map. Only concatenations
carry adjacency across their boundaries. Each list item and part starts fresh. -/
private partial def placeBlocks (blocks : Blocks) (previous : Option Name := none) :
    Placements (Blocks × Option Name) := do
  let mut result := #[]
  let mut prev := previous
  for block in blocks do
    let mut next := none
    let block ← match block with
      | .concat children => do
        let (children, last) ← placeBlocks children prev
        next := last
        pure (.concat children)
      | .para contents => pure (.para (contents.map previewInline))
      | .blockquote children => do pure (.blockquote (← placeBlocks children).1)
      | .ul items => do pure (.ul (← items.mapM fun i => do pure ⟨(← placeBlocks i.contents).1⟩))
      | .ol n items => do pure (.ol n (← items.mapM fun i => do pure ⟨(← placeBlocks i.contents).1⟩))
      | .dl items => do
        pure (.dl (← items.mapM fun i => do
          pure { term := i.term.map previewInline, desc := (← placeBlocks i.desc).1 }))
      | .other ext children => do
        if ext.name == `Informal.Block.externalMarkup then
          let markup? := (ext.data.getObjValAs? Data.ExternalMarkup "markup").toOption
          match (ext.data.getObjValAs? String "display").toOption, markup? with
          | some "summary", some markup =>
            pure (.para #[.text (ExternalMarkupView.displaySummary markup)])
          | some "source", some markup =>
            let data := Json.mkObj [("title", .str (ExternalMarkupView.displaySummary markup)),
              ("raw", .str markup.raw)]
            pure (.other { ext with data } #[])
          | _, _ =>
            next := prev
            pure (.other { ext with data := .null } #[])
        else if ext.name == `Informal.Block.groupMetadata || ext.name == `Informal.Source.Block.sourceDocument then
          next := prev
          pure (.other { ext with data := .null } #[])
        else
          let mut ext := ext
          let mut body := children
          if ext.name == `Informal.Block.informal then
            if let .ok occurrence := fromJson? (α := BlockOccurrence) ext.data then
              if occurrence.role == .adoptedStatement then
                body := ((← read) occurrence.label).getD #[.para #[.text "Adopted statement unavailable."]]
              next := some occurrence.label
              let index := (← get).size
              modify (·.push { occurrence, attached := prev == next })
              ext := { ext with data := toJson index }
          else if ext.name == `Informal.Block.informalCode || ext.name == `Informal.Block.informalForeignCode then
            next := (ext.data.getObjValAs? Name "label").toOption
          pure (.other ext (← placeBlocks body).1)
      | other => pure other
    prev := next
    result := result.push block
  return (result, prev)

private partial def placePage (page : ManualPage) : Placements ManualPage := do
  let (content, _) ← placeBlocks page.content
  return { page with title := page.title.map previewInline, content, subParts := ← page.subParts.mapM placePage }

/-- Resolve only headings present in the evaluated document, including imported
parts. Site traversal owns numbering, so the editor names the live label. -/
def documentView (env : Lean.Environment) (uri : Lsp.DocumentUri) (page : ManualPage)
    (snapshot? : Option Realizations.Assessment.Snapshot) (hasErrors : Bool) :
    IO (DocumentData × Array (Option Target)) := do
  let state := informalExt.getState env
  let adopted (label : Name) : Option Blocks := do
    let source ← (← state.inventory.get? label).defaultAdoptedStatement?
    let prepared ← (← snapshot?).verifiedDocstringBlocks? source.selectedDocumentKey
    return prepared.blocks
  let (page, placements) := ((placePage page).run adopted).run #[]
  let mut inventory : NameMap Data.NodeInventory := {}
  for placement in placements do
    let label := placement.occurrence.label
    if let some node := state.inventory.get? label then inventory := inventory.insert label node
  let nodes := RenderNode.capture { state with inventory } snapshot?
  let lookup := nodes.foldl (init := ({} : NameMap RenderNode)) fun acc node => acc.insert node.label node
  let mut headings : Array DocumentHeading := #[]
  let mut targets : Array (Option Target) := #[]
  for { occurrence, attached } in placements do
    let label := Data.Label.publicString occurrence.label
    let proof := occurrence.isProof
    let node? := lookup.get? occurrence.label
    let title := if proof then (if attached then "Proof" else s!"Proof of {label}")
      else (node?.map fun node => toString node.kind).getD "Statement"
    let (decls, links) ← match node? with
      | none => pure (#[], #[])
      | some node =>
        declarationLinks env uri
          (if proof then node.proofExternalRefs else node.externalRefs)
          (if proof then node.proofExternalChecks else node.statementExternalChecks) hasErrors
    headings := headings.push {
      label, title, proof, folded := proof && occurrence.foldProofBlock
      decls, targetOffset := targets.size }
    targets := targets ++ links
  return ({ page, headings }, targets)

@[server_rpc_method]
def BlueprintWidget.documentView (params : CursorInfoParams) : RequestM (RequestTask Json) := do
  let doc ← RequestM.readDoc
  withWidgetCursor doc params.pos fun snap enabled => do
    if !enabled || !inManual snap.env then
      return ← RequestM.asTask (pure <| Json.mkObj [("docVersion", toJson doc.meta.version), ("panel", .null)])
    -- Decide whether to offer the Graph tab without projecting a neighborhood
    -- or transferring DOT while the reader is on Preview.
    let capture ← withWidgetDocument doc fun _ _ model =>
      pure (model.manualCapture?, model.graph.hasContent)
    RequestM.bindRequestTaskCheap capture fun (snapshot?, hasGraph) =>
      VersoCast.Manual.Preview.Server.withPage (expectedVersion? := some doc.meta.version) fun page => do
        let (panel, targets) ← liftM (m := IO) <| Informal.Widget.documentView page.env
          doc.meta.uri page.document snapshot? page.hasErrors
        let (sources, includedParts) := documentSources page.env doc.meta.text
        let warning :=
          if page.hasErrors then some "Lean reported errors. This preview may be incomplete."
          else if snapshot?.isNone && !(informalExt.getState page.env).inventory.isEmpty then
            some "Blueprint validation failed. Declaration status and adopted statements are unavailable."
          else none
        return Json.mkObj [
          ("docVersion", toJson doc.meta.version), ("panel", writeDocumentJson panel),
          ("targets", toJson targets), ("sources", toJson sources.entries),
          ("includedParts", toJson includedParts),
          ("hasGraph", toJson hasGraph),
          ("warning", toJson warning), ("prelude", toJson (Macros.texPreludeOfEnv page.env)) ]

/-- Content-addressed identities of the embedded VIR widget runtime and program packs. -/
structure VirWidgetManifest where
  runtimeContentId : String
  programContentId : String
deriving FromJson, ToJson

/-- Full embedded VIR widget runtime + program bytes served once per Infoview webview. -/
structure VirWidgetBundle where
  runtimeContentId : String
  runtimeDescriptor : Json
  wasmBase64 : String
  programContentId : String
  irPackagesBase64 : Array String
deriving FromJson, ToJson

private def widgetProgram (res : Vir.Resources.ResourceSet) : Except String Vir.Resources.Bundle := do
  let #[program] := res.programs
    | throw "Expected exactly one embedded Blueprint widget program"
  return program

/-- Identify the two packs without encoding the payloads. -/
def virWidgetManifestOf (res : Vir.Resources.ResourceSet) : Except String VirWidgetManifest := do
  let program ← widgetProgram res
  return {
    runtimeContentId := res.runtime.contentId
    programContentId := program.contentId
  }

/-- Encode the WASM and ordered IR packages only when the host requests the bundle. -/
def buildVirWidgetBundleOf (res : Vir.Resources.ResourceSet) : Except String VirWidgetBundle := do
  let runtime := res.runtime
  let some wasmPath := runtime.entryPath? "wasm"
    | throw "Embedded VIR runtime bundle is missing the 'wasm' role"
  let some wasmFile := runtime.file? wasmPath
    | throw s!"Embedded VIR runtime bundle is missing payload '{wasmPath}'"
  let program ← widgetProgram res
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
    irPackagesBase64 := irPackagesBase64.push (Verso.Base64.encode memberFile.bytes)
  let some descriptorText := String.fromUTF8? (Vir.Resources.encodeDescriptor runtime.descriptor)
    | throw "Invalid UTF-8 in the embedded VIR runtime descriptor"
  return {
    runtimeContentId := runtime.contentId
    runtimeDescriptor := ← Json.parse descriptorText
    wasmBase64 := Verso.Base64.encode wasmFile.bytes
    programContentId := program.contentId
    irPackagesBase64
  }

/-- Request-time accessor for the embedded Blueprint widget VIR manifest. -/
def embeddedVirWidgetManifest (_ : Unit := ()) : Except String VirWidgetManifest :=
  virWidgetManifestOf VersoBlueprintVir.widgetResources

/-- Request-time encoder for the embedded Blueprint widget VIR bundle. -/
def buildEmbeddedVirWidgetBundle (_ : Unit := ()) : Except String VirWidgetBundle :=
  buildVirWidgetBundleOf VersoBlueprintVir.widgetResources

private initialize virBundleCacheMutexRef : IO.Ref (Option Std.BaseMutex) ← IO.mkRef none
private initialize virBundleCacheRef : IO.Ref (Option VirWidgetBundle) ← IO.mkRef none
private initialize previewBundleCacheRef : IO.Ref (Option VirWidgetBundle) ← IO.mkRef none

structure WidgetResourceParams where
  preview : Bool := false
deriving FromJson, ToJson

/-- Lightweight content-ID check so the Infoview webview skips re-fetching WASM/IR bytes
when its cached VIR widget runtime already matches the active Lean server. -/
@[server_rpc_method]
def BlueprintWidget.virManifest (params : WidgetResourceParams) : RequestM (RequestTask VirWidgetManifest) := do
  RequestM.asTask do
    match (if params.preview then virWidgetManifestOf VersoBlueprintVir.previewResources
        else embeddedVirWidgetManifest ()) with
    | .ok manifest => return manifest
    | .error err => throw ⟨.internalError, err⟩

/-- Serve the embedded VIR runtime WASM and `VersoBlueprintVir.Widget.Program` IR packages
directly from Lean's compiled `.olean` resources (zero end-user disk setup). -/
@[server_rpc_method]
def BlueprintWidget.virBundle (params : WidgetResourceParams) : RequestM (RequestTask VirWidgetBundle) := do
  RequestM.asTask do
    let result ← liftM (m := IO) <| withLazyMutex virBundleCacheMutexRef do
      let cache := if params.preview then previewBundleCacheRef else virBundleCacheRef
      if let some bundle ← cache.get then
        return Except.ok bundle
      let result := if params.preview then buildVirWidgetBundleOf VersoBlueprintVir.previewResources
                    else buildEmbeddedVirWidgetBundle ()
      if let .ok bundle := result then cache.set (some bundle)
      return result
    match result with
    | .ok bundle => return bundle
    | .error err => throw ⟨.internalError, err⟩

end Informal.Widget

end

public section

namespace Informal.Widget

/-- Adapt the UMD bundle already shipped by Verso to an Infoview module.
Both previews share it. No external scripts or fonts are needed. -/
@[widget_module]
def previewMath : Lean.Widget.Module where
  javascript := "const module = {exports: {}}; const exports = module.exports;\n" ++
    Verso.Output.Html.katex.js ++ "\nexport default module.exports;"

local elab "blueprintGraphHostJs%" : term => do
  let js := (include_str "blueprint-widget-host.mjs")
    |>.replace "GRAPHVIZ_DISPLAY_HASH" (toString ProofWidgets.GraphvizDisplay.javascriptHash)
    |>.replace "MAXIMIZABLE_HASH" (toString _root_.Maximizable.javascriptHash)
  return Lean.mkStrLit js

@[widget_module]
def BlueprintGraph : Lean.Widget.Module where
  javascript := blueprintGraphHostJs%
    |>.replace "PREVIEW_MATH_HASH" (toString previewMath.javascriptHash)

end Informal.Widget

show_panel_widgets [Informal.Widget.BlueprintGraph]

end
