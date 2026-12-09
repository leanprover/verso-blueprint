/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Translations

/-! A reference model for the N1c admission and validation rules. Binding
identities are structural preimages. The freshness law requires no assumption
about SHA-256 injectivity. Evaluation takes an explicit traversal budget, so
exhausted or cyclic prerequisite paths fail closed. -/

namespace N1cReferenceKernel

open Lean Informal.Realizations Informal.Translations
open Informal.Validation (Status)

structure Registration where
  key : RealizationKey
  contentHash : Option String
  checked : Bool := false

structure Kernel where
  nodes : List Name
  /-- Effective planning vocabulary scoped by origin and format. -/
  vocab : Vocab
  baseClassifications : List (RealizationBase × List Name)
  registrations : List Registration
  uses : List (RealizationKey × RealizationKey)

private def uniqueValue [BEq α] (values : List α) : Option α :=
  match values with
  | [] => none
  | value :: rest => if rest.all (· == value) then some value else none

private theorem uniqueValue_eq_some [BEq α] [LawfulBEq α] (xs : List α) (value : α) :
    uniqueValue xs = some value ↔ value ∈ xs ∧ ∀ x ∈ xs, x = value := by
  cases xs with
  | nil => simp [uniqueValue]
  | cons first rest =>
    simp only [uniqueValue, List.all_eq_true, beq_iff_eq, List.mem_cons]
    split
    · rename_i all
      have sameFirst (x : α) (hx : x ∈ rest) := beq_iff_eq.mp (List.all_eq_true.mp all x hx)
      constructor
      · intro same
        have eq := Option.some.inj same
        subst value
        exact ⟨Or.inl rfl, fun x hx => hx.elim id (sameFirst x)⟩
      · intro h
        rw [h.2 first (Or.inl rfl)]
    · rename_i notAll
      constructor
      · simp
      · intro h
        have all : rest.all (· == first) = true := List.all_eq_true.mpr fun x hx =>
          beq_iff_eq.mpr ((h.2 x (Or.inr hx)).trans (h.2 first (Or.inl rfl)).symm)
        exact False.elim (notAll all)

private theorem uniqueValue_congr [BEq α] [LawfulBEq α] {xs ys : List α}
    (h : ∀ a, a ∈ xs ↔ a ∈ ys) : uniqueValue xs = uniqueValue ys := by
  have same (a : α) : uniqueValue xs = some a ↔ uniqueValue ys = some a := by
    rw [uniqueValue_eq_some, uniqueValue_eq_some]
    simp only [h]
  cases left : uniqueValue xs
  · cases right : uniqueValue ys with
    | none => rfl
    | some a => have := (same a).mpr right; simp [left] at this
  · exact ((same _).mp left).symm

def Kernel.entries (kernel : Kernel) (key : RealizationKey) : List Registration :=
  kernel.registrations.filter (·.key == key)

def Kernel.present (kernel : Kernel) (key : RealizationKey) : Bool :=
  !(kernel.entries key).isEmpty

def Kernel.contents (kernel : Kernel) (key : RealizationKey) : List (String × Bool) :=
  (kernel.entries key).filterMap fun entry => entry.contentHash.map (·, entry.checked)

/-- A content-bearing entry supersedes a stub. Incompatible content cannot
acquire one owner by appearing earlier in the registration list. -/
def Kernel.content (kernel : Kernel) (key : RealizationKey) : Option (String × Bool) :=
  uniqueValue (kernel.contents key)

def Kernel.admitsRealization (kernel : Kernel) (key : RealizationKey) : Bool :=
  kernel.present key && ((kernel.contents key).isEmpty || (kernel.content key).isSome)

def Kernel.known (kernel : Kernel) (key : RealizationKey) : Bool :=
  !key.origin.isAnonymous && !key.format.isAnonymous && !key.role.isAnonymous &&
    kernel.vocab.entries.toList.any (fun entry =>
      entry.origin == key.origin && entry.format == key.format && entry.roles.contains key.role)

