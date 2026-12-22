/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint
import VersoRosetta

namespace IsabelleBlueprint

open Verso Verso.Genre.Manual Informal VersoRosetta

/-- Native Lean realization living alongside Isabelle/HOL realizations. -/
def leanStep (n : Nat) : Nat := n + 1

theorem leanStep_eq (n : Nat) : leanStep n = Nat.succ n := rfl

theorem leanConditionalTrue {α : Type} (x y : α) : (if True then x else y) = x := rfl

set_option doc.verso true
set_option verso.blueprint.project "IsabelleBlueprint"

#docs (Genre.Manual) manual "Isabelle/HOL Blueprint Example" :=
:::::::
A Blueprint showing native Lean declarations alongside Isabelle/HOL code panels
and inline fact/term references checked by Isabelle's PIDE server via Rosetta.

:::definition "isabelle.arith.step" (lean := "IsabelleBlueprint.leanStep")
The successor step function on natural numbers, realized in both Lean and
Isabelle/HOL.
:::

```isabelle "isabelle.arith.step" (context := "isabelle") (key := "step-def")
definition rosetta_step :: "nat ⇒ nat" where
  "rosetta_step n = Suc n"
datatype rosetta_tag = RosettaTag nat
lemma (* 😀
    multiline comment *) rosetta_identity: "rosetta_step x = Suc x"
  by (simp add: rosetta_step_def)
lemma rosetta_all: "(\<forall>q::'a. q = q) ∧ (∀z::nat. z = z)"
  by simp
```

:::theorem "isabelle.arith.identity" (uses := "isabelle.arith.step") (lean := "IsabelleBlueprint.leanStep_eq")
The local Isabelle fact {lspRef "local-id" (context := "isabelle")}[`rosetta_identity`]
matches the Lean theorem, using the imported HOL fact
{lspRef "hol-if-true" (context := "isabelle")}[`HOL.if_True`]
and the HOL successor constructor
{lspRef "nat-suc" (context := "isabelle-terms")}[`Suc`].
:::

:::proof "isabelle.arith.identity"
Both realizations unfold the step definition to successor.
:::

```isabelle "isabelle.arith.identity" (role := "proof") (context := "isabelle") (key := "step-cor")
lemma rosetta_step_two: "rosetta_step (rosetta_step x) = Suc (Suc x)"
  by (simp add: rosetta_identity)
```

:::theorem "isabelle.conditional.true" (lean := "IsabelleBlueprint.leanConditionalTrue")
Conditional simplification in Lean alongside the imported Isabelle/HOL library
definition `HOL.if_True`.
:::

:::foreign_source "isabelle.conditional.true" (language := "isabelle") (origin := "isabelle2025_2") (context := "isabelle") (definition := "HOL.if_True") (extraLines := 1) (key := "hol-if-true-excerpt")
External Isabelle/HOL theorem excerpted directly from `HOL.thy`.
:::
:::::::

def documentPart : Verso.Doc.Part Verso.Genre.Manual := manual.toPart

end IsabelleBlueprint
