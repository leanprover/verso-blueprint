/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Data
import all VersoBlueprint.Data
import all VersoBlueprint.SourcePayload
import all VersoBlueprint.Util.Array
public import VersoBlueprint.ExternalRef.Laws

public section

/-! Exact declaration membership of the keyed node projection. -/

namespace Informal.Data.NodeInventory
open Lean

private theorem mem_pushName (names : Array Name) (name query : Name) :
    query ∈ pushUniqueNativeName names name ↔ query ∈ names ∨ name = query := by
  unfold pushUniqueNativeName pushUnique
  split
  · rename_i h
    have hm := Array.mem_of_contains_eq_true h
    constructor
    · exact Or.inl
    · rintro (hq | he)
      · exact hq
      · exact he ▸ hm
  · simp [eq_comm]

private theorem mem_fold_pushName (names declarations : Array Name) (query : Name) :
    query ∈ declarations.foldl pushUniqueNativeName names ↔
      query ∈ names ∨ ∃ declaration ∈ declarations, declaration = query := by
  rw [← Array.foldl_toList]
  have h (xs : List Name) (names : Array Name) :
      query ∈ xs.foldl pushUniqueNativeName names ↔
        query ∈ names ∨ ∃ declaration ∈ xs, declaration = query := by
    induction xs generalizing names with
    | nil => simp
    | cons name xs ih =>
      rw [List.foldl_cons, ih, mem_pushName]
      simp [or_and_right, exists_or, or_assoc]
  simpa using h declarations.toList names

/-- Lean attachment lookup retains the base and context of each present
association and each declaration in a compiled inline source. -/
theorem mem_leanAttachments (node : NodeInventory) (name : Name) (base : Realizations.RealizationBase)
    (context : Realizations.Context) :
    (name, base, context) ∈ node.leanAttachments ↔
      (∃ association ∈ node.nativeAssociations,
        association.reference.present = true ∧ association.reference.requestName = name ∧
        association.realization = base ∧ association.context = context) ∨
      (∃ source ∈ node.sources, ∃ code, source.payload = .leanInline code ∧
        name ∈ code.definedDeclNames ∧ source.destination.realization = base ∧ source.context = context) := by
  simp only [NodeInventory.leanAttachments, Array.mem_append, Array.mem_filterMap, Array.mem_flatMap]
  apply or_congr
  · apply exists_congr
    intro association
    apply and_congr_right
    intro _
    cases h : association.reference.binding? <;>
      simp [ExternalRef.boundName?, ExternalRef.requestName, ExternalRef.present, h]
  · constructor
    · rintro ⟨source, hs, hp⟩
      cases h : source.payload <;> simp [h, Array.mem_map] at hp
      rename_i code
      rcases hp with ⟨name', hm, hn, hb, hc⟩
      exact ⟨source, hs, code, h, hn ▸ hm, hb, hc⟩
    · rintro ⟨source, hs, code, hp, hm, hb, hc⟩
      exact ⟨source, hs, by simp [hp, Array.mem_map, hm, hb, hc]⟩

/-- Missing references stay in storage and contribute no reverse index entry. -/
theorem mem_leanDecls (node : NodeInventory) (name : Name) :
    name ∈ node.leanDecls ↔
      (∃ association ∈ node.nativeAssociations,
        association.reference.present = true ∧
          association.reference.requestName = name) ∨
      (∃ source ∈ node.sources, ∃ code, source.payload = .leanInline code ∧
        ∃ declaration ∈ code.definedDeclNames, declaration = name) := by
  simp only [NodeInventory.leanDecls, mem_fold_pushName, Array.mem_empty_iff,
    false_or, Array.mem_map]
  constructor
  · rintro ⟨_, ⟨⟨decl, base, context⟩, h, rfl⟩, hd⟩
    rcases (mem_leanAttachments node decl base context).mp h with
      ⟨association, ha, hp, hn, _⟩ | ⟨source, hs, code, hc, hm, _⟩
    · exact Or.inl ⟨association, ha, hp, hn ▸ hd⟩
    · exact Or.inr ⟨source, hs, code, hc, decl, hm, hd⟩
  · rintro (⟨association, ha, hp, hd⟩ | ⟨source, hs, code, hc, decl, hm, hd⟩)
    · exact ⟨association.reference.requestName, ⟨_, (mem_leanAttachments _ _ _ _).mpr
          (Or.inl ⟨association, ha, hp, rfl, rfl, rfl⟩), rfl⟩, hd⟩
    · exact ⟨decl, ⟨_, (mem_leanAttachments _ _ _ _).mpr
          (Or.inr ⟨source, hs, code, hc, hm, rfl, rfl⟩), rfl⟩, hd⟩

/-- Every projected request has a matching exact input, including missing requests. -/
theorem associatedExternalRefs_iff (node : NodeInventory) (key : Name × Bool) :
    (∃ ref ∈ node.associatedExternalRefs, ref.snapshotKey = key) ↔
      ∃ association ∈ node.nativeAssociations, association.reference.snapshotKey = key := by
  rw [NodeInventory.associatedExternalRefs, ExternalRef.mergeSnapshots_identity_iff]
  simp only [Array.empty_append, NodeInventory.externalAssociationSnapshots, Array.mem_map]
  constructor
  · rintro ⟨_, ⟨a, ha, rfl⟩, h⟩
    exact ⟨a, ha, h⟩
  · rintro ⟨a, ha, h⟩
    exact ⟨_, ⟨a, ha, rfl⟩, h⟩

end Informal.Data.NodeInventory
