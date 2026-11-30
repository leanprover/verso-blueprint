/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import Verso
import VersoManual
import VersoBlueprint.Commands.Common
import VersoBlueprint.Commands.SerializedExtension
import VersoBlueprint.Environment
import VersoBlueprint.Graph
import VersoBlueprint.GraphApi
import VersoBlueprint.Lib.HoverRender
import VersoBlueprint.Lib.HtmlId
import VersoBlueprint.Lib.ExtensionDecode
import VersoBlueprint.Lib.PreviewResources
import VersoBlueprint.PreviewCache
import VersoBlueprint.Lib.PreviewSource
import VersoBlueprint.Resolve
import VersoBlueprint.TeX
import VersoBlueprint.TraversalIndex

namespace Informal.Commands

open Lean Elab Command
open Informal Data Environment
open Informal.Graph

register_option verso.blueprint.graph.defaultDirection : String := {
  defValue := "TB"
  descr := "Default direction for `blueprint_graph` when `(direction := ...)` is omitted (LR, RL, TB, BT)"
}

register_option verso.blueprint.graph.defaultPack : Bool := {
  defValue := false
  descr := "Default Graphviz component packing for `blueprint_graph` when `(pack := ...)` is omitted"
}

register_option verso.blueprint.graph.defaultPreviewMode : String := {
  defValue := "pinned"
  descr := "Default preview behavior for `blueprint_graph` when `(preview := ...)` is omitted (`pinned` or `hover`)"
}

register_option verso.blueprint.graph.defaultPreviewPlacement : String := {
  defValue := "docked"
  descr := "Default preview panel placement for `blueprint_graph` when `(previewPlacement := ...)` is omitted (`docked` or `anchored`)"
}

structure GraphBlockData where
  graphModel : Option Informal.Graph.GraphModel := none
  options : GraphOptions := {}
  previewMode : Informal.HoverRender.PreviewMode := .pinned
  previewPlacement : Informal.HoverRender.PreviewPlacement := .docked
deriving Inhabited, FromJson, ToJson

/-- Custom graphs supply a model; project graphs use the initialized rendering registry. -/
def GraphBlockData.resolveModel (data : GraphBlockData) (state : Verso.Genre.Manual.TraverseState) :
    Except String Informal.Graph.GraphModel :=
  Informal.GraphApi.resolveModel state data.graphModel

def parseGraphPreviewMode? (s : String) : Option Informal.HoverRender.PreviewMode :=
  match s.trimAscii.toString.toLower with
  | "hover" => some .hover
  | "pinned" => some .pinned
  | _ => none

def parseGraphPreviewPlacement? (s : String) : Option Informal.HoverRender.PreviewPlacement :=
  match s.trimAscii.toString.toLower with
  | "docked" => some .docked
  | "anchored" => some .anchored
  | _ => none

-- Keep this module rebuilt when the embedded graph assets change.
-- This module owns the embedded graph CSS/JS boundary, so adjacent edits here
-- should land whenever graph runtime assets are intentionally refreshed.
def graphCss := include_str "graph.css"

def fallbackGraphControlId (id : Verso.Multi.InternalId) (suffix : String) : String :=
  s!"{Informal.HtmlId.prefixed "bp-graph" (toString id)}{suffix}"

def graphAssetBundle : BlueprintAssetBundle :=
  previewPanelAssetBundle (cssExtras := [graphCss])

