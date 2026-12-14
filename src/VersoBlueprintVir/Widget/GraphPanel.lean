/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintRuntime.Widget
public import Vir.React
public import Vir.ProofWidgets.Jsx

/-!
Lean/VIR React component for the live `BlueprintGraph` Infoview panel.

Owns the graph panel CSS, scoped focus-node highlight CSS, hop/cone button groups,
focus chip, node count summary, warnings and notes, and `<details>` shell,
leaving only native ProofWidgets `GraphvizDisplay`/`Maximizable` leaves and RPC
session lifecycle in the thin JavaScript host.
-/

public section
namespace VersoBlueprint.Vir.Widget

open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

open Informal.Widget

deriving instance Lean.Vir.Js.FromJsonSafe for GraphNote
deriving instance Lean.Vir.Js.FromJsonSafe for GraphPanelData

/-- Scoped CSS for the Blueprint Graph Infoview panel. -/
def graphPanelCss : String := r#"
.vbp-live-graph-panel {
  margin: 0.25rem 0;
}
.vbp-live-graph-panel[aria-busy="true"] g.node {
  cursor: progress;
}
.vbp-live-graph-summary {
  cursor: pointer;
  user-select: none;
  font-weight: 600;
  margin-bottom: 0.25rem;
}
.vbp-live-graph-toolbar {
  container-type: inline-size;
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 0.35rem;
  margin: 0.25rem 0 0.35rem 0;
  font-size: 0.85em;
  color: var(--vscode-descriptionForeground, inherit);
}
.vbp-live-graph-group {
  display: inline-flex;
  align-items: center;
  gap: 0.25rem;
}
.vbp-live-graph-hops {
  display: inline-flex;
  gap: 0.2rem;
}
.vbp-live-graph-panel :is(button, summary):focus-visible {
  outline: 2px solid var(--vscode-focusBorder, currentColor);
  outline-offset: 1px;
}
@container (max-width: 360px) {
  .vbp-live-graph-meta { display: none; }
  .vbp-live-graph-hops { flex-wrap: wrap; }
  .vbp-live-graph-btn { padding-inline: 5px; }
}
.vbp-live-graph-btn {
  border: 1px solid var(--vscode-panel-border, rgba(128, 128, 128, 0.35));
  background: var(--vscode-button-secondaryBackground, rgba(128, 128, 128, 0.2));
  color: var(--vscode-button-secondaryForeground, var(--vscode-editor-foreground, inherit));
  border-radius: 3px;
  padding: 2px 8px;
  min-height: 22px;
  font-size: 1em;
  line-height: 1.2;
  cursor: pointer;
}
.vbp-live-graph-btn:hover:not(:disabled) {
  background: var(--vscode-button-secondaryHoverBackground, rgba(128, 128, 128, 0.32));
}
.vbp-live-graph-btn:disabled {
  opacity: 0.45;
  cursor: default;
}
.vbp-live-graph-btn[aria-pressed="true"]:not(:disabled) {
  background: var(--vscode-button-background, #0e639c);
  color: var(--vscode-button-foreground, #ffffff);
  border-color: var(--vscode-contrastActiveBorder, var(--vscode-button-background, #0e639c));
  outline: 1px solid var(--vscode-contrastActiveBorder, transparent);
}
.vbp-live-graph-refresh {
  margin-left: auto;
}
.vbp-live-graph-meta {
  opacity: 0.88;
}
.vbp-live-graph-focus {
  font-family: var(--vscode-editor-font-family, monospace);
  max-width: min(24ch, 75%);
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}
.vbp-live-graph-note {
  margin: 0 0 0.3rem 0;
  font-size: 0.82em;
  color: var(--vscode-descriptionForeground, inherit);
  opacity: 0.9;
}
/* Keep the palette on the panel so SVG and legend change together, even
   when a node is in a Graphviz tooltip link or the display is maximized. */
.vbp-live-graph-panel {
  --vbp-paper: var(--vscode-editor-background, #fff);
  --vbp-ink: var(--vscode-editor-foreground, #111827);
  --vbp-line: var(--vscode-descriptionForeground, #6b7280);
  --vbp-amber: var(--vscode-charts-yellow, #a16207);
  --vbp-green: var(--vscode-charts-green, #15803d);
  --vbp-blue: var(--vscode-charts-blue, #2563eb);
  --vbp-red: var(--vscode-charts-red, #b91c1c);
}
.vbp-live-graph-panel .vbp-unassessed { --vbp-border: var(--vbp-line); }
.vbp-live-graph-panel .vbp-blocked { --vbp-border: var(--vbp-amber); }
.vbp-live-graph-panel .vbp-ready { --vbp-border: var(--vbp-blue); }
.vbp-live-graph-panel .vbp-checked { --vbp-border: var(--vbp-green); }
.vbp-live-graph-panel .vbp-neutral { --vbp-fill: var(--vbp-paper); }
.vbp-live-graph-panel .vbp-incomplete {
  --vbp-fill: color-mix(in srgb, var(--vbp-amber) 22%, var(--vbp-paper));
}
.vbp-live-graph-panel .vbp-complete {
  --vbp-fill: color-mix(in srgb, var(--vbp-green) 22%, var(--vbp-paper));
}
.vbp-live-graph-panel .vbp-dependencies {
  --vbp-fill: #166534;
  --vbp-text: #fff;
}
.vbp-live-graph-panel .vbp-unknown {
  --vbp-border: var(--vbp-red);
  --vbp-fill: color-mix(in srgb, var(--vbp-red) 20%, var(--vbp-paper));
}
.vbp-live-graph svg g.node :is(ellipse, polygon, path) {
  fill: var(--vbp-fill, var(--vbp-paper));
  stroke: var(--vbp-border, var(--vbp-line));
}
.vbp-live-graph svg g.node text { fill: var(--vbp-text, var(--vbp-ink)); }
.vbp-live-graph-legend {
  font-size: 0.9em;
  color: var(--vbp-ink);
  margin-top: 0.35rem;
}
.vbp-live-graph-legend > summary { cursor: pointer; }
.vbp-live-graph-legend-group {
  display: flex;
  flex-wrap: wrap;
  gap: 0.25rem 0.85rem;
  margin-block: 0.45rem;
}
.vbp-live-graph-legend-item {
  display: inline-flex;
  align-items: center;
  gap: 0.35rem;
  overflow-wrap: anywhere;
}
.vbp-live-graph-swatch {
  flex: none;
  width: 1.15rem;
  height: 0.75rem;
  box-sizing: border-box;
  background: var(--vbp-fill, var(--vbp-paper));
  border: 2px solid var(--vbp-border, var(--vbp-line));
}
.vbp-live-graph-swatch.vbp-oval { border-radius: 50%; }
.vbp-live-graph-swatch.vbp-edge { height: 0; border-width: 2px 0 0; }
.vbp-live-graph-swatch.vbp-dashed { border-style: dashed; }
.vbp-live-graph-swatch.vbp-dotted { border-style: dotted; }
.vbp-live-graph-swatch.vbp-thick { border-width: 4px 0 0; }
.vbp-live-graph {
  background: var(--vbp-paper);
}
.vbp-live-graph svg g.graph > polygon:first-of-type {
  fill: transparent;
  stroke: none;
}
.vbp-live-graph svg g.cluster > text {
  fill: var(--vbp-ink);
}
.vbp-live-graph svg g.cluster > polygon,
.vbp-live-graph svg g.cluster > path {
  stroke: var(--vbp-line);
}
.vbp-live-graph svg g.edge > path {
  stroke: var(--vbp-line);
}
.vbp-live-graph svg g.edge > polygon {
  fill: var(--vbp-line);
  stroke: var(--vbp-line);
}
"#

/-- Strict CSS-identifier validation for Graphviz SVG node ids before CSS interpolation. -/
def isSafeSvgId (s : String) : Bool :=
  !s.isEmpty && s.all fun c =>
    ('A' ≤ c && c ≤ 'Z') || ('a' ≤ c && c ≤ 'z') || ('0' ≤ c && c ≤ '9') || c == '_' || c == '-'

/-- Scoped CSS rule highlighting the focused Graphviz node inside `panelId`. -/
def scopedFocusCss (panelId : String) (activeSvgId? : Option String) : String :=
  match activeSvgId? with
  | some svgId =>
    if isSafeSvgId panelId && isSafeSvgId svgId then
      s!"\n#{panelId} svg g.node#{svgId} \{ filter: drop-shadow(0 0 4px var(--vscode-focusBorder, #007fd4)); }\n#{panelId} svg g.node#{svgId} ellipse, #{panelId} svg g.node#{svgId} polygon \{ stroke-width: 3.2px; }\n"
    else
      ""
  | none => ""

/-- Format node count summary text (`3 / 10 nodes` or `10 nodes`). -/
def graphCountText (shownNodes totalNodes : Nat) : String :=
  if shownNodes == 0 then
    ""
  else if shownNodes < totalNodes then
    s!"{shownNodes} / {totalNodes} nodes"
  else
    s!"{totalNodes} nodes"

private def readStringProp (props : @& Props) (key : Js.String) (fallback : String := "") :
    RuntimeM String := do
  match ← Js.cast? (target := Js.String) (← Js.Object.get props key) with
  | some s => JsValue.toString s
  | none => pure fallback

private def readOptStringProp (props : @& Props) (key : Js.String) :
    RuntimeM (Option String) := do
  match ← Js.cast? (target := Js.String) (← Js.Object.get props key) with
  | some s =>
    let text ← JsValue.toString s
    pure (if text.isEmpty then none else some text)
  | none => pure none

private def readBoolProp (props : @& Props) (key : Js.String) (fallback : Bool := false) :
    RuntimeM Bool := do
  match ← Js.cast? (target := Js Bool) (← Js.Object.get props key) with
  | some b => JsValue.toBool b
  | none => pure fallback

private def hopOptions : Array (String × String × String) := #[
    ("1", "1-hop neighborhood", "1"),
    ("2", "2-hop neighborhood", "2"),
    ("3", "3-hop neighborhood", "3"),
    ("All", "Full dependency graph", "")
  ]

private def coneOptions : Array (String × String × String) := #[
    ("Both", "Prerequisites and dependents", "both"),
    ("Uses ↑", "Prerequisites only (upstream)", "up"),
    ("Used by ↓", "Dependents only (downstream)", "down")
  ]

private def renderButtonGroup
    (key groupLabel : String) (options : Array (String × String × String))
    (active : String) (disabled : Bool)
    (onClick : Js.Any) : ReactM Node := do
  let buttons ← options.mapM fun (label, title, value) => do
    let pressed := if !disabled && active == value then "true" else "false"
    let btnProps ← js%{
      "key" := (← JsValue.ofString label),
      "type" := (← js#"button"),
      "className" := (← js#"vbp-live-graph-btn"),
      "title" := (← JsValue.ofString title),
      "aria-pressed" := (← JsValue.ofString pressed),
      "disabled" := (← JsValue.ofBool disabled),
      "value" := (← JsValue.ofString value),
      "onClick" := onClick
    }
    jsx%{<button @props={btnProps}>{ProofWidgets.Html.text label}</button>}
  let groupProps ← js%{
    "key" := (← JsValue.ofString key),
    "className" := (← js#"vbp-live-graph-hops"),
    "role" := (← js#"group"),
    "aria-label" := (← JsValue.ofString groupLabel)
  }
  jsx%{<span @props={groupProps}>{Js.Array.ofArray buttons}</span>}

private def renderLegendGroup (title : String) (entries : Array (String × String)) : ReactM Node := do
  let items ← entries.mapM fun (cls, label) => do
    let swatch ← JsValue.ofString ("vbp-live-graph-swatch " ++ cls)
    jsx%{
      <span key={← JsValue.ofString cls} className="vbp-live-graph-legend-item">
        <span className={swatch} aria-hidden="true"/>
        {ProofWidgets.Html.text label}
      </span>
    }
  jsx%{
    <div key={← JsValue.ofString title} className="vbp-live-graph-legend-group">
      <strong>{ProofWidgets.Html.text title}</strong>
      {Js.Array.ofArray items}
    </div>
  }

private def renderGraphLegend : ReactM Node := do
  let shapes ← renderLegendGroup "Shape" #[
    ("vbp-box", "Definition"), ("vbp-oval", "Theorem, lemma or corollary"), GraphLegend.unknown]
  let statements ← renderLegendGroup "Statement border" #[
    GraphLegend.unassessed, GraphLegend.blocked, GraphLegend.ready, GraphLegend.checked]
  let proofs ← renderLegendGroup "Proof fill" #[
    GraphLegend.neutral, GraphLegend.incomplete, GraphLegend.complete, GraphLegend.dependencies]
  let edges ← renderLegendGroup "Dependencies" #[
    ("vbp-edge", "Statement from a theorem"),
    ("vbp-edge vbp-dashed", "Statement from a definition"),
    ("vbp-edge vbp-dotted", "Proof only"),
    ("vbp-edge vbp-thick", "Statement and proof")]
  jsx%{
    <details key="legend" className="vbp-live-graph-legend">
      <summary>{ProofWidgets.Html.text "Legend"}</summary>
      {pure shapes} {pure statements} {pure proofs} {pure edges}
    </details>
  }

/-- Native React `FunctionComponent` rendering the full `BlueprintGraph` Infoview panel. -/
def createGraphPanel : RuntimeM (FunctionComponent Props) := do
  let panelIdKey ← js#"panelId"
  let busyKey ← js#"busy"
  let isOpenKey ← js#"isOpen"
  let onToggleKey ← js#"onToggle"
  let hopsKey ← js#"hops"
  let coneKey ← js#"cone"
  let panelKey ← js#"panel"
  let activeSvgIdKey ← js#"activeSvgId"
  let dotKey ← js#"dot"
  let centerOnVertexKey ← js#"centerOnVertex"
  let onSelectHopsKey ← js#"onSelectHops"
  let onSelectConeKey ← js#"onSelectCone"
  let onRefreshKey ← js#"onRefresh"
  let attributerKey ← js#"attributer"
  let onClickNodeKey ← js#"onClickNode"
  let graphvizDisplayKey ← js#"GraphvizDisplay"
  let maximizableKey ← js#"Maximizable"
  let graphvizOptions ← js%{ "useWorker" := (← JsValue.ofBool false) }
  let compactOptions ← js%{ "useWorker" := (← JsValue.ofBool false), "fit" := (← JsValue.ofBool true) }

  FunctionComponent.ofLean fun props => do
    let isOpen ← readBoolProp props isOpenKey true
    let busy ← readBoolProp props busyKey
    let detailsProps ← js%{
      "open" := (← JsValue.ofBool isOpen),
      "onToggle" := (← Js.Object.get props onToggleKey),
      "aria-busy" := (← JsValue.ofBool busy),
      "className" := (← js#"vbp-live-graph-panel")
    }
    -- The host defers graph queries while closed, so even the previous count can be stale.
    if !isOpen then
      return ← jsx%{
        <details @props={detailsProps}>
          <style key="css">{Node.text (← JsValue.ofString graphPanelCss)}</style>
          <summary key="sum" className="vbp-live-graph-summary">{ProofWidgets.Html.text "Blueprint Graph"}</summary>
        </details>
      }
    let .ok panel ← Js.decode? (α := GraphPanelData) (← Js.Object.get props panelKey)
      | return ← jsx%{<p role="alert">{ProofWidgets.Html.text "Invalid Blueprint graph metadata"}</p>}
    let panelId ← readStringProp props panelIdKey "vbp-lg"
    let hops ← readStringProp props hopsKey
    let fullGraph := hops.isEmpty
    let hasFocus := fullGraph || panel.focus.isSome
    let activeSvgId? ← if hasFocus then readOptStringProp props activeSvgIdKey else pure none
    let countStr := graphCountText panel.shownNodes panel.totalNodes

    let noteNode? : Option Node ←
      if panel.notes.isEmpty then
        pure none
      else
        let items ← panel.notes.mapIdxM fun idx note => do
          let pProps ← match note.detail with
            | some detail =>
              js%{
                "key" := (← JsValue.ofString s!"n:{idx}"),
                "className" := (← js#"vbp-live-graph-note"),
                "title" := (← JsValue.ofString detail)
              }
            | none =>
              js%{
                "key" := (← JsValue.ofString s!"n:{idx}"),
                "className" := (← js#"vbp-live-graph-note")
              }
          jsx%{<p @props={pProps}>{ProofWidgets.Html.text note.message}</p>}
        pure (some (← jsx%{<div key="notes">{Js.Array.ofArray items}</div>}))

    let warningNode? : Option Node ←
      if panel.warnings.isEmpty then
        pure none
      else
        let items ← panel.warnings.mapIdxM fun idx w => do
          jsx%{<p key={← JsValue.ofString s!"w:{idx}"} className="warning">{ProofWidgets.Html.text w}</p>}
        pure (some (← jsx%{<div key="warnings">{Js.Array.ofArray items}</div>}))

    let onRefreshRaw ← Js.Object.get props onRefreshKey
    let refreshProps ← js%{
      "key" := (← js#"refresh"),
      "type" := (← js#"button"),
      "className" := (← js#"vbp-live-graph-btn vbp-live-graph-refresh"),
      "title" := (← js#"Reload generated Blueprint data"),
      "aria-label" := (← js#"Reload generated Blueprint data"),
      "onClick" := onRefreshRaw
    }
    let reload ← jsx%{<button @props={refreshProps}>{ProofWidgets.Html.text "↻"}</button>}
    let notices := noteNode?.toArray ++ warningNode?.toArray
    let bodyChildren : Array Node ←
      if panel.shownNodes == 0 then
        pure (notices.push reload)
      else
        let cone ← readStringProp props coneKey "both"
        let hopsGroup ← jsx%{
          <span key="hops-group" className="vbp-live-graph-group">
            <span key="hops-lbl" className="vbp-live-graph-meta">{ProofWidgets.Html.text "Hops:"}</span>
            {← renderButtonGroup "hops" "Neighborhood hops" hopOptions hops false (← Js.Object.get props onSelectHopsKey)}
          </span>
        }
        let dirGroup ← jsx%{
          <span key="dir-group" className="vbp-live-graph-group">
            <span key="dir-lbl" className="vbp-live-graph-meta">{ProofWidgets.Html.text "Direction:"}</span>
            {← renderButtonGroup "cone" "Dependency direction" coneOptions cone fullGraph (← Js.Object.get props onSelectConeKey)}
          </span>
        }
        let mut toolbarItems : Array Node := #[
          hopsGroup,
          dirGroup
        ]
        if !fullGraph then
          if let some readable := panel.focus then
            toolbarItems := toolbarItems.push (← jsx%{
              <span key="focus" className="vbp-live-graph-focus" title={← JsValue.ofString s!"Focused on {readable}"}>
                {ProofWidgets.Html.text s!"◎ {readable}"}
              </span>
            })
        toolbarItems := toolbarItems.push reload
        let toolbar ← jsx%{<div key="toolbar" className="vbp-live-graph-toolbar">{Js.Array.ofArray toolbarItems}</div>}

        let graphvizComp : FunctionComponent Props :=
          JsHandleView.unsafeCast (← Js.Object.get props graphvizDisplayKey)
        let maximizableComp : FunctionComponent Props :=
          JsHandleView.unsafeCast (← Js.Object.get props maximizableKey)
        let graphHeightPx : Nat := min 360 (max 140 (80 + 60 * panel.shownNodes))
        -- In small graphs, centering the top node can pan the bottom rank out of view.
        -- Remount when changing modes to discard the previous zoom transform.
        let compact := panel.shownNodes <= 5
        let centerOnVertex ← if compact || !hasFocus then
            pure (Js.erase (← Js.Nullable.null (α := Js.Any)))
          else Js.Object.get props centerOnVertexKey
        let graphvizStyle ← js%{ "height" := (← JsValue.ofString s!"{graphHeightPx}px") }
        let graphvizProps ← js%{
          "dot" := (← Js.Object.get props dotKey),
          "key" := (← JsValue.ofString (if compact then "whole" else "focus")),
          "options" := (if compact then compactOptions else graphvizOptions),
          "style" := graphvizStyle,
          "renderDebounceMs" := (← JsValue.ofFloat 200),
          "centerOnVertex" := centerOnVertex,
          "attributer" := (← Js.Object.get props attributerKey),
          "onClickNode" := (← Js.Object.get props onClickNodeKey)
        }
        let graphvizEl ← Node.functionComponent graphvizComp graphvizProps (← Js.Array.empty)
        let graphDiv ← jsx%{
          <div key="graph-box" id={← JsValue.ofString panelId} className="vbp-live-graph">
            {pure graphvizEl}
          </div>
        }
        let maxProps ← js%{ "key" := (← js#"max") }
        let maxEl ← Node.functionComponent maximizableComp maxProps (← Js.Array.ofArray #[graphDiv])
        pure (#[toolbar] ++ notices ++ #[maxEl, ← renderGraphLegend])

    let css := graphPanelCss ++ scopedFocusCss panelId activeSvgId?
    let summaryText := if countStr.isEmpty then "Blueprint Graph" else s!"Blueprint Graph ({countStr})"
    jsx%{
      <details @props={detailsProps}>
        <style key="css">{Node.text (← JsValue.ofString css)}</style>
        <summary key="sum" className="vbp-live-graph-summary">{ProofWidgets.Html.text summaryText}</summary>
        {Js.Array.ofArray bodyChildren}
      </details>
    }

end VersoBlueprint.Vir.Widget
