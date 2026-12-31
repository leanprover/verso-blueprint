/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Data
public import VersoBlueprint.Lib.HtmlId
public import VersoBlueprint.Lib.PreviewKey
public import VersoBlueprint.Relation
public import VersoBlueprint.Realizations.Snapshot
public import VersoBlueprintRuntime.GraphDot

public section

namespace Informal.Graph

open Lean
open Informal Data

/-- Upstream-aligned statement-track status (node border). -/
inductive StatementStatus where
  | unassessed
  | blocked
  | ready
  | formalized
deriving Inhabited, Repr, DecidableEq, ToJson, FromJson

/-- Upstream-aligned background status (proof-track for theorem-like nodes). -/
inductive ProofStatus where
  | unassessed
  | none
  | incomplete
  | formalized
  | formalizedWithAncestors
deriving Inhabited, Repr, DecidableEq, ToJson, FromJson

/-- Project the native role standings and the selected frontier action onto the graph. -/
def statusesForAssessment (assessment : Validation.NodeAssessment)
    (actionableStage? : Option String) : StatementStatus × ProofStatus :=
  if !assessment.hasNative then
    (.unassessed, .unassessed)
  else
    let statement :=
      if assessment.statementLocallyComplete then .formalized
      else if actionableStage? == some "statement" || actionableStage? == some "implementation" then .ready
      else .blocked
    let locallyFormalized :=
      if assessment.statementLocallyComplete && assessment.isComplete then ProofStatus.formalizedWithAncestors
      else .formalized
    let proof := match assessment.proof with
      | some p => if p.isLocallyComplete then locallyFormalized else .incomplete
      | none => if assessment.implementation.any (·.isLocallyComplete) then locallyFormalized else .none
    (statement, proof)

/-!
See `doc/DESIGN_RATIONALE.md` for the human-readable graph
status/completion and warning/color mapping rationale.
-/

structure WarningFlags where
  unknownRef : Bool := false
deriving Inhabited, Repr, DecidableEq, ToJson

instance : FromJson WarningFlags where
  fromJson? json := do
    let fields ← json.getObj?
    unless fields.size == 1 do
      throw "warnings must contain exactly the boolean field unknownRef"
    return { unknownRef := ← json.getObjValAs? Bool "unknownRef" }

/-- Graphviz rank direction used by rendered Blueprint graph layouts. -/
inductive GraphDirection where
  | LR
  | RL
  | TB
  | BT
deriving Inhabited, Repr, BEq, FromJson, ToJson

/-- DOT `rankdir` token corresponding to a graph direction. -/
def GraphDirection.rankdir : GraphDirection → String
  | .LR => "LR"
  | .RL => "RL"
  | .TB => "TB"
  | .BT => "BT"

/-- Parse user-facing direction aliases accepted by `blueprint_graph`. -/
def GraphDirection.parse? (s : String) : Option GraphDirection :=
  match s.toLower with
  | "lr" | "left-right" | "horizontal" => some .LR
  | "rl" | "right-left" => some .RL
  | "tb" | "top-bottom" | "vertical" => some .TB
  | "bt" | "bottom-top" => some .BT
  | _ => none

/--
Options that affect Graphviz layout for rendered Blueprint graphs.

These options are stored in graph block payloads and serialized with render
variants, so update Lean producers and browser consumers together when their
shape changes.
-/
structure GraphOptions where
  /-- Graphviz rank direction. -/
  direction : GraphDirection := .TB
  /--
  Ask Graphviz to compact disconnected graph components before d3-graphviz fits
  the SVG into the canvas.
  -/
  pack : Bool := false
deriving Inhabited, Repr, BEq, FromJson, ToJson

/--
One rendered graph view.

The bundled renderer uses variants for the full graph, the synthetic group
overview, and per-group subgraphs. The `selectOnNodeId` and `hoverOnNodeId`
arrays describe variant transitions keyed by SVG node id, and
`previewKeyByNodeId` maps SVG nodes to manifest/cache-backed preview keys.
-/
structure GraphRenderVariant where
  /-- Stable key used by the graph view selector and variant links. -/
  key : String
  /-- Human-readable view label. -/
  label : String
  /-- DOT source for this view. -/
  dot : String
  /-- Initial layout options used to build the DOT source. -/
  options : GraphOptions := {}
  /-- Node ids that switch to another variant when selected. -/
  selectOnNodeId : Array (String × String) := #[]
  /-- Node ids that preview another variant on hover. -/
  hoverOnNodeId : Array (String × String) := #[]
  /-- Node ids that open manifest/cache-backed previews; nodes without such previews are omitted. -/
  previewKeyByNodeId : Array (String × String) := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson

/-- Direction order used by the bundled graph controls. -/
def allGraphDirections : Array GraphDirection := #[.TB, .LR, .RL, .BT]

/-- Public visual metadata for a graph node (render-facing DOT attributes). -/
abbrev NodeVisual := VersoBlueprint.Runtime.GraphDot.Visual

deriving instance ToJson, FromJson for VersoBlueprint.Runtime.GraphDot.Visual

/-- Axis represented by a dependency edge in the public graph API. -/
inductive EdgeAxis where
  | statement
  | proof
deriving Inhabited, Repr, DecidableEq, ToJson, FromJson

/-- Finalized public dependency edge data. Edges point from dependency source to dependent target. -/
structure EdgeData where
  source : Name
  target : Name
  axes : Array EdgeAxis := #[]
deriving Inhabited, Repr, DecidableEq, ToJson, FromJson