def Kernel.inapplicable (kernel : Kernel) (key : RealizationKey) : Bool :=
  kernel.baseClassifications.any fun (base, roles) => base == key.base && !roles.contains key.role

def Kernel.endpointIssue (kernel : Kernel) (key : RealizationKey) : Option String :=
  if !kernel.nodes.contains key.node then some DiagnosticCode.missingNode
  else if key.origin.isAnonymous || key.format.isAnonymous || key.role.isAnonymous ||
      (!kernel.present key && !kernel.known key) then some DiagnosticCode.unknownVocabulary
  else if !kernel.present key && kernel.inapplicable key then some DiagnosticCode.roleNotApplicable
  else none

def Kernel.prerequisites (kernel : Kernel) (key : RealizationKey) : List RealizationKey :=
  let statement :=
    if key.format == `lean && (key.role == `proof || key.role == `implementation) then
      [{ key with role := `statement }]
    else []
  statement ++ kernel.uses.filterMap fun (source, target) =>
    if source == key then some target else none

def Kernel.localPassed (kernel : Kernel) (key : RealizationKey) : Bool :=
  (kernel.content key).any (·.2)

def Kernel.nativeResult (kernel : Kernel) : Nat → RealizationKey → Status
  | 0, _ => .blocked
  | fuel + 1, key =>
    if (kernel.content key).isSome &&
        (kernel.prerequisites key).all (fun p => decide (kernel.nativeResult fuel p = .complete)) then
      if kernel.localPassed key then .complete else .pending
    else .blocked

def Kernel.nativeBlockers (kernel : Kernel) (fuel : Nat) (key : RealizationKey) :
    RealizationKey → Prop :=
  fun p => p ∈ kernel.prerequisites key ∧ kernel.nativeResult fuel p ≠ .complete

structure BoundEndpoint where
  endpoint : Endpoint
  contentHash : String
  deriving DecidableEq

structure Binding where
  key : TranslationKey
  source : List BoundEndpoint
  target : List BoundEndpoint
  deriving DecidableEq

def Kernel.bindEndpoint (kernel : Kernel) (endpoint : Endpoint) : Option BoundEndpoint :=
  (kernel.content endpoint.realization).map fun (hash, _) => ⟨endpoint, hash⟩

def Kernel.bindingFor (kernel : Kernel) (relation : Translation) : Option Binding := do
  let source ← relation.source.toList.mapM kernel.bindEndpoint
  let target ← relation.target.toList.mapM kernel.bindEndpoint
  return ⟨relation.key, source, target⟩

def reviewPassed (current saved : Option Binding) : Bool :=
  current.isSome && decide (current = saved)

structure TranslationBlockers where
  missingRealizations : List RealizationKey
  missingContents : List RealizationKey
  unfinishedTargets : List (RealizationKey × Status)
  incompleteReview : Bool

def Kernel.translationBlockers (kernel : Kernel) (fuel : Nat) (relation : Translation)
    (requireReview : Bool) (saved : Option Binding) : TranslationBlockers :=
  let keys := (relation.source ++ relation.target).toList.map (·.realization)
  {
    missingRealizations := keys.filter (!kernel.present ·)
    missingContents := keys.filter fun key => kernel.present key && (kernel.content key).isNone
    unfinishedTargets := relation.target.toList.filterMap fun endpoint =>
      let status := kernel.nativeResult fuel endpoint.realization
      if endpoint.role == .semantic && status != .complete then some (endpoint.realization, status) else none
    incompleteReview := requireReview && !reviewPassed (kernel.bindingFor relation) saved }

