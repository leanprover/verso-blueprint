/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Verso
public import VersoManual
public import VersoBlueprint.Commands.Progress.Data
public import VersoBlueprint.Commands.Summary.Html
public import VersoBlueprint.Lib.ExtensionDecode
public import VersoBlueprint.Progress
public import VersoBlueprint.TeX
public import VersoBlueprint.TraversalIndex

public section

/-!
Live HTML and TeX renderers and extension descriptors for `{blueprint_count}`
and `{blueprint_list}`.

All queries project the site-scoped `Informal.Progress.SiteIndex` on demand via
`TraversalIndex.Progress.buildFromState` (or reuse the read-only per-emission
`TraversalIndex.Progress.Session` when wired by `withProgressSession`) and
reject unknown tags or unknown/ambiguous owners or groups as explicit render
errors.
-/

namespace Informal.Commands

open Lean
open Verso Doc Html Genre Manual

/-- Evaluated result of a live prose progress query over the site progress index. -/
structure ProgressQueryResult where
  siteMatches : Array Informal.Progress.Entry := #[]
  outsideSiteMatches : Array Informal.Progress.Entry := #[]
  uncapturedCandidates : Nat := 0
  totalCandidates : Nat := 0
  actionsByNode : Lean.NameMap Informal.Progress.ReadyActions := {}
deriving Inhabited

/-- Evaluate a `NodeFilter` against a site progress index, resolving owner and
group names once to canonical IDs and validating all referenced tags against
the captured catalog. -/
def evaluateProgressQueryOnIndex (siteIndex : Informal.Progress.SiteIndex)
    (filter : Informal.Progress.NodeFilter) (context : String) :
    Except String ProgressQueryResult := do
  let resolvedFilter ← filter.resolve siteIndex.catalog context
  let (siteMatches, outsideSiteMatches) := siteIndex.matchingEntries resolvedFilter
  let actionsByNode := siteIndex.actionsByNode
  let (uncapturedCandidates, totalCandidates) :=
    if !filter.requiresCapture || resolvedFilter.completionState? == some "uncaptured" ||
        resolvedFilter.nativeState? == some "uncaptured" then
      (0, siteIndex.siteEntries.size)
    else
      let metadataOnly : Informal.Progress.ResolvedNodeFilter := {
        resolvedFilter with
        completionState? := none
        nativeState? := none
        readyOnly := false
        actionKind? := none
      }
      let (candidates, _) := siteIndex.matchingEntries metadataOnly
      let uncaptured := candidates.countP fun entry =>
        entry.completion.isNone || entry.assessment.isNone
      (uncaptured, candidates.size)
  return { siteMatches, outsideSiteMatches, uncapturedCandidates, totalCandidates, actionsByNode }

/-- Evaluate a `NodeFilter` against traversal state on demand. -/
def evaluateProgressQuery (state : TraverseState) (filter : Informal.Progress.NodeFilter)
    (context : String) : Except String ProgressQueryResult := do
  let siteIndex ← Informal.TraversalIndex.Progress.buildFromState state
  evaluateProgressQueryOnIndex siteIndex filter context

def ProgressQueryResult.countText (result : ProgressQueryResult) : String :=
  if result.uncapturedCandidates == 0 then
    toString result.siteMatches.size
  else if result.uncapturedCandidates == result.totalCandidates then
    "uncaptured"
  else
    s!"{result.siteMatches.size} (+{result.uncapturedCandidates} uncaptured)"

private def renderActionBadgesHtml (filter : Informal.Progress.NodeFilter)
    (actions : Informal.Progress.ReadyActions) : Array Output.Html := Id.run do
  let mut badges : Array Output.Html := #[]
  let filtered := actions.filterKind filter.actionKind?
  for stage in filtered.stages do
    badges := badges.push html%{<span class="bp_summary_badge bp_summary_badge_warn">{.text s!"finish-native: {stage}"}</span>}
  for target in filtered.createTargets do
    badges := badges.push html%{<span class="bp_summary_badge">{.text s!"create-target: {target.role}"}</span>}
  return badges

