/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.PageUi.Surface

public section

/-!
Declarative `[data-bp-template-preview-root]` binding in Lean `DomM`.

Replaces `src/VersoBlueprint/Commands/preview-runtime-template.mjs`.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupPlacement
open VersoBlueprint.Runtime.PopupState

private def readTemplateAttr (root : @& Js Element) (name fallback : String) : DomM String := do
  let v ← getAttrTrimmed root ("data-bp-template-preview-" ++ name)
  return if v.isEmpty then fallback else v

private def collectTemplates (root : @& Js Element) (templateSelector keyAttr : String) :
    DomM (Array (String × String)) := do
  if templateSelector.isEmpty then return #[]
  let nodes ← querySelAllArray root templateSelector
  let mut out := Array.mkEmpty nodes.size
  for node in nodes do
    let key ← getAttr node keyAttr
    let html := Informal.BrowserString.trim (← JsValue.toString (← Element.getInnerHTML node))
    if !key.isEmpty && !html.isEmpty then
      out := out.push (key, html)
  return out

private def lookupTemplate (templates : Array (String × String)) (key : String) : Option String :=
  (templates.find? fun (k, _) => k == key).map (·.2)

private structure TemplateCtx where
  bridge : HostBridge
  panel : Js Element
  triggerSelector : String
  keyAttr : String
  titleAttr : String
  allowHtmlCache : Bool
  templates : Array (String × String)
  activeTriggerRef : RuntimeRef (Option (Js Element))
  reqTokenRef : RuntimeRef Nat
  hideTimerRef : RuntimeRef (Option (Js Timeout))
  hideGenRef : RuntimeRef Nat
  surfaceRef : RuntimeRef (Option PreviewSurface)

private def TemplateCtx.cancelHide (ctx : TemplateCtx) : DomM Unit := do
  ctx.hideGenRef.modify (· + 1)
  if let some tok ← ctx.hideTimerRef.get then
    ctx.hideTimerRef.set none
    Timer.clearTimeout tok

private def TemplateCtx.hidePanel (ctx : TemplateCtx) : DomM Unit := do
  ctx.cancelHide
  ctx.reqTokenRef.modify (· + 1)
  ctx.activeTriggerRef.set none
  if let some surf ← ctx.surfaceRef.get then
    surf.hideContent

private def TemplateCtx.scheduleHide (ctx : TemplateCtx) : DomM Unit := do
  ctx.cancelHide
  let some surface ← ctx.surfaceRef.get | return ()
  let cur ← surface.behaviorRef.get
  if !cur.isHover then
    ctx.hidePanel
    return ()
  let gen ← ctx.hideGenRef.modifyGet fun g => (g + 1, g + 1)
  let tok ← Timer.setTimeout (do
    if (← ctx.hideGenRef.get) == gen then
      ctx.hidePanel) (180 : Float)
  ctx.hideTimerRef.set (some tok)

private def TemplateCtx.showTrigger (ctx : TemplateCtx) (trigger : Js Element) : DomM Unit := do
  let some surface ← ctx.surfaceRef.get | return ()
  ctx.cancelHide
  let key ← getAttrTrimmed trigger ctx.keyAttr
  if key.isEmpty then
    ctx.hidePanel
    return ()
  let rawTitle ← getAttrTrimmed trigger ctx.titleAttr
  let fallbackTitle := if rawTitle.isEmpty then key else rawTitle
  let token ← ctx.reqTokenRef.modifyGet fun t => (t + 1, t + 1)
  if !ctx.allowHtmlCache then
    match lookupTemplate ctx.templates key with
    | some html =>
      ctx.activeTriggerRef.set (some trigger)
      let _ ← surface.showContent fallbackTitle html (some trigger) (some trigger)
    | none => ctx.hidePanel
    return ()
  let lookupKey ← getAttrTrimmed trigger "data-bp-preview-key"
  let emptyOpts ← Js.Object.empty
  let prom ← Js.Function.call2 ctx.bridge.resolvePreview (← jsStr lookupKey) (toAny emptyOpts)
  let onFulfilled ← Js.Function.ofLeanVoid fun res => DomM.toRuntime do
    if (← ctx.reqTokenRef.get) != token then return ()
    let ok ← jsBoolField res "ok"
    let html ← if ok then jsStringField res "html" else jsStringField res "diagnosticHtml"
    if html.isEmpty then
      ctx.hidePanel
      return ()
    let resTitle ← do
      let entry ← Js.Object.get res (← jsStr "manifestEntry")
      if ← jsIsPresent entry then
        pure (Informal.BrowserString.trim (← jsStringField entry "title"))
      else
        pure ""
    let heading := if resTitle.isEmpty then fallbackTitle else resTitle
    ctx.activeTriggerRef.set (some trigger)
    let _ ← surface.showContent heading html (some trigger) (some trigger)
  let onRejected ← Js.Function.ofLeanVoid fun _ => DomM.toRuntime do
    if (← ctx.reqTokenRef.get) == token then ctx.hidePanel
  let _ ← Js.Promise.thenVoidWithRejection prom onFulfilled onRejected

private def TemplateCtx.resolveTrigger (ctx : TemplateCtx) (ev : @& Js Event) :
    DomM (Option (Js Element)) := do
  let some target ← Event.targetOption ev | return none
  if ← matchesSel target ctx.triggerSelector then return some target
  closestEl target ctx.triggerSelector

