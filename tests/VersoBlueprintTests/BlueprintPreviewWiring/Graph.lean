/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintPreviewWiring.Shared

namespace Verso.VersoBlueprintTests.BlueprintPreviewWiring.Graph

open Verso
open Verso.Genre.Manual
open Informal
open Verso.VersoBlueprintTests.Blueprint.Support
open Verso.VersoBlueprintTests.BlueprintPreviewWiring.Shared

set_option doc.verso true

#docs (Genre.Manual) lrDirectionGraphDoc "Blueprint LR Direction Graph" :=
:::::::
:::definition "def:graph.lr.base"
Base statement for an explicit left-to-right graph.
:::

{blueprint_graph (direction := LR) (pack := false)}
:::::::

#docs (Genre.Manual) hoverPreviewGraphDoc "Blueprint Hover Preview Graph" :=
:::::::
:::definition "def:graph.hover.base"
Base statement for an explicit hover-preview graph with the default docked panel.
:::

{blueprint_graph (preview := hover)}
:::::::

#docs (Genre.Manual) anchoredHoverPreviewGraphDoc "Blueprint Anchored Hover Preview Graph" :=
:::::::
:::definition "def:graph.hover.anchored.base"
Base statement for an explicit anchored hover-preview graph.
:::

{blueprint_graph (preview := hover) (previewPlacement := anchored)}
:::::::

set_option verso.blueprint.graph.defaultPreviewMode "hover" in
#docs (Genre.Manual) optionHoverPreviewGraphDoc "Blueprint Option Hover Preview Graph" :=
:::::::
:::definition "def:graph.option.hover.base"
Base statement for graph preview mode option coverage.
:::

{blueprint_graph}
:::::::

