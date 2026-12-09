/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias, Wojciech Nawrocki
-/

import Lean
import Lean.Server.Utils
import ProofWidgets.Component.Panel.Basic
import ProofWidgets.Component.OfRpcMethod
import ProofWidgets.Component.GraphvizDisplay
import ProofWidgets.Component.Maximizable
import ProofWidgets.Component.HtmlDisplay
import VersoBlueprint.Data
import VersoBlueprint.Environment
import VersoBlueprint.Graph
import VersoBlueprint.PreviewManifest
import VersoBlueprint.Realizations.Capture

namespace Informal.Widget

open Lean Elab Command Server
open ProofWidgets Jsx
open Informal Data Environment

private structure ClickableGraphviz.Props extends GraphvizDisplay.Props where
  /-- Each entry is a graph label paired with the URI and range to jump to on click. -/
  locs : Array (Name × (Lsp.DocumentUri × Lsp.Range))
  deriving FromJson, ToJson

@[widget_module]
private def ClickableGraphviz : Component ClickableGraphviz.Props where
  javascript := r#"
    import * as React from 'react'
    import { EditorContext } from '@leanprover/infoview'
    import GraphvizDisplay from 'widget_module:hash,GRAPHVIZ_DISPLAY_HASH'

    function equalLspPosition(p1, p2) {
      return p1.line === p2.line && p1.character === p2.character
    }
    function equalLspRange(r1, r2) {
      return equalLspPosition(r1.start, r2.start) && equalLspPosition(r1.end, r2.end)
    }
    function equalLocs(l1, l2) {
      if (l1 === l2) return true
      if (!l1 || !l2) return false
      return l1.length === l2.length && l1.every(([n1, [u1, r1]], i) => {
        const [n2, [u2, r2]] = l2[i]
        return n1 === n2 && u1 === u2 && equalLspRange(r1, r2)
      })
    }

    export default function({ locs, ...props }) {
      const ec = React.useContext(EditorContext)

      // Memoize locs modulo deep equality so GraphvizDisplay does not re-render on every cursor move.
      const locRef = React.useRef(locs)
      const locMapRef = React.useRef(new Map(locs))
      if (!equalLocs(locRef.current, locs)) {
        locRef.current = locs
        locMapRef.current = new Map(locs)
      }
      const locMap = locMapRef.current

      const attributer = React.useCallback(function(d) {
        if (!d || typeof d !== 'object' || d.tag !== 'g' || !d.attributes
          || !String(d.attributes.class ?? '').split(/\s+/).includes('node')
          || !('key' in d) || !locMap.has(d.key)) return
        d.attributes.cursor = 'pointer'
      }, [locMap])

      const onClickNode = React.useCallback((_ev, d) => {
        if (!d || typeof d !== 'object' || !('key' in d) || !locMap.has(d.key)) return
        const [uri, range] = locMap.get(d.key)
        ec.revealLocation({ uri, range })
      }, [ec, locMap])

      return React.createElement(GraphvizDisplay, {
        ...props,
        attributer,
        onClickNode,
      })
    }
  "#.replace "GRAPHVIZ_DISPLAY_HASH" (toString GraphvizDisplay.javascriptHash)

/-- Default generated Blueprint manifest path inspected by the editor widget. -/
def defaultManifestPath : System.FilePath :=
  "_out" / "site" / "html-multi" / "-verso-data" / PreviewManifest.manifestFilename

/-- Candidate manifest locations checked in preference order (`html-multi`, then `html-single`). -/
def defaultManifestPaths : Array System.FilePath := #[
  defaultManifestPath,
  "_out" / "site" / "html-single" / "-verso-data" / PreviewManifest.manifestFilename
]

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

Retaining only finalized graphs and source locations avoids keeping the full
`PreviewManifest.File` (previews, code panels, groups, documents) pinned in
every Lean file worker's heap. -/
structure DiskGraphSnapshot where
  graphs : Array Informal.Graph.GraphData := #[]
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
  { graphs := file.graphs, locationsByKey, locationsByLabel }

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
    (disk : Informal.Graph.GraphData)
    (live : Informal.Graph.GraphModel)
    (importedMods : NameSet)
    (modOfNode? : Informal.Graph.NodeData → IO (Option Name)) :
    IO Informal.Graph.GraphModel := do
  let diskModel := disk.toModel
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

def mergeGraphModel
    (disk : Informal.Graph.GraphData)
    (live : Informal.Graph.GraphModel)
    (importedMods : NameSet)
    (diskSnapshot : DiskGraphSnapshot) : IO Informal.Graph.GraphModel :=
  mergeGraphModelWith disk live importedMods fun node => do
    let some srcLoc := diskSourceLocation? diskSnapshot node | return none
    moduleFromSourceLocation? srcLoc

