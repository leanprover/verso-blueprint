/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Lib.BrowserString

public section

/-!
Pure state machines for Blueprint's inline preview popups and relation popups.

Hover timers, pinning and nested popup transitions are independent of the DOM.
Each browser surface owns the lifetime of its content requests.
-/

namespace VersoBlueprint.Runtime.PopupState

def normalizeMode (value fallback : String) : String :=
  match Informal.BrowserString.trim value |>.toLower with
  | "pinned" => "pinned"
  | "hover" => "hover"
  | _ => fallback

def normalizePlacement (value fallback : String) : String :=
  match Informal.BrowserString.trim value |>.toLower with
  | "docked" => "docked"
  | "anchored" => "anchored"
  | _ => fallback

structure PanelBehavior where
  mode : String := "hover"
  placement : String := "anchored"
deriving Repr, BEq, Inhabited

def PanelBehavior.make (mode placement : String)
    (defaultMode : String := "hover") (defaultPlacement : String := "anchored") : PanelBehavior :=
  { mode := normalizeMode mode defaultMode
  , placement := normalizePlacement placement defaultPlacement }

def PanelBehavior.isHover (b : PanelBehavior) : Bool :=
  b.mode == "hover"

def PanelBehavior.isPinned (b : PanelBehavior) : Bool :=
  b.mode == "pinned"

def PanelBehavior.isAnchored (b : PanelBehavior) : Bool :=
  b.placement == "anchored"

def PanelBehavior.isDocked (b : PanelBehavior) : Bool :=
  b.placement == "docked"

/-- Pure state for the page's main + child inline preview popups. -/
structure InlinePopupState where
  mainOpen : Bool := false
  childOpen : Bool := false
  behavior : PanelBehavior := {}
  activePreviewKey : String := ""
  hideGeneration : Nat := 0
  childHideGeneration : Nat := 0
  hidePending : Bool := false
  childHidePending : Bool := false
deriving Repr, BEq, Inhabited

def InlinePopupState.cancelMainHide (s : InlinePopupState) : InlinePopupState :=
  { s with hideGeneration := s.hideGeneration + 1, hidePending := false }

def InlinePopupState.cancelChildHide (s : InlinePopupState) : InlinePopupState :=
  { s with childHideGeneration := s.childHideGeneration + 1, childHidePending := false }

def InlinePopupState.hideChild (s : InlinePopupState) : InlinePopupState :=
  { s.cancelChildHide with childOpen := false }

/-- Closing the main popup also closes its child. -/
def InlinePopupState.hideMain (s : InlinePopupState) : InlinePopupState :=
  { s.cancelMainHide.hideChild with mainOpen := false, behavior := {}, activePreviewKey := "" }

def InlinePopupState.commitMainShow (s : InlinePopupState) (previewKey : String) : InlinePopupState :=
  { s.cancelMainHide.hideChild with mainOpen := true, activePreviewKey := previewKey, behavior := {} }

def InlinePopupState.commitChildShow (s : InlinePopupState) : InlinePopupState :=
  { s.cancelMainHide.cancelChildHide with childOpen := true }

/-- Schedule a delayed hide for the main popup when in hover mode; returns `some gen` to pass to the timer,
or `none` if the popup should close immediately (non-hover mode). -/
def InlinePopupState.scheduleMainHide (s : InlinePopupState) : InlinePopupState × Option Nat :=
  let s := s.cancelMainHide
  if !s.behavior.isHover then
    (s.hideMain, none)
  else
    let gen := s.hideGeneration + 1
    ({ s with hideGeneration := gen, hidePending := true }, some gen)

def InlinePopupState.fireMainHide (s : InlinePopupState) (gen : Nat) : InlinePopupState × Bool :=
  if s.hidePending && s.hideGeneration == gen then
    (s.hideMain, true)
  else
    (s, false)

def InlinePopupState.scheduleChildHide (s : InlinePopupState) : InlinePopupState × Nat :=
  let gen := s.childHideGeneration + 1
  ({ s with childHideGeneration := gen, childHidePending := true }, gen)

def InlinePopupState.fireChildHide (s : InlinePopupState) (gen : Nat) : InlinePopupState × Bool :=
  if s.childHidePending && s.childHideGeneration == gen then
    (s.hideChild, true)
  else
    (s, false)

/-- Check whether a trigger leave event should be ignored based on pure popup state. -/
def InlinePopupState.shouldIgnoreMainTriggerLeave (s : InlinePopupState)
    (triggerKey : String) (triggerConnected childHoveredOrFocused panelHoveredOrFocused : Bool) : Bool :=
  !triggerConnected ||
  (!triggerKey.isEmpty && !s.activePreviewKey.isEmpty && triggerKey != s.activePreviewKey) ||
  childHoveredOrFocused ||
  panelHoveredOrFocused

/-- Pure state for a single relation popup (`uses`, `used by`, or `group`). -/
structure RelationPopupState where
  configuredMode : String := "pinned"
  isOpen : Bool := false
  pinned : Bool := false
  hideGeneration : Nat := 0
  hidePending : Bool := false
deriving Repr, BEq, Inhabited

def RelationPopupState.effectiveMode (s : RelationPopupState) : String :=
  if s.pinned then "pinned" else s.configuredMode

def RelationPopupState.cancelHide (s : RelationPopupState) : RelationPopupState :=
  { s with hideGeneration := s.hideGeneration + 1, hidePending := false }

/-- Open or pin a relation popup. Returns `(nextState, newlyOpened)`. -/
def RelationPopupState.openPopup (s : RelationPopupState) (pin : Bool) :
    RelationPopupState × Bool :=
  let s := s.cancelHide
  let s := if pin then { s with pinned := true } else s
  if s.isOpen then
    (s, false)
  else
    ({ s with isOpen := true }, true)

/-- Close a relation popup. Returns `(nextState, wasOpen)`. -/
def RelationPopupState.closePopup (s : RelationPopupState) : RelationPopupState × Bool :=
  ({ s.cancelHide with isOpen := false, pinned := false }, s.isOpen)

/-- Handle a click on the relation chip: toggles closed when already open and pinned, otherwise opens pinned. -/
def RelationPopupState.handleChipClick (s : RelationPopupState) :
    RelationPopupState × Bool × Bool :=
  if s.isOpen && s.pinned then
    let (s, wasOpen) := s.closePopup
    (s, false, wasOpen)
  else
    let (s, newlyOpened) := s.openPopup true
    (s, true, newlyOpened)

/-- Schedule a delayed hide if unpinned and pointer left the popup. Returns `some gen` when a timer should be armed. -/
def RelationPopupState.scheduleHide (s : RelationPopupState) (withinPopup : Bool) :
    RelationPopupState × Option Nat :=
  if s.pinned || withinPopup then
    (s, none)
  else
    let gen := s.hideGeneration + 1
    ({ s with hideGeneration := gen, hidePending := true }, some gen)

def RelationPopupState.fireHide (s : RelationPopupState) (gen : Nat) : RelationPopupState × Bool :=
  if s.hidePending && s.hideGeneration == gen then
    s.closePopup
  else
    (s, false)

end VersoBlueprint.Runtime.PopupState
