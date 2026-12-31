/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Vbp.Status

public section

namespace VersoBlueprint.Vbp.Navigation

open Lean Informal.Frontier Informal.Realizations Informal.Validation

inductive Vertex where
  | realization (key : RealizationKey)
  | requirement (key : RequirementKey)
  deriving Inhabited, BEq, Hashable, ToJson

private def Vertex.realization? : Vertex → Option RealizationKey
  | .realization key => some key
  | .requirement key => key.subject.realization?

/-- A walk includes policy and relation steps in addition to authored use edges. -/
inductive Purpose where
  | citation
  | validation
  | policy
  | relation
  deriving Inhabited, BEq, ToJson

structure PathStep where
  source : Vertex
  target : Vertex
  edgePurpose : Purpose
  deriving Inhabited, ToJson

/-- A captured action and one shortest navigation path to it. An empty path
means the action is anchored at the selected realization itself. -/
structure ActionPath where
  action : Action
  path : Array PathStep

/-- The semantic endpoint through which this path reached a review. A
prerequisite may reach the check directly, without visiting either endpoint.
An anchor explains navigation and does not assign the review to a node. -/
def ActionPath.reviewAnchor? (route : ActionPath) : Option RealizationKey := do
  let .reviewCorrespondence .. := route.action | none
  let step ← route.path.back?
  guard (step.edgePurpose == .relation)
  step.source.realization?

end VersoBlueprint.Vbp.Navigation

namespace VersoBlueprint.Vbp.Internal

open Navigation
open Lean Informal.Frontier Informal.Realizations Informal.Validation
open Informal.RealizationDisplay (Link)

/-- A policy citation check, kept with the authored source that carries it. -/
private structure TargetCheck where
  source : RealizationKey
  visible : Bool
  check : CitationCheck

private structure FrontierIndex extends Lookup where
  keys : Std.HashMap Name (Array RealizationKey)
  known : Std.HashSet RealizationKey
  uses : Std.HashMap RealizationKey (Array UseEdge)
  requirementKeys : Std.HashMap RealizationKey (Array RequirementKey)
  relationRequirements : Std.HashMap TranslationKey (Array RequirementKey)
  incidences : Std.HashMap RealizationKey (Array TranslationKey)
  policySources : Std.HashMap RealizationKey (Array TranslationKey)
  /-- Citation checks by the exact policy target whose creation they gate. -/
  checksByTarget : Std.HashMap RealizationKey (Array TargetCheck)
  /-- Creation is indexed by its anchors and target. Native work and reviews
  are indexed by their exact requirement. -/
  actionsAt : Std.HashMap Vertex (Array Action)
  nodesWithDiagnostics : NameSet

