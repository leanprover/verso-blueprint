/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import VersoBlueprint.HtmlRoutes
import VersoBlueprint.Vbp.Common
import VersoBlueprint.Vbp.Frontier

namespace VersoBlueprint.Vbp

open Lean
open System
open Internal

private def nodeSummaries (manifest : ManifestFile)
    (includeNode : NodeRow → NodeOccurrenceMetadata → Option Entry → Bool := fun _ _ _ => true) : Array Json :=
  let index := manifest.index
  manifest.nodes.filterMap fun row => do
    let node ← index.nodeMetadata? row
    let entry := index.primaryEntry? row
    guard (includeNode row node entry)
    return Json.mkObj (compactNodeSummaryFields node entry)

private def nodeGroupJson (manifest : ManifestFile) (node : NodeOccurrenceMetadata) : Json :=
  ((manifest.index.groupForNode? node).map groupRelationJson).getD Json.null

private def entryDetailFields
    (entry : Entry)
    (group? : Option GroupRelation := none) : List (String × Json) := [
    ("key", Json.str entry.key),
    ("targetKind", toJson entry.targetKind),
    ("label", nameJson entry.label),
    ("authoredLabel", Json.str entry.authoredLabel),
    ("facet", toJson entry.facet),
    ("kind", toJson entry.kind),
    ("title", Json.str entry.title),
    ("displayCaption", optionStringJson entry.displayCaption),
    ("displayLabel", optionStringJson entry.displayLabel),
    ("href", optionStringJson entry.href),
    ("parent", optionNameJson entry.parent),
    ("parentTitle", optionStringJson entry.parentTitle),
    ("statementUses", Json.arr (entry.statementUses.map useRefJson)),
    ("proofUses", Json.arr (entry.proofUses.map useRefJson)),
    ("leanCodePreviewKeys", stringArrayJson entry.leanCodePreviewKeys),
    ("codeData", toJson entry.codeData),
    ("uses", Json.arr (entry.uses.map relatedEntryJson)),
    ("usedBy", Json.arr (entry.usedBy.map relatedEntryJson)),
    ("group", group?.map groupRelationJson |>.getD Json.null),
    ("owner", optionNameJson entry.owner),
    ("ownerDisplayName", optionStringJson entry.ownerDisplayName),
    ("tags", stringArrayJson entry.tags),
    ("priority", optionStringJson entry.priority),
    ("effort", optionStringJson entry.effort),
    ("prUrl", optionStringJson entry.prUrl),
    ("issueUrl", optionStringJson entry.issueUrl),
    ("issueNumber", optionNatJson entry.issueNumber)
  ]

private def entryResponseJson (manifest : ManifestFile) (entry : Entry) : Json :=
  let proof? := (manifest.findBlockEntriesByLabel entry.authoredLabel).find?
    (·.facet == .proof)
  responseJson <| entryDetailFields entry (manifest.groupForEntry? entry) ++ [
    ("proof", proof?.map (fun proof => Json.mkObj (entryDetailFields proof)) |>.getD Json.null)
  ]

private def bodylessResponseJson (manifest : ManifestFile) (node : NodeOccurrenceMetadata) : Json :=
  responseJson <| nodeSummaryFields node none ++ [
    ("targetKind", Json.null),
    ("displayCaption", Json.null),
    ("displayLabel", Json.null),
    ("statementUses", Json.arr (node.statementUses.map useRefJson)),
    ("proofUses", Json.arr (node.proofUses.map useRefJson)),
    ("codeData", Json.null),
    ("uses", Json.arr (node.uses.map relatedEntryJson)),
    ("usedBy", Json.arr (node.usedBy.map relatedEntryJson)),
    ("group", nodeGroupJson manifest node),
    ("proof", Json.null)
  ]

