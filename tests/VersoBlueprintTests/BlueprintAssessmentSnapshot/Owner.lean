/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint
import VersoBlueprint.Realizations.Authoring
import VersoManual

open Lean Elab Command Informal
open Realizations Validation Translations
open Verso Genre Manual

namespace BlueprintAssessmentSnapshot

def project : Name := `assessmentSnapshot
def label : Name := Name.mkSimple "assessment.statementProof"
def mutualSelectedLabel : Name := Name.mkSimple "assessment.mutualSelected"
def mutualSiblingLabel : Name := Name.mkSimple "assessment.mutualSibling"
def proofValueLabel : Name := Name.mkSimple "assessment.proofValue"
def leanBase : RealizationBase := ⟨label, `assessmentSnapshot, `lean⟩
def statement : RealizationKey := leanBase.keyFor `statement
def nativeProof : RealizationKey := leanBase.keyFor `proof
def mutualSelectedStatement : RealizationKey :=
  (⟨mutualSelectedLabel, `assessmentSnapshot, `lean, `statement⟩ : RealizationKey)
def mutualSiblingStatement : RealizationKey :=
  (⟨mutualSiblingLabel, `assessmentSnapshot, `lean, `statement⟩ : RealizationKey)
def proofValueStatement : RealizationKey :=
  (⟨proofValueLabel, `assessmentSnapshot, `lean, `statement⟩ : RealizationKey)
def proofValueProof : RealizationKey :=
  (⟨proofValueLabel, `assessmentSnapshot, `lean, `proof⟩ : RealizationKey)
def prose : RealizationKey := (⟨label, `assessmentSnapshot, `verso, `statement⟩ : RealizationKey)
def versoProof : RealizationKey := (⟨label, `assessmentSnapshot, `verso, `proof⟩ : RealizationKey)
def nativeObject : ObjectKey := ⟨⟨some `lean, project⟩,
  "BlueprintAssessmentSnapshot.witness"⟩
def mutualSelectedObject : ObjectKey := ⟨⟨some `lean, project⟩,
  "BlueprintAssessmentSnapshot.mutualSelected"⟩
def mutualSiblingObject : ObjectKey := ⟨⟨some `lean, project⟩,
  "BlueprintAssessmentSnapshot.mutualSibling"⟩
def proofValueObject : ObjectKey := ⟨⟨some `lean, project⟩,
  "BlueprintAssessmentSnapshot.proofValue"⟩
def statementCheck : RequirementKey := .named (.declaration statement nativeObject) `statement
def proofCheck : RequirementKey := .named (.declaration nativeProof nativeObject) `proof
def proofValueStatementCheck : RequirementKey := .named (.declaration proofValueStatement proofValueObject) `statement
def proofValueProofCheck : RequirementKey := .named (.declaration proofValueProof proofValueObject) `proof
def customNativeLabel : Name := Name.mkSimple "assessment.customBase"
def customBase : RealizationBase := ⟨customNativeLabel, `customNative, `lean⟩
def customBaseStatement : RealizationKey := customBase.keyFor `statement
def customBaseProof : RealizationKey := customBase.keyFor `proof
def customWitnessObject : ObjectKey := ⟨⟨some `lean, project⟩,
  "BlueprintAssessmentSnapshot.customWitness"⟩
def customWitnessStatementCheck : RequirementKey :=
  .named (.declaration customBaseStatement customWitnessObject) `statement
def customWitnessProofCheck : RequirementKey :=
  .named (.declaration customBaseProof customWitnessObject) `proof
def customDependentLabel : Name := Name.mkSimple "assessment.customDependent"
def customDependentBase : RealizationBase := ⟨customDependentLabel, `assessmentSnapshot, `lean⟩
def customDependentStatement : RealizationKey := customDependentBase.keyFor `statement
def customDependentProof : RealizationKey := customDependentBase.keyFor `proof
def customDependentObject : ObjectKey := ⟨⟨some `lean, project⟩,
  "BlueprintAssessmentSnapshot.customDependent"⟩
def customDependentStatementCheck : RequirementKey :=
  .named (.declaration customDependentStatement customDependentObject) `statement
def customDependentProofCheck : RequirementKey :=
  .named (.declaration customDependentProof customDependentObject) `proof
def mainDependentLabel : Name := Name.mkSimple "assessment.mainDependent"
def mainDependentBase : RealizationBase := ⟨mainDependentLabel, `assessmentSnapshot, `lean⟩
def mainDependentStatement : RealizationKey := mainDependentBase.keyFor `statement
def mainDependentProof : RealizationKey := mainDependentBase.keyFor `proof
def mainDependentObject : ObjectKey := ⟨⟨some `lean, project⟩,
  "BlueprintAssessmentSnapshot.mainDependent"⟩
def mainDependentStatementCheck : RequirementKey :=
  .named (.declaration mainDependentStatement mainDependentObject) `statement
def mainDependentProofCheck : RequirementKey :=
  .named (.declaration mainDependentProof mainDependentObject) `proof
def unfinishedAlternativeBase : RealizationBase := ⟨label, `authoredAlternative, `rocq⟩
def unfinishedAlternativeProof : RealizationKey := unfinishedAlternativeBase.keyFor `proof
def unfinishedAlternativeDocument : DocumentKey :=
  ⟨Context.forSystem `rocq project, "tests/fixtures/realizations/rocq/Flag.v"⟩
def unfinishedAlternativeCheck : RequirementKey :=
  .named (.realization unfinishedAlternativeProof) `localCheck
def unfinishedAlternative : Realization := {
  key := unfinishedAlternativeProof
  context := unfinishedAlternativeDocument.context

  body := .materialized #[] #[unfinishedAlternativeDocument]
  required := #[unfinishedAlternativeCheck] }
def unfinishedAlternativeRequirement : Requirement := {
  key := unfinishedAlternativeCheck
  expected := .check `blueprint.unfinishedAlternative }
