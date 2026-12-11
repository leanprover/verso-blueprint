/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.Vbp.Common

namespace VersoBlueprint.Vbp.Internal

open Lean Informal.Frontier Informal.Realizations Informal.Validation

def validNodeStates : List String := [
  "complete",
  "locally-complete-blocked",
  "native-actionable",
  "native-blocked",
  "prose-only",
  "uncaptured"
]

def nodeAssessmentState (assessment? : Option Informal.Validation.NodeAssessment)
    (actionableStage? : Option String) : String :=
  match assessment? with
  | none => "uncaptured"
  | some assessment =>
      if !assessment.hasNative then
        "prose-only"
      else if assessment.isComplete then
        "complete"
      else if assessment.isLocallyComplete then
        "locally-complete-blocked"
      else if actionableStage?.isSome then
        "native-actionable"
      else
        "native-blocked"

open Informal.RealizationDisplay (Link)

private def aggregateStatus (statuses : Array Status) : String :=
  if statuses.all (· == .complete) then "complete"
  else if statuses.contains .blocked then "blocked"
  else if statuses.contains .pending then "pending"
  else "unassessed"

/-- Only semantic endpoints establish a prose-to-Lean correspondence. -/
private def isProseToLeanCorrespondence (link : Link) : Bool :=
  let endpoints := (link.source ++ link.target).filter (·.role == .semantic)
  endpoints.all (fun end_ => isProseFormat end_.key.format ||
      end_.system == some `lean) &&
    endpoints.any (isProseFormat ·.key.format) &&
    endpoints.any (fun end_ => end_.system == some `lean) &&
    (Informal.Translations.TranslationKind.ofWireName? link.kind).any
      (Informal.Translations.attestsCorrespondence · link.hasCorrespondenceContract)

