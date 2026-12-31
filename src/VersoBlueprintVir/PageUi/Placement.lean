/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.PageUi.Dom
public import Vir.UI

public section

/-!
Anchored-panel geometry, popover binding, and keep-open checks in `DomM`.
VIR observes the elements that determine each active placement.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open scoped Lean.Vir.Js
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupPlacement

private def clearPanelSizeCaps (style : @& CSSStyleDeclaration) : DomM Unit := do
  removeStyleProp style "min-width"
  removeStyleProp style "min-height"
  removeStyleProp style "max-width"
  removeStyleProp style "max-height"
  removeStyleProp style "overflow-y"

private def boxFrame (win : @& Window) (panel : @& Element) (vertical : Bool) :
    DomM Float := do
  let computed ← win.getComputedStyle panel
  let boxSizing ← getStyleProp computed "box-sizing"
  if boxSizing == "border-box" then
    return (0 : Float)
  let p1 ← parseCssPx <$> getStyleProp computed (if vertical then "padding-top" else "padding-left")
  let p2 ← parseCssPx <$> getStyleProp computed (if vertical then "padding-bottom" else "padding-right")
  let b1 ← parseCssPx <$> getStyleProp computed (if vertical then "border-top-width" else "border-left-width")
  let b2 ← parseCssPx <$> getStyleProp computed (if vertical then "border-bottom-width" else "border-right-width")
  return p1 + p2 + b1 + b2

private def capPanelSize (win : @& Window) (panel : @& Element)
    (style : @& CSSStyleDeclaration) (vertical : Bool) (limit : Float) : DomM Rect := do
  let frame ← boxFrame win panel vertical
  let inner := capInnerLimit limit frame
  if vertical then
    setStyleProp style "min-height" "0"
    setStyleProp style "max-height" (formatPx inner)
    setStyleProp style "overflow-y" "auto"
  else
    setStyleProp style "min-width" "0"
    setStyleProp style "max-width" (formatPx inner)
  readElementRect panel

private def placementOrigin (win : @& Window) (panel : @& Element) :
    DomM (Float × Float) := do
  let zero : Float := (0 : Float)
  let computed ← win.getComputedStyle panel
  if (← getStyleProp computed "position") == "fixed" then
    return (zero, zero)
  let some htmlPanel ← panel.as? HTMLElement
    | return (zero, zero)
  match Js.Nullable.toOption (← htmlPanel.getOffsetParent) with
  | none => return (zero, zero)
  | some parent =>
    let rect ← readElementRect parent
    let clientLeft ← parent.getClientLeft
    let clientTop ← parent.getClientTop
    let scrollLeft ← parent.getScrollLeft
    let scrollTop ← parent.getScrollTop
    return (rect.left + clientLeft - scrollLeft, rect.top + clientTop - scrollTop)

/-- Place a preview and remember its side for the next resize. -/
private def positionPreview (panel anchor : @& Element)
    (opts : PlacementOptions) (boundary? : Option Element)
    (side : RuntimeRef String) : DomM Unit := do
  let anchorRect ← readElementRect anchor
  let some inlineStyleTarget ← panel.as? ElementCSSInlineStyle
    | return ()
  let style ← inlineStyleTarget.getStyle
  let win ← Window.current
  let vw ← win.getInnerWidth
  let vh ← win.getInnerHeight
  let boundaryRect? ← match boundary? with
    | some b => some <$> readElementRect b
    | none => pure none
  let bounds := computeBounds vw vh boundaryRect? opts.margin

  clearPanelSizeCaps style
  let mut size ← readElementRect panel
  if let some wCap := widthCapIfNeeded size.width bounds then
    size ← capPanelSize win panel style false wCap
  if !size.isPositiveSize then return ()

  let (useAfter, mainCap?) :=
    chooseSideAndMainCap anchorRect bounds size.width size.height opts (← side.get)
  if let some cap := mainCap? then
    size ← capPanelSize win panel style opts.vertical cap
  if let some hCap := crossHeightCapIfNeeded size.height bounds opts.vertical then
    size ← capPanelSize win panel style true hCap

  let (originLeft, originTop) ← placementOrigin win panel
  let placed := finalizePlacement anchorRect bounds size.width size.height opts useAfter originLeft originTop
  setStyleProp style "left" (formatPx placed.cssLeft)
  setStyleProp style "top" (formatPx placed.cssTop)
  setAttr panel "data-bp-placed" "1"
  side.set placed.side

/-- Clear inline placement styles and size caps from a panel (RAII-safe via `MonadFinally`). -/
def clearPlacement (panel : @& Element) : DomM Unit := do
  let some inlineStyleTarget ← panel.as? ElementCSSInlineStyle
    | return ()
  let style ← inlineStyleTarget.getStyle
  try
    removeStyleProp style "left"
    removeStyleProp style "top"
    removeAttr panel "data-bp-placed"
  finally
    clearPanelSizeCaps style

