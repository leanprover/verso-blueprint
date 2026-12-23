/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

-- Independent non-module sibling chapter (does NOT import `Chapter.lean`) that
-- references the same declarations (`Nat.add_assoc`, `UndocStruct`, `docNatThm`)
-- as `module` `Chapter.lean`, verifying that plain-chapter snippet caching and
-- deferred `module`-chapter snippet capture coexist with zero conflicts.
import Verso
import VersoManual
import VersoBlueprint
import VersoBlueprintTests.ModuleUserBlueprint.Formalization

open Verso.Genre
open Verso.Genre.Manual
open Informal
open Verso.VersoBlueprintTests.ModuleUserBlueprint.Formalization

namespace Verso.VersoBlueprintTests.ModuleUserBlueprint.PlainSiblingChapter

#docs (Manual) plainSiblingDoc "Plain Non-Module Sibling Chapter" :=
:::::::
:::theorem "mod.user.sibling_core" (lean := "Nat.add_assoc")
Non-module sibling reference to `Nat.add_assoc`.
:::

:::definition "mod.user.sibling_undoc_struct" (lean := "UndocStruct")
Non-module sibling reference to undocumented exposed structure `UndocStruct`.
:::

:::theorem "mod.user.sibling_doc_nat" (lean := "docNatThm")
Non-module sibling reference to documented `docNatThm`.
:::
:::::::

end Verso.VersoBlueprintTests.ModuleUserBlueprint.PlainSiblingChapter