#guard (Informal.Commands.parseGraphPreviewMode? "hover").map (·.dataValue) == some "hover"
#guard (Informal.Commands.parseGraphPreviewMode? "pinned").map (·.dataValue) == some "pinned"
#guard (Informal.Commands.parseGraphPreviewMode? "transient").isNone
#guard (Informal.Commands.parseGraphPreviewMode? "click").isNone
#guard (Informal.Commands.parseGraphPreviewMode? "click-to-pin").isNone
#guard (Informal.Commands.parseGraphPreviewPlacement? "docked").map (·.dataValue) == some "docked"
#guard (Informal.Commands.parseGraphPreviewPlacement? "anchored").map (·.dataValue) == some "anchored"
#guard (Informal.Commands.parseGraphPreviewPlacement? "fixed").isNone
#guard (Informal.Commands.parseGraphPreviewPlacement? "near-node").isNone
#guard
  Informal.Commands.fallbackGraphControlId (default : Verso.Multi.InternalId) "--view" ==
    "bp-graph--0023-003C0-003E--view"

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel
    let (out, st) ← renderManualDocHtmlStringAndState manualImpls previewWiringDoc (model := model)
    let graphJs? := findGraphPreviewJs? st
    pure (
      -- The runtime builds the graph's panels from the shared shell.
      !hasSubstr out "bp_preview_panel" &&
      hasSubstr out "class=\"bp_graph_controls_select bp_graph_preview_mode_select\"" &&
      hasSubstr out "data-bp-graph-default-preview-mode=\"pinned\"" &&
      hasSubstr out "class=\"bp_graph_controls_select bp_graph_preview_placement_select\"" &&
      hasSubstr out "data-bp-graph-default-preview-placement=\"docked\"" &&
      hasSubstr out "value=\"pinned\"" &&
      hasSubstr out "Click to pin" &&
      hasSubstr out "value=\"hover\"" &&
      hasSubstr out "Hover" &&
      hasSubstr out "value=\"docked\"" &&
      hasSubstr out "Docked" &&
      hasSubstr out "value=\"anchored\"" &&
      hasSubstr out "Near node" &&
      !hasSubstr out "class=\"bp_graph_preview_store\"" &&
      !hasSubstr out "class=\"bp_graph_preview_tpl\"" &&
      hasSubstr out "class=\"bp-graph-data\"" &&
      hasSubstr out "\"variants\":" &&
      !hasSubstr out "class=\"bp-graph-variants\"" &&
      !hasSubstr out "dot-source" &&
      hasSubstr out "class=\"bp_graph_controls_button bp_graph_options_button\"" &&
      hasSubstr out "class=\"bp_graph_options_popover\"" &&
      hasSubstr out "class=\"bp_graph_controls_select bp_graph_direction_select\"" &&
      hasSubstr out "class=\"bp_graph_pack_input\"" &&
      hasSubstr out "class=\"bp_graph_cluster_input\"" &&
      hasSubstr out "class=\"bp_graph_transitive_reduction_input\"" &&
      hasSubstr out "data-bp-graph-direction=\"TB\"" &&
      hasSubstr out "data-bp-graph-pack=\"false\"" &&
      hasSubstr out "data-bp-graph-cluster=\"true\"" &&
      hasSubstr out "data-bp-graph-transitive-reduction=\"false\"" &&
      hasSubstr out "data-bp-graph-default-pack=\"false\"" &&
      hasSubstr out "data-bp-graph-default-cluster=\"true\"" &&
      hasSubstr out "data-bp-graph-default-transitive-reduction=\"false\"" &&
      hasSubstr out "\"direction\":\"TB\"" &&
      hasSubstr out "\"pack\":false" &&
      hasSubstr out "\"cluster\":true" &&
      hasSubstr out "\"transitiveReduction\":false" &&
      hasSubstr out "data-bp-tex-prelude-id" &&
      !hasSubstr out "data-bp-tex-prelude=\"" &&
      !hasSubstr out "bp_preview_tex_prelude" &&
      graphJs?.isNone &&
      !hasExtraJs st "window.VersoBlueprint.onRenderReady" &&
      !hasExtraJs st "window.bpGraphApi"
    )

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel
    let (out, _) ← renderManualDocHtmlStringAndState manualImpls hoverPreviewGraphDoc (model := model)
    pure (
      hasSubstr out "data-bp-graph-default-preview-mode=\"hover\"" &&
      hasSubstr out "data-bp-graph-default-preview-placement=\"docked\"" &&
      hasSubstr out "value=\"pinned\"" &&
      hasSubstr out "Click to pin" &&
      hasSubstr out "value=\"hover\"" &&
      hasSubstr out "Hover" &&
      hasSubstr out "value=\"docked\"" &&
      hasSubstr out "Docked" &&
      hasSubstr out "value=\"anchored\"" &&
      hasSubstr out "Near node"
    )

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel
    let (out, _) ← renderManualDocHtmlStringAndState manualImpls anchoredHoverPreviewGraphDoc (model := model)
    pure (
      hasSubstr out "data-bp-graph-default-preview-mode=\"hover\"" &&
      hasSubstr out "data-bp-graph-default-preview-placement=\"anchored\""
    )

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel
    let (out, _) ← renderManualDocHtmlStringAndState manualImpls optionHoverPreviewGraphDoc (model := model)
    pure (
      hasSubstr out "data-bp-graph-default-preview-mode=\"hover\"" &&
      hasSubstr out "data-bp-graph-default-preview-placement=\"docked\""
    )

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel
    let (out, _) ← renderManualDocHtmlStringAndState manualImpls lrDirectionGraphDoc (model := model)
    pure (
      hasSubstr out "data-bp-graph-direction=\"LR\"" &&
      hasSubstr out "data-bp-graph-pack=\"false\"" &&
      hasSubstr out "data-bp-graph-default-direction=\"LR\"" &&
      hasSubstr out "data-bp-graph-default-pack=\"false\"" &&
      (hasSubstr out "selected value=\"LR\"" || hasSubstr out "value=\"LR\" selected") &&
      hasSubstr out "\"direction\":\"LR\"" &&
      hasSubstr out "\"pack\":false" &&
      hasSubstr out "\"cluster\":true" &&
      hasSubstr out "\"transitiveReduction\":false" &&
      hasSubstr out "rankdir=LR;" &&
      hasSubstr out "pack=false;" &&
      !hasSubstr out "dotByDirection"
    )

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel
    let (_, state) ← renderManualDocHtmlStringAndState manualImpls previewWiringDoc (model := model)
    let malformedKey := "graph:malformed"
    let state :=
      Informal.TraversalIndex.Graphs.saveId state malformedKey default
        |>.saveDomainObjectData
          Informal.TraversalIndex.Graphs.domainName malformedKey (Lean.Json.str "malformed")
    let errors ← IO.mkRef #[]
    let files ← Informal.PreviewManifest.buildPreviewDataFiles manualImpls
      (fun msg => errors.modify (·.push msg))
      (Informal.PreviewManifest.PreparedPreviewState.prepare state)
    let errors ← errors.get
    pure <|
      !files.graphs.isEmpty &&
        errors.any fun msg =>
          hasSubstr msg "Blueprint manifest: malformed graph entry graph:malformed:"

end Verso.VersoBlueprintTests.BlueprintPreviewWiring.Graph
