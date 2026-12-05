/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Validation.Lean
import VersoBlueprint.Validation.Laws

/-! The production native classification policy and observation constructor.
Original-kind lookup, checked-type classification and inspection correctness
remain provider boundaries; no Lean API behavior is axiomatized here. -/

namespace Informal.Validation.NativeLean
open Lean Realizations

deriving instance ReflBEq, LawfulBEq for DeclarationClassification

/-- Lookup and enumeration use the same production role table. -/
theorem roleSpec?_eq (role : Name) :
    roleSpec? role =
      if role = `statement then some ⟨.statement, statementValidator, statementContext⟩
      else if role = `proof ∨ role = `implementation then
        some ⟨.implementation, bodyValidator, sourceContext⟩ else none := by
  have eqb (a b : Name) : (a == b) = decide (a = b) := by
    apply Bool.eq_iff_iff.mpr
    simp
  by_cases statement : role = `statement <;> by_cases proof : role = `proof <;>
    by_cases implementation : role = `implementation <;>
    simp [roleSpec?, roleSpecs, List.lookup, eqb, statement, proof, implementation]


/-- Only the table's three intrinsic roles are accepted. -/
theorem isNativeRole_iff (role : Name) :
    isNativeRole role = true ↔ role ∈ #[`statement, `proof, `implementation] := by
  simp [isNativeRole, roleSpec?_eq]
  split <;> simp_all

