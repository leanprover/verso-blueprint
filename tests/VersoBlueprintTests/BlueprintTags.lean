/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.Blueprint.Support
import VersoBlueprintTests.BlueprintTags.BranchA
import VersoBlueprintTests.BlueprintTags.BranchB
import VersoBlueprint.Vbp

open Lean Verso Verso.Genre Manual Informal
open Verso.VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintTags

set_option doc.verso true
set_option verso.blueprint.project "declaredTagsProbe"

/--
error: Tag id cannot be empty
-/
#guard_msgs in
#docs (Manual) emptyTagIdDoc "Empty tag id" :=
:::::::
:::tag "   "
:::
:::::::

/--
error: Tag id 'a,b' cannot contain ','
-/
#guard_msgs in
#docs (Manual) commaTagIdDoc "Comma tag id" :=
:::::::
:::tag "a,b"
:::
:::::::

#docs (Manual) declaredTagsDoc "Declared Tags" :=
:::::::
:::tag "Deferred"
Postponed until main theorem.
:::

:::tag "lowercase"
:::

:::theorem "tags.node1" (tags := "deferred, LOWERCASE, shared-diamond")
Uses case-normalized tags and the diamond-imported shared tag.
:::

:::theorem "tags.node2" (tags := "shared-diamond")
Second local node referencing the shared tag (3 references total across chapters).
:::
:::::::

/--
warning: Tag 'deferred' is declared multiple times with the same description; keeping the first declaration
-/
#guard_msgs in
#docs (Manual) dupSameDescDoc "Duplicate tag same description" :=
:::::::
:::tag "deferred"
Postponed until main theorem.
:::
:::::::

/--
error: Tag 'deferred' has conflicting descriptions
-/
#guard_msgs in
#docs (Manual) dupDiffDescDoc "Duplicate tag conflicting description" :=
:::::::
:::tag "deferred"
Different description.
:::
:::::::

/--
@ +3:34...43
error: Label «tags.badTag» uses unknown tag 'defered'; declare it first with ':::tag'
-/
#guard_msgs (positions := true) in
#docs (Manual) unknownNodeTagDoc "Unknown tag on node" :=
:::::::
:::theorem "tags.badTag" (tags := "defered")
Typo in tag name must fail on the tags argument.
:::
:::::::

private def ensure (condition : Bool) (message : String) : IO Unit := do
  unless condition do throw <| IO.userError message

private def jsonArrayField? (json : Json) (field : String) : Option (Array Json) :=
  match (json.getObjVal? field).toOption with
  | some (.arr values) => some values
  | _ => none

