/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Realizations.Authoring
import VersoBlueprint.Realizations.Assessment
import VersoBlueprint.Attribute
import VersoBlueprintTests.BlueprintRealizationSemantics.Runtime

open Lean Elab Command Informal Realizations Validation Translations

namespace FIRSemanticFixture

def node : Name := Name.mkSimple "fir.semanticWitness"
def leanKey : RealizationBase := ⟨node, `firSemanticFixture, `lean⟩
def leanStatementKey : RealizationKey := leanKey.keyFor `statement
def leanProofKey : RealizationKey := leanKey.keyFor `proof
def proseKey : RealizationKey := (⟨node, `firSemanticFixture, `docstring, `statement⟩ : RealizationKey)
def nativeObject : ObjectKey := ⟨⟨some `lean, `firSemanticFixture⟩, "FIRSemanticFixture.semanticWitness"⟩
def proofKey : RequirementKey := .named (.declaration leanProofKey nativeObject) `proof
def correspondence : TranslationKey := .authored `firSemanticFixture `runtimeCorrespondence
def subjectReview : RequirementKey := .named (.claim ⟨correspondence, `subject⟩) `review
def closureReview : RequirementKey := .named (.claim ⟨correspondence, `closure⟩) `review

run_cmd liftCoreM <| Realizations.Authoring.configureProject `firSemanticFixture

/-- The native runtime statement is reflexive under the selected runtime semantics. -/
@[blueprint "fir.semanticWitness"]
theorem semanticWitness : RefinedReturnPost :=
  (fun (_ : True) => Eq.refl runtimeMode) runtimeFact

run_cmd liftCoreM <| Realizations.Authoring.stage `correspondence {
  translations := #[{
    key := correspondence
    source := #[{ realization := proseKey }]
    target := #[{ realization := leanStatementKey }]
    required := #[proofKey] }]
  claims := #[
    { key := ⟨correspondence, `subject⟩, interpretation := "The selected runtime semantics match the prose"
      required := #[subjectReview] },
    { key := ⟨correspondence, `closure⟩, interpretation := "The selected runtime account retains required obligations"
      required := #[closureReview] }]
  requirements := #[
    { key := subjectReview, expected := .review `runtimeMeaning `MockReviewer, prerequisites := #[proofKey] },
    { key := closureReview, expected := .review `runtimeMeaning `MockReviewer, coverage := .dependencyClosure
      prerequisites := #[proofKey] }] }

end FIRSemanticFixture
