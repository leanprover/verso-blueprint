/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Attribute.Placement
public import VersoBlueprint.Lib.ExtensionDecode
public import VersoBlueprint.PreviewRender
public import VersoBlueprint.TraversalIndex

public section

namespace Informal

open Lean Verso
open Verso.Genre Manual

/-- Mark nested placements with the current expansion path. Sibling branches
each receive the same path and can include the same target independently. -/
private def guardNestedGrafts [Monad m] [MonadBuildLog m]
    (ancestors : Array (Data.Label × String)) :
    Doc.Block Manual → m (Doc.Block Manual) :=
  Doc.Block.rewriteOtherM
    (fun go container children => .other container <$> children.mapM go)
    (fun _ go container children => do
      let mut container := container
      if container.name == `Informal.Graft.Block.blueprintGraftNode then
        if let .ok (child : Graft.Placement) := fromJson? container.data then
          let key := (LabelNameParsing.parse child.config.label, child.config.toNode.facet)
          if ancestors.contains key then
            Verso.reportError s!"Cyclic Blueprint placement for '{key.1}' ({key.2}) along active expansion path"
            return .concat #[]
          container := { container with data := toJson { child with expandingAncestors := ancestors } }
      return .other container (← children.mapM go))

/-- Resolve once per traversal state. Reserve the retained parent ID before Verso
immediately visits replacement children that may need fresh IDs. -/
def splicePreparedBlocksIfChanged [Monad m] [MonadStateOf TraverseState m] [MonadBuildLog m]
    (id : Multi.InternalId) (replacement : Manual.Block)
    (contents : Array (Doc.Block Manual)) (selected : Option Realizations.Capture.PreparedBlocks)
    (ancestors : Array (Data.Label × String)) : m (Option (Doc.Block Manual)) := do
  let digest := (selected.map (·.digest)).getD ""
  let state ← get
  if TraversalIndex.ResolvedPlacements.digest? state id == some digest then
    return none
  let state := TraversalIndex.ResolvedPlacements.saveDigest state id digest
  let finalBlocks := (selected.map (·.blocks)).getD #[]
  if finalBlocks.isEmpty && contents.isEmpty then
    set state
    return none
  let some reserved ← if state.ids.contains id then pure (some state)
    else ExtensionDecode.report? (withTraversalIds state (state.ids.insert id))
    | return none
  set reserved
  let guarded ← finalBlocks.mapM (guardNestedGrafts ancestors)
  return some (.other { replacement with id := some id } guarded)

end Informal