def Kernel.formalizationResult (kernel : Kernel) (fuel : Nat) (relation : Translation)
    (requireReview : Bool) (saved : Option Binding) : Status :=
  let blockers := kernel.translationBlockers fuel relation requireReview saved
  if !relation.source.any (·.role == .semantic) || !relation.target.any (·.role == .semantic) ||
      (kernel.bindingFor relation).isNone ||
      blockers.unfinishedTargets.any (fun (_, status) => status == .blocked || status == .unassessed) then
    .blocked
  else if !blockers.unfinishedTargets.isEmpty || blockers.incompleteReview then .pending
  else .complete

/-- Agreement concerns raw input facts. Closure over gating prerequisites is
required separately, and every endpoint, including context, must be in the slice. -/
structure SliceAgreement (before after : Kernel) (slice : RealizationKey → Prop) : Prop where
  nodes : ∀ key, slice key → before.nodes.contains key.node = after.nodes.contains key.node
  vocab : ∀ key, slice key → before.known key = after.known key
  roles : ∀ key, slice key → before.inapplicable key = after.inapplicable key
  registrations : ∀ entry, slice entry.key → (entry ∈ before.registrations ↔ entry ∈ after.registrations)
  uses : ∀ key target, slice key → ((key, target) ∈ before.uses ↔ (key, target) ∈ after.uses)

def Closed (kernel : Kernel) (slice : RealizationKey → Prop) : Prop :=
  ∀ key, slice key → ∀ p ∈ kernel.prerequisites key, slice p

private theorem isEmpty_congr {xs ys : List α} (same : ∀ a, a ∈ xs ↔ a ∈ ys) :
    xs.isEmpty = ys.isEmpty := by
  apply Bool.eq_iff_iff.mpr
  simp only [List.isEmpty_iff, List.eq_nil_iff_forall_not_mem, same]

private theorem SliceAgreement.entries {before after : Kernel} {slice : RealizationKey → Prop}
    (h : SliceAgreement before after slice) {key : RealizationKey} (hk : slice key) (entry : Registration) :
    entry ∈ before.entries key ↔ entry ∈ after.entries key := by
  simp only [Kernel.entries, List.mem_filter, beq_iff_eq]
  by_cases same : entry.key = key
  · simp [same, h.registrations entry (same.symm ▸ hk)]
  · simp [same]

private theorem SliceAgreement.contents {before after : Kernel} {slice : RealizationKey → Prop}
    (h : SliceAgreement before after slice) {key : RealizationKey} (hk : slice key) (value : String × Bool) :
    value ∈ before.contents key ↔ value ∈ after.contents key := by
  simp only [Kernel.contents, List.mem_filterMap, h.entries hk]

private theorem SliceAgreement.content {before after : Kernel} {slice : RealizationKey → Prop}
    (h : SliceAgreement before after slice) {key : RealizationKey} (hk : slice key) :
    before.content key = after.content key :=
  uniqueValue_congr (h.contents hk)

private theorem SliceAgreement.present {before after : Kernel} {slice : RealizationKey → Prop}
    (h : SliceAgreement before after slice) {key : RealizationKey} (hk : slice key) :
    before.present key = after.present key := by
  simp only [Kernel.present, isEmpty_congr (h.entries hk)]

private theorem SliceAgreement.endpointIssue {before after : Kernel} {slice : RealizationKey → Prop}
    (h : SliceAgreement before after slice) {key : RealizationKey} (hk : slice key) :
    before.endpointIssue key = after.endpointIssue key := by
  simp only [Kernel.endpointIssue, h.nodes key hk, h.vocab key hk, h.present hk, h.roles key hk]

private theorem SliceAgreement.prerequisites {before after : Kernel} {slice : RealizationKey → Prop}
    (h : SliceAgreement before after slice) {key : RealizationKey} (hk : slice key) (p : RealizationKey) :
    p ∈ before.prerequisites key ↔ p ∈ after.prerequisites key := by
  simp only [Kernel.prerequisites, List.mem_append, List.mem_filterMap]
  apply or_congr_right
  constructor <;> rintro ⟨⟨source, target⟩, mem, selected⟩ <;>
    by_cases same : source = key <;> simp [same] at selected
  · exact ⟨(key, p), (h.uses key p hk).mp (by simpa [same, selected] using mem), by simp⟩
  · exact ⟨(key, p), (h.uses key p hk).mpr (by simpa [same, selected] using mem), by simp⟩

