/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import VersoBlueprint.Util.SHA256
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
    return Json.mkObj (nodeSummaryFields node entry)

private def workQueueItemJson (index : ManifestIndex) (item : WorkQueueItem) : Option Json := do
  let node ← index.nodeMetadata? item.node
  return Json.mkObj <| nodeSummaryFields node (index.primaryEntry? item.node) ++ [
    ("nextStep", Json.str item.nextStep),
    ("statementStatus", Json.str item.statementStatus.toText),
    ("proofStatus", Json.str item.proofStatus.toText)
  ]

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
private def nodeStatusJson (manifest : ManifestFile) (row : NodeRow) : Json := Id.run do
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
  let validation := match assessment? with
    | none => Json.mkObj [("captured", toJson false)]
    | some assessment =>
      let assessmentFields := match toJson assessment with
        | .obj fields => fields.toList
        | _ => []
      Json.mkObj ([("captured", toJson true)] ++ assessmentFields ++
        [("sourceDiagnostics", Json.arr sourceDiagnostics),
         ("externalDeclarationChecks", Json.arr nativeDeclarations)])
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
    ("byState", countsJson census.byState),
    ("byKind", countsJson byKind),
    ("byOwner", countsJson byOwner),
    ("byTag", countsJson byTag)
  ]

private def missingLabelJson (label : String) : Json :=
  responseJson [
    ("error", Json.str "unknown-label"),
    ("label", Json.str label)
  ]

private def withNode (manifest : ManifestFile) (label : String)
    (mkJson : NodeRow → NodeOccurrenceMetadata → Option Entry → Json) : Json :=
  let index := manifest.index
  (do
    let row ← index.findNodeRow? label
    let node ← index.nodeMetadata? row
    return mkJson row node (index.primaryEntry? row)).getD (missingLabelJson label)

private structure LabelFilter where
  state? : Option String := none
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
  | "--state" :: raw :: rest, filter => do
      if filter.state?.isSome then
        .error "duplicate --state option"
      else
        let state ← parseFilterValue "--state" raw
        if validNodeStates.contains state then
          parseLabelFilter rest { filter with state? := some state }
        else
          .error s!"unknown --state value '{state}'; expected one of {String.intercalate ", " validNodeStates}"
  | "--state" :: [], _ => .error "missing value after --state"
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
    (node : NodeOccurrenceMetadata) : Bool :=
  filter.state?.all (fun state => nodeAssessmentState row.assessment == state) &&
  filter.owner?.all (fun owner =>
    node.ownerDisplayName == some owner ||
      node.owner.any (fun n => Informal.PreviewManifest.labelString n == owner)) &&
  filter.tags.all (fun tag => node.tags.contains tag) &&
  filter.kind?.all (fun kind => kindString node.kind == kind)

/-- A validated query of the semantic manifest. -/
structure QueryPlan where
  run : ManifestFile → Json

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
    | [] => .ok { run }
    | _ => .error s!"invalid arguments for query selector '{name}'; expected '{name}'"
}

private def QuerySelector.oneArg
    (name argumentName : String) (run : String → ManifestFile → Json) : QuerySelector :=
  let usage := s!"{name} <{argumentName}>"
  {
    name
    usage
    parse := fun
      | [argument] => .ok { run := run argument }
      | _ => .error s!"invalid arguments for query selector '{name}'; expected '{usage}'"
  }

private def QuerySelector.custom
    (name usage : String) (valueOptions : List String := [])
    (parse : List String → Except String QueryPlan) : QuerySelector :=
  { name, usage, valueOptions, parse }