def proofRelation : TranslationKey := .authored project `nativeProof
def nativeSupport : RequirementKey := .named (.translation proofRelation) `nativeSupport
def sameFactRelation : TranslationKey := .authored project `sameNativeFactAgain
def sameFactSupport : RequirementKey := .named (.translation sameFactRelation) `sameFactSupport
def alternativeRelation : TranslationKey := .authored project `alternativeVersoProof
def alternativeProofReview : RequirementKey := .named (.translation alternativeRelation) `mathematicalReview
def correspondence : TranslationKey := .authored project `proseCorrespondence
def correspondenceClaim : ClaimKey := ⟨correspondence, `statement⟩
def aliceReview : RequirementKey := .named (.claim correspondenceClaim) `aliceReview
def docstringLabel (decl : Name) : Name := Name.mkSimple s!"assessment.{decl}"
def docstringStatement : RealizationKey :=
  (⟨docstringLabel `documented, `assessmentSnapshot, `docstring, `statement⟩ : RealizationKey)
def docstringReview : RequirementKey := .named (.realization docstringStatement) `docstringReview
def localDocStatement : RealizationKey :=
  (⟨docstringLabel `localDoc, `assessmentSnapshot, `versodocstring, `statement⟩ : RealizationKey)
def localDocReview : RequirementKey := .named (.realization localDocStatement) `localDocReview
def highlightedDocStatement : RealizationKey :=
  (⟨docstringLabel `highlightedDoc, `assessmentSnapshot, `versodocstring, `statement⟩ : RealizationKey)
def highlightedDocReview : RequirementKey := .named (.realization highlightedDocStatement) `highlightedDocReview
def macroDocStatement : RealizationKey :=
  (⟨docstringLabel `macroDoc, `assessmentSnapshot, `versodocstring, `statement⟩ : RealizationKey)