private def TemplateCtx.handleTriggerLeave (ctx : TemplateCtx) (ev : Js Event) : DomM Unit := do
  let some surface ← ctx.surfaceRef.get | return ()
  let some trigger ← ctx.resolveTrigger ev | return ()
  let cur ← surface.behaviorRef.get
  if !cur.isHover then return ()
  let related? ← eventRelatedTarget? ev
  if ← shouldKeepOpen related? (some trigger) (some ctx.panel) then return ()
  ctx.scheduleHide

private def TemplateCtx.handlePanelLeave (ctx : TemplateCtx) (ev : Js Event) : DomM Unit := do
  let some surface ← ctx.surfaceRef.get | return ()
  let cur ← surface.behaviorRef.get
  if !cur.isHover then return ()
  let related? ← eventRelatedTarget? ev
  if ← shouldKeepOpen related? (← ctx.activeTriggerRef.get) (some ctx.panel) then return ()
  ctx.scheduleHide

/-- Bind a single `[data-bp-template-preview-root]` element. -/
def bindTemplatePreviewRoot
    (bridge : HostBridge) (tracker : PlacementTracker) (registry : DismissRegistry)
    (root : Js Element) : DomM Bool := do
  if (← getAttr root "data-bp-template-preview-vir-bound") == "1" then
    return false
  let templateSelector ← readTemplateAttr root "template-selector" ""
  let triggerSelector ← readTemplateAttr root "trigger-selector" ""
  if triggerSelector.isEmpty then return false
  let keyAttr ← readTemplateAttr root "key-attr" "data-bp-preview-label"
  let titleAttr ← readTemplateAttr root "title-attr" keyAttr
  let mode ← readTemplateAttr root "mode" "hover"
  let placement ← readTemplateAttr root "placement" "anchored"
  let panelClass ← readTemplateAttr root "panel-class" ""
  let eyebrow ← readTemplateAttr root "eyebrow" ""
  let closeLabel ← readTemplateAttr root "close-label" "Close preview"
  let allowHtmlCache := (← getAttr root "data-bp-template-preview-allow-html-cache") == "true"

  let templates ← collectTemplates root templateSelector keyAttr
  let triggers ← querySelAllArray root triggerSelector
  if (!allowHtmlCache && templates.isEmpty) || triggers.isEmpty then
    return false

  let defaultBehavior := PanelBehavior.make mode placement
  let panel ← createPreviewPanel "" panelClass eyebrow closeLabel defaultBehavior.mode defaultBehavior.placement none true
  let ctx : TemplateCtx := {
    bridge, panel, triggerSelector, keyAttr, titleAttr, allowHtmlCache, templates
    activeTriggerRef := ← RuntimeRef.new none
    reqTokenRef := ← RuntimeRef.new 0
    hideTimerRef := ← RuntimeRef.new none
    hideGenRef := ← RuntimeRef.new 0
    surfaceRef := ← RuntimeRef.new none
  }

  let some surface ← createPreviewSurface bridge tracker registry panel
      (footerHtmlAttr := "data-bp-preview-footer-html")
      (defaultBehavior := defaultBehavior)
      (onClose? := some ctx.hidePanel)
    | return false
  ctx.surfaceRef.set (some surface)

  let onEnter ← EventListener.ofLean fun ev => do
    let some trigger ← ctx.resolveTrigger ev | return ()
    ctx.showTrigger trigger
  let onLeave ← EventListener.ofLean ctx.handleTriggerLeave
  let onPanelEnter ← EventListener.ofLean fun _ => ctx.cancelHide
  let onPanelLeave ← EventListener.ofLean ctx.handlePanelLeave

  Element.addEventListener root (← jsStr "mouseover") onEnter
  Element.addEventListener root (← jsStr "focusin") onEnter
  Element.addEventListener root (← jsStr "mouseout") onLeave
  Element.addEventListener root (← jsStr "focusout") onLeave
  Element.addEventListener panel (← jsStr "mouseenter") onPanelEnter
  Element.addEventListener panel (← jsStr "focusin") onPanelEnter
  Element.addEventListener panel (← jsStr "mouseleave") onPanelLeave
  Element.addEventListener panel (← jsStr "focusout") onPanelLeave

  setAttr root "data-bp-template-preview-vir-bound" "1"
  setAttr root "data-bp-template-preview-bound" "1"
  return true

/-- Bind all `[data-bp-template-preview-root]` descriptors under `root?` (or `document`). -/
def bindTemplatePreviewDescriptors
    (bridge : HostBridge) (tracker : PlacementTracker) (registry : DismissRegistry)
    (root? : Option (Js Element) := none) : DomM Nat := do
  let roots ← match root? with
    | some r => do
      let mut arr : Array (Js Element) := #[]
      if ← matchesSel r "[data-bp-template-preview-root]" then
        arr := arr.push r
      pure (arr ++ (← querySelAllArray r "[data-bp-template-preview-root]"))
    | none => do
      let doc ← Document.current
      docQuerySelAllArray doc "[data-bp-template-preview-root]"
  let mut count : Nat := 0
  for r in roots do
    if ← bindTemplatePreviewRoot bridge tracker registry r then
      count := count + 1
  return count

end VersoBlueprint.Vir.PageUi
