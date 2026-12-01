/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

-- Enforce the same reviewed kernel-dependency policy as the validation proofs.
import VersoBlueprint.NodeAssembly.Laws
import VersoBlueprint.NodeAssembly.MembershipLaws
import VersoBlueprint.ExternalRef.Laws
import VersoBlueprint.ExternalRef.FoldLaws
import VersoBlueprint.Node.MembershipLaws

import VersoBlueprintTests.BlueprintValidationLaws.AxiomPolicy

private def assemblyAxiomTargets : Array Lean.Name := #[
  ``Informal.Contributions.collectorLaws,
  ``Informal.Contributions.resolverLaws,
  ``Informal.Contributions.resolve_collect,
  ``Informal.Contributions.independentAssociations,
  ``Informal.NodeAssembly.referenceNameErrors_isEmpty_iff,
  ``Informal.NodeAssembly.referenceNameErrors_eq_empty_iff,
  ``Informal.NodeAssembly.admissionErrors_isEmpty_iff,
  ``Informal.NodeAssembly.assemble_ok_stableReferences,
  ``Informal.NodeAssembly.assemble_ok_admissionErrors,
  ``Informal.NodeAssembly.assemble_ok_resolve,
  ``Informal.NodeAssembly.assemble_ok_sourceDestinations,
  ``Informal.NodeAssembly.assemble_success_iff,
  ``Informal.NodeAssembly.assemble_ok_priority,
  ``Informal.NodeAssembly.assemble_ok_priority_none_iff,
  ``Informal.NodeAssembly.assemble_ok_priority_some_iff,
  ``Informal.NodeAssembly.assemble_ok_supports,
  ``Informal.NodeAssembly.assemble_ok_sources,
  ``Informal.NodeAssembly.assemble_ok_nativeAssociations,
  ``Informal.NodeAssembly.assemble_ok_nativeAssociations_membership,
  ``Informal.NodeAssembly.assemble_ok_hasAttributeAssociations,
  ``Informal.NodeAssembly.assemble_ok_leanDecls_sources,
  ``Informal.NodeAssembly.assemble_ok_missingAssociation_mem,
  ``Informal.Data.ExternalRef.mergeSnapshots_canonical_union,
  ``Informal.Data.ExternalRef.mergeSnapshots_normalized,
  ``Informal.Data.ExternalRef.mergeSnapshots_canonical_nodup,
  ``Informal.Data.ExternalRef.mergeSnapshots_present_iff,
  ``Informal.Data.ExternalRef.mergeSnapshots_ref_present_iff,
  ``Informal.Data.ExternalRef.mergeSnapshots_normalized_fixed,
  ``Informal.Data.ExternalRef.mergeSnapshots_fold_normalized,
  ``Informal.Data.ExternalRef.mergeSnapshots_fold_membership,
  ``Informal.Data.ExternalRef.mergeSnapshots_fold_canonical_nodup,
  ``Informal.Data.NodeInventory.mem_leanDecls,
  ``Informal.Data.NodeInventory.associatedExternalRefs_fixed
  ]

run_cmd VersoBlueprintTests.Verification.AxiomPolicy.audit assemblyAxiomTargets 33
