/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Lib.BrowserString

public section

/-!
Pure preview behavior and relation popup transitions.
The page scope owns timers. Each surface owns its content requests.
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

/-- Focus in a panel protects its contents, including during text selection.
An explicit activation has the same priority while its trigger retains focus.
Merely passing through a trigger on Tab does not pin it. -/
def ownsInlineFocus (panelFocused activating triggerFocused : Bool) : Bool :=
  panelFocused || (activating && triggerFocused)

/-- Closing or replacing the main panel also removes its child. A focused
parent may still open a child. Explicit activation bypasses this passive rule. -/
def protectsInlineSelection (child mainOwned childOwned : Bool) : Bool :=
  childOwned || (!child && mainOwned)

/-- Pure state for a single relation popup (`uses`, `used by`, or `group`). -/
structure RelationPopupState where
  isOpen : Bool := false
  pinned : Bool := false
deriving Repr, BEq, Inhabited

def RelationPopupState.effectiveMode (s : RelationPopupState) (configuredMode : String) : String :=
  if s.pinned then "pinned" else configuredMode

/-- Open or pin a relation popup. Returns `(nextState, newlyOpened)`. -/
def RelationPopupState.openPopup (s : RelationPopupState) (pin : Bool) :
    RelationPopupState × Bool :=
  let s := if pin then { s with pinned := true } else s
  if s.isOpen then
    (s, false)
  else
    ({ s with isOpen := true }, true)

/-- Close a relation popup. Returns `(nextState, wasOpen)`. -/
def RelationPopupState.closePopup (s : RelationPopupState) : RelationPopupState × Bool :=
  ({ s with isOpen := false, pinned := false }, s.isOpen)

/-- A click pins a hovered panel. A second click closes it. -/
def RelationPopupState.shouldCloseOnClick (s : RelationPopupState) : Bool :=
  s.isOpen && s.pinned

def RelationPopupState.shouldScheduleHide (s : RelationPopupState) (within : Bool) : Bool :=
  s.isOpen && !s.pinned && !within

end VersoBlueprint.Runtime.PopupState
