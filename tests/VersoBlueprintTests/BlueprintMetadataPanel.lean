/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintMetadataPanel

open Verso
open Lean
open Verso.Genre.Manual
open Informal
open Verso.VersoBlueprintTests.Blueprint.Support

set_option doc.verso true

private def manualImpls : ExtensionImpls := extension_impls%

#docs (Genre.Manual) metadataPanelDoc "Blueprint Metadata Panel" :=
:::::::
:::author "alice" (name := "Alice Example") (url := "https://example.com/alice") (image_url := "https://example.com/alice.png")
:::

:::definition "def:meta.panel" (owner := "alice") (tags := "analysis, critical") (effort := "small") (priority := "high") (pr_url := "https://github.com/example/repo/pull/7") (issue_url := "https://github.com/example/repo/issues/109")
Metadata panel body.
:::

:::theorem "thm:meta.pair" (title := "  Refinement relation  ") (issue_url := "https://example.com/repo/-/issues/7#note_1")
Statement with a proof facet.
:::

:::proof "thm:meta.pair"
Proof body.
:::

:::definition "def:meta.escaped" (title := "A < B & \"C\"")
Escaped short title body.
:::

:::definition "def:meta.zero" (issue_url := "https://example.com/issues/00109")
Leading zeros stay in the caption.
:::

:::definition "def:meta.tracker" (issue_url := "  https://tracker.example.com/T-109  ")
No numeric segment.
:::

:::definition "def:meta.blank" (issue_url := "   ")
A blank issue URL counts as absent.
:::

:::definition "def:meta.query" (issue_url := "https://example.com/issues/5?next=/999&x=1")
Query text is escaped in the rendered link.
:::
:::::::

#test_blueprint "metadata-panel"
  metadataPanelDoc.toPart

/-- info: true -/
#guard_msgs in
#eval
  withCapturedModel fun model => do
    let out ← renderManualDocHtmlString manualImpls metadataPanelDoc (model := model)
    pure (
      hasSubstr out "class=\"bp_metadata_panel\"" &&
      hasSubstr out "Alice Example" &&
      hasSubstr out "https://example.com/alice" &&
      hasSubstr out "class=\"bp_metadata_avatar\"" &&
      hasSubstr out "https://example.com/alice.png" &&
      hasSubstr out "analysis" &&
      hasSubstr out "critical" &&
      hasSubstr out "Effort" &&
      hasSubstr out "small" &&
      hasSubstr out "Priority" &&
      hasSubstr out "high" &&
      hasSubstr out "https://github.com/example/repo/pull/7" &&
      hasSubstr out "Issue" &&
      hasSubstr out "href=\"https://github.com/example/repo/issues/109\">#109</a>" &&
      appearsBefore out "https://github.com/example/repo/pull/7" "https://github.com/example/repo/issues/109" &&
      hasSubstr out "href=\"https://example.com/repo/-/issues/7#note_1\">#7</a>" &&
      hasSubstr out "href=\"https://example.com/issues/00109\">#00109</a>" &&
      hasSubstr out "href=\"https://tracker.example.com/T-109\">link</a>" &&
      hasSubstr out "href=\"https://example.com/issues/5?next=/999&amp;x=1\">#5</a>" &&
      hasSubstr out "<span class=\"bp_heading_title\">Refinement relation</span>" &&
      hasSubstr out "<span class=\"bp_heading_title\">A &lt; B &amp; \"C\"</span>" &&
      !hasSubstr out "A < B & \"C\"" &&
      countSubstr out "Refinement relation" == 1
    )

