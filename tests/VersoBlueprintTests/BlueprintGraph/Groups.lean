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

/-- info: true -/
#guard_msgs in
#eval
  let clustered := groupedGraphModel.finish "grouped-clustered" { direction := .TB, cluster := true }
  let flat := groupedGraphModel.finish "grouped-flat" { direction := .TB, cluster := false }
  let directFlatDot := groupedGraphModel.toDotWith { direction := .TB, cluster := false }
  match clustered.variants.find? (·.key == "full"), flat.variants.find? (·.key == "full") with
  | some cFull, some fFull =>
    -- Render variants always retain full DOT clusters so live toggles stay symmetric,
    -- while `options.cluster` carries the initial toggle state and `toDotWith` applies it directly.
    cFull.dot.contains "subgraph \"cluster_" &&
    fFull.dot.contains "subgraph \"cluster_" &&
    !directFlatDot.contains "subgraph \"cluster_" &&
    directFlatDot.contains "\"ga_stmt\"" &&
    directFlatDot.contains "\"gb_source\"" &&
    fFull.options.cluster == false &&
    (fromJson? (α := GraphData) (toJson flat)).isOk
  | _, _ => false

/-- info: true -/
#guard_msgs in
#eval
  let mkEdge (src dst : Name) (axes : Array EdgeAxis := #[.statement]) : EdgeData :=
    { source := src, target := dst, axes }
  -- Classic transitive triangle: a -> b -> c and shortcut a -> c.
  let triangle := #[mkEdge `a `b, mkEdge `b `c, mkEdge `a `c]
  let (triKept, triDropped) := partitionTransitiveEdges triangle
  -- Cycle / SCC-entry safety: a -> b <-> c and a -> c must not drop both entry edges.
  let cyclicEntry := #[mkEdge `a `b, mkEdge `b `c, mkEdge `c `b, mkEdge `a `c]
  let (entryKept, entryDropped) := partitionTransitiveEdges cyclicEntry
  -- Cycle / SCC-exit safety: a <-> b, a -> c, b -> c must not drop both exit edges.
  let cyclicExit := #[mkEdge `a `b, mkEdge `b `a, mkEdge `a `c, mkEdge `b `c]
  let (exitKept, exitDropped) := partitionTransitiveEdges cyclicExit
  -- Multi-axis safety: a -> c (statement) must NOT be hidden by a -> b -> c (proof-only).
  let crossAxis := #[mkEdge `a `b #[.proof], mkEdge `b `c #[.proof], mkEdge `a `c #[.statement]]
  let (crossKept, crossDropped) := partitionTransitiveEdges crossAxis
  -- Mixed-edge safety: a -> c [statement, proof] with only a statement path a -> b -> c stays whole.
  let mixedPartial := #[mkEdge `a `b #[.statement], mkEdge `b `c #[.statement], mkEdge `a `c #[.statement, .proof]]
  let (mixedKept, mixedDropped) := partitionTransitiveEdges mixedPartial
  -- Mixed edge redundant on EVERY axis IS dropped.
  let mixedFull := #[
    mkEdge `a `b #[.statement, .proof],
    mkEdge `b `c #[.statement, .proof],
    mkEdge `a `c #[.statement, .proof]
  ]
  let (mixedFullKept, mixedFullDropped) := partitionTransitiveEdges mixedFull
  -- Render variants keep full DOT with redundant edges marked by class, while `toDotWith` omits them.
  let triNodes : Array NodeData := #[
    { label := `a, title := "a", displayLabel := "a", visual := { fillcolor := "#ffffff" } },
    { label := `b, title := "b", displayLabel := "b", statementUses := #[{ label := `a }], visual := { fillcolor := "#ffffff" } },
    { label := `c, title := "c", displayLabel := "c", statementUses := #[{ label := `b }, { label := `a }], visual := { fillcolor := "#ffffff" } }
  ]
  let triModel : GraphModel := { nodes := triNodes }
  let fullGraph := triModel.finish "tri-full" { transitiveReduction := false }
  let reducedGraph := triModel.finish "tri-reduced" { transitiveReduction := true }
  let directReducedDot := triModel.toDotWith { transitiveReduction := true }
  let dotChecks :=
    match fullGraph.variants[0]?, reducedGraph.variants[0]? with
    | some fv, some rv =>
      fv.dot.contains "\"a\" -> \"c\" [style=dashed, penwidth=1.2, class=\"bp_graph_edge_transitive\"];" &&
      rv.dot == fv.dot &&
      rv.options.transitiveReduction == true &&
      !directReducedDot.contains "\"a\" -> \"c\"" &&
      directReducedDot.contains "\"a\" -> \"b\"" &&
      directReducedDot.contains "\"b\" -> \"c\"" &&
      reducedGraph.edges.size == 3 &&
      (fromJson? (α := GraphData) (toJson reducedGraph)).isOk
    | _, _ => false
  triKept.size == 2 &&
    triDropped.size == 1 &&
    triDropped[0]!.source == `a &&
    triDropped[0]!.target == `c &&
    entryKept.size == 4 &&
    entryDropped.isEmpty &&
    exitKept.size == 4 &&
    exitDropped.isEmpty &&
    crossKept.size == 3 &&
    crossDropped.isEmpty &&
    mixedKept.size == 3 &&
    mixedDropped.isEmpty &&
    mixedFullKept.size == 2 &&
    mixedFullDropped.size == 1 &&
    dotChecks

end Verso.VersoBlueprintTests.BlueprintGraph.Groups
