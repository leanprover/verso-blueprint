/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.ExternalRef.Laws

public section

/-! Membership of the actual snapshot fold used by the two assembly facets. -/

namespace Informal.Data.ExternalRef
open Lean

private theorem reverse_induction {α : Type} {motive : List α → Prop}
    (nil : motive [])
    (append_singleton : ∀ inputs input, motive inputs → motive (inputs ++ [input]))
    (inputs : List α) : motive inputs := by
  have h : ∀ xs : List α, motive xs.reverse := by
    intro xs
    induction xs with
    | nil => exact nil
    | cons x xs ih => simpa using append_singleton xs.reverse x ih
  simpa using h inputs.reverse

/-- Repeated assembly retains exactly the observed request identities. -/
theorem mergeSnapshots_fold_membership {α : Type} (select : α → Array ExternalRef)
    (inputs : List α) (key : Name × Bool) :
    (∃ ref ∈ inputs.foldl (fun acc input => mergeSnapshots acc (select input)) #[],
      ref.snapshotKey = key) ↔
      ∃ input ∈ inputs, ∃ ref ∈ select input, ref.snapshotKey = key := by
  induction inputs using reverse_induction with
  | nil => simp
  | append_singleton inputs input ih =>
    simp only [List.foldl_append, List.foldl_cons, List.foldl_nil, mergeSnapshots_identity_iff,
      Array.mem_append, or_and_right, exists_or]
    simp [ih, or_and_right, exists_or]

/-- Every sequence result has unique request identities, including scoped names. -/
theorem mergeSnapshots_fold_identity_nodup {α : Type} (select : α → Array ExternalRef)
    (inputs : List α) :
    ((inputs.foldl (fun acc input => mergeSnapshots acc (select input)) #[]).map
      (·.snapshotKey)).toList.Nodup := by
  induction inputs using reverse_induction with
  | nil => simp
  | append_singleton inputs input _ =>
    simp only [List.foldl_append, List.foldl_cons, List.foldl_nil]
    exact mergeSnapshots_identity_nodup _ _

end Informal.Data.ExternalRef
