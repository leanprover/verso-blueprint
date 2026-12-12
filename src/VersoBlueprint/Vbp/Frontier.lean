/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.Realizations.ObligationGraph
import VersoBlueprint.Vbp.Status

namespace VersoBlueprint.Vbp.Internal

open Lean Informal.Frontier Informal.Realizations Informal.Validation
open Informal.RealizationDisplay (Link)

/-- Display-only overlay joined onto `ObligationGraph` for CLI JSON formatting. -/
private structure DisplayOverlay where
  models : Std.HashMap RealizationKey Informal.RealizationDisplay.Realization
  relations : Std.HashMap TranslationKey Link

private def buildFrontierContext (manifest : ManifestFile) : ObligationGraph × DisplayOverlay :=
  let models := manifest.nodes.flatMap (·.realizations.realizations)
  let relations := Std.HashMap.ofArray (manifest.nodes.flatMap fun row =>
    row.realizations.links.map fun link => (link.key, link))
  let graph := ObligationGraph.ofSnapshot manifest.frontier (models.map (·.key))
  (graph, { models := .ofArray (models.map fun row => (row.key, row)), relations })

private def compactRoleRef (key : RealizationKey) : Json :=
  Json.arr #[toJson key.origin, toJson key.format, toJson key.role]

private def compactRealizationRef (key : RealizationKey) : Json :=
  Json.arr #[toJson key.node, toJson key.origin, toJson key.format, toJson key.role]

private def compactObjectRef (obj : ObjectKey) : Json :=
  Json.arr #[toJson obj.context.system, toJson obj.context.project, Json.str obj.native]

private def compactVertexRef : ObligationId → Json
  | .realization key =>
    Json.arr #[Json.str "r", toJson key.node, toJson key.origin, toJson key.format, toJson key.role]
  | .requirement key =>
    match key.subject with
    | .realization r =>
      Json.arr #[Json.str "req", Json.str "r", compactRealizationRef r, toJson key.name]
    | .declaration r obj =>
      Json.arr #[Json.str "req", Json.str "d", compactRealizationRef r, compactObjectRef obj, toJson key.name]
    | .translation tr =>
      Json.arr #[Json.str "req", Json.str "t", toJson tr.project, toJson tr.name, toJson key.name]
    | .claim cl =>
      Json.arr #[Json.str "req", Json.str "c", toJson cl.translation.project, toJson cl.translation.name,
        toJson cl.name, toJson key.name]

private def compactPathStepJson (step : PathStep) : Json :=
  Json.mkObj [
    ("to", compactVertexRef step.target),
    ("edgePurpose", toJson step.edgePurpose)
  ]

private def compactPathJson (steps : Array PathStep) (isSettled : ObligationId → Bool) : Json := Id.run do
  let mut out : Array Json := #[]
  let mut i := 0
  while h : i < steps.size do
    let step := steps[i]
    if isSettled step.target && i + 1 < steps.size then
      let mut j := i + 1
      while h2 : j + 1 < steps.size do
        if isSettled steps[j].target then
          j := j + 1
        else
          break
      let skipped := j - i
      if skipped >= 2 then
        if let some lastStep := steps[j - 1]? then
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
    (isSettled : ObligationId → Bool := fun _ => false) : Json :=
  if full then toJson steps else compactPathJson steps isSettled

private def actionJson (action : Action) (path : Array PathStep)
    (owner : Option Name := none) (full : Bool := false)
    (isSettled : ObligationId → Bool := fun _ => false) : Json :=
  let (kind, label) := match action with
    | .createTarget target => ("create-target", some target.node)
    | .finishNative req => ("finish-native", req.subject.realization?.map RealizationKey.node)
    | .reviewCorrespondence .. => ("review-correspondence", owner)
  Json.mkObj [("kind", toJson kind), ("label", label.map nameJson |>.getD .null),
    ("action", toJson action), ("path", pathJson path full isSettled)]

private def selectorOrigin? : AuthoredTarget → Option Name
  | .exact key => some key.origin
  | .reachedBase base _ => some base.origin
  | .bare .. => none

private def useJson (graph : ObligationGraph) (edge : UseEdge)
    (path : Array PathStep := #[]) (full : Bool := false)
    (cycleIndex : Std.HashMap RealizationKey Nat := {}) : Json :=
  let reason := graph.useReason edge cycleIndex
  if full then
    Json.mkObj [("label", nameJson edge.authoredSelector.node), ("referringLabel", nameJson edge.source.node),
      ("selection", toJson edge), ("reason", toJson reason), ("path", toJson path)]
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
    ] ++ targetOriginFields ++ diagFields ++ outstandingFields)

