/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Verso
public import VersoManual
public import VersoBlueprint.Commands.Assets
public import VersoBlueprint.Commands.Summary.Collect
public import VersoBlueprint.Commands.Summary.Order
public import VersoBlueprint.Informal.LeanCodeLink
public import VersoBlueprint.Informal.LeanCodePreview
public import VersoBlueprint.Informal.MetadataView
public import VersoBlueprint.Lib.HoverRender
public import VersoBlueprint.Lib.PreviewResources
public import VersoBlueprint.Site.EmbeddedAssets
public import VersoBlueprint.Stylesheet
public import VersoBlueprint.TraversalIndex

public section

/-!
HTML primitives, row builders, and asset wiring used by the Blueprint summary renderer.
-/

namespace Informal.Commands

open Lean Elab Command
open Informal Data Environment

private def triageVisibleLimit : Nat := 10

def statusCountsText (counts : EntryStatusCounts) : String :=
  String.intercalate " · " [
    s!"Lean requirements complete: {counts.completed}",
    s!"native checks complete, prerequisites unfinished: {counts.completedDepsNo}",
    s!"native statement unfinished: {counts.withIncompleteCode}",
    s!"native proof unfinished: {counts.noProof}"
  ]

private def metadataPresentationOfPriorityItem (item : PriorityItem) : MetadataPresentation := {
  ownerText := item.ownerDisplayName
  effort := item.effort
  priority := item.priority
  prUrl := item.prUrl
  issueUrl := item.issueUrl
  tags := item.tags.toArray
}

-- Keep this binding in Lean so summary CSS edits ride along with command module rebuilds.
def summaryCss : String := Informal.Site.EmbeddedAssets.summaryCss

def summaryAssetBundle : BlueprintAssetBundle :=
  previewPanelAssetBundle (cssExtras := [summaryCss])

open Verso Doc Html Genre Manual
open Verso.Multi (AllRemotes)

abbrev SummaryHtmlM := HtmlT Manual (ReaderT AllRemotes (ReaderT ExtensionImpls (BuildLogT IO)))

structure SummaryHtmlContext where
  entryHref? : Name → Option String
  declHref? : Name → Name → Option String
  declPreviewLookupKey? : Name → Name → Option String
  previewKeys : Name → Array PreviewKey
  renderPreview : PreviewResources.Render

structure SummaryRows where
  pendingInformalRows : Array Output.Html := #[]
  renderFailureRows : Array Output.Html := #[]
  actionablePriorityRows : Array Output.Html := #[]
  quickWinRows : Array Output.Html := #[]
  statementUsedItems : Array UsageItem := #[]
  proofUsedItems : Array UsageItem := #[]
  statementUsedRows : Array Output.Html := #[]
  proofUsedRows : Array Output.Html := #[]
  heaviestPrerequisiteRows : Array Output.Html := #[]
  noPrerequisiteRows : Array Output.Html := #[]
  noDependentRows : Array Output.Html := #[]
  proofDebtHotspotRows : Array Output.Html := #[]
  ownerRollupRows : Array Output.Html := #[]
  tagRollupRows : Array Output.Html := #[]
  linkedPrRows : Array Output.Html := #[]
  missingOwnerRows : Array Output.Html := #[]
  missingEffortRows : Array Output.Html := #[]
  untaggedRows : Array Output.Html := #[]
  groupHealthRows : Array Output.Html := #[]
  definitionRows : Array Output.Html := #[]
  theoremLikeRows : Array Output.Html := #[]
  axiomRows : Array Output.Html := #[]
  theoremLikeByParentRows : Array Output.Html := #[]
  blockerRows : Array Output.Html := #[]

