/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Util.QSortLaws
import VersoBlueprint.Realizations.Laws
import VersoBlueprint.Realizations.DeclarationSelectionLaws
import VersoBlueprint.Validation.Laws
import VersoBlueprint.Validation.NativeLaws
import VersoBlueprintTests.BlueprintValidationLaws.AxiomPolicy

run_cmd VersoBlueprintTests.Verification.AxiomPolicy.auditModules #[
  `VersoBlueprint.Util.QSortLaws,
  `VersoBlueprint.Realizations.Laws,
  `VersoBlueprint.Realizations.DeclarationSelectionLaws,
  `VersoBlueprint.Validation.Laws,
  `VersoBlueprint.Validation.NativeLaws]
