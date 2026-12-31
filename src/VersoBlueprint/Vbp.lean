/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoBlueprint.Informal.RealizationDocuments.Store
public import VersoBlueprint.Vbp.Common
public import VersoBlueprint.Vbp.Frontier

public section

namespace VersoBlueprint.Vbp

open Lean
open System
open Internal

private def nodeSummaries (index : ManifestIndex)
    (includeNode : ResolvedNode → Bool := fun _ => true) : Array Json :=
  index.file.nodes.filterMap fun row => do
    let resolved ← index.resolveNode? row
    guard (includeNode resolved)
    return Json.mkObj (compactNodeSummaryFields index resolved)

private def nodeGroupJson (panels : Informal.PreviewManifest.Panels) (label : Name) : Json :=
  ((panels.siblings? label).map groupRelationJson).getD Json.null

private def detailTailFields (node : NodeOccurrenceMetadata) (entry : Option Entry)
    (panels : Informal.PreviewManifest.Panels) (group : Json) : List (String × Json) := [
    ("targetKind", toJson (entry.map (·.targetKind))),
    ("displayCaption", optionStringJson (entry.bind (·.displayCaption))),
    ("displayLabel", optionStringJson (entry.bind (·.displayLabel))),
    ("statementUses", Json.arr (node.statementUses.map useRefJson)),
    ("proofUses", Json.arr (node.proofUses.map useRefJson)),
    ("codeData", toJson (entry.bind (·.codeData))),
    ("uses", Json.arr (panels.uses.map relatedEntryJson)),
    ("usedBy", Json.arr (panels.usedBy.map relatedEntryJson)),
    ("group", group)
  ]

private def nodeDetailFields (index : ManifestIndex) (resolved : ResolvedNode)
    (panels : Informal.PreviewManifest.Panels) (group : Json) :
    List (String × Json) :=
  nodeSummaryFields index resolved ++ detailTailFields resolved.node resolved.entry panels group

private def entryDetailFields (index : ManifestIndex) (entry : Entry)
    (panels : Informal.PreviewManifest.Panels) (group : Json) : List (String × Json) :=
  entrySummaryFields index entry ++
    detailTailFields entry.toNodeOccurrenceMetadata (some entry) panels group

