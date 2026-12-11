/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.Data
import VersoBlueprint.Lib.HtmlId
import VersoBlueprint.Lib.PreviewKey
import VersoBlueprint.PreviewCache
import VersoBlueprint.Realizations.Capture
import VersoBlueprintRuntime.GraphTheme

deriving instance Lean.ToJson, Lean.FromJson for VersoBlueprint.GraphTheme

namespace Informal.Graph

open Lean
open Informal Data

/-- Upstream-aligned statement-track status (node border). -/
inductive StatementStatus where
  | unassessed
  | blocked
  | ready
  | formalized
deriving Inhabited, Repr, DecidableEq, ToJson, FromJson, Quote

/-- Upstream-aligned background status (proof-track for theorem-like nodes). -/
inductive ProofStatus where
  | unassessed
  | none
  | incomplete
  | formalized
  | formalizedWithAncestors
deriving Inhabited, Repr, DecidableEq, ToJson, FromJson, Quote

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
deriving Inhabited, Repr, DecidableEq, ToJson, Quote

instance : FromJson WarningFlags where
  fromJson? json := do
    let fields ← json.getObj?
    unless fields.size == 1 do
      throw "warnings must contain exactly the boolean field unknownRef"
    return { unknownRef := ← json.getObjValAs? Bool "unknownRef" }

structure GraphNode (Ref : Type) where
  label : Name
  displayLabel? : Option String := none
  deps : Array Name
  proofDeps : Array Name := #[]
  parent? : Option Name := none
  shape : String := "box"
  style : String := "filled"
  fillcolor : String
  color : String := "#6b7280"
  penwidth : String := "1.8"
  fontcolor : String := "#111827"
  peripheries : Nat := 1
  gradientangle? : Option String := none
  tooltip? : Option String := none
  ref? : Option Ref := none
deriving Inhabited, Repr, ToJson, FromJson

instance [Quote Ref] : Quote (GraphNode Ref) where
  quote n := Syntax.mkCApp ``GraphNode.mk
    #[
      quote n.label, quote n.displayLabel?, quote n.deps, quote n.proofDeps, quote n.parent?, quote n.shape,
      quote n.style, quote n.fillcolor, quote n.color, quote n.penwidth, quote n.fontcolor, quote n.peripheries,
      quote n.gradientangle?, quote n.tooltip?, quote n.ref?
    ]

abbrev Graph (Ref : Type) := Array (GraphNode Ref)

def GraphNode.displayLabel (node : GraphNode Ref) : String :=
  node.displayLabel?.getD (Data.Label.publicString node.label)

/-- Graphviz rank direction used by rendered Blueprint graph layouts. -/
inductive GraphDirection where
  | LR
  | RL
  | TB
  | BT
deriving Inhabited, Repr, BEq, FromJson, ToJson, Quote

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
deriving Inhabited, Repr, BEq, FromJson, ToJson, Quote

private def graphPackAttr (pack : Bool) : String :=
  if pack then "true" else "false"

/--
DOT rendering style knobs shared by page graphs and compact widget graphs.

This is a rendering implementation detail, not part of the public graph-data
schema. It lets all DOT emitters share one header template while preserving
surface-specific sizing.
-/
structure GraphDotStyle where
  /-- Node font size used in the DOT header. -/
  nodeFontSize : String := "10"
  /-- Node margin used in the DOT header. -/
  nodeMargin : String := "0.08,0.04"
  /-- Default node stroke width used in the DOT header. -/
  nodePenwidth : String := "1.8"
  /-- Default edge arrow size used in the DOT header. -/
  edgeArrowsize : String := "0.6"
  /-- Default edge stroke width used in the DOT header. -/
  edgePenwidth : String := "1"
  /-- Whether to emit the Graphviz `pack` attribute. -/
  includePack : Bool := true
  /-- Canvas background color emitted as Graphviz `bgcolor`. -/
  bgcolor : String := "white"
  /-- Color theme applied to nodes, edges, and group clusters during DOT emission. -/
  theme : VersoBlueprint.GraphTheme := .light
deriving Inhabited, BEq

/-- Smaller DOT styling for embedded graph panels. -/
def GraphDotStyle.compact : GraphDotStyle := {
  nodeFontSize := "9"
  nodeMargin := "0.05,0.03"
  nodePenwidth := "1.4"
  edgeArrowsize := "0.5"
  edgePenwidth := "0.9"
  includePack := false
}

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
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- Direction order used by the bundled graph controls. -/
def allGraphDirections : Array GraphDirection := #[.TB, .LR, .RL, .BT]

/--
Public visual metadata for a graph node.

This mirrors the render-facing DOT attributes without exposing the generic
`GraphNode Ref` type in cached/public JSON schemas.
-/
structure NodeVisual where
  shape : String := "box"
  style : String := "filled"
  fillcolor : String
  color : String := "#6b7280"
  penwidth : String := "1.8"
  fontcolor : String := "#111827"
  peripheries : Nat := 1
  gradientangle? : Option String := none
  tooltip? : Option String := none
deriving Inhabited, Repr, DecidableEq, ToJson, FromJson, Quote

def NodeVisual.ofGraphNode (node : GraphNode Ref) : NodeVisual := {
  shape := node.shape
  style := node.style
  fillcolor := node.fillcolor
  color := node.color
  penwidth := node.penwidth
  fontcolor := node.fontcolor
  peripheries := node.peripheries
  gradientangle? := node.gradientangle?
  tooltip? := node.tooltip?
}

/-- Axis represented by a dependency edge in the public graph API. -/
inductive EdgeAxis where
  | statement
  | proof
deriving Inhabited, Repr, DecidableEq, ToJson, FromJson, Quote

/-- Finalized public dependency edge data. Edges point from dependency source to dependent target. -/
structure EdgeData where
  source : Name
  target : Name
  axes : Array EdgeAxis := #[]
