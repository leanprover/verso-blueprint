/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.Widget.Renderer
public import VersoCast.Debug
public import Vir.React
public import Vir.ProofWidgets.Jsx

/-!
Lean/VIR React component for the live Cast Blueprint document preview panel.

Renders the `<details open className="vbp-live-preview-panel">` container, sticky
controls header (`Follow cursor`, `Debug`, `Highlight changes`), one-line status
row, optional `VersoCast.Debug` timing panel, and the live `PreviewBridge.view`
document tree.
-/

public section
namespace VersoBlueprint.Vir.Widget

open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

/-- Dedicated CSS for the live Cast Blueprint Preview Infoview panel so preview
styling stays active even when `GraphPanel` returns `null` (loading, error, or a
`#doc (Manual)` file with zero Blueprint nodes). -/
def previewPanelCss : String := r#"
.vbp-live-preview-panel {
  margin: 0.35rem 0 0.25rem 0;
}
.vbp-live-preview-summary {
  cursor: pointer;
  user-select: none;
  font-weight: 600;
  margin-bottom: 0.25rem;
}
.vbp-preview-header {
  display: grid;
  gap: 0.25em;
  position: sticky;
  top: 0;
  z-index: 1;
  background: var(--vscode-editor-background, transparent);
  padding: 0.25em 0 0.35em 0;
}
.vbp-preview-controls {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 0.3em 0.85em;
  font-size: 0.85em;
  color: var(--vscode-descriptionForeground, inherit);
}
.vbp-preview-toggle {
  white-space: nowrap;
  cursor: pointer;
}
.vbp-preview-debug-toggle {
  margin-left: auto;
  opacity: 0.72;
}
.vbp-preview-debug-toggle:hover {
  opacity: 1;
}
.vbp-preview-status {
  min-width: 0;
  color: var(--vscode-descriptionForeground, inherit);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}
