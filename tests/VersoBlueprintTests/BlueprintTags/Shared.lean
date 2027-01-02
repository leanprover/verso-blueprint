/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint
import VersoManual

open Verso.Genre
open Verso.Genre.Manual
open Informal

set_option doc.verso true

namespace Verso.VersoBlueprintTests.BlueprintTags.Shared

#docs (Manual) sharedTagsDoc "Shared Declared Tags" :=
:::::::
:::tag "shared-diamond"
Shared across sibling chapters through one declaring module.
:::

:::tag "unused-declared"
Declared tag intentionally referenced by zero nodes.
:::
:::::::

end Verso.VersoBlueprintTests.BlueprintTags.Shared