/-- File metadata stamp used to avoid re-parsing an unchanged manifest on every cursor move. -/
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

/-- Computed graph output independent of cursor position. -/
structure ComputedGraph where
  dot : String := ""
  locs : Array (Name × (Lsp.DocumentUri × Lsp.Range)) := #[]
  warnings : Array String := #[]
  hasNodes : Bool := false

private structure GraphCacheKey where
  uri : Lsp.DocumentUri
  version : Nat
  endPosByteIdx : Nat
  manifestPath : System.FilePath
  manifestStamp : Option ManifestStamp
deriving BEq

private initialize graphCacheMutexRef : IO.Ref (Option Std.BaseMutex) ← IO.mkRef none
private initialize graphCacheRef : IO.Ref (Option (GraphCacheKey × ComputedGraph)) ← IO.mkRef none

/-- Combine live capture results and disk manifest state into a rendered graph payload. -/
def computeGraphPayload
    (state : Environment.State)
    (importedMods : NameSet)
    (liveCapture? : Option (Except (Array Realizations.Diagnostic) Realizations.Capture.Snapshot))
    (manifestStamp? : Option ManifestStamp)
    (disk? : Except IO.Error DiskGraphSnapshot)
    (modOfNode? : Option (DiskGraphSnapshot → Informal.Graph.NodeData → IO (Option Name)) := none) :
    IO ComputedGraph := do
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
    match disk.graphs with
    | #[diskGraphData] =>
      if liveGraphModel.nodes.isEmpty then
        graphModel := diskGraphData.toModel
      else
        let resolveMod := modOfNode?.getD fun snap node => do
          let some srcLoc := diskSourceLocation? snap node | return none
          moduleFromSourceLocation? srcLoc
        graphModel ← mergeGraphModelWith diskGraphData liveGraphModel importedMods (resolveMod disk)
    | graphs =>
      warnings := warnings.push <|
        s!"Generated Blueprint data contains {graphs.size} dependency graphs; the editor widget requires exactly one. " ++
        "Keep exactly one `blueprint_graph` command and rebuild the Blueprint."
  | .error err =>
    if !liveRoots.isEmpty || manifestStamp?.isSome then
      warnings := warnings.push <|
        s!"Could not load generated Blueprint data — run `lake exe vbp build` to see the whole graph. ({err})"

  if graphModel.nodes.isEmpty then
    return { warnings, hasNodes := false }

  let locs ← collectNodeLocations state diskSnapshot? graphModel.nodes
  let dot := graphModel.toDotWith { direction := .TB } (includeLinks := false)
  return { dot, locs, warnings, hasNodes := true }

structure BlueprintGraph.Props extends PanelWidgetProps where
  deriving Server.RpcEncodable

private def renderWarnings (warnings : Array String) : ProofWidgets.Html :=
  if warnings.isEmpty then
    jsx%{<span />}
  else
    let items := warnings.map fun warning =>
      jsx%{<p className="warning">{.text warning}</p>}
    jsx%{<div>{...items}</div>}

@[server_rpc_method]
def BlueprintGraph.mk (props : BlueprintGraph.Props) : RequestM (RequestTask ProofWidgets.Html) := do
  let doc ← RequestM.readDoc
  let pos := doc.meta.text.lspPosToUtf8Pos props.pos
  RequestM.bindWaitFindSnap doc (·.endPos ≥ pos)
      (notFoundX := throw ⟨.invalidParams, s!"no snapshot found at {props.pos}"⟩) fun snapHere => do
    let currLabel? : Option String :=
      (findCursorLabel snapHere.env snapHere.infoTree doc.meta.text props.pos).map toString
    let importedMods := currentAndImportedModules snapHere.env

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
          return (← graphCacheRef.get).bind fun (cachedKey, cachedGraph) =>
            if cachedKey == key then some cachedGraph else none
        let computed ← match cached? with
          | some cachedGraph => pure cachedGraph
          | none =>
            let state := informalExt.getState snapEnd.env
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
            let payload ← computeGraphPayload state importedMods liveCapture? stamp? disk?
            liftM (m := IO) <| withLazyMutex graphCacheMutexRef do
              graphCacheRef.set (some (key, payload))
            pure payload

        if !computed.hasNodes then
          if computed.warnings.isEmpty then
            return jsx%{<p>No Blueprint nodes in this file or generated Blueprint data.</p>}
          else
            return renderWarnings computed.warnings
        return jsx%{<Maximizable>
            <ClickableGraphviz locs={computed.locs} dot={computed.dot} centerOnVertex?={currLabel?} />
            {renderWarnings computed.warnings}
          </Maximizable>}

@[widget_module]
def BlueprintGraph : Component BlueprintGraph.Props :=
  mk_rpc_widget% BlueprintGraph.mk

end Informal.Widget

show_panel_widgets [Informal.Widget.BlueprintGraph]
