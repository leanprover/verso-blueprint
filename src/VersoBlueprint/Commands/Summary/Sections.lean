/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Verso
public import VersoManual
public import VersoBlueprint.Commands.Summary.Html
public import VersoBlueprint.Informal.Block.Common
public import VersoBlueprint.Informal.OpenWork
public import VersoBlueprint.Lib.ExtensionDecode
public import VersoBlueprint.Lib.HoverRender
public import VersoBlueprint.Lib.PreviewSource
public import VersoBlueprint.Resolve
public import VersoBlueprint.TeX
public import VersoBlueprint.TraversalIndex

public section

/-!
Section assembly and `Block.summary` registration for `blueprint_summary`.
-/

namespace Informal.Commands

open Lean Elab Command
open Informal Data Environment
open Verso Doc Html Genre Manual
open Verso.Multi (AllRemotes)

private def actionableEntryDescription : String :=
  "Entries with an actionable next formalization step."

private def leanRequirementsCompleteDescription : String :=
  "The ordinary Lean declarations pass their native checks and selected Blueprint prerequisites."

private def requestedWorkCards (data : Summary) : Output.Html :=
  match data.completion with
  | Option.none => .empty
  | Option.some progress =>
    let ratio (counts : Realizations.Assessment.Completion.Counts) :=
      if counts.assessed then s!"{counts.satisfied} / {counts.total}" else "Unassessed"
    html%{
      {summaryCard "Blueprint obligations met" (ratio progress.blueprint)
        (Option.some "Counts each requested result once, including project-wide reviews.")}
      {summaryCard "Nodes complete" (ratio progress.nodes)
        (Option.some s!"Among nodes with requested work. Excludes {progress.unassessedNodes} unassessed.")}
    }

private def summaryOverviewSection (data : Summary) (rows : SummaryRows)
    (siteEntryCount? : Option Nat := none) (outsideSiteCount : Nat := 0) : Output.Html :=
  let showBlockers := !rows.blockerRows.isEmpty
  let showPendingInformal := !rows.pendingInformalRows.isEmpty
  let showQuickWins := !rows.quickWinRows.isEmpty
  let totalCardTitle :=
    if outsideSiteCount > 0 then "Total project entries" else "Total entries"
  let totalCardSubtitle :=
    match siteEntryCount? with
    | some siteCount =>
      if outsideSiteCount > 0 then
        s!"Project-wide ({siteCount} in this site). {statusCountsText data.totalStatus}"
      else
        statusCountsText data.totalStatus
    | Option.none => statusCountsText data.totalStatus
  summarySection "Overview" html%{
      <div class="bp_summary_grid">
        {requestedWorkCards data}
        {summaryCard totalCardTitle (toString data.totalEntries) (Option.some totalCardSubtitle)}
        {summaryOptionalCard
            (outsideSiteCount > 0)
            "Outside this site"
            (toString outsideSiteCount)
            (Option.some "Captured project entries not rendered in this site; owner and tag rollups count site entries.")}
        {summaryCard
            "Ready now"
            (toString data.coverageSplit.readyToFormalize)
            (Option.some actionableEntryDescription)}
        {summaryCard
            "Lean requirements complete"
            (toString data.coverageSplit.requirementsComplete)
            (some leanRequirementsCompleteDescription)}
        {summaryCard
            "Actionable priorities"
            (toString data.actionablePriorities.length)
            (Option.some "Entries ready now and already unlocking downstream work.")}
        {summaryOptionalWarnCard
            showBlockers
            "Current blockers"
            (toString rows.blockerRows.size)
            (Option.some "Missing external or incomplete Lean declarations.")}
        {summaryOptionalCard
            showPendingInformal
            "Missing informal coverage"
            (toString data.pendingInformalEntries.length)
            (Option.some "Entries with Lean code but missing an informal statement or proof block.")}
        {summaryOptionalCard
            showQuickWins
            "Quick wins"
            (toString rows.quickWinRows.size)
            (Option.some "Actionable entries with `high` priority and `small` effort.")}
      </div>
      {if data.totalEntries == 0 then
          html%{<p class="bp_summary_empty">No blueprint entries were registered in the current document.</p>}
        else .empty}
      <div class="bp_summary_status_key">
        <p class="bp_summary_status_key_title">What the Lean status marks mean</p>
        {statusKeyHtml}
      </div>
      {summaryOptionalCappedDetailsList
          (!rows.actionablePriorityRows.isEmpty)
          s!"Actionable priorities ({data.actionablePriorities.length})"
          rows.actionablePriorityRows
          "priorities"
          "bp_summary_subsection"
          true}
      {summaryOptionalDetailsList
          showBlockers
          s!"Current blockers ({rows.blockerRows.size})"
          rows.blockerRows
          "bp_summary_subsection bp_summary_subsection_warn"
          true}
      {summaryOptionalDetailsList
          showPendingInformal
          s!"Missing informal coverage ({data.pendingInformalEntries.length})"
          rows.pendingInformalRows}
    } true

