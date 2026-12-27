/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint

public section

namespace Verso.VersoBlueprintTests.ModuleUserBlueprint.Formalization

/-- Non-exposed helper definition used across a module boundary. -/
@[blueprint "mod.user.def"]
def hiddenDef (n : Nat) : Nat := n + 1

/-- Exposed definition available with its body in exported module interfaces. -/
@[expose, blueprint "mod.user.exposed_def"]
def exposedDef (n : Nat) : Nat := n + 2

private theorem privateHelper (n : Nat) : hiddenDef n = n + 1 := rfl

-- `#blueprint_build default` must keep `default` non-reserved in `module` importers.
private def defaultKeywordCheck : Nat := (default : Nat)

/-- Proved theorem depending on a private helper and a non-exposed definition. -/
@[blueprint "mod.user.proved" (autoDeps := true)]
theorem provedThm (n : Nat) : hiddenDef n = n + 1 :=
  privateHelper n

/-- Theorem with an intentional direct `sorry`. -/
@[blueprint "mod.user.sorry"]
theorem sorryThm : True := by
  sorry

/-- Theorem depending transitively on `sorryThm` with automatic dependencies. -/
@[blueprint "mod.user.dep_sorry" (autoDeps := true)]
theorem depSorryThm : True :=
  sorryThm

/-- Genuine axiom declared in a `module` formalization. -/
axiom userAxiom : True

/-- Compiled docstring on an unattributed declaration in a `module` formalization. -/
def documentedForAdoption (n : Nat) : Nat := n + 3

structure UndocStruct where
  val : Nat

/-- Documented theorem whose signature references imported constants (`Nat`, `+`, `=`). -/
@[blueprint "mod.user.doc_nat"]
theorem docNatThm (n m : Nat) : n + m = m + n :=
  Nat.add_comm n m

end Verso.VersoBlueprintTests.ModuleUserBlueprint.Formalization