-- Page rendering and manifest metadata share the complete owner/triage record.
#eval withCapturedModel fun model => do
  let files ← buildManualPreviewDataFiles manualImpls metadataPanelDoc (model := model)
  let some entry := files.manifest.previews.find? (·.authoredLabel == "def:meta.panel")
    | throw <| IO.userError "Missing metadata preview"
  unless entry.ownerUrl == some "https://example.com/alice" &&
      entry.ownerImageUrl == some "https://example.com/alice.png" &&
      entry.prUrl == some "https://github.com/example/repo/pull/7" &&
      entry.issueUrl == some "https://github.com/example/repo/issues/109" &&
      entry.issueNumber == some 109 do
    throw <| IO.userError "The manifest lost metadata available to page rendering"
  -- Both facets of a statement/proof pair carry the URL, derived number, and authoredTitle,
  -- while `Entry.heading` and `title` keep `"Theorem N"` and omit `authoredTitle?` for proofs.
  let pair := files.manifest.previews.filter (·.authoredLabel == "thm:meta.pair")
  unless pair.any (·.facet == .statement) && pair.any (·.facet == .proof) &&
      pair.all (fun entry =>
        entry.issueUrl == some "https://example.com/repo/-/issues/7#note_1" &&
        entry.issueNumber == some 7 &&
        entry.authoredTitle == some "Refinement relation") do
    throw <| IO.userError "A facet of the statement/proof pair lost its issue or authoredTitle metadata"
  let some stmtEntry := pair.find? (·.facet == .statement)
    | throw <| IO.userError "Missing statement entry for thm:meta.pair"
  let some proofEntry := pair.find? (·.facet == .proof)
    | throw <| IO.userError "Missing proof entry for thm:meta.pair"
  unless stmtEntry.heading.authoredTitle? == some "Refinement relation" &&
      !stmtEntry.heading.title.contains "Refinement relation" &&
      !stmtEntry.title.contains "Refinement relation" &&
      proofEntry.heading.authoredTitle? == none do
    throw <| IO.userError "Statement/proof heading contract violated for authoredTitle"
  -- TeX rendering includes the authored title on statements and omits it on proofs.
  let (blocks, st) ← traverseManualDocBlocksAndState manualImpls metadataPanelDoc (model := model)
  let tex ← renderManualBlocksTeXWithState manualImpls blocks st
  unless hasSubstr tex "\\textbf{Theorem 2 (Refinement relation)}" &&
      hasSubstr tex "\\textbf{Proof of Theorem 2}" &&
      !hasSubstr tex "Proof of Theorem 2 (Refinement relation)" &&
      hasSubstr tex "\\textbf{Definition 3 (A < B \\& \"C\")}" do
    throw <| IO.userError s!"Unexpected TeX heading output for authoredTitle:\n{tex}"
  let lookup (label : String) : IO PreviewManifest.Entry := do
    let some entry := files.manifest.previews.find? (·.authoredLabel == label)
      | throw <| IO.userError s!"Missing preview for {label}"
    pure entry
  let zero ← lookup "def:meta.zero"
  unless zero.issueUrl == some "https://example.com/issues/00109" && zero.issueNumber == some 109 do
    throw <| IO.userError "Leading zeros were normalized in the stored URL or dropped from the number"
  let tracker ← lookup "def:meta.tracker"
  unless tracker.issueUrl == some "https://tracker.example.com/T-109" && tracker.issueNumber == none do
    throw <| IO.userError "A non-numeric tracker URL was not stored trimmed with no derived number"
  let blank ← lookup "def:meta.blank"
  unless blank.issueUrl == none && blank.issueNumber == none do
    throw <| IO.userError "A blank issue URL was stored instead of treated as absent"
  let query ← lookup "def:meta.query"
  unless query.issueUrl == some "https://example.com/issues/5?next=/999&x=1" && query.issueNumber == some 5 do
    throw <| IO.userError "The issue number was read from the query instead of the path"

-- Every inherited field survives the reconstruction, including metadata-only shells.
#eval show IO Unit from do
  let metadata : BlockMetadata := {
    label := `projection, parent := some `parent
    statementUses := #[{ label := `statementDep }]
    proofUses := #[{ label := `proofDep, intent := .technical }]
    owner := some (Name.mkSimple "owner-id"), ownerDisplayName := some "Owner Name"
    ownerUrl := some "https://example.com/owner"
    ownerImageUrl := some "https://example.com/avatar.png"
    prUrl := some "https://example.com/pull/1"
    issueUrl := some "https://example.com/issues/42"
    tags := #["first", "second"], authoredTitle := some "Projected title", effort := some "small", priority := some "high" }
  let entry : PreviewManifest.Entry := {
    toBlockMetadata := metadata
    key := "projection--statement", targetKind := .block, facet := .statement, title := "Projection" }
  unless entry.blockData.toBlockMetadata == metadata do
    throw <| IO.userError "Manifest-to-block conversion dropped inherited metadata"
  let render (entry : PreviewManifest.Entry) :=
    (PreviewManifest.BlockRender.renderWithRenderedContent {} entry { body := .empty }).render
  let html := render entry
  for expected in #["Owner Name", "https://example.com/owner", "https://example.com/avatar.png",
      "https://example.com/pull/1", "https://example.com/issues/42\">#42</a>",
      "<span class=\"bp_heading_title\">Projected title</span>"] do
    unless hasSubstr html expected do
      throw <| IO.userError s!"Manifest-backed shell lost {expected}"
  unless hasSubstr (render { entry with ownerDisplayName := none }) "owner-id" do
    throw <| IO.userError "Manifest-backed shell lost the owner-ID fallback"
  let prOnly := { entry with toBlockMetadata := {
    label := entry.label, prUrl := some "https://example.com/pull/only" } }
  unless hasSubstr (render prOnly) "https://example.com/pull/only" do
    throw <| IO.userError "A PR-only manifest entry lost its metadata panel"
  let issueOnly := { entry with toBlockMetadata := {
    label := entry.label, issueUrl := some "https://example.com/issues/only" } }
  let issueOnlyHtml := render issueOnly
  unless hasSubstr issueOnlyHtml "class=\"bp_metadata_panel\"" &&
      hasSubstr issueOnlyHtml "https://example.com/issues/only\">link</a>" do
    throw <| IO.userError "An issue-only manifest entry lost its metadata panel"

-- `@[blueprint (title := "...")]` populates `authoredTitle`, merges equal titles,
-- and rejects blank or conflicting titles as well as `(title := ...)` on proofs.
@[blueprint "attr.titled" (title := "  Attribute title  ")]
theorem attrTitledDecl : True := trivial

