/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoCast.Manual
public import VersoCast.Manual.Codec
public import VersoCast.Highlighting
public import VersoCast.Renderer
public import Vir.React
public import Vir.ProofWidgets.Jsx

/-! Cast renderers shared by the Infoview and document consumers. -/

public section
namespace VersoBlueprint.Vir.Manual

open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

private def mathModeOfJson? (j : Lean.Json) : Option Lean.Doc.MathMode :=
  match j.getStr? with
  | .ok "inline" => some .inline
  | .ok "display" => some .display
  | _ => none

/-- Extend `VersoCast.Manual.createRenderers` with Blueprint inline
extensions (`bpMath`, `bpExternalImage`, and `Informal.Inline.informal`),
a shared `VersoCast.Highlighting.Highlighter`, and the project's KaTeX math leaf. -/
def createBlueprintManualRenderers
    (styles : VersoCast.Renderer.Styles)
    (highlighter : VersoCast.Highlighting.Highlighter)
    (mathComponent? : Option (FunctionComponent Props)) :
    ReactM (VersoCast.Renderer.Renderers Verso.Genre.Manual) := do
  let base ← VersoCast.Manual.createRenderers styles (highlighter := some highlighter)
  return { base with
    mathComponent?
    renderInline? := fun key ext children => do
      if ext.name == `Informal.Math.Inline.bpMath then
        let .ok modeJson := ext.data.getObjVal? "mode" | return none
        let some mode := mathModeOfJson? modeJson | return none
        let .ok source := ext.data.getObjValAs? String "source" | return none
        return some (← VersoCast.Renderer.renderMath styles key mode source #[] mathComponent?)
      else if ext.name == `Informal.Docstring.Inline.bpExternalImage then
        let .ok url := ext.data.getObjValAs? String "url" | return none
        let .ok alt := ext.data.getObjValAs? String "alt" | return none
        return some (← jsx%{<img key={← JsValue.ofString key}
          src={← JsValue.ofString url} alt={← JsValue.ofString alt}/>})
      else if ext.name == `Informal.Inline.informal then
        let label? : Option String :=
          match ext.data.getObjValAs? Lean.Name "label" with
          | .ok n => some (n.toString (escape := false))
          | .error _ => (ext.data.getObjValAs? String "label").toOption
        let some label := label? | return none
        let renderedChildren ← children ()
        let body ← if renderedChildren.isEmpty then
          pure #[← jsx%{<code key="lbl">{ProofWidgets.Html.text label}</code>}]
        else
          pure renderedChildren
        let props ← js%{
          "key" := (← JsValue.ofString key),
          "className" := (← js#"bp_inline_preview_ref"),
          "data-bp-preview-id" := (← JsValue.ofString label),
          "data-bp-preview-label" := (← JsValue.ofString label)
        }
        return some (← jsx%{<span @props={props}>{Js.Array.ofArray body}</span>})
      else
        base.renderInline? key ext children
  }

def optionalMathComponent (mathFn : @& Js.Any) : RuntimeM (Option (FunctionComponent Props)) := do
  if ← Js.UndefinedOr.isUndefined (Js.UndefinedOr.ofJs mathFn) then
    return none
  if (Js.Nullable.ofJs mathFn).isNull then
    return none
  return some (JsHandleView.unsafeCast mathFn)

end VersoBlueprint.Vir.Manual