private def renderEntryItemHtml (filter : Informal.Progress.NodeFilter)
    (actionsByNode : Lean.NameMap Informal.Progress.ReadyActions)
    (entry : Informal.Progress.Entry) : Output.Html :=
  let display := Informal.Data.Label.publicString entry.label
  let linkNode : Output.Html :=
    match entry.href with
    | some href => html%{<a href={href}><code>{.text display}</code></a>}
    | Option.none => html%{<code>{.text display}</code>}
  let kindNode : Output.Html :=
    match entry.kind with
    | some kind => html%{<span class="bp_progress_list_kind">{.text s!"({kind})"}</span>}
    | Option.none => .empty
  let actionBadges :=
    if filter.readyOnly || filter.actionKind?.isSome then
      renderActionBadgesHtml filter (actionsByNode.getD entry.label {})
    else #[]
  let badgeRow : Output.Html :=
    if actionBadges.isEmpty then .empty
    else html%{<span class="bp_progress_list_badges">{actionBadges}</span>}
  html%{
    <li class="bp_progress_list_item" data-bp-label={display}>
      {linkNode}
      {kindNode}
      {badgeRow}
    </li>
  }

private def outsideSiteNoteText (count : Nat) : String :=
  if count == 1 then
    "Outside this site: 1 matching captured entry."
  else
    s!"Outside this site: {count} matching captured entries."

private def renderProgressListHtml (data : BlueprintListBlockData)
    (result : ProgressQueryResult) : Output.Html :=
  let titleNode : Output.Html :=
    match data.title with
    | some title => html%{<p class="bp_progress_list_title">{.text title}</p>}
    | Option.none => .empty
  let bodyNode : Output.Html :=
    if result.siteMatches.isEmpty then
      let emptyMsg :=
        if result.uncapturedCandidates > 0 && result.uncapturedCandidates == result.totalCandidates then
          "Uncaptured (build with realization capture to evaluate this list)."
        else
          data.emptyText.getD "No matching blueprint entries."
      html%{<p class="bp_summary_empty">{.text emptyMsg}</p>}
    else
      let items := result.siteMatches.map (renderEntryItemHtml data.filter result.actionsByNode)
      html%{
        <ul class="bp_progress_list_items">
          {items}
        </ul>
      }
  let outsideNode : Output.Html :=
    if result.outsideSiteMatches.isEmpty then .empty
    else html%{<p class="bp_progress_outside_note">{.text (outsideSiteNoteText result.outsideSiteMatches.size)}</p>}
  let uncapturedNode : Output.Html :=
    if result.uncapturedCandidates > 0 && result.uncapturedCandidates < result.totalCandidates then
      html%{<p class="bp_progress_outside_note">{.text s!"{result.uncapturedCandidates} matching candidate(s) uncaptured."}</p>}
    else .empty
  html%{
    <div class="bp_progress_list">
      {titleNode}
      {bodyNode}
      {uncapturedNode}
      {outsideNode}
    </div>
  }

private def renderProgressListTeX (data : BlueprintListBlockData)
    (result : ProgressQueryResult) : Verso.Output.TeX :=
  open Verso.Output.TeX in
  let body : Verso.Output.TeX :=
    if result.siteMatches.isEmpty then
      let emptyMsg :=
        if result.uncapturedCandidates > 0 && result.uncapturedCandidates == result.totalCandidates then
          "Uncaptured (build with realization capture to evaluate this list)."
        else
          data.emptyText.getD "No matching blueprint entries."
      .text emptyMsg
    else
      let items := result.siteMatches.map fun entry =>
        let display := Informal.Data.Label.publicString entry.label
        let kindSuffix : Verso.Output.TeX :=
          match entry.kind with
          | some kind => .text s!" ({kind})"
          | Option.none => .empty
        .seq #[.raw "\\item ", .command "texttt" #[] #[.text display], kindSuffix, .raw "\n"]
      .environment "itemize" #[] #[] items
  let uncapturedTail : Verso.Output.TeX :=
    if result.uncapturedCandidates > 0 && result.uncapturedCandidates < result.totalCandidates then
      .seq #[.raw "\n\\par ", .text s!"{result.uncapturedCandidates} matching candidate(s) uncaptured."]
    else .empty
  let outsideTail : Verso.Output.TeX :=
    if result.outsideSiteMatches.isEmpty then .empty
    else .seq #[.raw "\n\\par ", .text (outsideSiteNoteText result.outsideSiteMatches.size)]
  let combined := .seq #[body, uncapturedTail, outsideTail]
  match data.title with
  | some title => Informal.TeX.boldHeading title combined
  | Option.none => combined

