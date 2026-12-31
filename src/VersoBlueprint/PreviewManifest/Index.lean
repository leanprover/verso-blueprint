/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Std.Data.HashMap
public import Std.Data.HashSet
public import VersoBlueprint.Graph
public import VersoBlueprint.PreviewManifest.Data
public import VersoBlueprint.Util.Array
public import VersoBlueprintRuntime.CodeGroup

public section

namespace Informal.PreviewManifest

open _root_.Lean

namespace Internal

def readJsonFile (path : System.FilePath) (description : String) : IO Json := do
  let json ←
    match Json.parse (← IO.FS.readFile path) with
    | .ok json => pure json
    | .error err => throw <| IO.userError s!"could not parse {description} {path}: {err}"
  pure json

def decodeJsonAs [FromJson α] (path : System.FilePath) (description : String)
    (json : Json) : IO α := do
  match fromJson? (α := α) json with
  | .ok value => pure value
  | .error err => throw <| IO.userError s!"could not decode {description} {path}: {err}"

def readJsonFileAs [FromJson α] (path : System.FilePath) (description : String) :
    IO α := do
  decodeJsonAs path description (← readJsonFile path description)

end Internal

private structure PanelIndex where
  uses : Std.HashMap Name (Array RelatedEntry) := {}
  usedBy : Std.HashMap Name (Array RelatedEntry) := {}
  members : Std.HashMap Name (Array RelatedEntry) := {}
  deriving Inhabited

/-- Normalize a manifest or HTML-cache preview key under the browser's
`String.trim()` whitespace contract (`Informal.BrowserString.trim`). -/
private def normalizePreviewKey (key : String) : String :=
  BrowserString.trim key

/-- Index keyed records in one pass under browser `String.trim()` semantics,
rejecting blank keys and trimmed-key collisions. -/
private def indexCheckedByKey (kind : String) (entries : Array α)
    (keyOf : α → String) (checkEntry : Nat → α → Except String Unit := fun _ _ => pure ()) :
    Except String (Std.HashMap String α) := do
  let mut byKey : Std.HashMap String α := .emptyWithCapacity entries.size
  for entry in entries, idx in [:entries.size] do
    let key := normalizePreviewKey (keyOf entry)
    if key.isEmpty then
      throw s!"{kind} entry {idx} is missing key"
    checkEntry idx entry
    if byKey.contains key then
      throw s!"{kind} contains duplicate key {key}"
    byKey := byKey.insert key entry
  return byKey

/-- Prepared reader for one immutable site. Reuse it across lookups and
query plans. Panel joins are lazy, so graph and ordinary lookups skip them. -/
structure Index where private mk ::
  file : File
  entriesByKey : Std.HashMap String Entry := {}
  nodesByLabel : Std.HashMap Name NodeRow := {}
  groupsByLabel : Std.HashMap Name Relation.GroupMetadata := {}
  private related : Thunk PanelIndex := Thunk.pure {}
deriving Inhabited

def Index.findEntry? (index : Index) (key : String) : Option Entry :=
  index.entriesByKey.get? (normalizePreviewKey key)

/-- Resolve a node by canonical serialized Lean `Name` (rejecting non-canonical
over-quoting) or by the literal simple-name public spelling (`Label.publicString`). -/
private def lookupNode? {α : Type} (find? : Name → Option α) (label : String) : Option α :=
  let parsed := label.toName
  let literal := Name.mkSimple label
  if parsed == literal || parsed.isAnonymous || parsed.toString != label then
    find? literal
  else
    find? parsed <|> find? literal

def Index.findNodeRow? (index : Index) (label : String) : Option NodeRow :=
  lookupNode? index.nodesByLabel.get? label