/-- The role table provides all three channel fields only for a recognized role. -/
theorem roleSpec?_guard (role : Name) :
    roleSpec? role = if isNativeRole role then some {
      projection := if role == `statement then .statement else .implementation
      validator := if role == `statement then statementValidator else bodyValidator
      contextName := if role == `statement then statementContext else sourceContext } else none := by
  by_cases statement : role = `statement <;> by_cases proof : role = `proof <;>
    by_cases implementation : role = `implementation <;>
    simp [roleSpec?_eq, isNativeRole, statement, proof, implementation]

/-- Dependency-selection validators cannot be mistaken for native checks. -/
theorem isNativeValidator_eq (validator : Name) :
    isNativeValidator validator = (validator == statementValidator || validator == bodyValidator) := by
  simp [isNativeValidator, roleSpecs, Bool.or_comm, BEq.comm]

/-- Axis selection always returns a recognized role, even for an empty inventory.
This does not assert that the selected fallback is present in that inventory. -/
theorem roleForAxis_nativeRole (roles : Array Name) (axis : Name) :
    isNativeRole (roleForAxis roles axis) = true := by
  unfold roleForAxis
  split <;> first | rfl | (split <;> rfl)

/-- An implementation takes precedence on every dependency axis. -/
theorem roleForAxis_implementation_iff (roles : Array Name) (axis : Name) :
    roleForAxis roles axis = `implementation ↔ `implementation ∈ roles := by
  simp only [roleForAxis]
  split <;> simp_all
  split <;> simp_all

/-- A proof is selected only on the proof axis and without an implementation. -/
theorem roleForAxis_proof_iff (roles : Array Name) (axis : Name) :
    roleForAxis roles axis = `proof ↔
      `implementation ∉ roles ∧ axis = `proof ∧ `proof ∈ roles := by
  simp only [roleForAxis]
  split <;> simp_all

/-- All remaining cases use the statement fallback. -/
theorem roleForAxis_statement_iff (roles : Array Name) (axis : Name) :
    roleForAxis roles axis = `statement ↔
      `implementation ∉ roles ∧ (axis ≠ `proof ∨ `proof ∉ roles) := by
  simp only [roleForAxis]
  split <;> simp_all
  by_cases axisProof : axis = `proof <;> simp_all

/-- Ownership is equality, with implementations also owning both ordinary axes. -/
theorem roleOwnsAxis_iff (ownerRole axis : Name) :
    roleOwnsAxis ownerRole axis = true ↔
      axis = ownerRole ∨ ownerRole = `implementation ∧ (axis = `statement ∨ axis = `proof) := by
  simp [roleOwnsAxis]

/-- Missing original-kind evidence supplies no intrinsic classification. -/
theorem classifyDeclarationKind_unknown :
    classifyDeclarationKind none proofValued propositionValued = none := rfl

/-- A proof-valued non-axiom retains both obligations regardless of body access
or inspection outcome, neither of which is an input to this policy. -/
theorem rolesForDeclarationKind_proof (kind : ConstantKind) (notAxiom : kind ≠ .axiom) :
    rolesForDeclarationKind (some kind) true propositionValued = #[`statement, `proof] := by
  cases kind <;> simp_all [rolesForDeclarationKind, classifyDeclarationKind] <;> decide

/-- A genuine proof-valued axiom supplies only a statement role. -/
theorem rolesForDeclarationKind_axiom :
    rolesForDeclarationKind (some .axiom) true propositionValued = #[`statement] := rfl

/-- A proposition definition's statement check uses the definition policy,
which accounts for its defining body. -/
theorem classifyDeclarationKind_proposition_definition :
    (classifyDeclarationKind (some .defn) false true).map (·.statementKind) = some .definition := rfl

/-- A proposition definition retains its statement obligation. -/
theorem rolesForDeclarationKind_proposition_definition :
    rolesForDeclarationKind (some .defn) false true = #[`statement] := rfl

/-- Missing original-kind evidence cannot invent an intrinsic role. -/
theorem rolesForDeclarationKind_unknown :
    rolesForDeclarationKind none proofValued propositionValued = #[] := rfl

/-- A proposition definition cannot certify its statement while its defining
body has a proof gap or an unverified dependency. -/
theorem CheckedDeclaration.proposition_definition_not_passed (witness : ObjectKey)
    (status : Data.ProvedStatus) (assumptions : Array String)
    (gap : status.hasProofGap = true ∨ status.hasUnverifiedProof = true) :
    status.blocksStatementCompletion .definition = true ∧
      (ofClassification witness (classifyDeclarationKind (some .defn) false true)
        status assumptions).statement.outcome ≠ .passed := by
  have blocked : status.blocksStatementCompletion .definition = true := by
    rcases gap with gap | gap <;> simp [Data.ProvedStatus.blocksStatementCompletion, Data.ProvedStatus.hasStatementGap,
      Data.ProvedStatus.hasUnverifiedStatement, gap]
  refine ⟨blocked, ?_⟩
  change (if status.hasStatementGap .definition then Outcome.failed
    else if status.hasUnverifiedStatement .definition then .unavailable else .passed) ≠ .passed
  cases known : status.hasStatementGap .definition <;>
    cases unknown : status.hasUnverifiedStatement .definition <;>
    simp_all [Data.ProvedStatus.blocksStatementCompletion]

/-- A computational declaration supplies an implementation, not a proof role. -/
theorem rolesForDeclarationKind_implementation (kind : ConstantKind) :
    rolesForDeclarationKind (some kind) false false = #[`implementation] := rfl

/-- The observation constructor retains the classifier's entire role inventory;
inspection status and assumptions cannot erase one of its obligations. -/
theorem CheckedDeclaration.ofClassification_roles (witness : ObjectKey)
    (classification : Option DeclarationClassification) (status : Data.ProvedStatus)
    (assumptions : Array String) :
    (ofClassification witness classification status assumptions).roles =
      (classification.map (·.roles)).getD #[] := by
  cases classification <;> rfl

/-- Changing body inspection data cannot remove either intrinsic obligation
from a proof-valued non-axiom's actual constructed answer. -/
theorem CheckedDeclaration.ofClassification_proof_roles (witness : ObjectKey)
    (kind : ConstantKind) (notAxiom : kind ≠ .axiom) (propositionValued : Bool)
    (status : Data.ProvedStatus) (assumptions : Array String) :
    (ofClassification witness (classifyDeclarationKind (some kind) true propositionValued)
      status assumptions).roles = #[`statement, `proof] := by
  rw [ofClassification_roles]
  exact rolesForDeclarationKind_proof kind notAxiom

/-- Even a successful body inspection cannot manufacture passing observations
when original-kind classification is missing. Diagnostic evidence is retained. -/
theorem CheckedDeclaration.ofClassification_unknown (witness : ObjectKey)
    (status : Data.ProvedStatus) (assumptions : Array String) :
    let checked := ofClassification witness none status assumptions
    checked.kind = none ∧ checked.roles = #[] ∧
      checked.statement.outcome = .unavailable ∧ checked.body.outcome = .unavailable ∧
      checked.statement.coverage = .subject ∧ checked.body.coverage = .subject ∧
      checked.status = status ∧ checked.assumptions = assumptions := by
  exact ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩

/-- Both native observation channels retain the exact declaration and validator. -/
theorem CheckedDeclaration.ofClassification_identity (witness : ObjectKey)
    (classification : Option DeclarationClassification) (status : Data.ProvedStatus)
    (assumptions : Array String) :
    let checked := ofClassification witness classification status assumptions
    checked.declaration = witness ∧ checked.statement.declaration = some witness ∧
      checked.body.declaration = some witness ∧ checked.statement.validator = statementValidator ∧
      checked.body.validator = bodyValidator := by
  cases classification <;> exact ⟨rfl, rfl, rfl, rfl, rfl⟩

/-- Channel identity follows from the checked fact's representation, including
answers supplied directly to the pure evaluator. -/
theorem CheckedDeclaration.observation_identity (checked : CheckedDeclaration) :
    checked.statement.declaration = some checked.declaration ∧
      checked.body.declaration = some checked.declaration ∧
      checked.statement.validator = statementValidator ∧ checked.body.validator = bodyValidator :=
  (ofClassification_identity checked.declaration checked.classification checked.status checked.assumptions).2

/-- Every answer constructed from the intrinsic classification passes the
evaluator's role-shape check, including the unclassified unavailable answer. -/
theorem CheckedDeclaration.ofClassification_rolesAgree (witness : ObjectKey)
    (kind : Option ConstantKind) (proofValued propositionValued : Bool)
    (status : Data.ProvedStatus) (assumptions : Array String) :
    (ofClassification witness (classifyDeclarationKind kind proofValued propositionValued)
      status assumptions).rolesAgree = true := by
  cases kind with
  | none => rfl
  | some kind => cases kind <;> cases proofValued <;> cases propositionValued <;> rfl

/-- The representation of an unclassified answer has no roles or passing
observations, independently of the claimed inspection status. -/
theorem CheckedDeclaration.unclassified_observations (checked : CheckedDeclaration)
    (unknown : checked.kind = none) :
    checked.roles = #[] ∧ checked.statement.outcome ≠ .passed ∧ checked.body.outcome ≠ .passed := by
  cases checked with
  | mk declaration classification status assumptions =>
    cases classification with
    | none =>
      refine ⟨rfl, ?_, ?_⟩ <;> change Outcome.unavailable ≠ .passed <;> decide
    | some classification => cases unknown

/-- The evaluator accepts exactly the four intrinsic role inventories, with
the statement policy fixed for each classified case. A statement-only inventory
may use either the genuine-axiom theorem policy or the definition policy. -/
theorem CheckedDeclaration.rolesAgree_iff_classification (checked : CheckedDeclaration) :
    checked.rolesAgree = true ↔
      checked.classification = none ∨
      checked.classification = some ⟨.theorem, #[`statement, `proof]⟩ ∨
      checked.classification = some ⟨.theorem, #[`statement]⟩ ∨
      checked.classification = some ⟨.definition, #[`statement]⟩ ∨
      checked.classification = some ⟨.definition, #[`implementation]⟩ := by
  cases checked with
  | mk declaration classification status assumptions =>
    cases classification with
    | none => simp [rolesAgree, kind, roles]
    | some classification =>
      rcases classification with ⟨statementKind, roles⟩
      cases statementKind <;>
        simp [rolesAgree, kind, CheckedDeclaration.roles,
          DeclarationClassification.mk.injEq, or_comm]


/-- Every role accepted by the evaluator belongs to the shared native table. -/
theorem CheckedDeclaration.rolesAgree_nativeRole (checked : CheckedDeclaration)
    (agrees : checked.rolesAgree = true) (member : role ∈ checked.roles) :
    isNativeRole role = true := by
  rcases (rolesAgree_iff_classification checked).mp agrees with h | h | h | h | h <;>
    simp only [roles, h, Option.map_none, Option.getD_none, Option.map_some, Option.getD_some] at member
  all_goals simp only [List.mem_toArray, List.mem_cons,
    List.not_mem_nil, or_false] at member
  all_goals first | (rcases member with rfl | rfl <;> rfl) | (subst role; rfl)

/-- Role agreement is exactly the image of the production intrinsic classifier,
not merely a necessary condition for answers built by its constructor. The
witnesses describe the classifier inputs; this does not authenticate Lean API
extraction of those inputs. -/
theorem CheckedDeclaration.rolesAgree_iff_classifier (checked : CheckedDeclaration) :
    checked.rolesAgree = true ↔
      ∃ originalKind proofValued propositionValued,
        checked.classification =
          classifyDeclarationKind originalKind proofValued propositionValued := by
  rw [rolesAgree_iff_classification]
  constructor
  · intro accepted
    rcases accepted with h | h | h | h | h
    · exact ⟨none, false, false, h⟩
    · exact ⟨some .defn, true, false, h⟩
    · exact ⟨some .axiom, true, false, h⟩
    · exact ⟨some .defn, false, true, h⟩
    · exact ⟨some .defn, false, false, h⟩
  · rintro ⟨originalKind, proofValued, propositionValued, h⟩
    rw [h]
    cases originalKind with
    | none => simp [classifyDeclarationKind]
    | some originalKind =>
      cases originalKind <;> cases proofValued <;> cases propositionValued <;>
        simp [classifyDeclarationKind]

end Informal.Validation.NativeLean
