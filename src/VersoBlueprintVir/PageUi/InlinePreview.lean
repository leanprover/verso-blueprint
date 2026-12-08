/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.PageUi.Surface

public section

/-!
Inline preview popups (main + child panels) implemented directly in Lean `DomM`
with event delegation on `document`, `RuntimeRef InlinePopupState`, and
RAII-friendly disposal.

Replaces `src/VersoBlueprint/Commands/inline-preview.mjs`.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupPlacement
open VersoBlueprint.Runtime.PopupState

def inlineTriggerSelector : String :=
  ".bp_inline_preview_ref[data-bp-preview-id]"

private def hostPolicies : Array (String × String) := #[
  (".bp_relation_panel", "relation"),
  (".bp_graph_preview", "graph"),
  (".bp_group_hover_preview", "graph-group")
]

private def getOrCreateInlinePanel (id roleClass : String) : DomM (Js Element) := do
  let doc ← Document.current
  match Js.Nullable.toOption (← Document.getElementById doc (← jsStr id)) with
  | some existing => return existing
  | none =>
    createPreviewPanel id roleClass "" "Close inline preview" "hover" "anchored" none true

private def readInlinePreviewHost (trigger panel : @& Js Element) :
    DomM (Option (Js Element × String)) := do
  if ← elContains panel trigger then
    return none
  for (selector, kind) in hostPolicies do
    if let some host ← closestEl trigger selector then
      return some (host, kind)
  return none

private def clearPanelSizeLock (panel : @& Js Element) : DomM Unit := do
  if let some st ← ElementCSSInlineStyle.fromElement panel then
    let style ← ElementCSSInlineStyle.getStyle st
    removeStyleProp style "width"
    removeStyleProp style "min-height"

private def lockPanelSizeToCurrentRect (panel : @& Js Element) : DomM Unit := do
  let rect ← readElementRect panel
  if !rect.isPositiveSize then return ()
  if let some st ← ElementCSSInlineStyle.fromElement panel then
    let style ← ElementCSSInlineStyle.getStyle st
    setStyleProp style "width" (formatPx rect.width)
    setStyleProp style "min-height" (formatPx rect.height)

private def readResolvedPreviewHtml (res : Js.Any) : DomM String := do
  if !(← jsIsPresent res) then return ""
  if ← jsBoolField res "ok" then
    let html ← jsStringField res "html"
    if !html.isEmpty then return html
  jsStringField res "diagnosticHtml"

private def cancelTimerRef (ref : RuntimeRef (Option (Js Timeout))) : DomM Unit := do
  if let some tok ← ref.get then
    ref.set none
    Timer.clearTimeout tok

private def resolveInlineTrigger (ev : @& Js Event) : DomM (Option (Js Element)) := do
  match ← Event.targetOption ev with
  | none => return none
  | some target =>
    if ← matchesSel target inlineTriggerSelector then return some target
    closestEl target inlineTriggerSelector

private def isPanelHoverOrFocus (panel : @& Js Element) : DomM Bool := do
  if ← matchesSel panel ":hover" then return true
  matchesSel panel ":focus-within"

private structure InlineCtx where
  bridge : HostBridge
  stateRef : RuntimeRef InlinePopupState
  activeTriggerRef : RuntimeRef (Option (Js Element))
  activeHostRef : RuntimeRef (Option (Js Element))
  childActiveTriggerRef : RuntimeRef (Option (Js Element))
  mainHideTimerRef : RuntimeRef (Option (Js Timeout))
  childHideTimerRef : RuntimeRef (Option (Js Timeout))
  updateTimerRef : RuntimeRef (Option (Js Timeout))
  mainSurfaceRef : RuntimeRef (Option PreviewSurface)
  childSurfaceRef : RuntimeRef (Option PreviewSurface)

