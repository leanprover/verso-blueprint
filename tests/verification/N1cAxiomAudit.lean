/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprintTests.BlueprintN1cKernelLaws

#print axioms N1cReferenceKernel.originNonInterference
#print axioms N1cReferenceKernel.orderIndependence
#print axioms N1cReferenceKernel.structuralLadderSeparation
#print axioms N1cReferenceKernel.reviewFreshnessAndKernelIsolation
#print axioms N1cReferenceKernel.actionabilitySoundness
#print axioms N1cReferenceKernel.stubNonLeakage

open Lean Elab Command in
run_cmd do
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for theoremName in #[
      ``N1cReferenceKernel.originNonInterference,
      ``N1cReferenceKernel.orderIndependence,
      ``N1cReferenceKernel.structuralLadderSeparation,
      ``N1cReferenceKernel.reviewFreshnessAndKernelIsolation,
      ``N1cReferenceKernel.actionabilitySoundness,
      ``N1cReferenceKernel.stubNonLeakage] do
    let axioms ← collectAxioms theoremName
    let unexpected := axioms.filter (!allowed.contains ·)
    unless unexpected.isEmpty do
      throwError "{theoremName} depends on unexpected axioms: {unexpected}"
