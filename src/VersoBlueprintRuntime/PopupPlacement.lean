/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public section

/-!
Pure viewport geometry and anchored-panel placement math shared between native
unit tests (`lake test`) and the browser VIR UI engine (`VersoBlueprintVir`).

Intentionally has zero DOM, VIR, or `Lean.Json` dependencies so the browser
`.irpkg` closure stays compact and all geometry invariants are natively testable.
-/

namespace VersoBlueprint.Runtime.PopupPlacement

structure Rect where
  left : Float
  top : Float
  right : Float
  bottom : Float
deriving Repr, BEq, Inhabited

def Rect.width (r : Rect) : Float :=
  r.right - r.left

def Rect.height (r : Rect) : Float :=
  r.bottom - r.top

def Rect.isPositiveSize (r : Rect) : Bool :=
  r.width > (0 : Float) && r.height > (0 : Float)

def Rect.containsPoint (r : Rect) (x y : Float) : Bool :=
  x >= r.left && x <= r.right && y >= r.top && y <= r.bottom

structure PlacementOptions where
  /-- `true` places below/above (`side != "beside"`); `false` places right/left (`side == "beside"`). -/
  vertical : Bool := true
  margin : Float := (12 : Float)
  offset : Float := (8 : Float)
  /-- An open panel keeps its current side while at least this much room (or its own size) remains. -/
  stickySideMinRoom : Float := (160 : Float)
deriving Repr, BEq, Inhabited

structure PlacementResult where
  /-- Viewport-space left coordinate. -/
  left : Float
  /-- Viewport-space top coordinate. -/
  top : Float
  /-- Rounded CSS `left` pixel offset relative to the containing block origin. -/
  cssLeft : Float
  /-- Rounded CSS `top` pixel offset relative to the containing block origin. -/
  cssTop : Float
  /-- `"after"` (below / right) or `"before"` (above / left). -/
  side : String
deriving Repr, BEq, Inhabited

def floatMax (a b : Float) : Float :=
  if a >= b then a else b

def floatMin (a b : Float) : Float :=
  if a <= b then a else b

/-- Match ECMAScript `Math.round` (round half toward `+∞`) on finite floats. -/
def jsRound (x : Float) : Float :=
  Float.floor (x + ((1 : Float) / (2 : Float)))

/-- Clamp `value` into `[low, high]`, preferring `low` if `high < low` (matching JS `Math.max(low, Math.min(value, high))`). -/
def clampToRange (value low high : Float) : Float :=
  floatMax low (floatMin value high)

/-- Compute the usable placement bounds inside the viewport and optional boundary element, inset by `margin`. -/
def computeBounds (viewportWidth viewportHeight : Float)
    (boundary? : Option Rect) (margin : Float) : Rect :=
  let zero : Float := (0 : Float)
  let (left, top, right, bottom) :=
    match boundary? with
    | some b =>
      ( floatMax zero b.left
      , floatMax zero b.top
      , floatMin viewportWidth b.right
      , floatMin viewportHeight b.bottom )
    | none =>
      (zero, zero, viewportWidth, viewportHeight)
  { left := left + margin
  , top := top + margin
  , right := right - margin
  , bottom := bottom - margin }

/-- Convert an outer pixel cap into a content-box `maxWidth`/`maxHeight` limit after subtracting padding+border. -/
def capInnerLimit (limit frame : Float) : Float :=
  floatMax (0 : Float) (limit - frame)

/-- Step 1: if the panel is wider than the available bounds width, return the outer width cap to apply. -/
def widthCapIfNeeded (panelWidth : Float) (bounds : Rect) : Option Float :=
  let available := bounds.width
  if panelWidth > available then some available else none

