/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Validation
import all VersoBlueprint.Validation
public import VersoBlueprint.Realizations.Laws
import all VersoBlueprint.Realizations

public section

/-! Exact suitability of observations supplied by providers. -/

namespace Informal.Validation
open Lean Realizations

deriving instance ReflBEq, LawfulBEq for Coverage, Outcome

/-- The supplied observation meets the requirement's semantic contract, apart
from subject identity and freshness. This specification contains no diagnostics. -/
def Observation.Satisfies (observation : Observation) (requirement : Requirement) : Prop :=
  match requirement.expected, observation with
  | .proof goal witness, .proof observed =>
    observed.witness = witness ∧
    (∃ actual, observed.actualType = some actual ∧
      actual.context = goal.context ∧ actual.fingerprint = goal.fingerprint) ∧
    observed.coverage = .dependencyClosure ∧ observed.outcome = .passed
  | .proves witness, .check observed =>
    observed.validator = NativeLean.ownTypeValidator ∧
    observed.declaration = some witness ∧ observed.proposition = true ∧
    observed.coverage = .dependencyClosure ∧ observed.outcome = .passed
  | .review criterion reviewer, .review observed =>
    observed.criterion = criterion ∧ observed.reviewer = reviewer ∧
    (observed.coverage = .dependencyClosure ∨ observed.coverage = requirement.coverage) ∧
    observed.outcome = .passed
  | .check validator, .check observed =>
    observed.validator = validator ∧
    (requirement.expected.isNativeDeclarationCheck = true →
      ∃ realization object, requirement.key.subject = .declaration realization object ∧
        observed.declaration = some object) ∧
    (observed.coverage = .dependencyClosure ∨ observed.coverage = requirement.coverage) ∧
    observed.outcome = .passed
  | _, _ => False

/-- Evidence fits the requirement when it has the exact identity, a current
nonblank binding, and a suitable observation. -/
def Evidence.Fits (evidence : Evidence) (requirement : Requirement)
    (currentBinding : ContentBinding) : Prop :=
  evidence.requirement = requirement.key ∧
  blank evidence.binding = false ∧ evidence.binding = currentBinding ∧
  evidence.observation.Satisfies requirement

private theorem if_some_eq_none (p : Prop) [Decidable p] (message : String)
    (rest : Option String) :
    (if p then some message else rest) = none ↔ ¬p ∧ rest = none := by
  split <;> simp_all

private theorem if_else_some_eq_none (p : Prop) [Decidable p] (rest : Option String)
    (message : String) :
    (if p then rest else some message) = none ↔ p ∧ rest = none := by
  split <;> simp_all

/-- The evidence check accepts exactly the observations that fit the contract. -/
theorem Evidence.mismatch?_eq_none_iff (evidence : Evidence) (requirement : Requirement)
    (currentBinding : ContentBinding) :
    evidence.mismatch? requirement currentBinding = none ↔
      evidence.Fits requirement currentBinding := by
  cases evidence with
  | mk id key binding observation =>
    cases requirement with
    | mk rkey expected coverage prerequisites =>
      cases expected <;> cases observation <;>
        simp [Evidence.mismatch?, Evidence.Fits, Observation.Satisfies,
          Goal.sameProposition, Coverage.covers, if_some_eq_none, if_else_some_eq_none]
      · rename_i goal witness observed
        cases observed.outcome <;> cases observed.actualType <;>
          simp [and_assoc]
      · rename_i witness observed
        cases observed.outcome <;> cases observed.coverage <;>
          simp [and_assoc, and_left_comm, and_comm]
      · rename_i criterion reviewer observed
        cases observed.outcome <;> cases observed.coverage <;>
          simp [and_assoc]
      · rename_i validator observed
        cases rkey.subject <;> cases observed.outcome <;> cases observed.coverage <;>
          simp [if_some_eq_none, if_else_some_eq_none, and_assoc] <;>
          split <;> simp_all [if_else_some_eq_none]


/-- Accepted evidence has a current, nonblank binding. -/
theorem Evidence.accepted_binding {evidence : Evidence} {requirement : Requirement}
    {binding : ContentBinding} (h : evidence.mismatch? requirement binding = none) :
    blank evidence.binding = false ∧ evidence.binding = binding := by
  have fits := (evidence.mismatch?_eq_none_iff requirement binding).mp h
  exact ⟨fits.2.1, fits.2.2.1⟩

/-- Changing the current binding invalidates previously accepted evidence. -/
theorem Evidence.rejects_changed_binding {evidence : Evidence} {requirement : Requirement}
    {before after : ContentBinding} (h : evidence.mismatch? requirement before = none)
    (changed : before ≠ after) : evidence.mismatch? requirement after ≠ none := by
  intro accepted
  exact changed ((Evidence.accepted_binding h).2.symm.trans
    (Evidence.accepted_binding accepted).2)

/-- An applicable negative finding cannot also discharge the same contract. -/
theorem Evidence.isApplicableNegative_sound (evidence : Evidence) (requirement : Requirement)
    (currentBinding : ContentBinding)
    (negative : evidence.isApplicableNegative requirement currentBinding = true) :
    evidence.mismatch? requirement currentBinding ≠ none := by
  intro accepted
  have satisfies := ((evidence.mismatch?_eq_none_iff requirement currentBinding).mp accepted).2.2.2
  cases expected : requirement.expected <;> cases observation : evidence.observation <;>
    simp [Observation.Satisfies, expected, observation] at satisfies
  · obtain ⟨_, ⟨actual, actualType, context, fingerprint⟩, _, passed⟩ := satisfies
    simp [Evidence.isApplicableNegative, expected, observation,
      actualType, Goal.sameProposition, context, fingerprint, passed] at negative
  · obtain ⟨_, _, proposition, _, passed⟩ := satisfies
    simp [Evidence.isApplicableNegative, expected, observation,
      proposition, passed] at negative
  · obtain ⟨_, _, _, passed⟩ := satisfies
    simp [Evidence.isApplicableNegative, expected, observation, passed] at negative
  · obtain ⟨_, _, _, passed⟩ := satisfies
    simp [Evidence.isApplicableNegative, expected, observation, passed] at negative

/-- The suitability check depends on the local contract. The registry checks
prerequisite closure separately. -/
theorem Evidence.mismatch?_prerequisites (evidence : Evidence) (requirement : Requirement)
    (binding : ContentBinding) (prerequisites : Array RequirementKey) :
    evidence.mismatch? { requirement with prerequisites } binding =
      evidence.mismatch? requirement binding := by rfl

end Informal.Validation
