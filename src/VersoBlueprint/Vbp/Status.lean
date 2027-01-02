/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Vbp.Common

public section

namespace VersoBlueprint.Vbp.Internal

open Lean Informal.Frontier Informal.Realizations Informal.Validation
open Informal.RealizationDisplay (Link)

def validCompletionStates : List String := ["complete", "incomplete", "unassessed", "uncaptured"]

def completionState (row : NodeRow) : String :=
  (row.completion.map (·.state)).getD "uncaptured"

def validNativeStates : List String := [
  "complete",
  "locally-complete-blocked",
  "native-actionable",
  "native-blocked",
  "prose-only",
  "uncaptured"
]

def nativeState (assessment? : Option Informal.Validation.NodeAssessment)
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

/-- Every relation is addressable independently of its display name and card: by
its typed `key`, and by the `address` cards and requirement references use. -/
def relationHeader (key : TranslationKey) (kind : String) (standing : Standing) : List (String × Json) :=
  [("key", toJson key), ("address", toJson (Informal.RealizationDisplay.linkAddress key)),
    ("kind", toJson kind), ("standing", toJson standing)]

/-- Status reports include explicit defaults. Compact frontier rows omit them. -/
def linkSummaryFields (link : Link) (omitDefaults : Bool := false) : List (String × Json) :=
  let judgments := [
    ("hasCorrespondenceContract", toJson link.hasCorrespondenceContract),
    ("coverageResult", toJson link.coverageResult), ("correspondenceResult", toJson link.correspondenceResult)]
  relationHeader link.key link.kind link.standing ++ [("name", toJson link.name)] ++
    if omitDefaults then judgments.filter (fun (_, j) => j != .null && j != .bool false) else judgments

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
      let row := Json.mkObj (("project", toJson link.key.project) :: linkSummaryFields link)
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
def compactDeclarationsJson (manifest : ManifestFile) (label : String) : Array Json := Id.run do
  let facets := manifest.findQueryableEntriesByLabel label
  let mut declarations : Array Json := #[]
  for facet in facets do
    let code := facet.codeData.getD {}
    for decl in code.externalDecls do
      declarations := declarations.push <| Json.mkObj [
        ("name", toJson decl.requestName),
        ("written", toJson decl.written),
        ("facet", toJson facet.facet),
        ("association", Json.str "external"),
        ("kind", toJson (decl.binding?.map (·.kind))),
        ("present", Json.bool decl.present),
        ("moduleName", toJson decl.provenance.moduleName?),
        ("sourcePath", optionStringJson decl.provenance.sourcePath?),
        ("range", toJson decl.range?),
        ("selectionRange", toJson decl.selectionRange?),
        ("sourceHref", optionStringJson decl.sourceHref?)
      ]
    for decl in code.literateDeclarations.declarations do
      declarations := declarations.push <| Json.mkObj [
        ("name", toJson decl.name),
        ("facet", toJson facet.facet),
        ("association", Json.str "inline")
      ]
  return declarations

/-- A node can have optional facets with open explanations even when all
its requested work is complete. Keep these fields independent of facet data. -/
def progressFields (row : NodeRow) (actionableStage? : Option String) : List (String × Json) :=
  [("captured", toJson row.assessment.isSome),
   ("completionState", Json.str (completionState row)), ("completion", toJson row.completion),
   ("nativeState", Json.str (nativeState row.assessment actionableStage?)),
   ("actionableStage", optionStringJson actionableStage?)]

/-- The CLI status fields shared by the standalone, compact, and frontier queries. -/
def assessmentFields (display : Informal.RealizationDisplay.Node) (row : NodeRow) (actionableStage? : Option String)
    (omitCompletedLinks : Bool := false) : List (String × Json) :=
  let assessment? := row.assessment
  let base := progressFields row actionableStage?
  let base := if display.proofTargets.isEmpty then base else
    base ++ [("proofTargets", toJson (display.proofTargets.map fun request =>
      Json.mkObj [("key", toJson request.ref.key), ("specifications", toJson request.specifications),
        ("status", toJson request.status)]))]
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
      ("statementStatus", Json.str statementStatus.toText),
      ("proofStatus", Json.str proofStatus.toText),
      ("proseCorrespondence", proseCorrespondenceJson display (omitCompletedLinks := omitCompletedLinks))]

def compactAssessmentJson (display : Informal.RealizationDisplay.Node) (row : NodeRow) (stage : Option String)
    (omitCompletedLinks : Bool := false) : Json :=
  Json.mkObj (assessmentFields display row stage (omitCompletedLinks := omitCompletedLinks))