private theorem SliceAgreement.nativeResult {before after : Kernel} {slice : RealizationKey → Prop}
    (h : SliceAgreement before after slice) (closed : Closed before slice)
    (fuel : Nat) {key : RealizationKey} (hk : slice key) :
    before.nativeResult fuel key = after.nativeResult fuel key := by
  induction fuel generalizing key with
  | zero => rfl
  | succ fuel ih =>
    have same : (before.prerequisites key).all (fun p => decide (before.nativeResult fuel p = .complete)) =
        (after.prerequisites key).all (fun p => decide (after.nativeResult fuel p = .complete)) := by
      apply Bool.eq_iff_iff.mpr
      simp only [List.all_eq_true, ← h.prerequisites hk]
      exact ⟨fun pass p hp => ih (closed key hk p hp) ▸ pass p hp,
        fun pass p hp => (ih (closed key hk p hp)).symm ▸ pass p hp⟩
    rw [Kernel.nativeResult, Kernel.nativeResult, same]
    simp only [Kernel.localPassed, h.content hk]
    rfl

private theorem mapM_congr_on {xs : List α} {f g : α → Option β}
    (h : ∀ x ∈ xs, f x = g x) : xs.mapM f = xs.mapM g := by
  induction xs with
  | nil => rfl
  | cons x xs ih =>
    simp only [List.mapM_cons, h x (by simp), ih (fun y hy => h y (by simp [hy]))]

private theorem SliceAgreement.bindingFor {before after : Kernel} {slice : RealizationKey → Prop}
    (h : SliceAgreement before after slice) (relation : Translation)
    (endpoints : ∀ e ∈ (relation.source ++ relation.target).toList, slice e.realization) :
    before.bindingFor relation = after.bindingFor relation := by
  have same {es : List Endpoint} (hs : ∀ e ∈ es, slice e.realization) :
      es.mapM before.bindEndpoint = es.mapM after.bindEndpoint :=
    mapM_congr_on fun e he => by simp only [Kernel.bindEndpoint, h.content (hs e he)]
  simp only [Kernel.bindingFor,
    same (es := relation.source.toList) (fun e he => endpoints e (by simp [he])),
    same (es := relation.target.toList) (fun e he => endpoints e (by simp [he]))]

private theorem filterMap_congr_on {xs : List α} {f g : α → Option β}
    (h : ∀ x ∈ xs, f x = g x) : xs.filterMap f = xs.filterMap g := by
  induction xs with
  | nil => rfl
  | cons x xs ih =>
    simp only [List.filterMap_cons, h x (by simp), ih (fun y hy => h y (by simp [hy]))]

private theorem SliceAgreement.translationBlockers {before after : Kernel} {slice : RealizationKey → Prop}
    (h : SliceAgreement before after slice) (closed : Closed before slice)
    (fuel : Nat) (relation : Translation) (requireReview : Bool) (saved : Option Binding)
    (endpoints : ∀ e ∈ (relation.source ++ relation.target).toList, slice e.realization) :
    before.translationBlockers fuel relation requireReview saved =
      after.translationBlockers fuel relation requireReview saved := by
  have keys : ∀ key ∈ ((relation.source ++ relation.target).toList.map Endpoint.realization), slice key := by
    intro key hk
    obtain ⟨endpoint, he, rfl⟩ := List.mem_map.mp hk
    exact endpoints endpoint he
  simp only [Kernel.translationBlockers, h.bindingFor relation endpoints]
  congr 1
  · apply List.filter_congr; intro key hk; rw [h.present (keys key hk)]
  · apply List.filter_congr; intro key hk; rw [h.present (keys key hk), h.content (keys key hk)]
  · apply filterMap_congr_on; intro e he
    rw [h.nativeResult closed fuel (endpoints e (by simp [he]))]

