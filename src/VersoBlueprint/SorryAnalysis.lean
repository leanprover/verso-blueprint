/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean.OriginalConstKind
public import Std.Data.HashMap.Lemmas
public import VersoBlueprint.Data

public section

namespace Informal.Data

open Lean

/-- Whether a declaration has an inspectable body, no body, or a body hidden by import. -/
inductive BodyAccess where
  | available (value : Expr)
  | unavailable
  | absent

/-- A bodyless axiom view is genuinely bodyless only when Lean records its
original kind as axiom. A collector footprint can be synthesized from a hidden
axiom view when extension state is missing, so it never establishes body access.
Missing original-kind evidence remains unverified. -/
def ConstantInfo.blueprintBodyAccess (env : Environment) (info : ConstantInfo) : BodyAccess :=
  match info.value? (allowOpaque := true) with
  | some value => .available value
  | none =>
    match info with
    | .axiomInfo _ => if ConstantInfo.originalKind env info == some .axiom then .absent else .unavailable
    | _ => .absent

/-- Actual dependencies read from a checked declaration, with explicit coverage.
Cached positive footprints are observations; cached absence never grants coverage. -/
structure InspectedDeclaration where
  dependencies : Array Name := #[]
  directSorry : Bool := false
  cachedSorry : Bool := false
  unverified : Option VerificationReason := none
deriving Repr, Inhabited

/-- The graph actually inspected by the production absence checker. -/
abbrev InspectedDeclarations := Std.HashMap Name InspectedDeclaration

/-- An inspection certificate must cover the roots and every outgoing edge.
It fails on holes, hidden/missing information, or an open graph boundary. -/
def certifiedNoSorry (roots : Array Name) (declarations : InspectedDeclarations) : Bool :=
  roots.all declarations.contains && declarations.toList.all fun (name, info) =>
    name != ``sorryAx && !info.directSorry && !info.cachedSorry && info.unverified.isNone &&
      info.dependencies.all declarations.contains

/-- One actual dependency edge in the inspected production graph. -/
def InspectedDeclarations.edge (declarations : InspectedDeclarations) (source target : Name) : Prop :=
  ∃ info, declarations[source]? = some info ∧ target ∈ info.dependencies.toList

/-- Reflexive transitive reachability, expressed as membership in every closed
region. This is a specification over the production graph, not another graph model. -/
def InspectedDeclarations.reachable (declarations : InspectedDeclarations) (root target : Name) : Prop :=
  ∀ region : Name → Prop, region root →
    (∀ source target, region source → declarations.edge source target → region target) → region target

/-- The certificate establishes a closed set of inspected, hole-free declarations. -/
theorem certifiedNoSorry_closed (roots : Array Name) (declarations : InspectedDeclarations)
    (h : certifiedNoSorry roots declarations = true) :
    (∀ root ∈ roots.toList, root ∈ declarations) ∧
    (∀ source target, source ∈ declarations → declarations.edge source target → target ∈ declarations) ∧
    (∀ name ∈ declarations, name ≠ ``sorryAx) := by
  have hroots := (Bool.and_eq_true_iff.mp h).1
  have hnodes := (Bool.and_eq_true_iff.mp h).2
  have checked (name : Name) (info : InspectedDeclaration)
      (hget : declarations[name]? = some info) :=
    List.all_eq_true.mp hnodes (name, info)
      (Std.HashMap.mem_toList_iff_getElem?_eq_some.mpr hget)
  constructor
  · intro root hroot
    exact Std.HashMap.contains_iff_mem.mp (List.all_eq_true.mp (by simpa using hroots) root hroot)
  constructor
  · intro source target _ hedge
    obtain ⟨info, hget, hdep⟩ := hedge
    have hdeps := (Bool.and_eq_true_iff.mp (checked source info hget)).2
    exact Std.HashMap.contains_iff_mem.mp (List.all_eq_true.mp (by simpa using hdeps) target hdep)
  · intro name hmem
    obtain ⟨info, hget⟩ := Option.isSome_iff_exists.mp (Std.HashMap.mem_iff_isSome_getElem?.mp hmem)
    have hn := (Bool.and_eq_true_iff.mp (Bool.and_eq_true_iff.mp (Bool.and_eq_true_iff.mp
      (Bool.and_eq_true_iff.mp (checked name info hget)).1).1).1).1
    simpa using hn

