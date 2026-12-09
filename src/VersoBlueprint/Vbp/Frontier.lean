/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.Vbp.Common

namespace VersoBlueprint.Vbp.Internal

open Lean

def validNodeStates : List String := [
  "complete",
  "locally-complete-blocked",
  "native-actionable",
  "native-blocked",
  "prose-only",
  "uncaptured"
]

def nodeAssessmentState (assessment? : Option Informal.Realizations.NodeAssessment) : String :=
  match assessment? with
  | none => "uncaptured"
  | some assessment =>
      if !assessment.hasNativeDeclarations then
        "prose-only"
      else if assessment.requiredComplete then
        "complete"
      else if assessment.nativeLocallyComplete then
        "locally-complete-blocked"
      else if (Informal.Graph.actionableStageForAssessment? assessment).isSome then
        "native-actionable"
      else
        "native-blocked"

private def aggregateStatusStrings (statuses : Array String) : String :=
  if statuses.isEmpty then
    "none"
  else if statuses.all (· == "complete") then
    "complete"
  else if statuses.any (· == "blocked") then
    "blocked"
  else if statuses.any (· == "pending") then
    "pending"
  else
    "unassessed"

private def realizationKeyId? (keyJson : Json) : Option Informal.Realizations.RealizationKey := do
  let key ← (fromJson? (α := Informal.Realizations.RealizationKey) keyJson).toOption
  guard (key.hasLosslessPublicWire && toJson key == keyJson)
  return key

private structure RealizationClassification where
  system : Option String
  isProse : Bool
  formats : Array String

private abbrev RealizationClassifications :=
  Std.HashMap Informal.Realizations.RealizationKey RealizationClassification

private def realizationClassification? (item : Json) : Option RealizationClassification := do
  let value ← jsonField? item "value"
  let systemJson ← jsonField? value "context" >>= (jsonField? · "system")
  let system ← match systemJson with
    | .null => some none
    | .str value => some (some value)
    | _ => none
  let key ← jsonField? value "key" >>= realizationKeyId?
  let documents := (jsonArrayField? item "documents").getD #[]
  let formats := Informal.Realizations.canonical (#[key.format.toString] ++
    documents.filterMap (jsonStringField? · "format"))
  let isProse := system.isNone && (key.format == `verso || key.format == `markdown ||
    Informal.Realizations.isDocstringFormat key.format)
  return { system, isProse, formats }

/-- Index rendered realizations so cross-node translations use the same classification. -/
private def manifestRealizationClassifications (manifest : ManifestFile) : RealizationClassifications := Id.run do
  let mut classifications : RealizationClassifications := {}
  for row in manifest.nodes do
    let some assessment := row.assessment | continue
    let some report := jsonField? assessment.details "assessment" | continue
    for item in (jsonArrayField? report "realizations").getD #[] do
      let some key := jsonField? item "value" >>= (jsonField? · "key") >>= realizationKeyId? | continue
      let some classification := realizationClassification? item | continue
      classifications := classifications.insert key classification
  return classifications

/-- Only semantic endpoints establish a prose-to-Lean correspondence. -/
private def isProseToLeanCorrespondence (classifications : RealizationClassifications)
    (hasCorrespondenceContract : Bool) (translationValue : Json) : Bool := Id.run do
  let some kind := jsonStringField? translationValue "kind" >>= Informal.Translations.TranslationKind.ofWireName?
    | return false
  unless Informal.Translations.attestsCorrespondence kind hasCorrespondenceContract do
    return false
  let endpoints := (jsonArrayField? translationValue "source").getD #[] ++
    (jsonArrayField? translationValue "target").getD #[]
  let mut hasProse := false
  let mut hasLean := false
  for endpoint in endpoints do
    if jsonStringField? endpoint "role" == some "context" then continue
    let some keyId := jsonField? endpoint "realization" >>= realizationKeyId? | return false
    let some classification := classifications[keyId]? | return false
    if classification.isProse then
      hasProse := true
    else if classification.system == some "lean" then
      hasLean := true
    else
      return false
  return hasProse && hasLean

