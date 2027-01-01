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

namespace Verso.VersoBlueprintTests.BlueprintTags.BranchB

#docs (Manual) branchBDoc "Tag Branch B" :=
:::::::
:::theorem "tags.branchB" (tags := "SHARED-DIAMOND")
Second sibling chapter referencing the shared tag with uppercase spelling.
:::
:::::::

end Verso.VersoBlueprintTests.BlueprintTags.BranchB