/-- Finalized public group metadata and its node-derived membership projection. -/
structure GroupData where
  label : Name
  title : String
  declared : Bool := false
  children : Array Name := #[]
deriving Inhabited, Repr, DecidableEq, ToJson, FromJson

/--
Public per-node graph data for Lean and browser consumers.

Use `statementStatus`, `proofStatus`, and `warnings` for semantics. `visual`
is provided only for renderers that want to reuse Blueprint's current graph
styling without reverse-engineering colors into statuses.
-/
structure NodeData where
  label : Name
  title : String
  displayLabel : String
  kind : Option Data.NodeKind := none
  parent : Option Name := none
  href : Option String := none
  /-- Selected manifest/cache-backed preview key for this node, if available. -/
  previewKey : Option PreviewKey := none
  /-- Deduplicated statement-axis topology; exact captured scopes and selectors live in `manifest.frontier.uses`. -/
  statementUses : Array Data.UseRef := #[]
  /-- Deduplicated proof-axis topology; exact captured scopes and selectors live in `manifest.frontier.uses`. -/
  proofUses : Array Data.UseRef := #[]
  /-- Canonical next step, omitted when a selected prerequisite blocks the relevant work. -/
  actionableStage : Option String := none
  statementStatus : StatementStatus := .unassessed
  proofStatus : ProofStatus := .unassessed
  warnings : WarningFlags := {}
  visual : NodeVisual
deriving Inhabited, Repr, ToJson, FromJson

/-- Check that the finalized status and actionability fields agree. -/
def statusCoherenceError? (statementStatus : StatementStatus) (proofStatus : ProofStatus)
    (actionableStage : Option String) : Option String := Id.run do
  if let some stage := actionableStage then
    unless Frontier.actionableStages.contains stage do
      return some s!"invalid actionable stage {stage}"
  if (statementStatus == .unassessed) != (proofStatus == .unassessed) then
    return some "statement and proof must agree on whether the node is unassessed"
  if statementStatus == .unassessed && actionableStage.isSome then
    return some "unassessed node cannot have an actionable stage"
  if proofStatus == .formalizedWithAncestors && statementStatus != .formalized then
    return some "proof formalized with ancestors requires a formalized statement"
  if (statementStatus == .ready) != (actionableStage == some "statement" || actionableStage == some "implementation") then
    return some "ready statement status requires a statement or implementation action and vice versa"
  if actionableStage == some "proof" && proofStatus != .incomplete then
    return some "actionable proof requires an incomplete proof"
  return none

/-- Check the status fields carried by this finalized graph node. -/
def NodeData.statusCoherenceError? (node : NodeData) : Option String :=
  Graph.statusCoherenceError? node.statementStatus node.proofStatus node.actionableStage

/-- Canonicalize duplicate dependency refs on each dependency axis. -/
private def NodeData.normalizeDependencies (node : NodeData) : NodeData :=
  {
    node with
      statementUses := Data.UseRef.mergeByLabel #[] node.statementUses
      proofUses := Data.UseRef.mergeByLabel #[] node.proofUses
  }

/--
Semantic graph input used before traversal finishes.

Topology exists only in `nodes`: dependencies live in `statementUses` and
`proofUses`, and membership lives in `parent`. Group records carry metadata but
no child projection. Select, filter, or merge this model, then cross the single
`finish` materialization boundary to obtain immutable public `GraphData`.
Traversal-aware callers use `GraphApi.finishData`, which enriches the model and
then delegates to `finish`.
-/
structure GraphModel where
  nodes : Array NodeData := #[]
  groupMetadata : Array Relation.GroupMetadata := #[]
deriving Inhabited, Repr, ToJson, FromJson

def graphDataSchemaVersion : Nat := 12

structure LegendSwatch where
  background : String := "#ffffff"
  borderColor : String := "#6b7280"
  borderWidth : Nat := 1
  borderStyle : String := "solid"
  borderRadius : String := "0.2rem"
deriving Inhabited, Repr, DecidableEq, ToJson, FromJson

structure LegendItem where
  label : String
  swatch? : Option LegendSwatch := none
deriving Inhabited, Repr, DecidableEq, ToJson, FromJson

structure LegendGroup where
  key : String
  title : String
  summary? : Option String := none
  items : Array LegendItem
deriving Inhabited, Repr, DecidableEq, ToJson, FromJson

/-- Legend content for a full or grouped graph view. -/
structure Legend where
  kind : String
  note : String
  groups : Array LegendGroup
deriving Repr, DecidableEq, ToJson, FromJson

/--
Finished graph data shared by Lean and browser clients.

The private constructor makes this a materialized final value rather than a
second mutable graph model. `edges`, group `children`, and topology-dependent
variant data are built together exactly once from a `GraphModel`. Public callers
can inspect them or convert back to `GraphModel`, but cannot update topology
while retaining stale projections.

`schemaVersion` is bumped for incompatible public JSON shapes or semantic
contracts.
-/
structure GraphData where
  private mk ::
  schemaVersion : Nat := graphDataSchemaVersion
  /-- Stable key identifying this graph block. -/
  key : String := "graph"
  nodes : Array NodeData := #[]
  edges : Array EdgeData := #[]
  groups : Array GroupData := #[]
  /-- Lean-selected legend sections for the full graph and, when present, its group view. -/
  legends : Array Legend := #[]
  /--
  Precomputed DOT render variants for the bundled browser graph renderer.

  Browser clients should use these variants instead of re-deriving DOT from
  graph topology in JavaScript. The semantic fields above are the current data
  interface for dashboards and audits. The private `GraphData` constructor ties
  these variants to the same finalized topology. The first variant is `full`;
  variant keys are unique, and select/hover mappings target keys in this array.
  -/
  variants : Array GraphRenderVariant := #[]
