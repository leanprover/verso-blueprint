/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import Lean

/-! Compact progress for generated sites. The selection rules live in Completion. -/

namespace Informal.Realizations.Assessment.Completion

open Lean

/-- Count a shared request once per selection. An empty selection gives no verdict. -/
structure Counts where
  satisfied : Nat := 0
  total : Nat := 0
  deriving Repr, Inhabited, BEq, ToJson

def Counts.assessed (c : Counts) : Bool := c.total != 0

def Counts.complete (c : Counts) : Bool := c.assessed && c.satisfied == c.total

def Counts.add (c : Counts) (done : Bool) : Counts :=
  { total := c.total + 1, satisfied := c.satisfied + if done then 1 else 0 }

def Counts.state (c : Counts) : String :=
  if !c.assessed then "unassessed" else if c.complete then "complete" else "incomplete"

instance : FromJson Counts where
  fromJson? json := do
    let satisfied ← json.getObjValAs? Nat "satisfied"
    let total ← json.getObjValAs? Nat "total"
    if satisfied > total then throw "Completion count exceeds total"
    return { satisfied, total }

/-- All requests in the admitted blueprint, including work outside site pages. -/
structure Progress where
  blueprint : Counts
  nodes : Counts
  unassessedNodes : Nat
  deriving Repr, Inhabited, BEq, ToJson, FromJson

end Informal.Realizations.Assessment.Completion
