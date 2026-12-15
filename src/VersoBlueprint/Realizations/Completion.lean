/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Realizations.Snapshot
import VersoBlueprint.Realizations.Progress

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
    progress.add (items.all (·.result.complete))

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

@[inline] private def Request.destination? (request : Request) (delivery : Option Name) :
    Option Name :=
  match request with
  | .subject (.realization key) | .requirement ⟨.realization key, _⟩ => some key.node
  | _ => delivery

structure Index where
  progress : Progress
  byNode : Std.HashMap Name Counts

/-- A view of one unfinished request in a generated site. The relation row
supplies navigation, independently of the request's reporting destination. -/
structure Outstanding where
  request : Request
  result : Frontier.OpenResult
  relation? : Option Frontier.RelationIncidence := none

def Outstanding.delivery? (item : Outstanding) : Option Frontier.Delivery :=
  item.relation?.bind (·.openRequests?) |>.bind (·.delivery?)

def Outstanding.node? (item : Outstanding) : Option Name :=
  item.request.destination? (item.delivery?.map (·.target.node))

/-- Read the same sparse projection for file validation and CLI queries. -/
@[inline] def foldOutstandingM [Monad m] (frontier : Frontier.Snapshot) (init : α)
    (visit : α → Outstanding → m α) : m α := do
  let mut acc := init
  for row in frontier.openRealizations?.getD #[] do
    acc ← visit acc { request := .subject (.realization row.key), result := row.toOpenResult }
  for row in frontier.requirements do
    if let some reasons := row.openReasons? then
      acc ← visit acc { request := .requirement row.key, result := { reasons with status := row.status } }
  for row in frontier.relations do
    let some detail := row.openRequests? | continue
    if let some result := detail.translation? then
      acc ← visit acc { request := .subject (.translation row.key), result, relation? := some row }
    if let some result := detail.coverage? then
      acc ← visit acc { request := .coverage row.key, result, relation? := some row }
    if let some result := detail.correspondence? then
      acc ← visit acc { request := .correspondence row.key, result, relation? := some row }
  return acc

end Completion

open Completion

/-- Default completion selection. Ordinary native material, explicitly required
subjects and exact proof demands count at their own node. Policy deliveries
count at their destination. Other required relations start at blueprint scope.
An incidental link or a prerequisite alone creates no independent request. -/
@[inline] private def Snapshot.foldCompletion (snapshot : Snapshot) (init : α)
    (visit : α → Request → Result → Option Policies.Obligation → Array RequirementKey → α) : α := Id.run do
  let r := snapshot.registry
  let input := r.contributions
  let retired := input.retiredBlockers.foldl (init := ({} : Std.HashSet Subject)) fun out blocker =>
    -- Retired prerequisites contribute through their selected parent only.
    if blocker.requirement.isSome then out else
    match blocker.holder with
    | .declaration key _ => out.insert (.realization key)
    | .claim key => out.insert (.translation key.translation)
    | holder => out.insert holder
  let mut out := init
  for model in r.realizations do
    let subject := Subject.realization model.key
    let roots := r.requiredFor subject
    unless r.isOrdinaryNativeRealization model.key || !roots.isEmpty ||
        retired.contains subject do continue
    out := visit out (.subject subject) (r.resultFor subject) none roots
  for req in r.requirements do
    let .realization key := req.key.subject | continue
    let requested : Bool := match req.expected with
      | .proofTarget _ => true
      | .proof .. => (r.realization? key).any (·.required.contains req.key)
      | _ => false
    unless requested do continue
    out := visit out (.requirement req.key) (r.resultForRequirement req.key) none #[]
  for relation in r.translations do
    let key := relation.key
    let policy := snapshot.policyOwners[key]?
    let subject := Subject.translation key
    let roots := r.requiredFor subject
    unless policy.isSome || !roots.isEmpty || retired.contains subject do continue
    if relation.kind == .proves then
      out := visit out (.subject subject) (r.resultFor subject) policy roots
    else
      if let some result := r.coverageResult key then
        -- Review obligations belong to correspondence when it exists.
        let delivery := if r.hasCorrespondenceContract relation then #[] else roots
        out := visit out (.coverage key) result policy delivery
      if let some result := r.correspondenceResult key then
        out := visit out (.correspondence key) result policy roots
  return out

