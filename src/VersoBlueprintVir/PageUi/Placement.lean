/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.PageUi.Dom

public section

/-!
Anchored-panel placement tracking (single shared `ResizeObserver` + window
`resize`/`scroll`), popover binding, and keep-open/pointer-within checks in `DomM`.

Replaces `src/VersoBlueprint/Commands/preview-runtime-lifecycle.mjs`.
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
  let some htmlPanel ← HTMLElement.fromElement panel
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

/-- Read an anchor rectangle from either a DOM `Element` or a plain `{ left, top, right, bottom }` object. -/
def readAnchorRect (anchor : Js.Any) : DomM (Option Rect) := do
  if !(← jsIsPresent anchor) then
    return none
  match ← Element.fromAny anchor with
  | some el => return some (← readElementRect el)
  | none =>
    match ← jsFloatField? anchor "left", ← jsFloatField? anchor "top",
          ← jsFloatField? anchor "right", ← jsFloatField? anchor "bottom" with
    | some left, some top, some right, some bottom =>
      return some { left, top, right, bottom }
    | _, _, _, _ => return none

/-- Compute and apply anchored panel placement directly in Lean `DomM`.
Returns `some PlacementResult` on success, or `none` if the anchor or panel size is empty. -/
def computeAndApplyPlacementRect
    (panel : @& Element) (anchor : Js.Any)
    (opts : PlacementOptions) (boundary? : Option Element)
    (previousSide : String) : DomM (Option PlacementResult) := do
  let some anchorRect ← readAnchorRect anchor
    | return none
  let some inlineStyleTarget ← ElementCSSInlineStyle.fromElement panel
    | return none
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
  if !size.isPositiveSize then
    return none

  let (useAfter, mainCap?) :=
    chooseSideAndMainCap anchorRect bounds size.width size.height opts previousSide
  if let some cap := mainCap? then
    size ← capPanelSize win panel style opts.vertical cap
  if let some hCap := crossHeightCapIfNeeded size.height bounds opts.vertical then
    size ← capPanelSize win panel style true hCap

  let (originLeft, originTop) ← placementOrigin win panel
  let placed := finalizePlacement anchorRect bounds size.width size.height opts useAfter originLeft originTop
  setStyleProp style "left" (formatPx placed.cssLeft)
  setStyleProp style "top" (formatPx placed.cssTop)
  setAttr panel "data-bp-placed" "1"
  return some placed

/-- Clear inline placement styles and size caps from a panel (RAII-safe via `MonadFinally`). -/
def clearPlacement (panel : @& Element) : DomM Unit := do
  let some inlineStyleTarget ← ElementCSSInlineStyle.fromElement panel
    | return ()
  let style ← inlineStyleTarget.getStyle
  try
    removeStyleProp style "left"
    removeStyleProp style "top"
    removeAttr panel "data-bp-placed"
  finally
    clearPanelSizeCaps style

/-- One tracked anchored panel entry managed by `PlacementTracker`. -/
structure TrackedPanel where
  panel : Element
  anchor : Js.Any
  opts : PlacementOptions
  boundary? : Option Element
  side : String

/-- Mutable tracker for all currently placed anchored panels on a page, sharing one
`ResizeObserver` via `observe`/`unobserve` and `ResizeObserverEntry.getTarget`. -/
structure PlacementTracker where
  entriesRef : RuntimeRef (Array TrackedPanel)
  observerRef : RuntimeRef (Option ResizeObserver)
  windowBoundRef : RuntimeRef Bool
  windowScope : DomScope

def PlacementTracker.create : DomM PlacementTracker := do
  return {
    entriesRef := ← RuntimeRef.new #[]
    observerRef := ← RuntimeRef.new none
    windowBoundRef := ← RuntimeRef.new false
    windowScope := ← DomScope.create
  }

private def PlacementTracker.repositionOne (tracker : PlacementTracker) (panel : Element) :
    DomM Unit := do
  let entries ← tracker.entriesRef.get
  for h : i in [:entries.size] do
    let entry := entries[i]
    if ← Js.strictEqual entry.panel panel then
      if !(← entry.panel.isConnected) || (← isHidden entry.panel) then
        return ()
      if let some placed ← computeAndApplyPlacementRect entry.panel entry.anchor entry.opts entry.boundary? entry.side then
        tracker.entriesRef.modify fun cur => Id.run do
          let mut next := cur
          if h : i < next.size then
            next := next.set i { next[i] with side := placed.side }
          return next
      return ()