/-- Requests no card of this document lists, such as a project-wide review or work on a
node without a page. The other requests are on the cards of the nodes they concern. -/
private def summaryOpenWorkSection (items : Array RealizationDisplay.OpenItem) : Output.Html :=
  if items.isEmpty then .empty else
    summarySection s!"Open work without a card ({items.size})" (OpenWork.renderRows items (named := true)) true

private def summaryEntryIndexSection (data : Summary) (rows : SummaryRows) : Output.Html :=
  let showDefinitionCard := data.definitions > 0
  let showPropositionCard := data.propositions > 0
  let showLemmaCard := data.lemmas > 0
  let showTheoremCard := data.theorems > 0
  let showCorollaryCard := data.corollaries > 0
  let showAxiomCard := data.axioms > 0
  let showLeanOnlyCard := data.leanOnlyEntries > 0
  let showInformalOnlyCard := data.informalOnlyEntries > 0
  let showDefinitionIndex := !rows.definitionRows.isEmpty
  let showTheoremLikeIndex := !rows.theoremLikeRows.isEmpty
  let showAxiomIndex := !rows.axiomRows.isEmpty
  let showTheoremLikeByParent := !rows.theoremLikeByParentRows.isEmpty
  if !(showDefinitionIndex || showTheoremLikeIndex || showAxiomIndex) then
    .empty
  else
    summarySection s!"Entry index ({data.totalEntries})" html%{
        <div class="bp_summary_grid">
          {summaryOptionalCard
              showDefinitionCard
              "Definitions"
              (toString data.definitions)
              (Option.some (statusCountsText data.definitionStatus))}
          {summaryOptionalCard
              showPropositionCard
              "Propositions"
              (toString data.propositions)
              (Option.some (statusCountsText data.propositionStatus))}
          {summaryOptionalCard showLemmaCard "Lemmas" (toString data.lemmas) (Option.some (statusCountsText data.lemmaStatus))}
          {summaryOptionalCard showTheoremCard "Theorems" (toString data.theorems) (Option.some (statusCountsText data.theoremStatus))}
          {summaryOptionalCard
              showCorollaryCard
              "Corollaries"
              (toString data.corollaries)
              (Option.some (statusCountsText data.corollaryStatus))}
          {summaryOptionalWarnCard
              showAxiomCard
              "Axiom-like entries"
              (toString data.axioms)
              (Option.some (statusCountsText data.axiomStatus))}
          {summaryOptionalCard showLeanOnlyCard "Lean-only entries" (toString data.leanOnlyEntries)}
          {summaryOptionalCard showInformalOnlyCard "Informal-only entries" (toString data.informalOnlyEntries)}
        </div>
        {summaryOptionalDetailsList showDefinitionIndex s!"Definition Index ({data.definitionIndex.length})" rows.definitionRows}
        {if showTheoremLikeIndex then
            html%{<details class="bp_summary_subsection">
              <summary>{s!"Theorem / Proposition / Lemma / Corollary Index ({data.theoremLikeIndex.length})"}</summary>
              <ul class="bp_summary_list">
                {rows.theoremLikeRows}
              </ul>
              {if showTheoremLikeByParent then
                  html%{<details class="bp_summary_nested">
                    <summary>{s!"By parent groups ({data.theoremLikeByParent.length})"}</summary>
                    {rows.theoremLikeByParentRows}
                  </details>}
                else .empty}
            </details>}
        else .empty}
        {summaryOptionalDetailsList
            showAxiomIndex
            s!"Axiom-like Index ({data.axiomIndex.length})"
            rows.axiomRows
            "bp_summary_subsection bp_summary_subsection_warn"}
      }