/-- Summarize the captured display rows without reading the verbose assessment. -/
private def proseCorrespondenceJson (display : Informal.RealizationDisplay.Node)
    (omitCompletedLinks : Bool := false) : Json := Id.run do
  let mut proseRealizations : Array Json := #[]
  let mut otherRealizations : Array Json := #[]
  let mut proseStandings : Array Standing := #[]
  for model in display.realizations do
    if model.system == some `lean then continue
    let key := model.key
    let formats := canonical (#[key.format] ++ model.documents.map (·.format))
    let row := Json.mkObj [
      ("key", toJson key), ("origin", toJson key.origin), ("format", toJson key.format),
      ("role", toJson key.role), ("system", toJson model.system), ("formats", toJson formats),
      ("address", toJson key.address), ("project", toJson model.project), ("standing", toJson model.standing)]
    if isProseFormat key.format then
      proseStandings := proseStandings.push model.standing
      proseRealizations := proseRealizations.push row
    else otherRealizations := otherRealizations.push row
  let mut proseTranslations : Array Json := #[]
  let mut otherTranslations : Array Json := #[]
  let mut omittedCompletedTranslations : Nat := 0
  let mut omittedCompletedOtherTranslations : Nat := 0
  let mut proseTranslationStatuses : Array Status := #[]
  for link in display.links do
    let isProseCorr := isProseToLeanCorrespondence link
    if isProseCorr then
      proseTranslationStatuses := proseTranslationStatuses.push (link.correspondenceResult.getD .unassessed)
    if omitCompletedLinks && link.standing == .complete then
      if isProseCorr then
        omittedCompletedTranslations := omittedCompletedTranslations + 1
      else
        omittedCompletedOtherTranslations := omittedCompletedOtherTranslations + 1
    else
      let row := Json.mkObj [
        ("key", toJson link.key), ("name", toJson link.name), ("project", toJson link.key.project),
        ("kind", toJson link.kind), ("standing", toJson link.standing),
        ("hasCorrespondenceContract", toJson link.hasCorrespondenceContract),
        ("coverageResult", toJson link.coverageResult), ("correspondenceResult", toJson link.correspondenceResult)]
      if isProseCorr then
        proseTranslations := proseTranslations.push row
      else otherTranslations := otherTranslations.push row
  let status :=
    if display.realizations.isEmpty && display.links.isEmpty then "unknown"
    else if !proseTranslationStatuses.isEmpty then aggregateStatus proseTranslationStatuses
    else if proseStandings.isEmpty then "none"
    else (proseStandings.foldl (init := Standing.complete) fun worst standing =>
      if compare standing worst == .lt then standing else worst).wireName
  let hasVerifiedCorrespondence :=
    !proseTranslationStatuses.isEmpty && proseTranslationStatuses.all (· == .complete)
  let omittedFields :=
    if omitCompletedLinks then
      [("omittedCompletedTranslations", Json.num omittedCompletedTranslations),
       ("omittedCompletedOtherTranslations", Json.num omittedCompletedOtherTranslations)]
    else []
  return Json.mkObj ([
    ("status", toJson status), ("hasVerifiedCorrespondence", toJson hasVerifiedCorrespondence),
    ("proseRealizations", toJson proseRealizations), ("otherRealizations", toJson otherRealizations),
    ("translations", toJson proseTranslations), ("otherTranslations", toJson otherTranslations)
  ] ++ omittedFields)

/-- Compact declaration and source-locator summary omitting rendered HTML payloads. -/
private def compactDeclarationsJson (manifest : ManifestFile) (label : String) : Array Json := Id.run do
  let facets := manifest.findQueryableEntriesByLabel label
  let mut declarations : Array Json := #[]
  for facet in facets do
    let code := facet.codeData.getD {}
    for decl in code.externalDecls do
      declarations := declarations.push <| Json.mkObj [
        ("name", nameJson decl.canonical),
        ("written", nameJson decl.written),
        ("facet", toJson facet.facet),
        ("association", Json.str "external"),
        ("kind", toJson decl.kind),
        ("present", Json.bool decl.present),
        ("moduleName", optionNameJson decl.provenance.moduleName?),
        ("sourcePath", optionStringJson decl.provenance.sourcePath?),
        ("range", toJson decl.range?),
        ("selectionRange", toJson decl.selectionRange?),
        ("sourceHref", optionStringJson decl.sourceHref?)
      ]
    for decl in code.literateDeclarations.declarations do
      declarations := declarations.push <| Json.mkObj [
        ("name", nameJson decl.name),
        ("facet", toJson facet.facet),
        ("association", Json.str "inline")
      ]
  return declarations

/-- The CLI status fields shared by the standalone, compact, and frontier queries. -/
def assessmentFields (display : Informal.RealizationDisplay.Node)
    (assessment? : Option NodeAssessment) (actionableStage? : Option String)
    (omitCompletedLinks : Bool := false) : List (String × Json) :=
  let base := [("captured", toJson assessment?.isSome),
    ("state", Json.str (nodeAssessmentState assessment? actionableStage?))]
  match assessment? with
  | none => base
  | some assessment =>
    let (statementStatus, proofStatus) := Informal.Graph.statusesForAssessment assessment actionableStage?
    base ++ [
      ("standing", Json.mkObj [
        ("statement", toJson assessment.statement),
        ("implementation", toJson assessment.implementation),
        ("proof", toJson assessment.proof)]),
      ("axiomLike", toJson assessment.axiomLike),
      ("actionableStage", optionStringJson actionableStage?),
      ("statementStatus", Json.str statementStatus.toText),
      ("proofStatus", Json.str proofStatus.toText),
      ("proseCorrespondence", proseCorrespondenceJson display (omitCompletedLinks := omitCompletedLinks))]

private def compactAssessmentJson (display : Informal.RealizationDisplay.Node)
    (assessment : Option NodeAssessment) (stage : Option String)
    (omitCompletedLinks : Bool := false) : Json :=
  Json.mkObj (assessmentFields display assessment stage (omitCompletedLinks := omitCompletedLinks))

def nodeCompactJson (manifest : ManifestFile) (row : NodeRow)
    (node : NodeOccurrenceMetadata) (entry : Option Entry) : Json := Id.run do
  let labelStr := Informal.PreviewManifest.labelString row.label
  let sourceLocation := match entry with
    | some resource => toJson resource.sourceLocation
    | none => Json.null
  let sources := match entry with
    | some resource => toJson resource.sources
    | none => Json.arr #[]
  let mut usedByLabels : Array Json := #[]
  let mut seenUsedBy : NameSet := {}
  for rel in node.usedBy do
    if !seenUsedBy.contains rel.label then
      seenUsedBy := seenUsedBy.insert rel.label
      usedByLabels := usedByLabels.push (nameJson rel.label)
  for edge in manifest.frontier.uses do
    if edge.defaultVisible && edge.authoredSelector.node == row.label && !seenUsedBy.contains edge.source.node then
      seenUsedBy := seenUsedBy.insert edge.source.node
      usedByLabels := usedByLabels.push (nameJson edge.source.node)
  return responseJson <| nodeSummaryFields node entry ++ [
    ("sourceLocation", sourceLocation),
    ("sources", sources),
    ("statementUses", Json.arr (node.statementUses.map useRefJson)),
    ("proofUses", Json.arr (node.proofUses.map useRefJson)),
    ("usedByLabels", Json.arr usedByLabels),
    ("declarations", Json.arr (compactDeclarationsJson manifest labelStr)),
    ("asOf", Json.str (if row.assessment.isSome then "captured-build" else "uncaptured")),
    ("status", compactAssessmentJson row.realizations row.assessment
      (manifest.frontier.actionableStageMap.get? row.label))
  ]

private structure FrontierIndex where
  keys : Std.HashMap Name (Array RealizationKey)
  known : Std.HashSet RealizationKey
  models : Std.HashMap RealizationKey Informal.RealizationDisplay.Realization
  uses : Std.HashMap RealizationKey (Array UseEdge)
  requirements : Std.HashMap RequirementKey RequirementRow
  requirementKeys : Std.HashMap RealizationKey (Array RequirementKey)
  relationRequirements : Std.HashMap TranslationKey (Array RequirementKey)
  relations : Std.HashMap TranslationKey Link
  topology : Std.HashMap TranslationKey RelationIncidence
  incidences : Std.HashMap RealizationKey (Array TranslationKey)
  policySources : Std.HashMap RealizationKey (Array TranslationKey)
  actionsByAnchor : Std.HashMap RealizationKey (Array Action)
  actions : Std.HashSet Action
  nodesWithDiagnostics : NameSet

private def groupBy {κ α : Type} [BEq κ] [Hashable κ] (rows : Array (κ × α)) :
    Std.HashMap κ (Array α) :=
  rows.foldl (init := {}) fun out (key, value) =>
    out.alter key fun row => some ((row.getD #[]).push value)

private def FrontierIndex.build (manifest : ManifestFile) : FrontierIndex := Id.run do
  let data := manifest.frontier
  let models := manifest.nodes.flatMap (·.realizations.realizations)
  let relations := Std.HashMap.ofArray (manifest.nodes.flatMap fun row =>
    row.realizations.links.map fun link => (link.key, link))
  let topology := Std.HashMap.ofArray (data.relations.map fun row => (row.key, row))
  let relevantKeys := canonical (models.map (·.key) ++
    data.uses.flatMap (fun edge => #[edge.source] ++ edge.selectedTargets) ++
    data.requirements.filterMap (·.key.subject.realization?) ++ data.actions.flatMap (·.anchors) ++
    data.relations.flatMap (fun row => row.source ++ row.target))
  let incidences := groupBy (data.relations.flatMap fun row =>
    (row.source ++ row.target).map (·, row.key))
  return {
    keys := groupBy (relevantKeys.map fun key => (key.node, key))
    known := relevantKeys.foldl (·.insert ·) {}
    models := .ofArray (models.map fun row => (row.key, row))
    uses := groupBy (data.uses.filterMap fun edge => if edge.defaultVisible then some (edge.source, edge) else none)
    requirements := .ofArray (data.requirements.map fun row => (row.key, row))
    requirementKeys := groupBy (data.requirements.filterMap fun row =>
      row.key.subject.realization?.map (·, row.key))
    relationRequirements := groupBy (data.requirements.filterMap fun row =>
      row.key.subject.translation?.map (·, row.key))
    relations, topology
    incidences := incidences.map fun _ => canonical
    policySources := (groupBy (data.relations.flatMap fun row =>
      if row.kind == .formalization || row.kind == .informalization then
        row.source.map (·, row.key)
      else #[])).map fun _ => canonical
    actionsByAnchor := groupBy (data.actions.flatMap fun row => match row.action with
      | .finishNative _ => #[]
      | _ => row.anchors.map (·, row.action))
    actions := data.actions.foldl (fun out row => out.insert row.action) {}
    nodesWithDiagnostics := data.sourceDiagnostics.foldl (init := {}) fun out entry =>
      if entry.node.isAnonymous then out else out.insert entry.node }

private inductive Vertex where
  | realization (key : RealizationKey)
  | requirement (key : RequirementKey)
  deriving Inhabited, BEq, Hashable, ToJson

private def Vertex.realization? : Vertex → Option RealizationKey
  | .realization key => some key
  | .requirement key => key.subject.realization?

private structure PathStep where
  source : Vertex
  target : Vertex
  edgePurpose : Name
  deriving Inhabited, ToJson

private def useNeighbors (edge : UseEdge) : Array (Vertex × Name) :=
  let targets := edge.resolutionOutcome.requirements
  let purpose := if edge.edgePurpose == .citation then `citation else `validation
  let realizations (keys : Array RealizationKey) := keys.map (Vertex.realization ·, purpose)
  if edge.edgePurpose == .validation && !targets.isEmpty then
    let covered := targets.foldl (init := ({} : Std.HashSet RealizationKey)) fun out key =>
      if let some target := key.subject.realization? then out.insert target else out
    targets.map (Vertex.requirement ·, purpose) ++ realizations (edge.selectedTargets.filter (!covered.contains ·))
  else
    realizations edge.selectedTargets

private def FrontierIndex.neighbors (index : FrontierIndex) (vertex : Vertex) : Array (Vertex × Name) :=
  match vertex with
  | .realization key =>
    let edges := index.uses[key]?.getD #[]
    let uses := edges.flatMap useNeighbors
    let outstanding := edges.flatMap fun edge =>
      if edge.edgePurpose == .citation then
        (canonical (edge.citationChecks.flatMap (·.outstanding))).filterMap fun target =>
          if index.known.contains target then some (Vertex.realization target, `policy) else none
      else #[]
    let validations := (index.requirementKeys[key]?.getD #[]).map (Vertex.requirement ·, `validation)
    -- Visit the authored destinations first so a directly selected role keeps its citation step.
    uses ++ outstanding ++ validations
  | .requirement key =>
    let prerequisites := (index.requirements[key]?.map (·.prerequisites)).getD #[]
    prerequisites.map (Vertex.requirement ·, `validation)

private structure Visit where
  distance : Nat := 0
  predecessor : Option (Vertex × Name) := none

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
  while head < vertices.size do
    let current := vertices[head]!
    head := head + 1
    let mut neighbors := index.neighbors current
    if let some key := current.realization? then
      for relation in index.incidences[key]?.getD #[] do
        if traversedRelationRequirements.contains relation then continue
        traversedRelationRequirements := traversedRelationRequirements.insert relation
        neighbors := neighbors ++ (index.relationRequirements[relation]?.getD #[]).map
          (Vertex.requirement ·, `relation)
      for relation in index.policySources[key]?.getD #[] do
        if traversedPolicies.contains relation then continue
        traversedPolicies := traversedPolicies.insert relation
        let some row := index.topology[relation]? | continue
        neighbors := neighbors ++ row.target.map (Vertex.realization ·, `policy)
    let distance := (visits[current]?.map (·.distance)).getD 0 + 1
    for (next, purpose) in neighbors do
      unless visits.contains next do
        visits := visits.insert next { distance, predecessor := some (current, purpose) }
        vertices := vertices.push next
  return { vertices, visits }

private def Walk.path (walk : Walk) (vertex : Vertex) : Array PathStep := Id.run do
  let mut cursor := vertex
  let mut steps := #[]
  for _ in [:walk.vertices.size] do
    let some (previous, edgePurpose) := walk.visits[cursor]?.bind (·.predecessor) | break
    steps := steps.push { source := previous, target := cursor, edgePurpose }
    cursor := previous
  return steps.reverse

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

private def actionJson (action : Action) (path : Array PathStep)
    (owner : Option Name := none) (full : Bool := false)
    (isSettled : Vertex → Bool := fun _ => false) : Json :=
  let (kind, label) := match action with
    | .createTarget target => ("create-target", some target.node)
    | .finishNative req => ("finish-native", req.subject.realization?.map RealizationKey.node)
    | .reviewCorrespondence .. => ("review-correspondence", owner)
  Json.mkObj [("kind", toJson kind), ("label", label.map nameJson |>.getD .null),
    ("action", toJson action), ("path", pathJson path full isSettled)]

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

private def useJson (index : FrontierIndex) (edge : UseEdge)
    (path : Array PathStep := #[]) (full : Bool := false) : Json :=
  let reason :=
    if edge.resolutionOutcome.diagnostic.isSome then useReason index edge
    else if edge.citationChecks.any (·.status == .unassessed) then "policy-citation-unassessed"
    else if edge.citationChecks.any (·.status == .pending) then "policy-citation-pending"
    else useReason index edge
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

private structure FormalizationWork where
  targets : Std.HashMap Name (Array RealizationKey)
  citations : Std.HashMap RealizationKey (Array CitationCheck)
  ready : Std.HashSet Name

private def formalizationWork (data : Snapshot) (site : ManifestIndex) : FormalizationWork :=
  -- Policy validation fixes the target format to Lean for formalization and
  -- Verso for informalization. Creation actions and citation checks are policy-owned.
  let included (target : RealizationKey) :=
    target.format == `lean && (site.nodesByLabel[target.node]?).any (fun row => (site.nodeMetadata? row).isSome)
  let readyTargets := data.actions.filterMap fun row => do
    let .createTarget target := row.action | none
    guard (included target)
    return target
  let citations := groupBy (data.uses.flatMap fun edge =>
    edge.citationChecks.filterMap fun check =>
      if included check.target then some (check.target, check) else none)
  let targets := canonical (readyTargets ++ citations.toArray.map Prod.fst)
  { targets := groupBy (targets.map fun target => (target.node, target)), citations
    ready := readyTargets.foldl (fun out target => out.insert target.node) {} }

private def failedSelectionExplanation? (index : ManifestIndex) (stageMap : NameMap String) (edge : UseEdge)
    (issue : Diagnostic) : Option String :=
  if !edge.defaultVisible then
    none
  else if !index.nodesByLabel.contains edge.authoredSelector.node &&
      issue.code == DiagnosticCode.missingNode then
    some "off-site-missing-target"
  else if edge.ordinaryNative &&
      (issue.code == DiagnosticCode.missingRealization ||
        issue.code == DiagnosticCode.plannedRealization) &&
      (index.nodesByLabel[edge.authoredSelector.node]?).any
        (fun row => nodeAssessmentState row.assessment (stageMap.get? row.label) == "prose-only") then
    some "prose-only-target"
  else
    none

/-- Collect active source diagnostics shared by `siteCensus` and `diagnosticsJson`
so site-wide counts and rows stay structurally consistent. Includes captured
manifest nodes, site-level (`.anonymous`) diagnostics, and unattached document
diagnostics (retaining their `DocumentKey`). -/
private def activeSourceDiagnostics (manifest : ManifestFile) (index : ManifestIndex) :
    Array (Option NodeRow × Option Informal.Realizations.DocumentKey × Informal.Realizations.Diagnostic) := Id.run do
  let mut rows := #[]
  for entry in manifest.frontier.sourceDiagnostics do
    if entry.node.isAnonymous then
      rows := rows.push (none, entry.document, entry.diagnostic)
    else if let some row := index.nodesByLabel[entry.node]? then
      if row.assessment.isSome then
        rows := rows.push (some row, entry.document, entry.diagnostic)
  return rows

def siteCensus (manifest : ManifestFile) (index : ManifestIndex := manifest.index) : SiteCensus := Id.run do
  let frontier := FrontierIndex.build manifest
  let work := formalizationWork manifest.frontier index
  let stageMap := manifest.frontier.actionableStageMap
  let mut byState := {}
  let mut capturedNodeCount := 0
  let mut failedSelectionsByCode := {}
  let mut failedSelectionCount := 0
  let mut failedNativeSelectionCount := 0
  let mut unresolvedReferenceCount := 0
  for row in manifest.nodes do
    byState := incrementCount byState (nodeAssessmentState row.assessment (stageMap.get? row.label))
    if row.assessment.isSome then
      capturedNodeCount := capturedNodeCount + 1
  let sourceDiagnosticCount := (activeSourceDiagnostics manifest index).size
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
    capturedNodeCount, uncapturedNodeCount := manifest.nodes.size - capturedNodeCount, byState
    actionableCount := manifest.nodes.countP (fun row => (workQueueAssessment? stageMap row).isSome)
    proseOnlyCount := (manifest.nodes.filter fun row =>
      row.realizations.realizations.any (fun model => !model.planned && isProseFormat model.key.format) &&
      !(row.assessment.any (·.hasNative))).size
    readyProseCount := work.ready.size
    unresolvedReferenceCount, failedSelectionCount, failedNativeSelectionCount, failedSelectionsByCode
    sourceDiagnosticCount }

def diagnosticsJson (manifest : ManifestFile) (full : Bool := false) : Json := Id.run do
  let index := manifest.index
  let stageMap := manifest.frontier.actionableStageMap
  let mut capturedNodeCount : Nat := 0
  let mut failedSelectionCount : Nat := 0
  let mut failedNativeSelectionCount : Nat := 0
  let mut unexplainedFailedSelectionCount : Nat := 0
  let mut failedSelectionsByCode : Std.HashMap String Nat := {}
  let mut failedSelections : Array Json := #[]
  let mut sourceDiagnosticCount : Nat := 0
  let mut sourceDiagnosticsByCode : Std.HashMap String Nat := {}
  let mut sourceDiagnostics : Array Json := #[]
  let authoredLabelOf (row : NodeRow) : String :=
    (index.nodeMetadata? row).map (·.authoredLabel) |>.getD (Informal.PreviewManifest.labelString row.label)
  for row in manifest.nodes do
    if row.assessment.isSome then
      capturedNodeCount := capturedNodeCount + 1
  for (row?, doc?, diag) in activeSourceDiagnostics manifest index do
    let code := diag.code
    sourceDiagnosticCount := sourceDiagnosticCount + 1
    sourceDiagnosticsByCode := incrementCount sourceDiagnosticsByCode code
    let (labelJson, authoredLabelJson, sourceStateJson, sourceLocationJson) := match row? with
      | some row =>
        (nameJson row.label, Json.str (authoredLabelOf row),
         Json.str (nodeAssessmentState row.assessment (stageMap.get? row.label)),
         (index.primaryEntry? row).map (toJson ·.sourceLocation) |>.getD .null)
      | none => (.null, .null, .null, .null)
    sourceDiagnostics := sourceDiagnostics.push <| Json.mkObj [
      ("label", labelJson),
      ("authoredLabel", authoredLabelJson),
      ("sourceState", sourceStateJson),
      ("sourceLocation", sourceLocationJson),
      ("document", toJson doc?),
      ("code", Json.str code),
      ("subject", Json.str diag.subject),
      ("message", Json.str diag.message)
    ]
  for edge in manifest.frontier.uses do
    let some issue := edge.resolutionOutcome.diagnostic | continue
    let some row := index.nodesByLabel[edge.source.node]? | continue
    failedSelectionCount := failedSelectionCount + 1
    failedSelectionsByCode := incrementCount failedSelectionsByCode issue.code
    if edge.ordinaryNative then
      failedNativeSelectionCount := failedNativeSelectionCount + 1
    let explainedBy? := failedSelectionExplanation? index stageMap edge issue
    if explainedBy?.isNone then
      unexplainedFailedSelectionCount := unexplainedFailedSelectionCount + 1
    let targetState? := (index.nodesByLabel[edge.authoredSelector.node]?).map
      (fun targetRow => nodeAssessmentState targetRow.assessment (stageMap.get? targetRow.label))
    let sourceLocation := (index.primaryEntry? row).map (toJson ·.sourceLocation) |>.getD .null
    let selectionFields := if full then [("selection", toJson edge)] else []
    failedSelections := failedSelections.push <| Json.mkObj ([
      ("label", nameJson row.label),
      ("authoredLabel", Json.str (authoredLabelOf row)),
      ("sourceState", Json.str (nodeAssessmentState row.assessment (stageMap.get? row.label))),
      ("sourceLocation", sourceLocation),
      ("targetLabel", Json.str (Informal.PreviewManifest.labelString edge.authoredSelector.node)),
      ("targetState", optionStringJson targetState?),
      ("source", toJson edge.source)
    ] ++ selectionFields ++ [
      ("selectedByOrdinaryNative", Json.bool edge.ordinaryNative),
      ("explainedBy", optionStringJson explainedBy?),
      ("code", Json.str issue.code),
      ("subject", Json.str issue.subject),
      ("message", Json.str issue.message)
    ])
  return responseJson [
    ("asOf", Json.str (if capturedNodeCount == 0 then "uncaptured" else "captured-build")),
    ("capturedNodeCount", Json.num capturedNodeCount),
    ("uncapturedNodeCount", Json.num (manifest.nodes.size - capturedNodeCount)),
    ("failedSelectionCount", Json.num failedSelectionCount),
    ("failedNativeSelectionCount", Json.num failedNativeSelectionCount),
    ("unexplainedFailedSelectionCount", Json.num unexplainedFailedSelectionCount),
    ("failedSelectionsByCode", countsJson failedSelectionsByCode),
    ("sourceDiagnosticCount", Json.num sourceDiagnosticCount),
    ("sourceDiagnosticsByCode", countsJson sourceDiagnosticsByCode),
    ("failedSelections", Json.arr failedSelections),
    ("sourceDiagnostics", Json.arr sourceDiagnostics)
  ]

def proseBacklogJson (manifest : ManifestFile) (full : Bool := false) : Json := Id.run do
  let site := manifest.index
  let index := FrontierIndex.build manifest
  let capturedCount := (manifest.nodes.filter (·.assessment.isSome)).size
  let work := formalizationWork manifest.frontier site
  let mut entries := #[]
  for row in manifest.nodes do
    let targets := work.targets[row.label]?.getD #[]
    unless !targets.isEmpty do continue
    let some node := site.nodeMetadata? row | continue
    let candidates := targets.map fun target =>
      let checks := canonical (work.citations[target]?.getD #[])
      if full then
        Json.mkObj [("target", toJson target), ("citations", toJson checks)]
      else
        let pendingCount := checks.countP (·.status == .pending)
        let unassessedCount := checks.countP (·.status == .unassessed)
        let outstanding := canonical (checks.flatMap (·.outstanding))
        Json.mkObj ([
          ("target", toJson target),
          ("pendingCount", Json.num pendingCount),
          ("unassessedCount", Json.num unassessedCount)
        ] ++ if outstanding.isEmpty then [] else
          [("outstanding", Json.arr (outstanding.map compactRealizationRef))])
    entries := entries.push <| Json.mkObj (nodeSummaryFields node (site.primaryEntry? row) ++
      [("readyForFormalization", toJson (work.ready.contains row.label)), ("targetCandidates", toJson candidates)])
  let references := manifest.frontier.uses.filterMap fun edge =>
    if edge.defaultVisible && site.nodesByLabel.contains edge.source.node && unresolved index site edge then
      some (useJson index edge (full := full)) else none
  return responseJson [
    ("asOf", Json.str (if capturedCount == 0 then "uncaptured" else "captured-build")),
    ("capturedNodeCount", toJson capturedCount),
    ("uncapturedNodeCount", toJson (manifest.nodes.size - capturedCount)),
    ("totalCount", toJson entries.size),
    ("readyCount", toJson work.ready.size),
    ("unresolvedReferenceCount", toJson references.size),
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
      if !row.reasons.isEmpty || !row.requirements.all (·.status == .complete) then
        false
      else if row.standing == .complete then
        true
      else if (row.standing == .unassessed || row.standing == .linked) && isProseFormat key.format && !row.planned then
        let policyRels := index.policySources[key]?.getD #[]
        if !policyRels.isEmpty then
          policyRels.all fun relKey =>
            match index.relations[relKey]? with
            | some relRow => relRow.standing == .complete
            | none => (index.topology[relKey]?).any (·.standing == .complete)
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
  let index := FrontierIndex.build manifest
  let walk := index.walk (index.keys[rootRow.label]?.getD #[])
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
            if let some topo := index.topology[tr]? then
              for ep in topo.source ++ topo.target do
                openModels := openModels.insert ep
        let distance (key : RequirementKey) :=
          (walk.visits[Vertex.requirement key]?.map (·.distance)).getD walk.vertices.size
        let entry := rest.foldl (fun best next =>
          if (compare (distance next) (distance best)).then (compare next best) == .lt then next else best) key
        rawCycles := rawCycles.push (canonical component.toArray, entry)
  let mut seenModels : Std.HashSet RealizationKey := {}
  let mut seenRelations : Std.HashSet TranslationKey := {}
  let mut seenActions : Std.HashSet Action := {}
  let mut rawActions : Array (Action × Vertex × Option Name) := #[]
  let mut relations : Array Json := #[]
  let mut omittedCompletedRelations : Nat := 0
  let mut unresolvedUses := #[]
  let mut candidateDeps : Array (RealizationKey × Vertex) := #[]
  let recordRelation (relation : TranslationKey)
      (seenRelations : Std.HashSet TranslationKey) (relations : Array Json)
      (omittedCompletedRelations : Nat) (openModels : Std.HashSet RealizationKey) :=
    if seenRelations.contains relation then
      (seenRelations, relations, omittedCompletedRelations, openModels)
    else
      let seenRelations := seenRelations.insert relation
      match index.relations[relation]? with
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
        match index.topology[relation]? with
        | none => (seenRelations, relations, omittedCompletedRelations, openModels)
        | some topo =>
          let relReqs := index.relationRequirements[relation]?.getD #[]
          let isComplete :=
            topo.standing == .complete &&
              relReqs.all (fun reqKey => (index.requirements[reqKey]?).any (·.status == .complete))
          if full then
            (seenRelations, relations.push (offSiteRelationJson topo true), omittedCompletedRelations, openModels)
          else if isComplete then
            (seenRelations, relations, omittedCompletedRelations + 1, openModels)
          else
            let openModels := (topo.source ++ topo.target).foldl (·.insert ·) openModels
            (seenRelations, relations.push (offSiteRelationJson topo false), omittedCompletedRelations, openModels)
  for vertex in walk.vertices do
    if let .requirement req := vertex then
      let action := Action.finishNative req
      if index.actions.contains action && !seenActions.contains action then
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
        if index.actions.contains reviewAction && !seenActions.contains reviewAction then
          seenActions := seenActions.insert reviewAction
          let owner? := (index.topology[tr]?).bind (·.source[0]?.map (·.node))
          rawActions := rawActions.push (reviewAction, vertex, owner?)
          if let some topo := index.topology[tr]? then
            for ep in topo.source ++ topo.target do
              openModels := openModels.insert ep
    let some key := vertex.realization? | continue
    if seenModels.contains key then continue
    seenModels := seenModels.insert key
    if key.node != rootRow.label then
      candidateDeps := candidateDeps.push (key, vertex)
    for edge in index.uses[key]?.getD #[] do
      if unresolved index site edge || edge.citationChecks.any (·.status != .complete) then
        unresolvedUses := unresolvedUses.push (useJson index edge (if full then walk.path vertex else #[]) (full := full))
        openModels := openModels.insert edge.source
        for check in edge.citationChecks do
          for outKey in check.outstanding do
            openModels := openModels.insert outKey
    for relation in index.incidences[key]?.getD #[] do
      let (sr, rels, om, omModels) := recordRelation relation seenRelations relations omittedCompletedRelations openModels
      seenRelations := sr
      relations := rels
      omittedCompletedRelations := om
      openModels := omModels
    for action in index.actionsByAnchor[key]?.getD #[] do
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
          if let some topo := index.topology[tr]? then
            for ep in topo.source ++ topo.target do
              openModels := openModels.insert ep
  let isSettledVertex : Vertex → Bool
    | .realization r =>
      r.node != rootRow.label && !openModels.contains r && isSettledAncestor index site r
    | .requirement req =>
      (index.requirements[req]?.any (·.status == .complete)) &&
        match req.subject.realization? with
        | some r => r.node != rootRow.label && !openModels.contains r && isSettledAncestor index site r
        | none => true
  let cycles := rawCycles.map fun (reqs, entry) =>
    Json.mkObj [("requirements", toJson reqs),
      ("path", pathJson (walk.path (.requirement entry)) full isSettledVertex)]
  let nextActions := rawActions.map fun (action, vertex, owner?) =>
    actionJson action (walk.path vertex) owner? (full := full) (isSettled := isSettledVertex)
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
