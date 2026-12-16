/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprintTests.BlueprintImportedContributions.Statement

open Verso.Genre Manual
open Informal

@[blueprint "zero_add"]
theorem widgetZeroAdd (n : Nat) : 0 + n = n := Nat.zero_add n

#doc (Manual) "Widget chapter" =>

:::theorem "zero_add"
Adding zero on the left preserves a natural number.
:::

:::definition "gcd" (lean := "Nat.gcd") (leanDocstring := "Nat.gcd")
:::

:::theorem "importedPlaceholder"
:::

{include 0 VersoBlueprintTests.BlueprintImportedContributions.Statement}
