/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Realizations.Snapshot

/-! Completion is a read-only projection of an admitted assessment. Each
request selects an existing result. Reporting membership never adds a
validation prerequisite, creates evidence or changes a binding. -/

namespace Informal.Realizations.Assessment

open Lean Translations Validation

namespace Completion

/-- Distinguish the two judgments on one translation and an independent
proof request from the whole realization that may eventually supply it. -/
inductive Request where
  | subject (key : Subject)
  | requirement (key : RequirementKey)
  | coverage (key : TranslationKey)
  | correspondence (key : TranslationKey)
  deriving Ord, BEq, Hashable, Repr, Inhabited

structure Item where
  request : Request
  result : Result
  /-- Producers of the selected subject and its applicable root contracts. -/
  provenance : Array Provenance
  /-- Retain the policy slot even when an authored relation implements it. -/
  policy : Option Policies.Obligation := none
  deriving Repr, Inhabited, BEq

/-- Count a shared request once per selection. An empty selection gives no verdict. -/
structure Counts where
  satisfied : Nat := 0
  total : Nat := 0
  deriving Repr, Inhabited, BEq

def Counts.assessed (c : Counts) : Bool := c.total != 0

def Counts.complete (c : Counts) : Bool := c.assessed && c.satisfied == c.total

private def counts (items : Array Item) : Counts :=
  { total := items.size, satisfied := items.countP (·.result.complete) }

/-- The blueprint includes every request, even if it has no local attribution.
Every registered node has an entry, including nodes without obligations. -/
structure Report where
  private mk ::
  items : Array Item
  private byNode : Std.HashMap Name (Array Item)

def Report.blueprint (report : Report) : Counts := counts report.items

def Report.itemsFor? (report : Report) (label : Name) : Option (Array Item) :=
  report.byNode[label]?

def Report.node? (report : Report) (label : Name) : Option Counts :=
  (report.itemsFor? label).map counts

/-- The progress denominator excludes nodes without requests. -/
def Report.nodes (report : Report) : Counts :=
  report.byNode.fold (init := {}) fun progress _ items =>
    if items.isEmpty then progress else
    { total := progress.total + 1
      satisfied := progress.satisfied + if items.all (·.result.complete) then 1 else 0 }

def Report.unassessedNodes (report : Report) : Nat :=
  report.byNode.size - report.nodes.total

/-- Attribute existing work to additional nodes. Unknown requests and nodes
are errors. Repeating an attribution is idempotent and preserves the original
order. A blueprint-only request needs no additional attribution. -/
def Report.countAt (report : Report) (assignments : Array (Request × Name)) :
    Except String Report := do
  let mut labels : Std.HashMap Request (Std.HashSet Name) := {}
  for (request, node) in assignments do
    unless report.byNode.contains node do throw s!"Unknown completion node '{node}'"
    labels := labels.alter request fun seen => some ((seen.getD {}).insert node)
  let mut byNode := report.byNode
  for item in report.items do
    let some nodes := labels[item.request]? | continue
    labels := labels.erase item.request
    for node in nodes do
      let current := byNode.getD node #[]
      unless current.any (·.request == item.request) do
        byNode := byNode.insert node (current.push item)
  if let some missing := (canonical (labels.toArray.map (·.1)))[0]? then
    throw s!"No completion request for {repr missing}"
  return { report with byNode }

private def origins [BEq κ] [Hashable κ] (input : Array (Contribution α)) (key : α → κ) :
    Std.HashMap κ (Array Provenance) :=
  input.foldl (init := {}) fun out record =>
    out.alter (key record.value) fun seen => some ((seen.getD #[]).push record.provenance)

end Completion

open Completion

/-- Default completion selection. Ordinary native material, explicitly required
subjects and exact proof demands count at their own node. Policy deliveries
count at their destination. Other required relations start at blueprint scope.
An incidental link or a prerequisite alone creates no independent request. -/
def Snapshot.completion (snapshot : Snapshot) : Report := Id.run do
  let r := snapshot.registry
  let input := r.contributions
  let retired := input.retiredBlockers.foldl (init := ({} : Std.HashSet Subject)) fun out blocker =>
    -- Retired prerequisites contribute through their selected parent only.
    if blocker.requirement.isSome then out else
    match blocker.holder with
    | .declaration key _ => out.insert (.realization key)
    | .claim key => out.insert (.translation key.translation)
    | holder => out.insert holder
  let models := origins input.realizations (·.key)
  let contracts := origins input.requirements (·.key)
  let relations := origins input.translations (·.key)
  let withContracts (source : Array Provenance) (roots : Array RequirementKey) :=
    canonical (source ++ roots.flatMap (contracts.getD · #[]))
  let mut items : Array Item := #[]
  for model in r.realizations do
    let subject := Subject.realization model.key
    let roots := r.requiredFor subject
    unless r.isOrdinaryNativeRealization model.key || !roots.isEmpty ||
        retired.contains subject do continue
    items := items.push {
      request := .subject subject, result := r.resultFor subject
      provenance := withContracts (models.getD model.key #[]) roots }
  for req in r.requirements do
    let .realization key := req.key.subject | continue
    let requested : Bool := match req.expected with
      | .proofTarget _ => true
      | .proof .. => (r.realization? key).any (·.required.contains req.key)
      | _ => false
    unless requested do continue
    items := items.push {
      request := .requirement req.key, result := r.resultForRequirement req.key
      provenance := canonical (contracts.getD req.key #[]) }
  for relation in r.translations do
    let key := relation.key
    let policy := snapshot.policyOwners[key]?
    let subject := Subject.translation key
    let roots := r.requiredFor subject
    unless policy.isSome || !roots.isEmpty || retired.contains subject do continue
    let source := relations.getD key #[]
    let provenance := withContracts source roots
    if relation.kind == .proves then
      items := items.push { request := .subject subject, result := r.resultFor subject, provenance, policy }
    else
      if let some result := r.coverageResult key then
        -- Review obligations belong to correspondence when it exists.
        let delivery := if r.hasCorrespondenceContract relation then canonical source else provenance
        items := items.push { request := .coverage key, result, provenance := delivery, policy }
      if let some result := r.correspondenceResult key then
        items := items.push { request := .correspondence key, result, provenance, policy }
  let mut byNode := Std.HashMap.ofArray (r.nodes.map fun node => (node.label, #[]))
  for item in items do
    let node := match item.request with
      | .subject (.realization key) | .requirement ⟨.realization key, _⟩ => some key.node
      | _ => item.policy.map (·.target.node)
    if let some label := node then
      byNode := byNode.alter label fun seen => some ((seen.getD #[]).push item)
  return ⟨items, byNode⟩

end Informal.Realizations.Assessment
