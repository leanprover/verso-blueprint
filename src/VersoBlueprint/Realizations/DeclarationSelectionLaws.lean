/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Realizations.Laws
import all VersoBlueprint.Realizations

public section

/-! Exact declaration ownership and requirement attachment through the shared
production selector. Selection is unique within its owning context. -/

namespace Informal.Realizations
open Lean

/-- The selector succeeds exactly on one matching declaration in the model's
context; it never silently picks the first duplicate. -/
theorem Realization.declaration?_eq_some_iff (model : Realization) (object : ObjectKey)
    (declaration : Declaration) :
    model.declaration? object = some declaration ↔
      object.context = model.context ∧
        model.declarations.filter (·.object == object) = #[declaration] := by
  delta Realization.declaration?
  by_cases context : object.context = model.context
  · simp (config := { iota := false }) only [context, BEq.refl, guard, bind, Option.bind, pure, ite_true]
    generalize model.declarations.filter (·.object == object) = declarations
    cases declarations with
    | mk entries =>
      cases entries with
      | nil =>
        change none = some declaration ↔ True ∧ #[] = #[declaration]
        simp
      | cons selected rest =>
        cases rest with
        | nil =>
          change some selected = some declaration ↔ True ∧ #[selected] = #[declaration]
          simp
        | cons next rest =>
          change none = some declaration ↔ True ∧
            Array.mk (selected :: next :: rest) = #[declaration]
          simp
  · simp (config := { iota := false }) [context, guard, bind, Option.bind, pure]

/-- Successful selection retains the entire declaration, including its source
issues and required keys. -/
theorem Realization.declaration?_member {model : Realization} {object : ObjectKey} {declaration : Declaration}
    (selected : model.declaration? object = some declaration) :
    declaration ∈ model.declarations ∧ declaration.object = object ∧
      object.context = model.context := by
  obtain ⟨context, same⟩ := (Realization.declaration?_eq_some_iff _ _ _).mp selected
  have member : declaration ∈ model.declarations.filter (·.object == object) := by simp [same]
  obtain ⟨member, object⟩ := Array.mem_filter.mp member
  exact ⟨member, eq_of_beq object, context⟩

/-- Every matching member is equal to the selected declaration. -/
theorem Realization.declaration?_unique {model : Realization} {object : ObjectKey}
    {selected declaration : Declaration}
    (found : model.declaration? object = some selected)
    (member : declaration ∈ model.declarations) (same : declaration.object = object) :
    declaration = selected := by
  have filtered : declaration ∈ model.declarations.filter (·.object == object) :=
    Array.mem_filter.mpr ⟨member, by simp [same]⟩
  rw [(Realization.declaration?_eq_some_iff _ _ _).mp found |>.2] at filtered
  simpa using filtered

/-- Successful attachment changes only the selected declaration's required-key
set. The source issues and every other field come from the selected original. -/
theorem Realization.attachDeclarationRequirement?_fields {model updated : Realization}
    {key : RequirementKey} (accepted : model.attachDeclarationRequirement? key = some updated) :
    ∃ object declaration, key.subject = .declaration model.key object ∧
      model.declaration? object = some declaration ∧
      updated = { model with
        body := .materialized
          (model.declarations.map fun entry =>
            if entry.object == object then
              { declaration with required := canonical (declaration.required.push key) }
            else entry)
          model.documents } := by
  unfold Realization.attachDeclarationRequirement? at accepted
  split at accepted
  · rename_i owner object subject
    by_cases owned : owner = model.key
    · simp only [owned, BEq.refl, guard, bind, Option.bind, pure, ite_true] at accepted
      cases found : model.declaration? object with
      | none => simp [found] at accepted
      | some declaration =>
        simp only [found, Option.some.injEq] at accepted
        exact ⟨object, declaration, by simpa [owned] using subject, found, accepted.symm⟩
    · simp [owned, guard, bind, Option.bind, pure] at accepted
  · cases accepted

theorem Realization.attachDeclarationRequirement?_singleton {model updated : Realization}
    {declaration : Declaration} {key : RequirementKey}
    (accepted : model.attachDeclarationRequirement? key = some updated)
    (singleton : model.declarations = #[declaration]) :
    key.subject = .declaration model.key declaration.object ∧
      updated = { model with
        body := .materialized
          #[{ declaration with required := canonical (declaration.required.push key) }]
          model.documents } := by
  obtain ⟨object, selected, subject, found, rfl⟩ :=
    Realization.attachDeclarationRequirement?_fields accepted
  obtain ⟨member, same, _⟩ := Realization.declaration?_member found
  have selectedEq : selected = declaration := by simpa only [singleton, Array.mem_singleton] using member
  subst selected
  exact ⟨by simpa only [← same] using subject, by simp [singleton, same]⟩

end Informal.Realizations
