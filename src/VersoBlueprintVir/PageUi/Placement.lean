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

/-- Bind an anchored popover (used by `graph.mjs` for graph legend/controls popovers). -/
def bindAnchoredPopover
    (root trigger panel : Element)
    (closeButton? : Option Element)
    (boundAttr : String := "data-bp-popover-bound")
    (offset : Float := (8 : Float)) : DomM (DomM Unit) := do
  let position : DomM Unit := do
    let rootRect ← readElementRect root
    let triggerRect ← readElementRect trigger
    let (top, right) := anchoredPopoverOffsets rootRect triggerRect offset
    if let some styleTarget ← ElementCSSInlineStyle.fromElement panel then
      let style ← styleTarget.getStyle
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
    ev.preventDefault
    ev.stopPropagation
    setOpen (← isHidden panel)
  EventTarget.addEventListener trigger (← js#"click") onTriggerClick

  if let some closeBtn := closeButton? then
    let onCloseClick ← EventListener.ofLean fun ev => do
      ev.preventDefault
      ev.stopPropagation
      setOpen false
    EventTarget.addEventListener closeBtn (← js#"click") onCloseClick

  let doc ← Document.current
  let onOutside ← EventListener.ofLean fun ev => do
    if ← isHidden panel then return ()
    match ← ev.targetOption with
    | none => setOpen false
    | some target =>
      if !(← elContains root target) then
        setOpen false
  EventTarget.addEventListener doc (← js#"pointerdown") onOutside
  return setOpen false

end VersoBlueprint.Vir.PageUi