/-- error: 'title' must be nonempty -/
#guard_msgs in
@[blueprint "attr.blank_title" (title := "   ")]
theorem attrBlankTitleDecl : True := trivial

/--
error: Label «proof.titled» cannot use '(title := ...)' in a proof block
---
error: Cannot find proof for label «proof.titled»
-/
#guard_msgs in
#docs (Genre.Manual) proofTitleRejectedDoc "Proof Title Rejected" :=
:::::::
:::proof "proof.titled" (title := "Not allowed")
Proof body.
:::
:::::::

/-- error: Label «stmt.blank_title» has empty '(title := "   ")'; expected a nonempty title -/
#guard_msgs in
#docs (Genre.Manual) blankTitleRejectedDoc "Blank Title Rejected" :=
:::::::
:::theorem "stmt.blank_title" (title := "   ")
Statement body.
:::
:::::::

-- Equal titles merge across registrations; differing titles report a conflict.
#eval show CoreM Unit from do
  let label : Data.Label := Name.mkSimple "attr.titled"
  let some attrNode := (Informal.Environment.informalExt.getState (← getEnv)).inventory.get? label
    | throwError "Missing @[blueprint] node for attr.titled"
  unless attrNode.authoredTitle == some "Attribute title" do
    throwError "Expected trimmed authoredTitle on @[blueprint] node; got {repr attrNode.authoredTitle}"
  let base : Data.NodeInventory := { authoredTitle := some "Same title" }
  let (sameMerged, sameIssues) :=
    (NodeAssembly.mergeContribution `title.merge base { authoredTitle := some "Same title" }).run #[]
  unless sameIssues.isEmpty && sameMerged.authoredTitle == some "Same title" do
    throwError "Equal authoredTitle values failed to merge: {repr sameIssues}"
  let (_, conflictIssues) :=
    (NodeAssembly.mergeContribution `title.merge base { authoredTitle := some "Different title" }).run #[]
  unless conflictIssues.any (fun msg => hasSubstr msg "conflicting titles") do
    throwError "Conflicting authoredTitle values did not report a conflict: {repr conflictIssues}"

-- Changing only `authoredTitle` leaves review bindings and existing approvals valid.
#eval show Lean.Elab.Term.TermElabM Unit from do
  let label : Data.Label := `title.review.stability
  let project : Name := `titleReviewProject
  let roleKey : Realizations.RealizationKey := ⟨label, project, `verso, `statement⟩
  let source : SourceData.SourceSelection := {
    destination := ⟨⟨label, project, `verso⟩, some `statement⟩
    document := ⟨Realizations.Context.prose project, "fixture.txt"⟩
    source := .unavailable "Synthetic fixture has no physical source"
    payload := .text "Original statement text." }
  let req : Realizations.RequirementKey := .named (.realization roleKey) `review
  let evalNode (authoredTitle : Option String)
      (reviews : Array Validation.ReviewJudgment := #[])
      (selections : Array Validation.ReviewSelection := #[]) :
      Lean.Elab.Term.TermElabM Realizations.Assessment.Snapshot := do
    let node : Data.NodeInventory := {
      kind := .theorem, kindIsExplicit := true, authoredTitle, sources := #[source] }
    let raw : Realizations.Capture.Raw := {
      nodes := #[(label, node)]
      registered := ({} : NameSet).insert label
      facts := [], initialIssues := #[]
      authored := #[{
        provenance := { id := `titleReviewStability, moduleName := ← getMainModule, source := ← getFileName }
        project
        authored := {
          requirements := #[{ key := req, expected := .review `accuracy `Alice }]
          reviews, reviewSelections := selections } }] }
    let plan := Realizations.Capture.plan raw
    let obs ← match ← Realizations.Capture.observe plan IO.FS.readFile with
      | .ok v => pure v
      | .error e => throwError "Capture observe failed: {repr e}"
    match Realizations.Assessment.evaluate plan obs with
    | .ok v => pure v
    | .error e => throwError "Assessment evaluate failed: {repr e}"
  let snap1 ← evalNode (some "Old title")
  let some binding1 := snap1.registry.bindingFor req
    | throwError "Missing review binding for title-stability fixture"
  let judgment : Validation.ReviewJudgment := {
    id := `titleApproval, requirement := req, binding := binding1
    observation := { criterion := `accuracy, reviewer := `Alice, outcome := .passed } }
  let selection : Validation.ReviewSelection := { requirement := req, judgment := some `titleApproval }
  let snap2 ← evalNode (some "Renamed title") #[judgment] #[selection]
  let some binding2 := snap2.registry.bindingFor req
    | throwError "Missing review binding after title rename"
  unless binding1 == binding2 &&
      snap2.registry.reviewStandingFor req == .complete &&
      (snap2.registry.localResult req).complete do
    throwError "Changing authoredTitle invalidated an existing review"

end Verso.VersoBlueprintTests.BlueprintMetadataPanel
