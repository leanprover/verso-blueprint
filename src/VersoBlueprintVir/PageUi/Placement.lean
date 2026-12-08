/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.PageUi.Dom

public section

/-!
Anchored-panel placement tracking (`ResizeObserver` + window `resize`/`scroll`),
popover binding, and keep-open/pointer-within checks in `DomM`.

Replaces `src/VersoBlueprint/Commands/preview-runtime-lifecycle.mjs`.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupPlacement

private def clearPanelSizeCaps (style : @& Js CSSStyleDeclaration) : DomM Unit := do
  removeStyleProp style "min-width"
  removeStyleProp style "min-height"
  removeStyleProp style "max-width"
  removeStyleProp style "max-height"
  removeStyleProp style "overflow-y"

private def boxFrame (win : @& Js Window) (panel : @& Js Element) (vertical : Bool) :
    DomM Float := do
  let computed ← Window.getComputedStyle win panel
  let boxSizing ← getStyleProp computed "box-sizing"
  if boxSizing == "border-box" then
    return (0 : Float)
  let p1 ← parseCssPx <$> getStyleProp computed (if vertical then "padding-top" else "padding-left")
  let p2 ← parseCssPx <$> getStyleProp computed (if vertical then "padding-bottom" else "padding-right")
  let b1 ← parseCssPx <$> getStyleProp computed (if vertical then "border-top-width" else "border-left-width")
  let b2 ← parseCssPx <$> getStyleProp computed (if vertical then "border-bottom-width" else "border-right-width")
  return p1 + p2 + b1 + b2

private def capPanelSize (win : @& Js Window) (panel : @& Js Element)
    (style : @& Js CSSStyleDeclaration) (vertical : Bool) (limit : Float) : DomM Rect := do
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

private def placementOrigin (win : @& Js Window) (panel : @& Js Element) :
    DomM (Float × Float) := do
  let zero : Float := (0 : Float)
  let computed ← Window.getComputedStyle win panel
  if (← getStyleProp computed "position") == "fixed" then
    return (zero, zero)
  let rawParent ← Js.Object.get panel (← jsStr "offsetParent")
  match ← Element.fromAny rawParent with
  | none => return (zero, zero)
  | some parent =>
    let rect ← readElementRect parent
    let pAny := toAny parent
    let clientLeft ← jsFloatField pAny "clientLeft"
    let clientTop ← jsFloatField pAny "clientTop"
    let scrollLeft ← jsFloatField pAny "scrollLeft"
    let scrollTop ← jsFloatField pAny "scrollTop"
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
    (panel : @& Js Element) (anchor : Js.Any)
    (opts : PlacementOptions) (boundary? : Option (Js Element))
    (previousSide : String) : DomM (Option PlacementResult) := do
  let some anchorRect ← readAnchorRect anchor
    | return none
  let some inlineStyleTarget ← ElementCSSInlineStyle.fromElement panel
    | return none
  let style ← ElementCSSInlineStyle.getStyle inlineStyleTarget
  let win ← Window.current
  let vw ← Window.getInnerWidth win
  let vh ← Window.getInnerHeight win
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
def clearPlacement (panel : @& Js Element) : DomM Unit := do
  let some inlineStyleTarget ← ElementCSSInlineStyle.fromElement panel
    | return ()
  let style ← ElementCSSInlineStyle.getStyle inlineStyleTarget
  try
    removeStyleProp style "left"
    removeStyleProp style "top"
    removeAttr panel "data-bp-placed"
  finally
    clearPanelSizeCaps style

/-- One tracked anchored panel entry managed by `PlacementTracker`. -/
structure TrackedPanel where
  panel : Js Element
  anchor : Js.Any
  opts : PlacementOptions
  boundary? : Option (Js Element)
  side : String
  observer : Js ResizeObserver

/-- Mutable tracker for all currently placed anchored panels on a page. -/
structure PlacementTracker where
  bridge : HostBridge
  entriesRef : RuntimeRef (Array TrackedPanel)
  windowListenerRef : RuntimeRef (Option (Js EventListener))

def PlacementTracker.create (bridge : HostBridge) : DomM PlacementTracker := do
  return {
    bridge
    entriesRef := ← RuntimeRef.new #[]
    windowListenerRef := ← RuntimeRef.new none
  }

private def PlacementTracker.repositionOne (tracker : PlacementTracker) (panel : Js Element) :
    DomM Unit := do
  let entries ← tracker.entriesRef.get
  for h : i in [:entries.size] do
    let entry := entries[i]
    if ← sameElement entry.panel panel then
      if !(← isElementConnected entry.panel) || (← isHidden entry.panel) then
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

private def PlacementTracker.ensureWindowListeners (tracker : PlacementTracker) : DomM Unit := do
  if (← tracker.windowListenerRef.get).isSome then
    return ()
  let listener ← EventListener.ofLean fun _ => tracker.repositionAll
  let win ← Window.current
  Window.addEventListener win (← jsStr "resize") listener
  Js.Function.call3Void tracker.bridge.addCaptureListener (toAny win) (← jsStr "scroll") listener
  tracker.windowListenerRef.set (some listener)