private def SummaryHtmlContext.declLink (ctx : SummaryHtmlContext) (label target : Name)
    (node : Output.Html) : Output.Html :=
  match ctx.declHref? label target with
  | some href =>
    let key := (ctx.declPreviewLookupKey? label target).getD (Informal.LeanCodePreviewKey.lookupKey target)
    PreviewResources.select ctx.renderPreview (PreviewKey.ofString? key).toArray
      (fun key => Informal.LeanCodeLink.renderResolved target node "" (some href)
        (previewLookupKey? := some key.value))
      (fun _ => .element "a" #[("href", href)] node)
  | Option.none => node

private def SummaryHtmlContext.entryRef (ctx : SummaryHtmlContext) (label : Name) : Output.Html :=
  let ref : VersoBlueprint.PreviewBody.ResolvedReference := {
    label := label.toString (escape := false)
    href := ctx.entryHref? label
  }
  let text := #[html%{<code>{s!"{label}"}</code>}]
  PreviewResources.select ctx.renderPreview (ctx.previewKeys label)
    (fun key =>
      HoverRender.referenceHtml { ref with preview := some { lookupKey := key.value } }
        text "bp_summary_preview_wrap")
    (fun _ => html%{<span class="bp_summary_preview_wrap">{HoverRender.referenceHtml ref text}</span>})
    (defaultOnly := true)

private def SummaryHtmlContext.declItems (ctx : SummaryHtmlContext) (label : Name)
    (decls : List Name) : Array Output.Html :=
  decls.toArray.map fun decl =>
    let declNode := ctx.declLink label decl html%{<code>{s!"{decl}"}</code>}
    html%{<li>{declNode}</li>}

private def summaryBadgeClass : String := "bp_summary_badge"

private def summaryBadgeWarnClass : String :=
  s!"{summaryBadgeClass} bp_summary_badge_warn"

private def summaryBadgeErrorClass : String :=
  s!"{summaryBadgeClass} bp_summary_badge_error"

private def summaryBadge (text : String) (className : String := summaryBadgeClass) : Output.Html :=
  html%{<span class={className}>{s!"{text}"}</span>}

private def summaryWarnBadge (text : String) : Output.Html :=
  summaryBadge text summaryBadgeWarnClass

private def summaryErrorBadge (text : String) : Output.Html :=
  summaryBadge text summaryBadgeErrorClass

private def summaryBadgeClassForStatus (status : Data.ProvedStatus) : String :=
  if status.isMissing then
    summaryBadgeErrorClass
  else if status.isIncomplete then
    summaryBadgeWarnClass
  else
    summaryBadgeClass

private def summaryBadgeRow (badges : Array Output.Html) : Output.Html :=
  if badges.isEmpty then
    .empty
  else
    html%{<div class="bp_summary_badge_row">{badges}</div>}

private def summaryMetricBadge [ToString α] (label : String) (value : α)
    (warning : Bool := false) : Output.Html :=
  let text := s!"{label}: {value}"
  if warning then
    summaryWarnBadge text
  else
    summaryBadge text

private def summaryWarnMetricBadge [ToString α] (label : String) (value : α) : Output.Html :=
  summaryMetricBadge label value (warning := true)

private def summaryOptionalMetricBadge (label value : String) : Array Output.Html :=
  if value.isEmpty then
    #[]
  else
    #[summaryMetricBadge label value]

private def summaryUsageBadges (directUses downstreamUses : Nat) : Array Output.Html :=
  #[
    summaryMetricBadge "direct uses" directUses,
    summaryMetricBadge "downstream unlocks" downstreamUses
  ]

private def summaryMetadataBadges (metadata : MetadataPresentation) : Array Output.Html :=
  metadata.summaryBadgeSpecs.map fun badge =>
    if badge.warning then
      summaryWarnBadge badge.text
    else
      summaryBadge badge.text

private def summaryMetadataActionLinks (metadata : MetadataPresentation) : Array Output.Html :=
  metadata.summaryActionLinks.map fun action =>
    html%{<a class="bp_code_link" href={action.href}>{.text action.label}</a>}

