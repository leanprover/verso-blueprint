/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Commands.Graph.Data
public meta import Lean
public meta import Verso
public meta import VersoManual
public meta import VersoBlueprint.Commands.Common
public meta import VersoBlueprint.Commands.SerializedExtension
public meta import VersoBlueprint.Commands.Graph.Data
public meta import VersoBlueprint.Environment
public meta import VersoBlueprint.Graph
public meta import VersoBlueprint.Lib.HoverRender

public meta section

namespace Informal.Commands

open Lean Elab Command
open Informal Data Environment
open Informal.Graph


open Verso.ArgParse

instance : FromArgVal GraphDirection Verso.Doc.Elab.DocElabM where
  fromArgVal := {
    description := doc!"graph direction (`LR`, `RL`, `TB`, or `BT`)"
    signature := CanMatch.Ident ∪ CanMatch.String
    get := fun
      | .name id =>
        match GraphDirection.parse? id.getId.toString with
        | some d => pure d
        | none => throwErrorAt id "Expected one of `LR`, `RL`, `TB`, `BT`"
      | .str s =>
        match GraphDirection.parse? s.getString with
        | some d => pure d
        | none => throwErrorAt s "Expected one of \"lr\", \"rl\", \"tb\", \"bt\""
      | other =>
        throwError "Expected a direction identifier or string, got {toMessageData other}"
  }

instance : FromArgVal Informal.HoverRender.PreviewMode Verso.Doc.Elab.DocElabM where
  fromArgVal := {
    description := doc!"graph preview mode (`pinned` or `hover`)"
    signature := CanMatch.Ident ∪ CanMatch.String
    get := fun
      | .name id =>
        match parseGraphPreviewMode? id.getId.toString with
        | some mode => pure mode
        | none => throwErrorAt id "Expected `pinned` or `hover`"
      | .str s =>
        match parseGraphPreviewMode? s.getString with
        | some mode => pure mode
        | none => throwErrorAt s "Expected \"pinned\" or \"hover\""
      | other =>
        throwError "Expected a preview mode identifier or string, got {toMessageData other}"
  }

instance : FromArgVal Informal.HoverRender.PreviewPlacement Verso.Doc.Elab.DocElabM where
  fromArgVal := {
    description := doc!"graph preview placement (`docked` or `anchored`)"
    signature := CanMatch.Ident ∪ CanMatch.String
    get := fun
      | .name id =>
        match parseGraphPreviewPlacement? id.getId.toString with
        | some placement => pure placement
        | none => throwErrorAt id "Expected `docked` or `anchored`"
      | .str s =>
        match parseGraphPreviewPlacement? s.getString with
        | some placement => pure placement
        | none => throwErrorAt s "Expected \"docked\" or \"anchored\""
      | other =>
        throwError "Expected a preview placement identifier or string, got {toMessageData other}"
  }

structure BlueprintGraphConfig where
  direction : Option GraphDirection := none
  pack : Option Bool := none
  cluster : Option Bool := none
  transitiveReduction : Option Bool := none
  preview : Option Informal.HoverRender.PreviewMode := none
  previewPlacement : Option Informal.HoverRender.PreviewPlacement := none

instance : FromArgs BlueprintGraphConfig Verso.Doc.Elab.DocElabM where
  fromArgs :=
    BlueprintGraphConfig.mk <$>
      .named' `direction true <*>
      .named' `pack true <*>
      .named' `cluster true <*>
      .named' `transitiveReduction true <*>
      .named' `preview true <*>
      .named' `previewPlacement true

def parseGraphDirection (cfg : BlueprintGraphConfig) : Verso.Doc.Elab.DocElabM GraphDirection := do
  match cfg.direction with
  | none =>
    let configured :=
      (← getOptions).get
        verso.blueprint.graph.defaultDirection.name
        verso.blueprint.graph.defaultDirection.defValue
    match GraphDirection.parse? configured with
    | some direction => pure direction
    | none =>
      logWarning m!"Invalid value '{configured}' for option 'verso.blueprint.graph.defaultDirection'; expected LR, RL, TB, or BT. Falling back to TB."
      pure .TB
  | some direction => pure direction

def parseGraphOptions (cfg : BlueprintGraphConfig) : Verso.Doc.Elab.DocElabM GraphOptions := do
  let direction ← parseGraphDirection cfg
  let opts ← getOptions
  let pack :=
    cfg.pack.getD <|
      opts.get
        verso.blueprint.graph.defaultPack.name
        verso.blueprint.graph.defaultPack.defValue
  let cluster :=
    cfg.cluster.getD <|
      opts.get
        verso.blueprint.graph.defaultCluster.name
        verso.blueprint.graph.defaultCluster.defValue
  let transitiveReduction :=
    cfg.transitiveReduction.getD <|
      opts.get
        verso.blueprint.graph.defaultTransitiveReduction.name
        verso.blueprint.graph.defaultTransitiveReduction.defValue
  pure { direction, pack, cluster, transitiveReduction }