/-- Read captured checks and node assessment alongside the per-facet declaration
inventory observed at registration. -/
private def nodeStatusJson (manifest : ManifestFile) (row : NodeRow)
    (actionableStage? : Option String) : Json := Id.run do
  let facets := manifest.findQueryableEntriesByLabel (Informal.PreviewManifest.labelString row.label)
  let assessment? := row.assessment
  let mut declarations : Array Json := #[]
  let mut nativeDeclarations : Array Json := #[]
  for facet in facets do
    let code := facet.codeData.getD {}
    for decl in code.externalDecls do
      let status := decl.observedStatus.map Informal.Data.ProvedStatus.reportJson |>.getD
        (Json.mkObj [("verdict", Json.str "awaiting-capture")])
      declarations := declarations.push <| Json.mkObj [
        ("name", nameJson decl.canonical), ("facet", toJson facet.facet),
        ("association", Json.str "external"), ("kind", toJson decl.kind),
        ("sourceSnapshotStatus", status)]
    for (name, status) in code.externalChecks do
      nativeDeclarations := nativeDeclarations.push <| Json.mkObj [
        ("name", nameJson name), ("facet", toJson facet.facet),
        ("status", status.map Informal.Data.ProvedStatus.reportJson |>.getD
          (Json.mkObj [("verdict", Json.str "unavailable")]))]
    for decl in code.literateDeclarations.declarations do
      declarations := declarations.push <| Json.mkObj [
        ("name", nameJson decl.name), ("facet", toJson facet.facet),
        ("association", Json.str "inline"),
        ("sourceSnapshotStatus", decl.provedStatus.reportJson)]
  let sourceDiagnostics := manifest.frontier.sourceDiagnostics.filterMap fun entry =>
    if entry.node == row.label then some (toJson entry.diagnostic) else none
  let validation := Json.mkObj <| assessmentFields (manifest.realizationIndex.node row.label) row actionableStage? ++
    (if assessment?.isSome then [
      ("sourceDiagnostics", Json.arr sourceDiagnostics),
      ("externalDeclarationChecks", Json.arr nativeDeclarations)]
     else [])
  return responseJson [
    ("label", nameJson row.label),
    ("asOf", Json.str (if assessment?.isSome then "captured-build" else "uncaptured")),
    ("validation", validation),
    ("sourceDeclarationSnapshots", Json.arr declarations)]

private def statsJson (manifest : ManifestFile) : Json :=
  let index := manifest.index
  let entries := manifest.nodes.filterMap index.nodeMetadata?
  let census := siteCensus manifest index
  let byKind := entries.foldl (fun counts entry => incrementCount counts (kindString entry.kind)) {}
  let byOwner := entries.foldl
    (fun counts entry => entry.ownerDisplayName.map (incrementCount counts ·) |>.getD counts)
    {}
  let byTag := entries.foldl
    (fun counts entry => entry.tags.foldl incrementCount counts)
    {}
  responseJson [
    ("statements", Json.num entries.size),
    ("capturedNodeCount", Json.num census.capturedNodeCount),
    ("uncapturedNodeCount", Json.num census.uncapturedNodeCount),
    ("actionableCount", Json.num census.actionableCount),
    ("proseOnlyCount", Json.num census.proseOnlyCount),
    ("readyProseCount", Json.num census.readyProseCount),
    ("unresolvedReferenceCount", Json.num census.unresolvedReferenceCount),
    ("failedSelectionCount", Json.num census.failedSelectionCount),
    ("failedNativeSelectionCount", Json.num census.failedNativeSelectionCount),
    ("failedSelectionsByCode", countsJson census.failedSelectionsByCode),
    ("sourceDiagnosticCount", Json.num census.sourceDiagnosticCount),
    ("byCompletionState", countsJson census.byCompletionState),
    ("byNativeState", countsJson census.byNativeState),
    ("completion", toJson manifest.completion),
    ("byKind", countsJson byKind),
    ("byOwner", countsJson byOwner),
    ("byTag", countsJson byTag)
  ]

/-- Typed failure when a node-scoped query addresses a label absent from the manifest. -/
structure MissingLabel where
  label : String
deriving Repr, BEq

/-- Canonical structured JSON response for a missing label. -/
def MissingLabel.toJson (missing : MissingLabel) : Json :=
  responseJson [
    ("error", Json.str "unknown-label"),
    ("label", Json.str missing.label)
  ]

private def withNode (manifest : ManifestFile) (label : String)
    (mkJson : NodeRow → NodeOccurrenceMetadata → Option Entry → Json) :
    Except MissingLabel Json :=
  let index := manifest.index
  match (do
    let row ← index.findNodeRow? label
    let node ← index.nodeMetadata? row
    return mkJson row node (index.primaryEntry? row)) with
  | some json => .ok json
  | none => .error { label }

private structure LabelFilter where
  completionState? : Option String := none
  nativeState? : Option String := none
  owner? : Option String := none
  tags : Array String := #[]
  kind? : Option String := none

private def parseFilterValue (option raw : String) : Except String String :=
  let value := raw.trimAscii.toString
  if value.isEmpty then
    .error s!"empty value after {option}"
  else if value.startsWith "-" then
    .error s!"expected a value after {option}, got option '{raw}'"
  else
    .ok value

