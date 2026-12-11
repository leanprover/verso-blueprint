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
open scoped Lean.Vir.Js
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupPlacement
open VersoBlueprint.Runtime.PopupState

private def readTemplateAttr (root : @& Element) (name fallback : String) : DomM String := do
  let v ← getAttrTrimmed root ("data-bp-template-preview-" ++ name)
  return if v.isEmpty then fallback else v

private def collectTemplates (root : @& Element) (templateSelector keyAttr : String) :
    DomM (Array (String × String)) := do
  if templateSelector.isEmpty then return #[]
  let nodes ← querySelAllArray root templateSelector
  let mut out := Array.mkEmpty nodes.size
  for node in nodes do
    let key ← getAttr node keyAttr
    let html ← JsValue.toString (← (← node.getInnerHTML).trim)
    if !key.isEmpty && !html.isEmpty then
      out := out.push (key, html)
  return out

private def lookupTemplate (templates : Array (String × String)) (key : String) : Option String :=
  (templates.find? fun (k, _) => k == key).map (·.2)

private structure TemplateCtx where
  bridge : HostBridge
  panel : Element
  triggerSelector : String
  keyAttr : String
  titleAttr : String
  allowHtmlCache : Bool
  templates : Array (String × String)
  activeTriggerRef : RuntimeRef (Option Element)
  reqTokenRef : RuntimeRef Nat
  hideTimerRef : RuntimeRef (Option Timeout)
  hideGenRef : RuntimeRef Nat
  surfaceRef : RuntimeRef (Option PreviewSurface)
  /-- The root's own behaviour, which a pinned panel returns to when it closes. -/
  defaultBehavior : PanelBehavior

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
    let _ ← surf.setBehavior ctx.defaultBehavior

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

