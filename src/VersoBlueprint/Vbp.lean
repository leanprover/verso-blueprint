/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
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

/-- Current Verso section routes also cover pages with no Blueprint previews. -/
private def currentSectionRoutes (xref : Json) : Except String (Std.HashSet String) := do
  let domain ← xref.getObjVal? Verso.Genre.Manual.sectionDomain.toString
  let contents ← (← domain.getObjVal? "contents").getObj?
  let mut routes : Std.HashSet String := {}
  for (_, targets) in contents.toList do
    for target in ← targets.getArr? do
      routes := routes.insert (← target.getObjValAs? String "address")
  return routes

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

/-- Report known Verso manual pages outside the current section routes. This
audit reads regular index files in the selected HTML tree and leaves the tree
untouched. Artifact-only directories have no Verso cross-reference table. -/
def checkHtmlRoutes (site : FilePath) : IO (Array String) := do
  let html ← htmlDirForSite site
  let xrefPath := html / "xref.json"
  let .ok metadata ← xrefPath.symlinkMetadata.toBaseIO | return #[]
  unless metadata.type == .file do return #[]
  let .ok routes := Json.parse (← IO.FS.readFile xrefPath) >>= currentSectionRoutes
    | throw <| IO.userError s!"cannot read Verso section routes from {xrefPath}"
  -- A current root entry distinguishes a manual from an unrelated xref table.
  unless routes.contains "/" do return #[]
  let mut pending := #[(html, "/", 0)]
  let mut stale := #[]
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
          stale := stale.push (s!"stale generated HTML route: {route}")
  return stale.qsort (· < ·)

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