private def summaryActionLinksRow (actionLinks : Array Output.Html) : Output.Html :=
  if Array.isEmpty actionLinks then
    .empty
  else
    html%{<div class="bp_summary_item_actions">Links: {(actionLinks.toList.intersperse html%{<span class="bp_summary_sep"> | </span>}).toArray}</div>}

def summaryCardClass : String := "bp_summary_card"

def summaryCardWarnClass : String :=
  s!"{summaryCardClass} bp_summary_card_warn"

def summaryCard (label value : String) (status? : Option String := Option.none)
    (className : String := summaryCardClass) : Output.Html :=
  let statusNode : Output.Html :=
    match status? with
    | Option.some status => html%{<span class="bp_summary_status">{.text status}</span>}
    | Option.none => .empty
  html%{
    <div class={className}>
      <span class="bp_summary_label">{.text label}</span>
      <span class="bp_summary_value">{.text value}</span>
      {statusNode}
    </div>
  }

def summaryOptionalCard (visible : Bool) (label value : String)
    (status? : Option String := Option.none) (className : String := summaryCardClass) :
    Output.Html :=
  if visible then
    summaryCard label value status? className
  else
    .empty

def summaryWarnCard (label value : String) (status? : Option String := Option.none) :
    Output.Html :=
  summaryCard label value status? summaryCardWarnClass

def summaryOptionalWarnCard (visible : Bool) (label value : String)
    (status? : Option String := Option.none) : Output.Html :=
  if visible then
    summaryWarnCard label value status?
  else
    .empty

private def summaryCapRows (rows : Array Output.Html) (noun : String) : Array Output.Html :=
  let visible := (rows.toList.take triageVisibleLimit).toArray
  let hidden := (rows.toList.drop triageVisibleLimit).toArray
  if hidden.isEmpty then
    visible
  else
    visible.push html%{
      <li class="bp_summary_item bp_summary_item_nested">
        <details class="bp_summary_nested">
          <summary>{s!"Show all {hidden.size} more {noun}"}</summary>
          <ul class="bp_summary_list">
            {hidden}
          </ul>
        </details>
      </li>
    }

def summaryDetailsList (title : String) (rows : Array Output.Html)
    (className : String := "bp_summary_subsection") (open? : Bool := false) : Output.Html :=
  let attrs :=
    if open? then
      #[("class", className), ("open", "open")]
    else
      #[("class", className)]
  html%{
    <details {...attrs}>
      <summary>{.text title}</summary>
      <ul class="bp_summary_list">
        {rows}
      </ul>
    </details>
  }

def summarySection (title : String) (content : Output.Html)
    (open? : Bool := false) : Output.Html :=
  let attrs :=
    if open? then
      #[("class", "bp_summary_section"), ("open", "open")]
    else
      #[("class", "bp_summary_section")]
  html%{
    <details {...attrs}>
      <summary>{.text title}</summary>
      {content}
    </details>
  }

def summaryOptionalDetailsList (visible : Bool) (title : String) (rows : Array Output.Html)
    (className : String := "bp_summary_subsection") (open? : Bool := false) : Output.Html :=
  if visible then
    summaryDetailsList title rows className open?
  else
    .empty

def summaryCappedDetailsList (title : String) (rows : Array Output.Html) (noun : String)
    (className : String := "bp_summary_subsection") (open? : Bool := false) : Output.Html :=
  summaryDetailsList title (summaryCapRows rows noun) className open?

def summaryOptionalCappedDetailsList (visible : Bool) (title : String)
    (rows : Array Output.Html) (noun : String) (className : String := "bp_summary_subsection")
    (open? : Bool := false) : Output.Html :=
  if visible then
    summaryCappedDetailsList title rows noun className open?
  else
    .empty

