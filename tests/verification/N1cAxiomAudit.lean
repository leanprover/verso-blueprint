/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprintTests.BlueprintN1cKernelLaws
import VersoBlueprintTests.BlueprintValidationLaws.AxiomPolicy

run_cmd VersoBlueprintTests.Verification.AxiomPolicy.auditModules #[
  `VersoBlueprintTests.BlueprintN1cKernelLaws]