deriving Repr, ToJson

/-- Graph occurrence selection and options; project topology is stored once in RenderOverviews. -/
structure CachedGraphData where
  /-- Selected project labels: `none` selects the whole project, `some #[]` an empty graph. -/
  selection : Option (Array Name) := none
  options : GraphOptions
deriving Inhabited, Repr, ToJson, FromJson

/-- Recover a semantic model when finalized graph nodes must be selected or merged again. -/
def GraphData.toModel (data : GraphData) : GraphModel := {
  nodes := data.nodes
  groupMetadata := data.groups.map fun group => {
    label := group.label
    title := group.title
    declared := group.declared
  }
}

def LegendSwatch.inlineStyle (swatch : LegendSwatch) : String :=
  String.intercalate "; " [
    s!"background: {swatch.background}",
    s!"border-color: {swatch.borderColor}",
    s!"border-width: {swatch.borderWidth}px",
    s!"border-style: {swatch.borderStyle}",
    s!"border-radius: {swatch.borderRadius}"
  ]

def statementBorderBlockedColor : String := "#f59e0b"
def statementBorderUnassessedColor : String := "#6b7280"
def statementBorderReadyColor : String := "#2563eb"
def statementBorderFormalizedColor : String := "#16a34a"

def proofBackgroundNeutralColor : String := "#f8fafc"
def proofBackgroundIncompleteColor : String := "#fef3c7"
def proofBackgroundFormalizedColor : String := "#dcfce7"
def proofBackgroundFormalizedAncColor : String := "#166534"

def definitionBackgroundColor : String := "#ffffff"

def unresolvedFillColor : String := "#fee2e2"
def unresolvedBorderColor : String := "#b91c1c"
def unresolvedFontColor : String := "#7f1d1d"

def statementStatusBlockedText : String := "blocked"
def statementStatusUnassessedText : String := "unassessed"
def statementStatusReadyText : String := "ready to formalize"
def statementStatusFormalizedText : String := "formalized"

def proofStatusNoneText : String := "no proof status"
def proofStatusUnassessedText : String := "unassessed"
def proofStatusIncompleteText : String := "Lean code incomplete"
def proofStatusFormalizedText : String := "locally formalized"
def proofStatusFormalizedAncestorsText : String := "locally formalized + dependencies complete"

def warningHiddenInGroupViewText : String := "Warning markers are not shown individually in Group View"
def edgeMixedText : String := "Thicker solid/dashed: statement + proof deps"
def groupEdgeMixedText : String := "Thicker solid: statement + proof deps"
def graphLegendFullViewNote : String :=
  "Shape shows declaration kind, border shows statement status, fill shows proof status, and edge style separates statement from proof dependencies."

private def legendItem (label : String) (swatch? : Option LegendSwatch := none) : LegendItem :=
  { label, swatch? }

def graphLegendGroups : Array LegendGroup :=
  #[
    {
      key := "shape"
      title := "Shapes"
      summary? := some "Node outline shows whether the item is definition-like or theorem-like."
      items := #[
        legendItem "Definition" (some { borderRadius := "0.2rem" }),
        legendItem "Theorem / lemma / corollary" (some { borderRadius := "999px" })
      ]
    },
    {
      key := "statement"
      title := "Statement Border"
      summary? := some "Border color tracks unassessed, blocked, ready, or natively checked statements."
      items := #[
        legendItem "Unassessed" (some { borderColor := statementBorderUnassessedColor }),
        legendItem "Blocked" (some { borderColor := statementBorderBlockedColor }),
        legendItem "Ready to formalize" (some { borderColor := statementBorderReadyColor }),
        legendItem "Formalized" (some { borderColor := statementBorderFormalizedColor })
      ]
    },
    {
      key := "proof"
      title := "Proof Status"
      summary? := some "Fill color tracks native proof checks and selected prerequisites. Separate proof requests and reviews count toward node completion in the summary."
      items := #[
        legendItem proofStatusUnassessedText (some { background := proofBackgroundNeutralColor }),
        legendItem proofStatusNoneText (some { background := proofBackgroundNeutralColor }),
        legendItem proofStatusIncompleteText (some { background := proofBackgroundIncompleteColor }),
        legendItem proofStatusFormalizedText (some { background := proofBackgroundFormalizedColor }),
        legendItem proofStatusFormalizedAncestorsText
          (some { background := proofBackgroundFormalizedAncColor, borderColor := "#14532d" })
      ]
    },
    {
      key := "warning"
      title := "Warning Markers"
      summary? := some "An unresolved Blueprint reference has a red border and fill."
      items := #[
        legendItem "Unknown reference"
          (some { background := unresolvedFillColor, borderColor := unresolvedBorderColor })
      ]
    },
    {
      key := "edge"
      title := "Edges"
      summary? := some "Line style distinguishes statement dependencies from proof-only dependencies."
      items := #[
        legendItem "Solid: statement deps from theorem-like sources",
        legendItem "Dashed: statement deps from box-shaped sources",
        legendItem "Dotted: proof-only deps",
        legendItem edgeMixedText
      ]
    }
  ]

def graphLegendGroupViewNote : String :=
  "Group View uses tab-shaped aggregate group nodes; labels use group titles, colors are averaged over child nodes, and individual warning markers are hidden."