open Verso Genre Manual Doc.Html Output.Html in
private def renderGraphHtml (s : Verso.Genre.Manual.TraverseState) (id : Multi.InternalId)
    (options : GraphOptions) (previewMode : Informal.HoverRender.PreviewMode)
    (previewPlacement : Informal.HoverRender.PreviewPlacement) (publicGraphData : GraphData) : Output.Html :=
    Id.run do
      let publicGraphDataJson : String := Lean.Json.compress (toJson publicGraphData)
      let graphVariants := publicGraphData.variants
      let graphVariantOptions : Array Output.Html :=
        graphVariants.map fun variant => {{
          <option value={{variant.key}}>{{variant.label}}</option>
        }}
      let graphLegendHtml : Array Output.Html := publicGraphData.legends.map fun legend =>
        let legendGroupHtml : Array Output.Html :=
          legend.groups.map fun group =>
            let summaryHtml : Output.Html :=
              match group.summary? with
              | some summary => {{
                  <p class="bp_graph_legend_group_summary">
                    {{.raw summary}}
                  </p>
                }}
              | Option.none => .empty
            let itemHtml : Array Output.Html :=
              group.items.map fun item =>
                match item.swatch? with
                | some swatch => {{
                    <span class="bp_graph_legend_item">
                      <span class="bp_graph_legend_swatch" "style"={{swatch.inlineStyle}}></span>
                      {{.raw item.label}}
                    </span>
                  }}
                | Option.none => {{
                    <span class="bp_graph_legend_item">
                      {{.raw item.label}}
                    </span>
                  }}
            {{
              <section class="bp_graph_legend_group">
                <div class="bp_graph_legend_group_header">
                  <span class="bp_graph_legend_group_title">{{.raw group.title}}</span>
                  {{summaryHtml}}
                </div>
                <div class="bp_graph_legend_items">
                  {{itemHtml}}
                </div>
              </section>
            }}
        let attrs := #[("class", "bp_graph_legend"), ("data-bp-legend-kind", legend.kind)]
        let attrs := if legend.kind == "full" then attrs else attrs.push ("hidden", "")
        {{
          <div {{attrs}}>
            <p class="bp_graph_legend_note">{{.raw legend.note}}</p>
            {{legendGroupHtml}}
          </div>
        }}
      let graphHtmlAttrs := s.htmlId id
      let graphControlId (suffix : String) : String :=
        match graphHtmlAttrs.findSome? fun
            | ("id", value) => some s!"{value}{suffix}"
            | _ => Option.none with
        | some value => value
        | Option.none => fallbackGraphControlId id suffix
      let graphViewSelectId : String := graphControlId "--view"
      let graphDirectionSelectId : String := graphControlId "--direction"
      let graphPackInputId : String := graphControlId "--pack"
      let graphPreviewModeSelectId : String := graphControlId "--preview-mode"
      let graphPreviewPlacementSelectId : String := graphControlId "--preview-placement"
      let graphLegendPanelId : String := graphControlId "--legend"
      let graphOptionsPanelId : String := graphControlId "--options"
      let graphDirectionOptions : Array Output.Html :=
        allGraphDirections.map fun direction =>
          if direction == options.direction then
            {{ <option value={{direction.rankdir}} selected>{{direction.rankdir}}</option> }}
          else
            {{ <option value={{direction.rankdir}}>{{direction.rankdir}}</option> }}
      let graphPackChecked : Array (String × String) :=
        if options.pack then #[("checked", "checked")] else #[]
      let graphPackDefault : String := if options.pack then "true" else "false"
      let previewModeDefault : String := previewMode.dataValue
      let graphPreviewModeOptions : Array Output.Html := #[
        if previewMode == .pinned then
          {{ <option value="pinned" selected>"Click to pin"</option> }}
        else
          {{ <option value="pinned">"Click to pin"</option> }},
        if previewMode == .hover then
          {{ <option value="hover" selected>"Hover"</option> }}
        else
          {{ <option value="hover">"Hover"</option> }}
      ]
      let previewPlacementDefault : String := previewPlacement.dataValue
      let graphPreviewPlacementOptions : Array Output.Html := #[
        if previewPlacement == .docked then
          {{ <option value="docked" selected>"Docked"</option> }}
        else
          {{ <option value="docked">"Docked"</option> }},
        if previewPlacement == .anchored then
          {{ <option value="anchored" selected>"Near node"</option> }}
        else
          {{ <option value="anchored">"Near node"</option> }}
      ]
      let previewPanel :=
        Informal.HoverRender.graphPreviewPanel previewMode previewPlacement
      let groupHoverPanel := Informal.HoverRender.graphGroupPreviewPanel
      return {{
        <div class="bp_graph_fullwidth">
          <div class="bp_graph_controls">
            <div class="bp_graph_controls_primary">
              <button
                type="button"
                class="bp_graph_controls_button bp_graph_legend_button"
                aria-haspopup="dialog"
                aria-expanded="false"
                aria-controls={{graphLegendPanelId}}
              >
                "Legend"
              </button>
              <label class="bp_graph_controls_label" for={{graphViewSelectId}}>"View"</label>
              <select id={{graphViewSelectId}} class="bp_graph_controls_select bp_graph_view_select">
                {{graphVariantOptions}}
              </select>
            </div>
            <div class="bp_graph_controls_actions">
              <button
                type="button"
                class="bp_graph_controls_button bp_graph_options_button"
                aria-haspopup="dialog"
                aria-expanded="false"
                aria-controls={{graphOptionsPanelId}}
              >
                "Graph options"
              </button>
            </div>
          </div>
          <div id={{graphLegendPanelId}} class="bp_graph_legend_popover" hidden>
            <div class="bp_graph_legend_popover_header">
              <span class="bp_graph_legend_popover_title">"Legend"</span>
              <button type="button" class="bp_graph_legend_popover_close" aria-label="Close legend">"Close"</button>
            </div>
            <div class="bp_graph_legend_popover_body">
              {{graphLegendHtml}}
            </div>
          </div>
          <div id={{graphOptionsPanelId}} class="bp_graph_options_popover" hidden>
            <div class="bp_graph_options_popover_header">
              <span class="bp_graph_options_popover_title">"Graph options"</span>
              <button type="button" class="bp_graph_options_popover_close" aria-label="Close graph options">"Close"</button>
            </div>
            <div class="bp_graph_options_popover_body">
              <label class="bp_graph_controls_label" for={{graphDirectionSelectId}}>"Direction"</label>
              <select
                id={{graphDirectionSelectId}}
                class="bp_graph_controls_select bp_graph_direction_select"
                data-bp-graph-default-direction={{options.direction.rankdir}}
              >
                {{graphDirectionOptions}}
              </select>
              <label class="bp_graph_option_toggle" for={{graphPackInputId}}>
                <input
                  id={{graphPackInputId}}
                  type="checkbox"
                  class="bp_graph_pack_input"
                  data-bp-graph-default-pack={{graphPackDefault}}
                  {{graphPackChecked}}/>
                <span>"Pack disconnected components"</span>
              </label>
              <label class="bp_graph_controls_label" for={{graphPreviewModeSelectId}}>"Preview"</label>
              <select
                id={{graphPreviewModeSelectId}}
                class="bp_graph_controls_select bp_graph_preview_mode_select"
                data-bp-graph-default-preview-mode={{previewModeDefault}}
              >
                {{graphPreviewModeOptions}}
              </select>
              <label class="bp_graph_controls_label" for={{graphPreviewPlacementSelectId}}>"Position"</label>
              <select
                id={{graphPreviewPlacementSelectId}}
                class="bp_graph_controls_select bp_graph_preview_placement_select"
                data-bp-graph-default-preview-placement={{previewPlacementDefault}}
              >
                {{graphPreviewPlacementOptions}}
              </select>
            </div>
          </div>
          <div
            class="bp_graph_canvas"
            "data-bp-graph-direction"={{options.direction.rankdir}}
            "data-bp-graph-pack"={{graphPackDefault}}
          >
            <script type="application/json" class="bp-graph-data">
              {{.raw s!"{publicGraphDataJson}"}}
            </script>
          </div>
          {{previewPanel}}
          {{groupHoverPanel}}
        </div>
      }}