private def InlineCtx.hideChild (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.childHideTimerRef
  ctx.stateRef.modify InlinePopupState.hideChild
  ctx.childActiveTriggerRef.set none
  if let some childSurf ← ctx.childSurfaceRef.get then
    childSurf.hideContent

private def InlineCtx.applyHostKind (ctx : InlineCtx) (panel : Js Element)
    (host? : Option (Js Element × String)) : DomM Unit := do
  match host? with
  | some (el, kind) =>
    ctx.activeHostRef.set (some el)
    if !kind.isEmpty then setAttr panel "data-bp-inline-host" kind
    else removeAttr panel "data-bp-inline-host"
  | none =>
    ctx.activeHostRef.set none
    removeAttr panel "data-bp-inline-host"

private def InlineCtx.hideMain (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.mainHideTimerRef
  cancelTimerRef ctx.updateTimerRef
  ctx.hideChild
  ctx.stateRef.modify InlinePopupState.hideMain
  ctx.activeTriggerRef.set none
  if let some mainSurf ← ctx.mainSurfaceRef.get then
    clearPanelSizeLock mainSurf.panel
    mainSurf.hideContent
    let _ ← mainSurf.setBehavior {}
    ctx.applyHostKind mainSurf.panel none

private def InlineCtx.cancelMainHide (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.mainHideTimerRef
  ctx.stateRef.modify InlinePopupState.cancelMainHide

private def InlineCtx.cancelChildHide (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.childHideTimerRef
  ctx.stateRef.modify InlinePopupState.cancelChildHide

private def InlineCtx.scheduleMainHide (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.mainHideTimerRef
  let gen? ← ctx.stateRef.modifyGet fun s =>
    let (next, g?) := s.scheduleMainHide
    (g?, next)
  match gen? with
  | none => ctx.hideMain
  | some gen =>
    let tok ← Timer.setTimeout (do
      let shouldFire ← ctx.stateRef.modifyGet fun s =>
        let (next, ok) := s.fireMainHide gen
        (ok, next)
      if shouldFire then ctx.hideMain) (180 : Float)
    ctx.mainHideTimerRef.set (some tok)

private def InlineCtx.scheduleChildHide (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.childHideTimerRef
  let gen ← ctx.stateRef.modifyGet fun s =>
    let (next, g) := s.scheduleChildHide
    (g, next)
  let tok ← Timer.setTimeout (do
    let shouldFire ← ctx.stateRef.modifyGet fun s =>
      let (next, ok) := s.fireChildHide gen
      (ok, next)
    if shouldFire then ctx.hideChild) (180 : Float)
  ctx.childHideTimerRef.set (some tok)

private def InlineCtx.triggerInsidePanels (ctx : InlineCtx) (trigger : @& Js Element) : DomM Bool := do
  if let some mainSurf ← ctx.mainSurfaceRef.get then
    if ← elContains mainSurf.panel trigger then return true
  if let some childSurf ← ctx.childSurfaceRef.get then
    if ← elContains childSurf.panel trigger then return true
  return false

private def InlineCtx.showChildFromTrigger (ctx : InlineCtx) (trigger : Js Element) : DomM Unit := do
  let some childSurface ← ctx.childSurfaceRef.get | return ()
  let key ← getAttrTrimmed trigger "data-bp-preview-id"
  if key.isEmpty then
    ctx.hideChild
    return ()
  let lookupKey ← getAttrTrimmed trigger "data-bp-preview-key"
  if lookupKey.isEmpty then
    ctx.hideChild
    return ()
  let token ← ctx.stateRef.modifyGet fun s =>
    let (next, t) := s.beginChildShow
    (t, next)
  let emptyOpts ← Js.Object.empty
  let prom ← Js.Function.call2 ctx.bridge.resolvePreview (← jsStr lookupKey) (toAny emptyOpts)
  let onFulfilled ← Js.Function.ofLeanVoid fun res => DomM.toRuntime do
    let html ← readResolvedPreviewHtml res
    let committed ← ctx.stateRef.modifyGet fun s =>
      let (next, ok) := s.commitChildShow token
      (ok, next)
    if !committed then return ()
    if html.isEmpty then
      ctx.hideChild
      return ()
    cancelTimerRef ctx.mainHideTimerRef
    cancelTimerRef ctx.childHideTimerRef
    let rawTitle ← getAttrTrimmed trigger "data-bp-preview-title"
    let heading := if rawTitle.isEmpty then key else rawTitle
    ctx.childActiveTriggerRef.set (some trigger)
    let _ ← childSurface.showContent heading html (some trigger) (some trigger) (some {})
  let onRejected ← Js.Function.ofLeanVoid fun _ => DomM.toRuntime do
    if (← ctx.stateRef.get).isChildRequestCurrent token then
      ctx.hideChild
  let _ ← Js.Promise.thenVoidWithRejection prom onFulfilled onRejected

private def InlineCtx.showMainFromTrigger (ctx : InlineCtx) (trigger : Js Element) : DomM Unit := do
  if ← ctx.triggerInsidePanels trigger then
    ctx.showChildFromTrigger trigger
    return ()
  let some mainSurface ← ctx.mainSurfaceRef.get | return ()
  let key ← getAttrTrimmed trigger "data-bp-preview-id"
  if key.isEmpty then
    ctx.hideMain
    return ()
  let lookupKey ← getAttrTrimmed trigger "data-bp-preview-key"
  if lookupKey.isEmpty then
    ctx.hideMain
    return ()
  ctx.cancelMainHide
  let token ← ctx.stateRef.modifyGet fun s =>
    let (next, t) := s.beginMainShow
    (t, next)
  let emptyOpts ← Js.Object.empty
  let prom ← Js.Function.call2 ctx.bridge.resolvePreview (← jsStr lookupKey) (toAny emptyOpts)
  let onFulfilled ← Js.Function.ofLeanVoid fun res => DomM.toRuntime do
    let html ← readResolvedPreviewHtml res
    if !(← ctx.stateRef.get).isMainRequestCurrent token then return ()
    if html.isEmpty then
      ctx.hideMain
      return ()
    let inPanel ← elContains mainSurface.panel trigger
    let host? ←
      if inPanel then
        let prevKind := (← ctx.stateRef.get).hostKind
        pure ((← ctx.activeHostRef.get).map fun h => (h, prevKind))
      else
        readInlinePreviewHost trigger mainSurface.panel
    let hostKind := (host?.map (·.2)).getD ""
    let nextBehavior : PanelBehavior := {}
    let committed ← ctx.stateRef.modifyGet fun s =>
      let (next, ok) := s.commitMainShow token key hostKind nextBehavior inPanel
      (ok, next)
    if !committed then return ()
    cancelTimerRef ctx.mainHideTimerRef
    let _ ← mainSurface.setBehavior nextBehavior
    ctx.applyHostKind mainSurface.panel host?
    let rawTitle ← getAttrTrimmed trigger "data-bp-preview-title"
    let heading := if rawTitle.isEmpty then key else rawTitle
    if inPanel then
      lockPanelSizeToCurrentRect mainSurface.panel
      ctx.activeTriggerRef.set none
      mainSurface.replaceBody heading html (some trigger) (updateSource := true)
      cancelTimerRef ctx.updateTimerRef
      let tok ← Timer.setTimeout (ctx.stateRef.modify InlinePopupState.finishPanelUpdate) (180 : Float)
      ctx.updateTimerRef.set (some tok)
    else
      ctx.hideChild
      clearPanelSizeLock mainSurface.panel
      ctx.activeTriggerRef.set (some trigger)
      let _ ← mainSurface.showContent heading html (some trigger) (some trigger) (some nextBehavior)
  let onRejected ← Js.Function.ofLeanVoid fun _ => DomM.toRuntime do
    if (← ctx.stateRef.get).isMainRequestCurrent token then
      ctx.hideMain
  let _ ← Js.Promise.thenVoidWithRejection prom onFulfilled onRejected

private def InlineCtx.handleTriggerEnter (ctx : InlineCtx) (ev : Js Event) : DomM Unit := do
  let some trigger ← resolveInlineTrigger ev | return ()
  if ← ctx.triggerInsidePanels trigger then
    ctx.cancelChildHide
    ctx.showChildFromTrigger trigger
  else
    ctx.cancelMainHide
    ctx.showMainFromTrigger trigger

private def InlineCtx.handleTriggerLeave (ctx : InlineCtx) (ev : Js Event) : DomM Unit := do
  let (some mainSurface, some childSurface) := (← ctx.mainSurfaceRef.get, ← ctx.childSurfaceRef.get)
    | return ()
  let some trigger ← resolveInlineTrigger ev | return ()
  let related? ← eventRelatedTarget? ev
  if ← ctx.triggerInsidePanels trigger then
    if ← isPanelHoverOrFocus childSurface.panel then return ()
    if ← shouldKeepOpen related? (some trigger) (some childSurface.panel) then return ()
    ctx.scheduleChildHide
  else
    let state ← ctx.stateRef.get
    if !state.behavior.isHover then return ()
    let connected ← isElementConnected trigger
    let triggerKey ← getAttrTrimmed trigger "data-bp-preview-id"
    let childContainsRel ← match related? with
      | some rel => elContains childSurface.panel rel
      | none => pure false
    let childActive := childContainsRel || (← isPanelHoverOrFocus childSurface.panel)
    let panelActive ← isPanelHoverOrFocus mainSurface.panel
    if state.shouldIgnoreMainTriggerLeave triggerKey connected childActive panelActive then
      return ()
    if ← shouldKeepOpen related? (some trigger) (some mainSurface.panel) then return ()
    ctx.scheduleMainHide

private def InlineCtx.handleMainPanelLeave (ctx : InlineCtx) (ev : Js Event) : DomM Unit := do
  let (some mainSurface, some childSurface) := (← ctx.mainSurfaceRef.get, ← ctx.childSurfaceRef.get)
    | return ()
  let state ← ctx.stateRef.get
  if !state.behavior.isHover then return ()
  let related? ← eventRelatedTarget? ev
  let childContainsRel ← match related? with
    | some rel => elContains childSurface.panel rel
    | none => pure false
  let childActive := childContainsRel || (← isPanelHoverOrFocus childSurface.panel)
  let ptrWithin ← pointerWithinPanel mainSurface.panel ev
  let panelActive ← isPanelHoverOrFocus mainSurface.panel
  let ignored ← ctx.stateRef.modifyGet fun s =>
    let (next, ig) := s.handleMainPanelLeave childActive ptrWithin panelActive
    (ig, next)
  if ignored then return ()
  if ← shouldKeepOpen related? (← ctx.activeTriggerRef.get) (some mainSurface.panel) then return ()
  ctx.scheduleMainHide

private def InlineCtx.handleChildPanelLeave (ctx : InlineCtx) (ev : Js Event) : DomM Unit := do
  let some childSurface ← ctx.childSurfaceRef.get | return ()
  if ← pointerWithinPanel childSurface.panel ev then return ()
  let related? ← eventRelatedTarget? ev
  if ← shouldKeepOpen related? (← ctx.childActiveTriggerRef.get) (some childSurface.panel) then return ()
  ctx.scheduleChildHide

structure InlinePreviewController where
  mainSurface : PreviewSurface
  childSurface : PreviewSurface
  hideMain : DomM Unit
  hideChild : DomM Unit
  showFromTrigger : Js Element → DomM Unit
  dispose : DomM Unit

def mountInlinePreview
    (bridge : HostBridge) (tracker : PlacementTracker) (registry : DismissRegistry) :
    DomM (Option InlinePreviewController) := do
  let doc ← Document.current
  let some bodyHtml := Js.Nullable.toOption (← Document.getBody doc)
    | return none
  let body := HTMLElement.toElement bodyHtml
  setAttr body "data-bp-inline-preview-bound" "1"

  let ctx : InlineCtx := {
    bridge
    stateRef := ← RuntimeRef.new ({} : InlinePopupState)
    activeTriggerRef := ← RuntimeRef.new none
    activeHostRef := ← RuntimeRef.new none
    childActiveTriggerRef := ← RuntimeRef.new none
    mainHideTimerRef := ← RuntimeRef.new none
    childHideTimerRef := ← RuntimeRef.new none
    updateTimerRef := ← RuntimeRef.new none
    mainSurfaceRef := ← RuntimeRef.new none
    childSurfaceRef := ← RuntimeRef.new none
  }

  let mainPanelEl ← getOrCreateInlinePanel "bp-inline-preview-panel" "bp_inline_preview_panel"
  let childPanelEl ← getOrCreateInlinePanel
    "bp-inline-preview-child-panel"
    "bp_inline_preview_panel bp_inline_preview_panel_child"

  let some mainSurface ← createPreviewSurface bridge tracker registry mainPanelEl
      (footerHtmlAttr := "data-bp-preview-footer-html")
      (defaultBehavior := {})
      (onClose? := some ctx.hideMain)
    | return none
  let some childSurface ← createPreviewSurface bridge tracker registry childPanelEl
      (footerHtmlAttr := "data-bp-preview-footer-html")
      (defaultBehavior := {})
      (onClose? := some ctx.hideChild)
    | return none
  ctx.mainSurfaceRef.set (some mainSurface)
  ctx.childSurfaceRef.set (some childSurface)

  let onDocMouseOver ← EventListener.ofLean ctx.handleTriggerEnter
  let onDocFocusIn ← EventListener.ofLean ctx.handleTriggerEnter
  let onDocMouseOut ← EventListener.ofLean ctx.handleTriggerLeave
  let onDocFocusOut ← EventListener.ofLean ctx.handleTriggerLeave
  let onDocKeyDown ← EventListener.ofLean fun ev => do
    if let some kb ← KeyboardEvent.fromEvent ev then
      let key ← JsValue.toString (← KeyboardEvent.getKey kb)
      if key == "Escape" then ctx.hideMain

  Document.addEventListener doc (← jsStr "mouseover") onDocMouseOver
  Document.addEventListener doc (← jsStr "focusin") onDocFocusIn
  Document.addEventListener doc (← jsStr "mouseout") onDocMouseOut
  Document.addEventListener doc (← jsStr "focusout") onDocFocusOut
  Document.addEventListener doc (← jsStr "keydown") onDocKeyDown

  let onMainPanelEnter ← EventListener.ofLean fun _ => ctx.cancelMainHide
  let onMainPanelLeave ← EventListener.ofLean ctx.handleMainPanelLeave
  let onChildPanelEnter ← EventListener.ofLean fun _ => do
    ctx.cancelMainHide
    ctx.cancelChildHide
  let onChildPanelLeave ← EventListener.ofLean ctx.handleChildPanelLeave

  Element.addEventListener mainSurface.panel (← jsStr "mouseenter") onMainPanelEnter
  Element.addEventListener mainSurface.panel (← jsStr "focusin") onMainPanelEnter
  Element.addEventListener mainSurface.panel (← jsStr "mouseleave") onMainPanelLeave
  Element.addEventListener mainSurface.panel (← jsStr "focusout") onMainPanelLeave
  Element.addEventListener childSurface.panel (← jsStr "mouseenter") onChildPanelEnter
  Element.addEventListener childSurface.panel (← jsStr "focusin") onChildPanelEnter
  Element.addEventListener childSurface.panel (← jsStr "mouseleave") onChildPanelLeave
  Element.addEventListener childSurface.panel (← jsStr "focusout") onChildPanelLeave

  let dispose : DomM Unit := do
    try
      ctx.hideMain
    finally
      Document.removeEventListener doc (← jsStr "mouseover") onDocMouseOver
      Document.removeEventListener doc (← jsStr "focusin") onDocFocusIn
      Document.removeEventListener doc (← jsStr "mouseout") onDocMouseOut
      Document.removeEventListener doc (← jsStr "focusout") onDocFocusOut
      Document.removeEventListener doc (← jsStr "keydown") onDocKeyDown
      Element.removeEventListener mainSurface.panel (← jsStr "mouseenter") onMainPanelEnter
      Element.removeEventListener mainSurface.panel (← jsStr "focusin") onMainPanelEnter
      Element.removeEventListener mainSurface.panel (← jsStr "mouseleave") onMainPanelLeave
      Element.removeEventListener mainSurface.panel (← jsStr "focusout") onMainPanelLeave
      Element.removeEventListener childSurface.panel (← jsStr "mouseenter") onChildPanelEnter
      Element.removeEventListener childSurface.panel (← jsStr "focusin") onChildPanelEnter
      Element.removeEventListener childSurface.panel (← jsStr "mouseleave") onChildPanelLeave
      Element.removeEventListener childSurface.panel (← jsStr "focusout") onChildPanelLeave

  return some {
    mainSurface
    childSurface
    hideMain := ctx.hideMain
    hideChild := ctx.hideChild
    showFromTrigger := ctx.showMainFromTrigger
    dispose
  }

end VersoBlueprint.Vir.PageUi