deriving Inhabited, Repr, DecidableEq, ToJson, FromJson, Quote

/-- Group metadata carried by a semantic graph model before membership is derived. -/
structure GroupMetadata where
  label : Name
  title : String
  declared : Bool := false
deriving Inhabited, Repr, DecidableEq, ToJson, FromJson, Quote

/-- Finalized public group metadata and its node-derived membership projection. -/
structure GroupData where
  label : Name
  title : String
  declared : Bool := false
  children : Array Name := #[]
deriving Inhabited, Repr, DecidableEq, ToJson, FromJson, Quote

/--
Public per-node graph data for Lean, manifest, and browser consumers.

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
deriving Inhabited, Repr, ToJson, FromJson, Quote

/-- The next actionable formalization stage represented by this finalized graph node. -/
def NodeData.actionableStage? (node : NodeData) : Option String := do
  node.actionableStage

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
  groupMetadata : Array GroupMetadata := #[]
deriving Inhabited, Repr, ToJson, FromJson, Quote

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
Finished graph data shared by Lean, generated manifests, and browser clients.

The private constructor makes this a materialized final value rather than a
second mutable graph model. `edges`, group `children`, and topology-dependent
variant data are built together exactly once from a `GraphModel`. Public callers
can inspect them or convert back to `GraphModel`, but cannot update topology
while retaining stale projections. Preview keys may subsequently be filtered
against the emitted manifest/cache pair by `filterPreviewReferences`; that
synchronized post-pass does not reopen topology or change DOT.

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

  Manifest clients should use these variants instead of re-deriving DOT from
  graph topology in JavaScript. The semantic fields above are the current data
  interface for dashboards and audits. The private `GraphData` constructor ties
  these variants to the same finalized topology. The first variant is `full`;
  variant keys are unique, and select/hover mappings target keys in this array.
  -/
  variants : Array GraphRenderVariant := #[]
deriving Repr, ToJson

/-- Graph occurrence selection and options; project topology is stored once in RenderOverviews. -/
structure CachedGraphData where
  /-- `none` selects the captured project graph; `some` supplies a custom graph. -/
  model : Option GraphModel := none
  options : GraphOptions
deriving Inhabited, Repr, ToJson, FromJson, Quote

private def NodeData.toGraphNode (node : NodeData) : GraphNode String :=
  {
    label := node.label
    displayLabel? := some node.displayLabel
    deps := node.statementUses.map (fun useRef => (useRef.label : Name))
    proofDeps := node.proofUses.map (fun useRef => (useRef.label : Name))
    parent? := node.parent
    shape := node.visual.shape
    style := node.visual.style
    fillcolor := node.visual.fillcolor
    color := node.visual.color
    penwidth := node.visual.penwidth
    fontcolor := node.visual.fontcolor
    peripheries := node.visual.peripheries
    gradientangle? := node.visual.gradientangle?
    tooltip? := node.visual.tooltip?
    ref? := node.href
  }

/-- Build render topology exclusively from the authoritative node fields. -/
private def GraphModel.toGraph (model : GraphModel) : Graph String :=
  model.nodes.map NodeData.toGraphNode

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

def statementBorderBlockedColor : String := VersoBlueprint.GraphPalette.light.statementBorderBlocked
def statementBorderUnassessedColor : String := VersoBlueprint.GraphPalette.light.statementBorderUnassessed
def statementBorderReadyColor : String := VersoBlueprint.GraphPalette.light.statementBorderReady
def statementBorderFormalizedColor : String := VersoBlueprint.GraphPalette.light.statementBorderFormalized

def proofBackgroundNeutralColor : String := VersoBlueprint.GraphPalette.light.proofBgNeutral
def proofBackgroundIncompleteColor : String := VersoBlueprint.GraphPalette.light.proofBgIncomplete
def proofBackgroundFormalizedColor : String := VersoBlueprint.GraphPalette.light.proofBgFormalized
def proofBackgroundFormalizedAncColor : String := VersoBlueprint.GraphPalette.light.proofBgFormalizedAnc

def definitionBackgroundColor : String := VersoBlueprint.GraphPalette.light.definitionBg

def unresolvedFillColor : String := VersoBlueprint.GraphPalette.light.unresolvedFill
def unresolvedBorderColor : String := VersoBlueprint.GraphPalette.light.unresolvedBorder
def unresolvedFontColor : String := VersoBlueprint.GraphPalette.light.unresolvedFont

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
      summary? := some "Fill color tracks native proof checks and selected prerequisites."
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

def statementStatusBorderColorFor (palette : VersoBlueprint.GraphPalette) : StatementStatus → String
  | .unassessed => palette.statementBorderUnassessed
  | .blocked => palette.statementBorderBlocked
  | .ready => palette.statementBorderReady
  | .formalized => palette.statementBorderFormalized

def statementStatusBorderColor : StatementStatus → String :=
  statementStatusBorderColorFor .light

def proofStatusFillColorFor (palette : VersoBlueprint.GraphPalette) (isTheoremLike : Bool) :
    ProofStatus → String
  | .unassessed => palette.proofBgNeutral
  | .none => if isTheoremLike then palette.proofBgNeutral else palette.definitionBg
  | .incomplete => palette.proofBgIncomplete
  | .formalized => palette.proofBgFormalized
  | .formalizedWithAncestors => palette.proofBgFormalizedAnc

def proofStatusFillColor (kind : Data.NodeKind) : ProofStatus → String :=
  proofStatusFillColorFor .light kind.isTheoremLike

def proofStatusFontColorFor (palette : VersoBlueprint.GraphPalette) : ProofStatus → String
  | .formalizedWithAncestors => palette.fontFormalizedAnc
  | _ => palette.fontDefault

def proofStatusFontColor : ProofStatus → String :=
  proofStatusFontColorFor .light