private def summaryItemTop (head : Output.Html) (meta? : Option Output.Html) : Output.Html :=
  let metaNode :=
    match meta? with
    | Option.some metaHtml => html%{<span class="bp_summary_item_meta">{metaHtml}</span>}
    | Option.none => .empty
  html%{
    <div class="bp_summary_item_top">
      <span class="bp_summary_item_head">{head}</span>
      {metaNode}
    </div>
  }

private def summaryItemBody (body : Output.Html) : Output.Html :=
  html%{<div class="bp_summary_item_body">{body}</div>}

private def summaryItemTextBody (text : String) : Output.Html :=
  summaryItemBody (.text text)

private def summaryItemActions (body : Output.Html) : Output.Html :=
  html%{<div class="bp_summary_item_actions">{body}</div>}

private def summaryItemShell
    (head : Output.Html) (meta? : Option Output.Html)
    (body : Output.Html) (badges : Array Output.Html) (extra : Array Output.Html) : Output.Html :=
  html%{
    <li class="bp_summary_item">
      {summaryItemTop head meta?}
      {body}
      {summaryBadgeRow badges}
      {extra}
    </li>
  }

private def SummaryHtmlContext.associatedDecls (ctx : SummaryHtmlContext) (label : Name)
    (leanObjects : List Name) : Output.Html :=
  if leanObjects.isEmpty then
    .empty
  else
    html%{<details class="bp_summary_decls"><summary>{s!"Associated lean decls ({leanObjects.length})"}</summary><ul class="bp_summary_decl_list">{ctx.declItems label leanObjects}</ul></details>}

private def SummaryHtmlContext.leanRow (ctx : SummaryHtmlContext) (label : Name) (kind : String)
    (leanObjects : List Name) : Output.Html :=
  let entryRef := ctx.entryRef label
  summaryItemShell entryRef (some (.text s!"({kind})"))
    .empty #[] #[ctx.associatedDecls label leanObjects]

private def SummaryHtmlContext.leanRows (ctx : SummaryHtmlContext) (items : List IndexItem) :
    Array Output.Html :=
  items.toArray.map fun item => ctx.leanRow item.label item.kind item.leanObjects

private def SummaryHtmlContext.incompleteRow (ctx : SummaryHtmlContext) (item : IncompleteItem) :
    SummaryHtmlM Output.Html := do
  let entryRef := ctx.entryRef item.label
  let declLink := ctx.declLink item.label item.decl html%{<code>{s!"{item.decl}"}</code>}
  let view := item.status.presentation
  let declPrefix ←
    match item.status with
    | .missing => pure "Missing declaration: "
    | .axiomLike => pure "Axiom-like declaration: "
    | .incomplete _ =>
      pure <| if item.status.isUnverified then "Unverified declaration: "
      else if item.status.containsExplicitSorry then
        "Declaration with sorry: "
      else if item.status.dependsOnSorry then "Declaration depending on sorry: "
      else "Declaration with detected sorry: "
    | .proved =>
      Verso.reportError s!"Unexpected proved status in summary incomplete details for {item.decl}"
      pure "Declaration: "
  let refsTxt :=
    match item.status with
    | .incomplete _ =>
      let (typeSorryRefs, proofSorryRefs) := item.status.sorryRefCounts
      let sorryRefs := typeSorryRefs + proofSorryRefs
      if sorryRefs > 0 then toString sorryRefs
      else if !item.status.containsExplicitSorry && item.status.dependsOnSorry then "n/a"
      else "unknown"
    | .proved => "0"
    | _ => "n/a"
  let statusLabel :=
    if item.status.isProved then
      item.status.statusLabel
    else
      view.badge.headerText
  let whereTxt :=
    if item.status.isProved then
      item.status.statusLabel
    else
      item.status.sorryLocationText
  let badgeClass := summaryBadgeClassForStatus item.status
  let body := html%{
    <div class="bp_summary_item_body">
      {.text declPrefix}{declLink}{.text " "}
      <span class={badgeClass}>
        {s!"[{if item.isTheorem then "theorem/lemma" else "definition"}; {statusLabel}; {whereTxt}; refs: {refsTxt}]"}
      </span>
    </div>
  }
  pure <| summaryItemShell entryRef (some (.text s!"({item.kind})")) body #[] #[]