open Verso Genre Manual Doc.Html in
/-- Direct rendering uses traversal candidates. Prepared rendering uses the
finalized graph selected for the output. -/
private def graphToHtml
    (preparedGraphs? : Option (Std.HashMap String GraphData) := none) :
    BlockToHtml Manual (ReaderT Multi.AllRemotes (ReaderT ExtensionImpls (BuildLogT IO))) :=
  fun _goI _goB id data _blocks => do
    let some graphData ← Informal.ExtensionDecode.decode? (α := GraphBlockData) data
        (fun err => s!"Malformed data in Block.graph.toHtml ({err})")
      | pure .empty
    let state ← HtmlT.state
    let key := Informal.GraphApi.cacheKey id
    let resolved : Except String GraphData := match preparedGraphs? with
      | some graphs => match graphs[key]? with
        | some graph => .ok graph
        | none => .error s!"Missing prepared Blueprint graph {key}"
      | none => do
        let model ← graphData.resolveModel state
        pure (Informal.GraphApi.finishDataForBlock state id model graphData.options)
    match resolved with
    | .ok graph => pure (renderGraphHtml state id graphData.options graphData.previewMode graphData.previewPlacement graph)
    | .error message =>
      Verso.reportError message
      pure .empty

open Verso Doc Elab Genre Manual in
block_extension Block.graph (graphData : GraphBlockData) where
  -- for TOC
  -- localContentItem _ _ _ := none
  data := toJson graphData
  usePackages := Informal.TeX.standardMathUsePackages
  traverse id data _contents := do
      match ← Informal.ExtensionDecode.decode? (α := GraphBlockData) data
          (fun _ => "Malformed data in Block.graph.traverse") with
      | some graphData =>
        -- Resolution and missing-model diagnostics belong to finalization. Do
        -- not decode or duplicate the project topology on each traversal pass.
        modify fun state =>
          Informal.GraphApi.saveData state id graphData.graphModel graphData.options
      | Option.none =>
        pure ()
      return none
  toTeX :=
    open Verso.Output.TeX in
    some <| fun _goI _goB _id _data _blocks =>
      pure <| .text "The dependency graph is available in the HTML output."
  toHtml := some (graphToHtml none)
  extraCss := graphAssetBundle.css
  extraJs := graphAssetBundle.js

