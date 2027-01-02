/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Verso
public import VersoManual
public import VersoBlueprint
public import VersoBlueprintTests.ModuleUserBlueprint.Formalization

open Verso.Genre
open Verso.Genre.Manual
open Informal
open Verso.VersoBlueprintTests.ModuleUserBlueprint.Formalization

#doc (Manual) "Module User Blueprint Chapter" =>

:::theorem "mod.user.ext_proved" (lean := "provedThm") (autoDeps := true)
Links to a theorem compiled in an imported `module` formalization.
:::

:::foreign_source "mod.user.ext_proved" (language := "isabelle") (origin := "isabelle2025_2") (definition := "HOL.if_True") (extraLines := 1)
Companion external Isabelle/HOL source reference inside a `module` chapter.
:::

:::theorem "mod.user.ext_core" (lean := "Nat.add_assoc")
Links to a Lean core theorem from a `module` chapter.
:::

:::theorem "mod.user.axiom" (lean := "userAxiom")
Links to a genuine axiom declared in a `module` formalization.
:::

:::theorem "mod.user.inline_proved"
Inline Lean theorem inside a `module` chapter using `simp` (which introduces
hidden-body `Init` lemmas such as `of_eq_true`).
:::

```lean "mod.user.inline_proved"
theorem moduleInlineProved (n : Nat) : n + 0 = n := by
  simp
```

:::theorem "mod.user.inline_multi"
Node with two separate inline Lean code blocks, the second defining a theorem by `simp`.
:::

```lean "mod.user.inline_multi"
def moduleInlineHelper (n : Nat) : Nat := n + 0
```

```lean "mod.user.inline_multi"
theorem moduleInlineSecondBlock (n : Nat) :
    moduleInlineHelper n = n := by
  simp [moduleInlineHelper]
```

:::theorem "mod.user.inline_sorry"
Inline Lean theorem inside a `module` chapter with an intentional `sorry`.
:::

```lean "mod.user.inline_sorry"
theorem moduleInlineSorry : True := by
  sorry
```

:::theorem "mod.user.inline_dep_sorry"
Inline Lean theorem inside a `module` chapter depending indirectly on `sorryThm`.
:::

```lean "mod.user.inline_dep_sorry"
theorem moduleInlineDepSorry : True :=
  sorryThm
```

:::definition "mod.user.undoc_struct" (lean := "UndocStruct")
Links to an undocumented exposed structure from a `module` chapter.
:::

:::definition "mod.user.adopted" (lean := "documentedForAdoption") (leanDocstring := "Verso.VersoBlueprintTests.ModuleUserBlueprint.Formalization.documentedForAdoption")
:::

```InlineLean.lean
example (n : Nat) :
    hiddenDef n = n + 1 ∧ n + 0 = n :=
  ⟨provedThm n, by simp⟩
```

Inline role probes: {InlineLean.lean}`provedThm`, {InlineLean.lean}`Nat`, {InlineLean.name}`provedThm`, and {InlineLean.name}`Nat`.