private def isCanonicalLightFill (c : String) : Bool :=
  let l := VersoBlueprint.GraphPalette.light
  c == l.proofBgNeutral || c == l.definitionBg || c == l.proofBgIncomplete ||
    c == l.proofBgFormalized || c == l.proofBgFormalizedAnc || c == l.unresolvedFill

private def isCanonicalLightBorder (c : String) : Bool :=
  let l := VersoBlueprint.GraphPalette.light
  c == l.statementBorderUnassessed || c == l.statementBorderBlocked ||
    c == l.statementBorderReady || c == l.statementBorderFormalized || c == l.unresolvedBorder

private def isCanonicalLightFont (c : String) : Bool :=
  let l := VersoBlueprint.GraphPalette.light
  c == l.fontDefault || c == l.fontFormalizedAnc || c == l.unresolvedFont

/-- Re-style a `NodeData`'s visual colors for `theme` from its semantic status fields,
substituting only canonical light-palette colors so custom gradients and custom node
colors are preserved verbatim. Leaves `.light` unchanged. -/
def NodeData.withTheme (node : NodeData) (theme : VersoBlueprint.GraphTheme) : NodeData :=
  if theme == .light then
    node
  else
    let palette := VersoBlueprint.GraphPalette.ofTheme theme
    let (nextFill, nextBorder, nextFont) :=
      if node.warnings.unknownRef then
        (palette.unresolvedFill, palette.unresolvedBorder, palette.unresolvedFont)
      else
        let isTheoremLike := match node.kind with
          | some k => k.isTheoremLike
          | none => node.visual.shape != "box"
        (proofStatusFillColorFor palette isTheoremLike node.proofStatus,
          statementStatusBorderColorFor palette node.statementStatus,
          proofStatusFontColorFor palette node.proofStatus)
    let replaceFill :=
      node.visual.gradientangle?.isNone && isCanonicalLightFill node.visual.fillcolor
    let replaceBorder := isCanonicalLightBorder node.visual.color
    let replaceFont := isCanonicalLightFont node.visual.fontcolor
    { node with visual := {
        node.visual with
        fillcolor := if replaceFill then nextFill else node.visual.fillcolor
        color := if replaceBorder then nextBorder else node.visual.color
        fontcolor := if replaceFont then nextFont else node.visual.fontcolor
      } }

/-- Apply `theme` across all nodes in a `GraphModel`. -/
def GraphModel.withTheme (model : GraphModel) (theme : VersoBlueprint.GraphTheme) : GraphModel :=
  if theme == .light then model
  else { model with nodes := model.nodes.map (·.withTheme theme) }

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

def capturedUses (snapshot : Realizations.Capture.Snapshot) (label role : Name) :
    Array Data.UseRef :=
  Data.UseRef.mergeByLabel #[] (snapshot.defaultGraphUses label role)

private def expandLabels (snapshot : Realizations.Capture.Snapshot) (roots : Array Name) : Array Name :=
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

private def edgeAxes (isStatement isProof : Bool) : Array EdgeAxis :=
  let axes := #[]
  let axes := if isStatement then axes.push .statement else axes
  if isProof then axes.push .proof else axes

private def edgesForNode (node : GraphNode Ref) : Array EdgeData :=
  let stmtDeps := uniqueInOrder node.deps
  let proofDeps := uniqueInOrder node.proofDeps
  let deps := proofDeps.foldl (init := stmtDeps) fun deps dep =>
    if deps.contains dep then deps else deps.push dep
  deps.map fun dep => {
    source := dep
    target := node.label
    axes := edgeAxes (stmtDeps.contains dep) (proofDeps.contains dep)
  }