private def summaryDependencyInsightsSection (rows : SummaryRows) : Output.Html :=
  if rows.statementUsedRows.isEmpty && rows.proofUsedRows.isEmpty && rows.groupHealthRows.isEmpty then
    .empty
  else
    summarySection "Dependency insights" html%{
        <div class="bp_summary_grid">
          {summaryOptionalCard
              (!rows.statementUsedRows.isEmpty)
              "Statement-used entries"
              (toString rows.statementUsedItems.size)
              (Option.some "Entries reused in statement dependencies.")}
          {summaryOptionalCard
              (!rows.proofUsedRows.isEmpty)
              "Proof-used entries"
              (toString rows.proofUsedItems.size)
              (Option.some "Entries reused in proof-only dependencies.")}
          {summaryOptionalCard
              (!rows.groupHealthRows.isEmpty)
              "Tracked parent groups"
              (toString rows.groupHealthRows.size)
              (Option.some "Grouped health rollups for parents with more than one child entry.")}
        </div>
        {summaryOptionalCappedDetailsList
            (!rows.statementUsedRows.isEmpty)
            s!"Most used in statements ({rows.statementUsedItems.size})"
            rows.statementUsedRows
            "statement-used entries"}
        {summaryOptionalCappedDetailsList
            (!rows.proofUsedRows.isEmpty)
            s!"Most used in proofs ({rows.proofUsedItems.size})"
            rows.proofUsedRows
            "proof-used entries"}
        {summaryOptionalCappedDetailsList
            (!rows.groupHealthRows.isEmpty)
            s!"Group health ({rows.groupHealthRows.size})"
            rows.groupHealthRows
            "groups"}
      }

private def summaryMetadataSection (rows : SummaryRows) : Output.Html :=
  let showQuickWins := !rows.quickWinRows.isEmpty
  let showOwnerRollups := !rows.ownerRollupRows.isEmpty
  let showTagRollups := !rows.tagRollupRows.isEmpty
  let showLinkedPrs := !rows.linkedPrRows.isEmpty
  let showMetadataAudit :=
    !rows.missingOwnerRows.isEmpty || !rows.missingEffortRows.isEmpty || !rows.untaggedRows.isEmpty
  let showMetadataCards := showQuickWins || showOwnerRollups || showTagRollups || showLinkedPrs
  if !(showMetadataCards || showMetadataAudit) then
    .empty
  else
    summarySection "Metadata" html%{
        {if showMetadataCards then
            html%{<div class="bp_summary_grid">
              {summaryOptionalCard
                  showQuickWins
                  "Quick wins"
                  (toString rows.quickWinRows.size)
                  (Option.some "Actionable entries with `high` priority and `small` effort.")}
              {summaryOptionalCard
                  showOwnerRollups
                  "Owners in use"
                  (toString rows.ownerRollupRows.size)
                  (Option.some "Distinct owners referenced by the current blueprint entries.")}
              {summaryOptionalCard
                  showTagRollups
                  "Tags in use"
                  (toString rows.tagRollupRows.size)
                  (Option.some "Distinct tags currently attached to blueprint entries.")}
              {summaryOptionalCard
                  showLinkedPrs
                  "Linked PRs"
                  (toString rows.linkedPrRows.size)
                  (Option.some "Entries already linked to a review URL.")}
            </div>}
          else .empty}
        {summaryOptionalCappedDetailsList
            showQuickWins
            s!"Quick wins ({rows.quickWinRows.size})"
            rows.quickWinRows
            "quick wins"}
        {summaryOptionalCappedDetailsList
            showOwnerRollups
            s!"Owner rollups ({rows.ownerRollupRows.size})"
            rows.ownerRollupRows
            "owners"}
        {summaryOptionalCappedDetailsList
            showTagRollups
            s!"Tag rollups ({rows.tagRollupRows.size})"
            rows.tagRollupRows
            "tags"}
        {summaryOptionalCappedDetailsList
            showLinkedPrs
            s!"Linked PRs ({rows.linkedPrRows.size})"
            rows.linkedPrRows
            "linked PR entries"}
        {if showMetadataAudit then
            html%{<details class="bp_summary_subsection bp_summary_subsection_warn">
              <summary>Metadata audit</summary>
              <div class="bp_summary_grid">
                {summaryOptionalWarnCard
                    (!rows.missingOwnerRows.isEmpty)
                    "Missing owner"
                    (toString rows.missingOwnerRows.size)}
                {summaryOptionalWarnCard
                    (!rows.missingEffortRows.isEmpty)
                    "Missing effort"
                    (toString rows.missingEffortRows.size)}
                {summaryOptionalWarnCard
                    (!rows.untaggedRows.isEmpty)
                    "Untagged"
                    (toString rows.untaggedRows.size)}
              </div>
              {summaryOptionalCappedDetailsList
                  (!rows.missingOwnerRows.isEmpty)
                  s!"Missing owner ({rows.missingOwnerRows.size})"
                  rows.missingOwnerRows
                  "entries missing owner"
                  "bp_summary_nested"}
              {summaryOptionalCappedDetailsList
                  (!rows.missingEffortRows.isEmpty)
                  s!"Missing effort ({rows.missingEffortRows.size})"
                  rows.missingEffortRows
                  "entries missing effort"
                  "bp_summary_nested"}
              {summaryOptionalCappedDetailsList
                  (!rows.untaggedRows.isEmpty)
                  s!"Untagged ({rows.untaggedRows.size})"
                  rows.untaggedRows
                  "untagged entries"
                  "bp_summary_nested"}
            </details>}
          else .empty}
      }

