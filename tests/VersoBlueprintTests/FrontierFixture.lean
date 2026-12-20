/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Realizations.Completion

namespace Verso.VersoBlueprintTests

open Lean Informal.Frontier

-- Only tests construct synthetic saved sites without assessing a project.
-- Exercise the same decoding boundary as a site read.
deriving instance ToJson for Informal.Frontier.Work

def fixtureSnapshot (work : Work) (base : Snapshot := default) : Snapshot :=
  match fromJson? ((toJson base).mergeObj (toJson work)) with
  | .ok snapshot => snapshot
  | .error err => panic! err

end Verso.VersoBlueprintTests
