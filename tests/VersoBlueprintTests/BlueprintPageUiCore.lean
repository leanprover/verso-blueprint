/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.Informal.Block.Common
import VersoBlueprint.Lib.BrowserString
import VersoBlueprint.PreviewManifest
import VersoBlueprintRuntime.Chunk
import VersoBlueprintRuntime.PopupPlacement
import VersoBlueprintRuntime.PopupState

namespace Verso.VersoBlueprintTests.BlueprintPageUiCore

open Lean
open Verso Doc
open Verso.Genre Manual
open Verso.Output
open VersoBlueprint.Runtime.PopupPlacement
open VersoBlueprint.Runtime.PopupState

-- Fill the store, then read one chunk many times while the others stay cold.
private def fullStore : VersoBlueprint.RecentChunks Nat :=
  (List.range 8).foldl (fun cache i => cache.insert (toString i) i) .empty

#guard
  let (missing, unchanged) := fullStore.getAndPromote "absent"
  let promoted := (List.range 12).foldl (fun cache _ => (cache.getAndPromote "0").2) unchanged
  let next := promoted.insert "8" 8
  missing.isNone && (next.getAndPromote "0").1 == some 0 &&
    (next.getAndPromote "1").1.isNone &&
    (List.range 7).all fun i => (next.getAndPromote (toString (i + 2))).1 == some (i + 2)

-- Replacing an entry refreshes it without consuming a second slot.
#guard
  let replaced := fullStore.insert "0" 100
  (replaced.getAndPromote "1").1 == some 1 &&
    (replaced.getAndPromote "0").1 == some 100 &&
    ((replaced.insert "8" 8).getAndPromote "1").1.isNone

private def approxEq (a b : Float) (eps : Float := 0.001) : Bool :=
  Float.abs (a - b) <= eps

private def wrapperHtml (owner : String) (extraClass : String := "bp_kind_theorem_wrapper") :
    Html :=
  .element "div" #[("class", s!"bp_wrapper {extraClass}"), ("data-bp-owner", owner)] .empty

private def htmlClassAttr? : Html → Option String
  | .element _ attrs _ => (attrs.find? (·.1 == "class")).map (·.2)
  | _ => none

private def hasToken (cls : Option String) (tok : String) : Bool :=
  match cls with
  | some s => (s.splitOn " ").any (· == tok)
  | none => false

-- 1. Build-time HTML block-part joining (`joinAdjacentHtmlParts`)

/-- info: true -/
#guard_msgs in
#eval
  let seq := Html.seq #[
    wrapperHtml "thm_a" "bp_kind_theorem_wrapper",
    wrapperHtml "thm_a" "bp_kind_proof_wrapper",
    wrapperHtml "thm_a" "bp_code_panel_wrapper",
    wrapperHtml "thm_b" "bp_kind_corollary_wrapper"
  ]
  match Informal.joinAdjacentHtmlParts seq with
  | .seq #[stmt, prf, code, cor] =>
    let stmtCls := htmlClassAttr? stmt
    let prfCls := htmlClassAttr? prf
    let codeCls := htmlClassAttr? code
    let corCls := htmlClassAttr? cor
    hasToken stmtCls "bp_part_continues" && !hasToken stmtCls "bp_part_joined" &&
    hasToken prfCls "bp_part_joined" && hasToken prfCls "bp_part_continues" &&
    hasToken codeCls "bp_part_joined" && !hasToken codeCls "bp_part_continues" &&
    !hasToken corCls "bp_part_joined" && !hasToken corCls "bp_part_continues"
  | _ => false