private def indexGraphs (graphs : Array GraphData) : Std.HashMap String GraphData :=
  graphs.foldl (fun index graph => index.insert graph.key graph) {}

/-- Bind the standard graph HTML renderer to this output's finalized graphs.
Only HTML emission uses this adapter; traversal, TeX, and other block hooks keep
their supplied implementations. No graph data is copied into traversal stores. -/
def withPreparedGraphs (impls : Verso.Genre.Manual.ExtensionImpls)
    (graphs : Array GraphData) : Verso.Genre.Manual.ExtensionImpls :=
  match impls.getBlock? ``Block.graph with
  | none => impls
  | some descriptor =>
    impls.insertBlock ``Block.graph { descriptor with toHtml := some (graphToHtml (some (indexGraphs graphs))) }

/-- Delay graph HTML during preview body rendering until the manifest has picked
each label's usable default resource. The traversal graph already owns the model. -/
def withDeferredGraphs (impls : Verso.Genre.Manual.ExtensionImpls) : Verso.Genre.Manual.ExtensionImpls :=
  match impls.getBlock? ``Block.graph with
  | none => impls
  | some descriptor => impls.insertBlock ``Block.graph { descriptor with
    toHtml := some fun _goI _goB id data _blocks => do
      let some graphData ← Informal.ExtensionDecode.decode? (α := GraphBlockData) data
          (fun err => s!"Malformed data in Block.graph.toHtml ({err})")
        | pure .empty
      let presentation := (id, graphData.options, graphData.previewMode, graphData.previewPlacement)
      pure (PreviewResources.deferredGraph (Informal.GraphApi.cacheKey id)
        (toJson presentation).compress) }

/-- Resolve a cached graph marker with the same renderer and graph payload as
the prepared page. -/
def resolveDeferredGraphs (state : Verso.Genre.Manual.TraverseState) (graphs : Array GraphData) :
    String → String → Except String Verso.Output.Html :=
  let index := indexGraphs graphs
  fun key presentation => do
    let some graph := index[key]? | throw s!"Missing prepared Blueprint graph {key}"
    let (id, options, mode, placement) ← Json.parse presentation >>= fromJson?
      (α := Verso.Multi.InternalId × GraphOptions × Informal.HoverRender.PreviewMode ×
        Informal.HoverRender.PreviewPlacement)
    unless Informal.GraphApi.cacheKey id == key do throw s!"Deferred Blueprint graph key disagrees with {key}"
    pure (renderGraphHtml state id options mode placement graph)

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
  preview : Option Informal.HoverRender.PreviewMode := none
  previewPlacement : Option Informal.HoverRender.PreviewPlacement := none

instance : FromArgs BlueprintGraphConfig Verso.Doc.Elab.DocElabM where
  fromArgs :=
    BlueprintGraphConfig.mk <$>
      .named' `direction true <*>
      .named' `pack true <*>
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
  let pack :=
    cfg.pack.getD <|
      (← getOptions).get
        verso.blueprint.graph.defaultPack.name
        verso.blueprint.graph.defaultPack.defValue
  pure { direction, pack }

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
public meta def _root_.blueprint_graph : BlockCommandOf BlueprintGraphConfig := fun cfg => do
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
public meta def depGraph : PartCommand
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
