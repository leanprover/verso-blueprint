/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoManual
public import VersoBlueprint.Informal.Block.Model
public import VersoBlueprint.Informal.Block.Store
public import VersoBlueprint.Informal.CodeSummary
public import VersoBlueprint.Lib.HoverRender
public import VersoBlueprint.Lib.PreviewResources
public import VersoBlueprint.RenderingResolution
public import VersoBlueprint.TraversalIndex
public import VersoBlueprintRuntime.Relation
public import Vir.Package.JsonSafeWriter
meta import Vir.Compiler.Interface.JsonSafeWriter

public section

/-!
Rendering for the small relationship panels attached to informal blocks.

These panels answer local navigation questions: which group entries belong with
this block, which blocks this one uses, and which blocks use this one. The data
comes from traversal stores; this module keeps the HTML presentation separate
from the main block renderer.
-/

namespace Informal
namespace RelatedPanel

open Lean
open Verso
open Verso.Genre Manual

private structure GroupRenderInfo where
  label : Data.Label
  title : String
  declared : Bool := false

private def groupRenderInfo?
    (state : TraverseState) (data : BlockData) : Option GroupRenderInfo := do
  let parent ← data.parent
  let (title, declared) := Informal.TraversalIndex.Groups.header state parent
  some { label := parent, title, declared }

/-- One previewable row in a Blueprint related-entry panel. -/
structure PanelEntry where
  previewKeys : Array Informal.PreviewKey := #[]
  previewTitle : String
  label : Data.Label
  href : Option String := none
  dependencies : Array Relation.Dependency := #[]
  /-- The row's Lean status mark, when the block's assessment is known. -/
  status? : Option CodeSummary.StatusVisual := none

/-- Finds a related block's heading status mark. Renderers without traversal state
derive it from the related block's own manifest entry, so the mark has one source. -/
abbrev StatusLookup := Data.Label → Option CodeSummary.StatusVisual

/-- The block or group a related-entry panel belongs to. Its header names what the
panel lists, so the owner appears in the panel's accessible name and, by label, in the
header's tooltip. -/
structure PanelOwner where
  title : String
  label : Data.Label

/-- Rendering configuration for a Blueprint related-entry panel. -/
structure PanelConfig where
  chipText : Nat → String
  chipTitle : Nat → String
  /-- The panel header: what it lists and how many, e.g. "Statement uses · 2". -/
  eyebrow : Nat → String
  /-- A warning shown above the list, for example for an undeclared group. -/
  note? : Option String := none
  /-- Statement/proof badges on rows; a panel for one facet already says which. -/
  showAxisBadges : Bool := true
  chipClass : String := "bp_relation_chip"
  emptyChipClass : String := "bp_relation_chip bp_relation_chip_empty"
  wrapClass : String := "bp_relation_wrap"
  /-- `pinned` opens on click and stays until closed; `hover` opens on hover and closes
  when the pointer leaves. A click pins either way. Blocks choose with
  `verso.blueprint.relationPanels.openOnHover` (see `PanelConfig.forBlock`). -/
  openMode : Informal.HoverRender.PreviewMode := .pinned

def usedByChipText (count : Nat) : String :=
  s!"used by {count}"

/-- Human-facing statement/proof wording for forward dependency previews. -/
private structure UsesScopeText where
  lowercase : String
  titlecase : String

private def statementUsesScopeText : UsesScopeText :=
  { lowercase := "statement", titlecase := "Statement" }

private def proofUsesScopeText : UsesScopeText :=
  { lowercase := "proof", titlecase := "Proof" }

/-- `cfg` opening as the block's document chose: on hover when it set
`verso.blueprint.relationPanels.openOnHover`, on click otherwise. -/
def PanelConfig.forBlock (cfg : PanelConfig) (data : BlockData) : PanelConfig :=
  { cfg with openMode := if data.relationPanelsOpenOnHover then .hover else .pinned }

/-- Standard reverse-dependency panel presentation. -/
def usedByPanelConfig (targetLabel? : Option Data.Label := none) : PanelConfig := {
  chipText := usedByChipText
  chipTitle := fun n =>
    if n == 0 then
      "No reverse dependencies"
    else
      match targetLabel? with
      | some label => s!"Reverse dependencies for {label}"
      | none => "Reverse dependencies"
  eyebrow := fun n => s!"Used by · {n}"
}