/-- info: true -/
#guard_msgs in
#eval
  -- Intervening non-wrapper element breaks adjacency; empty/outer flags compose cleanly.
  let broken := Html.seq #[
    wrapperHtml "thm_a",
    .element "p" #[] (.text "interlude"),
    wrapperHtml "thm_a"
  ]
  let okBroken :=
    match Informal.joinAdjacentHtmlParts broken with
    | .seq #[first, _, second] =>
      !hasToken (htmlClassAttr? first) "bp_part_continues" &&
      !hasToken (htmlClassAttr? second) "bp_part_joined"
    | _ => false
  let composed := Informal.joinAdjacentHtmlParts
    (Html.seq #[wrapperHtml "thm_a", Html.empty, wrapperHtml "thm_a" "bp_code_panel_wrapper"])
    (outer := { joined := true, continues := true })
  let okComposed :=
    match composed with
    | .seq #[first, second] =>
      hasToken (htmlClassAttr? first) "bp_part_joined" &&
      hasToken (htmlClassAttr? first) "bp_part_continues" &&
      hasToken (htmlClassAttr? second) "bp_part_joined" &&
      hasToken (htmlClassAttr? second) "bp_part_continues"
    | _ => false
  okBroken && okComposed

/-- info: true -/
#guard_msgs in
#eval
  -- `computeBlockPartJoins` joins statement + transparent metadata/hidden markup/empty concat +
  -- proof + inline code panel for the same owner, while breaking on a different owner or paragraph.
  let ((idStmt, idProof, idCode, idCor, idAfterPara), st) :=
    (do
      let a ← (freshId : StateM TraverseState Verso.Multi.InternalId)
      let b ← (freshId : StateM TraverseState Verso.Multi.InternalId)
      let c ← (freshId : StateM TraverseState Verso.Multi.InternalId)
      let d ← (freshId : StateM TraverseState Verso.Multi.InternalId)
      let e ← (freshId : StateM TraverseState Verso.Multi.InternalId)
      pure (a, b, c, d, e)).run (TraverseState.initialize default)
  let thmData : Informal.BlockData := {
    kind := .theorem
    label := `thm_a
    count := 0
  }
  let st := Informal.TraversalIndex.Nodes.saveNode st (Informal.RenderNode.ofBlockData thmData)
  let mkInformal (id : Verso.Multi.InternalId) (label : Name) (isProof : Bool) : Doc.Block Manual :=
    let occ : Informal.BlockOccurrence := {
      label
      count := 0
      role := if isProof then .proof else .authoredStatement
    }
    .other { Informal.Block.informal occ with id := some id } #[]
  let mkCode (id : Verso.Multi.InternalId) (label : Name) : Doc.Block Manual :=
    let cdata : Informal.InlineCodeData := {
      blockId := `testCodeBlock
      label
    }
    .other { name := `Informal.Block.informalCode, id := some id, data := toJson cdata } #[]
  let hiddenMarkup : Doc.Block Manual :=
    .other {
      name := `Informal.Block.externalMarkup
      id := none
      data := Json.mkObj [("display", Json.str "hidden")]
    } #[]
  let groupMeta : Doc.Block Manual :=
    .other { Informal.Block.groupMetadata { label := `g, header := "Group" } with id := none } #[]
  let part : Part Manual := {
    title := #[]
    titleString := "Test"
    metadata := none
    content := #[
      mkInformal idStmt `thm_a false,
      groupMeta,
      hiddenMarkup,
      .concat #[],
      mkInformal idProof `thm_a true,
      .concat #[mkCode idCode `thm_a],
      mkInformal idCor `thm_b false,
      .para #[.text "separator"],
      mkInformal idAfterPara `thm_b true
    ]
    subParts := #[]
  }
  let st := Informal.PreviewManifest.computeBlockPartJoins st part
  Informal.TraversalIndex.BlockPartJoins.joinOf st idStmt == ({ continues := true, joined := false } : Informal.BlockPartJoin) &&
  Informal.TraversalIndex.BlockPartJoins.joinOf st idProof == ({ continues := true, joined := true } : Informal.BlockPartJoin) &&
  Informal.TraversalIndex.BlockPartJoins.joinOf st idCode == ({ continues := false, joined := true } : Informal.BlockPartJoin) &&
  Informal.TraversalIndex.BlockPartJoins.joinOf st idCor == ({ continues := false, joined := false } : Informal.BlockPartJoin) &&
  Informal.TraversalIndex.BlockPartJoins.joinOf st idAfterPara == ({ continues := false, joined := false } : Informal.BlockPartJoin)

-- 2. Pure viewport geometry & anchored placement (`PopupPlacement`)

/-- info: true -/
#guard_msgs in
#eval
  -- Opens below anchor when room exists, never overlaps anchor.
  let anchor : Rect := { left := 100, top := 120, right := 220, bottom := 144 }
  match simulatePlacement 1280 800 anchor 360 220 with
  | some (res, w, h) =>
    res.side == "after" &&
    approxEq res.left 100 &&
    approxEq res.top 152 &&
    approxEq res.cssLeft 100 &&
    approxEq res.cssTop 152 &&
    approxEq w 360 && approxEq h 220
  | none => false

/-- info: true -/
#guard_msgs in
#eval
  -- Flips above anchor near bottom edge of viewport.
  let anchor : Rect := { left := 100, top := 680, right := 220, bottom := 704 }
  match simulatePlacement 1280 800 anchor 360 220 with
  | some (res, w, h) =>
    res.side == "before" &&
    approxEq res.top (680 - 8 - 220) &&
    approxEq w 360 && approxEq h 220
  | none => false