.vbp-preview-status-error {
  color: var(--vscode-errorForeground, red);
}
.vbp-preview-retry-btn {
  border: 1px solid var(--vscode-panel-border, rgba(128, 128, 128, 0.35));
  background: var(--vscode-button-secondaryBackground, rgba(128, 128, 128, 0.2));
  color: var(--vscode-button-secondaryForeground, var(--vscode-editor-foreground, inherit));
  border-radius: 3px;
  padding: 1px 7px;
  font-size: 0.9em;
  cursor: pointer;
}
.vbp-preview-retry-btn:hover {
  background: var(--vscode-button-secondaryHoverBackground, rgba(128, 128, 128, 0.32));
}
.vbp-live-preview-panel .vir-verso-document {
  padding: 0;
  border: 0;
  background: transparent;
}
.vbp-live-preview-panel .vir-verso-document h1 {
  font-size: 1.25em;
}
.vbp-live-preview-panel .vir-verso-document h2 {
  font-size: 1.12em;
}
.vbp-live-preview-panel .vir-verso-document h3 {
  font-size: 1.02em;
}
[data-cast-preview] .vir-verso-block-focused {
  scroll-margin-top: calc(var(--cast-shell-height, 0px) + 0.5em);
  scroll-margin-bottom: 0.5em;
}
[data-cast-preview-current="false"] > :not(header) {
  opacity: 0.6;
  transition: opacity 0.15s 0.3s;
}
.vbp-card {
  display: grid;
  gap: 6px;
  padding: 8px 10px;
  border: 1px solid var(--vscode-panel-border, rgba(128, 128, 128, 0.32));
  border-radius: 5px;
}
.vbp-card-statement {
  border-left: 3px solid var(--vscode-textLink-foreground, #3794ff);
  background: var(--vscode-editorWidget-background, rgba(128, 128, 128, 0.06));
}
.vbp-card-proof {
  border-left: 3px solid var(--vscode-descriptionForeground, #888888);
}
.vbp-card-aux {
  border-style: dashed;
  background: var(--vscode-textCodeBlock-background, rgba(128, 128, 128, 0.05));
}
.vbp-live-preview-panel .vbp-card.vir-verso-block-focused {
  outline: none;
  border-left-color: var(--vscode-focusBorder, #007fd4);
  background: var(--vscode-editor-inactiveSelectionBackground, rgba(55, 148, 255, 0.14));
}
.vbp-live-preview-panel .vbp-card[data-vbp-linked="true"] {
  border-color: var(--vscode-contrastActiveBorder, var(--vscode-focusBorder, #007fd4));
  box-shadow: 0 0 0 2px var(--vscode-focusBorder, #007fd4);
  transition: box-shadow 0.25s ease, border-color 0.25s ease;
}
.vbp-card-header {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  gap: 6px;
  font-size: 0.9em;
}
.vbp-card-kind {
  font-weight: 600;
  color: var(--vscode-editor-foreground, inherit);
}
.vbp-label-chip {
  font-family: var(--vscode-editor-font-family, ui-monospace, monospace);
  font-size: 0.85em;
  padding: 0 5px;
  border-radius: 3px;
  background: var(--vscode-badge-background, rgba(128, 128, 128, 0.18));
  color: var(--vscode-badge-foreground, inherit);
}
.vbp-card-note {
  margin: 0;
  font-size: 0.85em;
  font-style: italic;
  color: var(--vscode-descriptionForeground, #888888);
}
.vbp-card-placeholder {
  padding: 6px 10px;
  border: 1px dashed var(--vscode-panel-border, rgba(128, 128, 128, 0.4));
  border-radius: 4px;
  font-size: 0.85em;
  color: var(--vscode-descriptionForeground, #888888);
}
.vbp-card-summary {
  cursor: pointer;
  font-weight: 600;
  user-select: none;
}
.vbp-preview-cite {
  font-size: 0.9em;
  color: inherit;
}
.vbp-preview-inert-link {
  text-decoration: underline dotted;
  opacity: 0.85;
}
.vbp-preview-hidden {
  display: none;
}
.vbp-decl-pill {
  display: inline-flex;
  align-items: center;
  gap: 3px;
  font-family: var(--vscode-editor-font-family, ui-monospace, monospace);
  font-size: 0.82em;
  line-height: 1.3;
  padding: 1px 6px;
  border-radius: 3px;
  border: 1px solid var(--vscode-panel-border, rgba(128, 128, 128, 0.35));
  background: var(--vscode-textCodeBlock-background, rgba(128, 128, 128, 0.1));
  color: var(--vscode-editor-foreground, inherit);
}
.vbp-decl-pill-link {
  cursor: pointer;
}
.vbp-decl-pill-link:hover {
  background: var(--vscode-button-secondaryHoverBackground, rgba(128, 128, 128, 0.25));
  border-color: var(--vscode-focusBorder, #007fd4);
}
.vbp-decl-status-proved {
  color: var(--vscode-testing-iconPassed, #73c991);
}
.vbp-decl-status-warning {
  color: var(--vscode-editorWarning-foreground, #cca700);
}
.vbp-decl-status-missing {
  color: var(--vscode-errorForeground, #f48771);
}
.vbp-decl-status-awaiting,
.vbp-decl-status-axiom {
  color: var(--vscode-descriptionForeground, inherit);
}
.vbp-cursor-card-body .vir-verso-document {
  padding: 0;
  border: 0;
  background: transparent;
}
.vbp-cursor-card-body h1:empty {
  display: none;
}
.vbp-cursor-card-empty {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 8px;
}
.vbp-open-stmt-btn {
  border: 1px solid var(--vscode-panel-border, rgba(128, 128, 128, 0.35));
  background: var(--vscode-button-secondaryBackground, rgba(128, 128, 128, 0.2));
  color: var(--vscode-button-secondaryForeground, var(--vscode-editor-foreground, inherit));
  border-radius: 3px;
  padding: 2px 8px;
  font-size: 0.85em;
  cursor: pointer;
}
.vbp-open-stmt-btn:hover {
  background: var(--vscode-button-secondaryHoverBackground, rgba(128, 128, 128, 0.32));
}
"#

private def readString (props : @& Props) (key : Js.String) (fallback : String := "") :
    RuntimeM String := do
  match ← Js.cast? (target := Js.String) (← Js.Object.get props key) with
  | some s => JsValue.toString s
  | none => pure fallback

private def readBool (props : @& Props) (key : Js.String) (fallback : Bool := false) :
    RuntimeM Bool := do
  match ← Js.cast? (target := Js Bool) (← Js.Object.get props key) with
  | some b => JsValue.toBool b
  | none => pure fallback

private def isPresent (value : Js.Any) : RuntimeM Bool := do
  if Js.Nullable.isNull (JsHandleView.unsafeCast value : Js.Nullable Js.Any) then
    return false
  return !(← Js.UndefinedOr.isUndefined (JsHandleView.unsafeCast value : Js.UndefinedOr Js.Any))

private def renderToggle
    (className : String)
    (key label title : String)
    (checked : Bool)
    (onToggle : Js.Any) : ReactM Node := do
  let inputProps ← js%{
    "type" := (← js#"checkbox"),
    "checked" := (← JsValue.ofBool checked),
    "onChange" := onToggle
  }
  jsx%{
    <label key={← JsValue.ofString key} className={← JsValue.ofString className} title={← JsValue.ofString title}>
      <input @props={inputProps}/>
      {ProofWidgets.Html.text (" " ++ label)}
    </label>
  }

/-- Native React `FunctionComponent` rendering the live Cast Blueprint preview panel. -/
def createPreviewPanel
    (bridge : PreviewBridge)
    (debugPanel : FunctionComponent Props) : RuntimeM (FunctionComponent Props) := do
  let embeddedKey ← js#"embedded"
  let optionVerifiedKey ← js#"optionVerified"
  let hasManualDocKey ← js#"hasManualDoc"
  let statusKindKey ← js#"statusKind"
  let statusMessageKey ← js#"statusMessage"
  let onRetryKey ← js#"onRetry"
  let matchesSelectionKey ← js#"matchesSelection"
  let followCursorKey ← js#"followCursor"
  let debugKey ← js#"debug"
  let highlightChangesKey ← js#"highlightChanges"
  let onToggleFollowCursorKey ← js#"onToggleFollowCursor"
  let onToggleDebugKey ← js#"onToggleDebug"
  let onToggleHighlightChangesKey ← js#"onToggleHighlightChanges"
  let onDoubleClickKey ← js#"onDoubleClick"
  let sectionRefKey ← js#"sectionRef"
  let headerRefKey ← js#"headerRef"
  let dataKey ← js#"data"
  let previousKey ← js#"previous"
  let cursorCardKey ← js#"cursorCard"
  let onRevealLocationKey ← js#"onRevealLocation"
  let cursorLineKey ← js#"cursorLine"
  let cursorCharacterKey ← js#"cursorCharacter"
  let reportJsonKey ← js#"reportJson"

  FunctionComponent.ofLean fun props => do
    let embedded ← readBool props embeddedKey false
    let hasManualDoc ← readBool props hasManualDocKey
    let optionVerified ← readBool props optionVerifiedKey
    let onRevealLocation ← Js.Object.get props onRevealLocationKey
    if !hasManualDoc then
      let cursorCardVal ← Js.Object.get props cursorCardKey
      if !(← isPresent cursorCardVal) then
        return JsHandleView.unsafeCast (← Js.Nullable.null (α := Js.Any))
      let cardViewProps ← js%{
        "key" := (← js#"cursor-card"),
        "data" := cursorCardVal,
        "onRevealLocation" := onRevealLocation
      }
      let cardEl ← Node.functionComponent (JsHandleView.unsafeCast bridge.cursorCardView) cardViewProps (← Js.Array.empty)
      if embedded then
        let containerProps ← js%{
          "className" := (← js#"vbp-live-preview-panel vbp-cursor-card-panel vbp-live-preview-embedded")
        }
        return ← jsx%{
          <div @props={containerProps}>
            <style key="preview-css">{Node.text (← JsValue.ofString previewPanelCss)}</style>
            <div key="cursor-heading" className="vbp-cursor-card-heading">{ProofWidgets.Html.text "Blueprint Statement"}</div>
            {pure cardEl}
          </div>
        }
      let detailsProps ← js%{
        "open" := (← JsValue.ofBool true),
        "hidden" := (← JsValue.ofBool (!optionVerified)),
        "className" := (← js#"vbp-live-preview-panel vbp-cursor-card-panel")
      }
      return ← jsx%{
        <details @props={detailsProps}>
          <style key="preview-css">{Node.text (← JsValue.ofString previewPanelCss)}</style>
          <summary key="sum" className="vbp-live-preview-summary">{ProofWidgets.Html.text "Blueprint Statement"}</summary>
          {pure cardEl}
        </details>
      }

    let statusKind ← readString props statusKindKey "idle"
    let statusMessage ← readString props statusMessageKey ""
    let onRetry ← Js.Object.get props onRetryKey
    let matchesSelection ← readBool props matchesSelectionKey
    let followCursor ← readBool props followCursorKey true
    let debug ← readBool props debugKey false
    let highlightChanges ← readBool props highlightChangesKey false
    let onToggleFollowCursor ← Js.Object.get props onToggleFollowCursorKey
    let onToggleDebug ← Js.Object.get props onToggleDebugKey
    let onToggleHighlightChanges ← Js.Object.get props onToggleHighlightChangesKey

    let mut controls : Array Node := #[
      ← renderToggle "vbp-preview-toggle" "follow" "Follow cursor"
          "Outline and scroll to the block under the editor cursor"
          followCursor onToggleFollowCursor
    ]
    if debug then
      controls := controls.push (← renderToggle "vbp-preview-toggle" "changes" "Highlight changes"
        "Mark blocks that changed since the previous checked version"
        highlightChanges onToggleHighlightChanges)
    if !statusMessage.isEmpty then
      let statusCls :=
        if statusKind == "error" then "vbp-preview-status vbp-preview-status-error"
        else "vbp-preview-status"
      controls := controls.push (← jsx%{
        <span key="status" role="status" className={← JsValue.ofString statusCls}
          title={← JsValue.ofString statusMessage}>
          {ProofWidgets.Html.text statusMessage}
        </span>
      })
    if statusKind == "error" && (← isPresent onRetry) then
      let retryProps ← js%{
        "key" := (← js#"retry"),
        "type" := (← js#"button"),
        "className" := (← js#"vbp-preview-retry-btn"),
        "onClick" := onRetry
      }
      controls := controls.push (← jsx%{<button @props={retryProps}>{ProofWidgets.Html.text "Retry"}</button>})
    controls := controls.push (← renderToggle "vbp-preview-toggle vbp-preview-debug-toggle" "debug" "Debug"
      "Show VersoCast preview timing and block render identities"
      debug onToggleDebug)

    let headerProps ← js%{
      "key" := (← js#"header"),
      "ref" := (← Js.Object.get props headerRefKey),
      "className" := (← js#"vbp-preview-header"),
      "data-cast-preview-shell" := (← JsValue.ofBool true)
    }
    let headerEl ← jsx%{
      <header @props={headerProps}>
        <div key="controls" className="vbp-preview-controls">{Js.Array.ofArray controls}</div>
      </header>
    }

    let mut sectionChildren : Array Node := #[headerEl]
    if debug then
      let reportJson ← Js.Object.get props reportJsonKey
      if ← isPresent reportJson then
        let debugProps ← js%{ "reportJson" := reportJson }
        let debugEl ← Node.functionComponent debugPanel debugProps (← Js.Array.empty)
        sectionChildren := sectionChildren.push (← jsx%{
          <div key="debug-panel" data-cast-debug="true">{pure debugEl}</div>
        })

    let dataVal ← Js.Object.get props dataKey
    if ← isPresent dataVal then
      let prevVal ← Js.Object.get props previousKey
      let prevArg ← if debug && highlightChanges && (← isPresent prevVal) then pure prevVal else pure dataVal
      let cursorLineArg ← if followCursor then Js.Object.get props cursorLineKey else pure (Js.erase (← JsValue.ofFloat (-1)))
      let cursorCharArg ← if followCursor then Js.Object.get props cursorCharacterKey else pure (Js.erase (← JsValue.ofFloat (-1)))
      let viewProps ← js%{
        "key" := (← js#"doc"),
        "data" := dataVal,
        "previous" := prevArg,
        "onRevealLocation" := onRevealLocation,
        "matchesSelection" := (← JsValue.ofBool matchesSelection),
        "debug" := (← JsValue.ofBool debug),
        "cursorLine" := cursorLineArg,
        "cursorCharacter" := cursorCharArg
      }
      let docEl ← Node.functionComponent (JsHandleView.unsafeCast bridge.view) viewProps (← Js.Array.empty)
      sectionChildren := sectionChildren.push docEl

    let sectionProps ← js%{
      "key" := (← js#"preview-section"),
      "ref" := (← Js.Object.get props sectionRefKey),
      "title" := (← js#"Double-click a block to jump to its source"),
      "data-cast-preview" := (← JsValue.ofBool true),
      "data-cast-preview-current" := (← JsValue.ofBool matchesSelection),
      "onDoubleClick" := (← Js.Object.get props onDoubleClickKey)
    }
    if embedded then
      let containerProps ← js%{
        "className" := (← js#"vbp-live-preview-panel vbp-live-preview-embedded")
      }
      return ← jsx%{
        <div @props={containerProps}>
          <style key="preview-css">{Node.text (← JsValue.ofString previewPanelCss)}</style>
          <section @props={sectionProps}>{Js.Array.ofArray sectionChildren}</section>
        </div>
      }
    let detailsProps ← js%{
      "open" := (← JsValue.ofBool true),
      "hidden" := (← JsValue.ofBool (!optionVerified)),
      "className" := (← js#"vbp-live-preview-panel")
    }
    jsx%{
      <details @props={detailsProps}>
        <style key="preview-css">{Node.text (← JsValue.ofString previewPanelCss)}</style>
        <summary key="sum" className="vbp-live-preview-summary">{ProofWidgets.Html.text "Blueprint Preview"}</summary>
        <section @props={sectionProps}>{Js.Array.ofArray sectionChildren}</section>
      </details>
    }

end VersoBlueprint.Vir.Widget