def groupGraphLegendGroups : Array LegendGroup :=
  #[
    {
      key := "group-view"
      title := "Group View"
      summary? := some "Group nodes summarize children instead of showing each declaration separately."
      items := #[
        legendItem "Tab nodes summarize grouped children",
        legendItem "Border/fill colors average child node status colors",
        legendItem warningHiddenInGroupViewText
      ]
    },
    {
      key := "group-edge"
      title := "Edges"
      summary? := some "Grouped edges compress many child edges into one aggregate connection."
      items := #[
        legendItem "Solid: at least one statement dep",
        legendItem "Dotted: proof-only deps",
        legendItem groupEdgeMixedText
      ]
    }
  ]

/-- Full-graph legend shared by the editor and browser graph. -/
def GraphModel.fullLegend : Legend := {
  kind := "full"
  note := graphLegendFullViewNote
  groups := graphLegendGroups }

private def groupLegend : Legend := {
  kind := "group"
  note := graphLegendGroupViewNote
  groups := groupGraphLegendGroups }

def statementStatusBorderColor : StatementStatus → String
  | .unassessed => statementBorderUnassessedColor
  | .blocked => statementBorderBlockedColor
  | .ready => statementBorderReadyColor
  | .formalized => statementBorderFormalizedColor

def proofStatusFillColor (kind : Data.NodeKind) : ProofStatus → String
  | .unassessed => proofBackgroundNeutralColor
  | .none =>
    if kind.isTheoremLike then proofBackgroundNeutralColor else definitionBackgroundColor
  | .incomplete => proofBackgroundIncompleteColor
  | .formalized => proofBackgroundFormalizedColor
  | .formalizedWithAncestors => proofBackgroundFormalizedAncColor

def proofStatusFontColor : ProofStatus → String
  | .formalizedWithAncestors => "#ffffff"
  | _ => "#111827"

def kindShape (kind : Data.NodeKind) : String :=
  if kind.isTheoremLike then "ellipse" else "box"

def StatementStatus.toText : StatementStatus → String
  | .unassessed => statementStatusUnassessedText
  | .blocked => statementStatusBlockedText
  | .ready => statementStatusReadyText
  | .formalized => statementStatusFormalizedText

def ProofStatus.toText : ProofStatus → String
  | .unassessed => proofStatusUnassessedText
  | .none => proofStatusNoneText
  | .incomplete => proofStatusIncompleteText
  | .formalized => proofStatusFormalizedText
  | .formalizedWithAncestors => proofStatusFormalizedAncestorsText

private def styledNodeVisual (kind : Data.NodeKind) (label : Name)
    (statement : StatementStatus) (proof : ProofStatus) (warnings : WarningFlags)
    (assessment? : Option Validation.NodeAssessment) : NodeVisual :=
  if warnings.unknownRef then
    {
      shape := "box"
      style := "filled"
      fillcolor := unresolvedFillColor
      color := unresolvedBorderColor
      penwidth := "2.2"
      fontcolor := unresolvedFontColor
      peripheries := 1
      gradientangle? := none
      tooltip? := some s!"Unknown reference: {Data.Label.publicString label}"
    }
  else
    let requirementTooltip := assessment?.toList.map (·.leanRequirementMessage)
    let proofText := if proof == .none && assessment?.any (!·.hasBodyRequirement) then
      "no native body check" else proof.toText
    let tooltipParts :=
      [s!"Statement: {statement.toText}", s!"Proof: {proofText}"] ++ requirementTooltip
    {
      shape := kindShape kind
      style := "filled"
      fillcolor := proofStatusFillColor kind proof
      color := statementStatusBorderColor statement
      penwidth := "2.2"
      fontcolor := proofStatusFontColor proof
      peripheries := 1
      gradientangle? := none
      tooltip? := some (String.intercalate " | " tooltipParts)
    }

private def expandLabels (snapshot : Realizations.Assessment.Snapshot) (roots : Array Name) : Array Name :=
  Id.run <| do
    let mut queue : Array Name := uniqueInOrder roots
    let mut enqueued : NameSet := queue.foldl (init := {}) fun acc label => acc.insert label
    let mut seen : NameSet := {}
    let mut idx : Nat := 0
    while idx < queue.size do
      let label := queue[idx]!
      idx := idx + 1
      if seen.contains label then
        continue
      seen := seen.insert label
      for use in snapshot.defaultVisibleUses label do
        let dep := use.reference.label
        if !enqueued.contains dep then
          queue := queue.push dep
          enqueued := enqueued.insert dep
    return queue

private def edgesForNode (node : NodeData) : Array EdgeData :=
  (Relation.byTarget node.statementUses node.proofUses).map fun (label, deps) => {
    source := label
    target := node.label
    axes := deps.map fun dep => match dep.facet with
      | .statement => .statement
      | .proof => .proof
  }

/-- A canonical model has one node per label. Each source has already
grouped its references by target, so the only graph-specific step is
restricting endpoints to the selected nodes. -/
private def edgesForGraph (nodes : Array NodeData)
    (known : NameSet := nodes.foldl (init := {}) fun acc node => acc.insert node.label) :
    Array EdgeData :=
  nodes.flatMap fun node => (edgesForNode node).filter fun edge => known.contains edge.source

private def graphParentChildren (nodes : Array NodeData) : Lean.NameMap (Array Name) :=
  nodes.foldl (init := ({} : Lean.NameMap (Array Name))) fun acc node =>
    match node.parent with
    | none => acc
    | some parent =>
      let children := acc.getD parent #[]
      if children.contains node.label then acc else acc.insert parent (children.push node.label)

