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
    (labelStyle : Props)
    (key label title : String)
    (checked : Bool)
    (onToggle : Js.Any) : ReactM Node := do
  let inputProps ← js%{
    "type" := (← js#"checkbox"),
    "checked" := (← JsValue.ofBool checked),
    "onChange" := onToggle
  }
  jsx%{
    <label key={← JsValue.ofString key} style={labelStyle} title={← JsValue.ofString title}>
      <input @props={inputProps}/>
      {ProofWidgets.Html.text (" " ++ label)}
    </label>
  }

/-- Native React `FunctionComponent` rendering the live Cast Blueprint preview panel. -/
def createPreviewPanel
    (bridge : PreviewBridge)
    (debugPanel : FunctionComponent Props) : RuntimeM (FunctionComponent Props) := do
  let optionVerifiedKey ← js#"optionVerified"
  let hasManualDocKey ← js#"hasManualDoc"
  let statusMessageKey ← js#"statusMessage"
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
  let cursorLineKey ← js#"cursorLine"
  let cursorCharacterKey ← js#"cursorCharacter"
  let reportJsonKey ← js#"reportJson"

  let labelStyle ← js%{ "whiteSpace" := (← js#"nowrap"), "cursor" := (← js#"pointer") }

  let headerStyle ← js%{
    "display" := (← js#"grid"),
    "gap" := (← js#".25em"),
    "position" := (← js#"sticky"),
    "top" := (← js#"0"),
    "zIndex" := (← JsValue.ofFloat 1),
    "background" := (← js#"var(--vscode-editor-background, transparent)"),
    "padding" := (← js#".35em 0")
  }
  let controlsStyle ← js%{
    "display" := (← js#"flex"),
    "flexWrap" := (← js#"wrap"),
    "alignItems" := (← js#"center"),
    "gap" := (← js#".25em 1em"),
    "fontSize" := (← js#"0.85em"),
    "color" := (← js#"var(--vscode-descriptionForeground, inherit)")
  }
  let statusStyle ← js%{
    "margin" := (← js#"0"),
    "minWidth" := (← js#"0"),
    "height" := (← js#"1.4em"),
    "lineHeight" := (← js#"1.4em"),
    "fontSize" := (← js#"0.85em"),
    "color" := (← js#"var(--vscode-descriptionForeground, inherit)"),
    "whiteSpace" := (← js#"nowrap"),
    "overflow" := (← js#"hidden"),
    "textOverflow" := (← js#"ellipsis")
  }

  FunctionComponent.ofLean fun props => do
    let hasManualDoc ← readBool props hasManualDocKey
    if !hasManualDoc then
      return JsHandleView.unsafeCast (← Js.Nullable.null (α := Js.Any))

    let optionVerified ← readBool props optionVerifiedKey
    let statusMessage ← readString props statusMessageKey ""
    let matchesSelection ← readBool props matchesSelectionKey
    let followCursor ← readBool props followCursorKey true
    let debug ← readBool props debugKey false
    let highlightChanges ← readBool props highlightChangesKey false
    let onToggleFollowCursor ← Js.Object.get props onToggleFollowCursorKey
    let onToggleDebug ← Js.Object.get props onToggleDebugKey
    let onToggleHighlightChanges ← Js.Object.get props onToggleHighlightChangesKey

    let mut controls : Array Node := #[
      ← renderToggle labelStyle "follow" "Follow cursor"
          "Outline and scroll to the block under the editor cursor"
          followCursor onToggleFollowCursor,
      ← renderToggle labelStyle "debug" "Debug"
          "Show VersoCast preview timing and block render identities"
          debug onToggleDebug
    ]
    if debug then
      controls := controls.push (← renderToggle labelStyle "changes" "Highlight changes"
        "Mark blocks that changed since the previous checked version"
        highlightChanges onToggleHighlightChanges)

    let mut headerChildren : Array Node := #[
      ← jsx%{<div key="controls" style={controlsStyle}>{Js.Array.ofArray controls}</div>},
      ← jsx%{<p key="status" role="status" title={← JsValue.ofString statusMessage} style={statusStyle}>
        {ProofWidgets.Html.text statusMessage}
      </p>}
    ]
    if debug then
      let reportJson ← Js.Object.get props reportJsonKey
      if ← isPresent reportJson then
        let debugProps ← js%{ "reportJson" := reportJson }
        let debugEl ← Node.functionComponent debugPanel debugProps (← Js.Array.empty)
        headerChildren := headerChildren.push (← jsx%{
          <div key="debug-panel" data-cast-debug="true">{pure debugEl}</div>
        })

    let headerProps ← js%{
      "key" := (← js#"header"),
      "ref" := (← Js.Object.get props headerRefKey),
      "data-cast-preview-shell" := (← JsValue.ofBool true),
      "style" := headerStyle
    }
    let headerEl ← jsx%{<header @props={headerProps}>{Js.Array.ofArray headerChildren}</header>}

    let dataVal ← Js.Object.get props dataKey
    let mut sectionChildren : Array Node := #[headerEl]
    if ← isPresent dataVal then
      let prevVal ← Js.Object.get props previousKey
      let prevArg ← if debug && highlightChanges && (← isPresent prevVal) then pure prevVal else pure dataVal
      let cursorLineArg ← if followCursor then Js.Object.get props cursorLineKey else pure (Js.erase (← JsValue.ofFloat (-1)))
      let cursorCharArg ← if followCursor then Js.Object.get props cursorCharacterKey else pure (Js.erase (← JsValue.ofFloat (-1)))
      let viewProps ← js%{
        "key" := (← js#"doc"),
        "data" := dataVal,
        "previous" := prevArg,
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
      "data-cast-preview" := (← JsValue.ofBool true),
      "data-cast-preview-current" := (← JsValue.ofBool matchesSelection),
      "onDoubleClick" := (← Js.Object.get props onDoubleClickKey)
    }
    let detailsProps ← js%{
      "open" := (← JsValue.ofBool true),
      "hidden" := (← JsValue.ofBool (!optionVerified)),
      "className" := (← js#"vbp-live-preview-panel")
    }
    jsx%{
      <details @props={detailsProps}>
        <summary key="sum" className="vbp-live-preview-summary">{ProofWidgets.Html.text "Blueprint Preview"}</summary>
        <section @props={sectionProps}>{Js.Array.ofArray sectionChildren}</section>
      </details>
    }

end VersoBlueprint.Vir.Widget