/-- Endpoints and the transitive closure of gating edges are part of the slice.
Outside registrations and edges cannot change its admission, binding or result. -/
theorem originNonInterference (before after : Kernel) (slice : RealizationKey → Prop)
    (fixedNodes : before.nodes = after.nodes) (fixedVocab : before.vocab = after.vocab)
    (fixedRoles : before.baseClassifications = after.baseClassifications)
    (registrations : ∀ entry, slice entry.key → (entry ∈ before.registrations ↔ entry ∈ after.registrations))
    (uses : ∀ key target, slice key → ((key, target) ∈ before.uses ↔ (key, target) ∈ after.uses))
    (closed : Closed before slice) (fuel : Nat) :
    (∀ key, slice key → before.endpointIssue key = after.endpointIssue key ∧
      before.content key = after.content key ∧ before.nativeResult fuel key = after.nativeResult fuel key) ∧
    ∀ relation requireReview saved,
      (∀ e ∈ (relation.source ++ relation.target).toList, slice e.realization) →
      before.bindingFor relation = after.bindingFor relation ∧
      before.translationBlockers fuel relation requireReview saved =
        after.translationBlockers fuel relation requireReview saved ∧
      before.formalizationResult fuel relation requireReview saved =
        after.formalizationResult fuel relation requireReview saved := by
  let h : SliceAgreement before after slice := {
    nodes := fun _ _ => by rw [fixedNodes]
    vocab := fun _ _ => by simp only [Kernel.known, fixedVocab]
    roles := fun _ _ => by simp only [Kernel.inapplicable, fixedRoles]
    registrations, uses }
  refine ⟨fun key hk => ⟨h.endpointIssue hk, h.content hk, h.nativeResult closed fuel hk⟩, ?_⟩
  intro relation requireReview saved endpoints
  have binding := h.bindingFor relation endpoints
  have blockers := h.translationBlockers closed fuel relation requireReview saved endpoints
  exact ⟨binding, blockers, by simp only [Kernel.formalizationResult, binding, blockers]⟩

/-- Permutations preserve vocabulary membership and complete classification
evidence. The returned native blocker set is extensional. -/
theorem orderIndependence (a b : Kernel)
    (nodes : a.nodes.Perm b.nodes)
    (vocab : a.vocab.entries.toList.Perm b.vocab.entries.toList)
    (classifications : a.baseClassifications.Perm b.baseClassifications)
    (registrations : a.registrations.Perm b.registrations) (uses : a.uses.Perm b.uses)
    (fuel : Nat) :
    (∀ key, a.known key = b.known key ∧ a.admitsRealization key = b.admitsRealization key ∧
      a.endpointIssue key = b.endpointIssue key ∧ a.content key = b.content key ∧
      a.nativeResult fuel key = b.nativeResult fuel key ∧ a.nativeBlockers fuel key = b.nativeBlockers fuel key) ∧
    ∀ relation requireReview saved, a.bindingFor relation = b.bindingFor relation ∧
      a.translationBlockers fuel relation requireReview saved = b.translationBlockers fuel relation requireReview saved ∧
      a.formalizationResult fuel relation requireReview saved = b.formalizationResult fuel relation requireReview saved := by
  let h : SliceAgreement a b (fun _ => True) := {
    nodes := fun _ _ => by simp only [List.contains_eq_mem, nodes.mem_iff]
    vocab := fun _ _ => by simp only [Kernel.known, vocab.any_eq]
    roles := fun _ _ => classifications.any_eq
    registrations := fun _ _ => registrations.mem_iff
    uses := fun _ _ _ => uses.mem_iff }
  have closed : Closed a (fun _ => True) := fun _ _ _ _ => trivial
  have native (key : RealizationKey) := h.nativeResult closed fuel (key := key) trivial
  constructor
  · intro key
    refine ⟨h.vocab key trivial, ?_, h.endpointIssue (key := key) trivial, h.content (key := key) trivial,
      native key, ?_⟩
    · simp only [Kernel.admitsRealization, h.present (key := key) trivial, h.content (key := key) trivial,
        isEmpty_congr (h.contents (key := key) trivial)]
    · funext p
      simp only [Kernel.nativeBlockers, h.prerequisites (key := key) trivial, native]
  · intro relation requireReview saved
    have binding := h.bindingFor relation (fun _ _ => trivial)
    have blockers := h.translationBlockers closed fuel relation requireReview saved (fun _ _ => trivial)
    exact ⟨binding, blockers, by simp only [Kernel.formalizationResult, binding, blockers]⟩

