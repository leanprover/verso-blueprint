/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Environment
import VersoBlueprint.Graft.Node
import VersoBlueprint.Informal.Block.Common

namespace Informal.Graft

open Lean Verso Doc Elab

/--
One visible placement. An optional facet occurrence materializes attribute
contributions lazily during traversal; it is not a second, invisible source
block. The placement's id owns any emitted code destinations. Explicit folding
options override the selected facet's defaults, without changing that facet or
the node's number.
-/
structure Placement where
  config : BlueprintNodeConfig
  occurrence : Option BlockOccurrence := none
  /-- Active expansion path, set only on grafts within spliced blocks. -/
  expandingAncestors : Array (Data.Label × String) := #[]
  foldProofBlock : Option Bool := none
  foldCodeBlock : Option Bool := none
  relationPanelsOpenOnHover : Option Bool := none
deriving ToJson, FromJson, Quote

def Placement.showsCode (placement : Placement) : Bool :=
  !placement.config.compact && placement.config.toNode.facet == "statement"

def nodeHasBlueprintAttributeAttachments (node : Data.NodeInventory) : Bool :=
  node.hasAttributeAssociations

private meta def attributeNodeOccurrence? (cfg : BlueprintNodeConfig) :
    DocElabM (Option BlockOccurrence) := do
  let facet := cfg.toNode.facet
  if facet != "statement" && facet != "proof" then return none
  let label := LabelNameParsing.parse cfg.label
  -- Placement only needs the authored attachment, even in a partially elaborated document.
  let state := Informal.Environment.informalExt.getState (← getEnv)
  let some node := state.inventory.get? label | return none
  if !nodeHasBlueprintAttributeAttachments node then return none
  let opts ← getOptions
  let sourceLocation :=
    match ← Data.SourceLocation.ofSyntax? (← getRef) with
    | some location => Data.SourceLocationResult.found location
    | none => Data.SourceLocationResult.unavailable s!"placement source location unavailable for {label}"
  let mainMod ← getMainModule
  let sourceModule? := if mainMod.isAnonymous then none else some mainMod
  return some {
    label, sourceLocation, sourceModule?
    role := if facet == "proof" then .proof else .defaultPlacement
    foldProofBlock := verso.blueprint.foldProofBlocks.get opts
    foldCodeBlock := verso.blueprint.foldCodeBlocks.get opts
    relationPanelsOpenOnHover := verso.blueprint.relationPanels.openOnHover.get opts
    count := 0
    numberingMode := Informal.numberingMode opts
    subNumberingPrefix := Informal.subNumberingPrefix opts
    subNumberingCounter := Informal.subNumberingCounter opts
  }

public meta def elaboratePlacement (config : BlueprintNodeConfig) :
    DocElabM Placement := do
  let occurrence ← attributeNodeOccurrence? config
  let opts ← getOptions
  return {
    config
    occurrence
    foldProofBlock := if opts.contains `verso.blueprint.foldProofBlocks then
      some (verso.blueprint.foldProofBlocks.get opts) else none
    foldCodeBlock := if opts.contains `verso.blueprint.foldCodeBlocks then
      some (verso.blueprint.foldCodeBlocks.get opts) else none
    relationPanelsOpenOnHover := if opts.contains `verso.blueprint.relationPanels.openOnHover then
      some (verso.blueprint.relationPanels.openOnHover.get opts) else none
  }

end Informal.Graft