def macroDocReview : RequirementKey := .named (.realization macroDocStatement) `macroDocReview
def headerUseStatement : RealizationKey :=
  (⟨docstringLabel `headerUse, `assessmentSnapshot, `verso, `statement⟩ : RealizationKey)
def headerUseReview : RequirementKey := .named (.realization headerUseStatement) `headerUseReview
def docstringProofCheck (decl : Name) : RequirementKey :=
  let base : RealizationBase := ⟨docstringLabel decl, `assessmentSnapshot, `lean⟩
  let object : ObjectKey := ⟨⟨some `lean, project⟩, (`BlueprintAssessmentSnapshot ++ decl).toString⟩
  (.named (.declaration (base.keyFor `proof) object) `proof)

run_cmd liftCoreM <| Realizations.Authoring.configureProject project

@[blueprint "assessment.statementProof"]
theorem witness : True := True.intro

mutual
  @[blueprint "assessment.mutualSelected"]
  def mutualSelected : Prop := True

  @[blueprint "assessment.mutualSibling"]
  def mutualSibling : Prop := False
end

@[blueprint "assessment.proofValue"]
def proofValue : True := True.intro

theorem customWitness : True := True.intro

@[blueprint "assessment.customDependent"]
theorem customDependent : True := True.intro

run_cmd discard <| Environment.contribute customDependentLabel {
  uses := #[{
    source := ⟨customDependentLabel, `assessmentSnapshot, `lean, `proof⟩
    target := .reachedBase customBase .complete }] }

@[blueprint "assessment.mainDependent" (uses := ["assessment.statementProof"])
  (proofUses := ["assessment.statementProof"])]
theorem mainDependent : True := True.intro

@[blueprint "assessment.docDependencyA"]
theorem docDependencyA : True := True.intro

@[blueprint "assessment.docDependencyB"]
theorem docDependencyB : True := True.intro

/-- The attribute statement is true. Ω 🧭 -/
@[blueprint "assessment.documented" (proofUses := ["assessment.docDependencyA"])]
theorem documented : True := True.intro

namespace DocTargets

def x : Nat := 0

end DocTargets

set_option doc.verso true in
/-- Compare {name}`x` with {Lean.Doc.lean}`x`. The linked binder is {name}`x`. -/
@[blueprint "assessment.localDoc"]
theorem localDoc (x : Nat) : x = x := by rfl

set_option doc.verso true in
/-- The value of {Lean.Doc.lean}`x` is unchanged. Here, {name}`x` names the binder. -/
@[blueprint "assessment.highlightedDoc"]
theorem modelAReviewed (x y : Nat) : x ≤ y → x ≤ y := id

syntax "underBinder " ident : term
macro_rules | `(underBinder $v:ident) => `(fun (_inner : Nat) => $v)

def underBinderProbe : Nat :=
  let x := 13
  (underBinder x) 7

set_option doc.verso true in
/-- Compare {name}`x` with {Lean.Doc.lean}`underBinder x`. -/
@[blueprint "assessment.macroDoc"]
theorem modelAMacroReviewed (x : Nat) : x = x := rfl

theorem headerWitness : True := True.intro

#docs (Manual) assessmentSnapshotDoc "Assessment Snapshot Example" :=
:::::::
:::theorem "assessment.statementProof"
The proposition is true. Ω 🧭 The Lean declaration provides its proof.
:::
:::proof "assessment.statementProof"
An alternative argument remains to be written.
:::
:::theorem "assessment.headerUse" (lean := "headerWitness") (uses := "assessment.docDependencyA")
The first paragraph cites {bpref "assessment.docDependencyA"}[the same statement].

The last paragraph completes the authored body.
:::
:::::::

run_cmd liftCoreM <| Realizations.Authoring.stage `claims {
  translations := #[
    { key := proofRelation, kind := .proves,
      source := #[{ realization := nativeProof }], target := #[{ realization := statement }],
      required := #[nativeSupport] },
    { key := sameFactRelation, kind := .proves,
      source := #[{ realization := nativeProof }], target := #[{ realization := statement }],
      required := #[sameFactSupport] },
    { key := alternativeRelation, kind := .proves,
      source := #[{ realization := versoProof }], target := #[{ realization := statement }],
      required := #[alternativeProofReview] },
    { key := correspondence, kind := .correspondence,
      source := #[{ realization := prose }], target := #[{ realization := statement }] }]
  claims := #[{
    key := correspondenceClaim,
    interpretation := "The prose statement corresponds to the selected Lean proposition.",
    required := #[aliceReview] }]
  requirements := #[
    { key := nativeSupport, expected := .proves nativeObject,
      coverage := .dependencyClosure, prerequisites := #[proofCheck] },
    { key := sameFactSupport, expected := .proves nativeObject,
      coverage := .dependencyClosure, prerequisites := #[proofCheck] },
    { key := alternativeProofReview,
      expected := .review `mathematicalProof `AliceMock },
    { key := docstringReview,
      expected := .review `mathematicalCorrespondence `AliceMock },
    { key := localDocReview,
      expected := .review `mathematicalCorrespondence `AliceMock },
    { key := highlightedDocReview,
      expected := .review `mathematicalCorrespondence `AliceMock },
    { key := macroDocReview,
      expected := .review `mathematicalCorrespondence `AliceMock },
    { key := headerUseReview,
      expected := .review `mathematicalCorrespondence `AliceMock },
    { key := aliceReview, expected := .review `mathematicalCorrespondence `AliceMock,
      prerequisites := #[nativeSupport] }] }

end BlueprintAssessmentSnapshot