def parseGraphPreviewMode
    (cfg : BlueprintGraphConfig) : Verso.Doc.Elab.DocElabM Informal.HoverRender.PreviewMode := do
  match cfg.preview with
  | none =>
    let configured :=
      (← getOptions).get
        verso.blueprint.graph.defaultPreviewMode.name
        verso.blueprint.graph.defaultPreviewMode.defValue
    match parseGraphPreviewMode? configured with
    | some mode => pure mode
    | none =>
      logWarning m!"Invalid value '{configured}' for option 'verso.blueprint.graph.defaultPreviewMode'; expected pinned or hover. Falling back to pinned."
      pure .pinned
  | some mode => pure mode

def parseGraphPreviewPlacement
    (cfg : BlueprintGraphConfig) : Verso.Doc.Elab.DocElabM Informal.HoverRender.PreviewPlacement := do
  match cfg.previewPlacement with
  | none =>
    let configured :=
      (← getOptions).get
        verso.blueprint.graph.defaultPreviewPlacement.name
        verso.blueprint.graph.defaultPreviewPlacement.defValue
    match parseGraphPreviewPlacement? configured with
    | some placement => pure placement
    | none =>
      logWarning m!"Invalid value '{configured}' for option 'verso.blueprint.graph.defaultPreviewPlacement'; expected docked or anchored. Falling back to docked."
      pure .docked
  | some placement => pure placement

private def resolveGraphBlockConfig (cfg : BlueprintGraphConfig) : Verso.Doc.Elab.DocElabM GraphBlockData :=
  return {
    options := ← parseGraphOptions cfg
    previewMode := ← parseGraphPreviewMode cfg
    previewPlacement := ← parseGraphPreviewPlacement cfg }

open Verso Doc Elab in
/-- Render the dependency graph as a block inside a Manual body. -/
@[block_command]
def _root_.blueprint_graph : BlockCommandOf BlueprintGraphConfig := fun cfg => do
  let graphData ← resolveGraphBlockConfig cfg
  serializedBlockTerm `Informal.Commands.Block.graph graphData

open Verso Doc Elab Syntax in
def mkGraphPart (stx : Syntax) (endPos : String.Pos.Raw) (options : GraphOptions := {})
    (previewMode : Informal.HoverRender.PreviewMode := .pinned)
    (previewPlacement : Informal.HoverRender.PreviewPlacement := .docked) :
    PartElabM FinishedPart := do
  let titlePreview := "Dependency Graph"
  let titleText ← Lean.Doc.mkVersoTextFromRef "Dependency Graph"
  let titleInlines : Lean.Doc.VersoInline ←
    `(Lean.Doc.Parser.Inline.text| $titleText:versoText)
  let expandedTitle ← #[titleInlines].mapM (elabInline ·)
  let metadata : Option (TSyntax `term) := some (← `(term| { number := false }))
  reportImportedConflicts
  if verso.blueprint.debug.commands.get (← Lean.getOptions) then
    let count := (informalExt.getState (← getEnv)).inventory.size
    logInfo m!"Adding a project graph for {count} registered nodes"
  let graphData : GraphBlockData := { options, previewMode, previewPlacement }
  let block ← serializedBlockTerm `Informal.Commands.Block.graph graphData
  let subParts := #[]
  pure <| FinishedPart.mk stx stx expandedTitle titlePreview metadata #[block] subParts endPos

open Verso Doc Elab Syntax PartElabM in
@[part_command Lean.Doc.Parser.Block.command]
def depGraph : PartCommand
  | .command v => do
    if v.name.getId != `blueprint_graph then
      Lean.Elab.throwUnsupportedSyntax
    let stx := v.stx.raw
    let args := v.args
    let graphData ← liftDocElabM do
      let cfg ← Verso.ArgParse.parseThe BlueprintGraphConfig (← parseArgs args)
      resolveGraphBlockConfig cfg
    let endPos := stx.getTailPos?.get!
    closePartsUntil 1 endPos
    addPart (← mkGraphPart stx endPos graphData.options graphData.previewMode graphData.previewPlacement)
  | _ => (Lean.Elab.throwUnsupportedSyntax : PartElabM Unit)

end Informal.Commands