private partial def parseLabelFilter : List String → LabelFilter → Except String LabelFilter
  | [], filter => .ok filter
  | "--state" :: _, _ =>
      .error "labels --state is ambiguous. Use --completion for requested work or --native-state for Lean checks."
  | option@"--completion" :: args, filter | option@"--native-state" :: args, filter => do
      let native := option == "--native-state"
      let selected := if native then filter.nativeState? else filter.completionState?
      if selected.isSome then throw s!"duplicate {option} option"
      let raw :: rest := args | throw s!"missing value after {option}"
      let state ← parseFilterValue option raw
      let states := if native then validNativeStates else validCompletionStates
      unless states.contains state do
        throw s!"unknown {option} value '{state}', expected one of {String.intercalate ", " states}"
      let next := if native then { filter with nativeState? := some state } else { filter with completionState? := some state }
      parseLabelFilter rest next
  | "--owner" :: raw :: rest, filter => do
      if filter.owner?.isSome then
        .error "duplicate --owner option"
      else
        let owner ← parseFilterValue "--owner" raw
        parseLabelFilter rest { filter with owner? := some owner }
  | "--owner" :: [], _ => .error "missing value after --owner"
  | "--tag" :: raw :: rest, filter => do
      let tag ← parseFilterValue "--tag" raw
      parseLabelFilter rest { filter with tags := filter.tags.push tag }
  | "--tag" :: [], _ => .error "missing value after --tag"
  | "--kind" :: raw :: rest, filter => do
      if filter.kind?.isSome then
        .error "duplicate --kind option"
      else
        let kind := (← parseFilterValue "--kind" raw).toLower
        if validNodeKinds.contains kind then
          parseLabelFilter rest { filter with kind? := some kind }
        else
          .error s!"unknown --kind value '{raw}'; expected one of {String.intercalate ", " validNodeKinds}"
  | "--kind" :: [], _ => .error "missing value after --kind"
  | arg :: _, _ => .error s!"unknown labels option '{arg}'"

private def LabelFilter.matches (filter : LabelFilter) (row : NodeRow)
    (node : NodeOccurrenceMetadata) (actionableStage? : Option String) : Bool :=
  filter.completionState?.all (fun state => completionState row == state) &&
  filter.nativeState?.all (fun state => nativeState row.assessment actionableStage? == state) &&
  filter.owner?.all (fun owner =>
    node.ownerDisplayName == some owner ||
      node.owner.any (fun n => Informal.PreviewManifest.labelString n == owner)) &&
  filter.tags.all (fun tag => node.tags.contains tag) &&
  filter.kind?.all (fun kind => kindString node.kind == kind)

private def parseOutstandingPage (args : List String) : Except String (Nat × Nat) := do
  let rec parse (offset limit : Option Nat) : List String → Except String (Nat × Nat)
    | [] => return (offset.getD 0, limit.getD 50)
    | option :: rest => do
      unless option == "--offset" || option == "--limit" do
        throw s!"unknown outstanding option '{option}'"
      let raw :: args := rest | throw s!"missing value after {option}"
      let some n := raw.toNat? | throw s!"expected a natural number after {option}"
      if option == "--offset" then
        if offset.isSome then throw "duplicate --offset option"
        parse (some n) limit args
      else
        if limit.isSome then throw "duplicate --limit option"
        if n == 0 then throw "--limit must be positive"
        parse offset (some n) args
  parse none none args

private def outstandingResponse (manifest : ManifestFile) (offset limit : Nat) : Json :=
  let counts := manifest.completion.map (·.blueprint)
  let total := counts.map fun c => c.total - c.satisfied
  let entries := outstandingPage manifest none offset limit
  let next := offset + entries.size
  responseJson [
    ("scope", Json.str "blueprint"),
    ("asOf", Json.str (if counts.isSome then "captured-build" else "uncaptured")),
    ("completion", toJson counts), ("outstandingCount", toJson total),
    ("offset", toJson offset), ("nextOffset", if total.any (next < ·) then toJson next else Json.null),
    ("outstanding", Json.arr entries)]

private partial def parseProseBacklogOptions :
    List String → ProseBacklogOptions → Except String ProseBacklogOptions
  | [], opts => .ok opts
  | "--ready-only" :: rest, opts =>
      if opts.readyOnly then
        .error "duplicate --ready-only option"
      else
        parseProseBacklogOptions rest { opts with readyOnly := true }
  | "--full" :: rest, opts =>
      if opts.full then
        .error "duplicate --full option"
      else
        parseProseBacklogOptions rest { opts with full := true }
  | arg :: _, _ => .error s!"unknown prose-backlog option '{arg}'"