private def offSiteRelationJson (topo : RelationIncidence) (full : Bool) : Json :=
  if full then
    toJson topo
  else
    Json.mkObj [
      ("kind", toJson topo.kind),
      ("name", toJson topo.key.name),
      ("project", toJson topo.key.project),
      ("standing", toJson topo.standing),
      ("rendered", Json.bool false),
      ("source", Json.arr (topo.source.map compactRealizationRef)),
      ("target", Json.arr (topo.target.map compactRealizationRef))
    ]

private def compactRelationJson (link : Link) : Json :=
  let endpointRefs (endpoints : Array Informal.RealizationDisplay.Address) : Array Json :=
    (endpoints.filter (·.role == .semantic)).map fun ep => compactRealizationRef ep.key
  let contractFields :=
    if link.hasCorrespondenceContract then [("hasCorrespondenceContract", Json.bool true)] else []
  let coverageFields := match link.coverageResult with
    | some st => [("coverageResult", toJson st)]
    | none => []
  let correspondenceFields := match link.correspondenceResult with
    | some st => [("correspondenceResult", toJson st)]
    | none => []
  Json.mkObj ([
    ("kind", toJson link.kind),
    ("name", toJson link.name),
    ("project", toJson link.key.project),
    ("standing", toJson link.standing),
    ("source", Json.arr (endpointRefs link.source)),
    ("target", Json.arr (endpointRefs link.target))
  ] ++ contractFields ++ coverageFields ++ correspondenceFields)

structure SiteCensus where
  capturedNodeCount : Nat
  uncapturedNodeCount : Nat
  byState : Std.HashMap String Nat
  actionableCount : Nat
  proseOnlyCount : Nat
  readyProseCount : Nat
  unresolvedReferenceCount : Nat
  failedSelectionCount : Nat
  failedNativeSelectionCount : Nat
  failedSelectionsByCode : Std.HashMap String Nat
  sourceDiagnosticCount : Nat

private def siteHasMetadata (site : ManifestIndex) (node : Name) : Bool :=
  (site.nodesByLabel[node]?).any fun row => (site.nodeMetadata? row).isSome

def siteCensus (manifest : ManifestFile) (index : ManifestIndex := manifest.index) : SiteCensus := Id.run do
  let graph := ObligationGraph.ofSnapshot manifest.frontier
  let work := graph.formalizationWork (siteHasMetadata index)
  let stageMap := manifest.frontier.actionableStageMap
  let mut byState := {}
  let mut capturedNodeCount := 0
  for row in manifest.nodes do
    byState := incrementCount byState (nodeAssessmentState row.assessment (stageMap.get? row.label))
    if row.assessment.isSome then
      capturedNodeCount := capturedNodeCount + 1
  let sourceDiagnosticCount := (activeSourceDiagnostics manifest index).size
  let isOnSite (node : Name) := index.nodesByLabel.contains node
  let unresolvedReferenceCount := manifest.frontier.uses.countP fun edge =>
    isOnSite edge.source.node && edge.defaultVisible && graph.unresolvedUse isOnSite edge
  let failed := graph.failedSelectionSummary isOnSite
  return {
    capturedNodeCount, uncapturedNodeCount := manifest.nodes.size - capturedNodeCount, byState
    actionableCount := manifest.nodes.countP (fun row => (workQueueAssessment? stageMap row).isSome)
    proseOnlyCount := (manifest.nodes.filter fun row =>
      row.realizations.realizations.any (fun model => !model.planned && isProseFormat model.key.format) &&
      !(row.assessment.any (·.hasNative))).size
    readyProseCount := work.ready.size
    unresolvedReferenceCount
    failedSelectionCount := failed.failedCount
    failedNativeSelectionCount := failed.failedNativeCount
    failedSelectionsByCode := failed.byCode
    sourceDiagnosticCount }

structure ProseBacklogOptions where
  readyOnly : Bool := false
  full : Bool := false

