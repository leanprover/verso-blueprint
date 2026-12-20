/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.Informal.Block.RelatedPanel
import VersoBlueprint.PreviewManifest.RelatedPanel
import VersoBlueprintTests.BlueprintPreviewWiring.Shared

namespace Verso.VersoBlueprintTests.BlueprintPreviewWiring.RelatedPanel

open Verso.VersoBlueprintTests.Blueprint.Support
open Verso.VersoBlueprintTests.BlueprintPreviewWiring.Shared

private def samplePanelEntry : Informal.RelatedPanel.PanelEntry := {
  previewId := "preview"
  previewKeys := (Informal.PreviewKey.ofString? "preview-key").toArray
  previewTitle := "Target"
  label := Lean.Name.mkSimple "target"
}

private def sampleMissingPreviewPanelEntry : Informal.RelatedPanel.PanelEntry := {
  previewId := "missing-preview"
  previewTitle := "Missing Preview"
  label := Lean.Name.mkSimple "missing.preview"
}

private def sampleOwner : Informal.RelatedPanel.PanelOwner := {
  title := "Source"
  label := Lean.Name.mkSimple "source"
}

private def cachedStatement
    (label : Lean.Name) (count : Nat) (statementUses : Array Informal.Data.UseRef := #[])
    (parent : Option Informal.Data.Parent := none) :
    Informal.BlockData :=
  {
    kind := .definition
    label
    count
    statementUses
    parent
  }

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let decoded := Lean.fromJson? (α := Informal.PreviewKey) (Lean.Json.str "  externalMarkup:Chapter2  ")
    let emptyRejected := Lean.fromJson? (α := Informal.PreviewKey) (Lean.Json.str "")
    let whitespaceRejected := Lean.fromJson? (α := Informal.PreviewKey) (Lean.Json.str "   ")
    match decoded, emptyRejected, whitespaceRejected with
    | .ok key, .error emptyMessage, .error whitespaceMessage =>
        toString key == "externalMarkup:Chapter2" &&
          Lean.toJson key == Lean.Json.str "externalMarkup:Chapter2" &&
          emptyMessage.contains "expected non-empty preview key" &&
          whitespaceMessage.contains "expected non-empty preview key"
    | _, _, _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let entry : Informal.PreviewManifest.RelatedEntry := {
      label := Lean.Name.mkSimple "target"
      title := "Target"
      previewKey := Informal.PreviewKey.ofString? "informal:target:statement"
      dependencies := #[{ facet := .statement }, { facet := .proof }]
    }
    entry.badgeCodes == #["s", "p"]

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let target := Lean.Name.mkSimple "cache.target"
    let source := Lean.Name.mkSimple "cache.source"
    let empty := Lean.Name.mkSimple "cache.empty"
    let group := Lean.Name.mkSimple "cache.group"
    let targetData := cachedStatement target 0 #[{ label := target }]
    let sourceData := cachedStatement source 1
      #[{ label := target, origin := .automatic, intent := .auxiliary }] (some group)
    let emptyData := cachedStatement empty 2
    let state : Verso.Genre.Manual.TraverseState := .initialize {}
    let state := #[targetData, sourceData, emptyData].foldl (init := state) fun state data =>
      let (id, state) := (Verso.Genre.Manual.freshId :
        StateM Verso.Genre.Manual.TraverseState Verso.Multi.InternalId).run state
      let state := Informal.TraversalIndex.Nodes.saveNode state (Informal.RenderNode.ofBlockData data)
      Informal.TraversalIndex.Nodes.saveId state data.label id
    let state := Informal.PreviewManifest.PreparedPreviewState.prepare state |>.state
    let targetEntries := Informal.TraversalIndex.RelatedPanelUsedByCache.data? state target
    let sourceEntries := Informal.TraversalIndex.RelatedPanelUsedByCache.data? state source
    let emptyEntries := Informal.TraversalIndex.RelatedPanelUsedByCache.data? state empty
    let groupMembers := Informal.TraversalIndex.RelatedPanelGroupMembersCache.data? state group
    let sourceWithoutRelations := cachedStatement source 1
    let cacheOnlyState :=
      Informal.TraversalIndex.Nodes.saveNode state (Informal.RenderNode.ofBlockData sourceWithoutRelations)
    let targetPreview := Informal.PreviewCache.Entry.ofBlocks target .statement #[]
    match Informal.RenderingResolution.facet cacheOnlyState
        (Informal.PreviewCache.statementKey target) targetPreview with
    | .error _ => false
    | .ok resolved =>
      let targetManifestEntry := Informal.PreviewManifest.blockEntryOfFacet cacheOnlyState resolved
      let groupedTargetEntry := { targetManifestEntry with parent := some group }
      let cachedGroup? :=
        Informal.PreviewManifest.groupRelationForEntry? cacheOnlyState groupedTargetEntry
      match targetEntries with
      | some #[entry] =>
          let rawEntry := Lean.toJson entry |>.compress
          match entry.dependencies with
          | #[{ facet := .statement, origin := .automatic, intent := .auxiliary }] =>
              entry.sourceLabel == source &&
                !hasSubstr rawEntry "\"count\"" &&
                !hasSubstr rawEntry "\"statementUses\"" &&
                sourceEntries.map Array.isEmpty == some true &&
                emptyEntries.map Array.isEmpty == some true &&
                groupMembers == some #[source] &&
                targetManifestEntry.usedBy.map (·.label) == #[source] &&
                targetManifestEntry.usedBy.map (fun entry => entry.dependencies.map (·.facet)) == #[#[.statement]] &&
                cachedGroup?.map (fun relation => relation.entries.map (·.label)) == some #[source]
          | _ => false
      | _ => false

-- Both routes must give the same facet metadata, including before the
-- reverse cache is prepared. Reverse order is traversal order, not label order.
#eval show IO Unit from do
  let target := cachedStatement `target 1
  let first := { cachedStatement `z 2 #[{ label := `target, intent := .technical }] with
    proofUses := #[{ label := `target, origin := .automatic, intent := .auxiliary }] }
  let last := cachedStatement `a 3 #[{ label := `target }]
  let state : Verso.Genre.Manual.TraverseState := .initialize {}
  let raw := #[last, target, first].foldl (init := state) fun state data =>
    let (id, state) := (Verso.Genre.Manual.freshId :
      StateM Verso.Genre.Manual.TraverseState Verso.Multi.InternalId).run state
    let state := Informal.TraversalIndex.Nodes.saveNode state (Informal.RenderNode.ofBlockData data)
    Informal.TraversalIndex.Nodes.saveId state data.label id
  let statement : Informal.Relation.Dependency := { facet := .statement, intent := .technical }
  let proof : Informal.Relation.Dependency := { facet := .proof, origin := .automatic, intent := .auxiliary }
  for state in #[raw, Informal.RelatedPanel.patchRelationCaches raw] do
    let incoming := Informal.RelatedPanel.usedByEntries state target
    let deps facet := (Informal.RelatedPanel.usesEntries state first facet).map (·.dependencies)
    unless incoming.map (·.label) == #[`z, `a] &&
        incoming.map (·.dependencies) == #[#[statement, proof], #[{ facet := .statement }]] &&
        deps none == #[#[statement, proof]] && deps (some .proof) == #[#[proof]] &&
        deps (some .statement) == #[#[statement]] do
      throw <| IO.userError "Forward, reverse or facet selection changed the dependency metadata"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let statementEntry : Informal.PreviewManifest.RelatedEntry := {
      label := Lean.Name.mkSimple "manifest.statement"
      title := "Manifest statement"
      dependencies := #[{ facet := .statement }]
    }
    let proofEntry : Informal.PreviewManifest.RelatedEntry := {
      label := Lean.Name.mkSimple "manifest.proof"
      title := "Manifest proof"
      dependencies := #[{ facet := .proof }]
    }
    let panelEntries := Informal.PreviewManifest.relatedPanelEntries
      #[statementEntry, proofEntry]
      statementEntry.label
      "manifest-relation"
    let render cfg := Informal.RelatedPanel.renderPanel cfg sampleOwner panelEntries |>.render
    let usedBy := render (Informal.RelatedPanel.usedByPanelConfig none)
    -- A uses panel covers one facet, so its rows drop the statement/proof badge.
    let uses := render (Informal.RelatedPanel.statementUsesPanelConfig (Lean.Name.mkSimple "manifest.source"))
    match panelEntries[0]?, panelEntries[1]? with
    | some statementPanelEntry, some proofPanelEntry =>
        statementPanelEntry.badgeCodes == #["s"] &&
          proofPanelEntry.badgeCodes == #["p"] &&
          hasSubstr usedBy "[\"s\"]" &&
          hasSubstr usedBy "[\"p\"]" &&
          !hasSubstr uses "[\"s\"]" &&
          !hasSubstr uses "[\"p\"]"
    | _, _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let punctuatedLabel : Informal.PreviewManifest.RelatedEntry := {
      label := Lean.Name.mkSimple "Chapter2:Introduction"
      title := "Introduction"
    }
    let unlabeledWithPreview : Informal.PreviewManifest.RelatedEntry := {
      label := Lean.Name.mkSimple ""
      title := ""
      previewKey := Informal.PreviewKey.ofString? "externalMarkup:Chapter2"
    }
    let unlabeledWithoutPreview : Informal.PreviewManifest.RelatedEntry := {
      label := Lean.Name.mkSimple ""
      title := ""
    }
    punctuatedLabel.displayLabel == "Chapter2:Introduction" &&
      unlabeledWithPreview.displayLabel == "externalMarkup:Chapter2" &&
      unlabeledWithoutPreview.displayLabel == "unlabeled relation"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let baseFields := [
      ("label", Lean.toJson (Lean.Name.mkSimple "target")),
      ("title", Lean.Json.str "Target"),
      ("dependencies", Lean.toJson (#[] : Array Informal.Relation.Dependency))
    ]
    let decode (previewKey? : Option Lean.Json) :=
      let fields :=
        match previewKey? with
        | none => baseFields
        | some previewKey => baseFields ++ [("previewKey", previewKey)]
      Lean.fromJson? (α := Informal.PreviewManifest.RelatedEntry) (Lean.Json.mkObj fields)
    let missingOk :=
      match decode none with
      | .ok entry => entry.previewKey.isNone
      | .error _ => false
    let nullOk :=
      match decode (some Lean.Json.null) with
      | .ok entry => entry.previewKey.isNone
      | .error _ => false
    let stringOk :=
      match decode (some (Lean.Json.str "externalMarkup:Chapter2")) with
      | .ok entry => entry.previewKey == Informal.PreviewKey.ofString? "externalMarkup:Chapter2"
      | .error _ => false
    let emptyRejected :=
      match decode (some (Lean.Json.str "")) with
      | .ok _ => false
      | .error message => message.contains "expected non-empty preview key"
    missingOk && nullOk && stringOk && emptyRejected

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let source := Lean.Name.mkSimple "source"
    let statementCfg := Informal.RelatedPanel.statementUsesPanelConfig source
    let proofCfg := Informal.RelatedPanel.proofUsesPanelConfig source
    statementCfg.eyebrow 2 == "Statement uses · 2" &&
      statementCfg.chipTitle 1 == "Statement dependencies used by source" &&
      proofCfg.eyebrow 2 == "Proof uses · 2" &&
      proofCfg.chipTitle 1 == "Proof dependencies used by source" &&
      (Informal.RelatedPanel.usedByPanelConfig none).eyebrow 1 == "Used by · 1" &&
      -- A declared group's header names it; an undeclared one has no title to name.
      (Informal.RelatedPanel.groupPanelConfig source "Public results" true).eyebrow 2 ==
        "Group · Public results · 2 blocks" &&
      (Informal.RelatedPanel.groupPanelConfig source "Public results" false).eyebrow 1 == "Group · 1 block" &&
      (Informal.RelatedPanel.groupPanelConfig source "Group" true).note?.isNone &&
      (Informal.RelatedPanel.groupPanelConfig source "Group" false).note?.isSome

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let cfg := Informal.RelatedPanel.statementUsesPanelConfig (Lean.Name.mkSimple "source")
    let singleOut :=
      (Informal.RelatedPanel.renderPanel cfg sampleOwner #[sampleMissingPreviewPanelEntry]).render
    let panelOut := (Informal.RelatedPanel.renderPanel cfg sampleOwner
      #[sampleMissingPreviewPanelEntry, samplePanelEntry]).render
    let currentOnly := (Informal.RelatedPanel.renderPanel cfg sampleOwner
      #[{ samplePanelEntry with current := true }]).render
    -- One row opens the same popup as many: there is no separate inline preview path.
    !hasSubstr singleOut "bp_inline_preview_ref" &&
      hasSubstr singleOut "data-bp-relation-eyebrow=\"Statement uses · 1\"" &&
      hasSubstr singleOut "data-bp-relation-title=\"Source\"" &&
      hasSubstr singleOut "data-bp-preview-mode=\"pinned\"" &&
      -- A panel listing only its own block has nothing to show.
      hasSubstr currentOnly "bp_relation_chip_empty" &&
      !hasSubstr currentOnly "bp-relation-entries" &&
      hasSubstr singleOut "class=\"bp-relation-entries\"" &&
      hasSubstr singleOut "Missing Preview" &&
      !hasSubstr singleOut "data-bp-preview-key=" &&
      hasSubstr panelOut "class=\"bp-relation-entries\"" &&
      hasSubstr panelOut "Missing Preview" &&
      hasSubstr panelOut "preview-key" &&
      !hasSubstr panelOut "data-bp-relation-preview-id=\"missing-preview\"" &&
      !hasSubstr panelOut "data-bp-relation-preview-key=\"preview-key\""

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let cfg := Informal.RelatedPanel.statementUsesPanelConfig (Lean.Name.mkSimple "source")
    let unsafeEntry : Informal.RelatedPanel.PanelEntry := {
      previewId := "unsafe-preview"
      previewTitle := "</script><script>unsafeRelationPayload()"
      label := Lean.Name.mkSimple "unsafe.payload"
    }
    let out := Informal.RelatedPanel.renderPanel cfg sampleOwner #[unsafeEntry, samplePanelEntry] |>.render
    hasSubstr out "\\u003c/script>\\u003cscript>unsafeRelationPayload()" &&
      !hasSubstr out "</script><script>unsafeRelationPayload()"

/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    let (out, st) ← renderManualDocHtmlStringAndState manualImpls usedByPreviewDoc
    let relationJs? := findRelationPanelJs? st
    pure (
      hasSubstr out "used by 2" &&
      !hasSubstr out "class=\"bp_extra_slot bp_extra_slot_group\"" &&
      hasSubstr out "class=\"bp_extra_slot bp_extra_slot_uses\"" &&
      hasSubstr out "class=\"bp_extra_slot bp_extra_slot_used_by\"" &&
      hasSubstr out "class=\"bp_relation_wrap\"" &&
      hasSubstr out "data-bp-relation-eyebrow=\"Used by · 2\"" &&
      hasSubstr out "class=\"bp-relation-entries\"" &&
      -- The runtime builds the popup; pages carry only the chip and its rows.
      !hasSubstr out "bp_relation_panel" &&
      !hasSubstr out "class=\"bp_relation_item bp_relation_item_active\"" &&
      !hasSubstr out "data-bp-relation-preview-id" &&
      !hasSubstr out "data-bp-relation-preview-key=" &&
      hasSubstr out "\"s\"" &&
      hasSubstr out "\"p\"" &&
      hasSubstr out "\"oa\"" &&
      hasSubstr out "\"it\"" &&
      hasSubstr out "\"ia\"" &&
      !hasSubstr out "bp_uses_chip" &&
      !hasSubstr out "bp_uses_origin_badge" &&
      !hasSubstr out "bp_uses_intent_badge" &&
      hasExtraCss st ".bp_preview_panel.bp_relation_panel_placed" &&
      hasExtraCss st ".bp_relation_preview_label" &&
      hasExtraCss st ".bp_relation_badge_origin::before" &&
      hasExtraCss st ".bp_relation_badge_intent_technical" &&
      appearsBefore out "class=\"bp_extra_slot bp_extra_slot_uses\"" "class=\"bp_extra_slot bp_extra_slot_used_by\"" &&
      appearsBefore out "class=\"bp_extra_slot bp_extra_slot_used_by\"" "class=\"bp_extra_slot bp_extra_slot_code\"" &&
      relationJs?.isNone &&
      !hasExtraJs st "window.VersoBlueprint.onRenderReady"
    )

/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    let out ← renderManualDocHtmlString manualImpls usedBySinglePreviewDoc
    pure (
      hasSubstr out "uses 1" &&
      hasSubstr out "uses 0" &&
      hasSubstr out "used by 1" &&
      hasSubstr out "used by 0" &&
      hasSubstr out "bp_code_link_status_absent" &&
      hasSubstr out "bp_code_link_empty" &&
      hasSubstr out "No associated Lean declarations" &&
      hasSubstr out ">○</span>" &&
      hasSubstr out ">L∃∀N</span>" &&
      hasSubstr out "class=\"bp_relation_chip bp_relation_chip_empty\"" &&
      hasSubstr out "data-bp-relation-eyebrow=\"Used by · 1\"" &&
      hasSubstr out "data-bp-relation-eyebrow=\"Statement uses · 1\"" &&
      !hasSubstr out "data-bp-preview-id=\"bp-used-by-" &&
      !hasSubstr out "data-bp-preview-footer-html="
    )

/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    let (out, st) ← renderManualDocHtmlStringAndState manualImpls usesPreviewDoc
    let relationJs? := findRelationPanelJs? st
    pure (
      hasSubstr out "uses 2" &&
      hasSubstr out "class=\"bp_extra_slot bp_extra_slot_uses\"" &&
      hasSubstr out "class=\"bp_relation_chip\"" &&
      hasSubstr out "data-bp-relation-eyebrow=\"Statement uses · 2\"" &&
      hasSubstr out "data-bp-relation-eyebrow=\"Proof uses · 2\"" &&
      hasSubstr out "class=\"bp-relation-entries\"" &&
      !hasSubstr out "data-bp-relation-preview-id=\"bp-uses-" &&
      hasSubstr out "def:uses.hidden" &&
      hasSubstr out "def:uses.inline" &&
      hasSubstr out "def:uses.proof" &&
      hasSubstr out "def:uses.proof.extra" &&
      hasSubstr out "\"oa\"" &&
      hasSubstr out "\"it\"" &&
      hasSubstr out "\"ia\"" &&
      !hasSubstr out "bp_uses_chip" &&
      !hasSubstr out "bp_uses_origin_badge" &&
      !hasSubstr out "bp_uses_intent_badge" &&
      appearsBefore out "class=\"bp_extra_slot bp_extra_slot_uses\"" "class=\"bp_extra_slot bp_extra_slot_used_by\"" &&
      appearsBefore out "class=\"bp_extra_slot bp_extra_slot_used_by\"" "class=\"bp_extra_slot bp_extra_slot_code\"" &&
      relationJs?.isNone
    )

/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    let (out, st) ← renderManualDocHtmlStringAndState manualImpls groupPreviewDoc
    let relationJs? := findRelationPanelJs? st
    pure (
      hasSubstr out "class=\"bp_extra_slot bp_extra_slot_group\"" &&
      hasSubstr out "class=\"bp_extra_slot bp_extra_slot_uses\"" &&
      hasSubstr out "class=\"bp_extra_slot bp_extra_slot_used_by\"" &&
      appearsBefore out "class=\"bp_extra_slot bp_extra_slot_group\"" "class=\"bp_extra_slot bp_extra_slot_uses\"" &&
      appearsBefore out "class=\"bp_extra_slot bp_extra_slot_uses\"" "class=\"bp_extra_slot bp_extra_slot_used_by\"" &&
      appearsBefore out "class=\"bp_extra_slot bp_extra_slot_used_by\"" "class=\"bp_extra_slot bp_extra_slot_code\"" &&
      hasSubstr out "data-bp-relation-eyebrow=\"Group · " &&
      hasSubstr out "data-bp-relation-title=\"Preview group title.\"" &&
      hasSubstr out "class=\"bp-relation-entries\"" &&
      !hasSubstr out "class=\"bp_relation_item bp_relation_item_active\"" &&
      hasSubstr out "Preview group title." &&
      hasSubstr out "used by 1" &&
      relationJs?.isNone
    )

/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    let out ← renderManualDocHtmlString manualImpls missingGroupPreviewDoc
    pure (
      hasSubstr out "bp_relation_chip_warn" &&
      hasSubstr out "data-bp-relation-note=" &&
      hasSubstr out "grp:missing"
    )

/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    let out ← renderManualDocHtmlString manualImpls singleDeclaredGroupDoc
    pure (
      !hasSubstr out "class=\"bp_extra_slot bp_extra_slot_group\"" &&
      !hasSubstr out "bp_relation_chip_warn" &&
      !hasSubstr out "data-bp-relation-preview-id=\"bp-group-"
    )

#eval show IO Unit from do
  -- Shared page-local group tables: build rows once per group, emit the table
  -- at most once per page, reconstruct exact per-occurrence state, preserve
  -- links, unavailable previews, script escaping, deferred resolution, and
  -- scale linearly across many group members.
  let addMember (st : Verso.Genre.Manual.TraverseState) (bd : Informal.BlockData)
      (pagePath : Verso.Multi.Path) : Verso.Genre.Manual.TraverseState :=
    let (id, st) := (Verso.Genre.Manual.freshId :
      StateM Verso.Genre.Manual.TraverseState Verso.Multi.InternalId).run st
    let (_, st) := (Verso.Genre.Manual.externalTag id pagePath bd.label.toString :
      StateM Verso.Genre.Manual.TraverseState Verso.Genre.Manual.Tag).run st
    let st := Informal.TraversalIndex.Nodes.saveNode st (Informal.RenderNode.ofBlockData bd)
    let st := Informal.TraversalIndex.Nodes.saveId st bd.label id
    Informal.TraversalIndex.TraversalPreviews.saveSelected st id
      (Informal.PreviewCache.Entry.ofBlocks bd.label .statement #[.para #[.text "body"]])
  let groupLabel := Lean.Name.mkSimple "shared_group"
  let memberSpecs : Array (Lean.Name × Option String × Verso.Multi.Path) := #[
    (Lean.Name.mkSimple "grp_a", some "Alpha </script><script>", #["pageA"]),
    (Lean.Name.mkSimple "grp_b", some "Beta", #["pageA"]),
    (Lean.Name.mkSimple "grp_c", some "Gamma", #["pageA"]),
    (Lean.Name.mkSimple "grp_d", some "Delta", #["pageB"]),
    (Lean.Name.mkSimple "grp_e", some "Epsilon", #["pageB"])
  ]
  let mut st : Verso.Genre.Manual.TraverseState := .initialize {}
  st := Informal.TraversalIndex.Groups.saveData st groupLabel <|
    Lean.toJson ({ label := groupLabel, header := "Shared Group Title" } : Informal.GroupBlockData)
  let mut blocks : Array (Informal.BlockData × Verso.Multi.Path) := #[]
  for h : i in [:memberSpecs.size] do
    let (lbl, title?, pagePath) := memberSpecs[i]
    let bd : Informal.BlockData := {
      kind := .lemma
      label := lbl
      count := i + 1
      partPrefix := title?
      parent := some groupLabel
    }
    blocks := blocks.push (bd, pagePath)
    st := addMember st bd pagePath
  st := Informal.RelatedPanel.patchRelationCaches st
  -- Only grp_a and grp_d have available default previews; others have unavailable previews.
  let availSet : Std.HashSet String :=
    ({} : Std.HashSet String)
      |>.insert (Informal.PreviewCache.statementKey (Lean.Name.mkSimple "grp_a"))
      |>.insert (Informal.PreviewCache.statementKey (Lean.Name.mkSimple "grp_d"))
  let renderPreview := Informal.PreviewResources.immediate (fun k => availSet.contains k.value)
  let session ← Informal.RelatedPanel.newGroupTableSession
  let mut pageAHtml := ""
  let mut pageBHtml := ""
  for (bd, pagePath) in blocks do
    let some chip ← Informal.RelatedPanel.renderGroupExtra st bd
        (some pagePath) (some session) renderPreview
      | throw <| IO.userError s!"Missing group extra for {bd.label}"
    if pagePath == #["pageA"] then
      pageAHtml := pageAHtml ++ chip.render
    else
      pageBHtml := pageBHtml ++ chip.render
  let tableMarker := "class=\"bp-relation-table\""
  unless countSubstr pageAHtml tableMarker == 1 && countSubstr pageBHtml tableMarker == 1 do
    throw <| IO.userError s!"Expected 1 shared table per page, got A={countSubstr pageAHtml tableMarker}, B={countSubstr pageBHtml tableMarker}"
  unless countSubstr pageAHtml "data-bp-relation-table=\"shared_group\"" == 4 &&
      countSubstr pageBHtml "data-bp-relation-table=\"shared_group\"" == 3 do
    throw <| IO.userError "Unexpected data-bp-relation-table occurrences on pages A/B"
  for idx in [:3] do
    unless hasSubstr pageAHtml s!"data-bp-relation-current-index=\"{idx}\"" do
      throw <| IO.userError s!"Page A missing current index {idx}"
  for idx in [3:5] do
    unless hasSubstr pageBHtml s!"data-bp-relation-current-index=\"{idx}\"" do
      throw <| IO.userError s!"Page B missing current index {idx}"
  unless hasSubstr pageAHtml "\\u003c/script>\\u003cscript>" &&
      !hasSubstr pageAHtml "Alpha </script><script>" do
    throw <| IO.userError "Shared group table failed to escape </script>"
  -- Extract JSON table from Page A and Page B and verify exact equality and fields.
  let extractTable (html : String) : IO (Array (Array Lean.Json)) := do
    let some after := (html.splitOn "data-bp-relation-table=\"shared_group\">")[1]?
      | throw <| IO.userError "Missing shared table script body"
    let raw := (after.splitOn "</script>").head!
    match Lean.Json.parse raw >>= Lean.fromJson? (α := Array (Array Lean.Json)) with
    | .ok rows => pure rows
    | .error err => throw <| IO.userError s!"Failed to decode shared group table: {err}"
  let rowsA ← extractTable pageAHtml
  let rowsB ← extractTable pageBHtml
  unless rowsA == rowsB && rowsA.size == 5 do
    throw <| IO.userError s!"Page A and Page B shared tables differed or had wrong length ({rowsA.size}/{rowsB.size})"
  -- Verify unavailable previews are null, available ones keep keys, links are preserved,
  -- and base rows have active=false, current=false.
  for h : i in [:rowsA.size] do
    let row := rowsA[i]
    let (lbl, _, pagePath) := memberSpecs[i]!
    let expectKey := availSet.contains (Informal.PreviewCache.statementKey lbl)
    let expectedHref := s!"{pagePath[0]!}/#{lbl.toString.sluggify}"
    unless row.size == 8 &&
        (row[1]! != Lean.Json.null) == expectKey &&
        row[2]! == Lean.Json.str lbl.toString &&
        row[3]! == Lean.Json.str expectedHref &&
        row[5]! == Lean.Json.bool false &&
        row[7]! == Lean.Json.bool false do
      throw <| IO.userError s!"Unexpected base row {i}: {row} (expected href {expectedHref})"
  -- Verify deferred PreviewResources path resolves the shared table identically.
  let some (firstBlock, _) := blocks[0]? | throw <| IO.userError "Empty test blocks"
  let some (secondBlock, _) := blocks[1]? | throw <| IO.userError "Missing second test block"
  let deferredSession ← Informal.RelatedPanel.newGroupTableSession
  let some deferredChip ← Informal.RelatedPanel.renderGroupExtra st firstBlock
      (some #["pageA"]) (some deferredSession) Informal.PreviewResources.deferred
    | throw <| IO.userError "Missing deferred group extra"
  let .ok finishedChip := Informal.PreviewResources.finish
      (fun k => availSet.contains k.value) deferredChip (fun k => availSet.contains k.value)
    | throw <| IO.userError "Failed to finish deferred shared group table"
  let rowsDeferred ← extractTable finishedChip.render
  unless rowsDeferred == rowsA do
    throw <| IO.userError "Deferred and immediate shared group tables diverged"
  -- Detached call (pagePath? := none) must remain self-contained with its own table.
  let some detachedChip ← Informal.RelatedPanel.renderGroupExtra st secondBlock
      none (some session) renderPreview
    | throw <| IO.userError "Missing detached group extra"
  unless countSubstr detachedChip.render tableMarker == 1 &&
      hasSubstr detachedChip.render "data-bp-relation-current-index=\"1\"" do
    throw <| IO.userError "Detached group chip did not emit a self-contained table"
  -- Scaling control: 400 group members across 2 pages emit only 2 tables total.
  let scaleGroup := Lean.Name.mkSimple "scale_group"
  let mut scaleSt : Verso.Genre.Manual.TraverseState := .initialize {}
  scaleSt := Informal.TraversalIndex.Groups.saveData scaleSt scaleGroup <|
    Lean.toJson ({ label := scaleGroup, header := "Large Scale Group" } : Informal.GroupBlockData)
  let scaleCount := 400
  let mut scaleBlocks : Array (Informal.BlockData × Verso.Multi.Path) := Array.mkEmpty scaleCount
  for i in [:scaleCount] do
    let lbl := Lean.Name.mkSimple s!"scale_member_{i}"
    let bd : Informal.BlockData := {
      kind := .theorem
      label := lbl
      count := i + 1
      parent := some scaleGroup
    }
    let pagePath : Verso.Multi.Path := if i < 200 then #["scalePage1"] else #["scalePage2"]
    scaleBlocks := scaleBlocks.push (bd, pagePath)
    scaleSt := addMember scaleSt bd pagePath
  scaleSt := Informal.RelatedPanel.patchRelationCaches scaleSt
  let scaleSession ← Informal.RelatedPanel.newGroupTableSession
  let mut totalTables := 0
  let mut totalBytes := 0
  for (bd, pagePath) in scaleBlocks do
    let some chip ← Informal.RelatedPanel.renderGroupExtra scaleSt bd
        (some pagePath) (some scaleSession) (Informal.PreviewResources.immediate (fun _ => true))
      | throw <| IO.userError s!"Missing scale group extra {bd.label}"
    let html := chip.render
    totalTables := totalTables + countSubstr html tableMarker
    totalBytes := totalBytes + html.utf8ByteSize
  unless totalTables == 2 do
    throw <| IO.userError s!"Expected 2 shared tables across 2 pages for 400 members, got {totalTables}"
  -- Without sharing, 400 chips × 400 rows would exceed 16 MB; with sharing, 2 tables + 400 chips is < 400 KB.
  unless totalBytes < 400000 do
    throw <| IO.userError s!"Shared 400-member group emitted unexpectedly large HTML ({totalBytes} bytes)"

end Verso.VersoBlueprintTests.BlueprintPreviewWiring.RelatedPanel
