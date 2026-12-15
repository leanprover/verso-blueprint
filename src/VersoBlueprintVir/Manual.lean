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
public import VersoBlueprintRuntime.PreviewBody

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

/-- A reference resolved by the generator: the trigger attributes native HTML emits,
around a link when the target has a destination. React spells `class` as `className`. -/
private def renderResolvedReference (key : String) (data : Lean.Json) (content : Array Node) :
    ReactM (Option Node) := do
  let .ok label := data.getObjValAs? String "label" | return none
  let .ok trigger := data.getObjValAs? (Array (String × String)) "trigger" | return none
  let body ← match (data.getObjValAs? String "href").toOption with
    | some href => pure #[← jsx%{<a key="link" href={← JsValue.ofString href}
        title={← JsValue.ofString label}>{Js.Array.ofArray content}</a>}]
    | none => pure content
  let props ← js%{ "key" := (← JsValue.ofString key) }
  for (name, value) in trigger do
    let name := if name == "class" then "className" else name
    Js.Object.set props (← JsValue.ofString name) (← JsValue.ofString value)
  return some (← jsx%{<span @props={props}>{Js.Array.ofArray body}</span>})

/-- Extend `VersoCast.Manual.createRenderers` with Blueprint inline
extensions (`bpMath`, `bpExternalImage`, `Informal.Inline.informal`, and generator-resolved
references), a shared `VersoCast.Highlighting.Highlighter`, and the project's KaTeX math leaf. -/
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
      else if ext.name == VersoBlueprint.PreviewBody.resolvedReferenceExtension then
        renderResolvedReference key ext.data (← children ())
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

/-- Cached page-level `VersoCast` rendering context so `Styles`, `Highlighter`,
and `Manual` renderers keep one stable React component identity across popup updates.
Declaration popups and typed prose bodies share it. -/
structure CastRenderState where
  styles : VersoCast.Renderer.Styles
  highlighter : VersoCast.Highlighting.Highlighter
  renderers : VersoCast.Renderer.Renderers Verso.Genre.Manual
  mathFn : Js.Any

/-- The `:where()` stylesheet, hoisted once per popup tree. -/
def CastRenderState.stylesheet (cast : CastRenderState) : ReactM Node := do
  let styles := cast.styles
  let props ← Js.Object.empty
  Js.Object.set props styles.strings.keys.href styles.sheetId
  Js.Object.set props styles.strings.keys.precedence styles.sheetId
  Node.createElement (← ElementType.tag styles.strings.values.styleTag) props
    (← Js.Array.ofArray #[← Node.text styles.sheet])

/-- Reuse the page's render state unless the math component changed. -/
def CastRenderState.getOrCreate
    (stateRef : RuntimeRef (Option CastRenderState))
    (mathFn : @& Js.Any) : ReactM CastRenderState := do
  if let some existing ← stateRef.get then
    if ← Js.strictEqual existing.mathFn mathFn then
      return existing
  let styles ← VersoCast.Renderer.Styles.create
  let highlighter ← VersoCast.Highlighting.Highlighter.create {}
  let mathComponent? ← optionalMathComponent mathFn
  let renderers ← createBlueprintManualRenderers styles highlighter mathComponent?
  let state : CastRenderState := { styles, highlighter, renderers, mathFn }
  stateRef.set (some state)
  return state

/-- Render Manual blocks, such as a typed prose body, with the hoisted stylesheet. -/
def CastRenderState.renderBlocks (cast : CastRenderState)
    (blocks : Array (Verso.Doc.Block Verso.Genre.Manual)) : ReactM Node := do
  let sheet ← cast.stylesheet
  let body ← VersoCast.Renderer.renderBlocks cast.styles blocks { chrome := .bare } cast.renderers
  jsx%{
    <div>
      {pure sheet}
      {pure body}
    </div>
  }

/-- Wrap a decoded data chunk in a self-owning `JSL` handle so JS can cache it in a
bounded LRU map without globals or re-decoding. -/
def toChunkHandle {α : Type} (chunk : α) : RuntimeM Js.Any :=
  Js.erase <$> LeanRef.toJSL chunk

/-- Unwrap a cached `JSL` chunk handle in O(1). The caller names the chunk's type. -/
def fromChunkHandle {α : Type} (handle : @& Js.Any) : RuntimeM α :=
  LeanRef.fromJSL (JsHandleView.unsafeCast handle)

end VersoBlueprint.Vir.Manual
