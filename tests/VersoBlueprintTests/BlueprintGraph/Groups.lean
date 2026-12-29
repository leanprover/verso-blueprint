/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintGraph.Shared

namespace Verso.VersoBlueprintTests.BlueprintGraph.Groups

open Lean
open Informal.Graph
open Verso.VersoBlueprintTests.BlueprintGraph.Shared

def groupedGraphInput : Array Informal.Graph.NodeData := #[
  {
    label := `ga_stmt
    title := "ga_stmt"
    displayLabel := "ga_stmt"
    statementUses := #[{ label := `gb_source }]
    parent := some `group_alpha
    visual := {
      shape := "ellipse"
      fillcolor := proofBackgroundFormalizedColor
      color := statementBorderFormalizedColor
      fontcolor := "#111827"
    }
  },
  {
    label := `ga_proof
    title := "ga_proof"
    displayLabel := "ga_proof"
    proofUses := #[{ label := `gb_source }]
    parent := some `group_alpha
    visual := {
      shape := "ellipse"
      fillcolor := proofBackgroundNeutralColor
      color := statementBorderReadyColor
      fontcolor := "#111827"
    }
  },
  {
    label := `gb_source
    title := "gb_source"
    displayLabel := "gb_source"
    parent := some `group_beta
    visual := {
      shape := "box"
      fillcolor := proofBackgroundFormalizedAncColor
      color := statementBorderFormalizedColor
      fontcolor := "#ffffff"
    }
  },
  {
    label := `gb_aux
    title := "gb_aux"
    displayLabel := "gb_aux"
    parent := some `group_beta
    visual := {
      shape := "ellipse"
      fillcolor := proofBackgroundFormalizedColor
      color := statementBorderFormalizedColor
      fontcolor := "#111827"
    }
  }
]

def groupedGraphTitles : Array (Name × String) := #[
  (`group_alpha, "Readable Alpha Group Title"),
  (`group_beta, "Readable Beta Source Group")
]

def groupedGraphModel : Informal.Graph.GraphModel := {
    nodes := groupedGraphInput
    groupMetadata := groupedGraphTitles.map fun (label, title) => {
      label
      title
      declared := true
    }
  }

def groupedGraphData : Informal.Graph.GraphData :=
  groupedGraphModel.finish "grouped-test" { direction := .TB, pack := true }

def groupedVariants : Array Informal.Graph.GraphRenderVariant :=
  groupedGraphData.variants

/-- info: true -/
#guard_msgs in
#eval
  match groupedVariants.find? (·.key == Informal.Graph.groupVariantKey) with
  | none => false
  | some variant =>
    let directDot :=
      VersoBlueprint.Runtime.GraphDot.renderVariantDot
        groupedGraphData.toDotInput
        Informal.Graph.groupVariantKey
        { direction := "TB", pack := true }
    let alphaFill :=
      VersoBlueprint.Runtime.GraphDot.averageHexColors
        #[proofBackgroundFormalizedColor, proofBackgroundNeutralColor] "#e2e8f0"
    let alphaBorder :=
      VersoBlueprint.Runtime.GraphDot.averageHexColors
        #[statementBorderFormalizedColor, statementBorderReadyColor] "#475569"
    let alphaFont := VersoBlueprint.Runtime.GraphDot.fontColorForFill alphaFill
    let betaFill :=
      VersoBlueprint.Runtime.GraphDot.averageHexColors
        #[proofBackgroundFormalizedAncColor, proofBackgroundFormalizedColor] "#e2e8f0"
    let betaBorder :=
      VersoBlueprint.Runtime.GraphDot.averageHexColors
        #[statementBorderFormalizedColor, statementBorderFormalizedColor] "#475569"
    let betaFont := VersoBlueprint.Runtime.GraphDot.fontColorForFill betaFill
    let alphaLine := (variant.dot.splitOn "\n").find? (fun (line : String) => line.contains "\"group_alpha\" [")
    let betaLine := (variant.dot.splitOn "\n").find? (fun (line : String) => line.contains "\"group_beta\" [")
    variant.dot == directDot &&
    (match alphaLine with
      | some line =>
        line.contains "shape=\"tab\"" &&
        line.contains "label=\"Readable Alpha Group Title\"" &&
        line.contains s!"fillcolor=\"{alphaFill}\"" &&
        line.contains s!"color=\"{alphaBorder}\"" &&
        line.contains s!"fontcolor=\"{alphaFont}\"" &&
        line.contains "tooltip=\"Group View: Readable Alpha Group Title (2 nodes)\""
      | none => false) &&
    (match betaLine with
      | some line =>
        line.contains "shape=\"tab\"" &&
        line.contains "label=\"Readable Beta Source Group\"" &&
        line.contains s!"fillcolor=\"{betaFill}\"" &&
        line.contains s!"color=\"{betaBorder}\"" &&
        line.contains s!"fontcolor=\"{betaFont}\"" &&
        line.contains "tooltip=\"Group View: Readable Beta Source Group (2 nodes)\""
      | none => false) &&
    variant.dot.contains "  \"group_beta\" -> \"group_alpha\" [penwidth=1.7];"

/-- info: true -/
#guard_msgs in
#eval
  graphNodeSvgId `group_alpha == "bp-node-group-005Falpha" &&
  match groupedVariants.find? (·.key == Informal.Graph.groupVariantKey) with
  | none => false
  | some variant =>
    let expectedId := graphNodeSvgId `group_alpha
    let expectedLabel := escapeDotString "Readable Alpha Group Title"
    let expectedVariantKey := s!"parent:{`group_alpha}"
    variant.selectOnNodeId.contains (expectedId, expectedVariantKey) &&
    variant.hoverOnNodeId.contains (expectedId, expectedVariantKey) &&
    variant.dot.contains s!"id=\"{expectedId}\"" &&
    variant.dot.contains s!"label=\"{expectedLabel}\"" &&
    !variant.dot.contains "label=\"group_alpha\""

/-- info: true -/
#guard_msgs in
#eval
  Informal.Graph.graphDotHeader |>.contains "pack=false;"

/-- info: true -/
#guard_msgs in
#eval
  Informal.Graph.graphDotHeader { direction := .TB, pack := true } |>.contains "pack=true;"

/-- info: true -/
#guard_msgs in
#eval
  groupedGraphData.edges.any (fun edge =>
    edge.source == `gb_source &&
    edge.target == `ga_stmt &&
    edge.axes == #[Informal.Graph.EdgeAxis.statement]) &&
  match groupedGraphData.groups.find? (·.label == `group_alpha) with
  | none => false
  | some group =>
    group.title == "Readable Alpha Group Title" &&
    group.declared &&
    group.children.contains `ga_stmt &&
    group.children.contains `ga_proof

end Verso.VersoBlueprintTests.BlueprintGraph.Groups