private def summaryDiagnosticsSection (data : Summary) (rows : SummaryRows) : Output.Html :=
  if !(data.showDebugDiagnostics && !rows.renderFailureRows.isEmpty) then
    .empty
  else
    summarySection "Maintainer diagnostics" html%{
        <div class="bp_summary_grid">
          {summaryWarnCard
              "Render failures"
              (toString data.renderFailures.length)
              (Option.some "External declarations that checked in Lean but failed HTML rendering.")}
        </div>
        {summaryCappedDetailsList
            s!"Render failures ({data.renderFailures.length})"
            rows.renderFailureRows
            "render-failure entries"
            "bp_summary_subsection bp_summary_subsection_warn"}
      }

private def summaryStructureSection (data : Summary) (rows : SummaryRows) : Output.Html :=
  let showHeaviestPrerequisites := !rows.heaviestPrerequisiteRows.isEmpty
  let showNoPrerequisites := !rows.noPrerequisiteRows.isEmpty
  let showNoDependents := !rows.noDependentRows.isEmpty
  let showProofDebtHotspots := !rows.proofDebtHotspotRows.isEmpty
  let showStructureCards :=
    data.informalOnlyEntries > 0 ||
    data.coverageSplit.readyToFormalize > 0 ||
    data.coverageSplit.nativeCompleteRequirementsPending > 0 ||
    data.coverageSplit.requirementsComplete > 0 ||
    data.coverageSplit.blockedOrIncomplete > 0
  if !(showStructureCards || showHeaviestPrerequisites || showNoPrerequisites ||
      showNoDependents || showProofDebtHotspots) then
    .empty
  else
    summarySection "Structure and coverage" html%{
        <div class="bp_summary_grid">
          {summaryOptionalCard
              (data.informalOnlyEntries > 0)
              "Informal-only"
              (toString data.informalOnlyEntries)
              (Option.some "Entries with an informal statement and unassessed native Lean checks.")}
          {summaryOptionalCard
              (data.coverageSplit.readyToFormalize > 0)
              "Ready to formalize"
              (toString data.coverageSplit.readyToFormalize)
              (Option.some actionableEntryDescription)}
          {summaryOptionalCard
              (data.coverageSplit.nativeCompleteRequirementsPending > 0)
              "Native checks complete, prerequisites unfinished"
              (toString data.coverageSplit.nativeCompleteRequirementsPending)
              (Option.some "Local native checks pass while one or more selected Blueprint prerequisites remain unfinished.")}
          {summaryOptionalCard
              (data.coverageSplit.requirementsComplete > 0)
              "Lean requirements complete"
              (toString data.coverageSplit.requirementsComplete)
              (some leanRequirementsCompleteDescription)}
          {summaryOptionalWarnCard
              (data.coverageSplit.blockedOrIncomplete > 0)
              "Blocked or incomplete"
              (toString data.coverageSplit.blockedOrIncomplete)
              (Option.some "Entries with unfinished native Lean checks and no actionable next step.")}
        </div>
        {summaryOptionalCappedDetailsList
            showHeaviestPrerequisites
            s!"Heaviest prerequisites ({data.heaviestPrerequisites.length})"
            rows.heaviestPrerequisiteRows
            "heaviest-prerequisite entries"}
        {summaryOptionalCappedDetailsList
            showNoPrerequisites
            s!"No prerequisites ({data.noPrerequisites.length})"
            rows.noPrerequisiteRows
            "entries without prerequisites"}
        {summaryOptionalCappedDetailsList
            showNoDependents
            s!"No dependents ({data.noDependents.length})"
            rows.noDependentRows
            "entries without dependents"}
        {summaryOptionalCappedDetailsList
            showProofDebtHotspots
            s!"Proof debt hotspots ({data.proofDebtHotspots.length})"
            rows.proofDebtHotspotRows
            "proof-debt hotspots"
            "bp_summary_subsection bp_summary_subsection_warn"}
      }