private def querySelectors : List QuerySelector := [
  QuerySelector.custom "labels"
    "labels [--state <state>] [--owner <owner>] [--tag <tag>] [--kind <kind>]"
    ["--state", "--owner", "--tag", "--kind"]
    fun args => do
      let filter ← parseLabelFilter args {}
      return {
        run := fun manifest =>
          responseJson [
            ("labels", Json.arr (nodeSummaries manifest fun row node _ => filter.matches row node))
          ]
      },
  QuerySelector.oneArg "node" "label" fun label manifest =>
    withNode manifest label fun _ node entry =>
      match entry with
      | some resource => entryResponseJson manifest resource
      | none => bodylessResponseJson manifest node,
  QuerySelector.oneArg "node-compact" "label" fun label manifest =>
    withNode manifest label fun row node entry => nodeCompactJson manifest row node entry,
  QuerySelector.oneArg "status" "label" fun label manifest =>
    withNode manifest label fun row _ _ => nodeStatusJson manifest row,
  QuerySelector.oneArg "frontier" "label" fun label manifest =>
    withNode manifest label fun row node entry => frontierJson manifest row node entry,
  -- The records a card's realizations section, popups and link pages render.
  QuerySelector.oneArg "realizations" "label" fun label manifest =>
    withNode manifest label fun row _ _ =>
      responseJson [
        ("label", nameJson row.label),
        ("asOf", Json.str (if row.assessment.isSome then "captured-build" else "uncaptured")),
        ("realizations", toJson row.realizations)
      ],
  -- The records the page's "Why not complete?" popups render, from the same function.
  QuerySelector.oneArg "why-not-complete" "label" fun label manifest =>
    withNode manifest label fun row _ _ =>
      responseJson [
        ("label", nameJson row.label),
        ("asOf", Json.str (if row.assessment.isSome then "captured-build" else "uncaptured")),
        ("explanations", toJson row.realizations.explanations)
      ],
  QuerySelector.oneArg "uses" "label" fun label manifest =>
    withNode manifest label fun _ node _ =>
      responseJson [
        ("label", Json.str label),
        ("statementUses", Json.arr (node.statementUses.map useRefJson)),
        ("proofUses", Json.arr (node.proofUses.map useRefJson)),
        ("uses", Json.arr (node.uses.map relatedEntryJson))
      ],
  QuerySelector.oneArg "used-by" "label" fun label manifest =>
    withNode manifest label fun _ node _ =>
      responseJson [
        ("label", Json.str label),
        ("usedBy", Json.arr (node.usedBy.map relatedEntryJson))
      ],
  QuerySelector.oneArg "group" "label" fun label manifest =>
    withNode manifest label fun _ node _ =>
      responseJson [
        ("label", Json.str label),
        ("group", nodeGroupJson manifest node)
      ],
  QuerySelector.noArg "owners" fun manifest =>
    responseJson [("owners", stringArrayJson manifest.ownerValues)],
  QuerySelector.noArg "tags" fun manifest =>
    responseJson [("tags", stringArrayJson manifest.tagValues)],
  QuerySelector.noArg "work-queue" fun manifest =>
    responseJson [
      ("entries", Json.arr (manifest.workQueueItems.filterMap (workQueueItemJson manifest.index)))
    ],
  QuerySelector.noArg "prose-backlog" proseBacklogJson,
  QuerySelector.noArg "diagnostics" diagnosticsJson,
  QuerySelector.noArg "metadata" fun manifest =>
    responseJson [
      ("entries", Json.arr (nodeSummaries manifest fun _ node _ => node.hasTriageMetadata))
    ],
  QuerySelector.oneArg "search" "text" fun text manifest =>
    responseJson [
      ("query", Json.str text),
      ("labels", Json.arr (nodeSummaries manifest fun _ node _ => node.matchesText text))
    ],
  QuerySelector.oneArg "code" "decl" fun decl manifest =>
    responseJson [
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

private def readManifestWith
    (read : FilePath → IO ManifestFile) (site : FilePath) : IO ManifestFile := do
  let manifestPath ← manifestPathForSite site
  unless ← manifestPath.pathExists do
    throw <| IO.userError s!"missing Blueprint manifest at {manifestPath}; run `lake exe vbp build` first"
  read manifestPath

def readManifestForSite (site : FilePath) : IO ManifestFile :=
  readManifestWith Informal.PreviewManifest.readFile site

/-- Read query metadata without reconstructing graph projections. -/
def readManifestForQuery (site : FilePath) : IO ManifestFile :=
  readManifestWith Informal.PreviewManifest.readFileWithoutGraphs site

def readHtmlCacheForSite (site : FilePath) : IO HtmlCacheFile := do
  let htmlCachePath ← htmlCachePathForSite site
  unless ← htmlCachePath.pathExists do
    throw <| IO.userError s!"missing Blueprint HTML cache at {htmlCachePath}; run `lake exe vbp build` first"
  Informal.PreviewManifest.HtmlCache.readFile htmlCachePath

def readPersistedGeneratedData (site : FilePath) : IO PersistedGeneratedData := do
  let manifest ← readManifestForSite site
  let htmlCache ← readHtmlCacheForSite site
  pure { manifest, htmlCache }

private def pushMissingCacheKey
    (index : PreviewArtifactIndex) (errors : Array String) (context key : String) :
    Array String :=
  if index.hasCacheKey key then
    errors
  else
    errors.push s!"missing HTML cache entry for {context}: {key}"

private def pushMissingManifestKey
    (index : PreviewArtifactIndex) (errors : Array String) (context key : String) :
    Array String :=
  if index.hasManifestKey key then
    errors
  else
    errors.push s!"missing manifest entry for {context}: {key}"

private def checkPreviewReference
    (index : PreviewArtifactIndex) (context key : String) (errors : Array String) :
    Array String :=
  let errors := pushMissingManifestKey index errors context key
  let errors := pushMissingCacheKey index errors context key
  if index.hasManifestKey key && index.hasCacheKey key && !index.resolves key then
    errors.push s!"preview for {context} has no usable Lean fragments: {key}"
  else errors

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

private def checkGraphNodePreviewKey
    (index : PreviewArtifactIndex) (graphKey : String) (node : Informal.Graph.NodeData)
    (errors : Array String) : Array String :=
  match node.previewKey with
  | none => errors
  | some key =>
      checkPreviewReference index
        s!"graph {graphKey} node {Informal.PreviewManifest.labelString node.label}"
        key.value errors

private def checkGraphPreviewKeys
    (index : PreviewArtifactIndex) (graph : Informal.Graph.GraphData)
    (errors : Array String) : Array String :=
  graph.nodes.foldl (fun errors node => checkGraphNodePreviewKey index graph.key node errors) errors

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
  let cacheErrors := data.htmlCache.entries.foldl (init := keyErrors) fun errors entry =>
    if entry.hasBody then errors else errors.push s!"empty HTML cache body for key {entry.key}"
  let manifestIndex := manifest.index
  let errors := manifest.previews.foldl
    (fun errors entry =>
      let errors :=
        if entry.requiresRenderedBody then
          pushMissingCacheKey index errors s!"entry {entry.key}" entry.key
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
                if target.targetKind == .leanDecl || target.targetKind == .inlineLeanCode then
                  errors
                else
                  errors.push s!"Lean preview key on {entry.key} does not target a Lean code preview: {key}"
            pushMissingCacheKey index errors s!"Lean preview key on {entry.key}" key)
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
  let errors := checkDefaultPreviews index manifest.previews errors
  manifest.graphs.foldl (fun errors graph => checkGraphPreviewKeys index graph errors) errors

/-- Check that a single Verso section route segment is strictly relative and
cannot escape or redirect `FilePath.join` on POSIX or Windows (rejects empty,
`.`, `..`, path separators, `:` drive/stream qualifiers, NUL bytes, and any
segment that Lean considers absolute). -/
private def isSafeRouteSegment (seg : String) : Bool :=
  !seg.isEmpty &&
  seg != "." &&
  seg != ".." &&
  !seg.contains '/' &&
  !seg.contains '\\' &&
  !seg.contains ':' &&
  !seg.contains '\x00' &&
  !(FilePath.mk seg).isAbsolute

/-- Parse a Verso section route address into safe relative path segments and its
canonical `/seg1/seg2/` form. Rejects non-rooted addresses, `..`, backslashes,
drive-qualified or absolute components, and NUL bytes so raw `xref.json`
strings cannot escape the HTML root or misclassify equivalent routes like
`/./Current-Chapter/`. -/
private def canonicalizeRoute? (address : String) : Option (Array String × String) := Id.run do
  if !address.startsWith "/" || address.contains '\\' || address.contains '\x00' then
    return none
  let mut segments : Array String := #[]
  for rawPart in address.splitOn "/" do
    if rawPart.isEmpty || rawPart == "." then
      continue
    if !isSafeRouteSegment rawPart then
      return none
    segments := segments.push rawPart
  let canonical :=
    if segments.isEmpty then "/"
    else "/" ++ String.intercalate "/" segments.toList ++ "/"
  return some (segments, canonical)

/-- Current Verso section routes (canonicalized) also cover pages with no
Blueprint previews. Rejects any address that cannot be safely canonicalized. -/
private def currentSectionRouteEntries (xref : Json) : Except String (Array (Array String × String)) := do
  let domain ← xref.getObjVal? Verso.Genre.Manual.sectionDomain.toString
  let contents ← (← domain.getObjVal? "contents").getObj?
  let mut seen : Std.HashSet String := {}
  let mut entries : Array (Array String × String) := #[]
  for (_, targets) in contents.toList do
    for target in ← targets.getArr? do
      let raw ← target.getObjValAs? String "address"
      let some (segments, canonical) := canonicalizeRoute? raw
        | throw s!"unsafe or invalid Verso section route address: {raw}"
      unless seen.contains canonical do
        seen := seen.insert canonical
        entries := entries.push (segments, canonical)
  return entries

private def currentSectionRoutes (xref : Json) : Except String (Std.HashSet String) := do
  let entries ← currentSectionRouteEntries xref
  return entries.foldl (init := {}) fun acc (_, canonical) => acc.insert canonical

/-- Read symlink metadata for `path`, returning `none` only when the path does
not exist and propagating permission or other I/O errors. -/
private def symlinkMetadataIfExists (path : FilePath) : IO (Option IO.FS.Metadata) := do
  try
    return some (← path.symlinkMetadata)
  catch
    | .noFileOrDirectory .. => return none
    | err => throw err

/-- Walk `segments` from `htmlRoot`, verifying that every segment is a safe
relative component and that `htmlRoot` and every intermediate directory are
real directories (never symlinks). Missing paths return `none`; permission and
other I/O errors propagate. -/
private def resolveContainedDir? (htmlRoot : FilePath) (segments : Array String) :
    IO (Option FilePath) := do
  if segments.any (!isSafeRouteSegment ·) then return none
  let some rootMeta ← symlinkMetadataIfExists htmlRoot | return none
  unless rootMeta.type == .dir do return none
  let mut current := htmlRoot
  for seg in segments do
    current := current / seg
    let some segMeta ← symlinkMetadataIfExists current | return none
    unless segMeta.type == .dir do return none
  return some current

/-- Identify a stock Verso manual page from its head and the relative base it
uses to address this site. Recognizes both current (`Lean.Html.render`) and
previous (`Verso.Output.Html`) stock headers so obsolete pages left across a
toolchain upgrade are still audited. The read is bounded, including for user HTML. -/
private def hasVersoPageHeader (path : FilePath) (depth : Nat) : IO Bool := do
  let header ← IO.FS.withFile path .read (·.read 4096)
  let relativeRoot := "./" ++ String.join (List.replicate depth "../")
  let variants : Array (String × String) := #[
    ("<!DOCTYPE html>\n<html><head><script>(function () {\n" ++
      "    const {\n        protocol: proto,\n        host: hostName,\n" ++
      "        pathname: path,\n        search: srch,\n        hash: hsh,\n" ++
      "    } = window.location;",
     s!"<base href=\"{relativeRoot}\"/>"),
    ("<!DOCTYPE html>\n<html><head><script>(function(){\n" ++
      "  const {protocol:proto, host:hostName, pathname:path, search:srch, hash:hsh} = window.location;",
     s!"<base href=\"{relativeRoot}\"/>"),
    ("<!DOCTYPE html>\n<html>\n  <head>\n    <script>\n      (function(){\n" ++
      "  const {protocol:proto, host:hostName, pathname:path, search:srch, hash:hsh} = window.location;",
     s!"<base href=\"{relativeRoot}\">")
  ]
  for (sigStr, baseStr) in variants do
    let signature := sigStr.toUTF8
    if header.size >= signature.size && (header.extract 0 signature.size).data == signature.data then
      let base := baseStr.toUTF8
      if header.size >= signature.size + base.size then
        for offset in [signature.size:header.size - base.size + 1] do
          if header[offset]? == some '<'.toUInt8 &&
              (header.extract offset (offset + base.size)).data == base.data then
            return true
  return false

/-- Verified stock Verso page owned by a previous build's `xref.json`. -/
structure OwnedHtmlRoute where
  route : String
  segments : Array String
  byteSize : UInt64
  modifiedSec : Int
  modifiedNsec : UInt32
  contentSha256 : String
  deriving Repr, BEq

instance : ToJson OwnedHtmlRoute where
  toJson item := Json.mkObj [
    ("route", toJson item.route),
    ("segments", toJson item.segments),
    ("byteSize", toJson item.byteSize.toNat),
    ("modifiedSec", toJson item.modifiedSec),
    ("modifiedNsec", toJson item.modifiedNsec.toNat),
    ("contentSha256", toJson item.contentSha256)
  ]

instance : FromJson OwnedHtmlRoute where
  fromJson? json := do
    let route ← json.getObjValAs? String "route"
    let segments ← json.getObjValAs? (Array String) "segments"
    let some (canonSegments, canonRoute) := canonicalizeRoute? route
      | throw s!"invalid owned HTML route: {route}"
    unless canonRoute == route && canonSegments == segments &&
        !segments.isEmpty && route != "/find/" && route != "/search/" do
      throw s!"non-canonical or reserved owned HTML route: {route}"
    let byteSizeNat ← json.getObjValAs? Nat "byteSize"
    let modifiedSec ← json.getObjValAs? Int "modifiedSec"
    let modifiedNsecNat ← json.getObjValAs? Nat "modifiedNsec"
    unless byteSizeNat <= UInt64.size - 1 && modifiedNsecNat <= UInt32.size - 1 do
      throw s!"out-of-range metadata in owned HTML route: {route}"
    let contentSha256 ← json.getObjValAs? String "contentSha256"
    return {
      route, segments
      byteSize := byteSizeNat.toUInt64
      modifiedSec
      modifiedNsec := modifiedNsecNat.toUInt32
      contentSha256
    }

/-- Internal lock file serializing concurrent `vbp build` invocations targeting
the same output directory. -/
def buildLockFilename : String := ".vbp-build.lock"

/-- Internal snapshot file preserving owned HTML routes across failed builds
and pruning retries until cleanup succeeds. -/
def pendingOwnedRoutesFilename : String := ".vbp-owned-html-routes.json"

/-- Report known Verso manual pages outside the current section routes. This
audit reads regular index files in the selected HTML tree and leaves the tree
untouched. Artifact-only directories have no Verso cross-reference table. -/
def checkHtmlRoutes (site : FilePath) : IO (Array String) := do
  let html ← htmlDirForSite site
  let .ok rootMeta ← html.symlinkMetadata.toBaseIO | return #[]
  unless rootMeta.type == .dir do return #[]
  let xrefPath := html / "xref.json"
  let .ok metadata ← xrefPath.symlinkMetadata.toBaseIO | return #[]
  unless metadata.type == .file do return #[]
  let .ok routes := Json.parse (← IO.FS.readFile xrefPath) >>= currentSectionRoutes
    | throw <| IO.userError s!"cannot read Verso section routes from {xrefPath}"
  -- A current root entry distinguishes a manual from an unrelated xref table.
  unless routes.contains "/" do return #[]
  let mut pending := #[(html, "/", 0)]
  let mut stale : Array String := #[]
  repeat
    let some (directory, route, depth) := pending.back? | break
    pending := pending.pop
    for entry in ← directory.readDir do
      if depth == 0 && #["-verso-data", "-verso-search"].contains entry.fileName then continue
      let fileType := (← entry.path.symlinkMetadata).type
      if fileType == .dir then
        pending := pending.push (entry.path, route ++ entry.fileName ++ "/", depth + 1)
      else if fileType == .file && entry.fileName == "index.html" &&
          !routes.contains route && route != "/find/" && route != "/search/" then
        if ← hasVersoPageHeader entry.path depth then
          stale := stale.push s!"stale generated HTML route: {route}"
  return stale.qsort (· < ·)

/-- Snapshot the verified stock Verso `index.html` pages currently listed in
`htmlRoot / "xref.json"` before a rebuild. Fresh builds (missing `htmlRoot` or
`xref.json`) and symlinked HTML roots return `#[]`. -/
def snapshotOwnedHtmlRoutes (htmlRoot : FilePath) : IO (Array OwnedHtmlRoute) := do
  let some rootMeta ← symlinkMetadataIfExists htmlRoot | return #[]
  unless rootMeta.type == .dir do return #[]
  let xrefPath := htmlRoot / "xref.json"
  let some xrefMeta ← symlinkMetadataIfExists xrefPath | return #[]
  unless xrefMeta.type == .file do return #[]
  let .ok entries := Json.parse (← IO.FS.readFile xrefPath) >>= currentSectionRouteEntries
    | throw <| IO.userError s!"cannot read Verso section routes from {xrefPath}"
  unless entries.any (·.2 == "/") do return #[]
  let mut owned : Array OwnedHtmlRoute := #[]
  for (segments, route) in entries do
    if segments.isEmpty || route == "/find/" || route == "/search/" then continue
    let some dir ← resolveContainedDir? htmlRoot segments | continue
    let indexPath := dir / "index.html"
    let some fileMeta ← symlinkMetadataIfExists indexPath | continue
    unless fileMeta.type == .file do continue
    if ← hasVersoPageHeader indexPath segments.size then
      let bytes ← IO.FS.readBinFile indexPath
      owned := owned.push {
        route, segments
        byteSize := fileMeta.byteSize
        modifiedSec := fileMeta.modified.sec
        modifiedNsec := fileMeta.modified.nsec
        contentSha256 := Informal.SHA256.digest bytes
      }
  return owned.qsort (·.route < ·.route)

/-- Compare `previous` against `htmlRoot / "xref.json"` and remove only verified
previous-build Verso `index.html` pages that were retired by the current build
(present in `previous`, absent from the new `xref.json`, still contained under
real non-symlink directories, and untouched by the current build), then remove
strictly empty ancestor directories up to (never including) `htmlRoot`.

Returns `some pruned` when cleanup completed (including when `previous` is
empty), and `none` when `previous` is non-empty but `htmlRoot` or a valid root
section table in `xref.json` is unavailable so callers can retain a pending
retry journal. -/
private def pruneRetiredHtmlRoutesCore
    (htmlRoot : FilePath) (previous : Array OwnedHtmlRoute) : IO (Option (Array String)) := do
  if previous.isEmpty then return some #[]
  let some rootMeta ← symlinkMetadataIfExists htmlRoot | return none
  unless rootMeta.type == .dir do return none
  let xrefPath := htmlRoot / "xref.json"
  let some xrefMeta ← symlinkMetadataIfExists xrefPath | return none
  unless xrefMeta.type == .file do return none
  let .ok currentRoutes := Json.parse (← IO.FS.readFile xrefPath) >>= currentSectionRoutes
    | throw <| IO.userError s!"cannot read Verso section routes from {xrefPath}"
  unless currentRoutes.contains "/" do return none
  let retired := previous.filter fun item => !currentRoutes.contains item.route
  let deepestFirst := retired.qsort fun a b =>
    a.segments.size > b.segments.size || (a.segments.size == b.segments.size && a.route < b.route)
  let mut pruned : Array String := #[]
  for item in deepestFirst do
    let some dir ← resolveContainedDir? htmlRoot item.segments | continue
    let indexPath := dir / "index.html"
    let some fileMeta ← symlinkMetadataIfExists indexPath | continue
    unless fileMeta.type == .file do continue
    unless fileMeta.byteSize == item.byteSize &&
        fileMeta.modified.sec == item.modifiedSec &&
        fileMeta.modified.nsec == item.modifiedNsec do continue
    let bytes ← IO.FS.readBinFile indexPath
    unless Informal.SHA256.digest bytes == item.contentSha256 do continue
    IO.FS.removeFile indexPath
    pruned := pruned.push item.route
    let mut remaining := item.segments.size
    while remaining > 0 do
      let some ancestorDir ← resolveContainedDir? htmlRoot (item.segments.extract 0 remaining) | break
      let .ok entries ← ancestorDir.readDir.toBaseIO | break
      if !entries.isEmpty then break
      let .ok () ← (IO.FS.removeDir ancestorDir).toBaseIO | break
      remaining := remaining - 1
  return some (pruned.qsort (· < ·))

/-- Remove only verified previous-build Verso `index.html` pages that were
retired by the current build, returning the pruned canonical routes. -/
def pruneRetiredHtmlRoutes (htmlRoot : FilePath) (previous : Array OwnedHtmlRoute) : IO (Array String) := do
  return (← pruneRetiredHtmlRoutesCore htmlRoot previous).getD #[]

private def writeNewRegularFile (path : FilePath) (content : String) : IO Unit := do
  let handle ← IO.FS.Handle.mk path .writeNew
  handle.putStr content
  handle.flush

private def loadPendingOwnedHtmlRoutes (outputDir : FilePath) : IO (Option (Array OwnedHtmlRoute)) := do
  let path := outputDir / pendingOwnedRoutesFilename
  let some fileMeta ← symlinkMetadataIfExists path | return none
  unless fileMeta.type == .file do
    throw <| IO.userError s!"refusing to read non-regular pending route snapshot: {path}"
  let text ← IO.FS.readFile path
  match Json.parse text >>= fromJson? with
  | .ok routes => pure (some routes)
  | .error err =>
      throw <| IO.userError s!"cannot read pending owned HTML routes from {path}: {err}"

private def savePendingOwnedHtmlRoutes (outputDir : FilePath) (routes : Array OwnedHtmlRoute) : IO Unit := do
  IO.FS.createDirAll outputDir
  let target := outputDir / pendingOwnedRoutesFilename
  if let some fileMeta ← symlinkMetadataIfExists target then
    unless fileMeta.type == .file do
      throw <| IO.userError s!"refusing to overwrite non-regular pending route snapshot: {target}"
  let pid ← IO.Process.getPID
  let tmp := outputDir / s!"{pendingOwnedRoutesFilename}.{pid}.tmp"
  if let some tmpMeta ← symlinkMetadataIfExists tmp then
    unless tmpMeta.type == .file do
      throw <| IO.userError s!"refusing to overwrite non-regular temporary route snapshot: {tmp}"
    IO.FS.removeFile tmp
  writeNewRegularFile tmp (toJson routes).compress
  IO.FS.rename tmp target

private def clearPendingOwnedHtmlRoutes (outputDir : FilePath) : IO Unit := do
  let path := outputDir / pendingOwnedRoutesFilename
  let some fileMeta ← symlinkMetadataIfExists path | return
  unless fileMeta.type == .file do
    throw <| IO.userError s!"refusing to remove non-regular pending route snapshot: {path}"
  IO.FS.removeFile path

/-- Acquire an exclusive OS file lock for `outputDir` across snapshot, build,
and retired-route pruning so concurrent builds targeting the same output do not
race on `xref.json` or generated pages. -/
def withBuildOutputLock (outputDir : FilePath) (act : IO α) : IO α := do
  IO.FS.createDirAll outputDir
  let lockPath := outputDir / buildLockFilename
  if let some lockMeta ← symlinkMetadataIfExists lockPath then
    unless lockMeta.type == .file do
      throw <| IO.userError s!"refusing to lock non-regular build lock path: {lockPath}"
  let handle ← IO.FS.Handle.mk lockPath .append
  handle.lock (exclusive := true)
  try
    act
  finally
    let _ ← handle.unlock.toBaseIO

/-- Load the authoritative pre-build ownership journal if an earlier build or
cleanup did not complete (including when that journal is empty), or otherwise
snapshot `htmlRoot / "xref.json"` and persist the journal under `outputDir`
before generation starts. Retries never adopt routes from a failed build's
unverified `xref.json`, and unexpected I/O errors propagate before writing a
journal or starting generation. -/
def prepareOwnedHtmlRoutes (outputDir htmlRoot : FilePath) : IO (Array OwnedHtmlRoute) := do
  if let some persisted ← loadPendingOwnedHtmlRoutes outputDir then
    return persisted
  let current ← snapshotOwnedHtmlRoutes htmlRoot
  savePendingOwnedHtmlRoutes outputDir current
  return current

/-- Prune retired routes after a successful build and retire the persisted
ownership journal only once a route-table comparison actually completes. -/
def finishRetiredHtmlRoutes
    (outputDir htmlRoot : FilePath) (owned : Array OwnedHtmlRoute) : IO (Array String) := do
  match ← pruneRetiredHtmlRoutesCore htmlRoot owned with
  | some pruned =>
      clearPendingOwnedHtmlRoutes outputDir
      return pruned
  | none =>
      return #[]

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