/-- The counts-only and site projections share selection and attribution.
Only the site projection retains reasons for unfinished requests. -/
@[inline] private def Snapshot.indexWith (snapshot : Snapshot) (init : α)
    (visit : α → Request → Result → Option Policies.Obligation → α) : Index × α := Id.run do
  let nodes := snapshot.registry.nodes
  let initial := nodes.foldl (init := ({} : Std.HashMap Name Counts)) fun acc node =>
    acc.insert node.label {}
  let (blueprint, byNode, extra) := snapshot.foldCompletion (({} : Counts), initial, init) fun
      (blueprint, byNode, extra) request result policy _ =>
    let byNode := match request.destination? (policy.map (·.target.node)) with
      | none => byNode
      | some label => byNode.alter label fun prior => some ((prior.getD {}).add result.complete)
    let extra := if result.complete then extra else visit extra request result policy
    (blueprint.add result.complete, byNode, extra)
  let assessed := byNode.fold (init := ({} : Counts)) fun out _ counts =>
    if counts.assessed then out.add counts.complete else out
  return ({ byNode, progress := {
    blueprint, nodes := assessed, unassessedNodes := nodes.size - assessed.total } }, extra)

def Snapshot.completionIndex (snapshot : Snapshot) : Completion.Index :=
  (snapshot.indexWith () fun _ _ _ _ => ()).1

private structure OpenIndex where
  realizations : Array Frontier.OpenRealization := #[]
  requirements : Std.HashMap RequirementKey Frontier.Reasons := {}
  relations : Std.HashMap TranslationKey Frontier.OpenRelation := {}

private def OpenIndex.add (index : OpenIndex) (request : Request) (result : Result)
    (policy : Option Policies.Obligation) : OpenIndex :=
  let detail : Frontier.OpenResult := {
    status := result.status, blockedBy := result.blockedBy
    codes := result.diagnostics.map (·.code) }
  let relation (key : TranslationKey) (update : Frontier.OpenRelation → Frontier.OpenRelation) :=
    let delivery? := policy.map fun p => ({ target := p.target, slot := p.slot } : Frontier.Delivery)
    let rows := index.relations.alter key fun prior => some (update (prior.getD { delivery? }))
    { index with relations := rows }
  match request with
  | .subject (.realization key) =>
    { index with realizations := index.realizations.push { key, toOpenResult := detail } }
  | .requirement key =>
    { index with requirements := index.requirements.insert key detail.toReasons }
  | .subject (.translation key) => relation key fun row => { row with translation? := some detail }
  | .coverage key => relation key fun row => { row with coverage? := some detail }
  | .correspondence key => relation key fun row => { row with correspondence? := some detail }
  | .subject _ => index -- No other subjects are selected by foldCompletion.

/-- Join selected results to the project-wide frontier before filtering site
pages. Relation and requirement keys stay on their original rows. -/
def Snapshot.completionWithFrontier (snapshot : Snapshot) : Completion.Index × Frontier.Snapshot :=
  let (counts, details) := snapshot.indexWith {} OpenIndex.add
  let frontier := snapshot.frontier
  (counts, { frontier with
    openRealizations? := if details.realizations.isEmpty then none else some details.realizations
    requirements := frontier.requirements.map fun row =>
      { row with openReasons? := details.requirements[row.key]? }
    relations := frontier.relations.map fun row =>
      { row with openRequests? := details.relations[row.key]? } })

/-- Detailed selection for inspecting exact results and changing attribution. -/
def Snapshot.completion (snapshot : Snapshot) : Report := Id.run do
  let r := snapshot.registry
  let input := r.contributions
  let models := origins input.realizations (·.key)
  let contracts := origins input.requirements (·.key)
  let relations := origins input.translations (·.key)
  let withContracts (source : Array Provenance) (roots : Array RequirementKey) :=
    canonical (source ++ roots.flatMap (contracts.getD · #[]))
  let items := snapshot.foldCompletion (#[] : Array Item) fun items request result policy roots =>
    let provenance := match request with
      | .subject (.realization key) =>
        withContracts (models.getD key #[]) roots
      | .requirement key => canonical (contracts.getD key #[])
      | .coverage key | .correspondence key | .subject (.translation key) =>
        withContracts (relations.getD key #[]) roots
      | .subject _ => #[]
    items.push { request, result, provenance, policy }
  let mut byNode := Std.HashMap.ofArray (r.nodes.map fun node => (node.label, #[]))
  for item in items do
    if let some label := item.request.destination? (item.policy.map (·.target.node)) then
      byNode := byNode.alter label fun seen => some ((seen.getD #[]).push item)
  return ⟨items, byNode⟩

end Informal.Realizations.Assessment