/-- Untrack a panel, disconnect its `ResizeObserver`, and clear its inline placement styles. -/
def PlacementTracker.untrack (tracker : PlacementTracker) (panel : @& Js Element) : DomM Unit := do
  let entries ← tracker.entriesRef.get
  let mut kept : Array TrackedPanel := Array.mkEmpty entries.size
  for entry in entries do
    if ← sameElement entry.panel panel then
      ResizeObserver.disconnect entry.observer
    else
      kept := kept.push entry
  tracker.entriesRef.set kept
  clearPlacement panel

/-- Place `panel` next to `anchor` and track it across resizes, scrolls, and own-size changes.
Passing a null/invalid `anchor` untracks `panel` and clears its position and caps. -/
def PlacementTracker.placeAnchoredPanel
    (tracker : PlacementTracker) (panel : Js Element) (anchor : Js.Any)
    (opts : PlacementOptions := {}) (boundary? : Option (Js Element) := none) :
    DomM (Option PlacementResult) := do
  if (← readAnchorRect anchor).isNone then
    tracker.untrack panel
    return none
  -- Replace any existing observer for this panel before creating a fresh one.
  let entries ← tracker.entriesRef.get
  let mut kept : Array TrackedPanel := Array.mkEmpty (entries.size + 1)
  for entry in entries do
    if ← sameElement entry.panel panel then
      ResizeObserver.disconnect entry.observer
    else
      kept := kept.push entry
  let cb ← Js.Function.ofLean2Void fun _ _ => DomM.toRuntime (tracker.repositionOne panel)
  let observer ← ResizeObserver.create cb
  ResizeObserver.observe observer panel
  tracker.ensureWindowListeners
  let placed? ← computeAndApplyPlacementRect panel anchor opts boundary? ""
  let side := (placed?.map (·.side)).getD ""
  kept := kept.push { panel, anchor, opts, boundary?, side, observer }
  tracker.entriesRef.set kept
  return placed?

/-- Dispose all panel `ResizeObserver`s and window resize/scroll listeners. -/
def PlacementTracker.dispose (tracker : PlacementTracker) : DomM Unit := do
  try
    let entries ← tracker.entriesRef.get
    for entry in entries do
      ResizeObserver.disconnect entry.observer
    tracker.entriesRef.set #[]
  finally
    if let some listener ← tracker.windowListenerRef.get then
      let win ← Window.current
      Window.removeEventListener win (← jsStr "resize") listener
      Js.Function.call3Void tracker.bridge.removeCaptureListener (toAny win) (← jsStr "scroll") listener
      tracker.windowListenerRef.set none

def pointerWithinPanel (panel : @& Js Element) (ev : @& Js Event) : DomM Bool := do
  let some (x, y) ← eventClientXY? ev
    | return false
  let rect ← readElementRect panel
  return rect.containsPoint x y

def shouldKeepOpen (nextTarget? : Option (Js Element))
    (trigger? panel? : Option (Js Element)) : DomM Bool := do
  let some target := nextTarget?
    | return false
  if let some trigger := trigger? then
    if ← elContains trigger target then return true
  if let some panel := panel? then
    if ← elContains panel target then return true
  let doc ← Document.current
  if let some inlinePanel := Js.Nullable.toOption (← Document.getElementById doc (← jsStr "bp-inline-preview-panel")) then
    if ← elContains inlinePanel target then return true
  return false

/-- Bind an anchored popover (used by `graph.mjs` for graph legend/controls popovers). -/
def bindAnchoredPopover
    (bridge : HostBridge)
    (root trigger panel : Js Element)
    (closeButton? : Option (Js Element))
    (boundAttr : String := "data-bp-popover-bound")
    (offset : Float := (8 : Float)) : DomM (DomM Unit) := do
  let position : DomM Unit := do
    let rootRect ← readElementRect root
    let triggerRect ← readElementRect trigger
    let (top, right) := anchoredPopoverOffsets rootRect triggerRect offset
    if let some styleTarget ← ElementCSSInlineStyle.fromElement panel then
      let style ← ElementCSSInlineStyle.getStyle styleTarget
      setStyleProp style "top" (formatPx top)
      setStyleProp style "right" (formatPx right)
  let setOpen (openFlag : Bool) : DomM Unit := do
    if openFlag then position
    setHidden panel (!openFlag)
    setAttr trigger "aria-expanded" (if openFlag then "true" else "false")
  setOpen false
  if (← getAttr trigger boundAttr) == "1" then
    return setOpen false
  setAttr trigger boundAttr "1"

  let onTriggerClick ← EventListener.ofLean fun ev => do
    Event.preventDefault ev
    Event.stopPropagation ev
    setOpen (← isHidden panel)
  Element.addEventListener trigger (← jsStr "click") onTriggerClick

  if let some closeBtn := closeButton? then
    let onCloseClick ← EventListener.ofLean fun ev => do
      Event.preventDefault ev
      Event.stopPropagation ev
      setOpen false
    Element.addEventListener closeBtn (← jsStr "click") onCloseClick

  let doc ← Document.current
  let onOutside ← EventListener.ofLean fun ev => do
    if ← isHidden panel then return ()
    match ← Event.targetOption ev with
    | none => setOpen false
    | some target =>
      if !(← elContains root target) then
        setOpen false
  Document.addEventListener doc (← jsStr "pointerdown") onOutside
  let _ := bridge
  return setOpen false

end VersoBlueprint.Vir.PageUi
