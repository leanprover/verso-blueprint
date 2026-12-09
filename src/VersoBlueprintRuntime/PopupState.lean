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

Every async-load cancellation token, hover hide-timer generation, pin/hover mode
transition, and child-popup lifecycle rule lives here with zero DOM or VIR
dependencies so all races are natively unit-tested in `lake test`.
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
  hostKind : String := ""
  activePreviewKey : String := ""
  showRequestToken : Nat := 0
  childShowRequestToken : Nat := 0
  hideGeneration : Nat := 0
  childHideGeneration : Nat := 0
  hidePending : Bool := false
  childHidePending : Bool := false
  updatingPanel : Bool := false
  ignoreNextPanelExit : Bool := false
deriving Repr, BEq, Inhabited

def InlinePopupState.cancelMainHide (s : InlinePopupState) : InlinePopupState :=
  { s with hideGeneration := s.hideGeneration + 1, hidePending := false }

def InlinePopupState.cancelChildHide (s : InlinePopupState) : InlinePopupState :=
  { s with childHideGeneration := s.childHideGeneration + 1, childHidePending := false }

def InlinePopupState.hideChild (s : InlinePopupState) : InlinePopupState :=
  let s := s.cancelChildHide
  { s with
    childOpen := false
    childShowRequestToken := s.childShowRequestToken + 1 }

/-- Hide the main inline popup and unconditionally cancel both main and child pending async loads. -/
def InlinePopupState.hideMain (s : InlinePopupState) : InlinePopupState :=
  let s := s.cancelMainHide.hideChild
  { s with
    mainOpen := false
    showRequestToken := s.showRequestToken + 1
    behavior := {}
    hostKind := ""
    activePreviewKey := ""
    updatingPanel := false
    ignoreNextPanelExit := false }

/-- Begin an async preview load for the main inline popup. Returns `(nextState, requestToken)`. -/
def InlinePopupState.beginMainShow (s : InlinePopupState) : InlinePopupState × Nat :=
  let token := s.showRequestToken + 1
  ({ s with showRequestToken := token }, token)

def InlinePopupState.isMainRequestCurrent (s : InlinePopupState) (token : Nat) : Bool :=
  s.showRequestToken == token

/-- Commit a resolved main-popup load if its token is still current. -/
def InlinePopupState.commitMainShow (s : InlinePopupState) (token : Nat)
    (previewKey hostKind : String) (behavior : PanelBehavior) (inPanel : Bool) :
    InlinePopupState × Bool :=
  if s.showRequestToken != token then
    (s, false)
  else
    let s := s.cancelMainHide
    let s := if inPanel then s else s.hideChild
    let s := { s with
      mainOpen := true
      activePreviewKey := previewKey
      hostKind
      behavior
      updatingPanel := inPanel
      ignoreNextPanelExit := if inPanel then true else s.ignoreNextPanelExit }
    (s, true)

def InlinePopupState.finishPanelUpdate (s : InlinePopupState) : InlinePopupState :=
  { s with updatingPanel := false }

/-- Begin an async preview load for the child inline popup. Returns `(nextState, requestToken)`. -/
def InlinePopupState.beginChildShow (s : InlinePopupState) : InlinePopupState × Nat :=
  let token := s.childShowRequestToken + 1
  ({ s with childShowRequestToken := token }, token)

def InlinePopupState.isChildRequestCurrent (s : InlinePopupState) (token : Nat) : Bool :=
  s.childShowRequestToken == token

def InlinePopupState.commitChildShow (s : InlinePopupState) (token : Nat) :
    InlinePopupState × Bool :=
  if s.childShowRequestToken != token then
    (s, false)
  else
    let s := s.cancelMainHide.cancelChildHide
    ({ s with childOpen := true }, true)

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

/-- Check whether a main-panel leave event should be ignored, consuming `ignoreNextPanelExit` if set. -/
def InlinePopupState.handleMainPanelLeave (s : InlinePopupState)
    (childHoveredOrFocused pointerWithin panelHoveredOrFocused : Bool) : InlinePopupState × Bool :=
  if s.updatingPanel then
    (s, true)
  else if s.ignoreNextPanelExit then
    ({ s with ignoreNextPanelExit := false }, true)
  else if childHoveredOrFocused || pointerWithin || panelHoveredOrFocused then
    (s, true)
  else
    (s, false)

/-- Pure state for a single relation popup (`uses`, `used by`, or `group`). -/
structure RelationPopupState where
  configuredMode : String := "pinned"
  isOpen : Bool := false
  pinned : Bool := false
  requestToken : Nat := 0
  hideGeneration : Nat := 0
  hidePending : Bool := false
  activeRowIndex : Option Nat := none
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

/-- Close a relation popup. Always bumps `requestToken` (even if already hidden) so any in-flight
preview fetch for this popup is cancelled. Returns `(nextState, wasOpen)`. -/
def RelationPopupState.closePopup (s : RelationPopupState) : RelationPopupState × Bool :=
  let wasOpen := s.isOpen
  let s := s.cancelHide
  ({ s with
    isOpen := false
    pinned := false
    requestToken := s.requestToken + 1 }, wasOpen)

/-- Handle a click on the relation chip: toggles closed when already open and pinned, otherwise opens pinned. -/
def RelationPopupState.handleChipClick (s : RelationPopupState) :
    RelationPopupState × Bool × Bool :=
  if s.isOpen && s.pinned then
    let (s, wasOpen) := s.closePopup
    (s, false, wasOpen)
  else
    let (s, newlyOpened) := s.openPopup true
    (s, true, newlyOpened)

/-- Begin an async preview fetch for a row. Returns `(nextState, token)`. -/
def RelationPopupState.beginRowActivation (s : RelationPopupState) (rowIndex : Nat) :
    RelationPopupState × Nat :=
  let token := s.requestToken + 1
  ({ s with requestToken := token, activeRowIndex := some rowIndex }, token)

def RelationPopupState.shouldRenderRow (s : RelationPopupState) (token : Nat) : Bool :=
  s.isOpen && s.requestToken == token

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