def SummaryBlockData.resolve (data : SummaryBlockData) (state : TraverseState) : Except String Summary := do
  let summary ← match data.summary with
    | some summary => pure summary
    | Option.none => Informal.TraversalIndex.RenderOverviews.required state `summary
  return { summary with showDebugDiagnostics := data.showDebugDiagnostics }

private def summaryBlockToHtml
    (renderPreview : PreviewResources.Render := PreviewResources.immediate)
    (previewFor? : Option (Lean.Name → Option Informal.PreviewKey) := none)
    (progressSession? : Option TraversalIndex.Progress.Session := none) :
    BlockToHtml Manual (ReaderT AllRemotes (ReaderT ExtensionImpls (BuildLogT IO))) :=
  fun _goI _goB _id json _blocks => do
    let some data ←
        Informal.ExtensionDecode.decode?
          (α := SummaryBlockData)
          json
          (fun err => s!"Malformed data in Block.summary.toHtml ({err})")
      | pure .empty
    let s ← HtmlT.state
    let resolved? ← match data.resolve s with
      | .ok data => pure (some data)
      | .error message => Verso.reportError message; pure none
    let some resolved := resolved? | pure .empty
    let previewKeys := match previewFor? with
      | Option.none => (Informal.PreviewSource.traversalPreviewCandidateKeys s ·)
      | some previewFor => fun label => (previewFor label).toArray
    let ctx : SummaryHtmlContext := {
      entryHref? := fun label => Informal.TraversalIndex.Nodes.href? s label
      declHref? := fun label decl =>
        Resolve.resolveInformalDeclHref? s label decl
      declPreviewLookupKey? := fun label decl => do
        let block ← Informal.TraversalIndex.InlineCode.forDecl? s label decl
        some (Informal.TraversalIndex.LeanCodePreviews.lookupInlineKey block.blockId)
      previewKeys
      renderPreview
    }
    let (frontier, ownerRollups, tagRollups, siteEntryCount?, outsideSiteCount) ←
      if data.summary.isNone then
        let siteIndexRes ← match progressSession? with
          | some session => liftM (m := IO) <| session.resolve s
          | Option.none => pure (TraversalIndex.Progress.buildFromState s)
        match siteIndexRes with
        | .ok siteIndex =>
          let (ownerRollups, tagRollups) :=
            collectOwnerAndTagRollups siteIndex.siteEntries siteIndex.actionsByNode
          pure (siteIndex.frontier, ownerRollups, tagRollups,
            some siteIndex.siteEntries.size, siteIndex.outsideSiteEntries.size)
        | .error message =>
          Verso.reportError message
          pure (default, [], [], Option.none, 0)
      else
        let frontier : Frontier.Snapshot ←
          match TraversalIndex.RenderOverviews.required s `frontier with
          | .ok frontier => pure frontier
          | .error message => Verso.reportError message; pure default
        pure (frontier, [], [], Option.none, 0)
    let rows ← SummaryRows.render ctx resolved ownerRollups tagRollups
    pure html%{
      <div class="bp_summary">
        {summaryOverviewSection resolved rows siteEntryCount? outsideSiteCount}
        {summaryOpenWorkSection (OpenWork.withoutCard s frontier)}
        {summaryEntryIndexSection resolved rows}
        {summaryDependencyInsightsSection rows}
        {summaryMetadataSection rows}
        {summaryDiagnosticsSection resolved rows}
        {summaryStructureSection resolved rows}
      </div>
    }

open Verso Doc Elab Genre Manual in
@[block_extension Block.summary]
public def Block.summary.descr : BlockDescr where
  usePackages := Informal.TeX.standardMathUsePackages
  traverse _id _data _contents := pure none
  toTeX :=
    open Verso.Output.TeX in
    some <| fun _goI _goB _id _data _blocks =>
      pure <| .text "The Blueprint summary is available in the HTML output."
  toHtml := some (summaryBlockToHtml PreviewResources.immediate none)
  extraCss := summaryAssetBundle.css
  extraJs := summaryAssetBundle.js

/-- Choose summary preview links through the same resource pipeline as inline and relation previews,
optionally sharing a read-only per-emission `TraversalIndex.Progress.Session`. -/
def withSummaryPreviewRendering (impls : ExtensionImpls) (renderPreview : PreviewResources.Render)
    (previewFor? : Option (Lean.Name → Option Informal.PreviewKey) := none)
    (progressSession? : Option TraversalIndex.Progress.Session := none) : ExtensionImpls :=
  match impls.getBlock? ``Block.summary with
  | Option.none => impls
  | some descriptor =>
    impls.insertBlock ``Block.summary
      { descriptor with toHtml := some (summaryBlockToHtml renderPreview previewFor? progressSession?) }

end Informal.Commands
