/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Contributions.Laws
import VersoBlueprint.NodeAssembly.Laws
import VersoBlueprint.NodeAssembly.MembershipLaws
import VersoBlueprint.ExternalRef.Laws
import VersoBlueprint.ExternalRef.FoldLaws
import VersoBlueprint.Node.MembershipLaws
import VersoBlueprint.Realizations.CaptureLaws
import VersoBlueprint.SorryAnalysis
import VersoBlueprint.Util.NameMapLaws
import VersoBlueprint.Util.QSortLaws
import VersoBlueprintTests.BlueprintValidationLaws.AxiomPolicy

run_cmd VersoBlueprintTests.Verification.AxiomPolicy.auditModules #[
  `VersoBlueprint.Contributions.Laws,
  `VersoBlueprint.NodeAssembly.Laws,
  `VersoBlueprint.NodeAssembly.MembershipLaws,
  `VersoBlueprint.ExternalRef.Laws,
  `VersoBlueprint.ExternalRef.FoldLaws,
  `VersoBlueprint.Node.MembershipLaws,
  `VersoBlueprint.Realizations.CaptureLaws,
  `VersoBlueprint.SorryAnalysis,
  `VersoBlueprint.Util.NameMapLaws,
  `VersoBlueprint.Util.QSortLaws]
