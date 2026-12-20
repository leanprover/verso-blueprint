/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Realizations.Snapshot
import VersoBlueprint.Realizations.Progress

/-! Completion is a read-only projection of an admitted assessment. Each
request selects an existing result. Counting never adds a validation
prerequisite, creates evidence or changes a binding. -/

namespace Informal.Frontier

open Lean

/-- Final site projection. Only this stage supports queries for unfinished work.
The inherited fields stay flat on the wire. -/
structure Snapshot extends Work where
  private mk ::
  openRealizations? : Option (Array OpenRealization) := none
  deriving Inhabited, Repr, ToJson, FromJson

/-- Off-site endpoints still participate in relations and slug allocation.
Drop their document selections but retain the format for display. -/
def Snapshot.restrictDocuments (data : Snapshot) (included : NameSet) : Snapshot :=
  { data with realizations := data.realizations.map fun row =>
      if included.contains row.key.node then row else
        { row with documents := #[], externalFormat? := row.externalFormat? <|> row.documents[0]?.map (·.format) } }

end Informal.Frontier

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

@[inline] private def Request.destination? (request : Request) (delivery : Option Name) :
    Option Name :=
  match request with
  | .subject (.realization key) | .requirement (.named (.realization key) _) => some key.node
  | _ => delivery

/-- One selected request and its admitted result. A policy delivery keeps
its slot even when an authored relation implements it. -/
structure Item where
  request : Request
  result : Result
  policy : Option Policies.Obligation := none
  deriving Repr, Inhabited, BEq

/-- The node at which the request counts, if any. Other requests count only
toward the blueprint. -/
def Item.node? (item : Item) : Option Name :=
  item.request.destination? (item.policy.map (·.target.node))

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
  item.relation?.bind (·.delivery?)

def Outstanding.node? (item : Outstanding) : Option Name :=
  item.request.destination? (item.delivery?.map (·.target.node))

/-- Read the sparse projection saved with the manifest, for CLI queries. -/
@[inline] def foldOutstandingM [Monad m] (frontier : Frontier.Snapshot) (init : α)
    (visit : α → Outstanding → m α) : m α := do
  let mut acc := init
  for row in frontier.openRealizations?.getD #[] do
    acc ← visit acc { request := .subject (.realization row.key), result := row.toOpenResult }
  for row in frontier.requirements do
    if let some codes := row.openCodes? then
      acc ← visit acc { request := .requirement row.key, result := { codes, blockedBy := row.blockedBy, status := row.status } }
  for row in frontier.relations do
    let some detail := row.openRequests? | continue
    if let some result := detail.translation? then
      acc ← visit acc { request := .subject (.translation row.key), result, relation? := some row }
    if let some result := detail.coverage? then
      acc ← visit acc { request := .coverage row.key, result, relation? := some row }
    if let some result := detail.correspondence? then
      acc ← visit acc { request := .correspondence row.key, result, relation? := some row }
  return acc

/-- The subject a request is about: its own, its requirement's, or its relation's. -/
def Request.about : Request → Subject
  | .subject about => about
  | .requirement key => key.subject
  | .coverage key | .correspondence key => .translation key

/-- The realizations ordinary capture generated as native Lean owners. The heading's
Lean mark reports their result. -/
def ordinaryNativeKeys (frontier : Frontier.Snapshot) : Std.HashSet RealizationKey :=
  frontier.realizations.foldl (init := {}) fun keys row =>
    if row.isOrdinaryNative then keys.insert row.key else keys

/-- Whether the heading's Lean mark reports that a relation's ends exist and check: it
is a policy obligation, or every semantic end is ordinary native code (`ordinary`). Its
reviews and other requirements are never the mark's. -/
def markReportsEnds (ordinary : Std.HashSet RealizationKey) (row : Frontier.RelationIncidence) : Bool :=
  row.key.isPolicy ||
    (let keys := Frontier.semanticKeys (row.source ++ row.target); !keys.isEmpty && keys.all ordinary.contains)

/-- Whether a node's card shows a relation as a link, open or not: unless the mark
reports its ends and it requires and claims nothing of its own. -/
def cardShowsRelation (ordinary : Std.HashSet RealizationKey) (row : Frontier.RelationIncidence) : Bool :=
  !markReportsEnds ordinary row || !row.required.isEmpty || !row.claims.isEmpty

/-- The unfinished requests each node's card lists beside its Lean mark. The mark
reports two things, which the card leaves out: the result of the node's ordinary
native realizations, and whether a relation's ends exist and check when the relation
is a policy obligation or relates only ordinary native code. Everything else is
listed: reviews and other requirements, even on native code, and authored relations.
A request about a realization goes to its node's card. A request about a relation
goes to the card of every node it has a semantic end in, since each of those cards
shows the link. This function owns that split: if the heading mark's rule changes,
change it here too. -/
def outstandingBesideMark (frontier : Frontier.Snapshot) : Std.HashMap Name (Array Outstanding) :=
  let ordinary := ordinaryNativeKeys frontier
  let relations := frontier.relations.foldl (init := ({} : Std.HashMap TranslationKey Frontier.RelationIncidence))
    fun byKey row => byKey.insert row.key row
  let ends (key : TranslationKey) : Array RealizationKey :=
    match relations[key]? with
    | some row => Frontier.semanticKeys (row.source ++ row.target)
    | none => #[]
  let markReports (key : TranslationKey) : Bool :=
    match relations[key]? with
    | some row => markReportsEnds ordinary row
    | none => key.isPolicy
  foldOutstandingM (m := Id) frontier {} fun byNode item => Id.run do
    let labels : Array Name := match item.request, item.request.about with
      | .subject _, Subject.realization key => if ordinary.contains key then #[] else #[key.node]
      | .subject _, Subject.translation key | .coverage key, _ =>
        if markReports key then #[] else (ends key).map (·.node)
      | _, subject =>
        match subject.realization?, subject.translation? with
        | some key, _ => #[key.node]
        | none, some key => (ends key).map (·.node)
        | none, none => item.node?.toArray
    let labels := if labels.isEmpty then labels else labels.toList.eraseDups.toArray
    return labels.foldl (init := byNode) fun byNode label =>
      byNode.alter label fun found => some ((found.getD #[]).push item)

/-- Reconcile the sparse export with the totals a reader uses for pagination.
Count all requests, including those without a page or a node. Only the producer
decides which judgments to select and where to attribute them. -/
def validateOutstanding (frontier : Frontier.Snapshot) (progress : Option Progress) :
    Except String (Std.HashMap Name Nat) := do
  let init : Std.HashSet Request × Std.HashMap Name Nat := ({}, {})
  let (seen, byNode) ← foldOutstandingM frontier init fun (seen, byNode) row => do
    if row.result.status == .complete then throw "completed judgment among outstanding requests"
    if seen.contains row.request then throw "duplicate outstanding request"
    let byNode := match row.node? with
      | some label => byNode.alter label fun n => some (n.getD 0 + 1)
      | none => byNode
    return (seen.insert row.request, byNode)
  if let some counts := progress then
    unless counts.blueprint.accountsFor seen.size do
      throw "blueprint completion disagrees with outstanding requests"
    unless counts.nodes.accountsFor byNode.size do
      throw "assessed node counts disagree with outstanding requests"
  else unless seen.isEmpty do
    throw "outstanding requests without captured completion"
  return byNode

end Completion

open Completion

/-- Default completion selection. Ordinary native material, explicitly required
subjects and exact proof demands count at their own node. Policy deliveries
count at their destination. Other required relations start at blueprint scope.
An incidental link or a prerequisite alone creates no independent request.
Both the counts and the site frontier are projections of this list. -/
def Snapshot.completionItems (snapshot : Snapshot) : Array Item := Id.run do
  let r := snapshot.registry
  let input := r.contributions
  let retired := input.retiredBlockers.foldl (init := ({} : Std.HashSet Subject)) fun out blocker =>
    -- Retired prerequisites contribute through their selected parent only.
    match blocker.holder with
    | .requirement _ => out
    | .subject (.declaration key _) => out.insert (.realization key)
    | .subject (.claim key) => out.insert (.translation key.translation)
    | .subject subject => out.insert subject
  let mut out : Array Item := #[]
  for model in r.realizations do
    let subject := Subject.realization model.key
    unless r.isOrdinaryNativeRealization model.key || !(r.requiredFor subject).isEmpty ||
        retired.contains subject do continue
    out := out.push { request := .subject subject, result := r.resultFor subject }
  for req in r.requirements do
    let .realization key := req.key.subject | continue
    let requested : Bool := match req.expected with
      | .proofTarget _ => true
      | .proof .. => (r.realization? key).any (·.required.contains req.key)
      | _ => false
    unless requested do continue
    out := out.push { request := .requirement req.key, result := r.resultForRequirement req.key }
  for relation in r.translations do
    let key := relation.key
    let policy := snapshot.policyFor? key
    let subject := Subject.translation key
    unless policy.isSome || !(r.requiredFor subject).isEmpty || retired.contains subject do continue
    if relation.kind == .proves then
      out := out.push { request := .subject subject, result := r.resultFor subject, policy }
    else
      if let some result := r.coverageResult key then
        out := out.push { request := .coverage key, result, policy }
      if let some result := r.correspondenceResult key then
        out := out.push { request := .correspondence key, result, policy }
  return out

/-- Count each item toward the blueprint and its node. Only the site
projection retains reasons for unfinished requests. -/
@[inline] private def Snapshot.indexWith (snapshot : Snapshot) (init : α)
    (visit : α → Item → α) : Index × α := Id.run do
  let nodes := snapshot.registry.nodes
  let mut byNode : Std.HashMap Name Counts := nodes.foldl (init := {}) fun acc node => acc.insert node.label {}
  let mut blueprint : Counts := {}
  let mut extra := init
  for item in snapshot.completionItems do
    let complete := item.result.complete
    blueprint := blueprint.add complete
    if let some label := item.node? then
      byNode := byNode.alter label fun prior => some ((prior.getD {}).add complete)
    unless complete do extra := visit extra item
  let assessed := byNode.fold (init := ({} : Counts)) fun out _ counts =>
    if counts.assessed then out.add counts.complete else out
  return ({ byNode, progress := {
    blueprint, nodes := assessed, unassessedNodes := nodes.size - assessed.total } }, extra)

def Snapshot.completionIndex (snapshot : Snapshot) : Completion.Index :=
  (snapshot.indexWith () fun _ _ => ()).1

private structure OpenIndex where
  realizations : Array Frontier.OpenRealization := #[]
  requirements : Std.HashMap RequirementKey (Array String) := {}
  relations : Std.HashMap TranslationKey Frontier.OpenRelation := {}

private def OpenIndex.add (index : OpenIndex) (item : Item) : OpenIndex :=
  let result := item.result
  let detail : Frontier.OpenResult := {
    status := result.status, blockedBy := result.blockedBy
    codes := result.diagnostics.map (·.code) }
  let relation (key : TranslationKey) (update : Frontier.OpenRelation → Frontier.OpenRelation) :=
    let rows := index.relations.alter key fun prior => some (update (prior.getD {}))
    { index with relations := rows }
  match item.request with
  | .subject (.realization key) =>
    { index with realizations := index.realizations.push { key, toOpenResult := detail } }
  | .requirement key =>
    { index with requirements := index.requirements.insert key detail.codes }
  | .subject (.translation key) => relation key fun row => { row with translation? := some detail }
  | .coverage key => relation key fun row => { row with coverage? := some detail }
  | .correspondence key => relation key fun row => { row with correspondence? := some detail }
  | .subject _ => index -- No other subjects are selected by completionItems.

private def OpenIndex.selectRelation (index : OpenIndex) (row : Frontier.RelationIncidence) :
    Frontier.RelationIncidence :=
  match index.relations[row.key]? with
  | none => row
  | some items =>
    let select (judgment : Option Frontier.RelationJudgment) (item : Option Frontier.OpenResult) :=
      judgment.map fun result => { result with openReasons? := item.map (·.toReasons) }
    { row with
      openTranslation? := items.translation?
      coverageResult := select row.coverageResult items.coverage?
      correspondenceResult := select row.correspondenceResult items.correspondence? }

/-- Join selected results to the project-wide frontier before filtering site
pages. Return the matching document bodies together with their selections.
Relation and requirement keys stay on their original rows. -/
def Snapshot.completionWithFrontier (snapshot : Snapshot) :
    Completion.Index × Frontier.Snapshot × Array RealizationDocuments.Payload :=
  let (counts, details) := snapshot.indexWith {} OpenIndex.add
  let (frontier, payloads) := snapshot.frontierWithDocuments
  (counts, { frontier with
    openRealizations? := if details.realizations.isEmpty then none else some details.realizations
    requirements := frontier.requirements.map fun row =>
      { row with openCodes? := details.requirements[row.key]? }
    relations := frontier.relations.map details.selectRelation }, payloads)

end Informal.Realizations.Assessment
