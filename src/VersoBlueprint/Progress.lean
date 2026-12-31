/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Std.Data.HashMap
public import Std.Data.HashSet
public import VersoBlueprint.Data
public import VersoBlueprint.DirectiveArgParsing
public import VersoBlueprint.Realizations.Completion
public import VersoBlueprint.Realizations.Frontier

public section

/-!
Shared progress rollup, ready-action projection, and node filter used by
`vbp query stats`, `vbp query work-queue`, `vbp query labels`,
`blueprint_summary`, and live Verso prose progress directives.

Every count and queue entry is projected from one canonical `(entries, frontier)`
input so CLI queries, summary rollups, and rendered prose cannot disagree.
-/

namespace Informal.Progress

open Lean

/-- Uniform per-bucket progress breakdown shared by `stats` (`byTag`, `byOwner`,
`byKind`), `blueprint_summary`, and live prose directives. -/
structure ProgressCounts where
  total : Nat := 0
  complete : Nat := 0
  incomplete : Nat := 0
  unassessed : Nat := 0
  uncaptured : Nat := 0
  ready : Nat := 0
deriving Inhabited, Repr, BEq, FromJson, ToJson

/-- Site-wide ready-work counts aligned with `vbp query work-queue`.
`nodes` is the exact length of `work-queue`; `finishNative` and `createTarget`
count distinct entries with at least one ready action of that kind. -/
structure ReadyCounts where
  nodes : Nat := 0
  finishNative : Nat := 0
  createTarget : Nat := 0
deriving Inhabited, Repr, BEq, FromJson, ToJson

/-- Action kinds surfaced in the unified work queue. -/
inductive ReadyActionKind where
  | finishNative
  | createTarget
deriving Inhabited, Repr, BEq, DecidableEq

def ReadyActionKind.wireName : ReadyActionKind → String
  | .finishNative => "finish-native"
  | .createTarget => "create-target"

def validReadyActionKinds : List String := ["finish-native", "create-target"]

def ReadyActionKind.parse? (raw : String) : Option ReadyActionKind :=
  match raw.trimAscii.toString.toLower with
  | "finish-native" => some .finishNative
  | "create-target" => some .createTarget
  | _ => none

instance : ToJson ReadyActionKind where
  toJson kind := Json.str kind.wireName

instance : FromJson ReadyActionKind where
  fromJson? json := do
    let raw ← json.getStr?
    match ReadyActionKind.parse? raw with
    | some kind => pure kind
    | none =>
      throw s!"unknown ReadyActionKind '{raw}'; expected one of {String.intercalate ", " validReadyActionKinds}"

/-- One ready native requirement action projected from `Frontier.Snapshot`. -/
structure ReadyNativeAction where
  requirement : Realizations.RequirementKey
  realization : Realizations.RealizationKey
  stage : String
deriving Inhabited, Repr, BEq

/-- Ready actions projected onto one node from `Frontier.Snapshot`. -/
structure ReadyActions where
  finishNative : Array ReadyNativeAction := #[]
  createTargets : Array Realizations.RealizationKey := #[]
deriving Inhabited, Repr, BEq

def ReadyActions.hasNative (a : ReadyActions) : Bool :=
  !a.finishNative.isEmpty

def ReadyActions.hasProse (a : ReadyActions) : Bool :=
  !a.createTargets.isEmpty

def ReadyActions.isReady (a : ReadyActions) : Bool :=
  a.hasNative || a.hasProse

/-- Distinct ready native stages for a node in canonical priority order
(`statement`, `implementation`, `proof`). -/
def ReadyActions.stages (a : ReadyActions) : Array String :=
  Frontier.actionableStages.filter fun stage =>
    a.finishNative.any (·.stage == stage)

/-- Highest-priority ready native stage derived from the exact `finishNative` actions. -/
def ReadyActions.nativeStage? (a : ReadyActions) : Option String :=
  a.stages[0]?