def nodeCompactJson (index : ManifestIndex) (resolved : ResolvedNode) : Json := Id.run do
  let row := resolved.row
  let node := resolved.node
  let entry := resolved.entry
  let manifest := index.file
  let panels := index.panels row.label
  let labelStr := Informal.PreviewManifest.labelString row.label
  let sourceLocation := match entry with
    | some resource => toJson resource.sourceLocation
    | none => Json.null
  let sources := match entry with
    | some resource => toJson resource.sources
    | none => Json.arr #[]
  let mut usedByLabels : Array Json := #[]
  let mut seenUsedBy : NameSet := {}
  for rel in panels.usedBy do
    if !seenUsedBy.contains rel.label then
      seenUsedBy := seenUsedBy.insert rel.label
      usedByLabels := usedByLabels.push (nameJson rel.label)
  for edge in manifest.frontier.uses do
    if edge.defaultVisible && edge.authoredSelector.node == row.label && !seenUsedBy.contains edge.source.node then
      seenUsedBy := seenUsedBy.insert edge.source.node
      usedByLabels := usedByLabels.push (nameJson edge.source.node)
  return responseJson <| nodeSummaryFields index resolved ++ [
    ("sourceLocation", sourceLocation),
    ("sources", sources),
    ("statementUses", Json.arr (node.statementUses.map useRefJson)),
    ("proofUses", Json.arr (node.proofUses.map useRefJson)),
    ("usedByLabels", Json.arr usedByLabels),
    ("declarations", Json.arr (compactDeclarationsJson manifest labelStr)),
    ("asOf", Json.str (if row.assessment.isSome then "captured-build" else "uncaptured")),
    ("status", compactAssessmentJson (manifest.realizationIndex.node row.label) row
      (manifest.frontier.actionableStageMap.get? row.label))
  ]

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
        (fun row => nativeState row.assessment (stageMap.get? row.label) == "prose-only") then
    some "prose-only-target"
  else
    none

/-- Collect active source diagnostics shared by `siteCensus` and `diagnosticsJson`
so site-wide counts and rows stay structurally consistent. Includes captured
manifest nodes, site-level (`.anonymous`) diagnostics, and unattached document
diagnostics (retaining their `DocumentKey`). -/
def activeSourceDiagnostics (index : ManifestIndex) :
    Array (Option NodeRow × Option Informal.Realizations.DocumentKey × Informal.Realizations.Diagnostic) := Id.run do
  let mut rows := #[]
  for entry in index.file.frontier.sourceDiagnostics do
    if entry.node.isAnonymous then
      rows := rows.push (none, entry.document, entry.diagnostic)
    else if let some row := index.nodesByLabel[entry.node]? then
      if row.assessment.isSome then
        rows := rows.push (some row, entry.document, entry.diagnostic)
  return rows

def diagnosticsJson (index : ManifestIndex) (full : Bool := false) : Json := Id.run do
  let manifest := index.file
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
  for (row?, doc?, diag) in activeSourceDiagnostics index do
    let code := diag.code
    sourceDiagnosticCount := sourceDiagnosticCount + 1
    sourceDiagnosticsByCode := incrementCount sourceDiagnosticsByCode code
    let (labelJson, authoredLabelJson, sourceNativeStateJson, sourceLocationJson) := match row? with
      | some row =>
        (nameJson row.label, Json.str (authoredLabelOf row),
         Json.str (nativeState row.assessment (stageMap.get? row.label)),
         (index.primaryEntry? row).map (toJson ·.sourceLocation) |>.getD .null)
      | none => (.null, .null, .null, .null)
    sourceDiagnostics := sourceDiagnostics.push <| Json.mkObj [
      ("label", labelJson),
      ("authoredLabel", authoredLabelJson),
      ("sourceNativeState", sourceNativeStateJson),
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
    let targetNativeState? := (index.nodesByLabel[edge.authoredSelector.node]?).map
      (fun targetRow => nativeState targetRow.assessment (stageMap.get? targetRow.label))
    let sourceLocation := (index.primaryEntry? row).map (toJson ·.sourceLocation) |>.getD .null
    let selectionFields := if full then [("selection", toJson edge)] else []
    failedSelections := failedSelections.push <| Json.mkObj ([
      ("label", nameJson row.label),
      ("authoredLabel", Json.str (authoredLabelOf row)),
      ("sourceNativeState", Json.str (nativeState row.assessment (stageMap.get? row.label))),
      ("sourceLocation", sourceLocation),
      ("targetLabel", Json.str (Informal.PreviewManifest.labelString edge.authoredSelector.node)),
      ("targetNativeState", optionStringJson targetNativeState?),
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

end VersoBlueprint.Vbp.Internal
