/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.Graph
import VersoBlueprint.Informal.Block.Store
import VersoBlueprint.Lib.PreviewSource
import VersoBlueprint.TraversalIndex

/-!
Public graph-data helpers.

`Informal.Graph` owns semantic `GraphModel`, immutable finished `GraphData`, and
the environment builder. This module adds the traversal-state bridge: graph
blocks cache model selection and render options. Manifest preparation and plain
page rendering call `finishData` after traversal completes. Preview-enabled page
rendering reuses the prepared graphs after resource references are finalized.
-/

namespace Informal.GraphApi

open Lean
open Verso
open Verso.Genre Manual

/-- Stable traversal-cache key for a rendered graph block. -/
def cacheKey (id : Verso.Multi.InternalId) : String :=
  s!"graph:{id}"

private def nodeTitle? (state : TraverseState) (label : Name) : Option String :=
  (Informal.TraversalIndex.Nodes.renderedData? state label).map fun data =>
    data.displayTitle state

private def nodeHref? (state : TraverseState) (label : Name) : Option String :=
  Informal.TraversalIndex.Nodes.href? state label

private def groupTitle? (state : TraverseState) (label : Name) : Option String :=
  (Informal.TraversalIndex.Groups.data? state label).bind fun groupData =>
    let title := groupData.header.trimAscii.toString
    if title.isEmpty then none else some title

private def enrichNode (state : TraverseState) (node : Informal.Graph.NodeData) :
    Informal.Graph.NodeData :=
  let title := (nodeTitle? state node.label).getD node.title
  let href := nodeHref? state node.label <|> node.href
  let previewKey := Informal.PreviewSource.traversalPreviewCandidateKey? state node.label
  { node with title, href, previewKey }

private def enrichGroup (state : TraverseState) (group : Informal.Graph.GroupMetadata) :
    Informal.Graph.GroupMetadata :=
  match groupTitle? state group.label with
  | some title => { group with title, declared := true }
  | none => group

private def hasTraversalNode (state : TraverseState) (label : Name) : Bool :=
  Informal.TraversalIndex.Nodes.hasRenderedOccurrence state label

private def hasPreviewCandidate (node : Informal.Graph.NodeData) : Bool :=
  node.previewKey.isSome

private def keepFinalNode (state : TraverseState) (node : Informal.Graph.NodeData) : Bool :=
  hasTraversalNode state node.label ||
    node.warnings.unknownRef ||
    node.href.isSome ||
    hasPreviewCandidate node

private def finalModel
    (state : TraverseState) (model : Informal.Graph.GraphModel) :
    Informal.Graph.GraphModel :=
  {
    nodes := model.nodes.map (enrichNode state) |>.filter (keepFinalNode state)
    groupMetadata := model.groupMetadata.map (enrichGroup state)
  }

/-- Resolve a graph selection against the captured project model, diagnosing an
uninitialized or malformed project model. `none` selects the whole project;
`some labels` induces the subgraph on `labels`, each of which must be a node the
whole-project graph shows. A captured node without a rendered occurrence, link or
preview is not shown, so selecting it is an error rather than a smaller graph. -/
def resolveModel (state : TraverseState) (selection : Option (Array Name)) :
    Except String Informal.Graph.GraphModel := do
  let project : Informal.Graph.GraphModel ← Informal.TraversalIndex.RenderOverviews.required state `graph
  let some labels := selection | return project
  let shown : NameSet := (finalModel state project.canonicalize).nodes.foldl (·.insert ·.label) {}
  let unknown := labels.filter (!shown.contains ·)
  unless unknown.isEmpty do
    throw s!"graph selection names labels that the project graph does not show: {unknown.toList}"
  return project.induce (labels.foldl (·.insert ·) {})

/--
Finish one graph after traversal.

This is the single traversal-aware semantic-to-public transition. It enriches
and selects nodes from completed traversal state, validates each retained
node's finalized status tuple, and delegates to `GraphModel.finish` to
materialize edges, group membership, and render variants together. Manifest
preparation and plain page rendering call this function; preview-enabled pages
reuse the resource-finalized result from preparation.
-/
def finishData
    (state : TraverseState)
    (key : String)
    (model : Informal.Graph.GraphModel)
    (options : Informal.Graph.GraphOptions)
    (previewFor? : Option (Name → Option PreviewKey) := none) :
    Except String Informal.Graph.GraphData := do
  let model := finalModel state model.canonicalize
  for node in model.nodes do
    if let some error := node.statusCoherenceError? then
      throw s!"graph '{key}', node {node.label}: {error}"
  let model : Informal.Graph.GraphModel := match previewFor? with
    | none => model
    | some previewFor => { model with
        nodes := model.nodes.map fun node => { node with previewKey := previewFor node.label } }
  pure (model.finish key options)

/-- Finish one rendered graph block using its stable traversal key. -/
def finishDataForBlock
    (state : TraverseState)
    (id : Verso.Multi.InternalId)
    (model : Informal.Graph.GraphModel)
    (options : Informal.Graph.GraphOptions) : Except String Informal.Graph.GraphData :=
  finishData state (cacheKey id) model options

/--
Store graph block data during traversal.

The traversal entry stores the label selection and render options under the
stable block key. No occurrence carries topology; `cachedEntries` resolves the
selection against the shared project model after traversal.
-/
def saveData
    (state : TraverseState)
    (id : Verso.Multi.InternalId)
    (selection : Option (Array Name))
    (options : Informal.Graph.GraphOptions) : TraverseState :=
  let key := cacheKey id
  let cached : Informal.Graph.CachedGraphData := { selection, options }
  state
    |> (fun state => Informal.TraversalIndex.Graphs.saveId state key id)
    |> (fun state => Informal.TraversalIndex.Graphs.saveData state key cached)

/--
Decode every traversal-cached graph and finalize valid entries for public
manifest/API use while preserving malformed-entry diagnostics.

Call this only with the completed traversal state for the document/site being
emitted. The consumer owns error reporting because it defines the generation
boundary and its diagnostic context.
-/
def cachedEntries (state : TraverseState) (previewFor? : Option (Name → Option PreviewKey) := none) :
    Array (Except Informal.TraversalIndex.DecodeError
      (Informal.TraversalIndex.StoredEntry Informal.Graph.GraphData)) :=
  Informal.TraversalIndex.Graphs.entries state |>.map fun
    | .error err => .error err
    | .ok stored =>
        match resolveModel state stored.data.selection with
        | .error message => .error { canonicalName := stored.canonicalName, message }
        | .ok model =>
            match finishData state stored.canonicalName model stored.data.options previewFor? with
            | .error message => .error { canonicalName := stored.canonicalName, message }
            | .ok data => .ok { canonicalName := stored.canonicalName, data }

end Informal.GraphApi
