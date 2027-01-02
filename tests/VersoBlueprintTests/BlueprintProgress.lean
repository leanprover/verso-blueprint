/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint
import VersoBlueprint.Vbp
import VersoBlueprintTests.Blueprint.Support

open Lean Verso Verso.Genre Manual Informal
open Verso.VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintProgress

set_option doc.verso true
set_option verso.blueprint.project "progressProbe"

theorem completeHelper : True := True.intro

theorem openStub : True := by sorry

theorem refutedStub : False := by sorry

theorem outsideSiteStub : True := by sorry

@[blueprint "pr.outsideSite"]
theorem outsideSiteDecl : True := outsideSiteStub

#docs (Manual) overviewDoc "Live Progress Overview" :=
:::::::
:::group "grp_core"
Core Strategy
:::

:::author "alice" (name := "Alice Example")
:::

:::tag "count-steps"
:::

:::tag "shared"
:::

:::tag "refuted"
:::

:::tag "count-passes"
:::

:::tag "count_1&<2>"
:::

:::tag "deferred"
Declared tag with zero attached nodes.
:::

:::theorem "pr.complete" (parent := "grp_core") (owner := "alice") (tags := "count-steps, shared") (lean := "completeHelper") (policyOptOuts := "[{\"kind\":\"formalization\"}]")
A completed theorem with a checked Lean proof.
:::

:::theorem "pr.openNative" (parent := "grp_core") (owner := "alice") (tags := "count-steps, shared") (lean := "openStub") (policyOptOuts := "[{\"kind\":\"formalization\"}]")
An open theorem with a sorry stub.
:::

:::theorem "pr.refuted" (tags := "count-steps, refuted") (lean := "refutedStub") (policyOptOuts := "[{\"kind\":\"formalization\"}]")
An isolated refuted test fixture excluded from active counts.
:::

:::theorem "pr.openProse" (parent := "grp_core") (tags := "count-steps, count-passes")
A ready prose-only obligation with no unfinished prerequisites.
:::

:::theorem "pr.blockedProse" (tags := "count-passes, count_1&<2>")
A blocked prose-only obligation that depends on {uses "pr.openProse"}[].
:::

Open steps: {blueprint_count (tag := "Count-Steps") (exclude_tag := "REFUTED") (completion := "incomplete")}[] / {blueprint_count (tag := "count-steps") (exclude_tag := "refuted")}[] (complete: {blueprint_count (tag := "count-steps") (exclude_tag := "refuted") (completion := "complete")}[], ready: {blueprint_count (tag := "count-steps") (exclude_tag := "refuted") (ready := true)}[], ready-prose: {blueprint_count (tag := "count-steps") (exclude_tag := "refuted") (action := "create-target")}[]).

Group open: {blueprint_count (group := "Core Strategy") (completion := "incomplete")}[] · Owner Alice complete: {blueprint_count (owner := "Alice Example") (completion := "complete")}[] · Special tag: {blueprint_count (tag := "count_1&<2>")}[] · Deferred (0-node tag): {blueprint_count (tag := "deferred")}[] · Excluding deferred: {blueprint_count (tag := "count-steps") (exclude_tag := "deferred")}[]

{blueprint_list (tag := "count-steps") (exclude_tag := "refuted") (ready := true) (title := "Ready step obligations")}

{blueprint_list (tag := "count-passes") (completion := "incomplete") (title := "Open passes")}

{blueprint_summary}
:::::::

#docs (Manual) unknownTagDoc "Unknown tag query" :=
:::::::
Count: {blueprint_count (tag := "does-not-exist")}[]
:::::::

#docs (Manual) unknownExcludeTagDoc "Unknown exclude tag query" :=
:::::::
Count: {blueprint_count (exclude_tag := "does-not-exist")}[]
:::::::

#docs (Manual) unknownOwnerDoc "Unknown owner query" :=
:::::::
Count: {blueprint_count (owner := "Nobody")}[]
:::::::

#docs (Manual) unknownGroupDoc "Unknown group query" :=
:::::::
Count: {blueprint_count (group := "Missing Group")}[]
:::::::

/--
error: blueprint_count expects an empty body `[]`; configure filters with named options such as `(tag := "...") (completion := "incomplete")`
-/
#guard_msgs in
#docs (Manual) badNonEmptyBody "Bad non-empty role body" :=
:::::::
Count: {blueprint_count (tag := "count-steps")}[text]
:::::::

