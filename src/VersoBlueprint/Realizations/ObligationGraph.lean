/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Realizations.Frontier

namespace Informal.Frontier

open Lean Realizations Translations Validation

/-- Unified vertex in the operational obligation graph. -/
inductive ObligationId where
  | realization (key : RealizationKey)
  | requirement (key : RequirementKey)
  deriving Inhabited, BEq, Ord, DecidableEq, Hashable, Repr, ToJson, FromJson

def ObligationId.realization? : ObligationId → Option RealizationKey
  | .realization key => some key
  | .requirement key => key.subject.realization?

structure PathStep where
  source : ObligationId
  target : ObligationId
  edgePurpose : Name
  deriving Inhabited, Repr, BEq, ToJson

structure Visit where
  distance : Nat := 0
  predecessor : Option (ObligationId × Name) := none
  deriving Inhabited, Repr

structure Walk where
  vertices : Array ObligationId
  visits : Std.HashMap ObligationId Visit

/-- Explicit reason an incomplete obligation cannot advance via an automated ready action. -/
inductive ObligationBlocker where
  | missingDependency (dep : ObligationId)
  | requirementBlocked (key : RequirementKey)
  | unassessedCitation (check : CitationCheck)
  | unresolvedUse (edge : UseEdge)
  | unassessedTarget (key : RealizationKey)
  | unmanagedPending (key : RequirementKey)
  deriving Inhabited, Repr

/-- Constructive progress witness: no incomplete obligation can silently deadlock. -/
inductive ProgressWitness where
  | ready (obligation : ObligationId) (action : Action)
  | cycle (witness : Array ObligationId)
  | blocked (atObligation : ObligationId) (reason : ObligationBlocker)
  deriving Inhabited, Repr

/-- A strongly connected cycle over the unified blocking dependency relation. -/
structure Cycle where
  members : Array ObligationId
  requirements : Array RequirementKey
  realizations : Array RealizationKey
  entry : ObligationId
  deriving Inhabited, Repr

/-- Formalization targets derived from policy creation actions and citation checks. -/
structure FormalizationWork where
  targets : Std.HashMap Name (Array RealizationKey)
  citations : Std.HashMap RealizationKey (Array CitationCheck)
  ready : Std.HashSet Name
  cycleIndex : Std.HashMap RealizationKey Nat

/-- Summary of failed dependency selections over site-included uses. -/
structure FailedSelectionSummary where
  failedCount : Nat := 0
  failedNativeCount : Nat := 0
  byCode : Std.HashMap String Nat := {}

/-- Indexed, pure operational graph over a captured `Frontier.Snapshot`. -/
structure ObligationGraph where
  snapshot : Snapshot
  keysByNode : Std.HashMap Name (Array RealizationKey)
  known : Std.HashSet RealizationKey
  visibleUses : Std.HashMap RealizationKey (Array UseEdge)
  requirements : Std.HashMap RequirementKey RequirementRow
  requirementsByRealization : Std.HashMap RealizationKey (Array RequirementKey)
  requirementsByRelation : Std.HashMap TranslationKey (Array RequirementKey)
  topology : Std.HashMap TranslationKey RelationIncidence
  incidences : Std.HashMap RealizationKey (Array TranslationKey)
  policySources : Std.HashMap RealizationKey (Array TranslationKey)
  citationChecksByTarget : Std.HashMap RealizationKey (Array CitationCheck)
  actionsByAnchor : Std.HashMap RealizationKey (Array Action)
  actions : Std.HashSet Action
  nodesWithDiagnostics : NameSet