/-- One replaceable observation per open panel. Replacing the anchor or
closing the panel stops the observation even when the page stays mounted. -/
structure PanelGeometry where
  private page : AbortSignal
  private current : RuntimeRef (Option AbortController)

def DomScope.panelGeometry (scope : DomScope) : DomM PanelGeometry := do
  return { page := scope.signal, current := ← RuntimeRef.new none }

private def PanelGeometry.cancel (geometry : PanelGeometry) : DomM Unit := do
  if let some previous ← geometry.current.modifyGet fun cur => (cur, none) then previous.abort

def PanelGeometry.clear (geometry : PanelGeometry) (panel : Element) : DomM Unit := do
  try geometry.cancel
  finally clearPlacement panel

-- VIR follows the trigger, panel and window. A graph can resize its
-- boundary independently, without changing any of those three.
private def observeBoundary (boundary : Element) (update : DomM Unit) (signal : AbortSignal) :
    DomM Unit := do
  if ← signal.aborted then return ()
  let observer ← DomM.observeResize boundary fun _ _ => update
  try
    signal.toEventTarget.addEventListener "abort" fun _ => observer.disconnect
  catch e =>
    observer.disconnect
    throw e

def PanelGeometry.place (geometry : PanelGeometry) (panel : Element) (anchor? : Option Element)
    (opts : PlacementOptions) (boundary? : Option Element) : DomM Unit := do
  -- A retained controller must not clear the placement of a later mount.
  if ← geometry.page.aborted then return ()
  let some anchor := anchor? | return ← geometry.clear panel
  geometry.cancel
  let controller ← AbortController.create
  let signal ← AbortSignal.any (← js#[geometry.page, ← controller.getSignal])
  let side ← RuntimeRef.new ""
  let update : DomM Unit := do
    if (← anchor.isConnected) && (← panel.isConnected) then
      positionPreview panel anchor opts boundary? side
  geometry.current.set (some controller)
  try
    update
    UI.observeGeometry anchor panel update signal
    if let some boundary := boundary? then observeBoundary boundary update signal
  catch e =>
    geometry.clear panel
    throw e

def previewPlacement : PlacementOptions := { offset := 10 }

/-- Read the placement fields a JS caller passes: `side` (`"beside"` places right or left,
anything else below or above), `margin`, `offset` and a `boundary` element, each falling
back to `defaults`. -/
def readPlacementOptions (opts : Js.Any) (defaults : PlacementOptions := previewPlacement) :
    DomM (PlacementOptions × Option Element) := do
  if !(← jsIsPresent opts) then return (defaults, none)
  let side ← jsStringField opts "side"
  let options := { defaults with
    vertical := if side.isEmpty then defaults.vertical else side != "beside"
    margin := (← jsFloatField? opts "margin").getD defaults.margin
    offset := (← jsFloatField? opts "offset").getD defaults.offset }
  return (options, ← jsElementField? opts "boundary")

def pointerWithinPanel (panel : @& Element) (ev : @& Event) : DomM Bool := do
  let some (x, y) ← eventClientXY? ev
    | return false
  let rect ← readElementRect panel
  return rect.containsPoint x y

/-- Hiding a panel can fire mouseover on the element uncovered under a
stationary pointer. Its previous target is detached or in the hidden panel.
Keep keyboard focus and real pointer entry independent of this transfer. -/
def isDismissalTransfer (ev : @& Event) : DomM Bool := do
  let some mouse ← ev.as? MouseEvent | return false
  let some previous ← (← mouse.getRelatedTarget).as? Element | return false
  if !(← previous.isConnected) then return true
  return (← closestEl previous ".bp_preview_panel[hidden]").isSome

def shouldKeepOpen (nextTarget? : Option Element)
    (trigger? panel? : Option Element) : DomM Bool := do
  let some target := nextTarget?
    | return false
  if let some trigger := trigger? then
    if ← elContains trigger target then return true
  if let some panel := panel? then
    if ← elContains panel target then return true
  let doc ← Document.current
  if let some inlinePanel := Js.Nullable.toOption (← doc.getElementById (← js#"bp-inline-preview-panel")) then
    if ← elContains inlinePanel target then return true
  return false

/-- One registration per open panel. Updating its content leaves any nested
Cast layer on top. Closing the panel removes its registration synchronously,
and aborting the mount releases even a panel that was never closed. -/
structure PanelDismissal where
  private layer : RuntimeRef (Option UI.DismissLayer)
  private signal : AbortSignal
  private panel : Element
  /-- Read the current trigger at event time. Docked graph previews have no
  outside-press policy and stay open while the reader explores the graph. -/
  private trigger : DomM (Option Element)

def DomScope.panelDismissal (scope : DomScope) (panel : Element)
    (trigger : DomM (Option Element) := pure none) : DomM PanelDismissal := do
  return { layer := ← RuntimeRef.new none, signal := scope.signal, panel, trigger }

def PanelDismissal.remove (d : PanelDismissal) : DomM Unit := do
  if let some layer ← d.layer.modifyGet fun cur => (cur, none) then layer.remove

private def PanelDismissal.outsidePress (d : PanelDismissal) (ev : Event) : DomM Bool := do
  -- Tab and focus restoration are handled by the panel's focus policy.
  unless (← ev.as? PointerEvent).isSome do return false
  let some trigger ← d.trigger | return false
  let some target ← eventTarget? ev | return true
  return !(← elContains trigger target) && !(← elContains d.panel target)

private def PanelDismissal.escape (d : PanelDismissal) (ev : Event) : DomM Unit := do
  if ← isHidden d.panel then return ()
  let trigger? ← d.trigger
  let inside ← matchesSel d.panel ":focus-within"
  -- Leave an unrelated editor's Escape available to its own handler.
  if !inside then
    if let some target ← eventTarget? ev then
      let editor := "input, textarea, [contenteditable]:not([contenteditable=false]), [role=textbox]"
      if (← closestEl target editor).isSome then
        if let some trigger := trigger? then
          unless ← elContains trigger target do return ()
        else return ()
  ev.preventDefault
  if inside then
    if let some trigger := trigger? then
      -- A template trigger can wrap the link that supplied keyboard focus.
      let control ← querySel trigger "[tabindex], a[href]"
      focusElement (control.getD trigger)

def PanelDismissal.openPanel (d : PanelDismissal) (close : DomM Unit) : DomM Unit := do
  if (← d.layer.get).isSome then return ()
  let dismiss (reason : UI.DismissReason) : DomM Unit := do
    -- VIR unregisters the layer before invoking this callback. Focus restoration
    -- can synchronously re-enter the trigger while the current panel is live.
    try
      if let .escape ev := reason then d.escape ev
    finally
      -- Retire this handle before the owner can throw or open a fresh layer.
      d.layer.set none
      close
  let layer ← UI.addDismissLayer (← Document.current) d.signal dismiss
    (onOutside := d.outsidePress)
  d.layer.set (some layer)

/-- Bind a graph toolbar popover. CSS positions it below the controls. -/
def bindAnchoredPopover (scope : DomScope) (opts : Js.Any) : DomM Js.Any := do
  let some trigger ← jsElementField? opts "trigger"
    | return ← jsNull
  let some panel ← jsElementField? opts "panel"
    | return ← jsNull
  let closeButton? ← jsElementField? opts "close"
  let dismissal ← scope.panelDismissal panel (pure (some trigger))
  let close : DomM Unit := do
    dismissal.remove
    setHidden panel true
    setAttr trigger "aria-expanded" "false"
  let toggle : DomM Unit := do
    unless ← isHidden panel do return ← close
    dismissal.openPanel close
    setHidden panel false
    setAttr trigger "aria-expanded" "true"
  let bindButton (button : Element) (action : DomM Unit) : DomM Unit :=
    scope.on button "click" fun ev => do
      ev.preventDefault
      ev.stopPropagation
      action

  close
  scope.addDisposer close
  bindButton trigger toggle
  if let some button := closeButton? then bindButton button close
  return toAny (← js%{ "close" := ← DomM.domAction close })

/-- Bind delegated/direct trigger hover/focus/click/keyboard lifetimes and panel keep-open timers
in `DomScope` (used by `graph.mjs` node & group hover previews). -/
def bindPreviewTriggers (scope : DomScope) (opts : Js.Any)
    (defaultPanel? : Option Element := none)
    (defaultGetBehavior? : Option (Js.Function0 Js.Any) := none) : DomM Js.Object := do
  let panel? := (← jsElementField? opts "panel") <|> defaultPanel?
  let eventRoot? ← jsElementField? opts "eventRoot"
  let triggerSelector ← jsStringFieldD opts "triggerSelector" ""
  let filterCb? : Option (Js.Function3 Element Js.Any Js.Any Js.Any) ← jsFnField? opts "filterTrigger"
  let showCb? : Option (Js.Function3 Element Js.Any Js.Any Unit) ← jsFnField? opts "show"
  let hideCb? : Option (Js.Function0 Unit) ← jsFnField? opts "hide"
  let getActiveCb? : Option (Js.Function0 Js.Any) ← jsFnField? opts "getActiveTrigger"
  let getBehaviorCb? := (← jsFnField? opts "getBehavior") <|> defaultGetBehavior?
  let activateOnClick ← jsBoolFieldD opts "activateOnClick" false
  let activateOnKeydown ← jsBoolFieldD opts "activateOnKeydown" false
  let enterRequiresHover ← jsBoolFieldD opts "enterRequiresHover" false
  let bindPanel ← jsBoolFieldD opts "bindPanel" true
  let hideDelay := (← jsFloatField? opts "hideDelay").getD (180 : Float)

  let timer ← scope.hideTimer
  let controls ← Js.Object.empty

  let readBehavior : DomM (Bool × Bool) := do
    match getBehaviorCb? with
    | some fn =>
      let b ← fn.call
      if ← jsIsPresent b then
        pure (← jsBoolField b "isHover", ← jsBoolField b "isPinned")
      else
        pure (true, false)
    | none => pure (true, false)
  let hideNow : DomM Unit := do
    timer.cancel
    if let some fn := hideCb? then fn.callVoid
  let scheduleHide : DomM Unit := do
    let (isHover, _) ← readBehavior
    if isHover then timer.schedule hideNow hideDelay else hideNow

  let passesFilter (trigger : Element) (ev : Js.Any) : DomM Bool := do
    match filterCb? with
    | some fn => jsTruthy (← fn.call trigger ev (toAny controls))
    | none => return true
  let resolveTrig (ev : @& Event) : DomM (Option Element) := do
    let some target ← eventTarget? ev | return none
    if triggerSelector.isEmpty then return some target
    if ← matchesSel target triggerSelector then return some target
    closestEl target triggerSelector
  let showTrigger (trigger : Element) (ev : Js.Any) (force : Bool) : DomM Unit := do
    if !(← passesFilter trigger ev) then return ()
    let (isHover, _) ← readBehavior
    if !force && enterRequiresHover && !isHover then return ()
    timer.cancel
    if let some fn := showCb? then fn.callVoid trigger ev (toAny controls)
  let leaveTrigger (trigger : Element) (ev : Event) : DomM Unit := do
    if !(← passesFilter trigger (toAny ev)) then return ()
    let (isHover, _) ← readBehavior
    if !isHover then return ()
    if ← shouldKeepOpen (← eventRelatedTarget? ev) (some trigger) panel? then return ()
    scheduleHide
  let activateTrigger (trigger : Element) (ev : Event) : DomM Unit := do
    if !(← passesFilter trigger (toAny ev)) then return ()
    let (_, isPinned) ← readBehavior
    if !isPinned then return ()
    showTrigger trigger (toAny ev) true
    ev.preventDefault

  jsSet controls "cancelHide" (← DomM.domAction timer.cancel)
  jsSet controls "scheduleHide" (← DomM.domAction scheduleHide)
  jsSet controls "hide" (← DomM.domAction hideNow)
  jsSet controls "showTrigger" (← domFn3Void fun t ev force => do
    if let some el ← Js.cast? (target := Element) t then
      showTrigger el ev (← jsTruthy force))
  jsSet controls "refresh" (← DomM.domAction (pure ()))
  if let some fn := getBehaviorCb? then jsSet controls "behavior" fn

  if bindPanel then
    if let some panel := panel? then
      scope.on panel "mouseenter" fun _ => timer.cancel
      scope.on panel "focusin" fun _ => timer.cancel
      let onLeave (ev : Event) : DomM Unit := do
        let (isHover, _) ← readBehavior
        if !isHover then return ()
        let active? ← match getActiveCb? with
          | some fn => Js.cast? (target := Element) (← fn.call)
          | none => pure none
        if ← shouldKeepOpen (← eventRelatedTarget? ev) active? (some panel) then return ()
        scheduleHide
      scope.on panel "mouseleave" onLeave
      scope.on panel "focusout" onLeave

  if let some root := eventRoot? then
    scope.on root "mouseover" fun ev => do
      let some t ← resolveTrig ev | return ()
      unless ← isDismissalTransfer ev do showTrigger t (toAny ev) false
    scope.on root "focusin" fun ev => do
      if let some t ← resolveTrig ev then showTrigger t (toAny ev) false
    scope.on root "mouseout" fun ev => do
      if let some t ← resolveTrig ev then leaveTrigger t ev
    scope.on root "focusout" fun ev => do
      if let some t ← resolveTrig ev then leaveTrigger t ev
    if activateOnClick then
      scope.on root "click" fun ev => do
        if let some t ← resolveTrig ev then activateTrigger t ev
    if activateOnKeydown then
      scope.onKeydown root fun ev => do
        let key ← JsValue.toString (← ev.getKey)
        if key == "Enter" || key == " " then
          if let some t ← resolveTrig ev then activateTrigger t ev

  return controls

end VersoBlueprint.Vir.PageUi
