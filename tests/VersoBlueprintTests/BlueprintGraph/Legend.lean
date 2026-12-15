/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintGraph.Shared
import VersoBlueprint
import VersoBlueprint.Graph
import VersoBlueprint.Realizations.Assessment

namespace Verso.VersoBlueprintTests.BlueprintGraph.Legend

open Informal Informal.Graph
open Lean Verso.Genre

def legendGroupByKey (groups : Array LegendGroup) (key : String) : Option LegendGroup :=
  groups.find? (·.key == key)

def legendItemByLabel (group : LegendGroup) (label : String) : Option LegendItem :=
  group.items.find? (·.label == label)

def defaultLegend : Array LegendGroup := graphLegendGroups
def groupLegend : Array LegendGroup := groupGraphLegendGroups

/-- info: true -/
#guard_msgs in
#eval
  let statementLabels := (legendGroupByKey defaultLegend "statement").map (·.items.map (·.label))
  let hasIncompleteProofLabel : Bool :=
    defaultLegend.any fun group => (group.items.any (·.label == proofStatusIncompleteText))
  let hasUnassessedProofLabel : Bool :=
    defaultLegend.any fun group => (group.items.any (·.label == proofStatusUnassessedText))
  let hasUpdatedProofLabel : Bool :=
    defaultLegend.any fun group => (group.items.any (·.label == proofStatusFormalizedAncestorsText))
  let warningHasOnlyUnknownReference : Bool :=
    defaultLegend.any fun group => group.title == "Warning Markers" &&
      group.items.map (·.label) == #["Unknown reference"]
  let hasUpdatedDashedText : Bool :=
    defaultLegend.any fun group => (group.items.any (·.label == "Dashed: statement deps from box-shaped sources"))
  statementLabels == some #["Unassessed", "Blocked", "Ready to formalize", "Formalized"] &&
    hasIncompleteProofLabel &&
    hasUnassessedProofLabel && hasUpdatedProofLabel &&
    warningHasOnlyUnknownReference && hasUpdatedDashedText

/-- info: true -/
#guard_msgs in
#eval
  match legendGroupByKey defaultLegend "proof" with
  | none => false
  | some proofGroup =>
    match legendItemByLabel proofGroup proofStatusIncompleteText with
    | none => false
    | some item =>
      match item.swatch? with
      | none => false
      | some swatch =>
        swatch.background == proofBackgroundIncompleteColor &&
        proofStatusIncompleteText == "Lean code incomplete"

/-- info: true -/
#guard_msgs in
#eval
  match legendGroupByKey groupLegend "group-edge" with
  | none => false
  | some edgeGroup =>
    edgeGroup.items.any (·.label == groupEdgeMixedText) &&
    graphLegendGroupViewNote.contains "tab-shaped"

#docs (Manual) widgetLegendDoc "Widget graph legend" :=
:::::::
:::group "widget.legend.group"
Shared Widget Fixture
:::

:::theorem "widget.legend.leaf" (parent := "widget.legend.group")
One member of the group.
:::

:::theorem "widget.legend.root" (parent := "widget.legend.group") (uses := "widget.legend.leaf")
The other member uses the first.
:::
:::::::

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let .ok snapshot ← Informal.Realizations.Assessment.run | return false
    let state := Informal.Environment.informalExt.getState (← getEnv)
    let rootModel := Informal.Graph.buildModel snapshot #[Name.mkSimple "widget.legend.root"]
      (groupTitles := state.groups.toArray)
    let leafModel := Informal.Graph.buildModel snapshot #[Name.mkSimple "widget.legend.leaf"]
      (groupTitles := state.groups.toArray)
    let rootDot := rootModel.toDotWith { direction := .LR } Informal.Graph.GraphDotStyle.compact
    let leafDot := leafModel.toDotWith { direction := .LR } Informal.Graph.GraphDotStyle.compact
    let full : Legend := { kind := "full", note := graphLegendFullViewNote, groups := defaultLegend }
    let group : Legend := { kind := "group", note := graphLegendGroupViewNote, groups := groupLegend }
    pure (!rootDot.isEmpty && toJson rootModel.legends == toJson #[full, group] &&
      !leafDot.isEmpty && toJson leafModel.legends == toJson #[full])

end Verso.VersoBlueprintTests.BlueprintGraph.Legend