private def PlacementTracker.repositionAll (tracker : PlacementTracker) : DomM Unit := do
  let entries ← tracker.entriesRef.get
  for entry in entries do
    tracker.repositionOne entry.panel

private def PlacementTracker.ensureObserver (tracker : PlacementTracker) : DomM ResizeObserver := do
  if let some obs ← tracker.observerRef.get then
    return obs
  let cb ← Js.Function.ofLean2Void fun (entries : Js.Array ResizeObserverEntry) _ => DomM.toRuntime do
    for entry in ← Js.Array.toLeanArray entries do
      tracker.repositionOne (← entry.getTarget)
  let obs ← ResizeObserver.create cb
  tracker.observerRef.set (some obs)
  return obs

private def PlacementTracker.ensureWindowListeners (tracker : PlacementTracker) : DomM Unit := do
  if ← tracker.windowBoundRef.get then
    return ()
  tracker.windowBoundRef.set true
  let win ← Window.current
  tracker.windowScope.on win "resize" fun _ => tracker.repositionAll
  tracker.windowScope.on win "scroll" (fun _ => tracker.repositionAll) (capture := true)

/-- Untrack a panel, unobserve it from the shared `ResizeObserver`, and clear its inline placement styles. -/
def PlacementTracker.untrack (tracker : PlacementTracker) (panel : @& Element) : DomM Unit := do
  let entries ← tracker.entriesRef.get
  let mut kept : Array TrackedPanel := Array.mkEmpty entries.size
  let mut removed := false
  for entry in entries do
    if ← Js.strictEqual entry.panel panel then
      removed := true
    else
      kept := kept.push entry
  tracker.entriesRef.set kept
  if removed then
    if let some obs ← tracker.observerRef.get then
      obs.unobserve panel
  clearPlacement panel

/-- Place `panel` next to `anchor` and track it across resizes, scrolls, and own-size changes.
Passing a null/invalid `anchor` untracks `panel` and clears its position and caps. -/
def PlacementTracker.placeAnchoredPanel
    (tracker : PlacementTracker) (panel : Element) (anchor : Js.Any)
    (opts : PlacementOptions := {}) (boundary? : Option Element := none) :
    DomM (Option PlacementResult) := do
  if (← readAnchorRect anchor).isNone then
    tracker.untrack panel
    return none
  let entries ← tracker.entriesRef.get
  let mut kept : Array TrackedPanel := Array.mkEmpty (entries.size + 1)
  let mut alreadyObserved := false
  for entry in entries do
    if ← Js.strictEqual entry.panel panel then
      alreadyObserved := true
    else
      kept := kept.push entry
  let obs ← tracker.ensureObserver
  if !alreadyObserved then
    obs.observe panel
  tracker.ensureWindowListeners
  let placed? ← computeAndApplyPlacementRect panel anchor opts boundary? ""
  let side := (placed?.map (·.side)).getD ""
  kept := kept.push { panel, anchor, opts, boundary?, side }
  tracker.entriesRef.set kept
  return placed?

/-- Dispose the shared `ResizeObserver` and window resize/scroll listeners. -/
def PlacementTracker.dispose (tracker : PlacementTracker) : DomM Unit := do
  try
    tracker.entriesRef.set #[]
    if let some obs ← tracker.observerRef.modifyGet fun cur => (cur, none) then
      obs.disconnect
  finally
    tracker.windowBoundRef.set false
    tracker.windowScope.dispose

def pointerWithinPanel (panel : @& Element) (ev : @& Event) : DomM Bool := do
  let some (x, y) ← eventClientXY? ev
    | return false
  let rect ← readElementRect panel
  return rect.containsPoint x y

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