/-- A validated query of the semantic manifest. -/
structure QueryPlan where
  run : ManifestFile → Except MissingLabel Json

private structure QuerySelector where
  name : String
  usage : String
  valueOptions : List String := []
  parse : List String → Except String QueryPlan

private def QuerySelector.noArg
    (name : String) (run : ManifestFile → Json) : QuerySelector := {
  name
  usage := name
  parse := fun
    | [] => .ok { run := fun manifest => .ok (run manifest) }
    | _ => .error s!"invalid arguments for query selector '{name}'; expected '{name}'"
}

private def QuerySelector.oneArg
    (name argumentName : String) (run : String → ManifestFile → Except MissingLabel Json) :
    QuerySelector :=
  let usage := s!"{name} <{argumentName}>"
  {
    name
    usage
    parse := fun
      | [argument] => .ok { run := run argument }
      | _ => .error s!"invalid arguments for query selector '{name}'; expected '{usage}'"
  }

private def QuerySelector.oneNode
    (name : String)
    (run : ManifestFile → NodeRow → NodeOccurrenceMetadata → Option Entry → Json) :
    QuerySelector :=
  QuerySelector.oneArg name "label" fun label manifest =>
    withNode manifest label (run manifest)

/-- Reader metadata stays the same in compact and full responses. -/
private def documentJson (bodies : Informal.RealizationDocuments.Index) (full : Bool)
    (doc : Informal.RealizationDocuments.Selection) : Json := Id.run do
  let result := toJson doc
  let some digest := doc.digest | return result
  let text := bodies[digest]!
  let result := result.setObjVal! "byteCount" (toJson text.utf8ByteSize)
  return if full then result.setObjVal! "text" (.str text) else result