private theorem nativeBlockedOfAbsent (kernel : Kernel) (key : RealizationKey)
    (absent : kernel.content key = none) (fuel : Nat) : kernel.nativeResult fuel key = .blocked := by
  cases fuel <;> simp [Kernel.nativeResult, absent]

private theorem mapM_fails_of_mem {xs : List α} {f : α → Option β} {x : α}
    (mem : x ∈ xs) (fails : f x = none) : xs.mapM f = none := by
  induction xs with
  | nil => simp at mem
  | cons y ys ih =>
    rcases List.mem_cons.mp mem with rfl | mem
    · simp [fails]
    · cases h : f y <;> simp [List.mapM_cons, h, ih mem]

private theorem bindingFails {kernel : Kernel} {relation : Translation} {endpoint : Endpoint}
    (mem : endpoint ∈ (relation.source ++ relation.target).toList)
    (fails : kernel.bindEndpoint endpoint = none) : kernel.bindingFor relation = none := by
  rw [Array.toList_append, List.mem_append] at mem
  rcases mem with source | target
  · simp [Kernel.bindingFor, mapM_fails_of_mem source fails]
  · cases h : relation.source.toList.mapM kernel.bindEndpoint <;>
      simp [Kernel.bindingFor, h, mapM_fails_of_mem target fails]

/-- These implications describe disjoint branches of the structural ladder.
A valid absent endpoint has no selection and blocks native evaluation. -/
theorem structuralLadderSeparation (kernel : Kernel) (key : RealizationKey) (fuel : Nat)
    (validOrigin : key.origin.isAnonymous = false)
    (validFormat : key.format.isAnonymous = false) (validRole : key.role.isAnonymous = false) :
    (kernel.nodes.contains key.node = false → kernel.endpointIssue key = some DiagnosticCode.missingNode) ∧
    (kernel.nodes.contains key.node = true → kernel.present key = false → kernel.known key = false →
      kernel.endpointIssue key = some DiagnosticCode.unknownVocabulary) ∧
    (kernel.nodes.contains key.node = true → kernel.known key = true → kernel.present key = false →
      kernel.inapplicable key = true → kernel.endpointIssue key = some DiagnosticCode.roleNotApplicable) ∧
    (kernel.nodes.contains key.node = true → kernel.present key = true →
      kernel.endpointIssue key = none) ∧
    (kernel.nodes.contains key.node = true → kernel.known key = true → kernel.present key = false →
      kernel.inapplicable key = false → kernel.endpointIssue key = none ∧
      (∀ role, kernel.bindEndpoint ⟨key, role⟩ = none) ∧ kernel.nativeResult fuel key = .blocked ∧
      ∀ relation requireReview saved,
        (∃ e ∈ (relation.source ++ relation.target).toList, e.realization = key) →
        kernel.bindingFor relation = none ∧
        key ∈ (kernel.translationBlockers fuel relation requireReview saved).missingRealizations ∧
        kernel.formalizationResult fuel relation requireReview saved = .blocked) := by
  refine ⟨by intros; simp_all [Kernel.endpointIssue], by intros; simp_all [Kernel.endpointIssue],
    by intros; simp_all [Kernel.endpointIssue], by intros; simp_all [Kernel.endpointIssue], ?_⟩
  intro node known absent applicable
  have empty : kernel.entries key = [] := by simpa [Kernel.present] using absent
  have content : kernel.content key = none := by simp [Kernel.content, Kernel.contents, empty, uniqueValue]
  refine ⟨by simpa [Kernel.endpointIssue, known, absent, applicable, validOrigin, validFormat, validRole] using node,
    fun _ => by simp [Kernel.bindEndpoint, content], nativeBlockedOfAbsent kernel key content fuel, ?_⟩
  rintro relation requireReview saved ⟨endpoint, mem, keyEq⟩
  have noBinding : kernel.bindingFor relation = none :=
    bindingFails mem (by simp [Kernel.bindEndpoint, keyEq, content])
  refine ⟨noBinding, ?_, by simp [Kernel.formalizationResult, noBinding]⟩
  simp only [Kernel.translationBlockers, List.mem_filter, List.mem_map, absent, Bool.not_false, and_true]
  exact ⟨endpoint, mem, keyEq⟩