/-- info: true -/
#guard_msgs in
#eval
  -- Narrow mobile viewport (390px): width capped to bounds width, height capped on roomier side without covering anchor.
  let anchor : Rect := { left := 20, top := 340, right := 200, bottom := 370 }
  match simulatePlacement 390 600 anchor 500 400 with
  | some (res, w, h) =>
    -- bounds: left=12, right=378 (width=366), top=12, bottom=588
    -- before = 340 - 12 - 8 = 320, after = 588 - 370 - 8 = 210 -> picks "before", caps h to 320
    res.side == "before" &&
    approxEq w 366 &&
    approxEq h 320 &&
    res.left >= 12 && res.left + w <= 378 &&
    res.top >= 12 && res.top + h <= anchor.top - 8
  | none => false

/-- info: true -/
#guard_msgs in
#eval
  -- Sticky side stays on "after" when >= stickySideMinRoom (160) remains, even if "before" is roomier.
  let anchor : Rect := { left := 100, top := 520, right := 200, bottom := 540 }
  -- bounds: top=12, bottom=788; before=500, after=240 >= 160 -> stays "after" when previousSide="after"
  let stayed :=
    match simulatePlacement 1280 800 anchor 300 280 (previousSide := "after") with
    | some (res, _, h) => res.side == "after" && approxEq h 240
    | none => false
  -- When room drops below 160, flips to roomier side ("before").
  let anchorLow : Rect := { left := 100, top := 650, right := 200, bottom := 670 }
  -- after = 788 - 670 - 8 = 110 < 160 -> flips to "before"
  let flipped :=
    match simulatePlacement 1280 800 anchorLow 300 280 (previousSide := "after") with
    | some (res, _, _) => res.side == "before"
    | none => false
  stayed && flipped

/-- info: true -/
#guard_msgs in
#eval
  -- Anchor scrolled well out of view (y < -400): pinned panel stays clamped inside viewport bounds.
  let anchor : Rect := { left := 80, top := -500, right := 200, bottom := -476 }
  match simulatePlacement 1280 800 anchor 360 300 with
  | some (res, w, h) =>
    res.top >= 12 && res.top + h <= 788 && res.left >= 12 && res.left + w <= 1268
  | none => false

/-- info: true -/
#guard_msgs in
#eval
  -- Beside placement (`vertical := false`) opens right, flips left, and caps cross-axis height.
  let anchorRight : Rect := { left := 1000, top := 100, right := 1150, bottom := 140 }
  let opts : PlacementOptions := { vertical := false, margin := 12, offset := 12 }
  let okFlip :=
    match simulatePlacement 1280 400 anchorRight 300 500 (opts := opts) with
    | some (res, w, h) =>
      res.side == "before" &&
      approxEq w 300 &&
      approxEq h 376 &&
      res.left + w <= anchorRight.left - 12 &&
      res.top >= 12 && res.top + h <= 388
    | none => false
  let okContains :=
    (Rect.mk 10 20 110 120).containsPoint 10 120 &&
    !(Rect.mk 10 20 110 120).containsPoint 9.5 50
  okFlip && okContains

-- 3. Pure popup state machines (`PopupState`)

#guard ownsInlineFocus true false false
#guard ownsInlineFocus false true true
#guard !ownsInlineFocus false false true
#guard !ownsInlineFocus false true false
#guard protectsInlineSelection false true false
#guard !protectsInlineSelection true true false
#guard protectsInlineSelection false false true
#guard protectsInlineSelection true false true

/-- info: true -/
#guard_msgs in
#eval
  -- Hover can time out. Pinning keeps the existing view until a second click.
  let (hovered, opened) := ({} : RelationPopupState).openPopup false
  let (pinned, reopened) := hovered.openPopup true
  let (closed, wasOpen) := pinned.closePopup
  opened && hovered.effectiveMode "hover" == "hover" &&
    hovered.shouldScheduleHide false && !hovered.shouldScheduleHide true &&
    !hovered.shouldCloseOnClick && !reopened && pinned.shouldCloseOnClick &&
    pinned.effectiveMode "hover" == "pinned" && !pinned.shouldScheduleHide false &&
    wasOpen && !closed.shouldScheduleHide false && !closed.shouldCloseOnClick &&
    !closed.closePopup.2

end Verso.VersoBlueprintTests.BlueprintPageUiCore