/-- Every member of the certified closed region has a hole-free dependency
closure, including members reached as dependencies of an explicit root. -/
theorem certifiedNoSorry_not_reachable_of_mem (roots : Array Name) (declarations : InspectedDeclarations)
    (h : certifiedNoSorry roots declarations = true) (root : Name) (hroot : root ∈ declarations) :
    ¬declarations.reachable root ``sorryAx := by
  intro hreach
  obtain ⟨_, hclosed, hnoSorry⟩ := certifiedNoSorry_closed roots declarations h
  have hmem := hreach (fun name => name ∈ declarations) hroot hclosed
  exact hnoSorry ``sorryAx hmem rfl

/-- Core soundness law for an explicit root. -/
theorem certifiedNoSorry_not_reachable (roots : Array Name) (declarations : InspectedDeclarations)
    (h : certifiedNoSorry roots declarations = true) (root : Name) (hroot : root ∈ roots.toList) :
    ¬declarations.reachable root ``sorryAx :=
  certifiedNoSorry_not_reachable_of_mem roots declarations h root
    ((certifiedNoSorry_closed roots declarations h).1 root hroot)

/-- An inspection certificate relative to an already-certified closed region `verified`.
Every newly inspected node must be hole-free and every outgoing edge must land
either in `verified` or in `declarations`. -/
def certifiedNoSorryModulo (verified : InspectedDeclarations) (roots : Array Name)
    (declarations : InspectedDeclarations) : Bool :=
  roots.all (fun name => verified.contains name || declarations.contains name) &&
    declarations.toList.all fun (name, info) =>
      name != ``sorryAx && !info.directSorry && !info.cachedSorry && info.unverified.isNone &&
        info.dependencies.all fun dep => verified.contains dep || declarations.contains dep

/-- Merge a newly certified delta into an existing certified closed region without
overwriting existing entries in `verified`. -/
def mergeCertified (verified delta : InspectedDeclarations) : InspectedDeclarations :=
  delta.fold (fun acc name info => if acc.contains name then acc else acc.insert name info) verified

private def mergeCertifiedList (entries : List (Name × InspectedDeclaration))
    (acc : InspectedDeclarations) : InspectedDeclarations :=
  entries.foldl (fun m (name, info) => if m.contains name then m else m.insert name info) acc

private theorem mergeCertified_eq_list (verified delta : InspectedDeclarations) :
    mergeCertified verified delta = mergeCertifiedList delta.toList verified := by
  unfold mergeCertified mergeCertifiedList
  simpa using (Std.HashMap.fold_eq_foldl_toList (m := delta) (init := verified)
    (f := fun acc name info => if acc.contains name then acc else acc.insert name info))

private theorem mem_mergeCertifiedList_of_mem_acc (entries : List (Name × InspectedDeclaration))
    (acc : InspectedDeclarations) {x : Name} (hx : x ∈ acc) :
    x ∈ mergeCertifiedList entries acc := by
  induction entries generalizing acc with
  | nil => exact hx
  | cons entry rest ih =>
    rcases entry with ⟨k, v⟩
    simp only [mergeCertifiedList, List.foldl_cons]
    apply ih
    split
    · exact hx
    · exact Std.HashMap.mem_insert.mpr (Or.inr hx)

private theorem mem_mergeCertifiedList_of_mem_entries (entries : List (Name × InspectedDeclaration))
    (acc : InspectedDeclarations) {entry : Name × InspectedDeclaration} (he : entry ∈ entries) :
    entry.1 ∈ mergeCertifiedList entries acc := by
  induction entries generalizing acc with
  | nil => contradiction
  | cons head rest ih =>
    rcases head with ⟨k, v⟩
    simp only [mergeCertifiedList, List.foldl_cons]
    rcases List.mem_cons.mp he with rfl | hrest
    · apply mem_mergeCertifiedList_of_mem_acc
      split
      · rename_i hcontains
        exact Std.HashMap.contains_iff_mem.mp hcontains
      · exact Std.HashMap.mem_insert.mpr (Or.inl (BEq.refl k))
    · exact ih _ hrest