/--
error: 'tag' must contain at least one non-empty tag
-/
#guard_msgs in
#docs (Manual) badEmptyTag "Bad empty tag" :=
:::::::
Count: {blueprint_count (tag := " , ")}[]
:::::::

/--
error: unknown completion value 'bogus'; expected one of complete, incomplete, unassessed, uncaptured
-/
#guard_msgs in
#docs (Manual) badCompletion "Bad completion" :=
:::::::
Count: {blueprint_count (completion := "bogus")}[]
:::::::

/--
error: unknown action value 'bogus'; expected one of finish-native, create-target
-/
#guard_msgs in
#docs (Manual) badAction "Bad action" :=
:::::::
Count: {blueprint_count (action := "bogus")}[]
:::::::

private def ensure (condition : Bool) (message : String) : IO Unit := do
  unless condition do throw <| IO.userError message

private def jsonField? (json : Json) (field : String) : Option Json :=
  (json.getObjVal? field).toOption

private def jsonNatField? (json : Json) (field : String) : Option Nat :=
  (json.getObjValAs? Nat field).toOption

private def jsonArrayField? (json : Json) (field : String) : Option (Array Json) :=
  match jsonField? json field with
  | some (.arr values) => some values
  | _ => none

run_cmd Lean.Elab.Command.liftTermElabM do
  let impls := extension_impls%
  let model ← captureDefaultFormalizationModel
  let unassessed ← unassessedRenderModel
  liftM (m := IO) do
    -- 1. Render HTML and TeX from the captured RenderModel.
    let (blocks, st) ← traverseManualDocBlocksAndState impls overviewDoc (model := model)
    let (html, _) ← renderManualDocHtmlStringAndState impls overviewDoc (model := model)
    let tex ← renderManualBlocksTeXWithState impls blocks st

    -- Verify TraversalIndex.Progress.buildFromState partitions site vs outside-site on demand
    -- and matches PreviewManifest.prepareSiteInputs across rendered blocks, preview-only nodes,
    -- external-markup-only nodes, and outside-site nodes.
    let siteIndex ← IO.ofExcept (Informal.TraversalIndex.Progress.buildFromState st)
    ensure (siteIndex.siteEntries.size == 5 &&
        siteIndex.outsideSiteEntries.any (·.label == Name.mkSimple "pr.outsideSite"))
      s!"Unexpected site/outside-site partition: site={siteIndex.siteEntries.size}, outside={siteIndex.outsideSiteEntries.size}"
    let previewOnlyLabel := Name.mkSimple "pr.previewOnly"
    let markupOnlyLabel := Name.mkSimple "pr.markupOnly"
    let some baseNode := model.nodes.find? (·.label == Name.mkSimple "pr.outsideSite")
      | throw <| IO.userError "Expected pr.outsideSite in RenderModel"
    let previewOnlyNode : Informal.RenderNode := { baseNode with label := previewOnlyLabel }
    let markupOnlyNode : Informal.RenderNode := { baseNode with label := markupOnlyLabel }
    let markupSet := ({} : Informal.Data.ExternalMarkupSet).insert
      { language := .tex, slot := "statement", raw := "x = x" }
    let stParity :=
      Informal.TraversalIndex.Nodes.saveNode
        (Informal.TraversalIndex.Nodes.saveNode st previewOnlyNode)
        markupOnlyNode
    let stParity := Informal.TraversalIndex.TraversalPreviews.saveData stParity
      (Informal.PreviewCache.statementKey previewOnlyLabel)
      (toJson (Informal.PreviewCache.Entry.ofBlocks previewOnlyLabel .statement #[]))
    let stParity := Informal.TraversalIndex.ExternalMarkup.saveData stParity
      markupOnlyLabel
      (toJson ({ label := markupOnlyLabel, markup := markupSet } : Informal.Data.ExternalMarkupData))
    let paritySiteIndex ← IO.ofExcept (Informal.TraversalIndex.Progress.buildFromState stParity)
    let parityFiles ← Informal.PreviewManifest.buildPreviewDataFiles none impls
      (fun err => throw <| IO.userError err)
      (Informal.PreviewManifest.PreparedPreviewState.prepare stParity)
    let siteLabels := (paritySiteIndex.siteEntries.map (·.label)).qsort (·.toString < ·.toString)
    let manifestLabels := (parityFiles.manifest.nodes.map (·.label)).qsort (·.toString < ·.toString)
    ensure (siteLabels == manifestLabels &&
        siteLabels.contains previewOnlyLabel &&
        siteLabels.contains markupOnlyLabel &&
        !siteLabels.contains (Name.mkSimple "pr.outsideSite"))
      s!"Site inclusion disagreed with manifest.nodes: site={repr siteLabels}, manifest={repr manifestLabels}"

    -- Verify inline counts (HTML & TeX), case-insensitive tags, owner/group/special-char/0-node declared tag filters.
    ensure (hasSubstr html "Open steps: <span class=\"bp_progress_count\">2</span> / <span class=\"bp_progress_count\">3</span> (complete: <span class=\"bp_progress_count\">1</span>, ready: <span class=\"bp_progress_count\">2</span>, ready-prose: <span class=\"bp_progress_count\">1</span>)." &&
        hasSubstr html "Group open: <span class=\"bp_progress_count\">2</span> · Owner Alice complete: <span class=\"bp_progress_count\">1</span> · Special tag: <span class=\"bp_progress_count\">1</span> · Deferred (0-node tag): <span class=\"bp_progress_count\">0</span> · Excluding deferred: <span class=\"bp_progress_count\">4</span>")
      s!"Inline blueprint_count HTML mismatch: {html}"
    ensure (hasSubstr tex "Open steps: 2 / 3 (complete: 1, ready: 2, ready-prose: 1)." &&
        hasSubstr tex "\\begin{itemize}")
      s!"TeX output mismatch: {tex}"

    -- Verify `{blueprint_list}` renders clickable links, ready action badges, and omits completed/refuted nodes.
    ensure (hasSubstr html "Ready step obligations" &&
        hasSubstr html "data-bp-label=\"pr.openNative\"" &&
        hasSubstr html "data-bp-label=\"pr.openProse\"" &&
        hasSubstr html "finish-native: proof" &&
        hasSubstr html "create-target: statement" &&
        hasSubstr html "Open passes" &&
        hasSubstr html "data-bp-label=\"pr.blockedProse\"")
      s!"blueprint_list HTML mismatch: {html}"

    -- Verify `blueprint_summary` uses the shared rollup and labels project vs site scope clearly.
    ensure (hasSubstr html "Total project entries" &&
        hasSubstr html "Project-wide (5 in this site)." &&
        hasSubstr html "Outside this site" &&
        hasSubstr html "open: 3" &&
        hasSubstr html "ready: 3")
      s!"blueprint_summary did not reflect shared site rollup / outside-site remainder: {html}"

    -- Verify CSS is bundled via summaryAssetBundle.
    ensure (hasExtraCss st ".bp_progress_list_items")
      "Expected summaryAssetBundle CSS containing .bp_progress_list_items"

    -- 2. Verify exact 1:1 agreement with `vbp query stats`, `labels`, and `work-queue`.
    let files ← buildManualPreviewDataFiles impls overviewDoc (model := model)
    let index := files.manifest.index
    let runVbp (args : List String) : IO Json := do
      let plan? ← IO.ofExcept (VersoBlueprint.Vbp.parseQueryPlan args)
      let some plan := plan? | throw <| IO.userError s!"Expected query plan for {args}"
      match ← plan.run index with
      | .ok json => pure json
      | .error missing => throw <| IO.userError s!"Missing label: {missing.label}"
    let statsJson ← runVbp ["stats"]
    let some byTag := jsonField? statsJson "byTag" | throw <| IO.userError "stats missing byTag"
    let some stepsBucketJson := jsonField? byTag "count-steps" | throw <| IO.userError "missing count-steps"
    let stepsBucket ← IO.ofExcept (fromJson? (α := Informal.Progress.ProgressCounts) stepsBucketJson)
    ensure (stepsBucket == { total := 4, complete := 1, incomplete := 3, unassessed := 0, uncaptured := 0, ready := 3 })
      s!"CLI stats.byTag[count-steps] mismatch: {repr stepsBucket}"
    let stepsQueue ← runVbp ["work-queue", "--tag", "count-steps", "--exclude-tag", "refuted"]
    ensure ((jsonArrayField? stepsQueue "entries").map (·.size) == some 2)
      s!"CLI work-queue disagreed with blueprint_count ready: {stepsQueue.compress}"
    -- Declared 0-node tag `deferred` yields identical results across `vbp query tags`, `labels`, and `{blueprint_count}`.
    let tagsJson ← runVbp ["tags"]
    let tagNames := ((jsonArrayField? tagsJson "tags").getD #[]).filterMap (·.getStr?.toOption)
    ensure (tagNames.contains "deferred")
      s!"vbp query tags omitted declared 0-node tag 'deferred': {tagsJson.compress}"
    let deferredLabels ← runVbp ["labels", "--tag", "deferred"]
    let exclDeferredLabels ← runVbp ["labels", "--tag", "count-steps", "--exclude-tag", "deferred"]
    ensure ((jsonArrayField? deferredLabels "labels").map (·.size) == some 0 &&
        (jsonArrayField? exclDeferredLabels "labels").map (·.size) == some 4)
      s!"CLI 0-node declared tag disagreed with blueprint_count: deferred={deferredLabels.compress}, excl={exclDeferredLabels.compress}"

    -- 3. Unknown tag / owner / group must fail with explicit errors (never silently `0`).
    for (badDoc, expectedErr) in #[
        (unknownTagDoc, "Unknown Blueprint tag 'does-not-exist'"),
        (unknownExcludeTagDoc, "Unknown Blueprint tag 'does-not-exist'"),
        (unknownOwnerDoc, "Unknown Blueprint owner 'Nobody'"),
        (unknownGroupDoc, "Unknown Blueprint group 'Missing Group'")] do
      let mut caught : Option String := none
      try
        let _ ← renderManualDocHtmlString impls badDoc (model := model)
      catch err =>
        caught := some err.toString
      ensure (caught.any (hasSubstr · expectedErr))
        s!"Expected error containing '{expectedErr}', got {repr caught}"

    -- 4. Dynamic update check: mutating RenderModel without re-elaborating updates the rendered HTML.
    let updatedModel : Informal.RenderModel := {
      model with
      nodes := model.nodes.map fun node =>
        if node.label == Name.mkSimple "pr.openNative" then
          { node with completion := some { satisfied := 1, total := 1 } }
        else
          node
    }
    let updatedHtml ← renderManualDocHtmlString impls overviewDoc (model := updatedModel)
    ensure (hasSubstr updatedHtml "Open steps: <span class=\"bp_progress_count\">1</span> / <span class=\"bp_progress_count\">3</span> (complete: <span class=\"bp_progress_count\">2</span>")
      s!"Updated RenderModel did not refresh live counts: {updatedHtml}"

    -- 5. Uncaptured model reports `uncaptured` for capture-dependent filters and real total for metadata-only filters.
    let uncapturedHtml ← renderManualDocHtmlString impls overviewDoc (model := unassessed)
    ensure (hasSubstr uncapturedHtml "Open steps: <span class=\"bp_progress_count\">uncaptured</span> / <span class=\"bp_progress_count\">3</span> (complete: <span class=\"bp_progress_count\">uncaptured</span>, ready: <span class=\"bp_progress_count\">uncaptured</span>, ready-prose: <span class=\"bp_progress_count\">uncaptured</span>).")
      s!"Uncaptured RenderModel should report uncaptured: {uncapturedHtml}"

    -- 6. Partially uncaptured model reports `N (+M uncaptured)` and emits the same note in HTML & TeX.
    let partialModel : Informal.RenderModel := {
      model with
      nodes := model.nodes.map fun node =>
        if node.label == Name.mkSimple "pr.openNative" then
          { node with completion := none, assessment := none }
        else
          node
    }
    let (partialBlocks, partialSt) ← traverseManualDocBlocksAndState impls overviewDoc (model := partialModel)
    let partialHtml ← renderManualDocHtmlString impls overviewDoc (model := partialModel)
    let partialTex ← renderManualBlocksTeXWithState impls partialBlocks partialSt
    ensure (hasSubstr partialHtml "Open steps: <span class=\"bp_progress_count\">1 (+1 uncaptured)</span> / <span class=\"bp_progress_count\">3</span> (complete: <span class=\"bp_progress_count\">1 (+1 uncaptured)</span>, ready: <span class=\"bp_progress_count\">1 (+1 uncaptured)</span>" &&
        hasSubstr partialHtml "1 matching candidate(s) uncaptured." &&
        hasSubstr partialTex "1 matching candidate(s) uncaptured.")
      s!"Partially uncaptured RenderModel mismatch:\nHTML: {partialHtml}\nTeX: {partialTex}"

    -- 7. Read-only per-emission Progress.Session shares a single SiteIndex across summary & live directives.
    let session ← Informal.TraversalIndex.Progress.newSession
    let sessionImpls :=
      Informal.Commands.withSummaryPreviewRendering impls Informal.PreviewResources.immediate none (some session)
      |> (Informal.Commands.withProgressSession · session)
    let sessionHtml ← renderManualDocHtmlString sessionImpls overviewDoc (model := model)
    ensure (sessionHtml == html)
      "Progress.Session render pass produced different HTML than direct render"

end Verso.VersoBlueprintTests.BlueprintProgress

namespace Verso.VersoBlueprintTests.BlueprintProgress.IdentityAndMultiAction

set_option doc.verso true
set_option verso.blueprint.project "progressIdentityProbe"

def mixedDef : Nat := sorry

theorem mixedThm : True := by sorry

theorem duoProof1 : True := by sorry

theorem duoProof2 : True := by sorry

theorem settledHelper : True := True.intro

#docs (Manual) identityDoc "Identity and Multi-Action Probe" :=
:::::::
:::group "grp_dup_a"
Duplicate Title
:::

:::group "grp_dup_b"
Duplicate Title
:::

:::author "carol" (name := "Team")
:::

:::author "dave" (name := "Team")
:::

:::author "guest" (name := "carol")
:::

:::author "unused" (name := "Unused Author")
:::

:::tag "probe"
:::

:::tag "mixed"
:::

:::tag "duo"
:::

:::theorem "id.carolNode" (parent := "grp_dup_a") (owner := "carol") (tags := "probe") (lean := "settledHelper") (policyOptOuts := "[{\"kind\":\"formalization\"}]")
Owned by carol (display name Team).
:::

:::theorem "id.daveNode" (parent := "grp_dup_b") (owner := "dave") (tags := "probe") (lean := "settledHelper") (policyOptOuts := "[{\"kind\":\"formalization\"}]")
Owned by dave (display name Team).
:::

:::theorem "id.guest1" (owner := "guest") (tags := "probe") (lean := "settledHelper") (policyOptOuts := "[{\"kind\":\"formalization\"}]")
First node owned by guest (display name carol).
:::

:::theorem "id.guest2" (owner := "guest") (tags := "probe") (lean := "settledHelper") (policyOptOuts := "[{\"kind\":\"formalization\"}]")
Second node owned by guest (display name carol).
:::

:::theorem "id.mixed" (owner := "carol") (tags := "mixed") (lean := "mixedDef, mixedThm") (policyOptOuts := "[{\"kind\":\"formalization\"}]")
Node with both a sorry definition and a sorry theorem.
:::

:::theorem "id.duo" (owner := "dave") (tags := "duo") (lean := "duoProof1, duoProof2") (policyOptOuts := "[{\"kind\":\"formalization\"}]")
Node with two distinct pending proof requirements.
:::

Carol count: {blueprint_count (owner := "carol")}[] · Guest count: {blueprint_count (owner := "guest")}[] · Unused by id: {blueprint_count (owner := "unused")}[] · Unused by name: {blueprint_count (owner := "Unused Author")}[] · Group A: {blueprint_count (group := "grp_dup_a")}[]

{blueprint_list (tag := "mixed") (ready := true) (title := "Mixed ready")}

{blueprint_summary}
:::::::

#docs (Manual) ambiguousOwnerDoc "Ambiguous Owner" :=
:::::::
Team: {blueprint_count (owner := "Team")}[]
:::::::

#docs (Manual) ambiguousGroupDoc "Ambiguous Group" :=
:::::::
Dup: {blueprint_count (group := "Duplicate Title")}[]
:::::::

private def ensure (condition : Bool) (message : String) : IO Unit := do
  unless condition do throw <| IO.userError message

private def jsonField? (json : Json) (field : String) : Option Json :=
  (json.getObjVal? field).toOption

private def jsonStringField? (json : Json) (field : String) : Option String :=
  (json.getObjValAs? String field).toOption

private def jsonArrayField? (json : Json) (field : String) : Option (Array Json) :=
  match jsonField? json field with
  | some (.arr values) => some values
  | _ => none

run_cmd Lean.Elab.Command.liftTermElabM do
  let impls := extension_impls%
  let model ← captureDefaultFormalizationModel
  liftM (m := IO) do
    let html ← renderManualDocHtmlString impls identityDoc (model := model)
    -- Exact ID `carol` matches ONLY carol (2 nodes: id.carolNode, id.mixed), NEVER guest (2 nodes).
    -- Declared unused author succeeds by both ID and unique display name with 0.
    ensure (hasSubstr html "Carol count: <span class=\"bp_progress_count\">2</span> · Guest count: <span class=\"bp_progress_count\">2</span> · Unused by id: <span class=\"bp_progress_count\">0</span> · Unused by name: <span class=\"bp_progress_count\">0</span> · Group A: <span class=\"bp_progress_count\">1</span>")
      s!"Owner/group identity counts mismatch: {html}"
    -- Multi-stage native node surfaces both `implementation` and `proof` badges in `blueprint_list`.
    ensure (hasSubstr html "finish-native: implementation" &&
        hasSubstr html "finish-native: proof")
      s!"Expected both implementation and proof badges in blueprint_list: {html}"
    -- Ambiguous display name / group title must fail with a clear diagnostic.
    for (badDoc, expectedErr) in #[
        (ambiguousOwnerDoc, "Ambiguous Blueprint owner 'Team'"),
        (ambiguousGroupDoc, "Ambiguous Blueprint group 'Duplicate Title'")] do
      let mut caught : Option String := none
      try
        let _ ← renderManualDocHtmlString impls badDoc (model := model)
      catch err =>
        caught := some err.toString
      ensure (caught.any (hasSubstr · expectedErr))
        s!"Expected error containing '{expectedErr}', got {repr caught}"
    -- Verify CLI `stats.byOwner` (3 canonical owner buckets) and `work-queue` (exact requirement keys).
    let files ← buildManualPreviewDataFiles impls identityDoc (model := model)
    let index := files.manifest.index
    let runVbp (args : List String) : IO Json := do
      let plan? ← IO.ofExcept (VersoBlueprint.Vbp.parseQueryPlan args)
      let some plan := plan? | throw <| IO.userError s!"Expected query plan for {args}"
      match ← plan.run index with
      | .ok json => pure json
      | .error missing => throw <| IO.userError s!"Missing label: {missing.label}"
    let stats ← runVbp ["stats"]
    let some byOwner := jsonField? stats "byOwner" | throw <| IO.userError "stats missing byOwner"
    ensure ((jsonField? byOwner "carol").isSome &&
        (jsonField? byOwner "dave").isSome &&
        (jsonField? byOwner "guest").isSome &&
        (jsonField? byOwner "Team").isNone)
      s!"stats.byOwner should key by canonical IDs: {byOwner.compress}"
    let queue := (jsonArrayField? (← runVbp ["work-queue"]) "entries").getD #[]
    let some mixedRow := queue.find? (fun r => jsonStringField? r "label" == some "id.mixed")
      | throw <| IO.userError s!"Missing id.mixed in work-queue: {queue}"
    let some duoRow := queue.find? (fun r => jsonStringField? r "label" == some "id.duo")
      | throw <| IO.userError s!"Missing id.duo in work-queue: {queue}"
    ensure ((jsonArrayField? mixedRow "actions").any (fun acts =>
        acts.size == 2 &&
        acts.any (fun a => jsonStringField? a "stage" == some "implementation") &&
        acts.any (fun a => jsonStringField? a "stage" == some "proof")))
      s!"Expected both implementation and proof actions for id.mixed: {mixedRow.compress}"
    ensure ((jsonArrayField? duoRow "actions").any (fun acts =>
        acts.size == 2 &&
        acts.all (fun a => jsonStringField? a "stage" == some "proof") &&
        jsonField? acts[0]! "requirement" != jsonField? acts[1]! "requirement"))
      s!"Expected two distinct proof requirement keys for id.duo: {duoRow.compress}"

end Verso.VersoBlueprintTests.BlueprintProgress.IdentityAndMultiAction