private def SummaryHtmlContext.externalDeclNode (ctx : SummaryHtmlContext) (label written canonical : Name) :
    Output.Html :=
  let canonicalNode := ctx.declLink label canonical html%{<code>{s!"{canonical}"}</code>}
  if written == canonical then
    canonicalNode
  else
    html%{<span><code>{s!"{written}"}</code> (resolved as {canonicalNode})</span>}

private def SummaryHtmlContext.externalDeclIssueRow (ctx : SummaryHtmlContext) (label : Name)
    (kind : String) (declNode : Output.Html) (bodyPrefix : String) (badge : Output.Html)
    (actions : Output.Html := .empty) : Output.Html :=
  let entryRef := ctx.entryRef label
  let body := html%{
    <div class="bp_summary_item_body">
      {.text bodyPrefix}{declNode}{.text " "}
      {badge}
    </div>
  }
  summaryItemShell entryRef (some (.text s!"({kind})")) body #[] #[actions]

private def SummaryHtmlContext.missingRow (ctx : SummaryHtmlContext) (item : MissingLeanDeclItem) :
    Output.Html :=
  ctx.externalDeclIssueRow item.label item.kind html%{<code>{s!"{item.written}"}</code>}
    "Missing external Lean declaration: " (summaryErrorBadge "[missing declaration]")

private def SummaryHtmlContext.renderFailureRow (ctx : SummaryHtmlContext) (item : RenderFailureItem) :
    Output.Html :=
  ctx.externalDeclIssueRow item.label item.kind (ctx.externalDeclNode item.label item.written item.canonical)
    "External render failed for " (summaryWarnBadge "[render failure]")
    (summaryItemActions html%{<code>{.text item.message}</code>})

private def SummaryHtmlContext.priorityRow (ctx : SummaryHtmlContext) (item : PriorityItem) :
    Output.Html :=
  let entryRef := ctx.entryRef item.label
  let metadata := metadataPresentationOfPriorityItem item
  let metadataBadges := summaryMetadataBadges metadata
  let proofBadges := summaryOptionalMetricBadge "proof" item.proofStatus
  let actionLinks := summaryMetadataActionLinks metadata
  let badges :=
    metadataBadges ++ #[
      summaryMetricBadge "stage" item.stage,
      summaryMetricBadge "statement" item.statementStatus
    ] ++ summaryUsageBadges item.directUses item.downstreamUses ++ proofBadges
  summaryItemShell entryRef (some (.text s!"({item.kind})"))
    (summaryItemTextBody s!"Ready for {item.stage} work.")
    badges
    #[ctx.associatedDecls item.label item.leanObjects, summaryActionLinksRow actionLinks]

private def SummaryHtmlContext.usageRow (ctx : SummaryHtmlContext) (item : UsageItem)
    (bodyText primaryLabel secondaryLabel : String) (primaryCount secondaryCount : Nat) : Output.Html :=
  let entryRef := ctx.entryRef item.label
  let badges :=
    #[
      summaryWarnMetricBadge primaryLabel primaryCount,
      summaryMetricBadge secondaryLabel secondaryCount
    ] ++ summaryUsageBadges item.directUses item.downstreamUses
  summaryItemShell entryRef (some (.text s!"({item.kind})"))
    (summaryItemTextBody bodyText)
    badges
    #[ctx.associatedDecls item.label item.leanObjects]

private def SummaryHtmlContext.usageRowsForAxis (ctx : SummaryHtmlContext)
    (items : Array UsageItem) (bodyText primaryLabel secondaryLabel : String)
    (primaryUses secondaryUses : UsageItem → Nat) : Array UsageItem × Array Output.Html :=
  let usedItems :=
    sortUsageItemsByAxis
      (items.filter fun item => primaryUses item > 0)
      primaryUses
  let rows :=
    usedItems.map fun item =>
      ctx.usageRow item bodyText primaryLabel secondaryLabel (primaryUses item) (secondaryUses item)
  (usedItems, rows)

