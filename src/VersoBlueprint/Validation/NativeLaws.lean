/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Validation.Lean
import all VersoBlueprint.DeclarationRoles
import all VersoBlueprint.Validation.Lean
import all VersoBlueprint.Validation
import all VersoBlueprint.SorryAnalysis
import all VersoBlueprint.ProvedStatus
import all Lean.Environment
import all Lean.Declaration

public section

namespace Informal.Validation.NativeLean
open Lean

/-- The classifier's output identifies its exact original-kind and type conditions. -/
theorem classifyDeclarationKind_exact (originalKind : Option ConstantKind)
    (proofValued propositionValued : Bool) (classification : Option DeclarationClassification) :
    classifyDeclarationKind originalKind proofValued propositionValued = classification ↔
      match classification with
      | none => originalKind = none
      | some .proofValued =>
        originalKind.isSome = true ∧ originalKind ≠ some .axiom ∧ proofValued = true
      | some .axiomStatement =>
        originalKind = some .axiom ∧ (proofValued = true ∨ propositionValued = true)
      | some .statementDefinition =>
        proofValued = false ∧
          ((originalKind = some .axiom ∧ propositionValued = false) ∨
            (originalKind.isSome = true ∧ originalKind ≠ some .axiom ∧ propositionValued = true))
      | some .implementation =>
        originalKind.isSome = true ∧ originalKind ≠ some .axiom ∧
          proofValued = false ∧ propositionValued = false := by
  have isAxiom (kind : ConstantKind) : (kind == .axiom) = true ↔ kind = .axiom := by
    cases kind <;> constructor <;> intro same <;> first | rfl | cases same
  cases originalKind with
  | none =>
    cases classification with
    | none => simp [classifyDeclarationKind]
    | some classification => cases classification <;> simp [classifyDeclarationKind]
  | some kind =>
    cases classification with
    | none =>
      by_cases axiomKind : kind = .axiom <;> cases proofValued <;> cases propositionValued <;>
        simp [classifyDeclarationKind, isAxiom, axiomKind]
    | some classification =>
      by_cases axiomKind : kind = .axiom <;> cases proofValued <;> cases propositionValued <;>
        cases classification <;> simp [classifyDeclarationKind, isAxiom, axiomKind]

/-- Each classification fixes the statement policy and the entire intrinsic role inventory. -/
theorem DeclarationClassification.kind_roles (classification : DeclarationClassification) :
    (classification.statementKind, classification.roles) =
      match classification with
      | .proofValued => (.theorem, #[.statement, .proof])
      | .axiomStatement => (.theorem, #[.statement])
      | .statementDefinition => (.definition, #[.statement])
      | .implementation => (.definition, #[.statement, .implementation]) := by
  cases classification <;> rfl

/-- Statement checks use the statement channel. Both body roles use the implementation channel. -/
theorem NativeRole.projection_policy (role : NativeRole) :
    (role.projection, role.validator, role.contextName) =
      if role = .statement then (.statement, statementValidator, statementContext)
      else (.implementation, bodyValidator, sourceContext) := by
  cases role <;> rfl

/-- Each projected check preserves the declaration and the role's validator. -/
theorem CheckedDeclaration.observationFor_identity (checked : CheckedDeclaration) (role : NativeRole) :
    (checked.observationFor role).validator = role.validator ∧
      (checked.observationFor role).declaration = some checked.declaration := by
  cases checked with
  | mk declaration classification status assumptions =>
    cases classification <;> cases role <;> exact ⟨rfl, rfl⟩

/-- An unclassified declaration supplies no intrinsic roles and both checks are unavailable. -/
theorem CheckedDeclaration.unclassified_observations (checked : CheckedDeclaration)
    (unknown : checked.classification = none) :
    checked.kind = none ∧ checked.roles = #[] ∧
      checked.statement.outcome = .unavailable ∧ checked.body.outcome = .unavailable ∧
      checked.statement.coverage = .subject ∧ checked.body.coverage = .subject := by
  cases checked with
  | mk declaration classification status assumptions =>
    cases classification with
    | none => exact ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩
    | some _ => cases unknown

end Informal.Validation.NativeLean