private def groupViewParents (nodes : Array NodeData) : Array Name :=
  (graphParentChildren nodes).toArray.filterMap fun (parent, children) =>
    if children.size > 1 then some parent else none

private def GraphModel.legendsFor (hasGroupView : Bool) : Array Legend :=
  if hasGroupView then #[fullLegend, groupLegend] else #[fullLegend]

private def graphNodeParents (nodes : Array NodeData) : Lean.NameMap Name :=
  nodes.foldl (init := ({} : Lean.NameMap Name)) fun acc node =>
    match node.parent with
    | none => acc
    | some parent => acc.insert node.label parent

private def groupTitle (groupTitles : Lean.NameMap String) (parent : Name) : String :=
  let fallback := Data.Label.publicString parent
  let title := (groupTitles.getD parent fallback).trimAscii.toString
  if title.isEmpty then fallback else title

private def groupMetadataFromTitles (groupTitles : Array (Name × String)) : Array Relation.GroupMetadata :=
  groupTitles.map fun (label, title) => {
    label
    title
    declared := true
  }

private def normalizeGroupMetadata (group : Relation.GroupMetadata) : Relation.GroupMetadata :=
  let title := group.title.trimAscii.toString
  {
    group with
      title := if title.isEmpty then Data.Label.publicString group.label else title
  }

/--
Merge duplicate group metadata records without consulting their derived child
arrays. The first declared record wins; a later declared record replaces an
earlier undeclared fallback.
-/
private def groupMetadataMap (groups : Array Relation.GroupMetadata) : Lean.NameMap Relation.GroupMetadata :=
  groups.foldl (init := ({} : Lean.NameMap Relation.GroupMetadata)) fun acc incoming =>
    let incoming := normalizeGroupMetadata incoming
    match acc.get? incoming.label with
    | none => acc.insert incoming.label incoming
    | some current =>
      let preferred := if !current.declared && incoming.declared then incoming else current
      acc.insert incoming.label {
        preferred with
          declared := current.declared || incoming.declared
      }