def ReadyActions.filterKind (a : ReadyActions) : Option ReadyActionKind → ReadyActions
  | none => a
  | some .finishNative => { a with createTargets := #[] }
  | some .createTarget => { a with finishNative := #[] }

def validCompletionStates : List String := ["complete", "incomplete", "unassessed", "uncaptured"]

def completionStateOf (completion? : Option Realizations.Assessment.Completion.Counts) : String :=
  (completion?.map (·.state)).getD "uncaptured"

def validNativeStates : List String := [
  "complete",
  "locally-complete-blocked",
  "native-actionable",
  "native-blocked",
  "prose-only",
  "uncaptured"
]

def nativeStateOf (assessment? : Option Validation.NodeAssessment)
    (actionableStage? : Option String) : String :=
  match assessment? with
  | none => "uncaptured"
  | some assessment =>
      if !assessment.hasNative then
        "prose-only"
      else if assessment.isComplete then
        "complete"
      else if assessment.isLocallyComplete then
        "locally-complete-blocked"
      else if actionableStage?.isSome then
        "native-actionable"
      else
        "native-blocked"

def kindStringOf : Option Data.NodeKind → String
  | none => "unknown"
  | some kind => (toString kind).toLower

def allNodeKinds : List Data.NodeKind := [
  .definition, .proposition, .lemma, .theorem, .corollary
]

private theorem allNodeKinds_complete (kind : Data.NodeKind) :
    kind ∈ allNodeKinds := by
  cases kind <;> decide

def validNodeKinds : List String :=
  allNodeKinds.map (fun kind => kindStringOf (some kind)) ++ [kindStringOf none]

/-- Shared node filter used by `vbp query labels`, `vbp query work-queue`, and
live prose `{blueprint_count}` / `{blueprint_list}` directives. -/
structure NodeFilter where
  completionState? : Option String := none
  nativeState? : Option String := none
  owner? : Option String := none
  group? : Option String := none
  tags : Array String := #[]
  excludeTags : Array String := #[]
  kind? : Option String := none
  readyOnly : Bool := false
  actionKind? : Option ReadyActionKind := none
deriving Inhabited, Repr, BEq, FromJson, ToJson

def NodeFilter.requiresCapture (filter : NodeFilter) : Bool :=
  filter.completionState?.isSome ||
  filter.nativeState?.isSome ||
  filter.readyOnly ||
  filter.actionKind?.isSome

/-- Canonical per-node input record for progress rollups and filtering. -/
structure Entry where
  label : Name
  href : Option String := none
  kind : Option Data.NodeKind := none
  owner : Option Name := none
  ownerDisplayName : Option String := none
  parent : Option Name := none
  parentTitle : Option String := none
  tags : Array String := #[]
  completion : Option Realizations.Assessment.Completion.Counts := none
  assessment : Option Validation.NodeAssessment := none
  prUrl : Option String := none
  priority : Option String := none
  effort : Option String := none
deriving Inhabited, Repr, BEq

def Entry.completionState (entry : Entry) : String :=
  completionStateOf entry.completion

def Entry.nativeState (entry : Entry) (actions : ReadyActions) : String :=
  nativeStateOf entry.assessment actions.nativeStage?

/-- Query filter whose owner, group, and tag selectors have been resolved once
to canonical IDs / normalized declared tag IDs. -/
structure ResolvedNodeFilter where
  completionState? : Option String := none
  nativeState? : Option String := none
  ownerId? : Option Name := none
  groupId? : Option Name := none
  tags : Array String := #[]
  excludeTags : Array String := #[]
  kind? : Option String := none
  readyOnly : Bool := false
  actionKind? : Option ReadyActionKind := none
deriving Inhabited, Repr, BEq

def Entry.matches (entry : Entry) (actions : ReadyActions) (filter : ResolvedNodeFilter) : Bool :=
  let filteredActions := actions.filterKind filter.actionKind?
  let readyOk :=
    if filter.readyOnly || filter.actionKind?.isSome then filteredActions.isReady else true
  readyOk &&
  filter.completionState?.all (fun state => entry.completionState == state) &&
  filter.nativeState?.all (fun state => entry.nativeState actions == state) &&
  filter.ownerId?.all (fun id => entry.owner == some id) &&
  filter.groupId?.all (fun id => entry.parent == some id) &&
  filter.tags.all (fun tag => entry.tags.contains tag) &&
  !filter.excludeTags.any (fun tag => entry.tags.contains tag) &&
  filter.kind?.all (fun kind => kindStringOf entry.kind == kind.toLower)

private def ProgressCounts.add (counts : ProgressCounts) (completionState : String) (isReady : Bool) :
    ProgressCounts :=
  {
    total := counts.total + 1
    complete := counts.complete + (if completionState == "complete" then 1 else 0)
    incomplete := counts.incomplete + (if completionState == "incomplete" then 1 else 0)
    unassessed := counts.unassessed + (if completionState == "unassessed" then 1 else 0)
    uncaptured := counts.uncaptured + (if completionState == "uncaptured" then 1 else 0)
    ready := counts.ready + (if isReady then 1 else 0)
  }

private def incrementNat (counts : Std.HashMap String Nat) (key : String) : Std.HashMap String Nat :=
  counts.insert key ((counts.getD key 0) + 1)

private def bumpBucket (buckets : Std.HashMap String ProgressCounts)
    (key completionState : String) (isReady : Bool) : Std.HashMap String ProgressCounts :=
  let cur := buckets.getD key {}
  buckets.insert key (cur.add completionState isReady)

private def bumpNameBucket (buckets : NameMap ProgressCounts)
    (key : Name) (completionState : String) (isReady : Bool) : NameMap ProgressCounts :=
  let cur := buckets.getD key {}
  buckets.insert key (cur.add completionState isReady)

/-- Shared progress rollup computed once over `(entries, actionsByNode)`.
Buckets in `byOwner` are keyed strictly by canonical owner ID; display names
are presentation metadata. Derived histograms (`ready`, `byCompletionState`)
are projected from `total` at read time. -/
structure Rollup where
  total : ProgressCounts := {}
  finishNativeReady : Nat := 0
  createTargetReady : Nat := 0
  byNativeState : Std.HashMap String Nat := {}
  byKind : Std.HashMap String ProgressCounts := {}
  byOwner : NameMap ProgressCounts := {}
  byTag : Std.HashMap String ProgressCounts := {}
  actionsByNode : NameMap ReadyActions := {}
deriving Inhabited

/-- Derive `ReadyCounts` from `Rollup.total.ready` and per-action counts. -/
def Rollup.ready (rollup : Rollup) : ReadyCounts := {
  nodes := rollup.total.ready
  finishNative := rollup.finishNativeReady
  createTarget := rollup.createTargetReady
}

/-- Derive the completion-state histogram from `Rollup.total`. -/
def Rollup.byCompletionState (rollup : Rollup) : Std.HashMap String Nat := Id.run do
  let mut out : Std.HashMap String Nat := {}
  if rollup.total.complete > 0 then out := out.insert "complete" rollup.total.complete
  if rollup.total.incomplete > 0 then out := out.insert "incomplete" rollup.total.incomplete
  if rollup.total.unassessed > 0 then out := out.insert "unassessed" rollup.total.unassessed
  if rollup.total.uncaptured > 0 then out := out.insert "uncaptured" rollup.total.uncaptured
  return out

/-- Compute ready actions per included entry from `Frontier.Snapshot`.
Only entries with a captured `assessment` receive native actions (carrying every
exact ready `RequirementKey` from `Frontier.Layout.Work.readyNativeActions`);
ready Lean `createTarget` actions come from
`Frontier.Layout.Work.readyLeanCreationTargets`. -/
def readyActionsByNode (entries : Array Entry) (frontier : Frontier.Snapshot) : NameMap ReadyActions := Id.run do
  let included : NameSet := entries.foldl (init := {}) fun acc entry => acc.insert entry.label
  let mut nativeByNode : NameMap (Array ReadyNativeAction) := {}
  for (requirement, realization, stage) in frontier.readyNativeActions (fun label => included.contains label) do
    let cur := nativeByNode.getD realization.node #[]
    nativeByNode := nativeByNode.insert realization.node (cur.push { requirement, realization, stage })
  let mut targetsByNode : NameMap (Array Realizations.RealizationKey) := {}
  for target in frontier.readyLeanCreationTargets (fun label => included.contains label) do
    let cur := targetsByNode.getD target.node #[]
    targetsByNode := targetsByNode.insert target.node (cur.push target)
  let mut actionsByNode : NameMap ReadyActions := {}
  for entry in entries do
    let finishNative := if entry.assessment.isSome then nativeByNode.getD entry.label #[] else #[]
    let createTargets := targetsByNode.getD entry.label #[]
    if !finishNative.isEmpty || !createTargets.isEmpty then
      actionsByNode := actionsByNode.insert entry.label { finishNative, createTargets }
  return actionsByNode

/-- Compute the single canonical progress rollup from precomputed ready actions. -/
def computeRollupWithActions (entries : Array Entry) (actionsByNode : NameMap ReadyActions) :
    Rollup := Id.run do
  let mut total : ProgressCounts := {}
  let mut finishNativeReady : Nat := 0
  let mut createTargetReady : Nat := 0
  let mut byNativeState : Std.HashMap String Nat := {}
  let mut byKind : Std.HashMap String ProgressCounts := {}
  let mut byOwner : NameMap ProgressCounts := {}
  let mut byTag : Std.HashMap String ProgressCounts := {}
  for entry in entries do
    let actions := actionsByNode.getD entry.label {}
    let cState := entry.completionState
    let nState := entry.nativeState actions
    let isReady := actions.isReady
    total := total.add cState isReady
    if actions.hasNative then finishNativeReady := finishNativeReady + 1
    if actions.hasProse then createTargetReady := createTargetReady + 1
    byNativeState := incrementNat byNativeState nState
    byKind := bumpBucket byKind (kindStringOf entry.kind) cState isReady
    if let some ownerId := entry.owner then
      byOwner := bumpNameBucket byOwner ownerId cState isReady
    for tag in entry.tags do
      byTag := bumpBucket byTag tag cState isReady
  return {
    total, finishNativeReady, createTargetReady, byNativeState,
    byKind, byOwner, byTag, actionsByNode
  }

/-- Compute the single canonical progress rollup over `(entries, frontier)`. -/
def computeRollup (entries : Array Entry) (frontier : Frontier.Snapshot) : Rollup :=
  computeRollupWithActions entries (readyActionsByNode entries frontier)

/-- Known tags, canonical owner IDs (with optional display names), and canonical
group IDs (with optional titles) used to resolve query filters once per query
and reject unknown or ambiguous aliases. -/
structure KnownCatalog where
  tags : Std.HashSet String := {}
  ownerIds : NameMap (Option String) := {}
  groupIds : NameMap (Option String) := {}
deriving Inhabited

private def insertNamedId (map : NameMap (Option String)) (id : Name) (alias? : Option String) :
    NameMap (Option String) :=
  let cleaned := alias?.bind fun s =>
    let trimmed := s.trimAscii.toString
    if trimmed.isEmpty then none else some trimmed
  match map.get? id with
  | some (some existing) => map.insert id (some existing)
  | _ => map.insert id cleaned

def KnownCatalog.ofEntries (entries : Array Entry)
    (declaredTags : Array Data.TagDeclaration := #[])
    (extraOwners : Array (Name × Option String) := #[])
    (extraGroups : Array (Name × Option String) := #[]) : KnownCatalog := Id.run do
  let mut tags : Std.HashSet String := {}
  let mut ownerIds : NameMap (Option String) := {}
  let mut groupIds : NameMap (Option String) := {}
  for tagDecl in declaredTags do
    tags := tags.insert tagDecl.id
  for (id, display?) in extraOwners do
    ownerIds := insertNamedId ownerIds id display?
  for (id, title?) in extraGroups do
    groupIds := insertNamedId groupIds id title?
  for entry in entries do
    if let some id := entry.owner then
      ownerIds := insertNamedId ownerIds id entry.ownerDisplayName
    if let some id := entry.parent then
      groupIds := insertNamedId groupIds id entry.parentTitle
  return { tags, ownerIds, groupIds }

/-- Resolve a user-supplied owner or group selector once per query:
1. Exact canonical ID match (`Data.Label.publicString id == raw || id.toString == raw`).
2. Otherwise, display-name / title alias match only when it identifies exactly one ID.
3. Unknown or ambiguous aliases fail with an explicit diagnostic. -/
private def resolveNamedId (kindLabel : String) (ids : NameMap (Option String))
    (raw context : String) (missingMessage? : Option String := none) : Except String Name := Id.run do
  let mut exactMatches : Array Name := #[]
  for (id, _) in ids.toArray do
    if Data.Label.publicString id == raw || id.toString == raw then
      exactMatches := exactMatches.push id
  if let some exact := exactMatches[0]? then
    if exactMatches.size == 1 then
      return .ok exact
    let sorted := (exactMatches.map Data.Label.publicString).qsort (· < ·)
    return .error s!"Ambiguous Blueprint {kindLabel} '{raw}' in {context}; matches {String.intercalate ", " sorted.toList}"
  let mut aliasMatches : Array Name := #[]
  for (id, alias?) in ids.toArray do
    if alias? == some raw then
      aliasMatches := aliasMatches.push id
  match aliasMatches.toList with
  | [id] => return .ok id
  | [] =>
    let msg := missingMessage?.getD s!"Unknown Blueprint {kindLabel} '{raw}' in {context}"
    return .error msg
  | _ =>
    let sorted := (aliasMatches.map Data.Label.publicString).qsort (· < ·)
    return .error s!"Ambiguous Blueprint {kindLabel} '{raw}' in {context}; matches {String.intercalate ", " sorted.toList}. Use the canonical {kindLabel} id instead."

def KnownCatalog.resolveOwner (catalog : KnownCatalog) (raw context : String)
    (siteOnlyOwners : Bool := false) : Except String Name :=
  let missing? :=
    if siteOnlyOwners then
      some s!"No entry in this site has Blueprint owner '{raw}' in {context}"
    else none
  resolveNamedId "owner" catalog.ownerIds raw context (missingMessage? := missing?)

def KnownCatalog.resolveGroup (catalog : KnownCatalog) (raw context : String) : Except String Name :=
  resolveNamedId "group" catalog.groupIds raw context

/-- Resolve a `NodeFilter` once against `catalog`, normalizing and validating
tags against declared `:::tag` entries and resolving owner/group names to
canonical IDs. When `siteOnlyOwners := true` (manifest-backed CLI queries
without a separate project author table), missing owners report that no site
entry carries that owner. -/
def NodeFilter.resolve (filter : NodeFilter) (catalog : KnownCatalog) (context : String)
    (siteOnlyOwners : Bool := false) :
    Except String ResolvedNodeFilter := do
  let mut tags : Array String := #[]
  for raw in filter.tags do
    let tag := DirectiveArgParsing.normalizeTag raw
    unless catalog.tags.contains tag do
      throw s!"Unknown Blueprint tag '{raw}' in {context}"
    unless tags.contains tag do
      tags := tags.push tag
  let mut excludeTags : Array String := #[]
  for raw in filter.excludeTags do
    let tag := DirectiveArgParsing.normalizeTag raw
    unless catalog.tags.contains tag do
      throw s!"Unknown Blueprint tag '{raw}' in {context}"
    unless excludeTags.contains tag do
      excludeTags := excludeTags.push tag
  let ownerId? ← match filter.owner? with
    | some raw => some <$> catalog.resolveOwner raw context (siteOnlyOwners := siteOnlyOwners)
    | none => pure none
  let groupId? ← match filter.group? with
    | some raw => some <$> catalog.resolveGroup raw context
    | none => pure none
  return {
    completionState? := filter.completionState?
    nativeState? := filter.nativeState?
    ownerId?
    groupId?
    tags
    excludeTags
    kind? := filter.kind?
    readyOnly := filter.readyOnly
    actionKind? := filter.actionKind?
  }

/-- In-memory per-site progress index derived from traversal state at render time. -/
structure SiteIndex where
  frontier : Frontier.Snapshot := default
  siteEntries : Array Entry := #[]
  outsideSiteEntries : Array Entry := #[]
  actionsByNode : NameMap ReadyActions := {}
  catalog : KnownCatalog := {}
deriving Inhabited

def SiteIndex.build (siteEntries outsideSiteEntries : Array Entry)
    (frontier : Frontier.Snapshot)
    (declaredTags : Array Data.TagDeclaration := #[])
    (extraOwners : Array (Name × Option String) := #[])
    (extraGroups : Array (Name × Option String) := #[]) : SiteIndex :=
  let allEntries := siteEntries ++ outsideSiteEntries
  let actionsByNode := readyActionsByNode allEntries frontier
  let catalog := KnownCatalog.ofEntries allEntries declaredTags extraOwners extraGroups
  { frontier, siteEntries, outsideSiteEntries, actionsByNode, catalog }

def SiteIndex.matchingEntries (index : SiteIndex) (filter : ResolvedNodeFilter) :
    Array Entry × Array Entry :=
  let keep (entry : Entry) := entry.matches (index.actionsByNode.getD entry.label {}) filter
  (index.siteEntries.filter keep, index.outsideSiteEntries.filter keep)

end Informal.Progress
