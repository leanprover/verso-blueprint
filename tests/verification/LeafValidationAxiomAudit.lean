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

-- Explicit public theorem/specification inventory; generated instances are checked
-- transitively when used by these endpoints. Keep the reviewed count in sync.
private def leafValidationTargets : Array Lean.Name := #[
  ``Informal.QSortLaws.qsort_perm,
  ``Informal.Realizations.mem_canonical,
  ``Informal.Realizations.canonical_eq_empty_iff,
  ``Informal.Realizations.Realization.declaration?_eq_some_iff,
  ``Informal.Realizations.Realization.declaration?_member,
  ``Informal.Realizations.Realization.declaration?_unique,
  ``Informal.Realizations.Realization.attachDeclarationRequirement?_fields,
  ``Informal.Realizations.Realization.attachDeclarationRequirement?_singleton,
  ``Informal.Validation.Observation.Satisfies,
  ``Informal.Validation.Evidence.Fits,
  ``Informal.Validation.Evidence.mismatch?_eq_none_iff,
  ``Informal.Validation.Evidence.accepted_requirement,
  ``Informal.Validation.Evidence.accepted_binding,
  ``Informal.Validation.Evidence.rejects_changed_binding,
  ``Informal.Validation.Evidence.accepted_proof,
  ``Informal.Validation.Evidence.accepted_review,
  ``Informal.Validation.Evidence.accepted_proves,
  ``Informal.Validation.Evidence.accepted_native_check,
  ``Informal.Validation.Evidence.mismatch?_prerequisites,
  ``Informal.Validation.NativeLean.roleSpec?_eq,
  ``Informal.Validation.NativeLean.isNativeRole_iff,
  ``Informal.Validation.NativeLean.roleSpec?_guard,
  ``Informal.Validation.NativeLean.isNativeValidator_eq,
  ``Informal.Validation.NativeLean.roleForAxis_nativeRole,
  ``Informal.Validation.NativeLean.roleForAxis_implementation_iff,
  ``Informal.Validation.NativeLean.roleForAxis_proof_iff,
  ``Informal.Validation.NativeLean.roleForAxis_statement_iff,
  ``Informal.Validation.NativeLean.roleOwnsAxis_iff,
  ``Informal.Validation.NativeLean.classifyDeclarationKind_unknown,
  ``Informal.Validation.NativeLean.rolesForDeclarationKind_proof,
  ``Informal.Validation.NativeLean.rolesForDeclarationKind_axiom,
  ``Informal.Validation.NativeLean.classifyDeclarationKind_proposition_definition,
  ``Informal.Validation.NativeLean.rolesForDeclarationKind_proposition_definition,
  ``Informal.Validation.NativeLean.rolesForDeclarationKind_unknown,
  ``Informal.Validation.NativeLean.CheckedDeclaration.proposition_definition_not_passed,
  ``Informal.Validation.NativeLean.rolesForDeclarationKind_implementation,
  ``Informal.Validation.NativeLean.CheckedDeclaration.ofClassification_roles,
  ``Informal.Validation.NativeLean.CheckedDeclaration.ofClassification_proof_roles,
  ``Informal.Validation.NativeLean.CheckedDeclaration.ofClassification_unknown,
  ``Informal.Validation.NativeLean.CheckedDeclaration.ofClassification_identity,
  ``Informal.Validation.NativeLean.CheckedDeclaration.observation_identity,
  ``Informal.Validation.NativeLean.CheckedDeclaration.ofClassification_rolesAgree,
  ``Informal.Validation.NativeLean.CheckedDeclaration.unclassified_observations,
  ``Informal.Validation.NativeLean.CheckedDeclaration.rolesAgree_iff_classification,
  ``Informal.Validation.NativeLean.CheckedDeclaration.rolesAgree_nativeRole,
  ``Informal.Validation.NativeLean.CheckedDeclaration.rolesAgree_iff_classifier
]

run_cmd VersoBlueprintTests.Verification.AxiomPolicy.audit leafValidationTargets 46