private def nodeResponseJson (index : ManifestIndex) (resolved : ResolvedNode) : Json :=
  let panels := index.panels resolved.row.label
  let proof? := index.blockEntry? resolved.row.label .proof
  let proof := proof?.map fun resource =>
    Json.mkObj (entryDetailFields index resource panels .null)
  responseJson <| nodeDetailFields index resolved panels (nodeGroupJson panels resolved.row.label) ++
    [("proof", proof.getD .null)]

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
        ("name", toJson decl.requestName), ("facet", toJson facet.facet),
        ("association", Json.str "external"), ("kind", toJson (decl.binding?.map (·.kind))),
        ("present", toJson decl.present),
        ("sourceSnapshotStatus", status)]
    for (name, status) in code.externalChecks do
      nativeDeclarations := nativeDeclarations.push <| Json.mkObj [
        ("name", toJson name), ("facet", toJson facet.facet),
        ("status", status.map Informal.Data.ProvedStatus.reportJson |>.getD
          (Json.mkObj [("verdict", Json.str "unavailable")]))]
    for decl in code.literateDeclarations.declarations do
      declarations := declarations.push <| Json.mkObj [
        ("name", toJson decl.name), ("facet", toJson facet.facet),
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

private def statsJson (index : ManifestIndex) : Json :=
  let manifest := index.file
  let census := siteCensus index
  let rollup := census.rollup
  responseJson [
    ("statements", Json.num rollup.total.total),
    ("capturedNodeCount", Json.num census.capturedNodeCount),
    ("uncapturedNodeCount", Json.num census.uncapturedNodeCount),
    ("ready", toJson rollup.ready),
    ("proseOnlyCount", Json.num census.proseOnlyCount),
    ("unresolvedReferenceCount", Json.num census.unresolvedReferenceCount),
    ("failedSelectionCount", Json.num census.failedSelectionCount),
    ("failedNativeSelectionCount", Json.num census.failedNativeSelectionCount),
    ("failedSelectionsByCode", countsJson census.failedSelectionsByCode),
    ("sourceDiagnosticCount", Json.num census.sourceDiagnosticCount),
    ("byCompletionState", countsJson rollup.byCompletionState),
    ("byNativeState", countsJson rollup.byNativeState),
    ("completion", toJson manifest.completion),
    ("byKind", progressCountsMapJson rollup.byKind),
    ("byOwner", nameProgressCountsMapJson rollup.byOwner),
    ("byTag", progressCountsMapJson rollup.byTag)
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

private def withNode (index : ManifestIndex) (label : String)
    (answer : ResolvedNode → α) :
    Except MissingLabel α :=
  match (do
    let row ← index.findNodeRow? label
    let resolved ← index.resolveNode? row
    return answer resolved) with
  | some answer => .ok answer
  | none => .error { label }

private def nodeFilterValueOptions : List String := [
  "--completion", "--native-state", "--owner", "--group", "--tag", "--exclude-tag", "--kind"
]

private def parseFilterValue (option raw : String) : Except String String :=
  let value := raw.trimAscii.toString
  if value.isEmpty then
    .error s!"empty value after {option}"
  else if value.startsWith "-" then
    .error s!"expected a value after {option}, got option '{raw}'"
  else
    .ok value

private partial def parseNodeFilter (selectorName : String) (allowAction : Bool := false) :
    List String → Informal.Progress.NodeFilter → Except String Informal.Progress.NodeFilter
  | [], filter => .ok filter
  | "--state" :: _, _ =>
      .error s!"{selectorName} --state is ambiguous. Use --completion for requested work or --native-state for Lean checks."
  | option@"--completion" :: args, filter | option@"--native-state" :: args, filter => do
      let native := option == "--native-state"
      let selected := if native then filter.nativeState? else filter.completionState?
      if selected.isSome then throw s!"duplicate {option} option"
      let raw :: rest := args | throw s!"missing value after {option}"
      let state := (← parseFilterValue option raw).toLower
      let states := if native then validNativeStates else validCompletionStates
      unless states.contains state do
        throw s!"unknown {option} value '{raw}', expected one of {String.intercalate ", " states}"
      let next := if native then { filter with nativeState? := some state } else { filter with completionState? := some state }
      parseNodeFilter selectorName allowAction rest next
  | "--owner" :: raw :: rest, filter => do
      if filter.owner?.isSome then
        .error "duplicate --owner option"
      else
        let owner ← parseFilterValue "--owner" raw
        parseNodeFilter selectorName allowAction rest { filter with owner? := some owner }
  | "--owner" :: [], _ => .error "missing value after --owner"
  | "--group" :: raw :: rest, filter => do
      if filter.group?.isSome then
        .error "duplicate --group option"
      else
        let group ← parseFilterValue "--group" raw
        parseNodeFilter selectorName allowAction rest { filter with group? := some group }
  | "--group" :: [], _ => .error "missing value after --group"
  | "--tag" :: raw :: rest, filter => do
      let tag := Informal.DirectiveArgParsing.normalizeTag (← parseFilterValue "--tag" raw)
      parseNodeFilter selectorName allowAction rest { filter with tags := filter.tags.push tag }
  | "--tag" :: [], _ => .error "missing value after --tag"
  | "--exclude-tag" :: raw :: rest, filter => do
      let tag := Informal.DirectiveArgParsing.normalizeTag (← parseFilterValue "--exclude-tag" raw)
      parseNodeFilter selectorName allowAction rest { filter with excludeTags := filter.excludeTags.push tag }
  | "--exclude-tag" :: [], _ => .error "missing value after --exclude-tag"
  | "--kind" :: raw :: rest, filter => do
      if filter.kind?.isSome then
        .error "duplicate --kind option"
      else
        let kind := (← parseFilterValue "--kind" raw).toLower
        if validNodeKinds.contains kind then
          parseNodeFilter selectorName allowAction rest { filter with kind? := some kind }
        else
          .error s!"unknown --kind value '{raw}'; expected one of {String.intercalate ", " validNodeKinds}"
  | "--kind" :: [], _ => .error "missing value after --kind"
  | "--action" :: raw :: rest, filter => do
      unless allowAction do
        throw s!"unknown {selectorName} option '--action'"
      if filter.actionKind?.isSome then
        throw "duplicate --action option"
      let value ← parseFilterValue "--action" raw
      match Informal.Progress.ReadyActionKind.parse? value with
      | some kind =>
        parseNodeFilter selectorName allowAction rest { filter with actionKind? := some kind }
      | none =>
        throw s!"unknown --action value '{raw}'; expected one of {String.intercalate ", " Informal.Progress.validReadyActionKinds}"
  | "--action" :: [], _ =>
      if allowAction then .error "missing value after --action"
      else .error s!"unknown {selectorName} option '--action'"
  | arg :: _, _ => .error s!"unknown {selectorName} option '{arg}'"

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
    ("offset", toJson offset), ("nextOffset", if !entries.isEmpty && total.any (next < ·) then toJson next else Json.null),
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

/-- A query's answer from the manifest alone, and what it still needs from the site. -/
private structure Answer where
  /-- The digests of the realization document texts it shows. -/
  digests : Std.HashSet String := {}
  /-- The response, given those texts by digest. -/
  json : Std.HashMap String String → Json

/-- A parsed query. Run many plans against the same `file.index` to share lookups and joins. -/
structure QueryPlan where
  private answer : ManifestIndex → Except String (Except MissingLabel Answer)

/-- A query that the manifest answers. -/
private def QueryPlan.ofManifest (run : ManifestIndex → Except MissingLabel Json) : QueryPlan :=
  { answer := fun index => .ok ((run index).map fun json => { json := fun _ => json }) }

/-- A query whose manifest-backed filter resolution may fail with a user diagnostic. -/
private def QueryPlan.ofManifestChecked (run : ManifestIndex → Except String Json) : QueryPlan :=
  { answer := fun index => (run index).map fun json => .ok { json := fun _ => json } }

/-- Run the plan. `loadDocuments` reads the texts at the given directory entries, by
digest, and is called only if the answer shows some (`RealizationDocuments.readTexts`).
An unknown label is a result. A filter or document-loading failure is an error of `m`. -/
def QueryPlan.run [Monad m] [MonadExceptOf IO.Error m] (plan : QueryPlan) (index : ManifestIndex)
    (loadDocuments : Array Informal.RealizationDocuments.DirectoryEntry → m (Std.HashMap String String) :=
      fun _ => throw <| IO.userError "this query shows realization documents; pass a loader for them") :
    m (Except MissingLabel Json) := do
  match plan.answer index with
  | .error message => throw <| IO.userError message
  | .ok (.error missing) => return .error missing
  | .ok (.ok answer) =>
    if answer.digests.isEmpty then return .ok (answer.json {})
    let texts ← loadDocuments (index.file.realizationDocuments.filter (answer.digests.contains ·.recordKey))
    for digest in answer.digests do
      unless texts.contains digest do
        throw <| IO.userError s!"the site's store has no realization document {digest}"
    return .ok (answer.json texts)

private structure QuerySelector where
  name : String
  usage : String
  valueOptions : List String := []
  parse : List String → Except String QueryPlan

private def QuerySelector.noArg
    (name : String) (run : ManifestIndex → Json) : QuerySelector := {
  name
  usage := name
  parse := fun
    | [] => .ok (.ofManifest fun index => .ok (run index))
    | _ => .error s!"invalid arguments for query selector '{name}'; expected '{name}'"
}

private def QuerySelector.oneArg
    (name argumentName : String) (run : String → ManifestIndex → Except MissingLabel Json) :
    QuerySelector :=
  let usage := s!"{name} <{argumentName}>"
  {
    name
    usage
    parse := fun
      | [argument] => .ok (.ofManifest (run argument))
      | _ => .error s!"invalid arguments for query selector '{name}'; expected '{usage}'"
  }

private def QuerySelector.oneNode
    (name : String)
    (run : ManifestIndex → ResolvedNode → Json) :
    QuerySelector :=
  QuerySelector.oneArg name "label" fun label index =>
    withNode index label (run index)

/-- One selection. Its size comes from the manifest's directory, so that only a response
that shows the text needs it. Both are absent when the selection has no digest. -/
private def documentJson (sizes : Std.HashMap String Nat) (texts : Std.HashMap String String)
    (doc : Informal.RealizationDocuments.Selection) : Json := Id.run do
  let result := toJson doc
  let some digest := doc.digest | return result
  let result := result.setObjVal! "byteCount" (toJson sizes[digest]?)
  return match texts[digest]? with
    | some text => result.setObjVal! "text" (.str text)
    | none => result

/-- A node's realizations with their language choices. A full answer shows the texts of
the selected documents, and a compact one lists them. -/
private def realizationsAnswer (index : ManifestIndex) (row : NodeRow) (full : Bool) : Answer :=
  let node := index.file.realizationIndex.node row.label
  let selected : Std.HashSet String := node.realizations.foldl (init := {}) fun digests r =>
    digests.insertMany (r.documents.filterMap (·.digest))
  let sizes : Std.HashMap String Nat := index.file.realizationDocuments.foldl (init := {}) fun sizes entry =>
    if selected.contains entry.recordKey then sizes.insert entry.recordKey entry.byteCount else sizes
  let nodeJson (texts : Std.HashMap String String) : Json :=
    let rows := node.realizations.map fun r =>
      (toJson { r with documents := #[] }).setObjVal! "documents" (.arr (r.documents.map (documentJson sizes texts)))
    (toJson { node with realizations := #[] }).setObjVal! "realizations" (.arr rows)
      |>.setObjVal! "views" (toJson node.views)
  { digests := if full then selected else {}
    json := fun texts => responseJson [
      ("label", nameJson row.label),
      ("asOf", Json.str (if row.assessment.isSome then "captured-build" else "uncaptured")),
      ("realizations", nodeJson texts)] }

private def parseOptionalFullFlag (name : String) : List String → Except String Bool
  | [] => .ok false
  | ["--full"] => .ok true
  | _ => .error s!"invalid arguments for query selector '{name}'; expected '{name} [--full]'"

/-- Both selectors accept one exact label. Register the separator as consuming
the following argument so the global site parser leaves even `--site` alone. -/
private def QuerySelector.oneNodeWithFull (name : String)
    (answer : ManifestIndex → ResolvedNode → Bool → Answer) :
    QuerySelector :=
  let usage := s!"{name} <label> [--full]"
  let invalid := s!"invalid arguments for query selector '{name}'; expected '{usage}'"
  let plan (label : String) (full : Bool) : Except String QueryPlan :=
    .ok { answer := fun index =>
            .ok (withNode index label fun resolved => answer index resolved full) }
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
    "labels [--completion <state>] [--native-state <state>] [--owner <owner>] [--group <group>] [--tag <tag>] [--exclude-tag <tag>] [--kind <kind>]"
    nodeFilterValueOptions
    fun args => do
      let filter ← parseNodeFilter "labels" (allowAction := false) args {}
      return .ofManifestChecked fun index => do
        let resolvedRows : Array (ResolvedNode × Informal.Progress.Entry) :=
          index.file.nodes.filterMap fun row => do
            let resolved ← index.resolveNode? row
            return (resolved, progressEntryOf index resolved)
        let entriesArr := resolvedRows.map Prod.snd
        let catalog := manifestKnownCatalog index entriesArr
        let resolvedFilter ← filter.resolve catalog "vbp query labels" (siteOnlyOwners := true)
        let actionsByNode :=
          if resolvedFilter.nativeState?.isSome then
            Informal.Progress.readyActionsByNode entriesArr index.file.frontier
          else {}
        let mut labels : Array Json := #[]
        for (resolved, entry) in resolvedRows do
          if entry.matches (actionsByNode.getD entry.label {}) resolvedFilter then
            labels := labels.push (Json.mkObj (compactNodeSummaryFields index resolved))
        return responseJson [("labels", Json.arr labels)],
  QuerySelector.oneNode "node" fun index resolved =>
    nodeResponseJson index resolved,
  QuerySelector.oneNode "node-compact" fun index resolved =>
    nodeCompactJson index resolved,
  QuerySelector.oneNode "status" fun index resolved =>
    nodeStatusJson index.file resolved.row (index.file.frontier.actionableStageMap.get? resolved.row.label),
  QuerySelector.oneNodeWithFull "frontier" fun index resolved full =>
    { json := fun _ => frontierJson index resolved (full := full) },
  QuerySelector.custom "outstanding" "outstanding [--offset <n>] [--limit <n>]" ["--offset", "--limit"]
    fun args => do
      let (offset, limit) ← parseOutstandingPage args
      return .ofManifest fun index => .ok (outstandingResponse index.file offset limit),
  -- The records a card's realizations section, popups and link pages render.
  QuerySelector.oneNodeWithFull "realizations" fun index resolved full =>
    realizationsAnswer index resolved.row full,
  -- Selected work and facet-level popup details are independent projections.
  QuerySelector.oneNode "why-not-complete" fun index resolved =>
    let row := resolved.row
    let node := resolved.node
    let manifest := index.file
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
  QuerySelector.oneNode "uses" fun index resolved =>
    let row := resolved.row
    let node := resolved.node
    let panels := index.panels row.label
    responseJson [
      ("label", nameJson row.label),
      ("statementUses", Json.arr (node.statementUses.map useRefJson)),
      ("proofUses", Json.arr (node.proofUses.map useRefJson)),
      ("uses", Json.arr (panels.uses.map relatedEntryJson))
    ],
  QuerySelector.oneNode "used-by" fun index resolved =>
    let row := resolved.row
    let panels := index.panels row.label
    responseJson [
      ("label", nameJson row.label),
      ("usedBy", Json.arr (panels.usedBy.map relatedEntryJson))
    ],
  QuerySelector.oneNode "group" fun index resolved =>
    let row := resolved.row
    let panels := index.panels row.label
    responseJson [
      ("label", nameJson row.label),
      ("group", nodeGroupJson panels row.label)
    ],
  QuerySelector.noArg "owners" fun index =>
    responseJson [("owners", stringArrayJson index.ownerValues)],
  QuerySelector.noArg "tags" fun index =>
    responseJson [("tags", stringArrayJson index.tagValues)],
  QuerySelector.custom "work-queue"
    "work-queue [--action <kind>] [--completion <state>] [--native-state <state>] [--owner <owner>] [--group <group>] [--tag <tag>] [--exclude-tag <tag>] [--kind <kind>]"
    ("--action" :: nodeFilterValueOptions)
    fun args => do
      let filter ← parseNodeFilter "work-queue" (allowAction := true) args {}
      return .ofManifestChecked fun index => workQueueJson index filter,
  QuerySelector.custom "prose-backlog"
    "prose-backlog [--ready-only] [--full]"
    []
    fun args => do
      let opts ← parseProseBacklogOptions args {}
      return .ofManifest fun index => .ok (proseBacklogJson index opts),
  QuerySelector.custom "diagnostics" "diagnostics [--full]" [] fun args => do
    let full ← parseOptionalFullFlag "diagnostics" args
    return .ofManifest fun index => .ok (diagnosticsJson index (full := full)),
  QuerySelector.noArg "metadata" fun index =>
    responseJson [
      ("entries", Json.arr (nodeSummaries index fun resolved => resolved.node.hasTriageMetadata))
    ],
  QuerySelector.oneArg "search" "text" fun text index =>
    .ok <| responseJson [
      ("query", Json.str text),
      ("labels", Json.arr (nodeSummaries index fun resolved => index.nodeMatchesText resolved text))
    ],
  QuerySelector.oneArg "code" "decl" fun decl index =>
    let matchingBlocks := index.file.previews.foldl (init := ({} : NameSet)) fun labels entry =>
      if entry.isBlock && entry.matchesCode decl then labels.insert entry.label else labels
    .ok <| responseJson [
      ("query", Json.str decl),
      ("labels", Json.arr (nodeSummaries index fun resolved =>
        matchingBlocks.contains resolved.row.label ||
          resolved.entry.any (fun entry => !entry.isBlock && entry.matchesCode decl)))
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

def readManifestIndexForSite (site : FilePath) : IO ManifestIndex := do
  let manifestPath ← manifestPathForSite site
  unless ← manifestPath.pathExists do
    let displayPath ← formatSiteArtifactPath manifestPath
    throw <| IO.userError s!"missing Blueprint manifest at {displayPath}; run `lake exe vbp build` first"
  Informal.PreviewManifest.readIndex manifestPath

def readManifestForSite (site : FilePath) : IO ManifestFile :=
  (·.file) <$> readManifestIndexForSite site

/-- Run one plan on a generated site. To run several, read the manifest once and pass its
index to `QueryPlan.run`. -/
def QueryPlan.runOnSite (plan : QueryPlan) (site : FilePath) : IO (Except MissingLabel Json) := do
  let index ← readManifestIndexForSite site
  let dataDir ← dataDirForSite site
  plan.run index (Informal.RealizationDocuments.readTexts dataDir)

end VersoBlueprint.Vbp