private def blueprintCountToHtml
    (progressSession? : Option Informal.TraversalIndex.Progress.Session := none) :
    InlineToHtml Manual (ReaderT AllRemotes (ReaderT ExtensionImpls (BuildLogT IO))) :=
  fun _goI _id json _inlines => do
    let some data ←
        Informal.ExtensionDecode.decode?
          (α := BlueprintCountInlineData)
          json
          (fun err => s!"Malformed data in Inline.blueprintCount.toHtml ({err})")
      | pure .empty
    let state ← HtmlT.state
    let indexRes ← match progressSession? with
      | some session => liftM (m := IO) <| session.resolve state
      | Option.none => pure (Informal.TraversalIndex.Progress.buildFromState state)
    match indexRes >>= fun idx => evaluateProgressQueryOnIndex idx data.filter "blueprint_count" with
    | .ok result =>
      pure html%{<span class="bp_progress_count">{.text result.countText}</span>}
    | .error message =>
      Verso.reportError message
      pure .empty

private def blueprintListToHtml
    (progressSession? : Option Informal.TraversalIndex.Progress.Session := none) :
    BlockToHtml Manual (ReaderT AllRemotes (ReaderT ExtensionImpls (BuildLogT IO))) :=
  fun _goI _goB _id json _blocks => do
    let some data ←
        Informal.ExtensionDecode.decode?
          (α := BlueprintListBlockData)
          json
          (fun err => s!"Malformed data in Block.blueprintList.toHtml ({err})")
      | pure .empty
    let state ← HtmlT.state
    let indexRes ← match progressSession? with
      | some session => liftM (m := IO) <| session.resolve state
      | Option.none => pure (Informal.TraversalIndex.Progress.buildFromState state)
    match indexRes >>= fun idx => evaluateProgressQueryOnIndex idx data.filter "blueprint_list" with
    | .ok result => pure (renderProgressListHtml data result)
    | .error message =>
      Verso.reportError message
      pure .empty

open Verso Doc Elab Genre Manual in
inline_extension Inline.blueprintCount (count : BlueprintCountInlineData) where
  data := toJson count
  usePackages := Informal.TeX.standardMathUsePackages
  traverse _id _data _contents := pure none
  toTeX :=
    some <| fun _goI _id json _inlines => do
      let some data ←
          Informal.ExtensionDecode.decode?
            (α := BlueprintCountInlineData)
            json
            (fun err => s!"Malformed data in Inline.blueprintCount.toTeX ({err})")
        | pure .empty
      match evaluateProgressQuery (← Verso.Doc.TeX.state) data.filter "blueprint_count" with
      | .ok result => pure <| Verso.Output.TeX.text result.countText
      | .error message =>
        Verso.reportError message
        pure .empty
  toHtml := some (blueprintCountToHtml none)
  extraCss := summaryAssetBundle.css
  extraJs := summaryAssetBundle.js

open Verso Doc Elab Genre Manual in
block_extension Block.blueprintList (list : BlueprintListBlockData) where
  data := toJson list
  usePackages := Informal.TeX.standardMathUsePackages
  traverse _id _data _contents := pure none
  toTeX :=
    some <| fun _goI _goB _id json _blocks => do
      let some data ←
          Informal.ExtensionDecode.decode?
            (α := BlueprintListBlockData)
            json
            (fun err => s!"Malformed data in Block.blueprintList.toTeX ({err})")
        | pure .empty
      match evaluateProgressQuery (← Verso.Doc.TeX.state) data.filter "blueprint_list" with
      | .ok result => pure (renderProgressListTeX data result)
      | .error message =>
        Verso.reportError message
        pure .empty
  toHtml := some (blueprintListToHtml none)
  extraCss := summaryAssetBundle.css
  extraJs := summaryAssetBundle.js

/-- Wire one finalized HTML render pass to share a single read-only in-memory
`TraversalIndex.Progress.Session` across all `{blueprint_count}` and
`{blueprint_list}` occurrences without storing anything in `TraverseState`. -/
def withProgressSession (impls : ExtensionImpls)
    (session : Informal.TraversalIndex.Progress.Session) : ExtensionImpls :=
  let impls := match impls.getInline? ``Inline.blueprintCount with
    | Option.none => impls
    | some descriptor =>
      impls.insertInline ``Inline.blueprintCount
        { descriptor with toHtml := some (blueprintCountToHtml (some session)) }
  match impls.getBlock? ``Block.blueprintList with
  | Option.none => impls
  | some descriptor =>
    impls.insertBlock ``Block.blueprintList
      { descriptor with toHtml := some (blueprintListToHtml (some session)) }

end Informal.Commands