private def SummaryHtmlContext.dependencyLoadRow (ctx : SummaryHtmlContext)
    (item : DependencyLoadItem) : Output.Html :=
  let entryRef := ctx.entryRef item.label
  let badges :=
    #[
      summaryWarnMetricBadge "total deps" item.totalDeps,
      summaryMetricBadge "statement deps" item.statementDeps,
      summaryMetricBadge "proof deps" item.proofDeps
    ] ++ summaryUsageBadges item.directUses item.downstreamUses
  summaryItemShell entryRef (some (.text s!"({item.kind})"))
    (summaryItemTextBody "Prerequisite fan-in measured from the current statement/proof dependency graph.")
    badges
    #[ctx.associatedDecls item.label item.leanObjects]

private def summaryProofDebtHotspotRow (item : DebtHotspotItem) : Output.Html :=
  let badges :=
    #[
      summaryWarnMetricBadge "affected entries" item.affectedEntries,
      summaryMetricBadge "incomplete decls" item.incompleteDecls,
      summaryMetricBadge "missing decls" item.missingDecls,
      summaryMetricBadge "total debt" item.totalDebt
    ]
  summaryItemShell
    (.text item.header)
    (some html%{<code>{s!"{item.parent}"}</code>})
    (summaryItemTextBody "Grouped proof/code debt derived from the current incomplete-declaration snapshots.")
    badges
    #[]

private def summaryRollupBadges (counts : Informal.Progress.ProgressCounts)
    (quickWins linkedPrs : Nat) : Array Output.Html :=
  #[summaryMetricBadge "entries" counts.total] ++
  (if counts.incomplete > 0 then #[summaryWarnMetricBadge "open" counts.incomplete] else #[]) ++
  (if counts.complete > 0 then #[summaryMetricBadge "complete" counts.complete] else #[]) ++
  (if counts.unassessed > 0 then #[summaryMetricBadge "unassessed" counts.unassessed] else #[]) ++
  (if counts.uncaptured > 0 then #[summaryMetricBadge "uncaptured" counts.uncaptured] else #[]) ++
  #[
    summaryWarnMetricBadge "ready" counts.ready,
    summaryMetricBadge "quick wins" quickWins,
    summaryMetricBadge "linked PRs" linkedPrs
  ]

private def summaryOwnerRollupRow (item : OwnerRollupItem) : Output.Html :=
  let badges :=
    summaryRollupBadges item.counts item.quickWins item.linkedPrs
  summaryItemShell
    (.text item.displayName)
    (some html%{<code>{s!"{item.owner}"}</code>})
    .empty
    badges
    #[]

private def summaryTagRollupRow (item : TagRollupItem) : Output.Html :=
  let badges :=
    summaryRollupBadges item.counts item.quickWins item.linkedPrs
  summaryItemShell
    (summaryWarnMetricBadge "tag" item.tag)
    Option.none
    .empty
    badges
    #[]

private def SummaryHtmlContext.metadataEntryRow (ctx : SummaryHtmlContext) (item : IndexItem)
    (metadata : MetadataPresentation) : String → Output.Html :=
  let entryRef := ctx.entryRef item.label
  let badges := summaryMetadataBadges metadata
  let links := #[ctx.associatedDecls item.label item.leanObjects,
    summaryActionLinksRow (summaryMetadataActionLinks metadata)]
  fun bodyText => summaryItemShell entryRef (some (.text s!"({item.kind})"))
    (summaryItemTextBody bodyText) badges links

private def SummaryHtmlContext.groupHealthRow (ctx : SummaryHtmlContext) (item : GroupHealthItem) :
    Output.Html :=
  let badges :=
    #[
      summaryMetricBadge "total" item.totalEntries,
      summaryMetricBadge "closed" item.closedEntries,
      summaryMetricBadge "local-only" item.localOnlyEntries,
      summaryWarnMetricBadge "ready" item.readyEntries,
      summaryMetricBadge "blocked" item.blockedEntries,
      summaryMetricBadge "incomplete Lean" item.incompleteLeanEntries,
      summaryMetricBadge "unlock score" item.unlockScore
    ]
  match item.nextPriority? with
  | Option.none =>
    summaryItemShell
      (.text item.header)
      (some html%{<code>{s!"{item.parent}"}</code>})
      (summaryItemTextBody "Grouped view over entries sharing the same parent.")
      badges
      #[summaryItemActions (.text "Next: no ready child currently unlocks downstream work.")]
  | Option.some next =>
    let nextRef := ctx.entryRef next.label
    let priorityBadges : Array Output.Html :=
      match next.priority with
      | Option.some priority => #[summaryWarnMetricBadge "priority" priority]
      | Option.none => #[]
    summaryItemShell
      (.text item.header)
      (some html%{<code>{s!"{item.parent}"}</code>})
      (summaryItemTextBody "Grouped view over entries sharing the same parent.")
      badges
      #[summaryItemActions html%{Next: {nextRef} {priorityBadges ++ #[
          summaryMetricBadge "stage" next.stage,
          summaryMetricBadge "downstream unlocks" next.downstreamUses
        ]}}]