private def groupBy {κ α : Type} [BEq κ] [Hashable κ] (rows : Array (κ × α)) :
    Std.HashMap κ (Array α) :=
  rows.foldl (init := {}) fun out (key, value) =>
    out.alter key fun row => some ((row.getD #[]).push value)

private def FrontierIndex.build (manifest : ManifestFile) : FrontierIndex := Id.run do
  let data := manifest.frontier
  let modelKeys := data.realizations.map (·.key)
  -- Many edges can share a source or target. Sort only the distinct keys,
  -- retaining canonical root order for ties between shortest paths.
  let known := Std.HashSet.ofArray (modelKeys ++
    data.uses.flatMap (fun edge => #[edge.source] ++ edge.selectedTargets) ++
    data.requirements.filterMap (·.key.subject.realization?) ++ data.actions.flatMap (·.anchors) ++
    data.relations.flatMap (fun row => semanticKeys row.source ++ semanticKeys row.target))
  let incidences := groupBy (data.relations.flatMap fun row =>
    (semanticKeys row.source ++ semanticKeys row.target).map (·, row.key))
  return {
    toLookup := data.lookup
    keys := groupBy ((canonical known.toArray).map fun key => (key.node, key))
    known
    uses := groupBy (data.uses.filterMap fun edge => if edge.defaultVisible then some (edge.source, edge) else none)
    requirementKeys := groupBy (data.requirements.filterMap fun row =>
      row.key.subject.realization?.map (·, row.key))
    relationRequirements := groupBy (data.requirements.filterMap fun row =>
      row.key.subject.translation?.map (·, row.key))
    incidences := incidences.map fun _ => canonical
    policySources := (groupBy (data.relations.flatMap fun row =>
      if row.kind == .formalization || row.kind == .informalization then
        (semanticKeys row.source).map (·, row.key)
      else #[])).map fun _ => canonical
    checksByTarget := groupBy (data.uses.flatMap fun edge => edge.citationChecks.map fun check =>
      (check.target, { source := edge.source, visible := edge.defaultVisible, check }))
    actionsAt := groupBy (data.actions.flatMap fun row => match row.action with
      | .createTarget target =>
        (canonical (row.anchors.push target)).map fun key => (Vertex.realization key, row.action)
      | .finishNative req | .reviewCorrespondence req => #[(Vertex.requirement req, row.action)])
    nodesWithDiagnostics := data.sourceDiagnostics.foldl (init := {}) fun out entry =>
      if entry.node.isAnonymous then out else out.insert entry.node }

private def useNeighbors (edge : UseEdge) : Array (Vertex × Purpose) :=
  let targets := edge.resolutionOutcome.requirements
  let purpose : Purpose := match edge.edgePurpose with
    | .citation => .citation
    | .validation => .validation
  let realizations (keys : Array RealizationKey) := keys.map (Vertex.realization ·, purpose)
  if edge.edgePurpose == .validation && !targets.isEmpty then
    let covered := targets.foldl (init := ({} : Std.HashSet RealizationKey)) fun out key =>
      if let some target := key.subject.realization? then out.insert target else out
    targets.map (Vertex.requirement ·, purpose) ++ realizations (edge.selectedTargets.filter (!covered.contains ·))
  else
    realizations edge.selectedTargets

private def FrontierIndex.neighbors (index : FrontierIndex) (vertex : Vertex) : Array (Vertex × Purpose) :=
  match vertex with
  | .realization key =>
    let edges := index.uses[key]?.getD #[]
    let uses := edges.flatMap useNeighbors
    let outstanding := edges.flatMap fun edge =>
      if edge.edgePurpose == .citation then
        (canonical (edge.citationChecks.flatMap (·.outstanding))).filterMap fun target =>
          if index.known.contains target then some (Vertex.realization target, Purpose.policy) else none
      else #[]
    let validations := (index.requirementKeys[key]?.getD #[]).map (Vertex.requirement ·, Purpose.validation)
    -- Visit the authored destinations first so a directly selected role keeps its citation step.
    uses ++ outstanding ++ validations
  | .requirement key =>
    let prerequisites := (index.requirements[key]?.map (·.prerequisites)).getD #[]
    prerequisites.map (Vertex.requirement ·, Purpose.validation)

/-- Blocking successors of a policy target: the exact destination roles its
pending citation checks wait on. Requirements block only through their own
prerequisites, so citation and requirement cycles never mix. -/
private def FrontierIndex.citationBlockers (index : FrontierIndex) (target : RealizationKey) :
    Array RealizationKey :=
  canonical ((index.checksByTarget[target]?.getD #[]).flatMap fun row =>
    if row.check.status == .pending then row.check.outstanding else #[])

/-- Targets reachable from `seeds` through `citationBlockers`, seeds included. -/
private def FrontierIndex.citationClosure (index : FrontierIndex) (seeds : Array RealizationKey) :
    Array RealizationKey × Std.HashSet RealizationKey := Id.run do
  let mut vertices := #[]
  let mut seen : Std.HashSet RealizationKey := {}
  for seed in seeds do
    unless seen.contains seed do
      seen := seen.insert seed
      vertices := vertices.push seed
  let mut head := 0
  while h : head < vertices.size do
    let current := vertices[head]
    head := head + 1
    for next in index.citationBlockers current do
      unless seen.contains next do
        seen := seen.insert next
        vertices := vertices.push next
  return (vertices, seen)

/-- Citation deadlocks among the targets reachable from `seeds`, as sorted members. -/
private def FrontierIndex.citationCycles (index : FrontierIndex) (seeds : Array RealizationKey) :
    Array (Array RealizationKey) := Id.run do
  let (vertices, seen) := index.citationClosure seeds
  let successors (key : RealizationKey) := (index.citationBlockers key).toList.filter seen.contains
  let mut cycles := #[]
  for component in Lean.SCC.scc vertices.toList successors do
    match component with
    | [] => pure ()
    | key :: rest =>
      unless rest.isEmpty && !(successors key).contains key do
        cycles := cycles.push (canonical component.toArray)
  return cycles

private def cycleIndex (cycles : Array (Array RealizationKey)) : Std.HashMap RealizationKey Nat :=
  cycles.size.fold (init := {}) fun i _ out =>
    cycles[i]!.foldl (fun out key => out.insert key i) out

private structure Visit where
  distance : Nat := 0
  predecessor : Option (Vertex × Purpose) := none

private structure Walk where
  vertices : Array Vertex
  visits : Std.HashMap Vertex Visit

/-- The queue stores identities. Only rows emitted by the query materialize a path. -/
private def FrontierIndex.walk (index : FrontierIndex) (roots : Array RealizationKey) : Walk := Id.run do
  let mut vertices := roots.map Vertex.realization
  let mut visits := vertices.foldl (fun out root => out.insert root {}) ({} : Std.HashMap Vertex Visit)
  let mut head := 0
  let mut traversedPolicies : Std.HashSet TranslationKey := {}
  let mut traversedRelationRequirements : Std.HashSet TranslationKey := {}
  while h : head < vertices.size do
    let current := vertices[head]
    head := head + 1
    let mut neighbors := index.neighbors current
    if let some key := current.realization? then
      -- The authored citation owns the path when its source is already in
      -- the same or an earlier BFS layer. Otherwise follow only the checks
      -- belonging to this exact destination, without activating sibling policies.
      let depth := (visits[current]?.map (·.distance)).getD 0
      let gated := (index.checksByTarget[key]?.getD #[]).flatMap fun row =>
        if !row.visible || row.check.status != .pending ||
            (visits[Vertex.realization row.source]?).any (·.distance ≤ depth) then #[]
        else row.check.outstanding
      for target in canonical gated do
        if index.known.contains target then neighbors := neighbors.push (.realization target, Purpose.policy)
      for relation in index.incidences[key]?.getD #[] do
        if traversedRelationRequirements.contains relation then continue
        traversedRelationRequirements := traversedRelationRequirements.insert relation
        neighbors := neighbors ++ (index.relationRequirements[relation]?.getD #[]).map
          (Vertex.requirement ·, Purpose.relation)
      for relation in index.policySources[key]?.getD #[] do
        if traversedPolicies.contains relation then continue
        traversedPolicies := traversedPolicies.insert relation
        let some row := index.relations[relation]? | continue
        neighbors := neighbors ++ (semanticKeys row.target).map (Vertex.realization ·, Purpose.policy)
    let distance := (visits[current]?.map (·.distance)).getD 0 + 1
    for (next, purpose) in neighbors do
      unless visits.contains next do
        visits := visits.insert next { distance, predecessor := some (current, purpose) }
        vertices := vertices.push next
  return { vertices, visits }

/-- A reached target can depend on a citation whose prose source is outside the
walk. Expose that citation as evidence without expanding unrelated policies
owned by the same prose source. Use the closest relevant target as witness. -/
private def Walk.policyCitation? (walk : Walk) (edge : UseEdge) : Option (UseEdge × RealizationKey) := do
  guard (edge.defaultVisible && edge.edgePurpose == .citation)
  let checks := edge.citationChecks.filter fun check => walk.visits.contains (.realization check.target)
  let pending := checks.filter (·.status != .complete)
  let first ← pending[0]?
  let distance (check : CitationCheck) :=
    (walk.visits[Vertex.realization check.target]?.map (·.distance)).getD walk.vertices.size
  let closest := pending.foldl (fun best c => if distance c < distance best then c else best) first
  return ({ edge with citationChecks := checks }, closest.target)

private def Walk.path (walk : Walk) (vertex : Vertex) : Array PathStep := Id.run do
  let mut cursor := vertex
  let mut steps := #[]
  for _ in [:walk.vertices.size] do
    let some (previous, edgePurpose) := walk.visits[cursor]?.bind (·.predecessor) | break
    steps := steps.push { source := previous, target := cursor, edgePurpose }
    cursor := previous
  return steps.reverse

/-- A prerequisite can name a requested proof before the proof exists.
Include creation anchored at its subject without traversing unrelated uses or
other checks on that subject. -/
private def FrontierIndex.actionsFor (index : FrontierIndex) (vertex : Vertex) : Array Action := Id.run do
  let direct := index.actionsAt[vertex]?.getD #[]
  let .requirement req := vertex | return direct
  let some key := req.subject.realization? | return direct
  let some creation := index.actionsAt[Vertex.realization key]? | return direct
  return direct ++ creation

/-- Use the same witnesses for Lean callers and the CLI. Creation may be
reachable from multiple anchors. A review is reached through the relation or
as a prerequisite, never by stopping early at one of its endpoints. -/
private def Walk.actionPaths (walk : Walk) (index : FrontierIndex) : Array ActionPath := Id.run do
  let mut seen : Std.HashSet Action := {}
  let mut found := #[]
  for vertex in walk.vertices do
    for action in index.actionsFor vertex do
      unless seen.contains action do
        seen := seen.insert action
        found := found.push { action, path := walk.path vertex }
  return found

private def compactRoleRef (key : RealizationKey) : Json :=
  Json.arr #[toJson key.origin, toJson key.format, toJson key.role]

private def compactRealizationRef (key : RealizationKey) : Json :=
  Json.arr #[toJson key.node, toJson key.origin, toJson key.format, toJson key.role]

private def compactObjectRef (obj : ObjectKey) : Json :=
  Json.arr #[toJson obj.context.system, toJson obj.context.project, Json.str obj.native]

private def compactVertexRef : Vertex → Json
  | .realization key =>
    Json.arr #[Json.str "r", toJson key.node, toJson key.origin, toJson key.format, toJson key.role]
  | .requirement key =>
    match key with
    | .named (.realization r) name =>
      Json.arr #[Json.str "req", Json.str "r", compactRealizationRef r, toJson name]
    | .named (.declaration r obj) name =>
      Json.arr #[Json.str "req", Json.str "d", compactRealizationRef r, compactObjectRef obj, toJson name]
    | _ => Json.arr #[Json.str "req", toJson key]

private def compactPathStepJson (step : PathStep) : Json :=
  Json.mkObj [
    ("to", compactVertexRef step.target),
    ("edgePurpose", toJson step.edgePurpose)
  ]

private def compactPathJson (steps : Array PathStep) (isSettled : Vertex → Bool) : Json := Id.run do
  let mut out : Array Json := #[]
  let mut i := 0
  while i < steps.size do
    let step := steps[i]!
    if isSettled step.target && i + 1 < steps.size then
      let mut j := i + 1
      while j + 1 < steps.size && isSettled steps[j]!.target do
        j := j + 1
      let skipped := j - i
      if skipped >= 2 then
        let lastStep := steps[j - 1]!
        out := out.push <| Json.mkObj [
          ("skippedCompleted", Json.num skipped),
          ("to", compactVertexRef lastStep.target),
          ("edgePurpose", toJson lastStep.edgePurpose)
        ]
        i := j
      else
        out := out.push (compactPathStepJson step)
        i := i + 1
    else
      out := out.push (compactPathStepJson step)
      i := i + 1
  return Json.arr out

private def pathJson (steps : Array PathStep) (full : Bool)
    (isSettled : Vertex → Bool := fun _ => false) : Json :=
  if full then toJson steps else compactPathJson steps isSettled

private def actionJson (route : ActionPath) (full : Bool := false)
    (isSettled : Vertex → Bool := fun _ => false)
    (requirements : Std.HashMap RequirementKey RequirementRow := {}) : Json :=
  let { action, path } := route
  let (kind, label, bindingFields) := match action with
    | .createTarget target => ("create-target", some target.node, [])
    | .finishNative req => ("finish-native", req.subject.realization?.map RealizationKey.node, [])
    | .reviewCorrespondence req =>
      let bindingFields := match requirements[req]?.bind (·.binding?) with
        | some binding => [("binding", Json.str binding)]
        | none => []
      ("review-correspondence", route.reviewAnchor?.map RealizationKey.node, bindingFields)
  Json.mkObj ([("kind", toJson kind), ("label", label.map nameJson |>.getD .null),
    ("action", toJson action)] ++ bindingFields ++ [("path", pathJson path full isSettled)])

private def offSiteComplete (index : FrontierIndex) (edge : UseEdge) : Bool :=
  edge.edgePurpose == .citation ||
    (!edge.resolutionOutcome.requirements.isEmpty &&
      edge.resolutionOutcome.requirements.all (fun key =>
        (index.requirements[key]?).any (·.status == .complete)))

private def useReason (index : FrontierIndex) (edge : UseEdge) : String :=
  if let some issue := edge.resolutionOutcome.diagnostic then issue.code
  else if offSiteComplete index edge then "off-site-complete"
  else "off-site-incomplete"

private def unresolved (index : FrontierIndex) (site : ManifestIndex) (edge : UseEdge) : Bool :=
  edge.resolutionOutcome.diagnostic.isSome ||
    (!site.nodesByLabel.contains edge.authoredSelector.node && !offSiteComplete index edge)

private def selectorOrigin? : AuthoredTarget → Option Name
  | .exact key => some key.origin
  | .reachedBase base _ => some base.origin
  | .bare .. => none

/-- `cycles` maps citation-cycle members to a cycle id. `blocksRoot?` is set
only for citations with open checks, whose gated targets the snapshot records. -/
private def useJson (index : FrontierIndex) (edge : UseEdge)
    (path : Array PathStep := #[]) (full : Bool := false)
    (cycles : Std.HashMap RealizationKey Nat := {}) (blocksRoot? : Option Bool := none) : Json :=
  let deadlocked (check : CitationCheck) := check.status == .pending &&
    (cycles[check.target]?).any fun id => check.outstanding.any (cycles[·]? == some id)
  let reason :=
    if edge.resolutionOutcome.diagnostic.isSome then useReason index edge
    else if edge.citationChecks.any deadlocked then "policy-citation-cycle"
    else if edge.citationChecks.any (·.status == .unassessed) then "policy-citation-unassessed"
    else if edge.citationChecks.any (·.status == .pending) then "policy-citation-pending"
    else useReason index edge
  let blockingFields := match blocksRoot? with
    | some blocks => [("blocksRoot", Json.bool blocks)]
    | none => []
  if full then
    Json.mkObj ([("label", nameJson edge.authoredSelector.node), ("referringLabel", nameJson edge.source.node),
      ("selection", toJson edge), ("reason", toJson reason)] ++ blockingFields ++ [("path", toJson path)])
  else
    let outstanding := canonical (edge.citationChecks.flatMap (·.outstanding))
    let targetOriginFields := match selectorOrigin? edge.authoredSelector with
      | some origin => [("targetOrigin", toJson origin)]
      | none => []
    let diagFields := match edge.resolutionOutcome.diagnostic with
      | some d => [("diagnosticCode", Json.str d.code), ("diagnosticMessage", Json.str d.message)]
      | none => []
    let outstandingFields :=
      if outstanding.isEmpty then []
      else [("outstanding", Json.arr (outstanding.map compactRealizationRef))]
    Json.mkObj ([
      ("label", nameJson edge.authoredSelector.node),
      ("referringLabel", nameJson edge.source.node),
      ("sourceOrigin", toJson edge.source.origin),
      ("sourceFormat", toJson edge.source.format),
      ("reason", toJson reason)
    ] ++ blockingFields ++ targetOriginFields ++ diagFields ++ outstandingFields)

/-- Visit each relation at its first encounter, whether via a review or
an endpoint. Context endpoints do not add routes to the walk. -/
private def Walk.relations (walk : Walk) (index : FrontierIndex) : Array RelationIncidence := Id.run do
  let mut seen : Std.HashSet TranslationKey := {}
  let mut rows := #[]
  for vertex in walk.vertices do
    -- A prerequisite can reach a declaration check without visiting the
    -- realization as a separate vertex. Its incident relations still count.
    let keys := if let some key := vertex.realization? then
        index.incidences[key]?.getD #[]
      else if let .requirement req := vertex then
        req.subject.translation?.toArray
      else #[]
    for key in keys do
      if seen.contains key then continue
      seen := seen.insert key
      if let some row := index.relations[key]? then rows := rows.push row
  return rows

/-- Presentation is needed only for the relations included in this response. -/
private def relationJson (row : RelationIncidence) (link? : Option Link) (full : Bool) : Json := Id.run do
  if full then
    if let some link := link? then return toJson link
  let header := match link? with
    | some link => linkSummaryFields link (omitDefaults := true)
    | none => relationHeader row.key row.kind.wireName row.standing
  let endpoints (es : Array Informal.Translations.Endpoint) :=
    let keys := semanticKeys es
    if full then toJson keys else Json.arr (keys.map compactRealizationRef)
  let extra := if full then
      (row.openRequests?.map fun r =>
        let detail := match row.delivery? with
          | some delivery => (toJson r).mergeObj (Json.mkObj [("delivery", toJson delivery)])
          | none => toJson r
        ("openRequests", detail)).toList
    else if link?.isNone then [("rendered", Json.bool false)]
    else []
  return Json.mkObj (header ++ [("source", endpoints row.source), ("target", endpoints row.target)] ++ extra)

structure SiteCensus where
  capturedNodeCount : Nat
  uncapturedNodeCount : Nat
  rollup : Informal.Progress.Rollup
  proseOnlyCount : Nat
  unresolvedReferenceCount : Nat
  failedSelectionCount : Nat
  failedNativeSelectionCount : Nat
  failedSelectionsByCode : Std.HashMap String Nat
  sourceDiagnosticCount : Nat

private def openReviewBindings (requirements : Std.HashMap RequirementKey RequirementRow)
    (reqKeys : Array RequirementKey) : Array Json := Id.run do
  let mut seen : Std.HashSet RequirementKey := {}
  let mut out := #[]
  for reqKey in reqKeys do
    if seen.contains reqKey then continue
    seen := seen.insert reqKey
    let some row := requirements[reqKey]? | continue
    unless row.localStatus != .complete do continue
    let .review criterion reviewer := row.contract | continue
    let some binding := row.binding? | continue
    let codes := row.issues.map (·.code)
    let codeFields := if codes.isEmpty then [] else [("codes", toJson codes)]
    out := out.push <| Json.mkObj ([
      ("requirement", toJson row.key),
      ("criterion", Json.str criterion),
      ("reviewer", Json.str reviewer),
      ("binding", Json.str binding)
    ] ++ codeFields)
  return out

open Informal.Realizations.Assessment.Completion in
private def outstandingJson (lookup : Lookup) (item : Outstanding) : Json := Id.run do
  let (kind, key) := match item.request with
    | .subject (.realization k) => ("realization", toJson k)
    | .subject (.translation k) => ("translation", toJson k)
    | .subject subject => ("subject", toJson subject)
    | .requirement k => ("requirement", toJson k)
    | .coverage k => ("coverage", toJson k)
    | .correspondence k => ("correspondence", toJson k)
  let mut fields := [("kind", Json.str kind), ("key", key), ("status", toJson item.result.status)]
  if let some node := item.node? then fields := ("node", nameJson node) :: fields
  if let some policy := item.delivery? then
    fields := [("policySlot", toJson policy.slot), ("policyTarget", toJson policy.target)] ++ fields
  if let some relation := item.relation? then
    fields := [("relationKind", toJson relation.kind), ("standing", toJson relation.standing),
      ("sources", toJson (semanticKeys relation.source)), ("targets", toJson (semanticKeys relation.target))] ++ fields
    match item.request with
    | .correspondence _ | .subject (.translation _) =>
      let bindings := openReviewBindings lookup.requirements relation.allRequirements
      unless bindings.isEmpty do fields := ("reviewBindings", Json.arr bindings) :: fields
    | _ => pure ()
  if let .subject (.realization k) := item.request then
    if let some row := lookup.models[k]? then
      let bindings := openReviewBindings lookup.requirements row.required
      unless bindings.isEmpty do fields := ("reviewBindings", Json.arr bindings) :: fields
  unless item.result.codes.isEmpty do fields := ("codes", toJson item.result.codes) :: fields
  unless item.result.blockedBy.isEmpty do fields := ("blockedBy", toJson item.result.blockedBy) :: fields
  return Json.mkObj fields

/-- Only materialize the requested page. A relation target is navigation,
not necessarily the node at which its judgment counts. -/
def outstandingPage (manifest : ManifestFile) (node? : Option Name) (offset limit : Nat) :
    Array Json := Id.run do
  let lookup := manifest.frontier.lookup
  let (_, entries) ← Assessment.Completion.foldOutstandingM manifest.frontier (0, #[]) fun
      (index, entries) item => do
    if entries.size >= limit || (node?.isSome && item.node? != node?) then return (index, entries)
    if index < offset then return (index + 1, entries)
    return (index + 1, entries.push (outstandingJson lookup item))
  return entries

private structure FormalizationWork where
  targets : Std.HashMap Name (Array RealizationKey)
  ready : Std.HashSet RealizationKey

private def FormalizationWork.readyNodeCount (work : FormalizationWork) : Nat :=
  work.targets.fold (init := 0) fun n _ targets =>
    if targets.any work.ready.contains then n + 1 else n

private def formalizationWork (site : ManifestIndex) (index : FrontierIndex) :
    FormalizationWork :=
  let data := site.file.frontier
  -- Both explicit goals and policy deliveries can request Lean targets.
  let includedNode (node : Name) :=
    (site.nodesByLabel[node]?).any (fun row => (site.nodeMetadata? row).isSome)
  let included (target : RealizationKey) :=
    target.format == `lean && includedNode target.node
  let readyTargets := data.readyLeanCreationTargets includedNode
  -- An unwitnessed goal is still a candidate when its policy gates
  -- creation before citation checks run. Only an action grants readiness.
  let goals := data.proofTargets.filterMap fun goal => do
    let .realization key := goal.key.subject | none
    guard (included key)
    return key
  let cited := index.checksByTarget.toArray.filterMap fun (target, _) =>
    if included target then some target else none
  let targets := canonical (readyTargets ++ cited ++ goals)
  { targets := groupBy (targets.map fun target => (target.node, target)), ready := .ofArray readyTargets }

private def workQueueActionsJson (actions : Informal.Progress.ReadyActions) : Array Json := Id.run do
  let mut out : Array Json := #[]
  for native in actions.finishNative do
    out := out.push <| Json.mkObj [
      ("kind", Json.str Informal.Progress.ReadyActionKind.finishNative.wireName),
      ("requirement", toJson native.requirement),
      ("realization", compactRealizationRef native.realization),
      ("stage", Json.str native.stage)
    ]
  for target in actions.createTargets do
    out := out.push <| Json.mkObj [
      ("kind", Json.str Informal.Progress.ReadyActionKind.createTarget.wireName),
      ("target", compactRealizationRef target)
    ]
  return out

private def workQueueEntryStatusFields (assessment? : Option Informal.Validation.NodeAssessment)
    (actions : Informal.Progress.ReadyActions) : List (String × Json) :=
  match assessment?, actions.nativeStage? with
  | some assessment, some stage =>
    let (statementStatus, proofStatus) :=
      Informal.Graph.statusesForAssessment assessment (some stage)
    [("statementStatus", Json.str statementStatus.toText),
     ("proofStatus", Json.str proofStatus.toText)]
  | _, _ => []

def workQueueJson (site : ManifestIndex) (filter : Informal.Progress.NodeFilter := {}) :
    Except String Json := do
  let manifest := site.file
  let resolvedRows : Array (ResolvedNode × Informal.Progress.Entry) :=
    manifest.nodes.filterMap fun row => do
      let resolved ← site.resolveNode? row
      return (resolved, progressEntryOf site resolved)
  let entriesArr := resolvedRows.map Prod.snd
  let catalog := manifestKnownCatalog site entriesArr
  let resolvedFilter ← filter.resolve catalog "vbp query work-queue" (siteOnlyOwners := true)
  let actionsByNode := Informal.Progress.readyActionsByNode entriesArr manifest.frontier
  let effectiveFilter := { resolvedFilter with readyOnly := true }
  let mut entries : Array Json := #[]
  for (resolved, entry) in resolvedRows do
    let rawActions := actionsByNode.getD entry.label {}
    unless entry.matches rawActions effectiveFilter do continue
    let filteredActions := rawActions.filterKind resolvedFilter.actionKind?
    entries := entries.push <| Json.mkObj <|
      compactNodeSummaryFields site resolved ++
      workQueueEntryStatusFields resolved.row.assessment filteredActions ++
      [("actions", Json.arr (workQueueActionsJson filteredActions))]
  return responseJson [("entries", Json.arr entries)]

def siteCensus (index : ManifestIndex) : SiteCensus := Id.run do
  let manifest := index.file
  let frontier := FrontierIndex.build manifest
  let entries : Array Informal.Progress.Entry :=
    manifest.nodes.filterMap fun row => (index.resolveNode? row).map (progressEntryOf index)
  let rollup := Informal.Progress.computeRollup entries manifest.frontier
  let prose := manifest.frontier.realizations.foldl (init := ({} : NameSet)) fun seen row =>
    if !row.planned && isProseFormat row.key.format then seen.insert row.key.node else seen
  let mut capturedNodeCount := 0
  let mut failedSelectionsByCode := {}
  let mut failedSelectionCount := 0
  let mut failedNativeSelectionCount := 0
  let mut unresolvedReferenceCount := 0
  for row in manifest.nodes do
    if row.assessment.isSome then
      capturedNodeCount := capturedNodeCount + 1
  let sourceDiagnosticCount := (activeSourceDiagnostics index).size
  for edge in manifest.frontier.uses do
    unless index.nodesByLabel.contains edge.source.node do continue
    if edge.defaultVisible && unresolved frontier index edge then
      unresolvedReferenceCount := unresolvedReferenceCount + 1
    if let some issue := edge.resolutionOutcome.diagnostic then
      failedSelectionCount := failedSelectionCount + 1
      failedSelectionsByCode := incrementCount failedSelectionsByCode issue.code
      if edge.ordinaryNative then
        failedNativeSelectionCount := failedNativeSelectionCount + 1
  return {
    capturedNodeCount, uncapturedNodeCount := manifest.nodes.size - capturedNodeCount, rollup
    proseOnlyCount := (manifest.nodes.filter fun row =>
      prose.contains row.label &&
      !(row.assessment.any (·.hasNative))).size
    unresolvedReferenceCount, failedSelectionCount, failedNativeSelectionCount, failedSelectionsByCode
    sourceDiagnosticCount }

structure ProseBacklogOptions where
  readyOnly : Bool := false
  full : Bool := false

def proseBacklogJson (site : ManifestIndex) (opts : ProseBacklogOptions := {}) : Json := Id.run do
  let manifest := site.file
  let index := FrontierIndex.build manifest
  let capturedCount := (manifest.nodes.filter (·.assessment.isSome)).size
  let work := formalizationWork site index
  let cycles := cycleIndex (index.citationCycles (index.checksByTarget.toArray.map Prod.fst))
  let mut totalCount : Nat := 0
  let mut cyclicCount : Nat := 0
  let mut entries := #[]
  for row in manifest.nodes do
    let targets := work.targets[row.label]?.getD #[]
    unless !targets.isEmpty do continue
    let some resolved := site.resolveNode? row | continue
    totalCount := totalCount + 1
    let isReady := targets.any work.ready.contains
    let inCycle := targets.any cycles.contains
    if inCycle then cyclicCount := cyclicCount + 1
    if opts.readyOnly && !isReady then continue
    let candidates := targets.map fun target =>
      let checks := canonical ((index.checksByTarget[target]?.getD #[]).map (·.check))
      let ready := ("readyToCreate", toJson (work.ready.contains target))
      let cycleField := if cycles.contains target then [("inCycle", Json.bool true)] else []
      if opts.full then
        Json.mkObj ([("target", toJson target), ready, ("citations", toJson checks)] ++ cycleField)
      else
        let pendingCount := checks.countP (·.status == .pending)
        let unassessedCount := checks.countP (·.status == .unassessed)
        let outstanding := canonical (checks.flatMap (·.outstanding))
        Json.mkObj ([
          ("target", compactRealizationRef target), ready,
          ("pendingCount", Json.num pendingCount),
          ("unassessedCount", Json.num unassessedCount)
        ] ++ cycleField ++ if outstanding.isEmpty then [] else
          [("outstanding", Json.arr (outstanding.map compactRealizationRef))])
    let summaryFields :=
      if opts.full then
        nodeSummaryFields site resolved
      else
        compactNodeSummaryFields site resolved
    entries := entries.push <| Json.mkObj (summaryFields ++ [("readyForFormalization", toJson isReady)] ++
      (if inCycle then [("inCycle", Json.bool true)] else []) ++ [("targetCandidates", toJson candidates)])
  let mut unresolvedReferenceCount : Nat := 0
  let mut references : Array Json := #[]
  for edge in manifest.frontier.uses do
    if edge.defaultVisible && site.nodesByLabel.contains edge.source.node && unresolved index site edge then
      unresolvedReferenceCount := unresolvedReferenceCount + 1
      unless opts.readyOnly do
        references := references.push (useJson index edge (full := opts.full) (cycles := cycles))
  return responseJson [
    ("asOf", Json.str (if manifest.completion.isSome then "captured-build" else "uncaptured")),
    ("capturedNodeCount", toJson capturedCount),
    ("uncapturedNodeCount", toJson (manifest.nodes.size - capturedCount)),
    ("readyOnly", Json.bool opts.readyOnly),
    ("totalCount", toJson totalCount),
    ("readyCount", toJson work.readyNodeCount),
    ("cyclicCount", toJson cyclicCount),
    ("unresolvedReferenceCount", toJson unresolvedReferenceCount),
    ("entries", Json.arr entries), ("unresolvedReferences", Json.arr references)]

private def isSettledAncestor (index : FrontierIndex) (site : ManifestIndex) (key : RealizationKey) : Bool :=
  let reqs := index.requirementKeys[key]?.getD #[]
  let ownReqsComplete := reqs.all fun reqKey =>
    (index.requirements[reqKey]?).any (·.status == .complete)
  if !ownReqsComplete || index.nodesWithDiagnostics.contains key.node then
    false
  else
    match index.models[key]? with
    | some row =>
      if !row.issues.isEmpty || !row.required.all (fun k => index.requirements[k]?.any (·.status == .complete)) then
        false
      else if row.standing == .complete then
        true
      else if (row.standing == .unassessed || row.standing == .linked) && isProseFormat key.format && !row.planned then
        let policyRels := index.policySources[key]?.getD #[]
        if !policyRels.isEmpty then
          policyRels.all fun relKey => (index.relations[relKey]?).any (·.standing == .complete)
        else
          (site.nodesByLabel[key.node]?).any fun nodeRow =>
            nodeRow.assessment.any (·.isComplete)
      else
        false
    | none =>
      !reqs.isEmpty

def frontierJson (site : ManifestIndex) (resolved : ResolvedNode)
    (full : Bool := false) : Json := Id.run do
  let rootRow := resolved.row
  let rootEntry := resolved.entry
  let manifest := site.file
  let index := FrontierIndex.build manifest
  let display := Informal.RealizationDisplay.Index.ofLookup index.toLookup
  let rootKeys := index.keys[rootRow.label]?.getD #[]
  let walk := index.walk rootKeys
  -- Navigation reaches authored routes; only targets in this closure gate the root's own targets.
  let (_, blocking) := index.citationClosure rootKeys
  let blocksRoot? (edge : UseEdge) : Option Bool :=
    let openChecks := edge.citationChecks.filter (·.status != .complete)
    if openChecks.isEmpty then none else some (openChecks.any (blocking.contains ·.target))
  let citationCycles := index.citationCycles (walk.vertices.filterMap fun
    | .realization key => some key
    | .requirement _ => none)
  let citationCycleIndex := cycleIndex citationCycles
  let reachableRequirements := walk.vertices.filterMap fun vertex => match vertex with
    | .requirement key => some key
    | _ => none
  let reqSet := reachableRequirements.foldl (·.insert ·) ({} : Std.HashSet RequirementKey)
  let prereqs (key : RequirementKey) := (index.requirements[key]?.map (·.prerequisites)).getD #[]
  let mut openModels : Std.HashSet RealizationKey := {}
  let mut rawCycles : Array (Array RequirementKey × RequirementKey) := #[]
  for component in Lean.SCC.scc reachableRequirements.toList (fun key =>
      (prereqs key).toList.filter reqSet.contains) do
    match component with
    | [] => pure ()
    | key :: rest =>
      unless rest.isEmpty && !(prereqs key).contains key do
        for reqKey in component do
          if let some r := reqKey.subject.realization? then
            openModels := openModels.insert r
          if let some tr := reqKey.subject.translation? then
            if let some topo := index.relations[tr]? then
              for ep in semanticKeys topo.source ++ semanticKeys topo.target do
                openModels := openModels.insert ep
        let distance (key : RequirementKey) :=
          (walk.visits[Vertex.requirement key]?.map (·.distance)).getD walk.vertices.size
        let entry := rest.foldl (fun best next =>
          if (compare (distance next) (distance best)).then (compare next best) == .lt then next else best) key
        rawCycles := rawCycles.push (canonical component.toArray, entry)
  for members in citationCycles do
    for key in members do
      openModels := openModels.insert key
  let mut seenModels : Std.HashSet RealizationKey := {}
  let routes := walk.actionPaths index
  for route in routes do
    match route.action with
    | .createTarget target => openModels := openModels.insert target
    | .finishNative req =>
      if let some r := req.subject.realization? then openModels := openModels.insert r
    | .reviewCorrespondence req =>
      if let some topo := req.subject.translation?.bind (index.relations[·]?) then
        for ep in semanticKeys topo.source ++ semanticKeys topo.target do
          openModels := openModels.insert ep
  let reached := walk.relations index
  let included := if full then reached else reached.filter (·.standing != .complete)
  let omittedCompletedRelations := reached.size - included.size
  unless full do
    for row in included do
      for endpoint in semanticKeys row.source ++ semanticKeys row.target do
        openModels := openModels.insert endpoint
  let relations := included.map fun row =>
    let rendered := display.hasLink row &&
      (row.source ++ row.target).any (fun ep => site.nodesByLabel.contains ep.realization.node)
    relationJson row (if rendered then some (display.link row) else none) full
  let mut unresolvedUses := #[]
  let mut candidateDeps : Array (RealizationKey × Vertex) := #[]
  for vertex in walk.vertices do
    let some key := vertex.realization? | continue
    if seenModels.contains key then continue
    seenModels := seenModels.insert key
    if key.node != rootRow.label then
      candidateDeps := candidateDeps.push (key, vertex)
    for edge in index.uses[key]?.getD #[] do
      if unresolved index site edge || edge.citationChecks.any (·.status != .complete) then
        unresolvedUses := unresolvedUses.push (useJson index edge (if full then walk.path vertex else #[])
          (full := full) (cycles := citationCycleIndex) (blocksRoot? := blocksRoot? edge))
        openModels := openModels.insert edge.source
        for check in edge.citationChecks do
          for outKey in check.outstanding do
            openModels := openModels.insert outKey
    if index.actionsAt.contains (.realization key) then openModels := openModels.insert key
  for edge in manifest.frontier.uses do
    if seenModels.contains edge.source then continue
    let some (edge, target) := walk.policyCitation? edge | continue
    let path := if full then
        (walk.path (.realization target)).push {
          source := .realization target, target := .realization edge.source, edgePurpose := .policy }
      else #[]
    unresolvedUses := unresolvedUses.push (useJson index edge path (full := full)
      (cycles := citationCycleIndex) (blocksRoot? := blocksRoot? edge))
    openModels := openModels.insert target
    for check in edge.citationChecks do
      for key in check.outstanding do
        openModels := openModels.insert key
  let isSettledVertex : Vertex → Bool
    | .realization r =>
      r.node != rootRow.label && !openModels.contains r && isSettledAncestor index site r
    | .requirement req =>
      (index.requirements[req]?.any (·.status == .complete)) &&
        match req.subject.realization? with
        | some r => r.node != rootRow.label && !openModels.contains r && isSettledAncestor index site r
        | none => true
  let distance (vertex : Vertex) := (walk.visits[vertex]?.map (·.distance)).getD walk.vertices.size
  let cycles := rawCycles.map (fun (reqs, entry) =>
    Json.mkObj [("requirements", toJson reqs),
      ("path", pathJson (walk.path (.requirement entry)) full isSettledVertex)]) ++
    citationCycles.map fun members =>
      let entry := members.foldl (init := members[0]!) fun best key =>
        if distance (.realization key) < distance (.realization best) then key else best
      Json.mkObj [("requirements", Json.arr #[]), ("realizations", toJson members),
        ("path", pathJson (walk.path (.realization entry)) full isSettledVertex)]
  let nextActions := routes.map (actionJson · (full := full) (isSettled := isSettledVertex)
    (requirements := index.requirements))
  let mut dependencies := #[]
  let mut omittedCompletedAncestors : Nat := 0
  for (key, vertex) in candidateDeps do
    if full then
      let realization := Json.mkObj <| [("key", toJson key)] ++ match index.models[key]? with
        | none => []
        | some row => [("system", toJson row.system), ("planned", toJson row.planned), ("standing", toJson row.standing)]
      dependencies := dependencies.push <| Json.mkObj [
        ("label", nameJson key.node), ("realization", realization),
        ("rendered", toJson (site.nodesByLabel.contains key.node)), ("path", toJson (walk.path vertex))]
    else if !openModels.contains key && isSettledAncestor index site key then
      omittedCompletedAncestors := omittedCompletedAncestors + 1
    else
      let visit := walk.visits[vertex]?.getD {}
      let viaFields := match visit.predecessor with
        | some (pred, purpose) =>
          [("via", compactVertexRef pred), ("edgePurpose", toJson purpose)]
        | none => []
      let renderedFields :=
        if site.nodesByLabel.contains key.node then [] else [("rendered", Json.bool false)]
      let modelFields := match index.models[key]? with
        | none => []
        | some row =>
          [("standing", toJson row.standing)] ++
            if row.planned then [("planned", Json.bool true)] else []
      dependencies := dependencies.push <| Json.mkObj ([
        ("label", nameJson key.node),
        ("realization", compactRoleRef key),
        ("depth", Json.num visit.distance)
      ] ++ renderedFields ++ modelFields ++ viaFields)
  let metadata := Json.mkObj (nodeSummaryFields site resolved ++ [
    ("sourceLocation", (rootEntry.map (toJson ·.sourceLocation)).getD .null),
    ("assessment", compactAssessmentJson (display.node rootRow.label) rootRow
      (manifest.frontier.actionableStageMap.get? rootRow.label) (omitCompletedLinks := !full)),
    ("declarations", Json.arr (compactDeclarationsJson manifest (Informal.PreviewManifest.labelString rootRow.label)))])
  return responseJson [
    ("label", nameJson rootRow.label),
    ("asOf", Json.str (if rootRow.assessment.isSome then "captured-build" else "uncaptured")),
    ("target", metadata), ("dependencies", Json.arr dependencies), ("relations", Json.arr relations),
    ("unresolvedPrerequisites", Json.arr unresolvedUses), ("cycles", Json.arr cycles),
    ("nextActions", Json.arr nextActions), ("counts", Json.mkObj [
      ("ancestors", toJson dependencies.size),
      ("omittedCompletedAncestors", toJson omittedCompletedAncestors),
      ("omittedCompletedRelations", toJson omittedCompletedRelations),
      ("unresolvedPrerequisites", toJson unresolvedUses.size),
      ("cycles", toJson cycles.size),
      ("nextActions", toJson nextActions.size)])]

end VersoBlueprint.Vbp.Internal

namespace VersoBlueprint.Vbp.Navigation

open Internal Informal.Frontier Informal.Realizations

/-- A read-only query over one site. Reuse it for multiple goals. -/
structure Query where
  private mk ::
  private index : FrontierIndex

def prepare (manifest : ManifestFile) : Query := ⟨FrontierIndex.build manifest⟩

/-- Direct default-visible uses of this exact key, including unresolved ones.
Retains the authored selector, selected targets, diagnostics and citation checks.
An absent key is distinct from a known key without uses. -/
def Query.directUses? (query : Query) (root : RealizationKey) : Option (Array UseEdge) := do
  guard (query.index.known.contains root)
  return query.index.uses[root]?.getD #[]

/-- One path per action reachable from this exact key, or none for an absent
key. A known key with no actions may still have failed checks. Reachable
reviews can be optional or blocked on prerequisites. Check obligations and
readiness separately before dispatch. -/
def Query.reachableActions? (query : Query) (root : RealizationKey) : Option (Array ActionPath) := do
  guard (query.index.known.contains root)
  return (query.index.walk #[root]).actionPaths query.index

end VersoBlueprint.Vbp.Navigation