private theorem mapM_at {xs : List α} {ys : List β} {f : α → Option β} {slot : Nat} {x : α}
    (atSlot : xs[slot]? = some x) (mapped : xs.mapM f = some ys) : ys[slot]? = f x := by
  induction xs generalizing ys slot with
  | nil => simp at atSlot
  | cons y ys' ih =>
    cases hy : f y <;> cases ht : ys'.mapM f <;> simp [hy, ht] at mapped
    subst ys
    cases slot with
    | zero =>
      simp at atSlot
      simpa [atSlot] using hy.symm
    | succ slot => exact ih (slot := slot) atSlot ht

def translationEndpoints (relation : Translation) (source : Bool) : List Endpoint :=
  (if source then relation.source else relation.target).toList

private def Binding.endpoints (bound : Binding) (source : Bool) : List BoundEndpoint :=
  if source then bound.source else bound.target

private theorem boundEndpointAt (kernel : Kernel) (relation : Translation) (source : Bool)
    {slot : Nat} {endpoint : Endpoint} {binding : Binding}
    (atSlot : (translationEndpoints relation source)[slot]? = some endpoint)
    (bound : kernel.bindingFor relation = some binding) :
    (binding.endpoints source)[slot]? = kernel.bindEndpoint endpoint := by
  cases h₁ : relation.source.toList.mapM kernel.bindEndpoint <;>
    cases h₂ : relation.target.toList.mapM kernel.bindEndpoint <;>
    simp [Kernel.bindingFor, h₁, h₂] at bound
  subst binding
  cases source
  · exact mapM_at (by simpa [translationEndpoints] using atSlot) h₂
  · exact mapM_at (by simpa [translationEndpoints] using atSlot) h₁

/-- A changed content hash or role at a bound endpoint slot rejects the old
approval. Native results depend only on the closed slice of checked inputs. -/
theorem reviewFreshnessAndKernelIsolation (before after : Kernel) (former current : Translation)
    (source : Bool) (slot : Nat) (old new : Endpoint) (saved : Binding)
    (oldAt : (translationEndpoints former source)[slot]? = some old) (newAt : (translationEndpoints current source)[slot]? = some new)
    (approved : before.bindingFor former = some saved)
    (changed : old.role ≠ new.role ∨
      (before.content old.realization).map Prod.fst ≠ (after.content new.realization).map Prod.fst)
    (slice : RealizationKey → Prop) (agree : SliceAgreement before after slice)
    (closed : Closed before slice) (fuel : Nat) :
    reviewPassed (after.bindingFor current) (some saved) = false ∧
      ∀ key, slice key → before.nativeResult fuel key = after.nativeResult fuel key := by
  refine ⟨?_, fun _ hk => agree.nativeResult closed fuel hk⟩
  have changedBinding : after.bindingFor current ≠ some saved := by
    intro stillBound
    have same := (boundEndpointAt before former source oldAt approved).symm.trans
      (boundEndpointAt after current source newAt stillBound)
    cases h₁ : before.content old.realization with
    | none =>
      have mem : old ∈ (former.source ++ former.target).toList := by
        have h := List.mem_of_getElem? oldAt
        cases source <;> simp_all [translationEndpoints]
      rw [bindingFails mem (by simp [Kernel.bindEndpoint, h₁])] at approved
      contradiction
    | some v =>
      cases h₂ : after.content new.realization <;>
        simp [Kernel.bindEndpoint, h₁, h₂] at same
      exact changed.elim (fun h => h (congrArg Endpoint.role same.1)) (fun h => h (by simp [h₁, h₂, same.2]))
  cases h : after.bindingFor current <;> simp_all [reviewPassed]