run_cmd Lean.Elab.Command.liftTermElabM do
  let impls := extension_impls%
  -- 1. Diamond import of Shared through BranchA and BranchB has zero conflicts.
  let conflicts ← Informal.Environment.importedConflicts
  unless conflicts.isEmpty do
    throwError "Unexpected imported conflicts on diamond tag import: {repr conflicts}"
  -- 2. Capture RenderModel and verify declared tags table (including 0-use and multi-use tags).
  let model ← captureRenderModel none
  liftM (m := IO) do
    let expectedTags : Array Data.TagDeclaration := #[
      { id := "deferred", description := some "Postponed until main theorem." },
      { id := "lowercase", description := none },
      { id := "shared-diamond", description := some "Shared across sibling chapters through one declaring module." },
      { id := "unused-declared", description := some "Declared tag intentionally referenced by zero nodes." }
    ]
    ensure (model.tags == expectedTags)
      s!"Unexpected RenderModel.tags: {repr model.tags}"
    -- 3. Verify tag chip hover title renders from declared description, and omits title when none.
    let html ← renderManualDocHtmlString impls declaredTagsDoc (model := model)
    ensure (hasSubstr html "<span class=\"bp_metadata_tag\" title=\"Postponed until main theorem.\">deferred</span>" &&
        hasSubstr html "<span class=\"bp_metadata_tag\">lowercase</span>" &&
        hasSubstr html "<span class=\"bp_metadata_tag\" title=\"Shared across sibling chapters through one declaring module.\">shared-diamond</span>")
      s!"Tag chip hover title mismatch: {html}"
    -- 4. Verify manifest.tags and `vbp query tags` include declared 0-use tags and keep 1 row per tag
    -- regardless of how many nodes reference it (0 for unused-declared, 1 for deferred, 3 for shared-diamond).
    let files ← buildManualPreviewDataFiles impls declaredTagsDoc (model := model)
    ensure (files.manifest.tags == expectedTags)
      s!"Unexpected manifest.tags: {repr files.manifest.tags}"
    let plan? ← IO.ofExcept (VersoBlueprint.Vbp.parseQueryPlan ["tags"])
    let some plan := plan? | throw <| IO.userError "Expected query plan for tags"
    match ← plan.run files.manifest.index with
    | .ok json =>
      let tagList := ((jsonArrayField? json "tags").getD #[]).filterMap fun j => j.getStr?.toOption
      ensure (tagList == #["deferred", "lowercase", "shared-diamond", "unused-declared"])
        s!"Unexpected vbp query tags output: {json.compress}"
    | .error missing => throw <| IO.userError s!"Unexpected missing label: {missing.label}"

-- 5. Tags contributed via `Environment.contribute` are normalized and deduplicated at admission
--    (so the summary and rendered nodes agree without splitting `"Late"` vs `"late"`), and
--    undeclared contributed tags are caught at capture time.
run_cmd Lean.Elab.Command.liftTermElabM do
  let impls := extension_impls%
  let savedEnv ← getEnv
  try
    Informal.Environment.registerTag "late" {}
    let some _ ← Informal.Environment.contribute (Name.mkSimple "tags.node1")
      { tags := #["Deferred", "Late"] }
      | throwError "Expected Environment.contribute to succeed for tags.node1"
    let model ← captureRenderModel none
    let some node1 := model.nodes.find? (·.label == Name.mkSimple "tags.node1")
      | throwError "Missing tags.node1 in captured RenderModel"
    unless node1.tags == #["deferred", "lowercase", "shared-diamond", "late"] do
      throwError "Expected normalized deduplicated tags on tags.node1, got: {repr node1.tags}"
    liftM (m := IO) do
      let (_, st) ← traverseManualDocBlocksAndState impls declaredTagsDoc (model := model)
      let siteIndex ← IO.ofExcept (Informal.TraversalIndex.Progress.buildFromState st)
      let (_, tagRollups) :=
        Informal.Commands.collectOwnerAndTagRollups siteIndex.siteEntries siteIndex.actionsByNode
      let deferredSummary := (tagRollups.filter (·.tag.toLower == "deferred")).map (fun r => (r.tag, r.counts.total))
      let lateSummary := (tagRollups.filter (·.tag.toLower == "late")).map (fun r => (r.tag, r.counts.total))
      ensure (deferredSummary == [("deferred", 1)] && lateSummary == [("late", 1)])
        s!"Summary tag rollups split or duplicated mixed-case contributed tags: deferred={repr deferredSummary}, late={repr lateSummary}"
  finally
    setEnv savedEnv

run_cmd Lean.Elab.Command.liftTermElabM do
  let savedEnv ← getEnv
  try
    let some _ ← Informal.Environment.contribute (Name.mkSimple "tags.contributed")
      { introduces := true, kind := some .theorem, tags := #["undeclared-via-contribute"] }
      | throwError "Expected Environment.contribute to succeed before capture"
    let mut caught : Option String := none
    try
      let _ ← captureRenderModel none
    catch err =>
      caught := some (← err.toMessageData.toString)
    unless caught.any (hasSubstr · "Label «tags.contributed» uses unknown tag 'undeclared-via-contribute'; declare it first with ':::tag'") do
      throwError "Expected captureRenderModel to reject undeclared contributed tag, got: {repr caught}"
  finally
    setEnv savedEnv

end Verso.VersoBlueprintTests.BlueprintTags