private def canonicalNodes (nodes : Array NodeData) : Array NodeData :=
  let (_, nodes) := nodes.foldl
    (init := (({} : Lean.NameSet), (#[] : Array NodeData))) fun (seen, nodes) node =>
      if seen.contains node.label then
        (seen, nodes)
      else
        (seen.insert node.label, nodes.push node.normalizeDependencies)
  nodes

/--
Canonicalize only the authoritative semantic model before caching or finishing.

The first node for a label is retained, dependency refs are deduplicated, and
group metadata is merged by label. No edge, child, or render projection exists
at this stage.
-/
def GraphModel.canonicalize (model : GraphModel) : GraphModel := {
  nodes := canonicalNodes model.nodes
  groupMetadata := (groupMetadataMap model.groupMetadata).toArray.map (·.2)
}

/--
Merge two semantic graph models, selecting the preferred model's complete node
record whenever both models contain the same label.

Dependencies and parent membership are deliberately not merged field by field:
they are topology owned by the selected node. Group metadata is combined by
label, preferring declared metadata over an undeclared fallback, and every
derived projection is left to the later `finish` boundary.
-/
def GraphModel.mergePreferLeft (preferred fallback : GraphModel) : GraphModel :=
  ({
    nodes := preferred.nodes ++ fallback.nodes
    groupMetadata := preferred.groupMetadata ++ fallback.groupMetadata
  } : GraphModel).canonicalize

/--
Induce a submodel keeping only nodes in `keep` and group metadata referenced by
those nodes' parents.

Node dependency lists stay intact; derived edges (`edgesForGraph`, `GraphDot.renderVariantDot`)
automatically drop endpoints outside the induced node set.
-/
def GraphModel.induce (model : GraphModel) (keep : NameSet) : GraphModel :=
  let model := model.canonicalize
  let nodes := model.nodes.filter fun node => keep.contains node.label
  let retainedParents : NameSet :=
    nodes.foldl (init := ({} : NameSet)) fun acc node =>
      match node.parent with
      | some parent => acc.insert parent
      | none => acc
  let groupMetadata := model.groupMetadata.filter fun group => retainedParents.contains group.label
  { nodes, groupMetadata }

private def collectKHopCone (adj : NameMap (Array Name)) (seeds : Array Name) (hops : Nat) :
    NameSet :=
  let initial : NameSet := seeds.foldl (init := ({} : NameSet)) fun acc seed => acc.insert seed
  go hops initial seeds
where
  go : Nat → NameSet → Array Name → NameSet
    | 0, visited, _ => visited
    | hops + 1, visited, frontier =>
      if frontier.isEmpty then
        visited
      else
        let (visited, nextFrontier) :=
          frontier.foldl (init := (visited, (#[] : Array Name))) fun (visited, next) node =>
            (adj.getD node #[]).foldl (init := (visited, next)) fun (visited, next) neighbor =>
              if visited.contains neighbor then
                (visited, next)
              else
                (visited.insert neighbor, next.push neighbor)
        go hops visited nextFrontier

/--
Select the directed k-hop neighborhood around `seeds`.

Follows prerequisite edges (`statementUses` and `proofUses`) up to
`upstreamHops` steps and dependent edges (reverse dependencies) up to
`downstreamHops` steps, avoiding hub expansion across unrelated siblings.
Seeds absent from `model` are ignored.
-/
def GraphModel.neighborhoodOf (model : GraphModel) (seeds : Array Name)
    (upstreamHops : Nat) (downstreamHops : Nat := upstreamHops) : GraphModel :=
  let model := model.canonicalize
  let known : NameSet := model.nodes.foldl (init := ({} : NameSet)) fun acc node =>
    acc.insert node.label
  let validSeeds := seeds.filter known.contains
  if validSeeds.isEmpty then
    {}
  else Id.run do
    let mut upstream : NameMap (Array Name) := {}
    let mut downstream : NameMap (Array Name) := {}
    for edge in edgesForGraph model.nodes known do
      if edge.source != edge.target then
        upstream := upstream.alter edge.target fun deps => some ((deps.getD #[]).push edge.source)
        downstream := downstream.alter edge.source fun deps => some ((deps.getD #[]).push edge.target)
    let upSet := collectKHopCone upstream validSeeds upstreamHops
    let downSet := collectKHopCone downstream validSeeds downstreamHops
    let selected := downSet.foldl (init := upSet) fun acc label => acc.insert label
    return model.induce selected

/-- Select the symmetric directed `hops`-hop neighborhood around a single `focus` node. -/
def GraphModel.neighborhood (model : GraphModel) (focus : Name) (hops : Nat) : GraphModel :=
  model.neighborhoodOf #[focus] hops hops

/--
Derive group membership from node parents while retaining group title and
declaration metadata. Metadata for groups with no selected children is omitted.
-/
private def groupDataForGraphFromMetadata (nodes : Array NodeData) (groups : Array Relation.GroupMetadata) :
    Array GroupData :=
  let metadata := groupMetadataMap groups
  graphParentChildren nodes |>.toArray
    |>.map (fun (parent, children) =>
      match metadata.get? parent with
      | some group => {
          label := group.label
          title := group.title
          declared := group.declared
          children
        }
      | none => {
          label := parent
          title := Data.Label.publicString parent
          declared := false
          children
        })
    |>.qsort fun a b =>
      a.title < b.title || (a.title == b.title && a.label.toString < b.label.toString)

/-- Replace an empty or Lean-quoted fallback title with the readable public label spelling. -/
private def readableFallbackTitle (label : Name) (text : String) : String :=
  let trimmed := text.trimAscii.toString
  if trimmed.isEmpty || trimmed == label.toString then
    Data.Label.publicString label
  else
    trimmed

private def nodeTitle (resolveTitle? : Name → Option String) (label : Name) (fallback : String) : String :=
  match resolveTitle? label with
  | some title =>
    let title := title.trimAscii.toString
    if title.isEmpty then readableFallbackTitle label fallback else title
  | none =>
    readableFallbackTitle label fallback

/-- Build a styled `NodeData` record from semantic metadata, dependencies, optional assessment,
and frontier-derived actionable stage. -/
def NodeData.ofMetadata
    (label : Name)
    (title : String)
    (displayLabel : String := title)
    (kind : Option Data.NodeKind := none)
    (parent : Option Name := none)
    (href : Option String := none)
    (previewKey : Option PreviewKey := none)
    (statementUses : Array Data.UseRef := #[])
    (proofUses : Array Data.UseRef := #[])
    (assessment : Option Validation.NodeAssessment := none)
    (actionableStage : Option String := none)
    (warnings : WarningFlags := {}) : NodeData :=
  let (statementStatus, proofStatus) :=
    (assessment.map (statusesForAssessment · actionableStage)).getD (.unassessed, .unassessed)
  let visualKind := kind.getD .definition
  {
    label
    title
    displayLabel
    kind
    parent
    href
    previewKey
    statementUses
    proofUses
    actionableStage
    statementStatus
    proofStatus
    warnings
    visual := styledNodeVisual visualKind label statementStatus proofStatus warnings assessment
  }

private def capturedNodeData
    (snapshot : Realizations.Assessment.Snapshot)
    (assessmentFor : Name → Validation.NodeAssessment)
    (actionableStages : NameMap String)
    (resolveHref? : Name → Option String)
    (resolveTitle? : Name → Option String)
    (label : Name) : NodeData :=
  match snapshot.registry.nodes.find? (·.label == label) with
  | some node =>
    let assessment := assessmentFor label
    let title := nodeTitle resolveTitle? label node.title
    NodeData.ofMetadata label title
      (displayLabel := title)
      (kind := some node.kind)
      (parent := node.parent)
      (href := resolveHref? label)
      (previewKey := PreviewKey.ofString? (PreviewCache.statementKey label))
      (statementUses := snapshot.defaultGraphUses label `statement)
      (proofUses := snapshot.defaultGraphUses label `proof)
      (assessment := some assessment)
      (actionableStage := actionableStages.get? label)
  | none =>
    let readable := Data.Label.publicString label
    NodeData.ofMetadata label (nodeTitle resolveTitle? label readable)
      (displayLabel := readable)
      (href := resolveHref? label)
      (previewKey := PreviewKey.ofString? (PreviewCache.statementKey label))
      (warnings := { unknownRef := true })

def buildModel
    (snapshot : Realizations.Assessment.Snapshot)
    (roots : Array Name)
    (resolveHref? : Name → Option String := fun _ => none)
    (resolveTitle? : Name → Option String := fun _ => none)
    (groupTitles : Array (Name × String) := #[])
    (assessmentFor : Name → Validation.NodeAssessment := snapshot.assessmentFor)
    (actionableStages : NameMap String := snapshot.actionableStageMap) : GraphModel :=
  {
    nodes := (expandLabels snapshot roots).map (capturedNodeData snapshot assessmentFor actionableStages resolveHref? resolveTitle?)
    groupMetadata := groupMetadataFromTitles groupTitles
  }

def escapeDotString (s : String) : String :=
  VersoBlueprint.Runtime.GraphDot.escapeDotString s

def graphNodeSvgId (label : Name) : String :=
  VersoBlueprint.Runtime.GraphDot.nodeSvgId (toString label)

/-- Common DOT header for rendered Blueprint graphs.

`pack=true` keeps disconnected graph components compact before d3-graphviz fits
the SVG into the canvas. Without it, sparse multi-component graphs can be
placed far from the top of the viewport after variant or direction switches.
-/
def graphDotHeader (options : GraphOptions := {}) (bgcolor : String := "white") : String :=
  VersoBlueprint.Runtime.GraphDot.graphDotHeader {
    direction := options.direction.rankdir
    pack := options.pack
    bgcolor
  }

private def toDotNode (node : NodeData) (cssClass? : Option String := none) :
    VersoBlueprint.Runtime.GraphDot.Node := {
  label := toString node.label
  displayLabel := node.displayLabel
  parent? := node.parent.map toString
  href? := node.href
  cssClass?
  visual := node.visual
}

private def toDotEdge (edge : EdgeData) : VersoBlueprint.Runtime.GraphDot.Edge := {
  source := toString edge.source
  target := toString edge.target
  hasStatement := edge.axes.contains .statement
  hasProof := edge.axes.contains .proof
}

private def toDotGroup (group : GroupData) : VersoBlueprint.Runtime.GraphDot.Group := {
  label := toString group.label
  title := group.title
}

private def mkDotInput (nodes : Array NodeData) (edges : Array EdgeData) (groups : Array GroupData)
    (nodeClass? : Option (NodeData → String) := none) :
    VersoBlueprint.Runtime.GraphDot.Input := {
  nodes := nodes.map fun node => toDotNode node (nodeClass?.map (· node))
  edges := edges.map toDotEdge
  groups := groups.map toDotGroup
}

private def toDotOptions (options : GraphOptions)
    (bgcolor : String := "white") (includeLinks : Bool := true) :
    VersoBlueprint.Runtime.GraphDot.Options := {
  direction := options.direction.rankdir
  pack := options.pack
  bgcolor
  includeLinks
}

/-- Project a semantic graph model into the shared pure DOT emitter input. -/
def GraphModel.toDotInput (model : GraphModel)
    (nodeClass? : Option (NodeData → String) := none) :
    VersoBlueprint.Runtime.GraphDot.Input :=
  let model := model.canonicalize
  let edges := edgesForGraph model.nodes
  let groups := groupDataForGraphFromMetadata model.nodes model.groupMetadata
  mkDotInput model.nodes edges groups nodeClass?

/-- Project finalized graph data into the shared pure DOT emitter input. -/
def GraphData.toDotInput (data : GraphData)
    (nodeClass? : Option (NodeData → String) := none) :
    VersoBlueprint.Runtime.GraphDot.Input :=
  mkDotInput data.nodes data.edges data.groups nodeClass?

/-- Render a semantic graph model directly for standalone or editor DOT consumers. -/
def GraphModel.toDotWith (model : GraphModel) (options : GraphOptions := {})
    (bgcolor : String := "white") (includeLinks : Bool := true)
    (nodeClass? : Option (NodeData → String) := none) : String :=
  VersoBlueprint.Runtime.GraphDot.renderVariantDot
    (model.toDotInput nodeClass?)
    "full"
    (toDotOptions options bgcolor includeLinks)

/-- Stable key for the synthetic group overview variant. -/
def groupVariantKey : String := "group"
private def parentVariantKey (parent : Name) : String := s!"parent:{parent}"

private def nodeHasAncestorParent (parentMap : Lean.NameMap Name) (label ancestor : Name) : Bool :=
  Id.run <| do
    let mut current := label
    let mut seen : Lean.NameSet := {}
    let mut fuel := parentMap.toArray.size + 1
    while fuel > 0 do
      fuel := fuel - 1
      match parentMap.get? current with
      | none => return false
      | some parent =>
        if parent == ancestor then
          return true
        if seen.contains parent then
          return false
        seen := seen.insert parent
        current := parent
    return false

private def subgraphForParent (nodes : Array NodeData) (parent : Name) : Array NodeData :=
  let parentMap := graphNodeParents nodes
  nodes.filter fun node =>
    node.label == parent || nodeHasAncestorParent parentMap node.label parent

/--
Build the render variants for the bundled graph UI.

Graphs without multi-child groups produce just the full graph variant. Grouped
graphs additionally produce a synthetic group overview and one focused subgraph
per parent group.
-/
private def mkGraphVariants (nodes : Array NodeData) (parents : Array Name) (options : GraphOptions)
    (groupTitles : Lean.NameMap String)
    (dotInput : VersoBlueprint.Runtime.GraphDot.Input)
    (previewKeyForLabel : Name → Option PreviewKey := fun _ => none) :
    Array GraphRenderVariant :=
  let previewKeyByNodeId (nodes : Array NodeData) : Array (String × String) :=
    nodes.filterMap fun node =>
      previewKeyForLabel node.label |>.map fun previewKey =>
        (graphNodeSvgId node.label, toString previewKey)
  let dotOpts := toDotOptions options
  let parents := parents.qsort fun a b =>
    let ta := groupTitle groupTitles a
    let tb := groupTitle groupTitles b
    ta < tb || (ta == tb && a.toString < b.toString)
  if parents.isEmpty then
    #[{
      key := "full"
      label := "Full Graph"
      dot := VersoBlueprint.Runtime.GraphDot.renderVariantDot dotInput "full" dotOpts
      options
      selectOnNodeId := #[]
      hoverOnNodeId := #[]
      previewKeyByNodeId := previewKeyByNodeId nodes
    }]
  else
    let parentVariantRefs := parents.map (fun parent => (graphNodeSvgId parent, parentVariantKey parent))
    let groupVariant : GraphRenderVariant := {
      key := groupVariantKey
      label := "Group View"
      dot := VersoBlueprint.Runtime.GraphDot.renderVariantDot dotInput groupVariantKey dotOpts
      options
      selectOnNodeId := parentVariantRefs
      hoverOnNodeId := parentVariantRefs
      previewKeyByNodeId := #[]
    }
    let fullVariant : GraphRenderVariant := {
      key := "full"
      label := "Full Graph"
      dot := VersoBlueprint.Runtime.GraphDot.renderVariantDot dotInput "full" dotOpts
      options
      selectOnNodeId := #[]
      hoverOnNodeId := #[]
      previewKeyByNodeId := previewKeyByNodeId nodes
    }
    let parentVariants := parents.map fun parent =>
      let parentSubgraph := subgraphForParent nodes parent
      let title := groupTitle groupTitles parent
      let key := parentVariantKey parent
      {
        key
        label := title
        dot := VersoBlueprint.Runtime.GraphDot.renderVariantDot dotInput key dotOpts
        options
        selectOnNodeId := #[]
        hoverOnNodeId := #[]
        previewKeyByNodeId := previewKeyByNodeId parentSubgraph
      }
    #[fullVariant, groupVariant] ++ parentVariants

/-- Finish a semantic model by materializing every public projection and render
variant once, preserving the model's statuses and actionability. -/
def GraphModel.finish (model : GraphModel) (key : String) (options : GraphOptions) : GraphData :=
  let model := model.canonicalize
  let nodes := model.nodes
  let edges := edgesForGraph nodes
  let groups := groupDataForGraphFromMetadata nodes model.groupMetadata
  let groupTitles := groups.foldl (init := ({} : Lean.NameMap String)) fun acc group =>
    acc.insert group.label group.title
  let previewKeys := nodes.foldl (init := ({} : Lean.NameMap PreviewKey)) fun acc node =>
    match node.previewKey with
    | some key => acc.insert node.label key
    | none => acc
  let parents := groupViewParents nodes
  let dotInput := mkDotInput nodes edges groups
  let variants := mkGraphVariants nodes parents options groupTitles dotInput previewKeys.get?
  let legends := GraphModel.legendsFor !parents.isEmpty
  {
    schemaVersion := graphDataSchemaVersion
    key
    nodes
    edges
    groups
    legends
    variants
  }

private structure GraphDataJson where
  schemaVersion : Nat
  key : String
  nodes : Array NodeData
  edges : Array EdgeData
  groups : Array GroupData
  legends : Array Legend
  variants : Array GraphRenderVariant
deriving FromJson

/-- Decode only finalized graph records whose materialized projections agree. -/
def GraphData.fromJsonValue? (json : Json) : Except String GraphData := do
  if let .ok rawNodes := json.getObjValAs? (Array Json) "nodes" then
    for rawNode in rawNodes do
      if (rawNode.getObjVal? "assessment").isOk then
        throw "finalized graph node must omit the retired assessment field"
      unless (rawNode.getObjVal? "actionableStage").isOk do
        throw "finalized graph node must explicitly include actionableStage"
  let decoded ← fromJson? (α := GraphDataJson) json
  if decoded.schemaVersion != graphDataSchemaVersion then
    throw s!"unsupported graph schema version {decoded.schemaVersion}; expected {graphDataSchemaVersion}"
  let metadata : Array Relation.GroupMetadata := decoded.groups.map fun group => {
    label := group.label
    title := group.title
    declared := group.declared
  }
  let model : GraphModel := { nodes := decoded.nodes, groupMetadata := metadata }
  let canonical := model.canonicalize
  if canonical.nodes.size != decoded.nodes.size then
    throw "finalized graph contains duplicate node labels"
  let dependenciesAreCanonical := decoded.nodes.all fun node =>
    let normalized := node.normalizeDependencies
    node.statementUses == normalized.statementUses && node.proofUses == normalized.proofUses
  if !dependenciesAreCanonical then
    throw "finalized graph contains duplicate dependency refs"
  for node in decoded.nodes do
    if let some error := node.statusCoherenceError? then
      throw s!"graph node {node.label}: {error}"
  let some firstVariant := decoded.variants[0]?
    | throw "finalized graph contains no render variants"
  let expected := model.finish decoded.key firstVariant.options
  if decoded.edges != expected.edges then
    throw "finalized graph edges disagree with node dependencies"
  if decoded.groups != expected.groups then
    throw "finalized graph group children disagree with node parents"
  if decoded.legends != expected.legends then
    throw "finalized graph legends disagree with its nodes or variants"
  if decoded.variants != expected.variants then
    throw "finalized graph variants disagree with node topology or preview references"
  pure {
    schemaVersion := decoded.schemaVersion
    key := decoded.key
    nodes := decoded.nodes
    edges := decoded.edges
    groups := decoded.groups
    legends := decoded.legends
    variants := decoded.variants
  }

instance : FromJson GraphData where
  fromJson? := GraphData.fromJsonValue?

end Informal.Graph