private theorem completeMore (kernel : Kernel) (fuel : Nat) (key : RealizationKey)
    (complete : kernel.nativeResult fuel key = .complete) : kernel.nativeResult (fuel + 1) key = .complete := by
  induction fuel generalizing key with
  | zero => simp [Kernel.nativeResult] at complete
  | succ fuel ih =>
    rw [Kernel.nativeResult] at complete ⊢
    simp only [Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at complete ⊢
    split at complete
    · rename_i ready
      have next (p : RealizationKey) (hp : p ∈ kernel.prerequisites key) :=
        ih p (ready.2 p hp)
      have readyNext := And.intro ready.1 next
      simpa only [ite_eq_left readyNext] using complete
    · contradiction

/-- Pending native work has content, a failed local check, and fully complete
prerequisites. These prerequisites include the generated own-statement edge. -/
theorem actionabilitySoundness (kernel : Kernel) (fuel : Nat) (key : RealizationKey)
    (pending : kernel.nativeResult fuel key = .pending) :
    (kernel.content key).isSome = true ∧ kernel.localPassed key = false ∧
    ∀ p ∈ kernel.prerequisites key, kernel.nativeResult fuel p = .complete := by
  cases fuel with
  | zero => simp [Kernel.nativeResult] at pending
  | succ fuel =>
    rw [Kernel.nativeResult] at pending
    simp only [Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at pending
    split at pending
    · rename_i ready
      exact ⟨ready.1, by simpa using pending, fun p hp => completeMore kernel fuel p (ready.2 p hp)⟩
    · contradiction

/-- A stub contributes no passing local check or binding. All translations
touching its exact key are blocked, including context-only uses of that key. -/
theorem stubNonLeakage (kernel : Kernel) (key : RealizationKey)
    (present : kernel.present key = true) (stub : kernel.content key = none) :
    kernel.localPassed key = false ∧
    ∀ relation fuel requireReview saved,
      (∃ e ∈ (relation.source ++ relation.target).toList, e.realization = key) →
      kernel.bindingFor relation = none ∧
      key ∈ (kernel.translationBlockers fuel relation requireReview saved).missingContents ∧
      (kernel.translationBlockers fuel relation requireReview saved).incompleteReview = requireReview ∧
      kernel.formalizationResult fuel relation requireReview saved = .blocked := by
  refine ⟨by simp [Kernel.localPassed, stub], ?_⟩
  rintro relation fuel requireReview saved ⟨e, mem, he⟩
  have fail : kernel.bindEndpoint e = none := by simp [Kernel.bindEndpoint, he, stub]
  have noBinding := bindingFails mem fail
  refine ⟨noBinding, ?_, by simp [Kernel.translationBlockers, reviewPassed, noBinding],
    by simp [Kernel.formalizationResult, noBinding]⟩
  simp only [Kernel.translationBlockers, List.mem_filter, List.mem_map, present, stub, Option.isNone_none,
    Bool.and_self, and_true]
  exact ⟨e, mem, he⟩

end N1cReferenceKernel