private def SummaryHtmlContext.theoremLikeParentGroup (ctx : SummaryHtmlContext)
    (group : ParentTheoremGroup) : Output.Html :=
  let rows := ctx.leanRows group.entries
  html%{
    <details class="bp_summary_subsection">
      <summary>{s!"{group.header} ({group.entries.length})"}</summary>
      <ul class="bp_summary_list">
        {if rows.isEmpty then html%{<li class="bp_summary_empty">No theorem/proposition/lemma/corollary entries in this parent group.</li>} else rows}
      </ul>
    </details>
  }

-- Keep the large summary renderer in small top-level pieces; compiling it as
-- one generated `block_extension` descriptor is disproportionately expensive.
private def SummaryRows.withOverviewRows
    (rows : SummaryRows) (ctx : SummaryHtmlContext) (data : Summary) : SummaryHtmlM SummaryRows := do
  let pendingInformalRows := ctx.leanRows data.pendingInformalEntries
  let incompleteRows ← data.incompleteDetails.toArray.mapM ctx.incompleteRow
  let missingRows := data.missingLeanDecls.toArray.map ctx.missingRow
  let actionablePriorityRows := data.actionablePriorities.toArray.map ctx.priorityRow
  let quickWinRows := data.quickWins.toArray.map ctx.priorityRow
  let blockerRows := missingRows ++ incompleteRows
  pure {
    rows with
    pendingInformalRows
    actionablePriorityRows
    quickWinRows
    blockerRows
  }

private def SummaryRows.withDependencyRows
    (rows : SummaryRows) (ctx : SummaryHtmlContext) (data : Summary) : SummaryRows :=
  let (statementUsedItems, statementUsedRows) :=
    ctx.usageRowsForAxis
      data.mostUsed.toArray
      "Reverse dependencies recorded in statement dependencies."
      "statement uses"
      "proof uses"
      (fun item => item.statementUses)
      (fun item => item.proofUses)
  let (proofUsedItems, proofUsedRows) :=
    ctx.usageRowsForAxis
      data.mostUsed.toArray
      "Reverse dependencies recorded in proof dependencies."
      "proof uses"
      "statement uses"
      (fun item => item.proofUses)
      (fun item => item.statementUses)
  let groupHealthRows := data.groupHealth.toArray.map ctx.groupHealthRow
  {
    rows with
    statementUsedItems
    proofUsedItems
    statementUsedRows
    proofUsedRows
    groupHealthRows
  }

