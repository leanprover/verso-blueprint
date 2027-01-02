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
    previewKey := Informal.PreviewKey.ofString? "informal:ga_proof:proof"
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

def groupedGraphTitleMap : Lean.NameMap String :=
  groupedGraphTitles.foldl (init := ({} : Lean.NameMap String)) fun acc (group, title) =>
    acc.insert group title

def groupedOverview : Array Informal.Graph.NodeData :=
  Informal.Graph.mkParentOverviewGraph groupedGraphInput #[`group_alpha, `group_beta] groupedGraphTitleMap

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

-- Only the full view and the containing group offer this node's proof preview.
#guard groupedVariants.map (fun view => (view.key, view.previewKeyByNodeId)) ==
  let proof := #[(graphNodeSvgId `ga_proof, "informal:ga_proof:proof")]
  #[("full", proof), (groupVariantKey, #[]), ("parent:group_alpha", proof), ("parent:group_beta", #[])]

/-- info: true -/
#guard_msgs in
#eval
  hasNodeWith groupedOverview `group_alpha (fun n =>
    n.visual.shape == "tab" &&
    n.displayLabel == "Readable Alpha Group Title" &&
    n.statementUses.any (·.label == `group_beta) &&
    n.proofUses.any (·.label == `group_beta) &&
    n.visual.tooltip?.getD "" == "Group View: Readable Alpha Group Title (2 nodes)")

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