/-- Step 2: choose whether the panel opens `"after"` (`true`) or `"before"` (`false`) its anchor,
and return an optional main-axis size cap when the panel does not fit in the chosen side's room. -/
def chooseSideAndMainCap (anchor bounds : Rect) (panelWidth panelHeight : Float)
    (opts : PlacementOptions) (previousSide : String) : Bool × Option Float :=
  let start := if opts.vertical then anchor.top else anchor.left
  let end_ := if opts.vertical then anchor.bottom else anchor.right
  let after := (if opts.vertical then bounds.bottom else bounds.right) - end_ - opts.offset
  let before := start - (if opts.vertical then bounds.top else bounds.left) - opts.offset
  let mainSize := if opts.vertical then panelHeight else panelWidth
  let keeps (room : Float) : Bool :=
    room >= floatMin mainSize opts.stickySideMinRoom
  let useAfter :=
    if previousSide == "after" && keeps after then true
    else if previousSide == "before" && keeps before then false
    else mainSize <= after || after >= before
  let room := floatMax (0 : Float) (if useAfter then after else before)
  let cap? := if mainSize > room then some room else none
  (useAfter, cap?)

/-- Step 3 (for `beside` placement): cap height to bounds height if the panel overflows vertically. -/
def crossHeightCapIfNeeded (panelHeight : Float) (bounds : Rect) (vertical : Bool) : Option Float :=
  if !vertical && panelHeight > bounds.height then some bounds.height else none

/-- Step 4: compute the final viewport and CSS coordinates after any size caps have settled. -/
def finalizePlacement (anchor bounds : Rect) (panelWidth panelHeight : Float)
    (opts : PlacementOptions) (useAfter : Bool)
    (originLeft originTop : Float) : PlacementResult :=
  let start := if opts.vertical then anchor.top else anchor.left
  let end_ := if opts.vertical then anchor.bottom else anchor.right
  let mainSize := if opts.vertical then panelHeight else panelWidth
  let mainLow := if opts.vertical then bounds.top else bounds.left
  let mainHigh := (if opts.vertical then bounds.bottom else bounds.right) - mainSize
  let preferred := if useAfter then end_ + opts.offset else start - opts.offset - mainSize
  let main := clampToRange preferred mainLow mainHigh
  let (left, top) :=
    if opts.vertical then
      (clampToRange anchor.left bounds.left (bounds.right - panelWidth), main)
    else
      (main, clampToRange anchor.top bounds.top (bounds.bottom - panelHeight))
  { left
  , top
  , cssLeft := jsRound (left - originLeft)
  , cssTop := jsRound (top - originTop)
  , side := if useAfter then "after" else "before" }

/-- Default positioning math for `bindAnchoredPopover` (returns `(top, right)` px relative to `root`). -/
def anchoredPopoverOffsets (rootRect triggerRect : Rect) (offset : Float) : Float × Float :=
  let top := floatMax (0 : Float) (jsRound (triggerRect.bottom - rootRect.top + offset))
  let right := floatMax (0 : Float) (jsRound (rootRect.right - triggerRect.right))
  (top, right)

/-- Single-shot pure placement simulation (for tests where capping shrinks the capped axis directly). -/
def simulatePlacement (viewportWidth viewportHeight : Float)
    (anchor : Rect) (panelWidth panelHeight : Float)
    (opts : PlacementOptions := {})
    (boundary? : Option Rect := none)
    (previousSide : String := "")
    (originLeft originTop : Float := (0 : Float)) : Option (PlacementResult × Float × Float) :=
  let zero : Float := (0 : Float)
  let bounds := computeBounds viewportWidth viewportHeight boundary? opts.margin
  let w := match widthCapIfNeeded panelWidth bounds with
    | some cap => floatMax zero cap
    | none => panelWidth
  let h := panelHeight
  if !(w > zero) || !(h > zero) then
    none
  else
    let (useAfter, mainCap?) := chooseSideAndMainCap anchor bounds w h opts previousSide
    let (w, h) := match mainCap? with
      | some cap =>
        if opts.vertical then (w, floatMax zero cap) else (floatMax zero cap, h)
      | none => (w, h)
    let h := match crossHeightCapIfNeeded h bounds opts.vertical with
      | some cap => floatMax zero cap
      | none => h
    let res := finalizePlacement anchor bounds w h opts useAfter originLeft originTop
    some (res, w, h)

end VersoBlueprint.Runtime.PopupPlacement