private theorem mergeCertifiedList_all (P : Name → InspectedDeclaration → Prop)
    (entries : List (Name × InspectedDeclaration)) (acc : InspectedDeclarations)
    (hAcc : ∀ k v, acc[k]? = some v → P k v)
    (hEntries : ∀ entry ∈ entries, P entry.1 entry.2) :
    ∀ k v, (mergeCertifiedList entries acc)[k]? = some v → P k v := by
  induction entries generalizing acc with
  | nil => exact hAcc
  | cons head rest ih =>
    rcases head with ⟨k0, v0⟩
    simp only [mergeCertifiedList, List.foldl_cons]
    apply ih
    · intro k v hget
      split at hget
      · exact hAcc k v hget
      · rw [Std.HashMap.getElem?_insert] at hget
        by_cases hk : k0 == k
        · simp only [hk, ↓reduceIte, Option.some.injEq] at hget
          have heq : k0 = k := beq_iff_eq.mp hk
          subst heq
          subst hget
          exact hEntries (k0, v0) (List.mem_cons_self ..)
        · simp only [hk, Bool.false_eq_true, ↓reduceIte] at hget
          exact hAcc k v hget
    · intro entry he
      exact hEntries entry (List.mem_cons_of_mem _ he)

/-- Union-closure law: merging a relative certificate `delta` into a certified closed
region `verified` produces a certified closed region covering `roots`. -/
theorem certifiedNoSorry_mergeCertified (verified delta : InspectedDeclarations) (roots : Array Name)
    (hVerified : certifiedNoSorry #[] verified = true)
    (hDelta : certifiedNoSorryModulo verified roots delta = true) :
    certifiedNoSorry roots (mergeCertified verified delta) = true := by
  have hVNodes := (Bool.and_eq_true_iff.mp hVerified).2
  have hDRoots := (Bool.and_eq_true_iff.mp hDelta).1
  have hDNodes := (Bool.and_eq_true_iff.mp hDelta).2
  have hMemUnion : ∀ x, (verified.contains x || delta.contains x) = true →
      (mergeCertified verified delta).contains x = true := by
    intro x hx
    rw [mergeCertified_eq_list]
    apply Std.HashMap.contains_iff_mem.mpr
    rcases Bool.or_eq_true_iff.mp hx with hv | hd
    · exact mem_mergeCertifiedList_of_mem_acc delta.toList verified
        (Std.HashMap.contains_iff_mem.mp hv)
    · have hmem : x ∈ delta := Std.HashMap.contains_iff_mem.mp hd
      obtain ⟨info, hget⟩ := Option.isSome_iff_exists.mp (Std.HashMap.mem_iff_isSome_getElem?.mp hmem)
      exact mem_mergeCertifiedList_of_mem_entries delta.toList verified
        (Std.HashMap.mem_toList_iff_getElem?_eq_some.mpr hget)
  unfold certifiedNoSorry
  apply Bool.and_eq_true_iff.mpr
  constructor
  · apply Array.all_eq_true_iff_forall_mem.mpr
    intro root hroot
    have hr := Array.all_eq_true_iff_forall_mem.mp hDRoots root hroot
    exact hMemUnion root hr
  · apply List.all_eq_true.mpr
    intro entry hentry
    rcases entry with ⟨name, info⟩
    have hget : (mergeCertified verified delta)[name]? = some info :=
      Std.HashMap.mem_toList_iff_getElem?_eq_some.mp hentry
    rw [mergeCertified_eq_list] at hget
    let P (k : Name) (v : InspectedDeclaration) : Prop :=
      (k != ``sorryAx && !v.directSorry && !v.cachedSorry && v.unverified.isNone &&
        v.dependencies.all (mergeCertified verified delta).contains) = true
    have hAcc : ∀ k v, verified[k]? = some v → P k v := by
      intro k v hvk
      have hchk := List.all_eq_true.mp hVNodes (k, v)
        (Std.HashMap.mem_toList_iff_getElem?_eq_some.mpr hvk)
      have hflags := (Bool.and_eq_true_iff.mp hchk).1
      have hdeps := (Bool.and_eq_true_iff.mp hchk).2
      apply Bool.and_eq_true_iff.mpr
      refine ⟨hflags, Array.all_eq_true_iff_forall_mem.mpr fun dep hdep => ?_⟩
      have hd := Array.all_eq_true_iff_forall_mem.mp hdeps dep hdep
      exact hMemUnion dep (Bool.or_eq_true_iff.mpr (Or.inl hd))
    have hEntries : ∀ e ∈ delta.toList, P e.1 e.2 := by
      intro e he
      have hchk := List.all_eq_true.mp hDNodes e he
      have hflags := (Bool.and_eq_true_iff.mp hchk).1
      have hdeps := (Bool.and_eq_true_iff.mp hchk).2
      apply Bool.and_eq_true_iff.mpr
      refine ⟨hflags, Array.all_eq_true_iff_forall_mem.mpr fun dep hdep => ?_⟩
      have hd := Array.all_eq_true_iff_forall_mem.mp hdeps dep hdep
      exact hMemUnion dep hd
    exact mergeCertifiedList_all P delta.toList verified hAcc hEntries name info hget

/-- Relative soundness law: every root covered by a certified delta on top of a
certified closed region cannot reach `sorryAx` in the merged closed region. -/
theorem certifiedNoSorryModulo_not_reachable (verified delta : InspectedDeclarations)
    (roots : Array Name) (hVerified : certifiedNoSorry #[] verified = true)
    (hDelta : certifiedNoSorryModulo verified roots delta = true)
    (root : Name) (hroot : root ∈ roots.toList) :
    ¬(mergeCertified verified delta).reachable root ``sorryAx :=
  certifiedNoSorry_not_reachable roots (mergeCertified verified delta)
    (certifiedNoSorry_mergeCertified verified delta roots hVerified hDelta) root hroot

/-- Runtime result of the full inspection, before axis attribution. -/
structure SorryInspection where
  roots : Array Name := #[]
  declarations : InspectedDeclarations := {}
deriving Inhabited

def SorryInspection.isComplete (inspection : SorryInspection) : Bool :=
  certifiedNoSorry inspection.roots inspection.declarations

theorem SorryInspection.isComplete_not_reachable (inspection : SorryInspection)
    (h : inspection.isComplete = true) (root : Name)
    (hroot : root ∈ inspection.roots.toList) :
    ¬inspection.declarations.reachable root ``sorryAx :=
  certifiedNoSorry_not_reachable inspection.roots inspection.declarations h root hroot

def SorryInspection.isCompleteModulo (verified : InspectedDeclarations)
    (inspection : SorryInspection) : Bool :=
  certifiedNoSorryModulo verified inspection.roots inspection.declarations

def SorryInspection.hasSorry (inspection : SorryInspection) : Bool :=
  inspection.declarations.toList.any fun (name, info) =>
    name == ``sorryAx || info.directSorry || info.cachedSorry

def SorryInspection.verificationGaps (inspection : SorryInspection) (location : SorryWhere) :
    Array VerificationGap :=
  inspection.declarations.toList.toArray.filterMap fun (name, info) =>
    info.unverified.map fun reason => { location, declaration := name, reason }

/-- Extract every relevant expression from a checked declaration. Recursor
reduction rules and inductive constructors are included, not only owner types. -/
def declarationExpressions (info : ConstantInfo) : Array Expr :=
  let expressions := #[info.type]
  match info.value? (allowOpaque := true) with
  | some value => expressions.push value
  | none => match info with
    | .recInfo rec => expressions ++ rec.rules.toArray.map (·.rhs)
    | _ => expressions

/-- Inspect one constant. A bodyless axiom view is covered only when Lean's
original-kind metadata identifies a genuine axiom; otherwise it can hide a body.
Collector footprints supply positive sorry observations, never body coverage. -/
def inspectDeclaration [Monad m] [MonadEnv m] (name : Name) : m InspectedDeclaration := do
  let env ← getEnv
  let some info := env.checked.get.find? name
    | return { unverified := some .declarationUnavailable }
  let axioms ← match info with
    | .axiomInfo _ => collectAxioms name
    | _ => pure #[]
  let expressions := declarationExpressions info
  let mut dependencies := expressions.foldl (fun deps expression =>
    deps ++ expression.getUsedConstants) #[]
  let directSorry := dependencies.contains ``sorryAx
  if let .inductInfo induct := info then
    dependencies := dependencies ++ induct.ctors.toArray
  if let .recInfo rec := info then
    dependencies := dependencies ++ rec.all.toArray ++ rec.rules.toArray.map (·.ctor)
  let unverified :=
    if expressions.any (fun expression => expression.hasMVar || expression.hasFVar) then
      some .uncheckedExpression
    else match ConstantInfo.blueprintBodyAccess env info with
      | .unavailable => some .bodyUnavailable
      | _ => none
  return {
    dependencies
    directSorry
    cachedSorry := axioms.contains ``sorryAx
    unverified
  }

/-- Work done by the sorry inspector. Edge visits count edges enqueued in the
walk, including edges to names already visited. Certificate scans count calls
to the closed-graph predicate, which may short-circuit on blockers. -/
structure SorryInspectionWork where
  declarationInspections : Nat := 0
  edgeVisits : Nat := 0
  certificateScans : Nat := 0
  deriving Inhabited, Repr

/-- The immediate inspection cache holds checked graph nodes and flags. Each
walk still constructs its own reachable region, including on cache hits. -/
structure SorryInspectionState where
  inspected : InspectedDeclarations := {}
  work : SorryInspectionWork := {}

abbrev SorryInspectionM (m : Type → Type) := StateT SorryInspectionState m

/-- Breadth-first inspection of actual checked dependencies relative to a
caller-supplied certified boundary `verified`. Kept private so public callers
cannot forge an unverified or cross-environment skip boundary. -/
private def inspectSorryDependenciesRaw [Monad m] [MonadEnv m] (roots : Array Name)
    (stopAtBlocker : Bool := false)
    (verified : InspectedDeclarations := {}) : SorryInspectionM m SorryInspection := do
  let { inspected, work := priorWork } ← modifyGet fun state => (state, {})
  let mut cache := inspected
  let mut work := priorWork
  let mut declarations : InspectedDeclarations := {}
  let mut pending : Std.Queue Name := { dList := roots.toList }
  repeat
    let some (name, rest) := pending.dequeue? | break
    pending := rest
    if verified.contains name || declarations.contains name then continue
    let cached := cache[name]?
    let info ← match cached with
      | some info => pure info
      | none => inspectDeclaration name
    if cached.isNone then
      cache := cache.insert name info
      work := { work with declarationInspections := work.declarationInspections + 1 }
    declarations := declarations.insert name info
    if stopAtBlocker && (name == ``sorryAx || info.directSorry ||
        info.cachedSorry || info.unverified.isSome) then
      break
    work := { work with edgeVisits := work.edgeVisits + info.dependencies.size }
    pending := info.dependencies.foldl (fun queue dep => queue.enqueue dep) pending
  set ({ inspected := cache, work } : SorryInspectionState)
  return { roots, declarations }

/-- Breadth-first inspection of actual checked dependencies. In blocker-search
mode, stop at the first observed hole or verification failure. Partial graphs
never certify absence: `isComplete` still requires closed coverage of every
edge. Full mode collects the entire reachable closure, including cycles, before
certification. -/
def inspectSorryDependencies [Monad m] [MonadEnv m] (roots : Array Name)
    (stopAtBlocker : Bool := false) : SorryInspectionM m SorryInspection :=
  inspectSorryDependenciesRaw roots stopAtBlocker {}

/-- Environment-pinned certified-closed sorry-free declaration set together with
its private immediate-inspection cache and work counters. Keeping both the
immediate cache and verified region under one private environment owner prevents
unverified or cross-environment cache/certificate reuse. -/
structure CertifiedSorryRegion where
  private mk ::
  private environment : Environment
  private inspected : InspectedDeclarations := {}
  private verified : InspectedDeclarations := {}
  private work : SorryInspectionWork := {}

def CertifiedSorryRegion.empty (env : Environment) : CertifiedSorryRegion :=
  ⟨env, {}, {}, {}⟩

def CertifiedSorryRegion.containsIn (region : CertifiedSorryRegion)
    (env : Environment) (name : Name) : Bool :=
  (unsafe ptrEq env region.environment) && region.verified.contains name

def CertifiedSorryRegion.workStats (region : CertifiedSorryRegion) : SorryInspectionWork :=
  region.work

/-- Inspect `roots` relative to `region` using only `region`'s own
environment-pinned cache and verified boundary (resetting both when `region`
belongs to another environment snapshot). Counts the closed-graph certificate
scan and returns `(inspection, complete, nextRegion)` where `nextRegion`
monotonically extends `verified` iff `complete` holds. -/
def CertifiedSorryRegion.inspectAndExtend [Monad m] [MonadEnv m]
    (region : CertifiedSorryRegion) (roots : Array Name) (stopAtBlocker : Bool := false) :
    m (SorryInspection × Bool × CertifiedSorryRegion) := do
  let env ← getEnv
  let sameEnv := unsafe ptrEq env region.environment
  let activeInspected := if sameEnv then region.inspected else {}
  let activeVerified := if sameEnv then region.verified else {}
  let activeWork := if sameEnv then region.work else {}
  let (inspection, state) ←
    (inspectSorryDependenciesRaw roots stopAtBlocker activeVerified).run
      { inspected := activeInspected, work := activeWork }
  let work := { state.work with certificateScans := state.work.certificateScans + 1 }
  let complete := inspection.isCompleteModulo activeVerified
  let nextVerified :=
    if complete then mergeCertified activeVerified inspection.declarations else activeVerified
  return (inspection, complete, ⟨env, state.inspected, nextVerified, work⟩)

end Informal.Data