private def groupBy {κ α : Type} [BEq κ] [Hashable κ] (rows : Array (κ × α)) :
    Std.HashMap κ (Array α) :=
  rows.foldl (init := {}) fun out (key, value) =>
    out.alter key fun row => some ((row.getD #[]).push value)

/-- Build the unified obligation graph from a captured `Frontier.Snapshot`.
Callers may supply extra display-only realization keys (`extraKnown`) so rendered
realizations without uses or requirements still index cleanly under `keysByNode`. -/
def ObligationGraph.ofSnapshot (snapshot : Snapshot)
    (extraKnown : Array RealizationKey := #[]) : ObligationGraph := Id.run do
  let topology := Std.HashMap.ofArray (snapshot.relations.map fun row => (row.key, row))
  let relevantKeys := canonical (extraKnown ++
    snapshot.uses.flatMap (fun edge =>
      #[edge.source] ++ edge.selectedTargets ++
        edge.citationChecks.map (·.target)) ++
    snapshot.requirements.filterMap (·.key.subject.realization?) ++
    snapshot.actions.flatMap (·.anchors) ++
    snapshot.actions.filterMap (fun row => match row.action with
      | .createTarget target => some target
      | _ => none) ++
    snapshot.relations.flatMap (fun row => row.source ++ row.target))
  let incidences := groupBy (snapshot.relations.flatMap fun row =>
    (row.source ++ row.target).map (·, row.key))
  let citationChecksByTarget := (groupBy (snapshot.uses.flatMap fun edge =>
    edge.citationChecks.map fun check => (check.target, check))).map fun _ => canonical
  return {
    snapshot
    keysByNode := groupBy (relevantKeys.map fun key => (key.node, key))
    known := relevantKeys.foldl (·.insert ·) {}
    visibleUses := groupBy (snapshot.uses.filterMap fun edge =>
      if edge.defaultVisible then some (edge.source, edge) else none)
    requirements := .ofArray (snapshot.requirements.map fun row => (row.key, row))
    requirementsByRealization := groupBy (snapshot.requirements.filterMap fun row =>
      row.key.subject.realization?.map (·, row.key))
    requirementsByRelation := groupBy (snapshot.requirements.filterMap fun row =>
      row.key.subject.translation?.map (·, row.key))
    topology
    incidences := incidences.map fun _ => canonical
    policySources := (groupBy (snapshot.relations.flatMap fun row =>
      if row.kind == .formalization || row.kind == .informalization then
        row.source.map (·, row.key)
      else #[])).map fun _ => canonical
    citationChecksByTarget
    actionsByAnchor := groupBy (snapshot.actions.flatMap fun row => match row.action with
      | .finishNative _ => #[]
      | _ => row.anchors.map (·, row.action))
    actions := snapshot.actions.foldl (fun out row => out.insert row.action) {}
    nodesWithDiagnostics := snapshot.sourceDiagnostics.foldl (init := {}) fun out entry =>
      if entry.node.isAnonymous then out else out.insert entry.node
  }

/-- Upper bound on distinct vertices with non-empty `blockingDeps`, used as structural fuel for
total traversals. Every vertex that recurses in `findProgressAux` lies in `requirements`,
`citationChecksByTarget`, or `requirementsByRealization`, so `vertexBound + 1` suffices
unconditionally for any `ObligationGraph`. -/
def ObligationGraph.vertexBound (g : ObligationGraph) : Nat :=
  g.requirements.size + g.citationChecksByTarget.size + g.requirementsByRealization.size

/-- Unified blocking prerequisite edges across native requirements and policy citations.
This is the single relation governing cycle detection and progress witness search. -/
def ObligationGraph.blockingDeps (g : ObligationGraph) : ObligationId → Array ObligationId
  | .requirement key =>
    match g.requirements[key]? with
    | some row => canonical (row.prerequisites.map ObligationId.requirement)
    | none => #[]
  | .realization key =>
    let citationDeps := (g.citationChecksByTarget[key]?.getD #[]).flatMap fun check =>
      if check.status == .pending then
        check.outstanding.map ObligationId.realization
      else #[]
    let ownReqDeps := (g.requirementsByRealization[key]?.getD #[]).map ObligationId.requirement
    canonical (citationDeps ++ ownReqDeps)

/-- Whether an obligation vertex is already complete in `g`. -/
def ObligationGraph.isComplete (g : ObligationGraph) : ObligationId → Bool
  | .requirement key => (g.requirements[key]?).any (·.status == .complete)
  | .realization key =>
    if g.actions.contains (.createTarget key) then false
    else if (g.citationChecksByTarget[key]?.getD #[]).any (·.status != .complete) then false
    else
      let reqs := g.requirementsByRealization[key]?.getD #[]
      !reqs.isEmpty && reqs.all fun req => (g.requirements[req]?).any (·.status == .complete)

/-- Ready automated action directly owned by `id`, if any. -/
def ObligationGraph.readyAction? (g : ObligationGraph) : ObligationId → Option Action
  | .realization key =>
    let act := Action.createTarget key
    if g.actions.contains act then some act else none
  | .requirement key =>
    let nativeAct := Action.finishNative key
    if g.actions.contains nativeAct then some nativeAct
    else match key.subject.translation? with
      | some tr =>
        let reviewAct := Action.reviewCorrespondence tr key
        if g.actions.contains reviewAct then some reviewAct else none
      | none => none

/-- Explicit local blocker for an obligation whose prerequisites cannot advance it. -/
def ObligationGraph.localBlocker? (g : ObligationGraph) : ObligationId → Option ObligationBlocker
  | .requirement key =>
    match g.requirements[key]? with
    | none => some (.missingDependency (.requirement key))
    | some row =>
      if row.status == .complete then none
      else if row.status == .blocked || row.status == .unassessed then
        some (.requirementBlocked key)
      else
        some (.unmanagedPending key)
  | .realization key =>
    if g.isComplete (.realization key) then none
    else match (g.citationChecksByTarget[key]?.getD #[]).find? (·.status == .unassessed) with
      | some check => some (.unassessedCitation check)
      | none =>
        match (g.visibleUses[key]?.getD #[]).find? (·.resolutionOutcome.diagnostic.isSome) with
        | some edge => some (.unresolvedUse edge)
        | none => some (.unassessedTarget key)

private def findProgressAux (g : ObligationGraph) :
    Nat → List ObligationId → ObligationId → Option ProgressWitness
  | 0, _, _ => none
  | fuel + 1, trail, current =>
    if g.isComplete current then
      none
    else if trail.contains current then
      let loopBody := (trail.takeWhile (· != current)).reverse ++ [current]
      some (.cycle (current :: loopBody).toArray)
    else if let some action := g.readyAction? current then
      some (.ready current action)
    else
      match findProgressDeps g fuel (current :: trail) (g.blockingDeps current).toList with
      | some witness => some witness
      | none =>
        match g.localBlocker? current with
        | some blocker => some (.blocked current blocker)
        | none =>
          match current with
          | .requirement key => some (.blocked current (.unmanagedPending key))
          | .realization key => some (.blocked current (.unassessedTarget key))
where
  findProgressDeps (g : ObligationGraph) (fuel : Nat) (trail : List ObligationId) :
      List ObligationId → Option ProgressWitness
    | [] => none
    | dep :: rest =>
      match findProgressAux g fuel trail dep with
      | some witness => some witness
      | none => findProgressDeps g fuel trail rest

/-- Constructive progress search from `start`: returns `none` iff `start` is complete,
otherwise produces a ready action, a concrete blocking cycle, or an explicit blocker. -/
def ObligationGraph.findProgress (g : ObligationGraph) (start : ObligationId) :
    Option ProgressWitness :=
  findProgressAux g (g.vertexBound + 1) [] start

/-- Navigation edges from a single use incidence (used by BFS `walk`). -/
def useNeighbors (edge : UseEdge) : Array (ObligationId × Name) :=
  let targets := edge.resolutionOutcome.requirements
  let purpose := if edge.edgePurpose == .citation then `citation else `validation
  let realizations (keys : Array RealizationKey) := keys.map (ObligationId.realization ·, purpose)
  if edge.edgePurpose == .validation && !targets.isEmpty then
    let covered := targets.foldl (init := ({} : Std.HashSet RealizationKey)) fun out key =>
      if let some target := key.subject.realization? then out.insert target else out
    targets.map (ObligationId.requirement ·, purpose) ++
      realizations (edge.selectedTargets.filter (!covered.contains ·))
  else
    realizations edge.selectedTargets

/-- Directed navigation neighbors for BFS frontier exploration. -/
def ObligationGraph.neighbors (g : ObligationGraph) : ObligationId → Array (ObligationId × Name)
  | .realization key =>
    let edges := g.visibleUses[key]?.getD #[]
    let uses := edges.flatMap useNeighbors
    let outstanding := edges.flatMap fun edge =>
      if edge.edgePurpose == .citation then
        (canonical (edge.citationChecks.flatMap (·.outstanding))).filterMap fun target =>
          if g.known.contains target then some (ObligationId.realization target, `policy) else none
      else #[]
    let validations := (g.requirementsByRealization[key]?.getD #[]).map (ObligationId.requirement ·, `validation)
    -- Visit authored destinations first so a directly selected role keeps its citation step.
    uses ++ outstanding ++ validations
  | .requirement key =>
    let prerequisites := (g.requirements[key]?.map (·.prerequisites)).getD #[]
    prerequisites.map (ObligationId.requirement ·, `validation)

/-- Breadth-first exploration from `roots`, recording shortest paths in `visits`. -/
def ObligationGraph.walk (g : ObligationGraph) (roots : Array RealizationKey) : Walk := Id.run do
  let mut vertices : Array ObligationId := #[]
  let mut visits : Std.HashMap ObligationId Visit := {}
  for root in roots do
    let id := ObligationId.realization root
    unless visits.contains id do
      visits := visits.insert id {}
      vertices := vertices.push id
  let mut head := 0
  let mut traversedPolicies : Std.HashSet TranslationKey := {}
  let mut traversedRelationRequirements : Std.HashSet TranslationKey := {}
  while h : head < vertices.size do
    let current := vertices[head]
    head := head + 1
    let mut nexts := g.neighbors current
    if let some key := current.realization? then
      for relation in g.incidences[key]?.getD #[] do
        if traversedRelationRequirements.contains relation then continue
        traversedRelationRequirements := traversedRelationRequirements.insert relation
        nexts := nexts ++ (g.requirementsByRelation[relation]?.getD #[]).map
          (ObligationId.requirement ·, `relation)
      for relation in g.policySources[key]?.getD #[] do
        if traversedPolicies.contains relation then continue
        traversedPolicies := traversedPolicies.insert relation
        let some row := g.topology[relation]? | continue
        nexts := nexts ++ row.target.map (ObligationId.realization ·, `policy)
    let distance := (visits[current]?.map (·.distance)).getD 0 + 1
    for (next, purpose) in nexts do
      unless visits.contains next do
        visits := visits.insert next { distance, predecessor := some (current, purpose) }
        vertices := vertices.push next
  return { vertices, visits }

/-- Reconstruct the shortest path recorded by `walk` to `vertex`. -/
def Walk.path (walk : Walk) (vertex : ObligationId) : Array PathStep := Id.run do
  let mut cursor := vertex
  let mut steps := #[]
  for _ in [:walk.vertices.size] do
    let some (previous, edgePurpose) := walk.visits[cursor]?.bind (·.predecessor) | break
    steps := steps.push { source := previous, target := cursor, edgePurpose }
    cursor := previous
  return steps.reverse

private def extractCycles (g : ObligationGraph) (vertices : Array ObligationId)
    (distanceOf : ObligationId → Nat) : Array Cycle := Id.run do
  let vertexSet := vertices.foldl (·.insert ·) ({} : Std.HashSet ObligationId)
  let mut cycles : Array Cycle := #[]
  for component in Lean.SCC.scc vertices.toList (fun id =>
      (g.blockingDeps id).toList.filter vertexSet.contains) do
    match component with
    | [] => pure ()
    | first :: rest =>
      unless rest.isEmpty && !(g.blockingDeps first).contains first do
        let members := canonical component.toArray
        let requirements := canonical (members.filterMap fun id => match id with
          | .requirement key => some key
          | .realization _ => none)
        let realizations := canonical (members.filterMap fun id => match id with
          | .realization key => some key
          | .requirement _ => none)
        let entry := rest.foldl (fun best next =>
          if (compare (distanceOf next) (distanceOf best)).then (compare next best) == .lt then next else best) first
        cycles := cycles.push { members, requirements, realizations, entry }
  return cycles

private def blockingClosure (g : ObligationGraph) (seeds : Array ObligationId) : Array ObligationId := Id.run do
  let mut vertices : Array ObligationId := #[]
  let mut seen : Std.HashSet ObligationId := {}
  for seed in seeds do
    unless seen.contains seed do
      seen := seen.insert seed
      vertices := vertices.push seed
  let mut head := 0
  while h : head < vertices.size do
    let current := vertices[head]
    head := head + 1
    for dep in g.blockingDeps current do
      unless seen.contains dep do
        seen := seen.insert dep
        vertices := vertices.push dep
  return vertices

/-- All blocking cycles reachable from `walk` (closed under `blockingDeps`, covering requirements,
policy citations, cross-role cycles, and mixed loops). Entry selection prefers vertices already
reached by `walk` so `walk.path cycle.entry` stays anchored in the explored frontier. -/
def ObligationGraph.cyclesFrom (g : ObligationGraph) (walk : Walk) : Array Cycle :=
  extractCycles g (blockingClosure g walk.vertices) fun id =>
    (walk.visits[id]?.map (·.distance)).getD walk.vertices.size

/-- All blocking cycles across the entire obligation graph in deterministic order. -/
def ObligationGraph.allCycles (g : ObligationGraph) : Array Cycle :=
  let vertices := canonical (
    g.requirements.toArray.map (ObligationId.requirement ·.1) ++
    g.known.toArray.map ObligationId.realization)
  extractCycles g vertices fun _ => 0

/-- Map each realization participating in a blocking cycle to its cycle's SCC index. -/
def cyclicRealizationIndex (cycles : Array Cycle) : Std.HashMap RealizationKey Nat :=
  (cycles.mapIdx fun idx cycle => (idx, cycle)).foldl (init := {}) fun out (idx, cycle) =>
    cycle.realizations.foldl (fun m r => m.insert r idx) out

/-- Whether an off-site use incidence is complete. -/
def ObligationGraph.offSiteComplete (g : ObligationGraph) (edge : UseEdge) : Bool :=
  edge.edgePurpose == .citation ||
    (!edge.resolutionOutcome.requirements.isEmpty &&
      edge.resolutionOutcome.requirements.all fun key =>
        (g.requirements[key]?).any (·.status == .complete))

/-- Classification reason for a use incidence, marking a citation check as `"policy-citation-cycle"`
only when the check itself stays within a blocking cycle (target and at least one outstanding
destination share the same SCC). -/
def ObligationGraph.useReason (g : ObligationGraph) (edge : UseEdge)
    (cycleIndex : Std.HashMap RealizationKey Nat := {}) : String :=
  if let some issue := edge.resolutionOutcome.diagnostic then issue.code
  else if edge.citationChecks.any (fun c =>
      c.status == .pending &&
      match cycleIndex[c.target]? with
      | some cid => c.outstanding.any (fun out => cycleIndex[out]? == some cid)
      | none => false) then
    "policy-citation-cycle"
  else if edge.citationChecks.any (·.status == .unassessed) then "policy-citation-unassessed"
  else if edge.citationChecks.any (·.status == .pending) then "policy-citation-pending"
  else if g.offSiteComplete edge then "off-site-complete"
  else "off-site-incomplete"

/-- Whether a use incidence is unresolved given a site-inclusion predicate `isOnSite`. -/
def ObligationGraph.unresolvedUse (g : ObligationGraph) (isOnSite : Name → Bool)
    (edge : UseEdge) : Bool :=
  edge.resolutionOutcome.diagnostic.isSome ||
    (!isOnSite edge.authoredSelector.node && !g.offSiteComplete edge)

/-- Extract formalization work targets, citation checks, readiness, and citation cycles
for nodes passing `includeNode`. -/
def ObligationGraph.formalizationWork (g : ObligationGraph) (includeNode : Name → Bool) :
    FormalizationWork :=
  let included (target : RealizationKey) :=
    target.format == `lean && includeNode target.node
  let readyTargets := g.snapshot.actions.filterMap fun row => do
    let .createTarget target := row.action | none
    guard (included target)
    return target
  let citations := groupBy (g.snapshot.uses.flatMap fun edge =>
    edge.citationChecks.filterMap fun check =>
      if included check.target then some (check.target, check) else none)
  let targets := canonical (readyTargets ++ citations.toArray.map Prod.fst)
  {
    targets := groupBy (targets.map fun target => (target.node, target))
    citations
    ready := readyTargets.foldl (fun out target => out.insert target.node) {}
    cycleIndex := cyclicRealizationIndex g.allCycles
  }

/-- Aggregate failed dependency selections over uses whose source node satisfies `includeNode`. -/
def ObligationGraph.failedSelectionSummary (g : ObligationGraph) (includeNode : Name → Bool) :
    FailedSelectionSummary :=
  g.snapshot.uses.foldl (init := {}) fun acc edge =>
    if !includeNode edge.source.node then acc
    else match edge.resolutionOutcome.diagnostic with
      | none => acc
      | some issue =>
        {
          failedCount := acc.failedCount + 1
          failedNativeCount := acc.failedNativeCount + (if edge.ordinaryNative then 1 else 0)
          byCode := acc.byCode.alter issue.code fun count => some (count.getD 0 + 1)
        }

end Informal.Frontier
