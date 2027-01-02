/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Data
import all VersoBlueprint.Data
import all VersoBlueprint.SourcePayload
public import Std.Data.HashMap.Lemmas

public section

/-! A snapshot merge preserves every selected identity and every unresolved request. -/

namespace Informal.Data.ExternalRef

open Lean Std

private theorem positions_insert (positions : HashMap (Name × Bool) Nat) (key name : Name × Bool) (i : Nat) :
    (positions.insert key i)[name]? = if key = name then some i else positions[name]? := by
  simp only [HashMap.getElem?_insert, beq_iff_eq]

private theorem status_key (r : ExternalRef) (s : Option ProvedStatus) :
    (r.withStatus s).snapshotKey = r.snapshotKey := by
  cases r with | mk w o b => cases b <;> rfl

private def Indexed (state : HashMap (Name × Bool) Nat × Array ExternalRef) : Prop :=
  ∀ name i, state.1[name]? = some i ↔
    i < state.2.size ∧ state.2[i]!.snapshotKey = name

private theorem indexed_empty : Indexed ({}, #[]) := by
  intro name i
  simp

private theorem indexed_set {positions : HashMap (Name × Bool) Nat} {refs : Array ExternalRef}
    (h : Indexed (positions, refs)) {i : Nat} (hi : i < refs.size) {ref : ExternalRef}
    (hc : ref.snapshotKey = refs[i]!.snapshotKey) : Indexed (positions, refs.set! i ref) := by
  intro name j
  by_cases hij : i = j
  · subst j
    simpa only [Prod.fst, Prod.snd, Array.size_set!, Array.getElem!_set!_self _ _ _ hi, hc]
      using h name i
  · simpa only [Prod.fst, Prod.snd, Array.size_set!, Array.getElem!_set!_ne _ _ _ _ hij]
      using h name j

private theorem indexed_push {positions : HashMap (Name × Bool) Nat} {refs : Array ExternalRef}
    (h : Indexed (positions, refs)) {ref : ExternalRef}
    (hnew : positions[ref.snapshotKey]? = none) :
    Indexed (positions.insert ref.snapshotKey refs.size, refs.push ref) := by
  dsimp only [Indexed, Prod.fst, Prod.snd] at h
  intro name j
  simp only [positions_insert, Array.size_push]
  by_cases hj : j = refs.size
  · subst j
    have hnone : positions[name]? ≠ some refs.size := by
      intro he
      have := ((h name refs.size).mp he).1
      omega
    simp only [Nat.lt_add_one, true_and]
    by_cases hn : ref.snapshotKey = name <;> simp_all
  · by_cases hjlt : j < refs.size
    · have hjpush : j < refs.size + 1 := by omega
      have he : (refs.push ref)[j]! = refs[j]! := by
        rw [getElem!_pos (refs.push ref) j (by simpa using hjpush),
          Array.getElem_push_lt hjlt, getElem!_pos refs j hjlt]
      rw [he]
      by_cases hn : ref.snapshotKey = name
      · subst name
        have hne : refs[j]!.snapshotKey ≠ ref.snapshotKey := by
          intro he
          have hget := (h ref.snapshotKey j).mpr ⟨hjlt, he⟩
          rw [hnew] at hget
          contradiction
        simp only [↓reduceIte, Option.some.injEq, Ne.symm hj, hjpush, true_and, false_iff]
        exact hne
      · simpa only [hn, ↓reduceIte, hjlt, hjpush, true_and] using h name j
    · have hjout : ¬ j < refs.size + 1 := by omega
      have hnone : positions[name]? ≠ some j := by
        intro he
        exact hjlt ((h name j).mp he).1
      split <;> simp only [hjout, false_and, Option.some.injEq, Ne.symm hj, hnone]

private theorem indexed_step {state : HashMap (Name × Bool) Nat × Array ExternalRef}
    (h : Indexed state) (ref : ExternalRef) : Indexed (snapshotStep state ref) := by
  rcases state with ⟨positions, refs⟩
  unfold snapshotStep
  dsimp only
  split
  · rename_i i hget
    apply indexed_set h ((h _ i).mp hget).1
    exact status_key ..
  · exact indexed_push h (by assumption)

private theorem indexed_fold (refs : List ExternalRef)
    {state : HashMap (Name × Bool) Nat × Array ExternalRef} (h : Indexed state) :
    Indexed (refs.foldl snapshotStep state) := by
  induction refs generalizing state with
  | nil => exact h
  | cons ref refs ih => exact ih (indexed_step h ref)

private theorem indexed_nodup {state : HashMap (Name × Bool) Nat × Array ExternalRef} (h : Indexed state) :
    (state.2.map (·.snapshotKey)).toList.Nodup := by
  rw [List.nodup_iff_eq_of_getElem_eq]
  intro i j hi hj he
  have hi' : i < state.2.size := by simpa using hi
  have hj' : j < state.2.size := by simpa using hj
  have hc : state.2[i]!.snapshotKey = state.2[j]!.snapshotKey := by
    simpa only [Array.getElem_toList, Array.getElem_map,
      getElem!_pos state.2 i hi', getElem!_pos state.2 j hj'] using he
  have hgi := (h state.2[i]!.snapshotKey i).mpr ⟨hi', rfl⟩
  have hgj := (h state.2[i]!.snapshotKey j).mpr ⟨hj', hc.symm⟩
  exact Option.some.inj (hgi.symm.trans hgj)

private theorem merged_indexed (current incoming : Array ExternalRef) :
    Indexed ((current ++ incoming).foldl snapshotStep ({}, #[])) := by
  rw [← Array.foldl_toList]
  exact indexed_fold _ indexed_empty

private theorem contains_fold (inputs : List ExternalRef)
    (state : HashMap (Name × Bool) Nat × Array ExternalRef) (key : Name × Bool) :
    (inputs.foldl snapshotStep state).1[key]?.isSome = true ↔
      state.1[key]?.isSome = true ∨ ∃ ref ∈ inputs, ref.snapshotKey = key := by
  induction inputs generalizing state with
  | nil => simp
  | cons ref inputs ih =>
    rw [List.foldl_cons, ih]
    rcases state with ⟨positions, refs⟩
    simp only [snapshotStep, List.mem_cons, or_and_right, exists_or, exists_eq_left]
    split
    · rename_i i hget
      by_cases he : ref.snapshotKey = key
      · subst key
        simp [hget]
      · simp [he]
    · simp only [positions_insert]
      split <;> simp_all

/-- The merge preserves exactly the input keys, including when a bound and an
unbound observation have the same name. -/
theorem mergeSnapshots_identity_iff (current incoming : Array ExternalRef) (key : Name × Bool) :
    (∃ ref ∈ mergeSnapshots current incoming, ref.snapshotKey = key) ↔
      ∃ ref ∈ current ++ incoming, ref.snapshotKey = key := by
  let state := (current ++ incoming).foldl snapshotStep (({} : HashMap (Name × Bool) Nat), #[])
  have h : Indexed state := merged_indexed current incoming
  have membership : (∃ ref ∈ state.2, ref.snapshotKey = key) ↔ state.1[key]?.isSome = true := by
    rw [Option.isSome_iff_exists]
    constructor
    · rintro ⟨ref, hr, he⟩
      obtain ⟨i, hi, rfl⟩ := Array.mem_iff_getElem.mp hr
      exact ⟨i, (h key i).mpr ⟨hi, by rwa [getElem!_pos state.2 i hi]⟩⟩
    · rintro ⟨i, hi⟩
      obtain ⟨hlt, he⟩ := (h key i).mp hi
      rw [getElem!_pos state.2 i hlt] at he
      exact ⟨_, Array.getElem_mem hlt, he⟩
  change (∃ ref ∈ state.2, ref.snapshotKey = key) ↔ _
  rw [membership]
  unfold state
  rw [← Array.foldl_toList, contains_fold]
  simp

/-- Every input name survives, including requests lacking a binding. -/
theorem mergeSnapshots_name_union (current incoming : Array ExternalRef) (name : Name) :
    (∃ ref ∈ mergeSnapshots current incoming, ref.requestName = name) ↔
      (∃ ref ∈ current, ref.requestName = name) ∨
      (∃ ref ∈ incoming, ref.requestName = name) := by
  have h := exists_congr fun present => mergeSnapshots_identity_iff current incoming (name, present)
  simp only [snapshotKey, Prod.mk.injEq, ← and_assoc, Array.mem_append] at h
  constructor
  · rintro ⟨r, hr, he⟩
    obtain ⟨_, x, ⟨hx, hx'⟩, _⟩ := h.mp ⟨_, r, ⟨hr, he⟩, rfl⟩
    exact hx.imp (fun hc => ⟨x, hc, hx'⟩) (fun hi => ⟨x, hi, hx'⟩)
  · intro hm
    obtain ⟨x, hx, he⟩ : ∃ x ∈ current ++ incoming, x.requestName = name := by
      simpa only [Array.mem_append, or_and_right, exists_or] using hm
    obtain ⟨_, r, ⟨hr, he'⟩, _⟩ := h.mpr ⟨_, x, ⟨Array.mem_append.mp hx, he⟩, rfl⟩
    exact ⟨r, hr, he'⟩

/-- Each request identity occurs at most once. -/
theorem mergeSnapshots_identity_nodup (current incoming : Array ExternalRef) :
    ((mergeSnapshots current incoming).map (·.snapshotKey)).toList.Nodup :=
  indexed_nodup (merged_indexed current incoming)

/-- A name has a present output exactly when some matching input was present.
Missing references still contribute to `mergeSnapshots_name_union`. -/
theorem mergeSnapshots_present_iff (current incoming : Array ExternalRef) (name : Name) :
    (∃ ref ∈ mergeSnapshots current incoming, ref.requestName = name ∧ ref.present = true) ↔
      (∃ ref ∈ current, ref.requestName = name ∧ ref.present = true) ∨
      (∃ ref ∈ incoming, ref.requestName = name ∧ ref.present = true) := by
  simpa only [snapshotKey, Prod.mk.injEq, Array.mem_append, or_and_right, exists_or] using
    mergeSnapshots_identity_iff current incoming (name, true)

private theorem payload_fold (inputs : List ExternalRef)
    (state : HashMap (Name × Bool) Nat × Array ExternalRef) (hi : Indexed state)
    {out : ExternalRef} (h : out ∈ (inputs.foldl snapshotStep state).2) :
    ∃ src ∈ state.2.toList ++ inputs, out.withStatus none = src.withStatus none := by
  induction inputs generalizing state with
  | nil => exact ⟨out, by simpa using h, rfl⟩
  | cons r rs ih =>
    obtain ⟨src, hs, he⟩ := ih _ (indexed_step hi r) h
    rcases List.mem_append.mp hs with hs | hs
    · rcases state with ⟨pos, refs⟩
      rw [Array.mem_toList_iff] at hs
      simp only [snapshotStep] at hs
      split at hs
      · rename_i i hget
        rw [Array.set!_eq_setIfInBounds] at hs
        rcases Array.mem_or_eq_of_mem_setIfInBounds hs with prev | rfl
        · exact ⟨src, List.mem_append_left _ (Array.mem_toList_iff.mpr prev), he⟩
        · have lt := ((hi _ i).mp hget).1
          refine ⟨refs[i]!, List.mem_append_left _ (Array.mem_toList_iff.mpr ?_), he.trans ?_⟩
          · rw [getElem!_pos refs i lt]
            exact Array.getElem_mem lt
          · generalize refs[i]! = x
            cases x with | mk w o b => cases b <;> rfl
      · exact ⟨src, by simpa [or_assoc] using (Array.mem_push.mp hs).imp_right (Or.inl (b := src ∈ rs)), he⟩
    · exact ⟨src, List.mem_append_right _ (List.mem_cons_of_mem _ hs), he⟩

/-- Status reconciliation cannot invent or rewrite the declaration, spelling,
origin, or source ranges of the winning input. -/
theorem mergeSnapshots_payload (current incoming : Array ExternalRef)
    {out : ExternalRef} (h : out ∈ mergeSnapshots current incoming) :
    ∃ src ∈ current ++ incoming, out.withStatus none = src.withStatus none := by
  unfold mergeSnapshots at h
  rw [← Array.foldl_toList] at h
  simpa using payload_fold (current ++ incoming).toList _ indexed_empty h

-- A mixed merge preserves a witness to *both* requests, in either order,
-- even when there are duplicates or any number of other inputs.
theorem distinctWitnesses (xs ys : Array ExternalRef) (n : Name)
    (miss : ∃ r ∈ xs ++ ys, r.requestName = n ∧ r.present = false)
    (hit : ∃ r ∈ xs ++ ys, r.requestName = n ∧ r.present = true) :
    ∃ a ∈ mergeSnapshots xs ys, ∃ b ∈ mergeSnapshots xs ys,
      a ≠ b ∧ a.present = false ∧ b.present = true ∧
        a.requestName = n ∧ b.requestName = n := by
  have preserve (p : Bool) (input : ∃ r ∈ xs ++ ys, r.requestName = n ∧ r.present = p) :
      ∃ r ∈ mergeSnapshots xs ys, r.snapshotKey = (n, p) := by
    obtain ⟨r, hr, hname, hp⟩ := input
    exact (mergeSnapshots_identity_iff _ _ _).mpr ⟨r, hr, by simp only [snapshotKey, hname, hp]⟩
  obtain ⟨a, ha, ka⟩ := preserve false miss
  obtain ⟨b, hb, kb⟩ := preserve true hit
  simp only [snapshotKey, Prod.mk.injEq] at ka kb
  exact ⟨a, ha, b, hb, fun h => by subst b; simp [ka.2] at kb, ka.2, kb.2, ka.1, kb.1⟩

theorem noEvidenceFromNamesake (r : ExternalRef) (h : r.present = false)
    (check : Option ProvedStatus) (lookup : Name → Option String) :
    r.href? lookup = none ∧ (r.withStatus check) = r ∧ r.observedStatus = some .missing := by
  rcases r with ⟨w,o,_|b⟩
  · exact ⟨rfl,rfl,rfl⟩
  · contradiction

theorem selectedNameOnly (r : ExternalRef) (n : Name) (h : r.boundName? = some n)
    (lookup : Name → Option String) : r.href? lookup = lookup n := by
  simp only [ExternalRef.href?, h, Option.bind_some]

end Informal.Data.ExternalRef
