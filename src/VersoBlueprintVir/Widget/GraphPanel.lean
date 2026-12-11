/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintRuntime.GraphTheme
public import VersoBlueprintVir.Widget.Renderer
public import Vir.React
public import Vir.ProofWidgets.Jsx

/-!
Lean/VIR React component for the live `BlueprintGraph` Infoview panel.

Owns the graph panel CSS, scoped focus-node highlight CSS, hop/cone button groups,
focus chip, node count summary, warnings/error presentation, and `<details>` shell,
leaving only native ProofWidgets `GraphvizDisplay`/`Maximizable` leaves and RPC
session lifecycle in the thin JavaScript host.
-/

public section
namespace VersoBlueprint.Vir.Widget

open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

/-- Scoped CSS for the Blueprint Graph Infoview panel. -/
def graphPanelCss : String := r#"
.vbp-live-graph-panel {
  margin: 0.25rem 0;
}
.vbp-live-graph-summary {
  cursor: pointer;
  user-select: none;
  font-weight: 600;
  margin-bottom: 0.25rem;
}
.vbp-live-graph-toolbar {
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
.vbp-live-graph-sep {
  display: inline-block;
  width: 1px;
  height: 14px;
  background: var(--vscode-panel-border, rgba(128, 128, 128, 0.35));
  margin: 0 2px;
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
  max-width: 24ch;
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
.vbp-live-graph {
  background: var(--vscode-editor-background, transparent);
}
.vbp-live-graph svg g.graph > polygon:first-of-type {
  fill: transparent;
  stroke: none;
}
.vbp-live-graph svg g.cluster > text {
  fill: var(--vscode-editor-foreground, currentColor);
}
.vbp-live-graph svg g.cluster > polygon,
.vbp-live-graph svg g.cluster > path {
  stroke: var(--vscode-editorWidget-border, var(--vscode-panel-border, #94a3b8));
}
.vbp-live-graph svg g.edge > path {
  stroke: var(--vscode-descriptionForeground, #6b7280);
}
.vbp-live-graph svg g.edge > polygon {
  fill: var(--vscode-descriptionForeground, #6b7280);
  stroke: var(--vscode-descriptionForeground, #6b7280);
}
.vbp-live-graph-legend {
  margin-top: 0.3rem;
  font-size: 0.8em;
  color: var(--vscode-descriptionForeground, inherit);
}
.vbp-live-graph-legend > summary {
  cursor: pointer;
  user-select: none;
  opacity: 0.85;
}
.vbp-live-graph-legend-grid {
  display: flex;
  flex-wrap: wrap;
  gap: 0.35rem 0.7rem;
  padding: 0.35rem 0.45rem;
  margin-top: 0.25rem;
  border: 1px solid var(--vscode-panel-border, rgba(128, 128, 128, 0.25));
  border-radius: 4px;
  background: var(--vscode-editorWidget-background, rgba(128, 128, 128, 0.06));
}
.vbp-live-graph-legend-item {
  display: inline-flex;
  align-items: center;
  gap: 0.3rem;
  white-space: nowrap;
}
.vbp-live-graph-swatch {
  display: inline-block;
  width: 12px;
  height: 10px;
  border-style: solid;
  border-width: 2px;
  box-sizing: border-box;
  flex-shrink: 0;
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
def graphCountText (hasNodes : Bool) (shownNodes totalNodes : Nat) : String :=
  if !hasNodes then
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

private def readNatProp (props : @& Props) (key : Js.String) (fallback : Nat := 0) :
    RuntimeM Nat := do
  match ← Js.cast? (target := Js Float) (← Js.Object.get props key) with
  | some n =>
    let f ← JsValue.toFloat n
    if f < 0 then pure fallback else pure f.toUInt64.toNat
  | none => pure fallback

private def readOptNatProp (props : @& Props) (key : Js.String) : RuntimeM (Option Nat) := do
  match ← Js.cast? (target := Js Float) (← Js.Object.get props key) with
  | some n =>
    let f ← JsValue.toFloat n
    if f < 0 then pure none else pure (some f.toUInt64.toNat)
  | none => pure none

private def readStringArrayProp (props : @& Props) (key : Js.String) :
    RuntimeM (Array String) := do
  let raw ← Js.Object.get props key
  if Js.Nullable.isNull (JsHandleView.unsafeCast raw : Js.Nullable Js.Any) ||
      (← Js.UndefinedOr.isUndefined (JsHandleView.unsafeCast raw : Js.UndefinedOr Js.Any)) then
    return #[]
  let lenRaw ← Js.Object.get raw (← js#"length")
  let len ← match ← Js.cast? (target := Js Float) lenRaw with
    | some f => pure (← JsValue.toFloat f).toUInt32.toNat
    | none => return #[]
  let mut out : Array String := Array.mkEmpty len
  for i in [:len] do
    let item ← Js.Object.get raw (← JsValue.ofString (toString i))
    if let some s ← Js.cast? (target := Js.String) item then
      out := out.push (← JsValue.toString s)
  return out

private def readNotesProp (props : @& Props) (key : Js.String) :
    RuntimeM (Array (String × Option String)) := do
  let raw ← Js.Object.get props key
  if Js.Nullable.isNull (JsHandleView.unsafeCast raw : Js.Nullable Js.Any) ||
      (← Js.UndefinedOr.isUndefined (JsHandleView.unsafeCast raw : Js.UndefinedOr Js.Any)) then
    return #[]
  let lenRaw ← Js.Object.get raw (← js#"length")
  let len ← match ← Js.cast? (target := Js Float) lenRaw with
    | some f => pure (← JsValue.toFloat f).toUInt32.toNat
    | none => return #[]
  let msgKey ← js#"message"
  let detailKey ← js#"detail"
  let mut out : Array (String × Option String) := Array.mkEmpty len
  for i in [:len] do
    let item ← Js.Object.get raw (← JsValue.ofString (toString i))
    if let some s ← Js.cast? (target := Js.String) item then
      out := out.push (← JsValue.toString s, none)
    else if !Js.Nullable.isNull (JsHandleView.unsafeCast item : Js.Nullable Js.Any) &&
        !(← Js.UndefinedOr.isUndefined (JsHandleView.unsafeCast item : Js.UndefinedOr Js.Any)) then
      let msgRaw ← Js.Object.get item msgKey
      if let some msgJs ← Js.cast? (target := Js.String) msgRaw then
        let msg ← JsValue.toString msgJs
        let detailRaw ← Js.Object.get item detailKey
        let detail? ← match ← Js.cast? (target := Js.String) detailRaw with
          | some d =>
            let s ← JsValue.toString d
            pure (if s.isEmpty then none else some s)
          | none => pure none
        out := out.push (msg, detail?)
  return out

private def renderHopButtonGroup
    (activeHops? : Option Nat)
    (hopHandlers : Js.Array (Js.Function1 SyntheticEvent Unit)) : ReactM Node := do
  let options : Array (String × String × Option Nat) := #[
    ("1", "1-hop neighborhood", some 1),
    ("2", "2-hop neighborhood", some 2),
    ("3", "3-hop neighborhood", some 3),
    ("All", "Full dependency graph", none)
  ]
  let buttons ← options.mapIdxM fun idx (label, title, value?) => do
    let pressed := if activeHops? == value? then "true" else "false"
    let onClick ← Js.Object.get hopHandlers (← JsValue.ofString (toString idx))
    let btnProps ← js%{
      "key" := (← JsValue.ofString label),
      "type" := (← js#"button"),
      "className" := (← js#"vbp-live-graph-btn"),
      "title" := (← JsValue.ofString title),
      "aria-pressed" := (← JsValue.ofString pressed),
      "onClick" := onClick
    }
    jsx%{<button @props={btnProps}>{ProofWidgets.Html.text label}</button>}
  let groupProps ← js%{
    "key" := (← js#"hops"),
    "className" := (← js#"vbp-live-graph-hops"),
    "role" := (← js#"group"),
    "aria-label" := (← js#"Neighborhood hops")
  }
  jsx%{<span @props={groupProps}>{Js.Array.ofArray buttons}</span>}

private def renderConeButtonGroup
    (activeCone : String)
    (disabled : Bool)
    (coneHandlers : Js.Array (Js.Function1 SyntheticEvent Unit)) : ReactM Node := do
  let options : Array (String × String × String) := #[
    ("Both", "Prerequisites and dependents", "both"),
    ("Uses ↑", "Prerequisites only (upstream)", "up"),
    ("Used by ↓", "Dependents only (downstream)", "down")
  ]
  let buttons ← options.mapIdxM fun idx (label, title, value) => do
    let pressed := if !disabled && activeCone == value then "true" else "false"
    let onClick ← Js.Object.get coneHandlers (← JsValue.ofString (toString idx))
    let btnProps ← js%{
      "key" := (← JsValue.ofString label),
      "type" := (← js#"button"),
      "className" := (← js#"vbp-live-graph-btn"),
      "title" := (← JsValue.ofString title),
      "aria-pressed" := (← JsValue.ofString pressed),
      "disabled" := (← JsValue.ofBool disabled),
      "onClick" := onClick
    }
    jsx%{<button @props={btnProps}>{ProofWidgets.Html.text label}</button>}
  let groupProps ← js%{
    "key" := (← js#"cone"),
    "className" := (← js#"vbp-live-graph-hops"),
    "role" := (← js#"group"),
    "aria-label" := (← js#"Dependency direction")
  }
  jsx%{<span @props={groupProps}>{Js.Array.ofArray buttons}</span>}

private def renderLegendSwatch (key label bg border radius : String) : ReactM Node := do
  let swatchStyle ← js%{
    "background" := (← JsValue.ofString bg),
    "borderColor" := (← JsValue.ofString border),
    "borderRadius" := (← JsValue.ofString radius)
  }
  jsx%{
    <span key={← JsValue.ofString key} className="vbp-live-graph-legend-item">
      <span key="sw" className="vbp-live-graph-swatch" style={swatchStyle} aria-hidden="true"/>
      <span key="lbl">{ProofWidgets.Html.text label}</span>
    </span>
  }

/-- Compact collapsible legend reflecting the active `GraphTheme` palette. -/
private def renderGraphLegend (theme : VersoBlueprint.GraphTheme) : ReactM Node := do
  let p := VersoBlueprint.GraphPalette.ofTheme theme
  let items : Array Node := #[
    ← renderLegendSwatch "def" "Def (box)" p.definitionBg p.statementBorderUnassessed "2px",
    ← renderLegendSwatch "thm" "Thm (oval)" p.proofBgNeutral p.statementBorderUnassessed "999px",
    ← renderLegendSwatch "ready" "Stmt ready" p.proofBgNeutral p.statementBorderReady "999px",
    ← renderLegendSwatch "blocked" "Stmt blocked" p.proofBgNeutral p.statementBorderBlocked "999px",
    ← renderLegendSwatch "inc" "Incomplete" p.proofBgIncomplete p.statementBorderFormalized "999px",
    ← renderLegendSwatch "form" "Formalized" p.proofBgFormalized p.statementBorderFormalized "999px",
    ← renderLegendSwatch "anc" "All ancestors" p.proofBgFormalizedAnc p.statementBorderFormalized "999px",
    ← renderLegendSwatch "unk" "Unknown ref" p.unresolvedFill p.unresolvedBorder "2px"
  ]
  jsx%{
    <details key="legend" className="vbp-live-graph-legend" data-vbp-theme={← JsValue.ofString theme.toString}>
      <summary key="sum">{ProofWidgets.Html.text "Legend"}</summary>
      <div key="grid" className="vbp-live-graph-legend-grid">{Js.Array.ofArray items}</div>
    </details>
  }

/-- Native React `FunctionComponent` rendering the full `BlueprintGraph` Infoview panel. -/
def createGraphPanel : RuntimeM (FunctionComponent Props) := do
  let panelIdKey ← js#"panelId"
  let embeddedKey ← js#"embedded"
  let optionVerifiedKey ← js#"optionVerified"
  let readyKey ← js#"ready"
  let enabledKey ← js#"enabled"
  let hopsKey ← js#"hops"
  let coneKey ← js#"cone"
  let themeKey ← js#"theme"
  let focusLabelKey ← js#"focusLabel"
  let activeSvgIdKey ← js#"activeSvgId"
  let dotKey ← js#"dot"
  let hasViewKey ← js#"hasView"
  let hasNodesKey ← js#"hasNodes"
  let totalNodesKey ← js#"totalNodes"
  let shownNodesKey ← js#"shownNodes"
  let warningsKey ← js#"warnings"
  let notesKey ← js#"notes"
  let errorKey ← js#"error"
  let centerOnVertexKey ← js#"centerOnVertex"
  let onSelectHopsKey ← js#"onSelectHops"
  let onSelectConeKey ← js#"onSelectCone"
  let onRefreshKey ← js#"onRefresh"
  let attributerKey ← js#"attributer"
  let onClickNodeKey ← js#"onClickNode"
  let graphvizDisplayKey ← js#"GraphvizDisplay"
  let maximizableKey ← js#"Maximizable"
  let graphvizOptions ← js%{ "useWorker" := (← JsValue.ofBool false) }
  let errorStyle ← js%{ "color" := (← js#"var(--vscode-errorForeground, red)") }

  FunctionComponent.ofLean fun props => do
    -- Memoize button click handlers unconditionally before early returns (Rules of Hooks)
    -- so re-renders never allocate fresh Lean-backed callbacks.
    let onSelectHopsRaw ← Js.Object.get props onSelectHopsKey
    let onSelectConeRaw ← Js.Object.get props onSelectConeKey
    let mkHopHandlers ← Js.Function.ofLean0 do
      let onSelectHops : Js.Function1 Js.Any Unit := JsHandleView.unsafeCast onSelectHopsRaw
      let values : Array (Option Nat) := #[some 1, some 2, some 3, none]
      let fns ← values.mapM fun value? => do
        Js.Function.ofLeanVoid fun (_ : SyntheticEvent) => do
          let arg : Js.Any ← match value? with
            | some n => pure (Js.erase (← JsValue.ofFloat n.toFloat))
            | none => pure (Js.erase (← Js.Nullable.null (α := Js.Any)))
          Js.Function.callVoid onSelectHops arg
      Js.Array.ofArray fns
    let hopHandlers : Js.Array (Js.Function1 SyntheticEvent Unit) ←
      Hooks.useMemo mkHopHandlers (← js#[onSelectHopsRaw])
    let mkConeHandlers ← Js.Function.ofLean0 do
      let onSelectCone : Js.Function1 Js.String Unit := JsHandleView.unsafeCast onSelectConeRaw
      let values : Array String := #["both", "up", "down"]
      let fns ← values.mapM fun value => do
        Js.Function.ofLeanVoid fun (_ : SyntheticEvent) => do
          Js.Function.callVoid onSelectCone (← JsValue.ofString value)
      Js.Array.ofArray fns
    let coneHandlers : Js.Array (Js.Function1 SyntheticEvent Unit) ←
      Hooks.useMemo mkConeHandlers (← js#[onSelectConeRaw])

    let ready ← readBoolProp props readyKey
    let enabled ← readBoolProp props enabledKey
    if !ready || !enabled then
      return JsHandleView.unsafeCast (← Js.Nullable.null (α := Js.Any))

    let hasView ← readBoolProp props hasViewKey
    let error? ← readOptStringProp props errorKey
    if !hasView && error?.isNone then
      return JsHandleView.unsafeCast (← Js.Nullable.null (α := Js.Any))

    let hasNodes ← readBoolProp props hasNodesKey
    let warnings ← readStringArrayProp props warningsKey
    let notes ← readNotesProp props notesKey
    if hasView && !hasNodes && warnings.isEmpty && notes.isEmpty && error?.isNone then
      return JsHandleView.unsafeCast (← Js.Nullable.null (α := Js.Any))

    let panelId ← readStringProp props panelIdKey "vbp-lg"
    let optionVerified ← readBoolProp props optionVerifiedKey
    let hops? ← readOptNatProp props hopsKey
    let fullGraph := hops?.isNone
    let cone ← readStringProp props coneKey "both"
    let themeStr ← readStringProp props themeKey "light"
    let theme := VersoBlueprint.GraphTheme.ofString? themeStr |>.getD .light
    let focusLabel? ← readOptStringProp props focusLabelKey
    let activeSvgId? ← readOptStringProp props activeSvgIdKey
    let dot ← readStringProp props dotKey ""
    let totalNodes ← readNatProp props totalNodesKey 0
    let shownNodes ← readNatProp props shownNodesKey 0
    let countStr := graphCountText hasNodes shownNodes totalNodes

    let noteNode? : Option Node ←
      if notes.isEmpty then
        pure none
      else
        let items ← notes.mapIdxM fun idx (msg, detail?) => do
          let pProps ← match detail? with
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
          jsx%{<p @props={pProps}>{ProofWidgets.Html.text msg}</p>}
        pure (some (← jsx%{<div key="notes">{Js.Array.ofArray items}</div>}))

    let warningNode? : Option Node ←
      if warnings.isEmpty then
        pure none
      else
        let items ← warnings.mapIdxM fun idx w => do
          jsx%{<p key={← JsValue.ofString s!"w:{idx}"} className="warning">{ProofWidgets.Html.text w}</p>}
        pure (some (← jsx%{<div key="warnings">{Js.Array.ofArray items}</div>}))

    let errorNode? : Option Node ←
      match error? with
      | some msg => pure (some (← jsx%{<p key="err" style={errorStyle}>{ProofWidgets.Html.text msg}</p>}))
      | none => pure none

    let bodyChildren : Array Node ←
      if error?.isSome && !hasView then
        pure errorNode?.toArray
      else if !hasView || !hasNodes then
        pure (noteNode?.toArray ++ warningNode?.toArray ++ errorNode?.toArray)
      else
        let onRefreshRaw ← Js.Object.get props onRefreshKey
        let refreshProps ← js%{
          "key" := (← js#"refresh"),
          "type" := (← js#"button"),
          "className" := (← js#"vbp-live-graph-btn vbp-live-graph-refresh"),
          "title" := (← js#"Reload generated Blueprint data"),
          "aria-label" := (← js#"Reload generated Blueprint data"),
          "onClick" := onRefreshRaw
        }
        let hopsGroup ← jsx%{
          <span key="hops-group" className="vbp-live-graph-group">
            <span key="hops-lbl" className="vbp-live-graph-meta">{ProofWidgets.Html.text "Hops:"}</span>
            {← renderHopButtonGroup hops? hopHandlers}
          </span>
        }
        let dirGroup ← jsx%{
          <span key="dir-group" className="vbp-live-graph-group">
            <span key="dir-lbl" className="vbp-live-graph-meta">{ProofWidgets.Html.text "Direction:"}</span>
            {← renderConeButtonGroup cone fullGraph coneHandlers}
          </span>
        }
        let mut toolbarItems : Array Node := #[
          hopsGroup,
          ← jsx%{<span key="sep" className="vbp-live-graph-sep" aria-hidden="true"/>},
          dirGroup
        ]
        if !fullGraph then
          if let some focus := focusLabel? then
            let readable := formatPublicLabel focus
            toolbarItems := toolbarItems.push (← jsx%{
              <span key="focus" className="vbp-live-graph-focus" title={← JsValue.ofString s!"Focused on {readable}"}>
                {ProofWidgets.Html.text s!"◎ {readable}"}
              </span>
            })
        toolbarItems := toolbarItems.push (← jsx%{<button @props={refreshProps}>{ProofWidgets.Html.text "↻"}</button>})
        let toolbar ← jsx%{<div key="toolbar" className="vbp-live-graph-toolbar">{Js.Array.ofArray toolbarItems}</div>}

        let graphvizComp : FunctionComponent Props :=
          JsHandleView.unsafeCast (← Js.Object.get props graphvizDisplayKey)
        let maximizableComp : FunctionComponent Props :=
          JsHandleView.unsafeCast (← Js.Object.get props maximizableKey)
        let graphHeightPx : Nat := min 360 (max 140 (80 + 60 * shownNodes))
        let graphvizStyle ← js%{ "height" := (← JsValue.ofString s!"{graphHeightPx}px") }
        let graphvizProps ← js%{
          "dot" := (← JsValue.ofString dot),
          "options" := graphvizOptions,
          "style" := graphvizStyle,
          "renderDebounceMs" := (← JsValue.ofFloat 200),
          "centerOnVertex" := (← Js.Object.get props centerOnVertexKey),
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
        let mut out : Array Node := #[toolbar]
        if let some n := noteNode? then
          out := out.push n
        if let some w := warningNode? then
          out := out.push w
        out := out.push maxEl
        out := out.push (← renderGraphLegend theme)
        if let some e := errorNode? then
          out := out.push e
        pure out

    let css := graphPanelCss ++ scopedFocusCss panelId activeSvgId?
    let summaryText := if countStr.isEmpty then "Blueprint Graph" else s!"Blueprint Graph ({countStr})"
    let embedded ← readBoolProp props embeddedKey false
    if embedded then
      let containerProps ← js%{
        "className" := (← js#"vbp-live-graph-panel vbp-live-graph-embedded"),
        "data-vbp-graph-summary" := (← JsValue.ofString summaryText)
      }
      return ← jsx%{
        <div @props={containerProps}>
          <style key="css">{Node.text (← JsValue.ofString css)}</style>
          {Js.Array.ofArray bodyChildren}
        </div>
      }
    let detailsProps ← js%{
      "open" := (← JsValue.ofBool true),
      "hidden" := (← JsValue.ofBool (!optionVerified)),
      "className" := (← js#"vbp-live-graph-panel")
    }
    jsx%{
      <details @props={detailsProps}>
        <style key="css">{Node.text (← JsValue.ofString css)}</style>
        <summary key="sum" className="vbp-live-graph-summary">{ProofWidgets.Html.text summaryText}</summary>
        {Js.Array.ofArray bodyChildren}
      </details>
    }

end VersoBlueprint.Vir.Widget