/-- Standard forward-dependency panel presentation for one dependency scope. -/
private def usesPanelConfigForScope (sourceLabel : Data.Label) (scope : UsesScopeText) :
    PanelConfig := {
  chipText := fun n => s!"uses {n}"
  chipTitle := fun n =>
    if n == 0 then
      s!"No declared {scope.lowercase} dependencies"
    else
      s!"{scope.titlecase} dependencies used by {sourceLabel}"
  eyebrow := fun n => s!"{scope.titlecase} uses · {n}"
  showAxisBadges := false
}

/-- Standard forward-dependency panel presentation for statement dependencies. -/
def statementUsesPanelConfig (sourceLabel : Data.Label) : PanelConfig :=
  usesPanelConfigForScope sourceLabel statementUsesScopeText

/-- Standard forward-dependency panel presentation for proof dependencies. -/
def proofUsesPanelConfig (sourceLabel : Data.Label) : PanelConfig :=
  usesPanelConfigForScope sourceLabel proofUsesScopeText

/-- Standard forward-dependency panel presentation for a concrete informal block. -/
def usesPanelConfigForBlock (data : BlockData) : PanelConfig :=
  match data.isProof with
  | true => proofUsesPanelConfig data.label
  | false => statementUsesPanelConfig data.label

private def groupChipClass (declared : Bool) : String :=
  if declared then
    "bp_relation_chip"
  else
    "bp_relation_chip bp_relation_chip_warn"

private def groupEmptyChipClass (declared : Bool) : String :=
  if declared then
    "bp_relation_chip bp_relation_chip_empty"
  else
    "bp_relation_chip bp_relation_chip_empty bp_relation_chip_warn"

/-- Standard group-membership panel presentation. A declared group's chip shows its
title, such as "Public conclusions"; an undeclared one says "group". -/
def groupPanelConfig (groupLabel : Data.Label) (groupTitle : String) (declared : Bool) :
    PanelConfig := {
  chipText := fun _ => if declared && !groupTitle.isEmpty then groupTitle else "group"
  chipTitle := fun n =>
    if n == 0 then
      if declared then
        s!"Group: {groupTitle}. No other entries in this group."
      else
        s!"Parent group '{groupLabel}' is referenced here, but no :::group declaration was found."
    else if declared then
      s!"Other entries in group {groupTitle}"
    else
      s!"Undeclared group '{groupLabel}'"
  eyebrow := fun n =>
    let count := s!"{n} {if n == 1 then "block" else "blocks"}"
    if declared && !groupTitle.isEmpty then s!"Group · {groupTitle} · {count}" else s!"Group · {count}"
  note? := if declared then none else
    some s!"No :::group declaration was found for '{groupLabel}'; these blocks share it as their parent."
  chipClass := groupChipClass declared
  emptyChipClass := groupEmptyChipClass declared
}