private def TemplateCtx.showTrigger (ctx : TemplateCtx) (trigger : Element) : DomM Unit := do
  let some surface ← ctx.surfaceRef.get | return ()
  ctx.cancelHide
  let key ← getAttrTrimmed trigger ctx.keyAttr
  if key.isEmpty then
    ctx.hidePanel
    return ()
  let hasTitleAttr ← trigger.hasAttribute (← jsStr ctx.titleAttr)
  let fallbackTitle ←
    if !hasTitleAttr then pure key
    else getAttrTrimmed trigger ctx.titleAttr
  let token ← ctx.reqTokenRef.modifyGet fun t => (t + 1, t + 1)
  if !ctx.allowHtmlCache then
    match lookupTemplate ctx.templates key with
    | some html =>
      ctx.activeTriggerRef.set (some trigger)
      let _ ← surface.showContent fallbackTitle html (some trigger) (some trigger)
    | none => ctx.hidePanel
    return ()
  let lookupKey ← getAttrTrimmed trigger "data-bp-preview-key"
  ctx.bridge.resolvePreviewAsync lookupKey
    (fun res => do
      if (← ctx.reqTokenRef.get) != token then return ()
      let ok ← jsBoolField res "ok"
      let html ← if ok then jsStringField res "html" else jsStringField res "diagnosticHtml"
      if html.isEmpty then
        ctx.hidePanel
        return ()
      let resTitle ← do
        let entry ← Js.Object.get res (← js#"manifestEntry")
        if ← jsIsPresent entry then
          pure (Informal.BrowserString.trim (← jsStringField entry "title"))
        else
          pure ""
      let heading := if resTitle.isEmpty then fallbackTitle else resTitle
      ctx.activeTriggerRef.set (some trigger)
      let _ ← surface.showContent heading html (some trigger) (some trigger))
    (do if (← ctx.reqTokenRef.get) == token then ctx.hidePanel)

private def TemplateCtx.resolveTrigger (ctx : TemplateCtx) (ev : @& Event) :
    DomM (Option Element) := do
  let some target ← ev.targetOption | return none
  if ← matchesSel target ctx.triggerSelector then return some target
  closestEl target ctx.triggerSelector

private def TemplateCtx.handleTriggerLeave (ctx : TemplateCtx) (ev : Event) : DomM Unit := do
  let some surface ← ctx.surfaceRef.get | return ()
  let some trigger ← ctx.resolveTrigger ev | return ()
  let cur ← surface.behaviorRef.get
  if !cur.isHover then return ()
  let related? ← eventRelatedTarget? ev
  if ← shouldKeepOpen related? (some trigger) (some ctx.panel) then return ()
  ctx.scheduleHide

private def TemplateCtx.handlePanelLeave (ctx : TemplateCtx) (ev : Event) : DomM Unit := do
  let some surface ← ctx.surfaceRef.get | return ()
  let cur ← surface.behaviorRef.get
  if !cur.isHover then return ()
  let related? ← eventRelatedTarget? ev
  if ← shouldKeepOpen related? (← ctx.activeTriggerRef.get) (some ctx.panel) then return ()
  ctx.scheduleHide

/-- Bind a single `[data-bp-template-preview-root]` element. -/
def bindTemplatePreviewRoot
    (bridge : HostBridge) (tracker : PlacementTracker) (registry : DismissRegistry)
    (scope : DomScope) (root : Element) : DomM Bool := do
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
    defaultBehavior
  }

  let some surface ← createPreviewSurface bridge tracker registry panel
      (defaultBehavior := defaultBehavior)
      (onClose? := some ctx.hidePanel)
    | return false
  ctx.surfaceRef.set (some surface)

  scope.on root "mouseover" fun ev => do
    let some trigger ← ctx.resolveTrigger ev | return ()
    ctx.showTrigger trigger
  scope.on root "focusin" fun ev => do
    let some trigger ← ctx.resolveTrigger ev | return ()
    ctx.showTrigger trigger
  -- A click, a tap, Enter or Space pins the panel, so touch and keyboard readers can
  -- use what it holds; a trigger that is a link keeps navigating. Escape, or a press
  -- outside it and its popups, closes a pinned panel; Escape returns focus to its
  -- trigger.
  let pin (trigger : Element) : DomM Unit := do
    let _ ← surface.setBehavior (PanelBehavior.make "pinned" ctx.defaultBehavior.placement)
    ctx.showTrigger trigger
    if let some close ← querySel panel ".bp_preview_panel_close" then focusElement close
  scope.on root "click" fun ev => do
    let some trigger ← ctx.resolveTrigger ev | return ()
    if (← closestEl trigger "a[href]").isSome then return ()
    ev.preventDefault
    pin trigger
  scope.on root "keydown" fun ev => do
    let some kb ← KeyboardEvent.fromEvent ev | return ()
    let key ← JsValue.toString (← kb.getKey)
    if key != "Enter" && key != " " then return ()
    let some trigger ← ctx.resolveTrigger ev | return ()
    if (← closestEl trigger "a[href]").isSome then return ()
    ev.preventDefault
    pin trigger
  let doc ← Document.current
  scope.on doc "keydown" fun ev => do
    let some kb ← KeyboardEvent.fromEvent ev | return ()
    if (← JsValue.toString (← kb.getKey)) != "Escape" then return ()
    if ← isHidden panel then return ()
    -- Focus first: focusing the trigger shows it again, and hiding afterwards also
    -- drops any preview that focus started loading.
    if let some trigger ← ctx.activeTriggerRef.get then focusElement trigger
    ctx.hidePanel
  scope.on doc "pointerdown" (capture := true) fun ev => do
    if (← surface.behaviorRef.get).isHover then return ()
    if ← isHidden panel then return ()
    let some target ← ev.targetOption | return ()
    -- Popups opened from the panel stack on it; working in them keeps it.
    if (← closestEl target ".bp_preview_panel").isSome then return ()
    if (← ctx.resolveTrigger ev).isSome then return ()
    ctx.hidePanel
  scope.on root "mouseout" ctx.handleTriggerLeave
  scope.on root "focusout" ctx.handleTriggerLeave
  scope.on panel "mouseenter" fun _ => ctx.cancelHide
  scope.on panel "focusin" fun _ => ctx.cancelHide
  scope.on panel "mouseleave" ctx.handlePanelLeave
  scope.on panel "focusout" ctx.handlePanelLeave
  scope.addDisposer ctx.hidePanel

  setAttr root "data-bp-template-preview-vir-bound" "1"
  setAttr root "data-bp-template-preview-bound" "1"
  return true

/-- Bind all `[data-bp-template-preview-root]` descriptors under `root?` (or `document`). -/
def bindTemplatePreviewDescriptors
    (bridge : HostBridge) (tracker : PlacementTracker) (registry : DismissRegistry)
    (scope : DomScope) (root? : Option Element := none) : DomM Nat := do
  let roots ← match root? with
    | some r => do
      let mut arr : Array Element := #[]
      if ← matchesSel r "[data-bp-template-preview-root]" then
        arr := arr.push r
      pure (arr ++ (← querySelAllArray r "[data-bp-template-preview-root]"))
    | none => do
      let doc ← Document.current
      docQuerySelAllArray doc "[data-bp-template-preview-root]"
  let mut count : Nat := 0
  for r in roots do
    if ← bindTemplatePreviewRoot bridge tracker registry scope r then
      count := count + 1
  return count

end VersoBlueprint.Vir.PageUi
