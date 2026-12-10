/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module
public import Init
import Lean.Elab.GuardMsgs

namespace VersoBlueprintTests.Verification.AxiomPolicyFixtures

/-- warning: declaration uses `sorry` -/
#guard_msgs in
public theorem usesSorry : True := by sorry

end VersoBlueprintTests.Verification.AxiomPolicyFixtures