/-- Reverse one row per target, in the traversal order of the sources.
The registered blocks are unique by label. Seed empty rows too, so a
negative lookup does not need a scan during rendering. -/
private def buildUsedByCache (blocks : Array BlockData) :
    Lean.NameMap (Array TraversalIndex.RelatedPanelUsedByCache.Entry) := Id.run do
  let mut cache : Lean.NameMap (Array TraversalIndex.RelatedPanelUsedByCache.Entry) := {}
  for source in blocks do
    if !cache.contains source.label then
      cache := cache.insert source.label #[]
    for (target, dependencies) in Relation.byTarget source.statementUses source.proofUses do
      if source.label != target then
        cache := cache.alter target fun entries =>
          some ((entries.getD #[]).push { sourceLabel := source.label, dependencies })
  return cache

private def buildGroupMembersCache (blocks : Array BlockData) :
    Data.LabelMap (Array Data.Label) :=
  blocks.foldl
      (init := (Std.TreeMap.empty : Data.LabelMap (Array Data.Label))) fun cache block =>
    match block.parent with
    | some parent =>
        let members := cache.find? parent |>.getD #[]
        if members.contains block.label then cache else cache.insert parent (members.push block.label)
    | none => cache

/--
Cache relation-panel indexes in traversal domains before HTML emission.

Block renderers are called once per rendered block. Without these caches, each
renderer rebuilds or scans the full stored-block list for group and reverse
dependency panels.
-/
def patchRelationCaches (state : TraverseState) : TraverseState :=
  let blocks := collectStoredBlocks state
  let usedByCache := buildUsedByCache blocks
  let groupMembersCache := buildGroupMembersCache blocks
  let state :=
    usedByCache.foldl (init := state) fun state label entries =>
      TraversalIndex.RelatedPanelUsedByCache.saveData state label entries
  groupMembersCache.foldl (init := state) fun state label entries =>
    Informal.TraversalIndex.RelatedPanelGroupMembersCache.saveData state label entries

private structure UsesEntry where
  label : Data.Label
  target? : Option BlockData
  dependencies : Array Relation.Dependency

private def usesEntryLess (a b : UsesEntry) : Bool :=
  match a.target?, b.target? with
  | some aTarget, some bTarget => BlockData.traversalOrderLess aTarget bTarget
  | some _, none => true
  | none, some _ => false
  | none, none => a.label.toString < b.label.toString

private def collectUsesEntries
    (state : TraverseState) (data : BlockData) (facet? : Option PreviewCache.Facet) : Array UsesEntry :=
  let source := (Informal.TraversalIndex.Nodes.capturedData? state data.label).getD data
  let statement := if facet? == some .proof then #[] else source.statementUses
  let proof := if facet? == some .statement then #[] else source.proofUses
  let entries : Array UsesEntry := (Relation.byTarget statement proof).map fun (label, dependencies) =>
    { label, dependencies, target? := TraversalIndex.Nodes.capturedData? state label }
  entries.qsort usesEntryLess

/-- Group members in traversal order, including the block itself. -/
private def collectGroupEntries
    (state : TraverseState) (group : GroupRenderInfo) :
    Array BlockData :=
  match Informal.TraversalIndex.RelatedPanelGroupMembersCache.data? state group.label with
  | some labels => labels.filterMap fun label => Informal.TraversalIndex.Nodes.capturedData? state label
  | none =>
      collectStoredBlocks state |>.filter fun source =>
        source.parent == some group.label && !source.isProof

/-- Derive the visible marks in one place for live and manifest-backed relations.
One-facet panels already name the facet in their heading. -/
def dependencyBadges (dependencies : Array Relation.Dependency) (showAxes : Bool := true) :
    Array Badge := Id.run do
  let mut badges := #[]
  if showAxes then
    if dependencies.any (·.facet == .statement) then badges := badges.push .statement
    if dependencies.any (·.facet == .proof) then badges := badges.push .proof
  if dependencies.any (·.origin == .automatic) then badges := badges.push .automatic
  for dep in dependencies do
    match dep.intent with
    | .regular => pure ()
    | .auxiliary => badges := pushUnique badges .auxiliary
    | .technical => badges := pushUnique badges .technical
  return badges

def PanelEntry.badges (entry : PanelEntry) (showAxes : Bool := true) : Array Badge :=
  dependencyBadges entry.dependencies showAxes

private def mkEntry
    (label : Data.Label) (reference : RenderingResolution.Reference)
    (dependencies : Array Relation.Dependency) : PanelEntry := {
  previewKeys := reference.previewKeys
  previewTitle := reference.title
  label
  href := reference.href
  dependencies
}

private def mkBlockEntry
    (state : TraverseState) (source : BlockData)
    (dependencies : Array Relation.Dependency := #[]) : PanelEntry :=
  { mkEntry source.label (RenderingResolution.referenceOfData state source) dependencies with
    status? := some (CodeSummary.blockStatusVisual source) }

private def mkLabelEntry
    (state : TraverseState) (label : Data.Label)
    (dependencies : Array Relation.Dependency := #[]) : PanelEntry :=
  mkEntry label (RenderingResolution.referenceOrLabel state label) dependencies

/-- Assemble JSON leaves structurally so preview keys can be selected before
serialization. No HTML or JSON string is parsed during resource finalization. -/
private def jsonArrayHtml (values : Array Output.Html) : Output.Html :=
  .seq (#[.raw "["] ++
    (values.toList.intersperse (.raw ",")).toArray ++ #[.raw "]"])

run_elab do
  Vir.Interface.JsonSafeWriter.generate `Informal.RelatedPanel.encodeRow (Lean.mkConst ``Row)

/-- Only the preview key depends on resource selection. Serialize the selected
row from the type decoded by VIR and keep script terminators out of the HTML. -/
private def panelEntryDataHtml (cfg : PanelConfig) (renderPreview : PreviewResources.Render)
    (entry : PanelEntry) : Output.Html :=
  let render (previewKey : Option String) : Output.Html :=
    let row : Row := {
      title := entry.previewTitle
      label := Data.Label.publicString entry.label
      href := entry.href
      previewKey
      badges := entry.badges cfg.showAxisBadges
      statusSymbol := entry.status?.map (·.symbol)
    }
    .raw ((encodeRow row).replace "<" "\\u003c")
  PreviewResources.select renderPreview entry.previewKeys
    (fun key => render (some key.value)) (fun _ => render none) (defaultOnly := true)

private def otherCount (total : Nat) (currentIndex? : Option Nat) : Nat :=
  total - (if currentIndex?.isSome then 1 else 0)

/-- Shared chip, accessible wrapper and empty state. Serialize the descriptor only
when the chip can open. The heading counts all rows, the button only other rows. -/
private def renderPanelChip (cfg : PanelConfig) (owner : PanelOwner) (total : Nat)
    (currentIndex? : Option Nat) (extraAttrs : Array (String × String))
    (descriptor : Unit → Output.Html) : Output.Html :=
  let listed := otherCount total currentIndex?
  if listed == 0 then
    html%{<span class={cfg.emptyChipClass} title={cfg.chipTitle 0}>{.text (cfg.chipText 0)}</span>}
  else
    let wrapAttrs := #[
      ("class", cfg.wrapClass),
      ("data-bp-preview-mode", cfg.openMode.dataValue),
      ("data-bp-relation-eyebrow", cfg.eyebrow total),
      ("data-bp-relation-title", owner.title),
      ("data-bp-relation-label", Data.Label.publicString owner.label)
    ] ++ extraAttrs ++
      (currentIndex?.map (fun i => ("data-bp-relation-current-index", toString i))).toArray ++
      (cfg.note?.map (("data-bp-relation-note", ·))).toArray
    .element "div" wrapAttrs html%{
      <button type="button" class={cfg.chipClass} title={cfg.chipTitle listed}
          aria-haspopup="dialog" aria-expanded="false">
        {.text (cfg.chipText listed)}
      </button>
      {descriptor ()}
    }

/--
Render a relation chip and the data its popup is built from.

The runtime builds the popup from the shared preview panel shell on first open: the
one-line header is `cfg.eyebrow`, with the `owner` in the popup's accessible name and
its label in the header's tooltip, and the body lists the rows
beside a preview of the selected one. Rows keep their labels, links, badges and
status even when their preview resource is unavailable; only the optional preview
key depends on resource availability.
-/
def renderPanel (cfg : PanelConfig) (owner : PanelOwner) (entries : Array PanelEntry)
    (renderPreview : PreviewResources.Render := PreviewResources.immediate)
    (currentLabel? : Option Data.Label := none) : Output.Html :=
  let currentIndex? := currentLabel?.bind fun label => entries.findIdx? (·.label == label)
  renderPanelChip cfg owner entries.size currentIndex? #[] fun _ =>
    let rowData := jsonArrayHtml (entries.map (panelEntryDataHtml cfg renderPreview))
    html%{<script type="application/json" class="bp-relation-entries">{rowData}</script>}

private def blockOwner (state : TraverseState) (data : BlockData) : PanelOwner :=
  let reference := RenderingResolution.referenceOfData state data
  { title := reference.title, label := data.label }

/-- Shared reverse-relation projection, independent of HTML and resource availability. -/
def usedByEntries (state : TraverseState) (data : BlockData) : Array PanelEntry :=
  let entries := match TraversalIndex.RelatedPanelUsedByCache.data? state data.label with
    | some entries => entries
    | none => (buildUsedByCache (collectStoredBlocks state)).getD data.label #[]
  entries.filterMap fun entry => do
    let source ← TraversalIndex.Nodes.capturedData? state entry.sourceLabel
    return mkBlockEntry state source entry.dependencies

/-- Shared forward-relation projection. `none` retains both facets for export;
renderers select a facet before deriving badges. -/
def usesEntries (state : TraverseState) (data : BlockData)
    (facet? : Option PreviewCache.Facet) : Array PanelEntry :=
  (collectUsesEntries state data facet?).map fun entry =>
    match entry.target? with
    | some target => mkBlockEntry state target entry.dependencies
    | none => mkLabelEntry state entry.label entry.dependencies

/-- Render the reverse-dependency header extra for a statement block. -/
def renderUsedByExtra (state : TraverseState) (data : BlockData)
    (renderPreview : PreviewResources.Render := PreviewResources.immediate) : Output.Html :=
  if data.isProof then .empty else
    renderPanel ((usedByPanelConfig (some data.label)).forBlock data) (blockOwner state data)
      (usedByEntries state data) renderPreview

/-- Render the selected facet's dependency panel using the shared projection. -/
def renderUsesExtra (state : TraverseState) (data : BlockData)
    (renderPreview : PreviewResources.Render := PreviewResources.immediate) : Output.Html :=
  renderPanel ((usesPanelConfigForBlock data).forBlock data) (blockOwner state data)
    (usesEntries state data (some (if data.isProof then .proof else .statement))) renderPreview

private partial def isPureRawHtml : Output.Html → Bool
  | .raw _ => true
  | .seq xs => xs.all isPureRawHtml
  | _ => false

/-- Pre-rendered base rows for one group, reusable across every chip in the site.
Each chip supplies its row index so the browser can derive `current` and `active`. -/
private structure PreparedGroupTable where
  tableId : String
  indexByLabel : Data.LabelMap Nat
  rowsHtml : Output.Html

private structure GroupTableSessionState where
  tables : Data.LabelMap PreparedGroupTable := Std.TreeMap.empty
  emittedOnPage : Std.HashSet (Array String × String) := {}

/-- Per-emission session that builds each group's row table once and emits it
at most once per HTML page. -/
structure GroupTableSession where
  private mk ::
  private ref : IO.Ref GroupTableSessionState

/-- Create a fresh group-table cache and page emission tracker for one HTML emit. -/
def newGroupTableSession : IO GroupTableSession :=
  return ⟨← IO.mkRef {}⟩

private def prepareGroupTable (state : TraverseState) (group : GroupRenderInfo)
    (renderPreview : PreviewResources.Render) : PreparedGroupTable := Id.run do
  let members := collectGroupEntries state group
  let cfg := groupPanelConfig group.label group.title group.declared
  let mut indexByLabel : Data.LabelMap Nat := Std.TreeMap.empty
  let mut rows : Array Output.Html := Array.mkEmpty members.size
  for source in members do
    if (indexByLabel.find? source.label).isSome then
      continue
    indexByLabel := indexByLabel.insert source.label rows.size
    let entry := mkBlockEntry state source
    rows := rows.push (panelEntryDataHtml cfg renderPreview entry)
  let rawRows := jsonArrayHtml rows
  let rowsHtml := if isPureRawHtml rawRows then .raw rawRows.render else rawRows
  return {
    tableId := Data.Label.publicString group.label
    indexByLabel
    rowsHtml
  }

/-- Render the group-membership header extra, sharing a prepared row table and
emitting its JSON payload at most once per page when `session?` and `pagePath?`
are supplied. -/
def renderGroupExtra
    (state : TraverseState)
    (data : BlockData)
    (pagePath? : Option (Array String))
    (session? : Option GroupTableSession := none)
    (renderPreview : PreviewResources.Render := PreviewResources.immediate) :
    IO (Option Output.Html) := do
  match data.isProof, groupRenderInfo? state data with
  | true, _ => return none
  | false, none => return none
  | false, some group =>
    let table ← match session? with
      | none => pure (prepareGroupTable state group renderPreview)
      | some session => do
        let st ← session.ref.get
        match st.tables.find? group.label with
        | some cached => pure cached
        | none =>
          let built := prepareGroupTable state group renderPreview
          session.ref.modify fun s => { s with tables := s.tables.insert group.label built }
          pure built
    let currentIndex? := table.indexByLabel.find? data.label
    let total := table.indexByLabel.size
    let listed := otherCount total currentIndex?
    if group.declared && listed == 0 then return none
    let emitTable ←
      if listed == 0 then pure false
      else match session?, pagePath? with
        | some session, some pagePath =>
          session.ref.modifyGet fun s =>
            let key := (pagePath, table.tableId)
            if s.emittedOnPage.contains key then (false, s)
            else (true, { s with emittedOnPage := s.emittedOnPage.insert key })
        | _, _ => pure true
    let cfg := (groupPanelConfig group.label group.title group.declared).forBlock data
    let attrs := #[("data-bp-relation-table", table.tableId)]
    let owner : PanelOwner := { title := group.title, label := group.label }
    return some <| renderPanelChip cfg owner total currentIndex? attrs fun _ =>
      if emitTable then
        .element "script" #[
          ("type", "application/json"),
          ("class", "bp-relation-table"),
          ("data-bp-relation-table", table.tableId)
        ] table.rowsHtml
      else
        .empty

end RelatedPanel
end Informal