/-- Summarize prose realizations (`verso`/`markdown`) and prose-to-Lean
correspondence translations independently of native Lean completion and
unrelated relations (such as Lean-to-Lean `proves` or foreign-language relations
like Verso-to-Rocq). -/
private def proseCorrespondenceJson (manifestClassifications : RealizationClassifications)
    (assessment : Informal.Realizations.NodeAssessment) : Json := Id.run do
  let some report := jsonField? assessment.details "assessment"
    | return Json.mkObj [
        ("status", Json.str "unknown"),
        ("hasVerifiedCorrespondence", Json.bool false),
        ("proseRealizations", Json.arr #[]),
        ("otherRealizations", Json.arr #[]),
        ("translations", Json.arr #[]),
        ("otherTranslations", Json.arr #[])
      ]
  let realizations? := jsonArrayField? report "realizations"
  let translations? := jsonArrayField? report "translations"
  if realizations?.isNone && translations?.isNone then
    return Json.mkObj [
      ("status", Json.str "unknown"),
      ("hasVerifiedCorrespondence", Json.bool false),
      ("proseRealizations", Json.arr #[]),
      ("otherRealizations", Json.arr #[]),
      ("translations", Json.arr #[]),
      ("otherTranslations", Json.arr #[])
    ]
  let mut classifications := manifestClassifications
  let mut proseRealizations : Array Json := #[]
  let mut otherRealizations : Array Json := #[]
  let mut proseStatuses : Array String := #[]
  for item in realizations?.getD #[] do
    let value? := jsonField? item "value"
    let context? := value?.bind (jsonField? · "context")
    let keyJson? := value?.bind (jsonField? · "key")
    let some key := keyJson?.bind realizationKeyId? | continue
    let some classification := realizationClassification? item | continue
    classifications := classifications.insert key classification
    if classification.system == some "lean" then
      continue
    let result? := jsonField? item "result"
    let status := (result?.bind (jsonStringField? · "status")).getD "unassessed"
    let row := Json.mkObj [
      ("key", toJson key),
      ("origin", toJson key.origin),
      ("format", toJson key.format),
      ("role", toJson key.role),
      ("system", toJson classification.system),
      ("formats", toJson classification.formats),
      ("address", toJson key.address),
      ("project", optionStringJson (context?.bind (jsonStringField? · "project"))),
      ("status", Json.str status),
      ("localComplete", Json.bool ((result?.bind (jsonBoolField? · "localComplete")).getD false))
    ]
    if classification.isProse then
      proseStatuses := proseStatuses.push status
      proseRealizations := proseRealizations.push row
    else
      otherRealizations := otherRealizations.push row
  let mut proseTranslations : Array Json := #[]
  let mut otherTranslations : Array Json := #[]
  let mut proseTranslationStatuses : Array String := #[]
  for item in translations?.getD #[] do
    let value? := jsonField? item "value"
    let key? := value?.bind (jsonField? · "key")
    let kind := (value?.bind (jsonStringField? · "kind")).getD ""
    let result? := jsonField? item "result"
    let status := (result?.bind (jsonStringField? · "status")).getD "unassessed"
    let blockedByCount := ((result?.bind (jsonArrayField? · "blockedBy")).map (·.size)).getD 0
    let row := Json.mkObj [
      ("name", optionStringJson (key?.bind (jsonStringField? · "name"))),
      ("project", optionStringJson (key?.bind (jsonStringField? · "project"))),
      ("kind", Json.str kind),
      ("status", Json.str status),
      ("localComplete", Json.bool ((result?.bind (jsonBoolField? · "localComplete")).getD false)),
      ("blockedByCount", Json.num blockedByCount)
    ]
    let hasCorrespondenceContract := (jsonBoolField? item "hasCorrespondenceContract").getD false
    let isProseCorrespondence :=
      value?.any (isProseToLeanCorrespondence classifications hasCorrespondenceContract)
    if isProseCorrespondence then
      proseTranslationStatuses := proseTranslationStatuses.push status
      proseTranslations := proseTranslations.push row
    else
      otherTranslations := otherTranslations.push row
  let status :=
    if !proseTranslationStatuses.isEmpty then
      aggregateStatusStrings proseTranslationStatuses
    else
      aggregateStatusStrings proseStatuses
  let hasVerifiedCorrespondence :=
    !proseTranslationStatuses.isEmpty && proseTranslationStatuses.all (· == "complete")
  return Json.mkObj [
    ("status", Json.str status),
    ("hasVerifiedCorrespondence", Json.bool hasVerifiedCorrespondence),
    ("proseRealizations", Json.arr proseRealizations),
    ("otherRealizations", Json.arr otherRealizations),
    ("translations", Json.arr proseTranslations),
    ("otherTranslations", Json.arr otherTranslations)
  ]

private def compactProseCorrespondenceJson (manifestClassifications : RealizationClassifications)
    (assessment : Informal.Realizations.NodeAssessment) : Json :=
  let full := proseCorrespondenceJson manifestClassifications assessment
  Json.mkObj [
    ("status", (jsonField? full "status").getD (Json.str "unknown")),
    ("hasVerifiedCorrespondence", (jsonField? full "hasVerifiedCorrespondence").getD (Json.bool false))
  ]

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

private def compactAssessmentJson (manifestClassifications : RealizationClassifications)
    (assessment? : Option Informal.Realizations.NodeAssessment) : Json :=
  match assessment? with
  | none =>
      Json.mkObj [
        ("captured", Json.bool false),
        ("state", Json.str "uncaptured")
      ]
  | some assessment =>
      let (statementStatus, proofStatus) := Informal.Graph.statusesForAssessment assessment
      let actionableStage := Informal.Graph.actionableStageForAssessment? assessment
      Json.mkObj [
        ("captured", Json.bool true),
        ("state", Json.str (nodeAssessmentState (some assessment))),
        ("hasNativeDeclarations", Json.bool assessment.hasNativeDeclarations),
        ("hasAxiomLike", Json.bool assessment.hasAxiomLike),
        ("nativeStatementComplete", Json.bool assessment.nativeStatementComplete),
        ("hasNativeBodyRequirement", Json.bool assessment.hasNativeBodyRequirement),
        ("nativeBodyComplete", Json.bool assessment.nativeBodyComplete),
        ("proofRoleComplete", toJson assessment.proofRoleComplete),
        ("nativeLocallyComplete", Json.bool assessment.nativeLocallyComplete),
        ("requiredComplete", Json.bool assessment.requiredComplete),
        ("selectedLeanUseCount", Json.num assessment.selectedLeanUseCount),
        ("statementDependenciesComplete", Json.bool assessment.statementDependenciesComplete),
        ("proofDependenciesComplete", Json.bool assessment.proofDependenciesComplete),
        ("actionableStage", optionStringJson actionableStage),
        ("statementStatus", Json.str statementStatus.toText),
        ("proofStatus", Json.str proofStatus.toText),
        ("proseCorrespondence", proseCorrespondenceJson manifestClassifications assessment)
      ]

private def resolveSerializedLabel (index : ManifestIndex) (rawLabel? : Option Json) :
    String × Option NodeRow :=
  match rawLabel? with
  | none => ("", none)
  | some raw =>
      match fromJson? (α := Name) raw with
      | .ok name =>
          let labelStr := Informal.PreviewManifest.labelString name
          let row? := index.nodesByLabel.get? name <|> index.findNodeRow? labelStr
          (labelStr, row?)
      | .error _ =>
          let rawStr := raw.getStr?.toOption.getD ""
          (rawStr, index.findNodeRow? rawStr)

private structure ParsedUseEdge where
  targetLabel : String
  targetRow? : Option NodeRow
  axis : String
  origin : String
  intent : String
  defaultVisible : Bool
  sourceContext : Json
  sourceOrigin : Json
  effectiveTargetOrigin : Json

private def parseUseEdge (index : ManifestIndex) (use : Json) : ParsedUseEdge :=
  let ref? := jsonField? use "reference"
  let (targetLabel, targetRow?) := resolveSerializedLabel index (ref?.bind (jsonField? · "label"))
  {
    targetLabel
    targetRow?
    axis := (jsonStringField? use "axis").getD ""
    origin := (ref?.bind (jsonStringField? · "origin")).getD ""
    intent := (ref?.bind (jsonStringField? · "intent")).getD ""
    defaultVisible := jsonBoolField? use "defaultVisible" == some true
    sourceContext := (jsonField? use "sourceContext").getD .null
    sourceOrigin := (jsonField? use "sourceOrigin").getD .null
    effectiveTargetOrigin := (jsonField? use "effectiveTargetOrigin").getD .null
  }

private def ParsedUseEdge.toJsonFields (edge : ParsedUseEdge) : List (String × Json) := [
  ("targetLabel", Json.str edge.targetLabel),
  ("axis", Json.str edge.axis),
  ("origin", Json.str edge.origin),
  ("intent", Json.str edge.intent),
  ("sourceContext", edge.sourceContext),
  ("sourceOrigin", edge.sourceOrigin),
  ("effectiveTargetOrigin", edge.effectiveTargetOrigin)
]

private structure ParsedFailedUse where
  edge : ParsedUseEdge
  code? : Option String
  subject? : Option String
  message? : Option String

private def ParsedFailedUse.code (item : ParsedFailedUse) : String :=
  item.code?.getD "unknown"

private def parseFailedUseFromError (index : ManifestIndex) (use err : Json) : ParsedFailedUse := {
  edge := parseUseEdge index use
  code? := jsonStringField? err "code"
  subject? := jsonStringField? err "subject"
  message? := jsonStringField? err "message"
}

private def parseFailedUse? (index : ManifestIndex) (use : Json) : Option ParsedFailedUse := do
  let err ← jsonField? use "selection" >>= (jsonField? · "error")
  return parseFailedUseFromError index use err

private def ParsedFailedUse.toBlockerJson (item : ParsedFailedUse) : Json :=
  Json.mkObj (item.edge.toJsonFields ++ [
    ("code", optionStringJson item.code?),
    ("subject", optionStringJson item.subject?),
    ("message", optionStringJson item.message?)
  ])

private def ParsedFailedUse.hasVisibleAuthoredEdge (item : ParsedFailedUse)
    (node : NodeOccurrenceMetadata) : Bool :=
  if !item.edge.defaultVisible then
    false
  else
    let refs :=
      if item.edge.axis == "statement" then node.statementUses
      else if item.edge.axis == "proof" then node.proofUses
      else #[]
    refs.any fun ref => Informal.PreviewManifest.labelString ref.label == item.edge.targetLabel

private def ParsedFailedUse.explanation? (item : ParsedFailedUse)
    (node : NodeOccurrenceMetadata) (selectedByOrdinaryNative : Bool) : Option String :=
  if !item.hasVisibleAuthoredEdge node then
    none
  else if item.edge.targetRow?.isNone && item.code == "missing-target" then
    some "off-site-missing-target"
  else if selectedByOrdinaryNative && item.code == "missing-native-contract" &&
      item.edge.targetRow?.any (fun tr => nodeAssessmentState tr.assessment == "prose-only") then
    some "prose-only-target"
  else
    none

private structure NativeRealizationInfo where
  key : Informal.Realizations.RealizationKey
  context : Json

private def ordinaryNativeRealizationsFromReport (report : Json) : Array NativeRealizationInfo := Id.run do
  let mut models : Array NativeRealizationInfo := #[]
  for item in (jsonArrayField? report "realizations").getD #[] do
    let some value := jsonField? item "value" | continue
    let some context := jsonField? value "context" | continue
    if jsonStringField? context "system" != some "lean" then continue
    let some key := jsonField? value "key" >>= realizationKeyId? | continue
    unless (Informal.Validation.NativeLean.NativeRole.ofName? key.role).isSome do continue
    if key.format != `lean || jsonBoolField? item "ordinaryNative" != some true then continue
    models := models.push { key, context }
  return models

private def useSelectsNativeRealization (use : Json) (models : Array NativeRealizationInfo) : Bool := Id.run do
  unless jsonBoolField? use "selectedByOrdinaryNative" == some true do return false
  let .ok axis := use.getObjValAs? Name "axis" | return false
  let .ok owner := use.getObjValAs? Informal.Realizations.UseOwner "owner" | return false
  let some context := jsonField? use "sourceContext" | return false
  let .ok sourceOrigin := use.getObjValAs? Name "sourceOrigin" | return false
  return jsonStringField? context "system" == some "lean" &&
    models.any fun model =>
      context == model.context && sourceOrigin == model.key.origin &&
      Informal.Validation.NativeLean.roleOwnsAxis model.key.role axis && owner.selects model.key

private structure OffSiteUseInfo where
  priority : Nat
  reason : String
  capturedSelection : String
  diagnosticCode? : Option String := none
  selectedRequirementCount : Nat := 0
  unfinishedRequirementKeys : Array Json := #[]

private def serializedLabelMatches (rawLabel? : Option Json) (target : Name) : Bool :=
  match rawLabel? with
  | none => false
  | some raw =>
      match fromJson? (α := Name) raw with
      | .ok name =>
          name == target ||
            Informal.PreviewManifest.labelString name == Informal.PreviewManifest.labelString target
      | .error _ =>
          raw.getStr?.toOption == some (Informal.PreviewManifest.labelString target)

/-- Classify one authored axis (`statement` or `proof`) of an edge whose target
is absent from `manifest.nodes` using Capture's published per-use selection
outcomes (`selection`, `selectionComplete`, `unfinishedRequirements`). Only
`selection.error.code == "missing-target"` produces `reason = "missing-target"`. -/
private def classifyOffSiteUseForAxis (sourceRow : NodeRow) (targetLabel : Name)
    (axis : String) : OffSiteUseInfo := Id.run do
  let some assessment := sourceRow.assessment
    | return { priority := 1, reason := "absent-from-manifest", capturedSelection := "uncaptured" }
  let allUses := (jsonArrayField? assessment.details "uses").getD #[]
  let matchingUses := allUses.filter fun use =>
    let ref? := jsonField? use "reference"
    jsonBoolField? use "defaultVisible" == some true &&
      serializedLabelMatches (ref?.bind (jsonField? · "label")) targetLabel &&
      jsonStringField? use "axis" == some axis
  let mut hasMissingTarget := false
  let mut hasMissingUseOwner := false
  let mut otherErrCode? : Option String := none
  let mut okCount : Nat := 0
  let mut selectedReqCount : Nat := 0
  let mut anyOkUnfinished := false
  let mut anyOkUnverified := false
  let mut unfinishedKeys : Array Json := #[]
  for use in matchingUses do
    let some selection := jsonField? use "selection" | continue
    if let some err := jsonField? selection "error" then
      let code? := jsonStringField? err "code"
      if code? == some "missing-target" then
        hasMissingTarget := true
      else if code? == some "missing-use-owner" then
        hasMissingUseOwner := true
      else
        otherErrCode? := otherErrCode? <|> code?
    else if let some selectedKeys := jsonArrayField? selection "ok" then
      okCount := okCount + 1
      selectedReqCount := selectedReqCount + selectedKeys.size
      match jsonBoolField? use "selectionComplete" with
      | some true => pure ()
      | some false =>
          anyOkUnfinished := true
          unfinishedKeys := unfinishedKeys ++ (jsonArrayField? use "unfinishedRequirements").getD #[]
      | none =>
          anyOkUnverified := true
  if hasMissingTarget then
    return {
      priority := 3
      reason := "missing-target"
      capturedSelection := "error"
      diagnosticCode? := some "missing-target"
    }
  else if anyOkUnfinished then
    return {
      priority := 2
      reason := "off-site-incomplete"
      capturedSelection := "ok"
      selectedRequirementCount := selectedReqCount
      unfinishedRequirementKeys := unfinishedKeys
    }
  else if otherErrCode?.isSome then
    return {
      priority := 2
      reason := "off-site-error"
      capturedSelection := "error"
      diagnosticCode? := otherErrCode?
    }
  else if anyOkUnverified then
    return {
      priority := 1
      reason := "off-site-unverified"
      capturedSelection := "ok"
      selectedRequirementCount := selectedReqCount
    }
  else if okCount > 0 then
    return {
      priority := 0
      reason := "off-site-complete"
      capturedSelection := "ok"
      selectedRequirementCount := selectedReqCount
    }
  else if hasMissingUseOwner then
    return {
      priority := 1
      reason := "off-site-unverified"
      capturedSelection := "error"
      diagnosticCode? := some "missing-use-owner"
    }
  else
    return {
      priority := 1
      reason := "absent-from-manifest"
      capturedSelection := "none"
    }

/-- Extract a parsed `ProvedStatus.reportJson` object (or `{verdict: "unavailable"}`)
from a current-binding native check observation in `assessment.evidence`. Works
identically for external declaration attachments and inline Lean fences. -/
private def nativeEvidenceStatusJson? (ev : Json) : Option Json := do
  if let some suit := jsonField? ev "suitability" then
    if let some mismatch := jsonStringField? suit "mismatch" then
      unless mismatch == "check-not-passed" || mismatch == "validation-unavailable" ||
          mismatch == "insufficient-coverage" do
        failure
  let checkObs ← jsonField? ev "observation" >>= (jsonField? · "check") >>= (jsonField? · "observation")
  let outcome := jsonStringField? checkObs "outcome"
  let explanation := (jsonStringField? checkObs "explanation").getD ""
  match Json.parse explanation with
  | .ok parsed@(.obj _) =>
      if (jsonStringField? parsed "verdict").isSome then
        return parsed
      else if outcome == some "unavailable" then
        return Json.mkObj [("verdict", Json.str "unavailable")]
      else
        failure
  | _ =>
      if outcome == some "unavailable" then
        return Json.mkObj [("verdict", Json.str "unavailable")]
      else
        failure

private def nativeContractAttachment? (requirement : Json) : Option String := do
  let decl ← jsonField? requirement "subject" >>= (jsonField? · "declaration")
  let key ← jsonField? decl "key" >>= realizationKeyId?
  let object ← jsonField? decl "object"
  return (toJson (key.base, object)).compress

private structure AssessmentBlockers where
  localGaps : Json
  inheritedBlockers : Json
  failedUses : Array ParsedFailedUse

private def extractAssessmentBlockers (manifest : ManifestFile) (index : ManifestIndex) (row : NodeRow)
    (assessment? : Option Informal.Realizations.NodeAssessment) : AssessmentBlockers := Id.run do
  let labelStr := Informal.PreviewManifest.labelString row.label
  let some assessment := assessment?
    | let emptyLocal := Json.mkObj [
        ("nativeStatementIncomplete", Json.bool false),
        ("nativeBodyIncomplete", Json.bool false),
        ("proofRoleIncomplete", Json.bool false),
        ("failingRequirements", Json.arr #[]),
        ("incompleteExternalChecks", Json.arr #[]),
        ("sourceDiagnostics", Json.arr #[])
      ]
      let emptyInherited := Json.mkObj [
        ("blockedByRequirements", Json.arr #[]),
        ("failedUses", Json.arr #[]),
        ("unfinishedSelectedUses", Json.arr #[])
      ]
      return { localGaps := emptyLocal, inheritedBlockers := emptyInherited, failedUses := #[] }
  let mut incompleteExternalChecks : Array Json := #[]
  for facet in manifest.findQueryableEntriesByLabel labelStr do
    let code := facet.codeData.getD {}
    for (name, status) in code.externalChecks do
      if !status.any (·.isProved) then
        incompleteExternalChecks := incompleteExternalChecks.push <| Json.mkObj [
          ("name", nameJson name),
          ("facet", toJson facet.facet),
          ("status", status.map Informal.Data.ProvedStatus.reportJson |>.getD
            (Json.mkObj [("verdict", Json.str "unavailable")]))
        ]
  let mut failingRequirements : Array Json := #[]
  let mut blockedByRequirements : Array Json := #[]
  let mut seenBlockedBy : Std.HashSet String := {}
  let ordinaryNativeReqKeys : Std.HashSet String :=
    ((jsonField? assessment.details "nativeLocalSummary" >>=
      (jsonArrayField? · "ordinaryNativeRequirements")).getD #[]).foldl
      (fun acc k => acc.insert k.compress) {}
  if let some report := jsonField? assessment.details "assessment" then
    let reqs := (jsonArrayField? report "requirements").getD #[]
    let mut evidenceByReq : Std.HashMap String (Array Json) := {}
    for ev in (jsonArrayField? report "evidence").getD #[] do
      let some reqKey := jsonField? ev "requirement" | continue
      let some statusJson := nativeEvidenceStatusJson? ev | continue
      let encoded := reqKey.compress
      evidenceByReq := evidenceByReq.insert encoded ((evidenceByReq.getD encoded #[]).push statusJson)
    let mut objectsWithBodyReq : Std.HashSet String := {}
    for req in reqs do
      let value? := jsonField? req "value"
      let keyJson := (value?.bind (jsonField? · "key")).getD Json.null
      if ordinaryNativeReqKeys.contains keyJson.compress then
        if [some "proof", some "implementation"].contains (jsonStringField? keyJson "name") then
          if let some identity := nativeContractAttachment? keyJson then
            objectsWithBodyReq := objectsWithBodyReq.insert identity
    for req in reqs do
      let value? := jsonField? req "value"
      let keyJson := (value?.bind (jsonField? · "key")).getD Json.null
      let localRes? := jsonField? req "localResult"
      let finalRes? := jsonField? req "result"
      let localStatus := (localRes?.bind (jsonStringField? · "status")).getD "unknown"
      let finalStatus := (finalRes?.bind (jsonStringField? · "status")).getD "unknown"
      let blockers := (finalRes?.bind (jsonArrayField? · "blockedBy")).getD #[]
      let isNative := ordinaryNativeReqKeys.contains keyJson.compress
      if localStatus != "complete" then
        let hasBodyRole := (nativeContractAttachment? keyJson).any objectsWithBodyReq.contains
        let obsStatuses := evidenceByReq.getD keyJson.compress #[]
        failingRequirements := failingRequirements.push <| Json.mkObj [
          ("key", keyJson),
          ("isNativeLean", Json.bool isNative),
          ("hasBodyRole", Json.bool hasBodyRole),
          ("observationStatuses", Json.arr obsStatuses),
          ("localStatus", Json.str localStatus),
          ("finalStatus", Json.str finalStatus),
          ("blockedBy", Json.arr blockers),
          ("diagnostics", Json.arr ((localRes?.bind (jsonArrayField? · "diagnostics")).getD #[]))
        ]
      for blocker in blockers do
        let encoded := blocker.compress
        if !seenBlockedBy.contains encoded then
          seenBlockedBy := seenBlockedBy.insert encoded
          blockedByRequirements := blockedByRequirements.push blocker
  let mut failedUses : Array ParsedFailedUse := #[]
  let mut unfinishedSelectedUses : Array Json := #[]
  if assessment.selectedLeanUseCount > 0 then
    let models := (jsonField? assessment.details "assessment").map
      ordinaryNativeRealizationsFromReport |>.getD #[]
    for use in (jsonArrayField? assessment.details "uses").getD #[] do
      unless useSelectsNativeRealization use models do
        continue
      if let some parsed := parseFailedUse? index use then
        failedUses := failedUses.push parsed
      else if let some selectedKeys := jsonField? use "selection" >>= (jsonArrayField? · "ok") then
        let (keyStatus, unfinishedKeys) :=
          match jsonBoolField? use "selectionComplete" with
          | some true => ("complete", #[])
          | some false => ("unfinished", (jsonArrayField? use "unfinishedRequirements").getD #[])
          | none => ("unverified", #[])
        if keyStatus != "complete" then
          let edge := parseUseEdge index use
          let targetState := match edge.targetRow? with
            | none => if keyStatus == "unfinished" then "off-site-incomplete" else "off-site-unverified"
            | some targetRow => nodeAssessmentState targetRow.assessment
          unfinishedSelectedUses := unfinishedSelectedUses.push <| Json.mkObj (edge.toJsonFields ++ [
            ("targetState", Json.str targetState),
            ("selectedRequirementCount", Json.num selectedKeys.size),
            ("unfinishedRequirementKeys", Json.arr unfinishedKeys)
          ])
  let sourceDiagnostics := (jsonArrayField? assessment.details "sourceDiagnostics").getD #[]
  let localGaps := Json.mkObj [
    ("nativeStatementIncomplete", Json.bool (assessment.hasNativeDeclarations && !assessment.nativeStatementComplete)),
    ("nativeBodyIncomplete", Json.bool (assessment.hasNativeDeclarations && assessment.hasNativeBodyRequirement && !assessment.nativeBodyComplete)),
    ("proofRoleIncomplete", Json.bool (assessment.proofRoleComplete == some false)),
    ("failingRequirements", Json.arr failingRequirements),
    ("incompleteExternalChecks", Json.arr incompleteExternalChecks),
    ("sourceDiagnostics", Json.arr sourceDiagnostics)
  ]
  let inheritedBlockers := Json.mkObj [
    ("blockedByRequirements", Json.arr blockedByRequirements),
    ("failedUses", Json.arr (failedUses.map ParsedFailedUse.toBlockerJson)),
    ("unfinishedSelectedUses", Json.arr unfinishedSelectedUses)
  ]
  return { localGaps, inheritedBlockers, failedUses }

private structure AuthoredEdge where
  target : Name
  axes : Array String
  statementUse? : Option Informal.Data.UseRef := none
  proofUse? : Option Informal.Data.UseRef := none

private def mergedAuthoredUses (node : NodeOccurrenceMetadata) : Array AuthoredEdge := Id.run do
  let mut order : Array Name := #[]
  let mut byTarget : Std.HashMap Name AuthoredEdge := {}
  for ref in node.statementUses do
    match byTarget.get? ref.label with
    | none =>
        order := order.push ref.label
        byTarget := byTarget.insert ref.label {
          target := ref.label, axes := #["statement"], statementUse? := some ref }
    | some existing =>
        let axes := if existing.axes.contains "statement" then existing.axes else existing.axes.push "statement"
        byTarget := byTarget.insert ref.label {
          existing with axes, statementUse? := existing.statementUse? <|> some ref }
  for ref in node.proofUses do
    match byTarget.get? ref.label with
    | none =>
        order := order.push ref.label
        byTarget := byTarget.insert ref.label {
          target := ref.label, axes := #["proof"], proofUse? := some ref }
    | some existing =>
        let axes := if existing.axes.contains "proof" then existing.axes else existing.axes.push "proof"
        byTarget := byTarget.insert ref.label {
          existing with axes, proofUse? := existing.proofUse? <|> some ref }
  return order.filterMap byTarget.get?

private def authoredEdgeOrigin (edge : AuthoredEdge) : String :=
  match edge.statementUse?, edge.proofUse? with
  | some u, _ => toString u.origin
  | none, some u => toString u.origin
  | none, none => ""

private def authoredEdgeIntent (edge : AuthoredEdge) : String :=
  match edge.statementUse?, edge.proofUse? with
  | some u, _ => toString u.intent
  | none, some u => toString u.intent
  | none, none => ""

private def pathStepJson (fromLabel : Name) (edge : AuthoredEdge) : Json :=
  Json.mkObj [
    ("from", nameJson fromLabel),
    ("to", nameJson edge.target),
    ("axes", stringArrayJson edge.axes),
    ("origin", Json.str (authoredEdgeOrigin edge)),
    ("intent", Json.str (authoredEdgeIntent edge))
  ]

private def ancestorSummaryFields (node : NodeOccurrenceMetadata)
    (pathNames : Array Name) : List (String × Json) := [
    ("label", nameJson node.label),
    ("title", Json.str node.title),
    ("kind", toJson node.kind),
    ("href", optionStringJson node.href),
    ("ownerDisplayName", optionStringJson node.ownerDisplayName),
    ("priority", optionStringJson node.priority),
    ("distance", toJson (pathNames.size - 1)),
    ("pathLabels", Json.arr (pathNames.map nameJson))
  ]

private structure OffSiteAxisOutcome where
  axis : String
  origin : String
  intent : String
  info : OffSiteUseInfo

private structure OffSiteEdgeSummary where
  primary : OffSiteAxisOutcome
  activeAxes : Array String
  selectedRequirementCount : Nat
  unfinishedRequirementKeys : Array Json
  axisOutcomes : Array OffSiteAxisOutcome
  allComplete : Bool

private def offSiteAxisOutcomeJson (outcome : OffSiteAxisOutcome) : Json :=
  Json.mkObj [
    ("axis", Json.str outcome.axis),
    ("origin", Json.str outcome.origin),
    ("intent", Json.str outcome.intent),
    ("reason", Json.str outcome.info.reason),
    ("capturedSelection", Json.str outcome.info.capturedSelection),
    ("diagnosticCode", optionStringJson outcome.info.diagnosticCode?)
  ]

/-- Classify each authored axis of an off-site edge separately so a complete
statement edge never masks or inherits the metadata of an unfinished proof edge. -/
private def classifyOffSiteEdge (sourceRow : NodeRow) (edge : AuthoredEdge) :
    Option OffSiteEdgeSummary := Id.run do
  let mut outcomes : Array OffSiteAxisOutcome := #[]
  if let some ref := edge.statementUse? then
    outcomes := outcomes.push {
      axis := "statement"
      origin := toString ref.origin
      intent := toString ref.intent
      info := classifyOffSiteUseForAxis sourceRow edge.target "statement"
    }
  if let some ref := edge.proofUse? then
    outcomes := outcomes.push {
      axis := "proof"
      origin := toString ref.origin
      intent := toString ref.intent
      info := classifyOffSiteUseForAxis sourceRow edge.target "proof"
    }
  if outcomes.isEmpty then
    return none
  let unresolvedOutcomes := outcomes.filter (·.info.reason != "off-site-complete")
  let allComplete := unresolvedOutcomes.isEmpty
  let activeOutcomes := if allComplete then outcomes else unresolvedOutcomes
  let some first := activeOutcomes[0]? | return none
  let primary := activeOutcomes.foldl (init := first) fun best cand =>
    if cand.info.priority > best.info.priority then cand else best
  let activeAxes := activeOutcomes.map (·.axis)
  let selectedRequirementCount := activeOutcomes.foldl (fun acc o => acc + o.info.selectedRequirementCount) 0
  let unfinishedRequirementKeys := activeOutcomes.foldl (fun acc o => acc ++ o.info.unfinishedRequirementKeys) #[]
  return some {
    primary
    activeAxes
    selectedRequirementCount
    unfinishedRequirementKeys
    axisOutcomes := outcomes
    allComplete
  }

private def directOpenPrerequisites (index : ManifestIndex) (sourceRow : NodeRow)
    (node : NodeOccurrenceMetadata) : Array Json := Id.run do
  let mut openPrereqs : Array Json := #[]
  for edge in mergedAuthoredUses node do
    match index.nodesByLabel.get? edge.target with
    | none =>
        if let some summary := classifyOffSiteEdge sourceRow edge then
          if !summary.allComplete then
            openPrereqs := openPrereqs.push <| Json.mkObj [
              ("label", nameJson edge.target),
              ("axes", stringArrayJson summary.activeAxes),
              ("origin", Json.str summary.primary.origin),
              ("intent", Json.str summary.primary.intent),
              ("state", Json.str summary.primary.info.reason)
            ]
    | some targetRow =>
        let state := nodeAssessmentState targetRow.assessment
        if state != "complete" then
          openPrereqs := openPrereqs.push <| Json.mkObj [
            ("label", nameJson edge.target),
            ("axes", stringArrayJson edge.axes),
            ("origin", Json.str (authoredEdgeOrigin edge)),
            ("intent", Json.str (authoredEdgeIntent edge)),
            ("state", Json.str state)
          ]
  return openPrereqs

/-- Map each target label to all included nodes whose authored `statementUses` or
`proofUses` reference it, keeping reverse links consistent even when `usedBy` is sparse. -/
private def reverseAuthoredMap (manifest : ManifestFile) : Std.HashMap Name (Array Name) := Id.run do
  let index := manifest.index
  let mut reverseAuthored : Std.HashMap Name (Array Name) := {}
  for row in manifest.nodes do
    let some node := index.nodeMetadata? row | continue
    for edge in mergedAuthoredUses node do
      let existing := reverseAuthored.getD edge.target #[]
      if !existing.contains row.label then
        reverseAuthored := reverseAuthored.insert edge.target (existing.push row.label)
  return reverseAuthored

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
  let reverseAuthored := reverseAuthoredMap manifest
  for downstreamLabel in reverseAuthored.getD row.label #[] do
    if !seenUsedBy.contains downstreamLabel then
      seenUsedBy := seenUsedBy.insert downstreamLabel
      usedByLabels := usedByLabels.push (nameJson downstreamLabel)
  let manifestClassifications := manifestRealizationClassifications manifest
  return responseJson <| nodeSummaryFields node entry ++ [
    ("sourceLocation", sourceLocation),
    ("sources", sources),
    ("statementUses", Json.arr (node.statementUses.map useRefJson)),
    ("proofUses", Json.arr (node.proofUses.map useRefJson)),
    ("usedByLabels", Json.arr usedByLabels),
    ("declarations", Json.arr (compactDeclarationsJson manifest labelStr)),
    ("asOf", Json.str (if row.assessment.isSome then "captured-build" else "uncaptured")),
    ("status", compactAssessmentJson manifestClassifications row.assessment)
  ]

private def collectUnresolvedReferences (manifest : ManifestFile) (index : ManifestIndex) :
    Array Json := Id.run do
  let mut unresolvedReferences : Array Json := #[]
  let mut seenUnresolved : Std.HashSet (Name × Name) := {}
  for row in manifest.nodes do
    if let some node := index.nodeMetadata? row then
      for edge in mergedAuthoredUses node do
        if (index.nodesByLabel.get? edge.target).isNone then
          let key := (edge.target, row.label)
          if !seenUnresolved.contains key then
            if let some summary := classifyOffSiteEdge row edge then
              if !summary.allComplete then
                seenUnresolved := seenUnresolved.insert key
                unresolvedReferences := unresolvedReferences.push <| Json.mkObj [
                  ("label", nameJson edge.target),
                  ("referringLabel", nameJson row.label),
                  ("axes", stringArrayJson summary.activeAxes),
                  ("origin", Json.str summary.primary.origin),
                  ("intent", Json.str summary.primary.intent),
                  ("reason", Json.str summary.primary.info.reason),
                  ("capturedSelection", Json.str summary.primary.info.capturedSelection),
                  ("diagnosticCode", optionStringJson summary.primary.info.diagnosticCode?),
                  ("axisOutcomes", Json.arr (summary.axisOutcomes.map offSiteAxisOutcomeJson))
                ]
  return unresolvedReferences

private structure FailedSelectionEntry where
  label : Name
  authoredLabel : String
  sourceState : String
  sourceLocation : Json
  parsed : ParsedFailedUse
  targetState? : Option String
  selectedByOrdinaryNative : Bool
  explainedBy? : Option String

private structure SourceDiagnosticEntry where
  label : Name
  authoredLabel : String
  sourceState : String
  sourceLocation : Json
  code : String
  subject? : Option String
  message? : Option String

private structure SiteDiagnostics where
  capturedNodeCount : Nat
  uncapturedNodeCount : Nat
  failedSelectionCount : Nat
  failedSelections : Array FailedSelectionEntry
  failedNativeSelectionCount : Nat
  unexplainedFailedSelectionCount : Nat
  failedSelectionsByCode : Std.HashMap String Nat
  sourceDiagnosticCount : Nat
  sourceDiagnostics : Array SourceDiagnosticEntry
  sourceDiagnosticsByCode : Std.HashMap String Nat

private def collectSiteDiagnostics (manifest : ManifestFile)
    (index : ManifestIndex := manifest.index) (includeEntries : Bool := true) :
    SiteDiagnostics := Id.run do
  let mut capturedNodeCount : Nat := 0
  let mut uncapturedNodeCount : Nat := 0
  let mut failedSelectionCount : Nat := 0
  let mut failedSelections : Array FailedSelectionEntry := #[]
  let mut failedNativeSelectionCount : Nat := 0
  let mut unexplainedFailedSelectionCount : Nat := 0
  let mut failedSelectionsByCode : Std.HashMap String Nat := {}
  let mut sourceDiagnosticCount : Nat := 0
  let mut sourceDiagnostics : Array SourceDiagnosticEntry := #[]
  let mut sourceDiagnosticsByCode : Std.HashMap String Nat := {}
  for row in manifest.nodes do
    let some node := index.nodeMetadata? row | continue
    match row.assessment with
    | none =>
        uncapturedNodeCount := uncapturedNodeCount + 1
    | some assessment =>
        capturedNodeCount := capturedNodeCount + 1
        let mut models? : Option (Array NativeRealizationInfo) := none
        let mut sourceInfo? : Option (String × Json) := none
        let getSourceInfo : Unit → (String × Json) := fun () =>
          let sourceLocation := match index.primaryEntry? row with
            | some resource => toJson resource.sourceLocation
            | none => Json.null
          (nodeAssessmentState row.assessment, sourceLocation)
        for use in (jsonArrayField? assessment.details "uses").getD #[] do
          let some err := jsonField? use "selection" >>= (jsonField? · "error") | continue
          let code := (jsonStringField? err "code").getD "unknown"
          let selectedByOrdinaryNative ←
            if assessment.selectedLeanUseCount > 0 then
              match models? with
              | some models => pure (useSelectsNativeRealization use models)
              | none =>
                  let models := (jsonField? assessment.details "assessment").map
                    ordinaryNativeRealizationsFromReport |>.getD #[]
                  models? := some models
                  pure (useSelectsNativeRealization use models)
            else
              pure false
          failedSelectionCount := failedSelectionCount + 1
          failedSelectionsByCode := incrementCount failedSelectionsByCode code
          if selectedByOrdinaryNative then
            failedNativeSelectionCount := failedNativeSelectionCount + 1
          if includeEntries then
            let (sourceState, sourceLocation) ←
              match sourceInfo? with
              | some info => pure info
              | none =>
                  let info := getSourceInfo ()
                  sourceInfo? := some info
                  pure info
            let parsed := parseFailedUseFromError index use err
            let explainedBy? := parsed.explanation? node selectedByOrdinaryNative
            if explainedBy?.isNone then
              unexplainedFailedSelectionCount := unexplainedFailedSelectionCount + 1
            failedSelections := failedSelections.push {
              label := row.label
              authoredLabel := node.authoredLabel
              sourceState
              sourceLocation
              parsed
              targetState? := parsed.edge.targetRow?.map fun tr => nodeAssessmentState tr.assessment
              selectedByOrdinaryNative
              explainedBy?
            }
        let diags := (jsonArrayField? assessment.details "sourceDiagnostics").getD #[]
        sourceDiagnosticCount := sourceDiagnosticCount + diags.size
        if includeEntries && !diags.isEmpty then
          let (sourceState, sourceLocation) ←
            match sourceInfo? with
            | some info => pure info
            | none =>
                let info := getSourceInfo ()
                sourceInfo? := some info
                pure info
          for diag in diags do
            let code := (jsonStringField? diag "code").getD "unknown"
            sourceDiagnosticsByCode := incrementCount sourceDiagnosticsByCode code
            sourceDiagnostics := sourceDiagnostics.push {
              label := row.label
              authoredLabel := node.authoredLabel
              sourceState
              sourceLocation
              code
              subject? := jsonStringField? diag "subject"
              message? := jsonStringField? diag "message"
            }
  return {
    capturedNodeCount
    uncapturedNodeCount
    failedSelectionCount
    failedSelections
    failedNativeSelectionCount
    unexplainedFailedSelectionCount
    failedSelectionsByCode
    sourceDiagnosticCount
    sourceDiagnostics
    sourceDiagnosticsByCode
  }

def diagnosticsJson (manifest : ManifestFile) : Json :=
  let collected := collectSiteDiagnostics manifest
  responseJson [
    ("capturedNodeCount", Json.num collected.capturedNodeCount),
    ("uncapturedNodeCount", Json.num collected.uncapturedNodeCount),
    ("failedSelectionCount", Json.num collected.failedSelectionCount),
    ("failedNativeSelectionCount", Json.num collected.failedNativeSelectionCount),
    ("unexplainedFailedSelectionCount", Json.num collected.unexplainedFailedSelectionCount),
    ("failedSelectionsByCode", countsJson collected.failedSelectionsByCode),
    ("sourceDiagnosticCount", Json.num collected.sourceDiagnosticCount),
    ("sourceDiagnosticsByCode", countsJson collected.sourceDiagnosticsByCode),
    ("failedSelections", Json.arr <| collected.failedSelections.map fun item =>
      Json.mkObj ([
        ("label", nameJson item.label),
        ("authoredLabel", Json.str item.authoredLabel),
        ("sourceState", Json.str item.sourceState),
        ("sourceLocation", item.sourceLocation)
      ] ++ item.parsed.edge.toJsonFields ++ [
        ("targetState", optionStringJson item.targetState?),
        ("code", Json.str item.parsed.code),
        ("subject", optionStringJson item.parsed.subject?),
        ("message", optionStringJson item.parsed.message?),
        ("selectedByOrdinaryNative", Json.bool item.selectedByOrdinaryNative),
        ("explainedBy", optionStringJson item.explainedBy?)
      ])),
    ("sourceDiagnostics", Json.arr <| collected.sourceDiagnostics.map fun item =>
      Json.mkObj [
        ("label", nameJson item.label),
        ("authoredLabel", Json.str item.authoredLabel),
        ("sourceState", Json.str item.sourceState),
        ("sourceLocation", item.sourceLocation),
        ("code", Json.str item.code),
        ("subject", optionStringJson item.subject?),
        ("message", optionStringJson item.message?)
      ])
  ]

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

def siteCensus (manifest : ManifestFile) (index : ManifestIndex := manifest.index) : SiteCensus := Id.run do
  let collected := collectSiteDiagnostics manifest index (includeEntries := false)
  let mut byState : Std.HashMap String Nat := {}
  let mut proseOnlyCount : Nat := 0
  let mut readyProseCount : Nat := 0
  for row in manifest.nodes do
    let some node := index.nodeMetadata? row | continue
    byState := incrementCount byState (nodeAssessmentState row.assessment)
    if let some assessment := row.assessment then
      if !assessment.hasNativeDeclarations then
        proseOnlyCount := proseOnlyCount + 1
        if (directOpenPrerequisites index row node).isEmpty then
          readyProseCount := readyProseCount + 1
  let actionableCount :=
    (manifest.workQueueItems.filter fun item => (index.nodeMetadata? item.node).isSome).size
  let unresolvedReferenceCount := (collectUnresolvedReferences manifest index).size
  return {
    capturedNodeCount := collected.capturedNodeCount
    uncapturedNodeCount := collected.uncapturedNodeCount
    byState
    actionableCount
    proseOnlyCount
    readyProseCount
    unresolvedReferenceCount
    failedSelectionCount := collected.failedSelectionCount
    failedNativeSelectionCount := collected.failedNativeSelectionCount
    failedSelectionsByCode := collected.failedSelectionsByCode
    sourceDiagnosticCount := collected.sourceDiagnosticCount
  }

def proseBacklogJson (manifest : ManifestFile) : Json := Id.run do
  let index := manifest.index
  let reverseAuthored := reverseAuthoredMap manifest
  let manifestClassifications := manifestRealizationClassifications manifest
  let unresolvedReferences := collectUnresolvedReferences manifest index
  let mut capturedNodeCount : Nat := 0
  let mut uncapturedNodeCount : Nat := 0
  let mut readyCount : Nat := 0
  let mut entries : Array Json := #[]
  for row in manifest.nodes do
    let some node := index.nodeMetadata? row | continue
    match row.assessment with
    | none =>
        uncapturedNodeCount := uncapturedNodeCount + 1
    | some assessment =>
        capturedNodeCount := capturedNodeCount + 1
        if assessment.hasNativeDeclarations then
          continue
        let entry := index.primaryEntry? row
        let openPrereqs := directOpenPrerequisites index row node
        let ready := openPrereqs.isEmpty
        if ready then
          readyCount := readyCount + 1
        let mut blockingDownstream : Array Json := #[]
        let mut blockingDownstreamCount : Nat := 0
        let mut seenDownstream : NameSet := {}
        for rel in node.usedBy do
          seenDownstream := seenDownstream.insert rel.label
          let targetRow? := index.nodesByLabel.get? rel.label
          let targetState := match targetRow? with
            | none => "unknown"
            | some targetRow => nodeAssessmentState targetRow.assessment
          if targetState != "complete" then
            blockingDownstreamCount := blockingDownstreamCount + 1
          blockingDownstream := blockingDownstream.push <| Json.mkObj [
            ("label", nameJson rel.label),
            ("title", Json.str rel.title),
            ("href", optionStringJson rel.href),
            ("state", Json.str targetState),
            ("dependencies", toJson rel.dependencies)
          ]
        for downstreamLabel in reverseAuthored.getD row.label #[] do
          if seenDownstream.contains downstreamLabel then
            continue
          seenDownstream := seenDownstream.insert downstreamLabel
          let targetRow? := index.nodesByLabel.get? downstreamLabel
          let targetMeta? := targetRow?.bind index.nodeMetadata?
          let targetState := match targetRow? with
            | none => "unknown"
            | some targetRow => nodeAssessmentState targetRow.assessment
          if targetState != "complete" then
            blockingDownstreamCount := blockingDownstreamCount + 1
          blockingDownstream := blockingDownstream.push <| Json.mkObj [
            ("label", nameJson downstreamLabel),
            ("title", Json.str ((targetMeta?.map (·.title)).getD (Informal.PreviewManifest.labelString downstreamLabel))),
            ("href", optionStringJson (targetMeta?.bind (·.href))),
            ("state", Json.str targetState),
            ("dependencies", Json.arr #[])
          ]
        let sourceLocation := match entry with
          | some resource => toJson resource.sourceLocation
          | none => Json.null
        entries := entries.push <| Json.mkObj (nodeSummaryFields node entry ++ [
          ("sourceLocation", sourceLocation),
          ("state", Json.str "prose-only"),
          ("readyForFormalization", Json.bool ready),
          ("statementUses", Json.arr (node.statementUses.map useRefJson)),
          ("proofUses", Json.arr (node.proofUses.map useRefJson)),
          ("openPrerequisites", Json.arr openPrereqs),
          ("blockingDownstreamCount", Json.num blockingDownstreamCount),
          ("blockingDownstream", Json.arr blockingDownstream),
          ("proseCorrespondence", proseCorrespondenceJson manifestClassifications assessment)
        ])
  let asOf :=
    if capturedNodeCount == 0 && uncapturedNodeCount > 0 then
      "uncaptured"
    else if uncapturedNodeCount > 0 then
      "partial-capture"
    else
      "captured-build"
  return responseJson [
    ("asOf", Json.str asOf),
    ("capturedNodeCount", Json.num capturedNodeCount),
    ("uncapturedNodeCount", Json.num uncapturedNodeCount),
    ("totalCount", Json.num entries.size),
    ("readyCount", Json.num readyCount),
    ("entries", Json.arr entries),
    ("unresolvedReferenceCount", Json.num unresolvedReferences.size),
    ("unresolvedReferences", Json.arr unresolvedReferences)
  ]

private def checkMatchesDeclName (checkJson : Json) (declNative : String) : Bool :=
  match jsonStringField? checkJson "name" with
  | none => false
  | some cName =>
      if cName == declNative then
        true
      else
        match fromJson? (α := Name) (Json.str declNative) with
        | .ok parsed => Informal.PreviewManifest.labelString parsed == cName
        | .error _ => false

/-- Classify a single failing native Lean requirement contract using its own
captured observation status (from `assessment.evidence`, covering both inline
Lean fences and external attachments, with fallback to matching external checks)
and declaration kind (a single-role `statement` definition includes body evidence
per `ProvedStatus.hasStatementGap`). -/
private def classifyFailingNativeContract (assessment : Informal.Realizations.NodeAssessment)
    (extChecks : Array Json) (nextStep : String) (req : Json) : String := Id.run do
  let reqName := (jsonField? req "key" >>= (jsonStringField? · "name")).getD ""
  let localStatus := (jsonStringField? req "localStatus").getD "unknown"
  let hasBodyRole := jsonBoolField? req "hasBodyRole" == some true
  let declNative? :=
    jsonField? req "key" >>= (jsonField? · "subject") >>= (jsonField? · "declaration") >>=
      (jsonField? · "object") >>= (jsonStringField? · "native")
  let obsStatuses := (jsonArrayField? req "observationStatuses").getD #[]
  let statuses : Array Json :=
    if !obsStatuses.isEmpty then
      obsStatuses
    else
      match declNative? with
      | some declNative =>
          (extChecks.filter (checkMatchesDeclName · declNative)).filterMap (jsonField? · "status")
      | none =>
          extChecks.filterMap (jsonField? · "status")
  let axisMatchesLoc (loc : String) : Bool :=
    if loc == "unknown" then
      true
    else if reqName == "implementation" then
      true
    else if reqName == "proof" then
      loc == "proof"
    else if reqName == "statement" then
      -- The statement covers only type locations when a separate body contract
      -- exists. Proposition definitions include the body in their statement.
      if hasBodyRole then loc == "statement" else true
    else
      true
  let mut hasDirectSorry := false
  let mut hasDependencySorry := false
  let mut hasOtherDirectGap := false
  let mut hasUnverifiedCheck := false
  for status in statuses do
    let verdict := jsonStringField? status "verdict"
    if verdict == some "missing" || verdict == some "axiom-like" then
      hasOtherDirectGap := true
    if verdict == some "unverified" || verdict == some "unavailable" then
      hasUnverifiedCheck := true
    if let some unv := jsonArrayField? status "unverified" then
      for gap in unv do
        let loc := (jsonStringField? gap "location").getD "unknown"
        if axisMatchesLoc loc then
          hasUnverifiedCheck := true
    match jsonArrayField? status "knownSorry" with
    | some items =>
        for item in items do
          let loc := (jsonStringField? item "location").getD "unknown"
          if axisMatchesLoc loc then
            let origin := (jsonStringField? item "origin").getD "unknown"
            if origin == "direct" then
              hasDirectSorry := true
            else if origin == "dependency" then
              hasDependencySorry := true
    | none =>
        if verdict == some "incomplete" then
          hasDirectSorry := true
  let localAction :=
    if reqName == "statement" then
      "formalize-native-statement"
    else if reqName == "implementation" then
      "complete-native-implementation"
    else if reqName == "proof" then
      "complete-native-proof"
    else if nextStep == "statement" && assessment.proofRoleComplete.isSome then
      "formalize-native-statement"
    else if assessment.proofRoleComplete == some false then
      "complete-native-proof"
    else
      "complete-native-implementation"
  if localStatus == "blocked" && !hasDirectSorry && !hasOtherDirectGap then
    return "resolve-verification-gap"
  else if hasDirectSorry || hasOtherDirectGap then
    return localAction
  else if hasDependencySorry then
    return "resolve-dependency-sorry"
  else if hasUnverifiedCheck then
    return "resolve-verification-gap"
  else
    return localAction

private def nativeActionReason (actionKind : String) (isTarget : Bool) : String :=
  match actionKind with
  | "resolve-verification-gap" =>
      if isTarget then
        "target's captured native check is unavailable or unverified; expose checked bodies or rebuild rather than writing a local proof"
      else
        "captured native check is unavailable or unverified; expose checked bodies or rebuild rather than writing a local proof"
  | "resolve-dependency-sorry" =>
      if isTarget then
        "target's active native check has an admitted Lean dependency; complete the underlying Lean dependency or record the authored dependency edge"
      else
        "active native check has an admitted Lean dependency; complete the underlying Lean dependency or record the authored dependency edge"
  | "formalize-native-statement" =>
      if isTarget then
        "target's captured native statement requirement is locally incomplete with satisfied prerequisites"
      else
        "captured native statement requirement is locally incomplete with satisfied prerequisites"
  | "complete-native-proof" =>
      if isTarget then
        "target's captured native proof requirement is locally incomplete with satisfied prerequisites"
      else
        "captured native proof requirement is locally incomplete with satisfied prerequisites"
  | _ =>
      if isTarget then
        "target's captured native implementation requirement is locally incomplete with satisfied prerequisites"
      else
        "captured native implementation requirement is locally incomplete with satisfied prerequisites"

/-- Rank locally failing native contracts whose prerequisites are complete.
Use the graph scheduling stage to distinguish type work from proof work. -/
private def nativeActionFor? (assessment : Informal.Realizations.NodeAssessment)
    (localGaps : Json) (isTarget : Bool) : Option (String × String × String) := do
  let nextStep ← Informal.Graph.actionableStageForAssessment? assessment
  let failingReqs := (jsonArrayField? localGaps "failingRequirements").getD #[]
  let nativeFailingReqs := failingReqs.filter fun r =>
    jsonBoolField? r "isNativeLean" == some true
  let stageFailingReqs := nativeFailingReqs.filter fun r =>
    let reqName := (jsonField? r "key" >>= (jsonStringField? · "name")).getD ""
    if nextStep == "statement" then
      reqName != "proof"
    else
      reqName != "statement"
  let activeNativeFailingReqs :=
    if stageFailingReqs.isEmpty then nativeFailingReqs else stageFailingReqs
  let readyReqs := activeNativeFailingReqs.filter fun req =>
    ((jsonArrayField? req "blockedBy").getD #[]).isEmpty
  let extChecks := (jsonArrayField? localGaps "incompleteExternalChecks").getD #[]
  if !readyReqs.isEmpty then
    let contractActions := readyReqs.map (classifyFailingNativeContract assessment extChecks nextStep)
    let chosen :=
      if contractActions.contains "formalize-native-statement" then
        "formalize-native-statement"
      else if contractActions.contains "complete-native-implementation" then
        "complete-native-implementation"
      else if contractActions.contains "complete-native-proof" then
        "complete-native-proof"
      else if contractActions.contains "resolve-dependency-sorry" then
        "resolve-dependency-sorry"
      else
        "resolve-verification-gap"
    return (nextStep, chosen, nativeActionReason chosen isTarget)
  unless activeNativeFailingReqs.isEmpty do failure
  -- Placements without a captured contract rely on their display observations.
  let statuses := extChecks.filterMap (jsonField? · "status")
  let mut hasDirectSorry := false
  let mut hasDependencySorry := false
  let mut hasOtherDirectGap := false
  let mut hasUnverifiedCheck := false
  for status in statuses do
    let verdict := jsonStringField? status "verdict"
    if verdict == some "missing" || verdict == some "axiom-like" then
      hasOtherDirectGap := true
    if verdict == some "unverified" || verdict == some "unavailable" then
      hasUnverifiedCheck := true
    if let some unv := jsonArrayField? status "unverified" then
      if !unv.isEmpty then
        hasUnverifiedCheck := true
    match jsonArrayField? status "knownSorry" with
    | some items =>
        for item in items do
          let origin := (jsonStringField? item "origin").getD "unknown"
          if origin == "direct" then
            hasDirectSorry := true
          else if origin == "dependency" then
            hasDependencySorry := true
    | none =>
        if verdict == some "incomplete" then
          hasDirectSorry := true
  let localFallback :=
    if nextStep == "statement" && assessment.proofRoleComplete.isSome then
      "formalize-native-statement"
    else if assessment.proofRoleComplete == some false then
      "complete-native-proof"
    else if assessment.hasNativeBodyRequirement && !assessment.nativeBodyComplete &&
        assessment.proofRoleComplete.isNone then
      "complete-native-implementation"
    else if nextStep == "statement" then
      "formalize-native-statement"
    else
      "complete-native-implementation"
  let chosen :=
    if hasDirectSorry || hasOtherDirectGap then
      localFallback
    else if hasDependencySorry then
      "resolve-dependency-sorry"
    else if hasUnverifiedCheck then
      "resolve-verification-gap"
    else
      localFallback
  return (nextStep, chosen, nativeActionReason chosen isTarget)

/-- Find a shortest closed cycle starting and ending at `entry` within `compSet`. -/
private def shortestSccCycle? (index : ManifestIndex) (compSet : NameSet) (entry : Name) :
    Option (Name × AuthoredEdge × Array Json) := Id.run do
  let some entryNode := index.nodesByLabel.get? entry >>= index.nodeMetadata? | return none
  let mut visited : NameSet := {}
  let mut queue : Array (Name × Array Json) := #[]
  let mut head : Nat := 0
  for edge in mergedAuthoredUses entryNode do
    if !compSet.contains edge.target then continue
    let step := pathStepJson entry edge
    if edge.target == entry then
      return some (entry, edge, #[step])
    if !visited.contains edge.target then
      visited := visited.insert edge.target
      queue := queue.push (edge.target, #[step])
  while head < queue.size do
    let (current, steps) := queue[head]!
    head := head + 1
    let some currentNode := index.nodesByLabel.get? current >>= index.nodeMetadata? | continue
    for edge in mergedAuthoredUses currentNode do
      if !compSet.contains edge.target then continue
      let nextSteps := steps.push (pathStepJson current edge)
      if edge.target == entry then
        return some (current, edge, nextSteps)
      if !visited.contains edge.target then
        visited := visited.insert edge.target
        queue := queue.push (edge.target, nextSteps)
  return none

private def failedSelectionActionReason (targetLabel axis : String) (code? : Option String)
    (isTarget : Bool) : String :=
  let codeText := code?.getD "selection-error"
  let scope := if isTarget then "target's" else "ancestor's"
  s!"{scope} captured native {axis} selection for '{targetLabel}' failed with {codeText}; check target origin qualification or dependency contract"

/-- Surface unexplained failed ordinary native dependency selections as actionable
`resolve-failed-selection` steps. Skips off-site `missing-target` (already emitted
as `resolve-missing-target`) and on-site prose-only `missing-native-contract`
(already tracked via `openProsePrerequisites` / `formalize-prose`). -/
private def failedSelectionActions (sourceNode : NodeOccurrenceMetadata)
    (sourceLabel : Name) (failedUses : Array ParsedFailedUse) (pathSteps : Array Json) (isTarget : Bool)
    (seen : Std.HashSet String) : Array Json × Std.HashSet String := Id.run do
  let mut actions : Array Json := #[]
  let mut seen := seen
  let sourceStr := Informal.PreviewManifest.labelString sourceLabel
  for failedUse in failedUses do
    if (failedUse.explanation? sourceNode true).isSome then
      continue
    let edge := failedUse.edge
    let dedupKey := s!"{sourceStr}\u0000{edge.targetLabel}\u0000{edge.axis}\u0000{failedUse.code?.getD ""}\u0000{edge.sourceOrigin.compress}\u0000{edge.effectiveTargetOrigin.compress}"
    if seen.contains dedupKey then
      continue
    seen := seen.insert dedupKey
    actions := actions.push <| Json.mkObj [
      ("kind", Json.str "resolve-failed-selection"),
      ("label", nameJson sourceLabel),
      ("targetLabel", Json.str edge.targetLabel),
      ("axis", Json.str edge.axis),
      ("diagnosticCode", optionStringJson failedUse.code?),
      ("sourceOrigin", edge.sourceOrigin),
      ("effectiveTargetOrigin", edge.effectiveTargetOrigin),
      ("reason", Json.str (failedSelectionActionReason edge.targetLabel edge.axis failedUse.code? isTarget)),
      ("path", Json.arr pathSteps)
    ]
  return (actions, seen)

def frontierJson (manifest : ManifestFile) (rootRow : NodeRow)
    (rootNode : NodeOccurrenceMetadata) (rootEntry : Option Entry) : Json := Id.run do
  let index := manifest.index
  let manifestClassifications := manifestRealizationClassifications manifest
  let rootLabel := rootRow.label
  let mut visited : NameSet := ({} : NameSet).insert rootLabel
  let mut pathToNode : Std.HashMap Name (Array Json) := ({} : Std.HashMap Name (Array Json)).insert rootLabel #[]
  let mut queue : Array (Name × Array Name × Array Json) := #[(rootLabel, #[rootLabel], #[])]
  let mut head : Nat := 0
  let mut ancestors : Array (NodeRow × Array Name × Array Json) := #[]
  let mut unresolvedOrder : Array Name := #[]
  let mut unresolvedByTarget : Std.HashMap Name (Nat × Json) := {}
  let mut cycles : Array Json := #[]
  let mut seenCycles : Std.HashSet String := {}
  let mut recordedCycleEdges : Array (Name × Name) := #[]
  while head < queue.size do
    let (currentLabel, pathNames, pathSteps) := queue[head]!
    head := head + 1
    let some currentRow := index.nodesByLabel.get? currentLabel | continue
    let some currentNode := index.nodeMetadata? currentRow | continue
    for edge in mergedAuthoredUses currentNode do
      let step := pathStepJson currentLabel edge
      let nextPathSteps := pathSteps.push step
      if pathNames.contains edge.target then
        let cycleKey := s!"{Informal.PreviewManifest.labelString currentLabel}->{Informal.PreviewManifest.labelString edge.target}"
        if !seenCycles.contains cycleKey then
          seenCycles := seenCycles.insert cycleKey
          recordedCycleEdges := recordedCycleEdges.push (currentLabel, edge.target)
          cycles := cycles.push <| Json.mkObj [
            ("from", nameJson currentLabel),
            ("to", nameJson edge.target),
            ("axes", stringArrayJson edge.axes),
            ("path", Json.arr nextPathSteps)
          ]
      else
        match index.nodesByLabel.get? edge.target with
        | none =>
            if let some summary := classifyOffSiteEdge currentRow edge then
              let offSiteStep := Json.mkObj [
                ("from", nameJson currentLabel),
                ("to", nameJson edge.target),
                ("axes", stringArrayJson summary.activeAxes),
                ("origin", Json.str summary.primary.origin),
                ("intent", Json.str summary.primary.intent)
              ]
              let offSitePathSteps := pathSteps.push offSiteStep
              let rowJson := Json.mkObj ([
                ("label", nameJson edge.target),
                ("axes", stringArrayJson summary.activeAxes),
                ("origin", Json.str summary.primary.origin),
                ("intent", Json.str summary.primary.intent),
                ("reason", Json.str summary.primary.info.reason),
                ("capturedSelection", Json.str summary.primary.info.capturedSelection),
                ("diagnosticCode", optionStringJson summary.primary.info.diagnosticCode?),
                ("selectedRequirementCount", Json.num summary.selectedRequirementCount),
                ("unfinishedRequirementKeys", Json.arr summary.unfinishedRequirementKeys),
                ("axisOutcomes", Json.arr (summary.axisOutcomes.map offSiteAxisOutcomeJson)),
                ("path", Json.arr offSitePathSteps)
              ])
              match unresolvedByTarget.get? edge.target with
              | none =>
                  unresolvedOrder := unresolvedOrder.push edge.target
                  unresolvedByTarget := unresolvedByTarget.insert edge.target (summary.primary.info.priority, rowJson)
              | some (prevPrio, _) =>
                  if summary.primary.info.priority > prevPrio then
                    unresolvedByTarget := unresolvedByTarget.insert edge.target (summary.primary.info.priority, rowJson)
        | some targetRow =>
            if !visited.contains edge.target then
              let nextPathNames := pathNames.push edge.target
              visited := visited.insert edge.target
              pathToNode := pathToNode.insert edge.target nextPathSteps
              ancestors := ancestors.push (targetRow, nextPathNames, nextPathSteps)
              queue := queue.push (edge.target, nextPathNames, nextPathSteps)
  let unresolved : Array Json := unresolvedOrder.filterMap fun target =>
    (unresolvedByTarget.get? target).map (·.2)
  -- Also catch non-tree cycles inside the reachable subgraph via SCCs, emitting
  -- a complete rooted path from `rootLabel` through the shortest entry into the SCC
  -- and closing the cycle back to that entry.
  let reachableLabels : List Name := rootLabel :: ancestors.toList.map (·.1.label)
  let sccs := Lean.SCC.scc reachableLabels fun label =>
    match index.nodesByLabel.get? label >>= index.nodeMetadata? with
    | none => []
    | some node => (mergedAuthoredUses node).toList.map (·.target) |>.filter visited.contains
  for comp in sccs do
    if comp.length > 1 then
      let compSet : NameSet := comp.foldl (fun acc name => acc.insert name) {}
      let alreadyCovered := recordedCycleEdges.any fun (u, v) => compSet.contains u && compSet.contains v
      if !alreadyCovered then
        let entry? := comp.foldl (init := none) fun best? candidate =>
          match best? with
          | none => some candidate
          | some best =>
              if (pathToNode.getD candidate #[]).size < (pathToNode.getD best #[]).size then
                some candidate
              else
                some best
        if let some entry := entry? then
          if let some (closingFrom, closingEdge, cycleSteps) := shortestSccCycle? index compSet entry then
            let cycleKey := s!"{Informal.PreviewManifest.labelString closingFrom}->{Informal.PreviewManifest.labelString entry}"
            if !seenCycles.contains cycleKey then
              seenCycles := seenCycles.insert cycleKey
              recordedCycleEdges := recordedCycleEdges.push (closingFrom, entry)
              let prefixSteps := pathToNode.getD entry #[]
              cycles := cycles.push <| Json.mkObj [
                ("from", nameJson closingFrom),
                ("to", nameJson entry),
                ("axes", stringArrayJson closingEdge.axes),
                ("path", Json.arr (prefixSteps ++ cycleSteps))
              ]
  let mut openProse : Array Json := #[]
  let mut actionableNative : Array Json := #[]
  let mut blockedNative : Array Json := #[]
  let mut completeNative : Array Json := #[]
  let mut uncapturedPrereqs : Array Json := #[]
  let mut nextActions : Array Json := #[]
  let mut seenFailedSelectionActions : Std.HashSet String := {}
  for (row, pathNames, pathSteps) in ancestors do
    let some node := index.nodeMetadata? row | continue
    let entry := index.primaryEntry? row
    let labelStr := Informal.PreviewManifest.labelString row.label
    let state := nodeAssessmentState row.assessment
    let summaryFields := ancestorSummaryFields node pathNames
    match row.assessment with
    | none =>
        uncapturedPrereqs := uncapturedPrereqs.push (Json.mkObj summaryFields)
    | some assessment =>
        if state == "prose-only" then
          let openPrereqs := directOpenPrerequisites index row node
          let ready := openPrereqs.isEmpty
          let openPrereqLabels := openPrereqs.filterMap (jsonField? · "label")
          openProse := openProse.push <| Json.mkObj (summaryFields ++ [
            ("prUrl", optionStringJson node.prUrl),
            ("issueUrl", optionStringJson node.issueUrl),
            ("issueNumber", optionNatJson (entry.bind (·.issueNumber))),
            ("readyForFormalization", Json.bool ready),
            ("openPrerequisiteLabels", Json.arr openPrereqLabels)
          ])
          if ready then
            nextActions := nextActions.push <| Json.mkObj [
              ("kind", Json.str "formalize-prose"),
              ("label", nameJson row.label),
              ("reason", Json.str "authored prose prerequisite has no Lean realization and its own prerequisites are complete"),
              ("path", Json.arr pathSteps)
            ]
        else if state == "complete" then
          completeNative := completeNative.push <| Json.mkObj (summaryFields ++ [
            ("proseCorrespondence", compactProseCorrespondenceJson manifestClassifications assessment)
          ])
        else
          let blockers := extractAssessmentBlockers manifest index row (some assessment)
          let localGaps := blockers.localGaps
          let inheritedBlockers := blockers.inheritedBlockers
          let failingRequirementCount := ((jsonArrayField? localGaps "failingRequirements").map (·.size)).getD 0
          let action? := if state == "native-actionable" then nativeActionFor? assessment localGaps false else none
          if let some (nextStep, actionKind, actionReason) := action? then
            let incompleteExternalCheckCount := ((jsonArrayField? localGaps "incompleteExternalChecks").map (·.size)).getD 0
            let declNames := (compactDeclarationsJson manifest labelStr).filterMap (jsonField? · "name")
            actionableNative := actionableNative.push <| Json.mkObj (summaryFields ++ [
              ("nextStep", Json.str nextStep),
              ("actionKind", Json.str actionKind),
              ("declarationNames", Json.arr declNames),
              ("failingRequirementCount", Json.num failingRequirementCount),
              ("incompleteExternalCheckCount", Json.num incompleteExternalCheckCount)
            ])
            nextActions := nextActions.push <| Json.mkObj [
              ("kind", Json.str actionKind),
              ("label", nameJson row.label),
              ("nextStep", Json.str nextStep),
              ("reason", Json.str actionReason),
              ("path", Json.arr pathSteps)
            ]
          else
            let failedUseCount := blockers.failedUses.size
            let unfinishedUseCount := ((jsonArrayField? inheritedBlockers "unfinishedSelectedUses").map (·.size)).getD 0
            let blockedByCount := ((jsonArrayField? inheritedBlockers "blockedByRequirements").map (·.size)).getD 0
            blockedNative := blockedNative.push <| Json.mkObj (summaryFields ++ [
              ("locallyComplete", Json.bool assessment.nativeLocallyComplete),
              ("failedUseCount", Json.num failedUseCount),
              ("unfinishedUseCount", Json.num unfinishedUseCount),
              ("failingRequirementCount", Json.num failingRequirementCount),
              ("blockedByCount", Json.num blockedByCount)
            ])
          let (selActions, nextSeen) := failedSelectionActions node row.label
            blockers.failedUses pathSteps false seenFailedSelectionActions
          seenFailedSelectionActions := nextSeen
          nextActions := nextActions ++ selActions
  for item in unresolved do
    if jsonStringField? item "reason" == some "missing-target" then
      nextActions := nextActions.push <| Json.mkObj [
        ("kind", Json.str "resolve-missing-target"),
        ("label", (jsonField? item "label").getD Json.null),
        ("reason", Json.str "captured dependency selection reported missing-target for this authored dependency"),
        ("path", (jsonField? item "path").getD (Json.arr #[]))
      ]
  let rootLabelStr := Informal.PreviewManifest.labelString rootLabel
  let rootBlockers := extractAssessmentBlockers manifest index rootRow rootRow.assessment
  let rootLocalGaps := rootBlockers.localGaps
  let rootInheritedBlockers := rootBlockers.inheritedBlockers
  let rootState := nodeAssessmentState rootRow.assessment
  let rootAction? :=
    if rootState == "native-actionable" then rootRow.assessment.bind (nativeActionFor? · rootLocalGaps true)
    else none
  if let some (nextStep, actionKind, actionReason) := rootAction? then
    nextActions := nextActions.push <| Json.mkObj [
      ("kind", Json.str actionKind),
      ("label", nameJson rootLabel),
      ("nextStep", Json.str nextStep),
      ("reason", Json.str actionReason),
      ("path", Json.arr #[])
    ]
  else if rootState == "prose-only" && openProse.isEmpty && actionableNative.isEmpty &&
      blockedNative.isEmpty &&
      unresolved.all (fun item => jsonStringField? item "reason" == some "off-site-complete") &&
      uncapturedPrereqs.isEmpty && cycles.isEmpty then
    nextActions := nextActions.push <| Json.mkObj [
      ("kind", Json.str "formalize-prose"),
      ("label", nameJson rootLabel),
      ("reason", Json.str "target is prose-only with all authored prerequisites natively complete"),
      ("path", Json.arr #[])
    ]
  let (rootSelActions, _) := failedSelectionActions rootNode rootLabel
    rootBlockers.failedUses #[] true seenFailedSelectionActions
  nextActions := nextActions ++ rootSelActions
  let rootSourceLocation := match rootEntry with
    | some resource => toJson resource.sourceLocation
    | none => Json.null
  let targetJson := Json.mkObj (nodeSummaryFields rootNode rootEntry ++ [
    ("sourceLocation", rootSourceLocation),
    ("assessment", compactAssessmentJson manifestClassifications rootRow.assessment),
    ("declarations", Json.arr (compactDeclarationsJson manifest rootLabelStr)),
    ("localGaps", rootLocalGaps),
    ("inheritedBlockers", rootInheritedBlockers)
  ])
  return responseJson [
    ("label", nameJson rootLabel),
    ("asOf", Json.str (if rootRow.assessment.isSome then "captured-build" else "uncaptured")),
    ("target", targetJson),
    ("counts", Json.mkObj [
      ("ancestors", Json.num ancestors.size),
      ("openProsePrerequisites", Json.num openProse.size),
      ("actionableNativePrerequisites", Json.num actionableNative.size),
      ("blockedNativePrerequisites", Json.num blockedNative.size),
      ("completeNativeDependencies", Json.num completeNative.size),
      ("unresolvedPrerequisites", Json.num unresolved.size),
      ("uncapturedPrerequisites", Json.num uncapturedPrereqs.size),
      ("cycles", Json.num cycles.size),
      ("nextActions", Json.num nextActions.size)
    ]),
    ("openProsePrerequisites", Json.arr openProse),
    ("actionableNativePrerequisites", Json.arr actionableNative),
    ("blockedNativePrerequisites", Json.arr blockedNative),
    ("completeNativeDependencies", Json.arr completeNative),
    ("unresolvedPrerequisites", Json.arr unresolved),
    ("uncapturedPrerequisites", Json.arr uncapturedPrereqs),
    ("cycles", Json.arr cycles),
    ("nextActions", Json.arr nextActions)
  ]

end VersoBlueprint.Vbp.Internal
