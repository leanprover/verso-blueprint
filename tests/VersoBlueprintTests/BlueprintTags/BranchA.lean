/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintTags.Shared

open Verso.Genre
open Verso.Genre.Manual
open Informal

set_option doc.verso true

namespace Verso.VersoBlueprintTests.BlueprintTags.BranchA

#docs (Manual) branchADoc "Tag Branch A" :=
:::::::
:::theorem "tags.branchA" (tags := "shared-diamond")
First sibling chapter referencing the shared tag.
:::
:::::::

end Verso.VersoBlueprintTests.BlueprintTags.BranchA
