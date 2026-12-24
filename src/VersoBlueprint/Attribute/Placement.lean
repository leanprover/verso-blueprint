/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Attribute.Placement.Data
public meta import VersoBlueprint.Attribute.Placement.Data
public meta import VersoBlueprint.Environment
public meta import VersoBlueprint.Graft.Node
public meta import VersoBlueprint.Informal.Block.Common

public meta section

namespace Informal.Graft

open Lean Verso Doc Elab

private def attributeNodeOccurrence? (cfg : BlueprintNodeConfig) :
    DocElabM (Option BlockOccurrence) := do
  if cfg.toNode.facet != "statement" then return none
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
    role := .defaultPlacement
    foldProofBlock := verso.blueprint.foldProofBlocks.get opts
    foldCodeBlock := verso.blueprint.foldCodeBlocks.get opts
    relationPanelsOpenOnHover := verso.blueprint.relationPanels.openOnHover.get opts
    count := 0
    numberingMode := Informal.numberingMode opts
    subNumberingPrefix := Informal.subNumberingPrefix opts
    subNumberingCounter := Informal.subNumberingCounter opts
  }

def elaboratePlacement (config : BlueprintNodeConfig) :
    DocElabM Placement := do
  let statement ← attributeNodeOccurrence? config
  let opts ← getOptions
  return {
    config
    statement
    foldProofBlock := if opts.contains `verso.blueprint.foldProofBlocks then
      some (verso.blueprint.foldProofBlocks.get opts) else none
    foldCodeBlock := if opts.contains `verso.blueprint.foldCodeBlocks then
      some (verso.blueprint.foldCodeBlocks.get opts) else none
    relationPanelsOpenOnHover := if opts.contains `verso.blueprint.relationPanels.openOnHover then
      some (verso.blueprint.relationPanels.openOnHover.get opts) else none
  }

end Informal.Graft
