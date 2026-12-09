/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint

namespace PolicyDependencyOwner

set_option verso.blueprint.project "PolicyProject"

@[blueprint "policy-import-target" (docstring := false)]
theorem original : True := True.intro

@[blueprint "policy-import-consumer" (docstring := false) (autoDeps := true)]
theorem consumer : True := original

end PolicyDependencyOwner