def proseBacklogJson (manifest : ManifestFile) (opts : ProseBacklogOptions := {}) : Json := Id.run do
  let site := manifest.index
  let graph := ObligationGraph.ofSnapshot manifest.frontier
  let capturedCount := (manifest.nodes.filter (·.assessment.isSome)).size
  let work := graph.formalizationWork (siteHasMetadata site)
  let mut totalCount : Nat := 0
  let mut cyclicCount : Nat := 0
  let mut entries := #[]
  for row in manifest.nodes do
    let targets := work.targets[row.label]?.getD #[]
    unless !targets.isEmpty do continue
    let some node := site.nodeMetadata? row | continue
    totalCount := totalCount + 1
    let isReady := work.ready.contains row.label
    let inCycle := targets.any work.cycleIndex.contains
    if inCycle then
      cyclicCount := cyclicCount + 1
    if opts.readyOnly && !isReady then continue
    let candidates := targets.map fun target =>
      let checks := canonical (work.citations[target]?.getD #[])
      let cycleField := if work.cycleIndex.contains target then [("inCycle", Json.bool true)] else []
      if opts.full then
        Json.mkObj ([("target", toJson target), ("citations", toJson checks)] ++ cycleField)
      else
        let pendingCount := checks.countP (·.status == .pending)
        let unassessedCount := checks.countP (·.status == .unassessed)
        let outstanding := canonical (checks.flatMap (·.outstanding))
        Json.mkObj ([
          ("target", compactRealizationRef target),
          ("pendingCount", Json.num pendingCount),
          ("unassessedCount", Json.num unassessedCount)
        ] ++ cycleField ++ if outstanding.isEmpty then [] else
          [("outstanding", Json.arr (outstanding.map compactRealizationRef))])
    let summaryFields :=
      if opts.full then
        nodeSummaryFields node (site.primaryEntry? row)
      else
        compactNodeSummaryFields node (site.primaryEntry? row)
    let cycleEntryField := if inCycle then [("inCycle", Json.bool true)] else []
    entries := entries.push <| Json.mkObj (summaryFields ++
      [("readyForFormalization", toJson isReady)] ++ cycleEntryField ++
      [("targetCandidates", toJson candidates)])
  let isOnSite (node : Name) := site.nodesByLabel.contains node
  let mut unresolvedReferenceCount : Nat := 0
  let mut references : Array Json := #[]
  for edge in manifest.frontier.uses do
    if edge.defaultVisible && isOnSite edge.source.node && graph.unresolvedUse isOnSite edge then
      unresolvedReferenceCount := unresolvedReferenceCount + 1
      unless opts.readyOnly do
        references := references.push (useJson graph edge (full := opts.full)
          (cycleIndex := work.cycleIndex))
  return responseJson [
    ("asOf", Json.str (if capturedCount == 0 then "uncaptured" else "captured-build")),
    ("capturedNodeCount", toJson capturedCount),
    ("uncapturedNodeCount", toJson (manifest.nodes.size - capturedCount)),
    ("readyOnly", Json.bool opts.readyOnly),
    ("totalCount", toJson totalCount),
    ("readyCount", toJson work.ready.size),
    ("cyclicCount", toJson cyclicCount),
    ("unresolvedReferenceCount", toJson unresolvedReferenceCount),
    ("entries", Json.arr entries), ("unresolvedReferences", Json.arr references)]

/-- Policy formalization obligations for `why-not-complete` on unformalized prose nodes.
Returns an empty list when the node has no pending policy formalization targets. -/
def whyNotCompletePolicyFields (manifest : ManifestFile) (row : NodeRow) : List (String × Json) :=
  let site := manifest.index
  let graph := ObligationGraph.ofSnapshot manifest.frontier
  let work := graph.formalizationWork (siteHasMetadata site)
  let targets := work.targets[row.label]?.getD #[]
  if targets.isEmpty then []
  else
    let items := targets.map fun target =>
      let checks := canonical (work.citations[target]?.getD #[])
      let ready := graph.actions.contains (.createTarget target)
      let inCycle := work.cycleIndex.contains target
      let outstanding := canonical (checks.flatMap (·.outstanding))
      Json.mkObj ([
        ("target", compactRealizationRef target),
        ("readyForFormalization", Json.bool ready)
      ] ++ (if inCycle then [("inCycle", Json.bool true)] else []) ++
        (if outstanding.isEmpty then [] else [("outstanding", Json.arr (outstanding.map compactRealizationRef))]))
    [("policyObligations", Json.arr items)]

private def isSettledAncestor (graph : ObligationGraph) (overlay : DisplayOverlay)
    (site : ManifestIndex) (key : RealizationKey) : Bool :=
  let reqs := graph.requirementsByRealization[key]?.getD #[]
  let ownReqsComplete := reqs.all fun reqKey => graph.isComplete (.requirement reqKey)
  if !ownReqsComplete || graph.nodesWithDiagnostics.contains key.node then
    false
  else
    match overlay.models[key]? with
    | some row =>
      if !row.reasons.isEmpty || !row.requirements.all (·.status == .complete) then
        false
      else if row.standing == .complete then
        true
      else if (row.standing == .unassessed || row.standing == .linked) && isProseFormat key.format && !row.planned then
        let policyRels := graph.policySources[key]?.getD #[]
        if !policyRels.isEmpty then
          policyRels.all fun relKey =>
            match overlay.relations[relKey]? with
            | some relRow => relRow.standing == .complete
            | none => (graph.topology[relKey]?).any (·.standing == .complete)
        else
          (site.nodesByLabel[key.node]?).any fun nodeRow =>
            nodeRow.assessment.any (·.isComplete)
      else
        false
    | none =>
      !reqs.isEmpty

def frontierJson (manifest : ManifestFile) (rootRow : NodeRow)
    (rootNode : NodeOccurrenceMetadata) (rootEntry : Option Entry) (full : Bool := false) : Json := Id.run do
  let site := manifest.index
  let (graph, overlay) := buildFrontierContext manifest
  let walk := graph.walk (graph.keysByNode[rootRow.label]?.getD #[])
  let rawCycles := graph.cyclesFrom walk
  let cycleIndex := cyclicRealizationIndex rawCycles
  let mut openModels : Std.HashSet RealizationKey := {}
  for cycle in rawCycles do
    for r in cycle.realizations do
      openModels := openModels.insert r
    for reqKey in cycle.requirements do
      if let some r := reqKey.subject.realization? then
        openModels := openModels.insert r
      if let some tr := reqKey.subject.translation? then
        if let some topo := graph.topology[tr]? then
          for ep in topo.source ++ topo.target do
            openModels := openModels.insert ep
  let mut seenModels : Std.HashSet RealizationKey := {}
  let mut seenRelations : Std.HashSet TranslationKey := {}
  let mut seenActions : Std.HashSet Action := {}
  let mut rawActions : Array (Action × ObligationId × Option Name) := #[]
  let mut relations : Array Json := #[]
  let mut omittedCompletedRelations : Nat := 0
  let mut unresolvedUses := #[]
  let mut candidateDeps : Array (RealizationKey × ObligationId) := #[]
  let recordRelation (relation : TranslationKey)
      (seenRelations : Std.HashSet TranslationKey) (relations : Array Json)
      (omittedCompletedRelations : Nat) (openModels : Std.HashSet RealizationKey) :=
    if seenRelations.contains relation then
      (seenRelations, relations, omittedCompletedRelations, openModels)
    else
      let seenRelations := seenRelations.insert relation
      match overlay.relations[relation]? with
      | some row =>
        if full then
          (seenRelations, relations.push (toJson row), omittedCompletedRelations, openModels)
        else if row.standing == .complete then
          (seenRelations, relations, omittedCompletedRelations + 1, openModels)
        else
          let openModels := (row.source ++ row.target).foldl (init := openModels) fun out ep =>
            if ep.role == .semantic then out.insert ep.key else out
          (seenRelations, relations.push (compactRelationJson row), omittedCompletedRelations, openModels)
      | none =>
        match graph.topology[relation]? with
        | none => (seenRelations, relations, omittedCompletedRelations, openModels)
        | some topo =>
          let relReqs := graph.requirementsByRelation[relation]?.getD #[]
          let isComplete :=
            topo.standing == .complete &&
              relReqs.all fun reqKey => graph.isComplete (.requirement reqKey)
          if full then
            (seenRelations, relations.push (offSiteRelationJson topo true), omittedCompletedRelations, openModels)
          else if isComplete then
            (seenRelations, relations, omittedCompletedRelations + 1, openModels)
          else
            let openModels := (topo.source ++ topo.target).foldl (·.insert ·) openModels
            (seenRelations, relations.push (offSiteRelationJson topo false), omittedCompletedRelations, openModels)
  let isOnSite (node : Name) := site.nodesByLabel.contains node
  for vertex in walk.vertices do
    if let .requirement req := vertex then
      let action := Action.finishNative req
      if graph.actions.contains action && !seenActions.contains action then
        seenActions := seenActions.insert action
        rawActions := rawActions.push (action, vertex, none)
        if let some r := req.subject.realization? then
          openModels := openModels.insert r
      if let some tr := req.subject.translation? then
        let (sr, rels, om, omModels) := recordRelation tr seenRelations relations omittedCompletedRelations openModels
        seenRelations := sr
        relations := rels
        omittedCompletedRelations := om
        openModels := omModels
        let reviewAction := Action.reviewCorrespondence tr req
        if graph.actions.contains reviewAction && !seenActions.contains reviewAction then
          seenActions := seenActions.insert reviewAction
          let owner? := (graph.topology[tr]?).bind (·.source[0]?.map (·.node))
          rawActions := rawActions.push (reviewAction, vertex, owner?)
          if let some topo := graph.topology[tr]? then
            for ep in topo.source ++ topo.target do
              openModels := openModels.insert ep
    let some key := vertex.realization? | continue
    if seenModels.contains key then continue
    seenModels := seenModels.insert key
    if key.node != rootRow.label then
      candidateDeps := candidateDeps.push (key, vertex)
    for edge in graph.visibleUses[key]?.getD #[] do
      if graph.unresolvedUse isOnSite edge || edge.citationChecks.any (·.status != .complete) then
        unresolvedUses := unresolvedUses.push (useJson graph edge (if full then walk.path vertex else #[])
          (full := full) (cycleIndex := cycleIndex))
        openModels := openModels.insert edge.source
        for check in edge.citationChecks do
          for outKey in check.outstanding do
            openModels := openModels.insert outKey
    for relation in graph.incidences[key]?.getD #[] do
      let (sr, rels, om, omModels) := recordRelation relation seenRelations relations omittedCompletedRelations openModels
      seenRelations := sr
      relations := rels
      omittedCompletedRelations := om
      openModels := omModels
    for action in graph.actionsByAnchor[key]?.getD #[] do
      openModels := openModels.insert key
      unless seenActions.contains action do
        seenActions := seenActions.insert action
        rawActions := rawActions.push (action, vertex, some key.node)
        match action with
        | .createTarget target => openModels := openModels.insert target
        | .finishNative req =>
          if let some r := req.subject.realization? then
            openModels := openModels.insert r
        | .reviewCorrespondence tr req =>
          if let some r := req.subject.realization? then
            openModels := openModels.insert r
          if let some topo := graph.topology[tr]? then
            for ep in topo.source ++ topo.target do
              openModels := openModels.insert ep
  let isSettledVertex : ObligationId → Bool
    | .realization r =>
      r.node != rootRow.label && !openModels.contains r && isSettledAncestor graph overlay site r
    | .requirement req =>
      graph.isComplete (.requirement req) &&
        match req.subject.realization? with
        | some r => r.node != rootRow.label && !openModels.contains r && isSettledAncestor graph overlay site r
        | none => true
  let cycles := rawCycles.map fun cycle =>
    let realizationFields :=
      if cycle.realizations.isEmpty then []
      else [("realizations", toJson cycle.realizations)]
    Json.mkObj ([
      ("requirements", toJson cycle.requirements)
    ] ++ realizationFields ++ [
      ("path", pathJson (walk.path cycle.entry) full isSettledVertex)
    ])
  let nextActions := rawActions.map fun (action, vertex, owner?) =>
    actionJson action (walk.path vertex) owner? (full := full) (isSettled := isSettledVertex)
  let mut dependencies := #[]
  let mut omittedCompletedAncestors : Nat := 0
  for (key, vertex) in candidateDeps do
    if full then
      let realization := Json.mkObj <| [("key", toJson key)] ++ match overlay.models[key]? with
        | none => []
        | some row => [("system", toJson row.system), ("planned", toJson row.planned), ("standing", toJson row.standing)]
      dependencies := dependencies.push <| Json.mkObj [
        ("label", nameJson key.node), ("realization", realization),
        ("rendered", toJson (site.nodesByLabel.contains key.node)), ("path", toJson (walk.path vertex))]
    else if !openModels.contains key && isSettledAncestor graph overlay site key then
      omittedCompletedAncestors := omittedCompletedAncestors + 1
    else
      let visit := walk.visits[vertex]?.getD {}
      let viaFields := match visit.predecessor with
        | some (pred, purpose) =>
          [("via", compactVertexRef pred), ("edgePurpose", toJson purpose)]
        | none => []
      let renderedFields :=
        if site.nodesByLabel.contains key.node then [] else [("rendered", Json.bool false)]
      let modelFields := match overlay.models[key]? with
        | none => []
        | some row =>
          [("standing", toJson row.standing)] ++
            if row.planned then [("planned", Json.bool true)] else []
      dependencies := dependencies.push <| Json.mkObj ([
        ("label", nameJson key.node),
        ("realization", compactRoleRef key),
        ("depth", Json.num visit.distance)
      ] ++ renderedFields ++ modelFields ++ viaFields)
  let metadata := Json.mkObj (nodeSummaryFields rootNode rootEntry ++ [
    ("sourceLocation", (rootEntry.map (toJson ·.sourceLocation)).getD .null),
    ("assessment", compactAssessmentJson rootRow.realizations rootRow.assessment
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