def Index.findGroup? (index : Index) (label : Name) : Option GroupRelation := do
  let group ← index.groupsByLabel[label]?
  return { toGroupMetadata := group, entries := index.related.get.members.getD label #[] }

private def primaryEntryWith?
    (findEntry? : String → Option Entry) (row : NodeRow) : Option Entry :=
  (row.primaryKey.bind findEntry?).filter (·.label == row.label)

def Index.primaryEntry? (index : Index) (row : NodeRow) : Option Entry :=
  primaryEntryWith? index.findEntry? row

private def Index.facetEntry? (index : Index) (label : Name) (facet : PreviewCache.Facet) :
    Option Entry :=
  (index.findEntry? (PreviewCache.key label facet))
    |>.filter (fun e => e.label == label && e.facet == facet)

/-- Look up a block by the same structural key the renderer uses for its facet. -/
def Index.blockEntry? (index : Index) (label : Name) (facet : PreviewCache.Facet) : Option Entry :=
  (index.facetEntry? label facet).filter (·.isBlock)

/-- The ordinary occurrence and the optional primary resource selected for one catalog row.
The occurrence supplies navigation. The entry retains its own facet title and destination. -/
structure ResolvedNode where
  private mk ::
  row : NodeRow
  node : NodeOccurrenceMetadata
  entry : Option Entry

/-- Join the catalog to its resource once. An anchor can deliberately have no URL. -/
def Index.resolveNode? (index : Index) (row : NodeRow) : Option ResolvedNode := do
  let entry := index.primaryEntry? row
  let occurrence ← entry.map Entry.toNodeOccurrenceMetadata <|> row.bodyless
  let node := match row.reference? with
    | none => occurrence
    | some (.anchor title href) => { occurrence with title, href }
    | some (.facet facet) => { occurrence with href := (index.facetEntry? row.label facet).bind (·.href) }
  return { row, node, entry }

/-- Display metadata for the ordinary reference, including any title or URL override. -/
def Index.nodeMetadata? (index : Index) (row : NodeRow) : Option NodeOccurrenceMetadata :=
  (index.resolveNode? row).map (·.node)

def Index.nodeMetadata (index : Index) : Array NodeOccurrenceMetadata :=
  index.file.nodes.filterMap index.nodeMetadata?

def Index.panels (index : Index) (label : Name) : Panels :=
  let data := index.related.get
  let group? := do
    let row ← index.nodesByLabel[label]?
    index.findGroup? (← (← index.nodeMetadata? row).parent)
  { uses := data.uses.getD label #[], usedBy := data.usedBy.getD label #[], group? }

/-- Display title of the node's group, read from the group catalog without
building the dependency panels. -/
def Index.parentTitle? (index : Index) (node : NodeOccurrenceMetadata) : Option String := do
  let parent ← node.parent
  let group ← index.groupsByLabel.get? parent
  return group.title

/-- Select visible authored uses once, preserving each axis's order.
Graph canonicalization and the relation projection each apply manual
priority at their own boundary. -/
private def Index.mapNodeUses (index : Index)
    (project : NodeRow → Option NodeOccurrenceMetadata →
      Array Data.UseRef → Array Data.UseRef → α) : Array α × Array Name := Id.run do
  let file := index.file
  let mut uses : Std.HashMap (Name × Name) (Array Data.UseRef) := {}
  let mut unknownTargets : Array Name := #[]
  let mut unknownSeen : NameSet := {}
  for edge in file.frontier.uses do
    if !edge.defaultVisible || !index.nodesByLabel.contains edge.source.node then
      continue
    let use : Realizations.AuthoredUse :=
      { source := edge.source, target := edge.authoredSelector, origin := edge.origin, intent := edge.intent }
    let some (axis, useRef) := use.graphRef? | continue
    -- A target absent from the catalog is unknown only when the registry lacks it too;
    -- a captured but unrendered node keeps its reference without a placeholder.
    let target := useRef.label
    if !index.nodesByLabel.contains target && !unknownSeen.contains target &&
        edge.resolutionOutcome.diagnostic.any (·.code == Realizations.DiagnosticCode.missingNode) then
      unknownTargets := unknownTargets.push target
      unknownSeen := unknownSeen.insert target
    if axis == `statement || axis == `proof then
      uses := uses.alter (edge.source.node, axis) fun refs => some ((refs.getD #[]).push useRef)
  let nodes := file.nodes.map fun row =>
    let refs axis := uses.getD (row.label, axis) #[]
    project row (index.nodeMetadata? row) (refs `statement) (refs `proof)
  return (nodes, unknownTargets)

private def Index.projectDependencies (index : Index)
    (project : NodeRow → Option NodeOccurrenceMetadata →
      Array (Data.Label × Array Relation.Dependency) → α) : Array α × Array Name :=
  index.mapNodeUses fun row meta? statement proof =>
    project row meta? (Relation.byTarget (Data.UseRef.mergeByLabel #[] statement)
      (Data.UseRef.mergeByLabel #[] proof))

private def File.defaultEntries (file : File) : Std.HashMap Name Entry :=
  file.previews.foldl (init := {}) fun acc entry =>
    if entry.defaultPreview && !acc.contains entry.label then acc.insert entry.label entry else acc

/-- Interleave captured off-site targets with the site catalog. Truly missing
labels sort last, in the same name order used by live panels. -/
private def File.traversalRanks (file : File) : Std.HashMap Name Nat := Id.run do
  let mut ranks : Std.HashMap Name Nat := {}
  let mut outside := file.offsiteOrder.toList
  for row in file.nodes, i in [:file.nodes.size] do
    while let (label, slot) :: rest := outside do
      if slot > i then break
      ranks := ranks.insert label ranks.size
      outside := rest
    ranks := ranks.insert row.label ranks.size
  for (label, _) in outside do ranks := ranks.insert label ranks.size
  return ranks

/-- Join the exact site edges to ordinary occurrences once, on first panel
access. The reverse and group views follow source order, independently of
forward target order. Graph-only and lookup-only callers avoid this work. -/
private def Index.panelIndex (index : Index) : PanelIndex := Id.run do
  let file := index.file
  let ranks := file.traversalRanks
  let defaults := file.defaultEntries
  let mut targets : Std.HashMap Name RelatedEntry := {}
  let mut members : Std.HashMap Name (Array RelatedEntry) := {}
  let (rows, _) := index.projectDependencies fun row meta? deps => (row.label, meta?, deps)
  for (label, meta?, _) in rows do
    let some node := meta? | continue
    let target : RelatedEntry := {
      label, title := node.title, href := node.href
      previewKey := defaults[label]?.bind (PreviewKey.ofString? ·.key) }
    targets := targets.insert label target
    if let some parent := node.parent then
      members := members.alter parent fun prior => some ((prior.getD #[]).push target)
  let mut uses : Std.HashMap Name (Array RelatedEntry) := {}
  let mut usedBy : Std.HashMap Name (Array RelatedEntry) := {}
  for (source, _, deps) in rows do
    let some caller := targets[source]? | continue
    let sorted := deps.qsort fun a b =>
      let x := ranks.getD a.1 ranks.size
      let y := ranks.getD b.1 ranks.size
      x < y || (x == y && a.1.toString < b.1.toString)
    let mut entries := #[]
    for (label, dependencies) in sorted do
      let target := match targets.get? label with
        | some target => target
        | none => { label, title := label.toString (escape := false) }
      entries := entries.push { target with dependencies }
      usedBy := usedBy.alter label fun prior => some ((prior.getD #[]).push { caller with dependencies })
    uses := uses.insert source entries
  return { uses, usedBy, members }

private def Index.withLazyPanels (index : Index) : Index :=
  { index with related := Thunk.mk fun _ => index.panelIndex }

def Index.ofFile (file : File) : Index :=
  let index : Index := {
    file
    entriesByKey := file.previews.foldl (fun entries entry => entries.insert (normalizePreviewKey entry.key) entry) {}
    nodesByLabel := file.nodes.foldl (fun nodes row => nodes.insert row.label row) {}
    groupsByLabel := file.groups.foldl (fun groups group => groups.insert group.label group) {} }
  index.withLazyPanels

def File.index (file : File) : Index :=
  Index.ofFile file

def File.findEntry? (file : File) (key : String) : Option Entry :=
  file.index.findEntry? key

/-- One primary metadata resource per included semantic label. -/
def File.nodeEntries (file : File) : Array Entry :=
  let index := file.index
  file.nodes.filterMap index.primaryEntry?

def File.findNodeRow? (file : File) (label : String) : Option NodeRow :=
  lookupNode? (fun target => file.nodes.find? (·.label == target)) label

/--
Best public query entry for a label.

Statement entries are primary because most clients ask for node metadata rather
than a proof-only rendered facet. Bodyless source-backed nodes are represented
by statement-facet external-markup entries and participate in the same lookup.
-/
def File.findPrimaryQueryableEntry? (file : File) (label : String) : Option Entry :=
  (file.findNodeRow? label).bind (primaryEntryWith? fun key =>
    let normalized := normalizePreviewKey key
    file.previews.find? (normalizePreviewKey ·.key == normalized))

/-- Visit the node catalog in site order, with the effective dependencies
of each node grouped by target. The second result lists missing labels in
first-use order. A captured off-site target remains a reference without
being classified as missing. No graph, native actions or styling are built. -/
def File.mapNodeDependencies (file : File)
    (project : NodeRow → Option NodeOccurrenceMetadata →
      Array (Data.Label × Array Relation.Dependency) → α) : Array α × Array Name :=
  file.index.projectDependencies project

/--
Derive the project-wide semantic `GraphModel` directly from an indexed manifest's
nodes, groups, and default-visible `frontier.uses` edges. Edges follow the live
`AuthoredUse.graphRef?` rule over the authored target.

This projection is independent of rendered `{blueprint_graph}` blocks, so
consumers such as the editor Infoview widget and CLI tooling can reconstruct
the full project graph even when a Blueprint has zero or multiple graph blocks.
-/
def Index.toGraphModel (index : Index) : Informal.Graph.GraphModel := Id.run do
  let file := index.file
  let stageMap := file.frontier.actionableStageMap
  let defaultEntries := file.defaultEntries
  let (nodes, unknownTargets) := index.mapNodeUses fun row nodeMeta? statementUses proofUses =>
    let default? := defaultEntries[row.label]?
    let rawTitle := ((nodeMeta?.map (·.title)).getD "").trimAscii.toString
    let title := if rawTitle.isEmpty then labelString row.label else rawTitle
    Informal.Graph.NodeData.ofMetadata row.label title
      (displayLabel := labelString row.label)
      (kind := nodeMeta?.bind (·.kind))
      (parent := nodeMeta?.bind (·.parent))
      (href := nodeMeta?.bind (·.href))
      (previewKey := default?.bind (PreviewKey.ofString? ·.key))
      (statementUses := statementUses)
      (proofUses := proofUses)
      (assessment := row.assessment)
      (actionableStage := if row.assessment.isSome then stageMap.get? row.label else none)
  let unknownNodes := unknownTargets.map fun label =>
    Informal.Graph.NodeData.ofMetadata label (labelString label) (warnings := { unknownRef := true })
  return ({ nodes := nodes ++ unknownNodes, groupMetadata := file.groups } : Informal.Graph.GraphModel).canonicalize

def File.toGraphModel (file : File) : Informal.Graph.GraphModel :=
  file.index.toGraphModel

/-- Sorted owner names present on queryable statement entries. -/
def Index.ownerValues (index : Index) : Array String :=
  let owners := index.nodeMetadata.foldl (init := #[]) fun owners entry =>
      match entry.ownerDisplayName with
      | none => owners
      | some owner => pushUnique owners owner
  owners.qsort (· < ·)

/-- Sorted tag values present on queryable statement entries. -/
def Index.tagValues (index : Index) : Array String :=
  let tags := index.nodeMetadata.foldl (init := #[]) fun tags entry =>
      entry.tags.foldl pushUnique tags
  tags.qsort (· < ·)

private def containsSearchText (text value : String) : Bool :=
  value.toLower.contains text

/-- Case-insensitive text search over a node's user-facing fields (using its
canonical display title) and its group title. -/
def Index.nodeMatchesText (index : Index) (resolved : ResolvedNode) (query : String) : Bool :=
  let entry := resolved.node
  let text := query.toLower
  containsSearchText text entry.authoredLabel ||
    containsSearchText text entry.title ||
    (index.parentTitle? entry).any (containsSearchText text) ||
    entry.tags.any (containsSearchText text) ||
    entry.ownerDisplayName.any (containsSearchText text)

/-- Return associated Lean-code preview entries in key order. -/
def Index.codeEntries (index : Index) (entry : Entry) : Array Entry :=
  entry.leanCodePreviewKeys.filterMap index.findEntry?

/--
Indexes over the generated preview data used to decide whether a serialized
preview reference can render.
-/
structure PreviewArtifactIndex where
  private mk ::
  /-- Keys that resolve: a typed or nonblank rendered body, or a code-only
  preview whose Lean code panels all have one. -/
  previewKeys : Std.HashSet String := {}
  defaultKeys : Lean.NameMap PreviewKey := {}
  defaultKeyValues : Std.HashSet String := {}

private def defaultKeyValueSet (defaultKeys : Lean.NameMap PreviewKey) : Std.HashSet String :=
  defaultKeys.foldl (fun (keys : Std.HashSet String) _ key => keys.insert key.value) {}

/-- Index `manifest` given the keys that have a body. Generation passes its own default
selection as `defaultKeysOverride?`, which `File.finalizePreviewReferences` then requires to
resolve. Without it, the index serves the defaults the manifest advertises that resolve. -/
def PreviewArtifactIndex.ofKeys
    (manifest : File) (bodyKeys : Array String)
    (defaultKeysOverride? : Option (Lean.NameMap PreviewKey) := none) :
    PreviewArtifactIndex := Id.run do
  let mut kinds : Std.HashMap String EntryKind := {}
  let mut bodies := bodyKeys.foldl (fun (keys : Std.HashSet String) key => keys.insert key) {}
  for entry in manifest.previews do
    kinds := kinds.insert entry.key entry.targetKind
    if entry.isLeanCodePreview && !entry.declPopupItems.isEmpty then
      bodies := bodies.insert entry.key
  let mut previewKeys : Std.HashSet String := {}
  let mut defaultKeys : Lean.NameMap PreviewKey := {}
  for entry in manifest.previews do
    if entry.codeOnlyPreview then
      let .ok _ := collectCodePanels (m := Id) entry.key entry.leanCodePreviewKeys true
          (fun key => kinds[key]?.map (·, ()))
          (fun key _ _ => if bodies.contains key then .ok () else .error s!"{key} (missing body)")
        | continue
    else unless bodies.contains entry.key do continue
    previewKeys := previewKeys.insert entry.key
    if defaultKeysOverride?.isNone && entry.defaultPreview then
      if let some key := PreviewKey.ofString? entry.key then
        defaultKeys := defaultKeys.insert entry.label key
  let finalDefaultKeys := defaultKeysOverride?.getD defaultKeys
  return { previewKeys, defaultKeys := finalDefaultKeys, defaultKeyValues := defaultKeyValueSet finalDefaultKeys }

/-- A preview's body is its typed prose or its rendered fragment. -/
def PreviewArtifactIndex.ofArtifacts
    (manifest : File) (htmlCache : HtmlCache.File) : PreviewArtifactIndex :=
  PreviewArtifactIndex.ofKeys manifest <|
    (htmlCache.entries.filter (·.hasBody) |>.map (·.key)) ++
      (manifest.previews.filter (·.typedBody.isSome) |>.map (·.key))

def PreviewArtifactIndex.resolves (index : PreviewArtifactIndex) (key : String) :
    Bool :=
  index.previewKeys.contains key

def PreviewArtifactIndex.defaultKey? (index : PreviewArtifactIndex) (label : Name) :
    Option PreviewKey :=
  index.defaultKeys.get? label

/-- Exact facet lookup. Only the statement can fall back to external markup. -/
def PreviewArtifactIndex.facetKey? (index : PreviewArtifactIndex)
    (label : Name) (facet : PreviewCache.Facet) : Option PreviewKey :=
  let key := PreviewCache.key label facet
  if index.resolves key then PreviewKey.ofString? key else
  if facet == .statement then
    let markupKey := externalMarkupEntryKey label
    if index.resolves markupKey then PreviewKey.ofString? markupKey else none
  else none

def PreviewArtifactIndex.isDefaultKey
    (index : PreviewArtifactIndex) (key : PreviewKey) : Bool :=
  index.defaultKeyValues.contains key.value

/-- Why `key` does not resolve, for a generation error. -/
private def Index.unavailableReason (manifest : Index) (key : String) : String :=
  match manifest.findEntry? key with
  | none => s!"{key} has no manifest entry"
  | some entry =>
    if entry.codeOnlyPreview then s!"{key} is a code-only preview without its Lean code"
    else s!"{key} has no body"

private def Entry.finalizePreviewReferences
    (index : PreviewArtifactIndex) (manifest : Index) (entry : Entry) :
    Except String Entry := do
  for key in entry.leanCodePreviewKeys do
    unless index.resolves key do
      throw s!"preview {entry.key} refers to Lean code preview {key}, but {manifest.unavailableReason key}"
    unless (manifest.findEntry? key).any (·.isLeanCodePreview) do
      throw s!"preview {entry.key} lists {key} as Lean code, but it is not a Lean code preview"
  return { entry with defaultPreview := (index.defaultKey? entry.label).any (·.value == entry.key) }

/-- Resolve every preview reference against the artifacts that will be written.
A node's default preview, which its graph node, links and relations open, must
resolve, and so must every reference whose target should have a preview. -/
def File.finalizePreviewReferences
    (file : File) (index : PreviewArtifactIndex) : Except String File := do
  let manifest := file.index
  for (label, key) in index.defaultKeys do
    unless index.resolves key.value do
      throw s!"the default preview of {label} does not resolve: {manifest.unavailableReason key.value}"
  let previews ← file.previews.mapM (Entry.finalizePreviewReferences index manifest)
  for row in file.nodes do
    let some primary := manifest.primaryEntry? row | continue
    if (index.defaultKey? row.label).isNone && !primary.isExternalMarkup then
      throw s!"node {row.label} has no default preview: {manifest.unavailableReason primary.key}"
  return { file with previews }

private def unsupportedManifestSchemaMessage (detail : String) : String :=
  s!"unsupported internal Blueprint manifest schema: {detail}; {manifestRegenerationHint}"

private def checkManifestInternalSchema (json : Json) : Except String Unit := do
  let versionJson ←
    match json.getObjVal? manifestInternalSchemaVersionField with
    | .ok value => pure value
    | .error _ =>
        .error <| unsupportedManifestSchemaMessage
          s!"missing `{manifestInternalSchemaVersionField}`"
  let version ←
    match fromJson? (α := Nat) versionJson with
    | .ok version => pure version
    | .error _ =>
        .error <| unsupportedManifestSchemaMessage
          s!"invalid `{manifestInternalSchemaVersionField}`; expected natural-number marker {manifestInternalSchemaVersion}"
  if version == manifestInternalSchemaVersion then
    pure ()
  else
    .error <| unsupportedManifestSchemaMessage
      s!"found `{manifestInternalSchemaVersionField}` {version}, expected {manifestInternalSchemaVersion}"

/-- Build and validate a manifest `Index` in one pass, checking key uniqueness
(matching browser `String.trim()` rules), catalog identity, preview selection,
native actions, completion counts, and realization document digests. -/
def Index.ofValidatedFile (file : File) : Except String Index := do
  let entriesByKey ← indexCheckedByKey "Blueprint manifest" file.previews (·.key)
  let mut nodesByLabel : Std.HashMap Name NodeRow := .emptyWithCapacity file.nodes.size
  for row in file.nodes do
    if nodesByLabel.contains row.label then
      throw "missing or duplicate Blueprint node rows"
    nodesByLabel := nodesByLabel.insert row.label row
  let mut groupsByLabel : Std.HashMap Name Relation.GroupMetadata := .emptyWithCapacity file.groups.size
  for group in file.groups do
    if groupsByLabel.contains group.label then
      throw s!"duplicate Blueprint group {group.label}"
    groupsByLabel := groupsByLabel.insert group.label group
  let index := ({ file, entriesByKey, nodesByLabel, groupsByLabel } : Index).withLazyPanels
  -- SiteNode.row chooses the primary resource. Check the persisted links in
  -- both directions without ranking the available facets again.
  let mut defaults := {}
  for entry in file.previews do
    if entry.defaultPreview then
      defaults ← recordDefault defaults entry.label.toString (some entry.targetKind)
    if entry.isBlueprintNodeTarget && !((index.nodesByLabel.get? entry.label).any (·.primaryKey.isSome)) then
      throw s!"missing primary resource for Blueprint node {entry.label}"
  let unfinished ← Realizations.Assessment.Completion.validateOutstanding file.frontier file.completion
  file.frontier.validateNativeActions
  -- Check every action role before the stage projection chooses the highest priority.
  for row in file.frontier.actions do
    let .finishNative key := row.action | continue
    let .declaration realization _ := key.subject | continue
    let some catalogRow := index.nodesByLabel[realization.node]? | continue
    let some assessment := catalogRow.assessment.filter (fun assessment =>
        assessment.hasNative && !assessment.isComplete)
      | throw s!"finishNative action requires an unfinished native assessment for {realization.node}"
    let consistent : Bool := match realization.role with
      | `statement => assessment.statement.any (!·.isLocallyComplete)
      | `implementation => assessment.implementation.any (!·.isLocallyComplete)
      | `proof => assessment.proof.any (!·.isLocallyComplete)
      | _ => false
    unless consistent do
      throw s!"finishNative {realization.role} action disagrees with the native assessment for {realization.node}"
  let stageMap := file.frontier.actionableStageMap
  for row in file.nodes do
    if let some counts := row.completion then
      unless counts.accountsFor (unfinished.getD row.label 0) do
        throw s!"node completion disagrees with outstanding requests for {row.label}"
    match row.primaryKey, row.bodyless with
    | some _, none =>
      unless (index.primaryEntry? row).any (·.isBlueprintNodeTarget) do
        throw s!"incorrect primary resource for Blueprint node {row.label}"
    | none, some data =>
      unless data.label == row.label && data.authoredLabel == labelString row.label do
        throw s!"incorrect bodyless metadata for Blueprint node {row.label}"
    | _, _ => throw s!"expected either a primary resource or bodyless metadata for Blueprint node {row.label}"
    if let some (.facet facet) := row.reference? then
      unless (index.facetEntry? row.label facet).isSome do
        throw s!"missing ordinary reference facet {PreviewCache.key row.label facet}"
    if let some assessment := row.assessment then
      if assessment.axiomLike && !assessment.hasNative then
        throw s!"prose-only node {row.label} cannot set axiomLike"
      let stage := stageMap.get? row.label
      let (statement, proof) := Graph.statusesForAssessment assessment stage
      if let some error := Graph.statusCoherenceError? statement proof stage then
        throw s!"incoherent status for Blueprint node {row.label}: {error}"
  RealizationDocuments.validate file.realizationDocuments file.frontier.documentDigests
  return index

/-- Check catalog identity, preview selection, native actions and completion counts. -/
def File.validateNodes (file : File) : Except String Unit :=
  discard <| Index.ofValidatedFile file

/-- Read and validate a saved site manifest, returning its reusable `Index`
without requiring callers to re-index after validation. -/
def readIndex (path : System.FilePath) : IO Index := do
  let json ← Internal.readJsonFile path "Blueprint manifest"
  let result : Except String Index := do
    checkManifestInternalSchema json
    discard <| json.getObjVal? "nodes"
    let file : File ← fromJson? json
    Index.ofValidatedFile file
  match result with
  | .ok index => return index
  | .error err => throw <| IO.userError s!"could not decode Blueprint manifest {path}: {err}"

/-- Read a saved site, checking its schema, references and cross-record invariants. -/
def readFile (path : System.FilePath) : IO File :=
  (·.file) <$> readIndex path

namespace HtmlCache

structure Index where
  file : File := {}
  entriesByKey : Std.HashMap String Entry := {}
deriving Inhabited

def Index.ofFile (file : File) : Index := {
  file
  entriesByKey := file.entries.foldl (fun entries entry => entries.insert (normalizePreviewKey entry.key) entry) {}
}

/-- Build and validate an HTML cache `Index`, matching browser `String.trim()`
key uniqueness and non-empty body checks. -/
def Index.ofValidatedFile (file : File) : Except String Index := do
  let entriesByKey ← indexCheckedByKey "Blueprint HTML cache" file.entries (·.key) fun idx entry => do
    if !entry.hasBody then
      throw s!"Blueprint HTML cache entry {idx} ({entry.key}) has empty html"
  return { file, entriesByKey }

def File.index (file : File) : Index :=
  Index.ofFile file

def Index.findEntry? (index : Index) (key : String) : Option Entry :=
  index.entriesByKey.get? (normalizePreviewKey key)

def Index.findHtml? (index : Index) (key : String) : Option String :=
  (index.findEntry? key).map (·.html)

def File.findHtml? (file : File) (key : String) : Option String :=
  file.index.findHtml? key

/-- Read and validate a saved HTML cache file, returning its reusable `Index`. -/
def readIndex (path : System.FilePath) : IO Index := do
  let file : File ← Internal.readJsonFileAs path "Blueprint HTML cache"
  match Index.ofValidatedFile file with
  | .ok index => return index
  | .error err => throw <| IO.userError s!"could not decode Blueprint HTML cache {path}: {err}"

def readFile (path : System.FilePath) : IO File :=
  (·.file) <$> readIndex path

end HtmlCache

end Informal.PreviewManifest
