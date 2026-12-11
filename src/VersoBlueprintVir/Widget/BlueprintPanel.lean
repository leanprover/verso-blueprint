/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.Widget.GraphPanel
public import VersoBlueprintVir.Widget.PreviewPanel
public import Vir.React
public import Vir.ProofWidgets.Jsx

/-!
Unified collapsible Blueprint Infoview panel combining the dependency graph,
live VersoCast document preview, and cursor-local Blueprint statement card.

- On `#doc (Manual)` files with graph nodes, displays a segmented `Preview | Graph`
  tab bar inside one collapsible `Blueprint` panel (defaulting to `Preview`).
- On `#doc (Manual)` files without Blueprint nodes, renders the live preview directly
  without a redundant tab bar.
- On plain `.lean` files, renders the local dependency graph together with the
  cursor-local `Blueprint Statement` card (when active) inside the single panel.
-/

public section
namespace VersoBlueprint.Vir.Widget

open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

/-- Stylesheet for the unified collapsible Blueprint Infoview panel and segmented tab bar. -/
def blueprintPanelCss : String := r#"
.vbp-blueprint-panel {
  margin: 0.35rem 0 0.25rem 0;
}
.vbp-blueprint-summary {
  cursor: pointer;
  user-select: none;
  font-weight: 600;
  margin-bottom: 0.3rem;
}
.vbp-blueprint-summary-meta {
  margin-left: 0.45rem;
  font-weight: 400;
  font-size: 0.85em;
  color: var(--vscode-descriptionForeground, #888888);
}
.vbp-blueprint-tabs {
  display: inline-flex;
  align-items: center;
  gap: 2px;
  margin: 0.1rem 0 0.4rem 0;
  padding: 2px;
  border: 1px solid var(--vscode-panel-border, rgba(128, 128, 128, 0.3));
  border-radius: 5px;
  background: var(--vscode-editorWidget-background, rgba(128, 128, 128, 0.08));
  max-width: 100%;
}
.vbp-blueprint-tab {
  border: 1px solid transparent;
  background: transparent;
  color: var(--vscode-descriptionForeground, var(--vscode-editor-foreground, inherit));
  border-radius: 3px;
  padding: 2px 10px;
  font-size: 0.85em;
  font-weight: 500;
  line-height: 1.4;
  cursor: pointer;
  white-space: nowrap;
}
.vbp-blueprint-tab:hover {
  color: var(--vscode-editor-foreground, inherit);
  background: var(--vscode-toolbar-hoverBackground, rgba(128, 128, 128, 0.15));
}
.vbp-blueprint-tab[aria-selected="true"] {
  background: var(--vscode-button-background, #0e639c);
  border-color: var(--vscode-contrastActiveBorder, var(--vscode-button-background, #0e639c));
  outline: 1px solid var(--vscode-contrastActiveBorder, transparent);
  color: var(--vscode-button-foreground, #ffffff);
  font-weight: 600;
}
.vbp-blueprint-tab:focus-visible {
  outline: 1px solid var(--vscode-focusBorder, #007fd4);
  outline-offset: 1px;
}
.vbp-blueprint-tabpanel {
  min-width: 0;
}
.vbp-blueprint-panel .vbp-live-graph-embedded,
.vbp-blueprint-panel .vbp-live-preview-embedded {
  margin: 0;
}
.vbp-blueprint-panel .vbp-cursor-card-panel.vbp-live-preview-embedded {
  margin-top: 0.45rem;
}
.vbp-cursor-card-heading {
  font-size: 0.82em;
  font-weight: 600;
  color: var(--vscode-descriptionForeground, inherit);
  margin-bottom: 0.25rem;
}
"#

private def readBpBool (props : @& Props) (key : Js.String) (fallback : Bool := false) :
    RuntimeM Bool := do
  match ← Js.cast? (target := Js Bool) (← Js.Object.get props key) with
  | some b => JsValue.toBool b
  | none => pure fallback

private def readBpString (props : @& Props) (key : Js.String) (fallback : String := "") :
    RuntimeM String := do
  match ← Js.cast? (target := Js.String) (← Js.Object.get props key) with
  | some s => JsValue.toString s
  | none => pure fallback

private def readBpOptString (props : @& Props) (key : Js.String) :
    RuntimeM (Option String) := do
  match ← Js.cast? (target := Js.String) (← Js.Object.get props key) with
  | some s =>
    let text ← JsValue.toString s
    pure (if text.isEmpty then none else some text)
  | none => pure none

private def readBpNat (props : @& Props) (key : Js.String) (fallback : Nat := 0) :
    RuntimeM Nat := do
  match ← Js.cast? (target := Js Float) (← Js.Object.get props key) with
  | some n =>
    let f ← JsValue.toFloat n
    if f < 0 then pure fallback else pure f.toUInt64.toNat
  | none => pure fallback

/-- Compact tab label for the `Graph` tab (`Graph`, `Graph (2)`, or `Graph (2/4)`). -/
def graphTabLabel (hasNodes : Bool) (shownNodes totalNodes : Nat) : String :=
  if !hasNodes then
    "Graph"
  else if shownNodes < totalNodes then
    s!"Graph ({shownNodes}/{totalNodes})"
  else
    s!"Graph ({totalNodes})"

/-- Native React `FunctionComponent` rendering the unified Blueprint Infoview panel. -/
def createBlueprintPanel
    (graphPanel : FunctionComponent Props)
    (previewPanel : FunctionComponent Props) : RuntimeM (FunctionComponent Props) := do
  let panelIdKey ← js#"panelId"
  let optionVerifiedKey ← js#"optionVerified"
  let isOpenKey ← js#"isOpen"
  let onToggleOpenKey ← js#"onToggleOpen"
  let hasManualDocKey ← js#"hasManualDoc"
  let showGraphKey ← js#"showGraph"
  let hasCursorCardKey ← js#"hasCursorCard"
  let hasGraphNodesKey ← js#"hasGraphNodes"
  let shownNodesKey ← js#"shownNodes"
  let totalNodesKey ← js#"totalNodes"
  let focusLabelKey ← js#"focusLabel"
  let activeTabKey ← js#"activeTab"
  let onSelectPreviewKey ← js#"onSelectPreview"
  let onSelectGraphKey ← js#"onSelectGraph"
  let onTabKeyDownKey ← js#"onTabKeyDown"
  let graphPropsKey ← js#"graphProps"
  let previewPropsKey ← js#"previewProps"

  FunctionComponent.ofLean fun props => do
    let hasManualDoc ← readBpBool props hasManualDocKey
    let showGraph ← readBpBool props showGraphKey
    let hasCursorCard ← readBpBool props hasCursorCardKey
    if !hasManualDoc && !showGraph && !hasCursorCard then
      return JsHandleView.unsafeCast (← Js.Nullable.null (α := Js.Any))

    let panelId ← readBpString props panelIdKey "vbp-bp"
    let optionVerified ← readBpBool props optionVerifiedKey
    let isOpen ← readBpBool props isOpenKey true
    let onToggleOpen ← Js.Object.get props onToggleOpenKey
    let hasGraphNodes ← readBpBool props hasGraphNodesKey
    let shownNodes ← readBpNat props shownNodesKey 0
    let totalNodes ← readBpNat props totalNodesKey 0
    let focusLabel? ← readBpOptString props focusLabelKey
    let activeTabRaw ← readBpString props activeTabKey "preview"
    let activeTab := if activeTabRaw == "graph" then "graph" else "preview"
    let graphProps : Props := JsHandleView.unsafeCast (← Js.Object.get props graphPropsKey)
    let previewProps : Props := JsHandleView.unsafeCast (← Js.Object.get props previewPropsKey)

    let countStr := graphCountText hasGraphNodes shownNodes totalNodes
    let summaryTitle :=
      if hasManualDoc && !showGraph then
        "Blueprint Preview"
      else if !hasManualDoc && !showGraph && hasCursorCard then
        "Blueprint Statement"
      else
        "Blueprint"
    let summaryMeta? : Option String :=
      if hasManualDoc && showGraph then
        match focusLabel? with
        | some lbl => some s!"◎ {formatPublicLabel lbl}"
        | none => if countStr.isEmpty then none else some s!"({countStr})"
      else if !hasManualDoc && showGraph && !countStr.isEmpty then
        some s!"({countStr})"
      else
        none

    let mut summaryChildren : Array Node := #[
      ← jsx%{<span key="title" className="vbp-blueprint-title">{ProofWidgets.Html.text summaryTitle}</span>}
    ]
    if let some metaText := summaryMeta? then
      summaryChildren := summaryChildren.push (← jsx%{
        <span key="meta" className="vbp-blueprint-summary-meta">{ProofWidgets.Html.text metaText}</span>
      })

    let bodyChildren : Array Node ←
      if hasManualDoc then
        let previewTabId := s!"{panelId}-tab-preview"
        let graphTabId := s!"{panelId}-tab-graph"
        let previewPanelId := s!"{panelId}-panel-preview"
        let graphPanelId := s!"{panelId}-panel-graph"
        let previewSelected := !showGraph || activeTab == "preview"
        let graphSelected := showGraph && activeTab == "graph"
        let mut children : Array Node := #[]
        if showGraph then
          let onSelectPreview ← Js.Object.get props onSelectPreviewKey
          let onSelectGraph ← Js.Object.get props onSelectGraphKey
          let onTabKeyDown ← Js.Object.get props onTabKeyDownKey
          let previewBtnProps ← js%{
            "key" := (← js#"tab-preview"),
            "id" := (← JsValue.ofString previewTabId),
            "type" := (← js#"button"),
            "role" := (← js#"tab"),
            "aria-selected" := (← JsValue.ofBool previewSelected),
            "aria-controls" := (← JsValue.ofString previewPanelId),
            "tabIndex" := (← JsValue.ofFloat (if previewSelected then 0 else -1)),
            "data-vbp-tab" := (← js#"preview"),
            "className" := (← js#"vbp-blueprint-tab"),
            "onClick" := onSelectPreview,
            "onKeyDown" := onTabKeyDown
          }
          let graphBtnProps ← js%{
            "key" := (← js#"tab-graph"),
            "id" := (← JsValue.ofString graphTabId),
            "type" := (← js#"button"),
            "role" := (← js#"tab"),
            "aria-selected" := (← JsValue.ofBool graphSelected),
            "aria-controls" := (← JsValue.ofString graphPanelId),
            "tabIndex" := (← JsValue.ofFloat (if graphSelected then 0 else -1)),
            "data-vbp-tab" := (← js#"graph"),
            "className" := (← js#"vbp-blueprint-tab"),
            "onClick" := onSelectGraph,
            "onKeyDown" := onTabKeyDown
          }
          children := children.push (← jsx%{
            <div key="tabs" className="vbp-blueprint-tabs" role="tablist" aria-label="Blueprint view">
              <button @props={previewBtnProps}>{ProofWidgets.Html.text "Preview"}</button>
              <button @props={graphBtnProps}>{ProofWidgets.Html.text (graphTabLabel hasGraphNodes shownNodes totalNodes)}</button>
            </div>
          })
        -- Always render the Preview pane with a stable React key (`pane-preview`) so
        -- toggling graph availability never remounts the live Preview tree, and keep it
        -- mounted while hidden so Graph→Preview node clicks can inspect `[data-bp-label]` cards.
        let previewEl ← Node.functionComponent previewPanel previewProps (← Js.Array.empty)
        let previewPaneProps ←
          if showGraph then
            js%{
              "key" := (← js#"pane-preview"),
              "id" := (← JsValue.ofString previewPanelId),
              "role" := (← js#"tabpanel"),
              "aria-labelledby" := (← JsValue.ofString previewTabId),
              "hidden" := (← JsValue.ofBool (!previewSelected)),
              "className" := (← js#"vbp-blueprint-tabpanel")
            }
          else
            js%{
              "key" := (← js#"pane-preview"),
              "className" := (← js#"vbp-blueprint-tabpanel")
            }
        children := children.push (← jsx%{<div @props={previewPaneProps}>{pure previewEl}</div>})
        if showGraph then
          -- Always mount the Graph `tabpanel` wrapper so `aria-controls` on the Graph tab
          -- always references an existing element, while gating `GraphPanel` (d3-graphviz)
          -- on `isOpen && graphSelected` so SVG layout only runs in a visible container.
          let graphPaneProps ← js%{
            "key" := (← js#"pane-graph"),
            "id" := (← JsValue.ofString graphPanelId),
            "role" := (← js#"tabpanel"),
            "aria-labelledby" := (← JsValue.ofString graphTabId),
            "hidden" := (← JsValue.ofBool (!graphSelected)),
            "className" := (← js#"vbp-blueprint-tabpanel")
          }
          if isOpen && graphSelected then
            let graphEl ← Node.functionComponent graphPanel graphProps (← Js.Array.empty)
            children := children.push (← jsx%{<div @props={graphPaneProps}>{pure graphEl}</div>})
          else
            children := children.push (← jsx%{<div @props={graphPaneProps}/>})
        pure children
      else
        let mut children : Array Node := #[]
        -- Gate `GraphPanel` on `isOpen` in plain `.lean` mode as well so Graphviz never
        -- lays out inside a collapsed `<details>` container with zero visible height.
        if isOpen && showGraph then
          let graphEl ← Node.functionComponent graphPanel graphProps (← Js.Array.empty)
          children := children.push (← jsx%{<div key="plain-graph" className="vbp-blueprint-tabpanel">{pure graphEl}</div>})
        if hasCursorCard then
          let previewEl ← Node.functionComponent previewPanel previewProps (← Js.Array.empty)
          children := children.push (← jsx%{<div key="plain-preview" className="vbp-blueprint-tabpanel">{pure previewEl}</div>})
        pure children

    let detailsProps ← js%{
      "open" := (← JsValue.ofBool isOpen),
      "hidden" := (← JsValue.ofBool (!optionVerified)),
      "className" := (← js#"vbp-blueprint-panel"),
      "onToggle" := onToggleOpen
    }
    jsx%{
      <details @props={detailsProps}>
        <style key="bp-css">{Node.text (← JsValue.ofString blueprintPanelCss)}</style>
        <summary key="bp-sum" className="vbp-blueprint-summary">{Js.Array.ofArray summaryChildren}</summary>
        {Js.Array.ofArray bodyChildren}
      </details>
    }

end VersoBlueprint.Vir.Widget