/-- Add language choices and expand the selected documents for this query. -/
private def realizationsJson (manifest : ManifestFile) (node : Informal.RealizationDisplay.Node)
    (full : Bool) : Json :=
  let bodies := manifest.realizationDocumentIndex
  let rows := node.realizations.map fun r =>
    (toJson { r with documents := #[] }).setObjVal! "documents" (.arr (r.documents.map (documentJson bodies full)))
  let result := (toJson { node with realizations := #[] }).setObjVal! "realizations" (.arr rows)
  result.setObjVal! "views" (toJson node.views)

private def parseOptionalFullFlag (name : String) : List String → Except String Bool
  | [] => .ok false
  | ["--full"] => .ok true
  | _ => .error s!"invalid arguments for query selector '{name}'; expected '{name} [--full]'"

/-- Both selectors accept one exact label. Register the separator as consuming
the following argument so the global site parser leaves even `--site` alone. -/
private def QuerySelector.oneNodeWithFull (name : String)
    (run : ManifestFile → NodeRow → NodeOccurrenceMetadata → Option Entry → Bool → Json) :
    QuerySelector :=
  let usage := s!"{name} <label> [--full]"
  let invalid := s!"invalid arguments for query selector '{name}'; expected '{usage}'"
  let plan (label : String) (full : Bool) : Except String QueryPlan :=
    .ok { run := fun manifest =>
      withNode manifest label fun row node entry => run manifest row node entry full }
  let plain (label : String) (full : Bool) :=
    if label.startsWith "--" then .error (invalid ++ " (use '--' before labels starting with '--')")
    else plan label full
  { name, usage, valueOptions := ["--"]
    parse := fun
      | ["--", label] => plan label false
      | ["--full", "--", label] | ["--", label, "--full"] => plan label true
      | [label] => plain label false
      | [label, "--full"] | ["--full", label] => plain label true
      | _ => .error invalid }

private def QuerySelector.custom
    (name usage : String) (valueOptions : List String := [])
    (parse : List String → Except String QueryPlan) : QuerySelector :=
  { name, usage, valueOptions, parse }

private def querySelectors : List QuerySelector := [
  QuerySelector.custom "labels"
    "labels [--completion <state>] [--native-state <state>] [--owner <owner>] [--tag <tag>] [--kind <kind>]"
    ["--completion", "--native-state", "--owner", "--tag", "--kind"]
    fun args => do
      let filter ← parseLabelFilter args {}
      return {
        run := fun manifest =>
          let stageMap := if filter.nativeState?.isSome then manifest.frontier.actionableStageMap else {}
          .ok <| responseJson [
            ("labels", Json.arr (nodeSummaries manifest fun row node _ =>
              filter.matches row node (stageMap.get? row.label)))
          ]
      },
  QuerySelector.oneNode "node" fun manifest _ node entry =>
    match entry with
    | some resource => entryResponseJson manifest resource
    | none => bodylessResponseJson manifest node,
  QuerySelector.oneNode "node-compact" fun manifest row node entry =>
    nodeCompactJson manifest row node entry,
  QuerySelector.oneNode "status" fun manifest row _ _ =>
    nodeStatusJson manifest row (manifest.frontier.actionableStageMap.get? row.label),
  QuerySelector.oneNodeWithFull "frontier" fun manifest row node entry full =>
    frontierJson manifest row node entry (full := full),
  QuerySelector.custom "outstanding" "outstanding [--offset <n>] [--limit <n>]" ["--offset", "--limit"]
    fun args => do
      let (offset, limit) ← parseOutstandingPage args
      return { run := fun manifest => .ok (outstandingResponse manifest offset limit) },
  -- The records a card's realizations section, popups and link pages render.
  QuerySelector.oneNodeWithFull "realizations" fun manifest row _ _ full =>
    responseJson [
      ("label", nameJson row.label),
      ("asOf", Json.str (if row.assessment.isSome then "captured-build" else "uncaptured")),
      ("realizations", realizationsJson manifest (manifest.realizationIndex.node row.label) full)
    ],
  -- Selected work and facet-level popup details are independent projections.
  QuerySelector.oneNode "why-not-complete" fun manifest row node _ =>
    let stage := manifest.frontier.actionableStageMap.get? row.label
    responseJson [
      ("label", nameJson row.label),
      ("tags", stringArrayJson node.tags),
      ("validation", Json.mkObj (progressFields row stage)),
      ("asOf", Json.str (if row.assessment.isSome then "captured-build" else "uncaptured")),
      ("scope", Json.str "node"),
      ("outstanding", Json.arr (outstandingPage manifest (some row.label) 0
        (row.completion.map (·.total) |>.getD 0))),
      ("explanations", toJson (manifest.realizationIndex.node row.label).explanations)
    ],
  QuerySelector.oneNode "uses" fun _ row node _ =>
    responseJson [
      ("label", nameJson row.label),
      ("statementUses", Json.arr (node.statementUses.map useRefJson)),
      ("proofUses", Json.arr (node.proofUses.map useRefJson)),
      ("uses", Json.arr (node.uses.map relatedEntryJson))
    ],
  QuerySelector.oneNode "used-by" fun _ row node _ =>
    responseJson [
      ("label", nameJson row.label),
      ("usedBy", Json.arr (node.usedBy.map relatedEntryJson))
    ],
  QuerySelector.oneNode "group" fun manifest row node _ =>
    responseJson [
      ("label", nameJson row.label),
      ("group", nodeGroupJson manifest node)
    ],
  QuerySelector.noArg "owners" fun manifest =>
    responseJson [("owners", stringArrayJson manifest.ownerValues)],
  QuerySelector.noArg "tags" fun manifest =>
    responseJson [("tags", stringArrayJson manifest.tagValues)],
  QuerySelector.noArg "work-queue" fun manifest =>
    let stageMap := manifest.frontier.actionableStageMap
    let index := manifest.index
    let entries := manifest.nodes.filterMap fun row => do
      let (assessment, nextStep) ← workQueueAssessment? stageMap row
      let node ← index.nodeMetadata? row
      let (statementStatus, proofStatus) := Informal.Graph.statusesForAssessment assessment (some nextStep)
      return Json.mkObj <| compactNodeSummaryFields node (index.primaryEntry? row) ++ [
        ("nextStep", Json.str nextStep),
        ("statementStatus", Json.str statementStatus.toText),
        ("proofStatus", Json.str proofStatus.toText)]
    responseJson [("entries", Json.arr entries)],
  QuerySelector.custom "prose-backlog"
    "prose-backlog [--ready-only] [--full]"
    []
    fun args => do
      let opts ← parseProseBacklogOptions args {}
      return { run := fun manifest => .ok (proseBacklogJson manifest opts) },
  QuerySelector.custom "diagnostics" "diagnostics [--full]" [] fun args => do
    let full ← parseOptionalFullFlag "diagnostics" args
    return { run := fun manifest => .ok (diagnosticsJson manifest (full := full)) },
  QuerySelector.noArg "metadata" fun manifest =>
    responseJson [
      ("entries", Json.arr (nodeSummaries manifest fun _ node _ => node.hasTriageMetadata))
    ],
  QuerySelector.oneArg "search" "text" fun text manifest =>
    .ok <| responseJson [
      ("query", Json.str text),
      ("labels", Json.arr (nodeSummaries manifest fun _ node _ => node.matchesText text))
    ],
  QuerySelector.oneArg "code" "decl" fun decl manifest =>
    .ok <| responseJson [
      ("query", Json.str decl),
      ("labels", Json.arr (nodeSummaries manifest fun _ node entry =>
        entry.any (·.matchesCode decl) || (manifest.findBlockEntriesByLabel node.authoredLabel).any
          (·.matchesCode decl)))
    ],
  QuerySelector.noArg "stats" statsJson
]

def querySelectorLines : List String :=
  "selectors" :: querySelectors.map (·.usage)

def querySelectorsJson : Json :=
  responseJson [
    ("selectors", Json.arr (querySelectorLines.toArray.map Json.str))
  ]

private def findQuerySelector? (name : String) : List QuerySelector → Option QuerySelector
  | [] => none
  | selector :: selectors =>
      if selector.name == name then some selector else findQuerySelector? name selectors

def hasQuerySelector (name : String) : Bool :=
  name == "selectors" || (findQuerySelector? name querySelectors).isSome

def querySelectorValueOptions (name : String) : List String :=
  (findQuerySelector? name querySelectors).map (·.valueOptions) |>.getD []

/-- Parse and validate a query before reading any generated data. -/
def parseQueryPlan (args : List String) : Except String (Option QueryPlan) :=
  match args with
  | ["selectors"] => .ok none
  | [] => .error "missing query selector"
  | "selectors" :: _ =>
      .error "invalid arguments for query selector 'selectors'; expected 'selectors'"
  | name :: rest =>
      match findQuerySelector? name querySelectors with
      | some selector => (selector.parse rest).map some
      | none => .error s!"unknown query selector '{name}'"

def readManifestForSite (site : FilePath) : IO ManifestFile := do
  let manifestPath ← manifestPathForSite site
  unless ← manifestPath.pathExists do
    let displayPath ← formatSiteArtifactPath manifestPath
    throw <| IO.userError s!"missing Blueprint manifest at {displayPath}; run `lake exe vbp build` first"
  Informal.PreviewManifest.readFile manifestPath

def readHtmlCacheForSite (site : FilePath) : IO HtmlCacheFile := do
  let htmlCachePath ← htmlCachePathForSite site
  unless ← htmlCachePath.pathExists do
    let displayPath ← formatSiteArtifactPath htmlCachePath
    throw <| IO.userError s!"missing Blueprint HTML cache at {displayPath}; run `lake exe vbp build` first"
  Informal.PreviewManifest.HtmlCache.readFile htmlCachePath

def readPersistedGeneratedData (site : FilePath) : IO PersistedGeneratedData := do
  let manifest ← readManifestForSite site
  let htmlCache ← readHtmlCacheForSite site
  pure { manifest, htmlCache }

private def pushMissingBody
    (index : PreviewArtifactIndex) (errors : Array String) (context key : String) :
    Array String :=
  if index.hasBody key then
    errors
  else
    errors.push s!"missing preview body for {context}: {key}"

private def checkPreviewReference
    (index : PreviewArtifactIndex) (context key : String) (errors : Array String) :
    Array String :=
  if index.resolves key then errors
  else if !index.hasManifestKey key then
    errors.push s!"missing manifest entry for {context}: {key}"
  else
    errors.push s!"preview for {context} has neither a body nor a complete Lean code group: {key}"

private def checkRelatedEntries
    (index : PreviewArtifactIndex) (context : String) (entries : Array RelatedEntry)
    (errors : Array String) : Array String :=
  entries.foldl
    (fun errors entry =>
      match entry.previewKey with
      | none => errors
      | some key =>
        let context := s!"{context} relation {Informal.PreviewManifest.labelString entry.label}"
        checkPreviewReference index context key.value errors)
    errors

private def checkManifestGroupIntegrity
    (manifest : ManifestFile) (errors : Array String) : Array String := Id.run do
  let mut errors := errors
  let mut groupsByLabel : NameMap GroupRelation := {}
  let mut memberGroups : NameMap Name := {}
  for group in manifest.groups do
    if group.label == .anonymous then
      errors := errors.push "manifest group has empty label"
    if group.title.trimAscii.toString.isEmpty then
      errors := errors.push <|
        s!"manifest group {Informal.PreviewManifest.labelString group.label} has empty title"
    if groupsByLabel.contains group.label then
      errors := errors.push
        s!"duplicate manifest group label: {Informal.PreviewManifest.labelString group.label}"
    else
      groupsByLabel := groupsByLabel.insert group.label group
    let mut memberLabels : NameSet := {}
    for member in group.entries do
      if member.label == .anonymous then
        errors := errors.push <|
          s!"manifest group {Informal.PreviewManifest.labelString group.label} " ++
            "has member with empty label"
        continue
      if memberLabels.contains member.label then
        errors := errors.push <|
          s!"duplicate member {Informal.PreviewManifest.labelString member.label} " ++
            s!"in manifest group {Informal.PreviewManifest.labelString group.label}"
      else
        memberLabels := memberLabels.insert member.label
      match memberGroups.get? member.label with
      | some previousGroup =>
          if previousGroup != group.label then
            errors := errors.push <|
              s!"manifest member {Informal.PreviewManifest.labelString member.label} " ++
                s!"belongs to multiple groups: " ++
                s!"{Informal.PreviewManifest.labelString previousGroup} and " ++
                Informal.PreviewManifest.labelString group.label
      | none =>
          memberGroups := memberGroups.insert member.label group.label
  let checkJoin (state : Array String × NameSet) (context : String)
      (label : Name) (parent : Option Name) (parentTitle : Option String) := Id.run do
    let mut errors := state.1
    let matchedMembers := state.2
    if label == .anonymous then
      return (errors.push s!"{context} is missing label", matchedMembers)
    match parent with
    | none =>
        if parentTitle.isSome then
          errors := errors.push s!"{context} has parentTitle without parent"
        if let some group := memberGroups.get? label then
          errors := errors.push <|
            s!"{context} has no parent but is listed in manifest group: " ++
              Informal.PreviewManifest.labelString group
    | some parent =>
        if parent == .anonymous then
          return (errors.push s!"{context} has invalid parent", matchedMembers)
        match groupsByLabel.get? parent with
        | none =>
          errors := errors.push <|
            s!"{context} references missing manifest group: " ++
              Informal.PreviewManifest.labelString parent
        | some group =>
            if parentTitle != some group.title then
              errors := errors.push <|
                s!"{context} has inconsistent parentTitle for manifest group: " ++
                  Informal.PreviewManifest.labelString parent
        match memberGroups.get? label with
        | none =>
            errors := errors.push <|
              s!"{context} is missing from manifest group: " ++
                Informal.PreviewManifest.labelString parent
        | some memberGroup =>
            if memberGroup == parent then
              return (errors, matchedMembers.insert label)
            else
              errors := errors.push <|
                s!"{context} belongs to manifest group " ++
                  s!"{Informal.PreviewManifest.labelString memberGroup} but references " ++
                  Informal.PreviewManifest.labelString parent
    return (errors, matchedMembers)
  let mut joins : Array String × NameSet := (errors, {})
  for entry in manifest.previews do
    if entry.targetKind == .block || entry.targetKind == .externalMarkup then
      joins := checkJoin joins s!"entry {entry.key}" entry.label entry.parent entry.parentTitle
  for row in manifest.nodes do
    if let some node := row.bodyless then
      let label := Informal.PreviewManifest.labelString row.label
      joins := checkJoin joins s!"bodyless node {label}" row.label node.parent node.parentTitle
  errors := joins.1
  let matchedMembers := joins.2
  -- Every member joins to a facet or to the metadata of its bodyless node.
  for group in manifest.groups do
    for member in group.entries do
      unless matchedMembers.contains member.label do
        errors := errors.push <|
          s!"manifest group {Informal.PreviewManifest.labelString group.label} member " ++
            s!"{Informal.PreviewManifest.labelString member.label} has no matching manifest entry"
  return errors

private def duplicateKeyErrors (kind : String) (keys : Array String) : Array String := Id.run do
  let mut seen : Std.HashSet String := {}
  let mut errors := #[]
  for key in keys do
    if seen.contains key then
      errors := errors.push s!"duplicate {kind} key: {key}"
    else
      seen := seen.insert key
  return errors

private def checkDefaultPreviews (index : PreviewArtifactIndex) (entries : Array Entry)
    (errors : Array String) : Array String := Id.run do
  let mut seen : NameSet := {}
  let mut errors := errors
  for entry in entries do
    if !entry.defaultPreview then continue
    let label := Informal.PreviewManifest.labelString entry.label
    if seen.contains entry.label then
      errors := errors.push s!"duplicate default preview for {label}"
    else seen := seen.insert entry.label
    if entry.targetKind != .block && entry.targetKind != .externalMarkup then
      errors := errors.push s!"default preview for {label} is not a node preview"
    errors := checkPreviewReference index s!"default preview of {label}" entry.key errors
  return errors

def checkGeneratedData (data : PersistedGeneratedData) : Array String :=
  let manifest := data.manifest
  let index := Informal.PreviewManifest.PreviewArtifactIndex.ofPersistedFiles data
  -- Membership indexes collapse duplicates; audit the original arrays as well.
  let keyErrors := duplicateKeyErrors "manifest preview" (manifest.previews.map (·.key)) ++
    duplicateKeyErrors "HTML cache" (data.htmlCache.entries.map (·.key))
  let manifestIndex := manifest.index
  -- Only occurrence-specific panel overrides need a record for these previews.
  let cacheErrors := data.htmlCache.entries.foldl (init := keyErrors) fun errors entry =>
    let preview := manifestIndex.findEntry? entry.key
    let typed := preview.any (·.typedBody.isSome)
    let codeOnly := preview.any (·.codeOnlyPreview)
    match entry.html? with
    | some _ =>
      if typed then errors.push s!"typed preview {entry.key} also has an HTML cache body"
      else if codeOnly then errors.push s!"code-only preview {entry.key} also has an HTML cache body"
      else if entry.hasBody then errors else errors.push s!"empty HTML cache body for key {entry.key}"
    | none =>
      if !(typed || codeOnly) then errors.push s!"empty HTML cache body for key {entry.key}"
      else if entry.codeOverrides?.any (!·.isEmpty) then errors
      else errors.push s!"HTML cache record {entry.key} has neither a body nor code overrides"
  let errors := manifest.previews.foldl
    (fun errors entry =>
      let errors :=
        if entry.requiresRenderedBody then
          pushMissingBody index errors s!"entry {entry.key}" entry.key
        else
          errors
      let errors := entry.leanCodePreviewKeys.foldl
        (fun errors key =>
          if key == entry.key then
            errors.push s!"self-referential Lean preview key on {entry.key}"
          else
            let errors :=
              match manifestIndex.findEntry? key with
              | none =>
                errors.push s!"missing manifest entry for Lean preview key {key}"
              | some target =>
                if target.isLeanCodePreview then
                  errors
                else
                  errors.push s!"Lean preview key on {entry.key} does not target a Lean code preview: {key}"
            pushMissingBody index errors s!"Lean preview key on {entry.key}" key)
        errors
      let errors := checkRelatedEntries index s!"uses of {entry.key}" entry.uses errors
      checkRelatedEntries index s!"used-by of {entry.key}" entry.usedBy errors)
    cacheErrors
  let errors := manifest.groups.foldl
    (fun errors group =>
      checkRelatedEntries index
        s!"group {Informal.PreviewManifest.labelString group.label}"
        group.entries errors)
    errors
  let errors := manifest.nodes.foldl (init := errors) fun errors row =>
    match row.bodyless with
    | none => errors
    | some node =>
      let label := Informal.PreviewManifest.labelString row.label
      let errors := checkRelatedEntries index s!"uses of {label}" node.uses errors
      checkRelatedEntries index s!"used-by of {label}" node.usedBy errors
  let errors := checkManifestGroupIntegrity manifest errors
  checkDefaultPreviews index manifest.previews errors

/-- Report known Verso manual pages outside the current section routes. This
audit reads regular index files in the selected HTML tree and leaves the tree
untouched. Artifact-only directories have no Verso cross-reference table. -/
def checkHtmlRoutes (site : FilePath) : IO (Array String) := do
  VersoBlueprint.HtmlRoutes.checkHtmlRoutesInDir (← htmlDirForSite site)



def checkJsonFromErrors (data : PersistedGeneratedData) (errors : Array String) : Json :=
  responseJson [
    ("ok", Json.bool errors.isEmpty),
    ("manifestEntries", Json.num data.manifest.previews.size),
    ("htmlCacheEntries", Json.num data.htmlCache.entries.size),
    ("errors", Json.arr (errors.map Json.str))
  ]

def checkJson (data : PersistedGeneratedData) : Json :=
  checkJsonFromErrors data (checkGeneratedData data)

end VersoBlueprint.Vbp