private def SummaryRows.withStructureRows
    (rows : SummaryRows) (ctx : SummaryHtmlContext) (data : Summary) : SummaryRows :=
  let heaviestPrerequisiteRows := data.heaviestPrerequisites.toArray.map ctx.dependencyLoadRow
  let noPrerequisiteRows := ctx.leanRows data.noPrerequisites
  let noDependentRows := ctx.leanRows data.noDependents
  let proofDebtHotspotRows := data.proofDebtHotspots.toArray.map summaryProofDebtHotspotRow
  {
    rows with
    heaviestPrerequisiteRows
    noPrerequisiteRows
    noDependentRows
    proofDebtHotspotRows
  }

/-- The two entry indexes partition the assessed nodes. The audit sections
share label order but their membership overlaps. Resolve each label once
against the captured traversal. -/
private def SummaryRows.withMetadataRows
    (rows : SummaryRows) (ctx : SummaryHtmlContext) (data : Summary)
    (ownerRollups : List OwnerRollupItem := [])
    (tagRollups : List TagRollupItem := []) : SummaryHtmlM SummaryRows := do
  let state ← HtmlT.state
  let mut rows := { rows with
    ownerRollupRows := ownerRollups.toArray.map summaryOwnerRollupRow
    tagRollupRows := tagRollups.toArray.map summaryTagRollupRow }
  let items := data.definitionIndex.toArray ++ data.theoremLikeIndex.toArray
  for item in sortIndexItemsByLabel items do
    match TraversalIndex.Nodes.requiredMetadata state item.label with
    | .error message => Verso.reportError message
    | .ok node =>
      let row := ctx.metadataEntryRow item node.metadataPresentation
      if node.prUrl.isSome then
        rows := { rows with linkedPrRows := rows.linkedPrRows.push (row "Entry already linked to a review PR.") }
      if node.owner.isNone then
        rows := { rows with missingOwnerRows := rows.missingOwnerRows.push (row "Missing owner metadata.") }
      if node.effort.isNone then
        rows := { rows with missingEffortRows := rows.missingEffortRows.push (row "Missing effort metadata.") }
      if node.tags.isEmpty then
        rows := { rows with untaggedRows := rows.untaggedRows.push (row "Missing tag metadata.") }
  return rows

private def SummaryRows.withIndexRows
    (rows : SummaryRows) (ctx : SummaryHtmlContext) (data : Summary) : SummaryRows :=
  let definitionRows := ctx.leanRows data.definitionIndex
  let theoremLikeRows := ctx.leanRows data.theoremLikeIndex
  let axiomRows := ctx.leanRows data.axiomIndex
  let theoremLikeByParentRows := data.theoremLikeByParent.toArray.map ctx.theoremLikeParentGroup
  {
    rows with
    definitionRows
    theoremLikeRows
    axiomRows
    theoremLikeByParentRows
  }

private def SummaryRows.withDiagnosticsRows
    (rows : SummaryRows) (ctx : SummaryHtmlContext) (data : Summary) : SummaryRows :=
  let renderFailureRows := data.renderFailures.toArray.map ctx.renderFailureRow
  { rows with renderFailureRows }

def SummaryRows.render (ctx : SummaryHtmlContext) (data : Summary)
    (ownerRollups : List OwnerRollupItem := [])
    (tagRollups : List TagRollupItem := []) : SummaryHtmlM SummaryRows := do
  let rows ← ({} : SummaryRows).withOverviewRows ctx data
  let rows := rows.withDependencyRows ctx data
  let rows ← rows.withMetadataRows ctx data ownerRollups tagRollups
  let rows := rows.withDiagnosticsRows ctx data
  let rows := rows.withStructureRows ctx data
  let rows := rows.withIndexRows ctx data
  pure rows

end Informal.Commands