/-- Bind trigger/close/outside/Escape dismissal handlers in `DomScope` (used by graph panels and popovers). -/
def bindDismissHandlers (scope : DomScope) (opts : Js.Any)
    (defaultPanel? : Option Element := none)
    (defaultCloseButton? : Option Element := none) : DomM Js.Object := do
  let root? ← jsElementField? opts "root"
  let trigger? ← jsElementField? opts "trigger"
  let panel? := (← jsElementField? opts "panel") <|> defaultPanel?
  let hasExplicitClose ←
    if ← jsIsPresent opts then
      pure (!(← Js.UndefinedOr.isUndefined (Js.UndefinedOr.ofJs (← Js.Object.get opts (← js#"closeButton")))))
    else
      pure false
  let closeButton? ←
    if hasExplicitClose then jsElementField? opts "closeButton"
    else pure defaultCloseButton?
  let owner? := (← jsElementField? opts "owner") <|> trigger? <|> root?
  let boundAttr ← jsStringFieldD opts "boundAttr" "data-bp-dismiss-bound"
  let outsideEvent ← jsStringFieldD opts "outsideEvent" "click"
  let openCb? := (← jsFieldOpt opts "open").map (JsHandleView.unsafeCast : Js.Any → Js.Function1 Js.Any Unit)
  let closeCb? := (← jsFieldOpt opts "close").map (JsHandleView.unsafeCast : Js.Any → Js.Function1 Js.Any Unit)
  let isOpenCb? := (← jsFieldOpt opts "isOpen").map (JsHandleView.unsafeCast : Js.Any → Js.Function0 Js.Any)
  let toggleCb? := (← jsFieldOpt opts "toggle").map (JsHandleView.unsafeCast : Js.Any → Js.Function1 Js.Any Unit)
  let bindTrigger := (← jsBoolFieldD opts "bindTrigger" true) && trigger?.isSome
  let bindOutside := (← jsBoolFieldD opts "bindOutside" true) && root?.isSome
  let bindEscape ← jsBoolFieldD opts "bindEscape" false
  let stopPanelClick ← jsBoolFieldD opts "stopPanelClick" false
  let preventTriggerDefault ← jsBoolFieldD opts "preventTriggerDefault" true
  let stopTriggerClick ← jsBoolFieldD opts "stopTriggerClick" true
  let preventCloseDefault ← jsBoolFieldD opts "preventCloseDefault" true
  let stopCloseClick ← jsBoolFieldD opts "stopCloseClick" true

  let runIsOpen : DomM Bool := do
    match isOpenCb? with
    | some fn => jsTruthy (← Js.Function.call0 fn)
    | none =>
      match panel? with
      | some p => return !(← isHidden p)
      | none => return true
  let runOpen (ev : Js.Any) : DomM Unit := do
    if let some fn := openCb? then Js.Function.callVoid fn ev
  let runClose (ev : Js.Any) : DomM Unit := do
    if let some fn := closeCb? then Js.Function.callVoid fn ev
  let runToggle (ev : Js.Any) : DomM Unit := do
    match toggleCb? with
    | some fn => Js.Function.callVoid fn ev
    | none => if ← runIsOpen then runClose ev else runOpen ev

  let ctrl ← Js.Object.empty
  jsSetOpt ctrl "root" root?
  jsSetOpt ctrl "trigger" trigger?
  jsSetOpt ctrl "panel" panel?
  jsSetOpt ctrl "closeButton" closeButton?
  jsSet ctrl "isOpen" (← Js.Function.ofLean0 (DomM.toRuntime do JsValue.ofBool (← runIsOpen)))
  jsSet ctrl "open" (← Js.Function.ofLeanVoid fun ev => DomM.toRuntime (runOpen ev))
  jsSet ctrl "close" (← Js.Function.ofLeanVoid fun ev => DomM.toRuntime (runClose ev))
  jsSet ctrl "toggle" (← Js.Function.ofLeanVoid fun ev => DomM.toRuntime (runToggle ev))

  let some owner := owner? | return ctrl
  if (← getAttr owner boundAttr) == "1" then return ctrl
  setAttr owner boundAttr "1"

  if bindTrigger then
    if let some trigger := trigger? then
      scope.on trigger "click" fun ev => do
        if preventTriggerDefault then ev.preventDefault
        if stopTriggerClick then ev.stopPropagation
        runToggle (toAny ev)
  if let some closeBtn := closeButton? then
    scope.on closeBtn "click" fun ev => do
      if preventCloseDefault then ev.preventDefault
      if stopCloseClick then ev.stopPropagation
      runClose (toAny ev)
  if stopPanelClick then
    if let some panel := panel? then
      scope.on panel "click" fun ev => ev.stopPropagation
  let doc ← Document.current
  if bindOutside then
    if let some root := root? then
      scope.on doc outsideEvent fun ev => do
        if !(← runIsOpen) then return ()
        match ← ev.targetOption with
        | none => runClose (toAny ev)
        | some target =>
          if !(← elContains root target) then runClose (toAny ev)
  if bindEscape then
    scope.on doc "keydown" fun ev => do
      if let some kb ← KeyboardEvent.fromEvent ev then
        if (← JsValue.toString (← kb.getKey)) == "Escape" then
          if ← runIsOpen then runClose (toAny ev)
  return ctrl

/-- Bind window `resize` and capture `scroll` repositioning in `DomScope`. -/
def bindPanelRepositioner (scope : DomScope) (opts : Js.Any)
    (defaultOwner? : Option Element := none) : DomM Js.Any := do
  let some repRaw ← jsFieldOpt opts "reposition"
    | return toAny (← Js.Nullable.null (α := Js.Any))
  let repFn : Js.Function0 Unit := JsHandleView.unsafeCast repRaw
  let owner? := (← jsElementField? opts "owner") <|> defaultOwner?
  let boundAttr ← jsStringFieldD opts "boundAttr" "data-bp-panel-reposition-bound"
  let ctrl ← Js.Object.empty
  jsSet ctrl "reposition" repFn
  if let some owner := owner? then
    if (← getAttr owner boundAttr) == "1" then return toAny ctrl
    setAttr owner boundAttr "1"
  let win ← Window.current
  scope.on win "resize" fun _ => Js.Function.call0Void repFn
  scope.on win "scroll" (fun _ => Js.Function.call0Void repFn) (capture := true)
  return toAny ctrl

/-- Bind an anchored popover (used by `graph.mjs` for graph legend/options popovers). -/
def bindAnchoredPopover (scope : DomScope) (opts : Js.Any) : DomM Js.Any := do
  let some root ← jsElementField? opts "root"
    | return toAny (← Js.Nullable.null (α := Js.Any))
  let some trigger ← jsElementField? opts "trigger"
    | return toAny (← Js.Nullable.null (α := Js.Any))
  let some panel ← jsElementField? opts "panel"
    | return toAny (← Js.Nullable.null (α := Js.Any))
  let closeButton? ← jsElementField? opts "close"
  let boundAttr ← jsStringFieldD opts "boundAttr" "data-bp-popover-bound"
  let offset := (← jsFloatField? opts "offset").getD (8 : Float)
  let responsive ← jsBoolFieldD opts "responsive" false
  let customPos? := (← jsFieldOpt opts "position").map
    (JsHandleView.unsafeCast : Js.Any → Js.Function3 Element Element Element Unit)

  let position : DomM Unit := do
    match customPos? with
    | some fn => Js.Function.call3Void fn root trigger panel
    | none =>
      let rootRect ← readElementRect root
      let triggerRect ← readElementRect trigger
      let (top, right) := anchoredPopoverOffsets rootRect triggerRect offset
      if let some htmlPanel ← HTMLElement.fromElement panel then
        let style ← htmlPanel.getStyle
        setStyleProp style "top" (formatPx top)
        if responsive && rootRect.width <= (720 : Float) then
          setStyleProp style "left" "0px"
          setStyleProp style "right" "0px"
        else
          if responsive then removeStyleProp style "left"
          setStyleProp style "right" (formatPx right)

  let setOpen (openFlag : Bool) : DomM Unit := do
    if openFlag then position
    setHidden panel (!openFlag)
    setAttr trigger "aria-expanded" (if openFlag then "true" else "false")

  let isOpenFn ← Js.Function.ofLean0 (DomM.toRuntime do JsValue.ofBool (!(← isHidden panel)))
  let openFn ← Js.Function.ofLean0Void (DomM.toRuntime (setOpen true))
  let closeFn ← Js.Function.ofLean0Void (DomM.toRuntime (setOpen false))
  let toggleFn ← Js.Function.ofLean0Void (DomM.toRuntime do setOpen (← isHidden panel))
  let posFn ← Js.Function.ofLean0Void (DomM.toRuntime position)
  let setOpenFn ← Js.Function.ofLeanVoid fun v => DomM.toRuntime do setOpen (← jsTruthy v)

  let ctrl ← Js.Object.empty
  jsSet ctrl "root" root
  jsSet ctrl "trigger" trigger
  jsSet ctrl "panel" panel
  jsSetOpt ctrl "closeButton" closeButton?
  jsSet ctrl "isOpen" isOpenFn
  jsSet ctrl "open" openFn
  jsSet ctrl "close" closeFn
  jsSet ctrl "toggle" toggleFn
  jsSet ctrl "position" posFn
  jsSet ctrl "setOpen" setOpenFn

  setOpen false
  let dismissOpts ← Js.Object.empty
  jsSet dismissOpts "owner" trigger
  jsSet dismissOpts "root" root
  jsSet dismissOpts "trigger" trigger
  jsSet dismissOpts "panel" panel
  jsSet dismissOpts "close" closeFn
  jsSetOpt dismissOpts "closeButton" closeButton?
  jsSet dismissOpts "isOpen" isOpenFn
  jsSet dismissOpts "toggle" toggleFn
  jsSet dismissOpts "boundAttr" (← jsStr boundAttr)
  jsSet dismissOpts "outsideEvent" (← js#"pointerdown")
  let _ ← bindDismissHandlers scope (toAny dismissOpts)
  return toAny ctrl

/-- Bind delegated/direct trigger hover/focus/click/keyboard lifetimes and panel keep-open timers
in `DomScope` (used by `graph.mjs` node & group hover previews). -/
def bindPreviewTriggers (scope : DomScope) (opts : Js.Any)
    (defaultPanel? : Option Element := none)
    (defaultGetBehavior? : Option (Js.Function0 Js.Any) := none) : DomM Js.Object := do
  let panel? := (← jsElementField? opts "panel") <|> defaultPanel?
  let eventRoot? ← jsElementField? opts "eventRoot"
  let triggerSelector ← jsStringFieldD opts "triggerSelector" ""
  let eventRootBoundAttr ← jsStringFieldD opts "eventRootBoundAttr" "data-bp-preview-events-bound"
  let panelBoundAttr ← jsStringFieldD opts "panelBoundAttr" "data-bp-preview-panel-lifetime-bound"
  let filterCb? := (← jsFieldOpt opts "filterTrigger").map
    (JsHandleView.unsafeCast : Js.Any → Js.Function3 Element Js.Any Js.Any Js.Any)
  let showCb? := (← jsFieldOpt opts "show").map
    (JsHandleView.unsafeCast : Js.Any → Js.Function3 Element Js.Any Js.Any Unit)
  let hideCb? := (← jsFieldOpt opts "hide").map
    (JsHandleView.unsafeCast : Js.Any → Js.Function0 Unit)
  let getActiveCb? := (← jsFieldOpt opts "getActiveTrigger").map
    (JsHandleView.unsafeCast : Js.Any → Js.Function0 Js.Any)
  let getBehaviorCb? := ((← jsFieldOpt opts "getBehavior").map
    (JsHandleView.unsafeCast : Js.Any → Js.Function0 Js.Any)) <|> defaultGetBehavior?
  let activateOnClick ← jsBoolFieldD opts "activateOnClick" false
  let activateOnKeydown ← jsBoolFieldD opts "activateOnKeydown" false
  let enterRequiresHover ← jsBoolFieldD opts "enterRequiresHover" false
  let bindPanel ← jsBoolFieldD opts "bindPanel" true
  let bindEscape ← jsBoolFieldD opts "bindEscape" false
  let hideDelay := (← jsFloatField? opts "hideDelay").getD (180 : Float)

  let hideTimerRef ← RuntimeRef.new (none : Option Timeout)
  let hideGenRef ← RuntimeRef.new (0 : Nat)
  let controls ← Js.Object.empty

  let cancelHide : DomM Unit := do
    hideGenRef.modify (· + 1)
    if let some tok ← hideTimerRef.get then
      hideTimerRef.set none
      Timer.clearTimeout tok
  let readBehavior : DomM (Bool × Bool) := do
    match getBehaviorCb? with
    | some fn =>
      let b ← Js.Function.call0 fn
      if ← jsIsPresent b then
        pure (← jsBoolField b "isHover", ← jsBoolField b "isPinned")
      else
        pure (true, false)
    | none => pure (true, false)
  let hideNow : DomM Unit := do
    cancelHide
    if let some fn := hideCb? then Js.Function.call0Void fn
  let scheduleHide : DomM Unit := do
    cancelHide
    let (isHover, _) ← readBehavior
    if !isHover then
      hideNow
      return ()
    let gen ← hideGenRef.modifyGet fun g => (g + 1, g + 1)
    let tok ← Timer.setTimeout (do
      if (← hideGenRef.get) == gen then hideNow) hideDelay
    hideTimerRef.set (some tok)

  let passesFilter (trigger : Element) (ev : Js.Any) : DomM Bool := do
    match filterCb? with
    | some fn => jsTruthy (← Js.Function.call3 fn trigger ev (toAny controls))
    | none => return true
  let resolveTrig (ev : @& Event) : DomM (Option Element) := do
    let some target ← ev.targetOption | return none
    if triggerSelector.isEmpty then return some target
    if ← matchesSel target triggerSelector then return some target
    closestEl target triggerSelector
  let showTrigger (trigger : Element) (ev : Js.Any) (force : Bool) : DomM Unit := do
    if !(← passesFilter trigger ev) then return ()
    let (isHover, _) ← readBehavior
    if !force && enterRequiresHover && !isHover then return ()
    cancelHide
    if let some fn := showCb? then Js.Function.call3Void fn trigger ev (toAny controls)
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

  jsSet controls "cancelHide" (← Js.Function.ofLean0Void (DomM.toRuntime cancelHide))
  jsSet controls "scheduleHide" (← Js.Function.ofLean0Void (DomM.toRuntime scheduleHide))
  jsSet controls "hide" (← Js.Function.ofLean0Void (DomM.toRuntime hideNow))
  jsSet controls "showTrigger" (← Js.Function.ofLean3Void fun t ev force => DomM.toRuntime do
    if let some el ← Element.fromAny t then
      showTrigger el ev (← jsTruthy force))
  jsSet controls "refresh" (← Js.Function.ofLean0Void (DomM.toRuntime (pure ())))
  if let some fn := getBehaviorCb? then jsSet controls "behavior" fn

  if bindPanel then
    if let some panel := panel? then
      if (← getAttr panel panelBoundAttr) != "1" then
        setAttr panel panelBoundAttr "1"
        scope.on panel "mouseenter" fun _ => cancelHide
        scope.on panel "focusin" fun _ => cancelHide
        let onLeave (ev : Event) : DomM Unit := do
          let (isHover, _) ← readBehavior
          if !isHover then return ()
          let active? ← match getActiveCb? with
            | some fn => Element.fromAny (← Js.Function.call0 fn)
            | none => pure none
          if ← shouldKeepOpen (← eventRelatedTarget? ev) active? (some panel) then return ()
          scheduleHide
        scope.on panel "mouseleave" onLeave
        scope.on panel "focusout" onLeave

  if let some root := eventRoot? then
    if (← getAttr root eventRootBoundAttr) != "1" then
      setAttr root eventRootBoundAttr "1"
      scope.on root "mouseover" fun ev => do
        if let some t ← resolveTrig ev then showTrigger t (toAny ev) false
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
        scope.on root "keydown" fun ev => do
          if let some kb ← KeyboardEvent.fromEvent ev then
            let key ← JsValue.toString (← kb.getKey)
            if key == "Enter" || key == " " then
              if let some t ← resolveTrig ev then activateTrigger t ev

  if bindEscape then
    let doc ← Document.current
    scope.on doc "keydown" fun ev => do
      if let some kb ← KeyboardEvent.fromEvent ev then
        if (← JsValue.toString (← kb.getKey)) == "Escape" then hideNow

  scope.addDisposer cancelHide
  return controls

end VersoBlueprint.Vir.PageUi