/--
Project the graph's semantic edges, combining duplicate dependencies and
dropping dependencies whose source endpoint is not present in the graph.
-/
private def edgesForGraph (graph : Graph Ref) : Array EdgeData :=
  let known : NameSet := graph.foldl (init := {}) fun acc node => acc.insert node.label
  let (_, edges) := graph.foldl
    (init := (({} : Std.HashMap (Name × Name) Nat), (#[] : Array EdgeData)))
    fun (edgeIndex, edges) node =>
      (edgesForNode node).foldl (init := (edgeIndex, edges)) fun (edgeIndex, edges) edge =>
        if !known.contains edge.source then
          (edgeIndex, edges)
        else
          let endpoints := (edge.source, edge.target)
          match edgeIndex.get? endpoints with
          | none => (edgeIndex.insert endpoints edges.size, edges.push edge)
          | some index =>
            let current := edges[index]!
            let merged := {
              current with
                axes := edgeAxes
                  (current.axes.contains .statement || edge.axes.contains .statement)
                  (current.axes.contains .proof || edge.axes.contains .proof)
            }
            (edgeIndex, edges.set! index merged)
  edges

private def graphParentChildren (graph : Graph Ref) : Lean.NameMap (Array Name) :=
  graph.foldl (init := ({} : Lean.NameMap (Array Name))) fun acc node =>
    match node.parent? with
    | none => acc
    | some parent =>
      let children := acc.getD parent #[]
      if children.contains node.label then acc else acc.insert parent (children.push node.label)

private def groupViewParents (graph : Graph Ref) : Array Name :=
  (graphParentChildren graph).toArray.filterMap fun (parent, children) =>
    if children.size > 1 then some parent else none

private def GraphModel.legendsFor (hasGroupView : Bool) : Array Legend :=
  if hasGroupView then #[fullLegend, groupLegend] else #[fullLegend]

private def graphNodeParents (graph : Graph Ref) : Lean.NameMap Name :=
  graph.foldl (init := ({} : Lean.NameMap Name)) fun acc node =>
    match node.parent? with
    | none => acc
    | some parent => acc.insert node.label parent

private def groupTitle (groupTitles : Lean.NameMap String) (parent : Name) : String :=
  let fallback := Data.Label.publicString parent
  let title := (groupTitles.getD parent fallback).trimAscii.toString
  if title.isEmpty then fallback else title

private def groupMetadataFromTitles (groupTitles : Array (Name × String)) : Array GroupMetadata :=
  groupTitles.map fun (label, title) => {
    label
    title
    declared := true
  }

private def normalizeGroupMetadata (group : GroupMetadata) : GroupMetadata :=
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
private def groupMetadataMap (groups : Array GroupMetadata) : Lean.NameMap GroupMetadata :=
  groups.foldl (init := ({} : Lean.NameMap GroupMetadata)) fun acc incoming =>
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

/-- The legends for the available views, without generating their DOT. -/
def GraphModel.legends (model : GraphModel) : Array Legend :=
  legendsFor !(groupViewParents model.canonicalize.toGraph).isEmpty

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

Node dependency lists stay intact; derived edges (`edgesForGraph`, `Graph.toDot`)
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
  else
    let (upstream, downstream) :=
      model.nodes.foldl
        (init := (({} : NameMap (Array Name)), ({} : NameMap (Array Name))))
        fun (up, down) node =>
          let pushUnique (m : NameMap (Array Name)) (k v : Name) : NameMap (Array Name) :=
            let arr := m.getD k #[]
            if arr.contains v then m else m.insert k (arr.push v)
          let addDep (up : NameMap (Array Name)) (down : NameMap (Array Name)) (dep : Name) :=
            if known.contains dep && dep != node.label then
              (pushUnique up node.label dep, pushUnique down dep node.label)
            else
              (up, down)
          let (up, down) := node.statementUses.foldl (init := (up, down)) fun (up, down) useRef =>
            addDep up down useRef.label
          node.proofUses.foldl (init := (up, down)) fun (up, down) useRef =>
            addDep up down useRef.label
    let upSet := collectKHopCone upstream validSeeds upstreamHops
    let downSet := collectKHopCone downstream validSeeds downstreamHops
    let selected := downSet.foldl (init := upSet) fun acc label => acc.insert label
    model.induce selected

/-- Select the symmetric directed `hops`-hop neighborhood around a single `focus` node. -/
def GraphModel.neighborhood (model : GraphModel) (focus : Name) (hops : Nat) : GraphModel :=
  model.neighborhoodOf #[focus] hops hops

private def GraphModel.groupTitleMap (model : GraphModel) : Lean.NameMap String :=
  (groupMetadataMap model.groupMetadata).foldl (init := ({} : Lean.NameMap String))
    fun acc label metadata => acc.insert label metadata.title

/--
Derive group membership from node parents while retaining group title and
declaration metadata. Metadata for groups with no selected children is omitted.
-/
private def groupDataForGraphFromMetadata (graph : Graph Ref) (groups : Array GroupMetadata) :
    Array GroupData :=
  let metadata := groupMetadataMap groups
  graphParentChildren graph |>.toArray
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
    (snapshot : Realizations.Capture.Snapshot)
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
      (statementUses := capturedUses snapshot label `statement)
      (proofUses := capturedUses snapshot label `proof)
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
    (snapshot : Realizations.Capture.Snapshot)
    (roots : Array Name)
    (resolveHref? : Name → Option String := fun _ => none)
    (resolveTitle? : Name → Option String := fun _ => none)
    (groupTitles : Array (Name × String) := #[])
    (assessmentFor : Name → Validation.NodeAssessment := snapshot.assessmentFor)
    (actionableStages : NameMap String := snapshot.frontier.actionableStageMap) : GraphModel :=
  {
    nodes := (expandLabels snapshot roots).map (capturedNodeData snapshot assessmentFor actionableStages resolveHref? resolveTitle?)
    groupMetadata := groupMetadataFromTitles groupTitles
  }

def escapeDotString (s : String) : String :=
  let s := s.replace "\\" "\\\\"
  let s := s.replace "\"" "\\\""
  let s := s.replace "\n" "\\n"
  s.replace "\r" ""

/-- Quote a Graphviz DOT node identifier.
In DOT quoted strings, Graphviz unescapes `\"` → `"` while leaving ordinary backslashes
(such as `a\b`) literal; an even count of backslashes immediately before `"` or the closing
quote is a lexer syntax error. Emit `2*bs + 1` backslashes before `"` and `2*bs` before
end-of-string so every Lean `Name` yields valid DOT with a single node. -/
private def quoteDotId (label : Name) : String :=
  let pushBackslashes (acc : String) (n : Nat) : String :=
    acc ++ String.ofList (List.replicate n '\\')
  let (body, trailingBs) :=
    label.toString.toList.foldl (init := ("", 0)) fun (acc, bs) ch =>
      if ch == '\\' then
        (acc, bs + 1)
      else if ch == '"' then
        (pushBackslashes acc (2 * bs + 1) ++ "\"", 0)
      else if ch == '\r' then
        (acc, bs)
      else
        ((pushBackslashes acc bs).push ch, 0)
  let body := if trailingBs == 0 then body else pushBackslashes body (2 * trailingBs)
  s!"\"{body}\""

def dotIndent (n : Nat) : String := String.ofList (List.replicate n ' ')

def graphNodeSvgId (label : Name) : String :=
  Informal.HtmlId.prefixed "bp-node" (toString label)

partial def emitGroupClusterLines (nodeDefs : NameMap String) (groupMembers : NameMap (Array Name))
    (groupChildren : NameMap (Array Name)) (groupIds : NameMap Nat)
    (groupLabel? : Name → Option String) (clusterColor : String)
    (clusterFontColor? : Option String) (group : Name) (level fuel : Nat)
    (visited : NameSet) : Array String × NameSet :=
  if fuel == 0 || visited.contains group then
    (#[], visited)
  else
    let visited := visited.insert group
    let pad := dotIndent level
    let pad2 := dotIndent (level + 2)
    let clusterName := s!"cluster_{groupIds.getD group 0}"
    let groupLabel :=
      match groupLabel? group with
      | some label =>
        let label := label.trimAscii.toString
        if label.isEmpty then Data.Label.publicString group else label
      | none => Data.Label.publicString group
    let openLine := pad ++ s!"subgraph \"{escapeDotString clusterName}\" " ++ "{"
    let clusterMeta : Array String := #[
      s!"{pad2}label=\"{escapeDotString groupLabel}\";",
      s!"{pad2}style=\"rounded,dashed\";",
      s!"{pad2}color=\"{escapeDotString clusterColor}\";",
      s!"{pad2}penwidth=1.2;"
    ] ++ match clusterFontColor? with
      | some fc => #[s!"{pad2}fontcolor=\"{escapeDotString fc}\";"]
      | none => #[]
    let memberLines := (groupMembers.getD group #[]).foldl (init := (#[] : Array String)) fun acc label =>
      match nodeDefs.get? label with
      | some line => acc.push s!"{pad2}{line}"
      | none => acc
    let (childLines, visited) :=
      (groupChildren.getD group #[]).foldl (init := ((#[] : Array String), visited)) fun (acc, visited) child =>
        let (lines, visited) := emitGroupClusterLines nodeDefs groupMembers groupChildren groupIds groupLabel? clusterColor clusterFontColor? child (level + 2) (fuel - 1) visited
        (acc ++ lines, visited)
    let closeLine := pad ++ "}"
    ((#[openLine] ++ clusterMeta ++ memberLines ++ childLines).push closeLine, visited)

def Graph.toDot (g : Graph Ref) (header : String)
    (groupLabel? : Option (Name → Option String) := none)
    (refAttrs? : Option (Ref → Option String) := none)
    (clusterColor : String := VersoBlueprint.GraphPalette.light.clusterBorder)
    (clusterFontColor? : Option String := none) : String :=
  let known : NameSet := g.foldl (init := {}) fun acc node => acc.insert node.label
  let defLike : NameSet := g.foldl (init := {}) fun acc node =>
    if node.shape == "box" then acc.insert node.label else acc
  let nodeByLabel : NameMap (GraphNode Ref) :=
    g.foldl (init := ({} : NameMap (GraphNode Ref))) fun acc node => acc.insert node.label node
  let (nodeDefs, groupMembers, edges) :=
    g.foldl
      (init := (({} : NameMap String), ({} : NameMap (Array Name)), (#[] : Array String)))
      fun (nodeDefs, groupMembers, edges) node =>
        let attrs :=
          let base : Array String := #[
            s!"id=\"{escapeDotString (graphNodeSvgId node.label)}\"",
            s!"label=\"{escapeDotString node.displayLabel}\"",
            s!"shape=\"{escapeDotString node.shape}\"",
            s!"style=\"{escapeDotString node.style}\"",
            s!"fillcolor=\"{escapeDotString node.fillcolor}\"",
            s!"color=\"{escapeDotString node.color}\"",
            s!"penwidth=\"{escapeDotString node.penwidth}\"",
            s!"fontcolor=\"{escapeDotString node.fontcolor}\"",
            s!"peripheries={node.peripheries}"
          ]
          let base :=
            match node.gradientangle? with
            | some gradientangle => base.push s!"gradientangle={gradientangle}"
            | none => base
          let base :=
            match node.tooltip? with
            | some tooltip => base.push s!"tooltip=\"{escapeDotString tooltip}\""
            | none => base
          match node.ref?, refAttrs? with
          | some ref, some mkAttrs =>
            match mkAttrs ref with
            | some extra => (String.intercalate ", " base.toList) ++ ", " ++ extra
            | none => String.intercalate ", " base.toList
          | _, _ => String.intercalate ", " base.toList
        let nodeId := quoteDotId node.label
        let nodeDefs := nodeDefs.insert node.label s!"{nodeId} [{attrs}];"
        let groupMembers :=
          match node.parent? with
          | none => groupMembers
          | some parent =>
            let members := groupMembers.getD parent #[]
            groupMembers.insert parent (members.push node.label)
        let stmtDeps := uniqueInOrder node.deps
        let proofDeps := uniqueInOrder node.proofDeps
        let stmtDepSet : NameSet :=
          stmtDeps.foldl (init := ({} : NameSet)) fun acc dep => acc.insert dep
        let proofDepSet : NameSet :=
          proofDeps.foldl (init := ({} : NameSet)) fun acc dep => acc.insert dep
        let edges := stmtDeps.foldl (init := edges) fun edges dep =>
          if known.contains dep then
            let depId := quoteDotId dep
            let mixed := proofDepSet.contains dep
            if defLike.contains dep then
              if mixed then
                edges.push s!"  {depId} -> {nodeId} [style=dashed, penwidth=1.7];"
              else
                edges.push s!"  {depId} -> {nodeId} [style=dashed, penwidth=1.2];"
            else if mixed then
              edges.push s!"  {depId} -> {nodeId} [penwidth=1.7];"
            else
              edges.push s!"  {depId} -> {nodeId};"
          else
            edges
        let edges := proofDeps.foldl (init := edges) fun edges dep =>
          if known.contains dep && !stmtDepSet.contains dep then
            edges.push s!"  {quoteDotId dep} -> {nodeId} [style=dotted, penwidth=1.2];"
          else
            edges
        (nodeDefs, groupMembers, edges)
  let groupMembers :=
    groupMembers.foldl (init := ({} : NameMap (Array Name))) fun acc parent members =>
      if members.size > 1 then
        acc.insert parent members
      else
        acc
  let groupedLabels : NameSet :=
    groupMembers.foldl (init := ({} : NameSet)) fun acc _parent members =>
      members.foldl (init := acc) fun acc label => acc.insert label
  let groups : Array Name := groupMembers.toArray.map (·.1)
  let groupSet : NameSet := groups.foldl (init := ({} : NameSet)) fun acc group => acc.insert group
  let groupParent : NameMap Name :=
    groups.foldl (init := ({} : NameMap Name)) fun acc group =>
      match nodeByLabel.get? group with
      | some node =>
        match node.parent? with
        | some parent =>
          if groupSet.contains parent then
            acc.insert group parent
          else
            acc
        | none => acc
      | none => acc
  let groupChildren : NameMap (Array Name) :=
    groupParent.toArray.foldl (init := ({} : NameMap (Array Name))) fun acc (child, parent) =>
      let children := acc.getD parent #[]
      if children.contains child then
        acc
      else
        acc.insert parent (children.push child)
  let (groupIds, _nextId) :=
    groups.foldl (init := (({} : NameMap Nat), 0)) fun (acc, i) group =>
      (acc.insert group i, i + 1)
  let rootGroups :=
    let roots := groups.filter (fun group => !(groupParent.contains group))
    if roots.isEmpty then groups else roots
  let groupLabel? := groupLabel?.getD (fun _ => none)
  let (clusterLines, visitedGroups) :=
    rootGroups.foldl (init := ((#[] : Array String), ({} : NameSet))) fun (acc, visited) group =>
      let (lines, visited) := emitGroupClusterLines nodeDefs groupMembers groupChildren groupIds groupLabel? clusterColor clusterFontColor? group 2 (groups.size + 1) visited
      (acc ++ lines, visited)
  let (clusterLines, _visitedGroups) :=
    groups.foldl (init := (clusterLines, visitedGroups)) fun (acc, visited) group =>
      if visited.contains group then
        (acc, visited)
      else
        let (lines, visited) := emitGroupClusterLines nodeDefs groupMembers groupChildren groupIds groupLabel? clusterColor clusterFontColor? group 2 (groups.size + 1) visited
        (acc ++ lines, visited)
  let ungroupedNodeLines :=
    g.foldl (init := (#[] : Array String)) fun acc node =>
      if groupedLabels.contains node.label then
        acc
      else
        match nodeDefs.get? node.label with
        | some line => acc.push s!"  {line}"
        | none => acc
  let lines := #[header] ++ ungroupedNodeLines ++ clusterLines ++ edges
  let lines := lines.push "}"
  lines.foldl (init := "") fun acc line =>
    if acc.isEmpty then line else acc ++ "\n" ++ line

/-- Common DOT header for rendered Blueprint graphs.

`pack=true` keeps disconnected graph components compact before d3-graphviz fits
the SVG into the canvas. Without it, sparse multi-component graphs can be
placed far from the top of the viewport after variant or direction switches.
-/
def graphDotHeader (options : GraphOptions := {}) (style : GraphDotStyle := {}) : String :=
  let palette := VersoBlueprint.GraphPalette.ofTheme style.theme
  "strict digraph \"\" {\n" ++
  s!"    rankdir={options.direction.rankdir};\n" ++
  s!"    bgcolor=\"{escapeDotString style.bgcolor}\";\n" ++
  (if style.includePack then s!"    pack={graphPackAttr options.pack};\n" else "") ++
  "    splines=true;\n" ++
  "    nodesep=0.35;\n" ++
  "    ranksep=0.45;\n" ++
  s!"    node [shape=box, style=\"rounded,filled\", fontname=\"Helvetica\", fontsize={style.nodeFontSize}, margin=\"{style.nodeMargin}\", color=\"{escapeDotString palette.edgeColor}\", penwidth={style.nodePenwidth}];\n" ++
  s!"    edge [color=\"{escapeDotString palette.edgeColor}\", arrowhead=vee, arrowsize={style.edgeArrowsize}, penwidth={style.edgePenwidth}];\n" ++
  "    graph [fontname=\"Helvetica\"];\n" ++
  "  "

/--
Render a graph to DOT using the shared Blueprint graph header.

Use `graphToDot` for the usual page-graph case where refs are href strings.
`graphToDotWith` is for renderers that need a different ref type or compact DOT
styling.
-/
def graphToDotWith (g : Graph Ref) (options : GraphOptions := {}) (style : GraphDotStyle := {})
    (resolveGroupTitle : Name → Option String := fun _ => none)
    (refAttrs? : Option (Ref → Option String) := none) : String :=
  let palette := VersoBlueprint.GraphPalette.ofTheme style.theme
  let clusterFontColor? := if style.theme == .light then none else some palette.fontDefault
  Graph.toDot g (graphDotHeader options style)
    (groupLabel? := some resolveGroupTitle)
    (refAttrs? := refAttrs?)
    (clusterColor := palette.clusterBorder)
    (clusterFontColor? := clusterFontColor?)

/-- Render a page graph with string refs interpreted as same-page hrefs. -/
def graphToDot (g : Graph String) (options : GraphOptions := {})
    (resolveGroupTitle : Name → Option String := fun _ => none) : String :=
  graphToDotWith g options {} resolveGroupTitle
    (some fun href => some s!"URL=\"{href}\", target=\"_self\"")

/-- Render a semantic graph model directly for standalone or editor DOT consumers. -/
def GraphModel.toDotWith (model : GraphModel) (options : GraphOptions := {})
    (style : GraphDotStyle := {}) (includeLinks : Bool := true) : String :=
  let model := model.canonicalize.withTheme style.theme
  let refAttrs? :=
    if includeLinks then
      some fun href => some s!"URL=\"{href}\", target=\"_self\""
    else
      none
  graphToDotWith model.toGraph options style (fun group => model.groupTitleMap.get? group) refAttrs?

/-- Stable key for the synthetic group overview variant. -/
def groupVariantKey : String := "group"
private def parentVariantKey (parent : Name) : String := s!"parent:{parent}"

private partial def wrapGraphLabelWords (words : List String) (lineWidth maxLines : Nat)
    (current : String) (lines : Array String) : Array String :=
  match words with
  | [] =>
    if current.isEmpty then lines else lines.push current
  | word :: rest =>
    if lines.size + 1 == maxLines then
      let finalLine :=
        if current.isEmpty then
          String.intercalate " " (word :: rest)
        else
          String.intercalate " " (current :: word :: rest)
      lines.push finalLine
    else
      let candidate := if current.isEmpty then word else current ++ " " ++ word
      if !current.isEmpty && candidate.length > lineWidth then
        wrapGraphLabelWords words lineWidth maxLines "" (lines.push current)
      else
        wrapGraphLabelWords rest lineWidth maxLines candidate lines

private def wrapGraphLabel (title : String) (lineWidth : Nat := 26) (maxLines : Nat := 3) : String :=
  let words :=
    (title.splitOn " ").foldr (init := ([] : List String)) fun word acc =>
      let word := word.trimAscii.toString
      if word.isEmpty then acc else word :: acc
  match words with
  | [] => title.trimAscii.toString
  | _ =>
    let lines := wrapGraphLabelWords words lineWidth maxLines "" #[]
    String.intercalate "\n" lines.toList

private def graphParentDisplayLabel (groupTitles : Lean.NameMap String) (parent : Name) : String :=
  wrapGraphLabel (groupTitle groupTitles parent)

private def hexNibble? (c : Char) : Option Nat :=
  match c with
  | '0' => some 0
  | '1' => some 1
  | '2' => some 2
  | '3' => some 3
  | '4' => some 4
  | '5' => some 5
  | '6' => some 6
  | '7' => some 7
  | '8' => some 8
  | '9' => some 9
  | 'a' | 'A' => some 10
  | 'b' | 'B' => some 11
  | 'c' | 'C' => some 12
  | 'd' | 'D' => some 13
  | 'e' | 'E' => some 14
  | 'f' | 'F' => some 15
  | _ => none

private def parseHexByte? (c1 c2 : Char) : Option Nat := do
  let hi ← hexNibble? c1
  let lo ← hexNibble? c2
  return hi * 16 + lo

private def parseHexColor? (s : String) : Option (Nat × Nat × Nat) := do
  let chars :=
    match s.trimAscii.toString.toList with
    | '#' :: rest => rest
    | xs => xs
  match chars with
  | r1 :: r2 :: g1 :: g2 :: b1 :: b2 :: [] =>
    return (← parseHexByte? r1 r2, ← parseHexByte? g1 g2, ← parseHexByte? b1 b2)
  | _ => none

private def hexChar (n : Nat) : Char :=
  if n < 10 then
    Char.ofNat ('0'.toNat + n)
  else
    Char.ofNat ('a'.toNat + (n - 10))

private def byteToHex (n : Nat) : String :=
  let n := n % 256
  let hi := n / 16
  let lo := n % 16
  String.ofList [hexChar hi, hexChar lo]

private def rgbToHex (r g b : Nat) : String :=
  "#" ++ byteToHex r ++ byteToHex g ++ byteToHex b

private def primaryColorToken (s : String) : String :=
  match s.splitOn ":" with
  | token :: _ => token.trimAscii.toString
  | [] => s.trimAscii.toString

private def averageHexColor (colors : Array (Nat × Nat × Nat)) (fallback : String) : String :=
  if colors.isEmpty then
    fallback
  else
    let (sumR, sumG, sumB) := colors.foldl (init := (0, 0, 0)) fun (r, g, b) (r', g', b') =>
      (r + r', g + g', b + b')
    let n := colors.size
    rgbToHex (sumR / n) (sumG / n) (sumB / n)

private def mixedNodeColor (nodes : Array (GraphNode String)) (colorOf : GraphNode String → String)
    (fallback : String) : String :=
  let colors := nodes.foldl (init := (#[] : Array (Nat × Nat × Nat))) fun acc node =>
    match parseHexColor? (primaryColorToken (colorOf node)) with
    | some rgb => acc.push rgb
    | none => acc
  averageHexColor colors fallback

private def fontColorForFill (fillColor : String) : String :=
  match parseHexColor? fillColor with
  | some (r, g, b) =>
    -- Relative luminance approximation, keeps labels readable on dark mixes.
    if (299 * r + 587 * g + 114 * b) < 140000 then "#f8fafc" else "#0f172a"
  | none => "#0f172a"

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

private def subgraphForParent (graph : Graph Ref) (parent : Name) : Graph Ref :=
  let parentMap := graphNodeParents graph
  graph.filter fun node =>
    node.label == parent || nodeHasAncestorParent parentMap node.label parent

/--
Build the synthetic group overview graph used by graph view variants.

Each parent with multiple children becomes one aggregate node whose colors are
derived from its children and whose edges summarize cross-group dependencies.
-/
def mkParentOverviewGraph (graph : Graph String) (parents : Array Name)
    (groupTitles : Lean.NameMap String) : Graph String :=
  let parentChildren := graphParentChildren graph
  let nodeByLabel : Lean.NameMap (GraphNode String) :=
    graph.foldl (init := ({} : Lean.NameMap (GraphNode String))) fun acc node =>
      acc.insert node.label node
  let parentSet : Lean.NameSet :=
    parents.foldl (init := ({} : Lean.NameSet)) fun acc parent => acc.insert parent
  let parentMap := graphNodeParents graph
  let addParentDep (acc : Lean.NameMap (Array Name)) (target source : Name) : Lean.NameMap (Array Name) :=
    let deps := acc.getD target #[]
    if deps.contains source then
      acc
    else
      acc.insert target (deps.push source)
  let collectParentDeps (depsOf : GraphNode String → Array Name) :=
    graph.foldl (init := ({} : Lean.NameMap (Array Name))) fun acc node =>
      match node.parent? with
      | none => acc
      | some target =>
        if !parentSet.contains target then
          acc
        else
          (depsOf node).foldl (init := acc) fun acc dep =>
            match parentMap.get? dep with
            | some source =>
              if parentSet.contains source && source != target then
                addParentDep acc target source
              else
                acc
            | none => acc
  let parentStatementDeps := collectParentDeps (·.deps)
  let parentProofDeps := collectParentDeps (·.proofDeps)
  parents.map fun parent =>
    let childNodes :=
      (parentChildren.getD parent #[]).foldl (init := (#[] : Array (GraphNode String))) fun acc child =>
        match nodeByLabel.get? child with
        | some node => acc.push node
        | none => acc
    let mixedFillColor := mixedNodeColor childNodes (·.fillcolor) "#e2e8f0"
    let mixedBorderColor := mixedNodeColor childNodes (·.color) "#475569"
    let title := groupTitle groupTitles parent
    {
      label := parent
      displayLabel? := some (graphParentDisplayLabel groupTitles parent)
      deps := parentStatementDeps.getD parent #[]
      proofDeps := parentProofDeps.getD parent #[]
      shape := "tab"
      style := "filled"
      fillcolor := mixedFillColor
      color := mixedBorderColor
      penwidth := "2.4"
      fontcolor := fontColorForFill mixedFillColor
      tooltip? := some s!"Group View: {title} ({childNodes.size} nodes)"
      ref? := none
    }

/--
Build the render variants for the bundled graph UI.

Graphs without multi-child groups produce just the full graph variant. Grouped
graphs additionally produce a synthetic group overview and one focused subgraph
per parent group.
-/
private def mkGraphVariants (graph : Graph String) (parents : Array Name) (options : GraphOptions)
    (groupTitles : Lean.NameMap String)
    (previewKeyForLabel : Name → Option PreviewKey := fun _ => none) :
    Array GraphRenderVariant :=
  let previewKeyByNodeId (graph : Graph String) : Array (String × String) :=
    graph.filterMap fun node =>
      previewKeyForLabel node.label |>.map fun previewKey =>
        (graphNodeSvgId node.label, toString previewKey)
  let resolveGroupTitle : Name → Option String := fun group =>
    groupTitles.get? group
  let parents := parents.qsort (fun a b => groupTitle groupTitles a < groupTitle groupTitles b)
  if parents.isEmpty then
    #[{
      key := "full"
      label := "Full Graph"
      dot := graphToDot graph options resolveGroupTitle
      options
      selectOnNodeId := #[]
      hoverOnNodeId := #[]
      previewKeyByNodeId := previewKeyByNodeId graph
    }]
  else
    let parentVariantRefs := parents.map (fun parent => (graphNodeSvgId parent, parentVariantKey parent))
    let groupVariant : GraphRenderVariant := {
      key := groupVariantKey
      label := "Group View"
      dot := graphToDot (mkParentOverviewGraph graph parents groupTitles) options (fun _ => none)
      options
      selectOnNodeId := parentVariantRefs
      hoverOnNodeId := parentVariantRefs
      previewKeyByNodeId := #[]
    }
    let fullVariant : GraphRenderVariant := {
      key := "full"
      label := "Full Graph"
      dot := graphToDot graph options resolveGroupTitle
      options
      selectOnNodeId := #[]
      hoverOnNodeId := #[]
      previewKeyByNodeId := previewKeyByNodeId graph
    }
    let parentVariants := parents.map fun parent =>
      let parentSubgraph := subgraphForParent graph parent
      let title := groupTitle groupTitles parent
      {
        key := parentVariantKey parent
        label := title
        dot := graphToDot parentSubgraph options resolveGroupTitle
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
  let graph := model.toGraph
  let groups := groupDataForGraphFromMetadata graph model.groupMetadata
  let groupTitles := groups.foldl (init := ({} : Lean.NameMap String)) fun acc group =>
    acc.insert group.label group.title
  let previewKeys := model.nodes.foldl (init := ({} : Lean.NameMap PreviewKey)) fun acc node =>
    match node.previewKey with
    | some key => acc.insert node.label key
    | none => acc
  let parents := groupViewParents graph
  let variants := mkGraphVariants graph parents options groupTitles previewKeys.get?
  let legends := GraphModel.legendsFor !parents.isEmpty
  {
    schemaVersion := graphDataSchemaVersion
    key
    nodes := model.nodes
    edges := edgesForGraph graph
    groups
    legends
    variants
  }

/--
Filter preview references without reopening finalized topology.

This is the only supported post-finish update: unavailable node preview keys
and their variant lookup entries are removed together, while topology and DOT
remain unchanged. Preview keys cannot be rewritten after finalization.
-/
def GraphData.filterPreviewReferences
    (data : GraphData)
    (keep : PreviewKey → Bool) : GraphData :=
  {
    data with
      nodes := data.nodes.map fun node => { node with previewKey := node.previewKey.filter keep }
      variants := data.variants.map fun variant => {
        variant with
          previewKeyByNodeId := variant.previewKeyByNodeId.filterMap fun (nodeId, key) =>
            (PreviewKey.ofString? key).filter keep |>.map fun key => (nodeId, toString key)
      }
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
instance : FromJson GraphData where
  fromJson? json := do
    if let .ok rawNodes := json.getObjValAs? (Array Json) "nodes" then
      for rawNode in rawNodes do
        if (rawNode.getObjVal? "assessment").isOk then
          throw "finalized graph node must omit the retired assessment field"
        unless (rawNode.getObjVal? "actionableStage").isOk do
          throw "finalized graph node must explicitly include actionableStage"
    let decoded ← fromJson? (α := GraphDataJson) json
    if decoded.schemaVersion != graphDataSchemaVersion then
      throw s!"unsupported graph schema version {decoded.schemaVersion}; expected {graphDataSchemaVersion}"
    let metadata : Array GroupMetadata := decoded.groups.map fun group => {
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

end Informal.Graph
