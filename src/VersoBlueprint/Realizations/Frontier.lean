/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Realizations.Policy

namespace Informal.Frontier

open Lean Realizations Translations Validation

inductive EdgePurpose where
  | citation
  | validation
  deriving Inhabited, Repr, BEq, ToJson, FromJson

structure Resolution where
  requirements : Array RequirementKey := #[]
  diagnostic : Option Diagnostic := none
  deriving Inhabited, Repr, ToJson, FromJson

/-- Status of this citation at the exact destination of a policy target. -/
structure CitationCheck where
  target : RealizationKey
  destination : RealizationBase
  status : Status
  /-- Exact destination roles whose contracts have yet to complete. -/
  outstanding : Array RealizationKey := #[]
  deriving Inhabited, Repr, BEq, Ord, ToJson, FromJson

/-- An authored incidence with its exact captured resolution. A failed
selection can still carry individually identified prerequisite contracts. -/
structure UseEdge where
  source : RealizationKey
  authoredSelector : AuthoredTarget
  selectedTargets : Array RealizationKey
  edgePurpose : EdgePurpose
  resolutionOutcome : Resolution
  origin : Data.UseOrigin
  intent : Data.UseIntent
  defaultVisible : Bool
  ordinaryNative : Bool := false
  citationChecks : Array CitationCheck := #[]
  deriving Inhabited, Repr, ToJson, FromJson

inductive Action where
  | createTarget (target : RealizationKey)
  | finishNative (requirement : RequirementKey)
  | reviewCorrespondence (translation : TranslationKey) (requirement : RequirementKey)
  deriving Inhabited, Repr, BEq, Ord, DecidableEq, Hashable, ToJson, FromJson

/-- Exact anchors keep actions reachable even for helpers without rendered rows. -/
structure ActionRow where
  action : Action
  anchors : Array RealizationKey
  deriving Inhabited, Repr, BEq, Ord, ToJson, FromJson

/-- Compact evidence for a selected unfinished judgment. Preserve exact blockers
without copying source text or diagnostic provenance into the frontier. -/
structure Reasons where
  codes : Array String := #[]
  blockedBy : Array RequirementKey := #[]
  deriving Inhabited, Repr, ToJson, FromJson

structure OpenResult extends Reasons where
  status : Status
  deriving Inhabited, Repr, ToJson, FromJson

structure OpenRealization extends OpenResult where
  key : RealizationKey
  deriving Inhabited, Repr, ToJson, FromJson

structure Delivery where
  target : RealizationBase
  slot : ObligationSlot
  deriving Inhabited, Repr, ToJson, FromJson

/-- A proves relation selects the whole translation. Other relations may
select two independent judgments, with a shared optional policy owner. -/
structure OpenRelation where
  delivery? : Option Delivery := none
  translation? : Option OpenResult := none
  coverage? : Option OpenResult := none
  correspondence? : Option OpenResult := none
  deriving Inhabited, Repr, ToJson, FromJson

structure RequirementRow where
  key : RequirementKey
  prerequisites : Array RequirementKey
  status : Status
  /-- Present only when this requirement itself counts as unfinished work. -/
  openReasons? : Option Reasons := none
  /-- Whether this requirement is an ordinary native declaration check. -/
  ordinaryNative : Bool := false
  deriving Inhabited, Repr, ToJson, FromJson

/-- Semantic relation endpoints needed by the walk, including off-site links. -/
structure RelationIncidence where
  key : TranslationKey
  kind : TranslationKind
  source : Array RealizationKey
  target : Array RealizationKey
  standing : Standing := .unassessed
  openRequests? : Option OpenRelation := none
  deriving Inhabited, Repr, ToJson, FromJson

/-- A source or provider diagnostic associated with an admitted concept, a
site-level policy/check (`node == .anonymous, document == none`), or an
unattached source document (`node == .anonymous, document == some doc`). -/
structure NodeDiagnostic where
  node : Name
  document : Option DocumentKey := none
  diagnostic : Diagnostic
  deriving Inhabited, Repr, BEq, Ord, ToJson, FromJson

/-- The project-wide incidence and requirement graph. Rendered realization and
relation results live on the existing per-node display rows. -/
structure Snapshot where
  uses : Array UseEdge := #[]
  requirements : Array RequirementRow := #[]
  relations : Array RelationIncidence := #[]
  actions : Array ActionRow := #[]
  sourceDiagnostics : Array NodeDiagnostic := #[]
  openRealizations? : Option (Array OpenRealization) := none
  deriving Inhabited, Repr, ToJson, FromJson

/-- Actionable native stages in priority order. -/
def actionableStages : Array String := #["statement", "implementation", "proof"]

/-- Project the highest-priority ready native contract for each concept. -/
def Snapshot.actionableStageMap (snapshot : Snapshot) : NameMap String := Id.run do
  let mut stages : NameMap String := {}
  for row in snapshot.actions do
    let .finishNative key := row.action | continue
    let .declaration realization _ := key.subject | continue
    let rank := match key.name with
      | `statement => 0
      | `implementation => 1
      | `proof => 2
      | _ => actionableStages.size
    let some stage := actionableStages[rank]? | continue
    let currentRank := (stages.get? realization.node).bind fun current =>
      actionableStages.findIdx? (· == current)
    if rank < currentRank.getD actionableStages.size then
      stages := stages.insert realization.node stage
  return stages

/-- Require exactly one native action for each pending ordinary declaration check,
including off-site checks. Each action needs its realization anchor and an
acyclic, completed prerequisite closure. -/
def Snapshot.validateNativeActions (snapshot : Snapshot) : Except String Unit := do
  let nativeRealization (key : RequirementKey) : Except String RealizationKey := do
    let .declaration realization _ := key.subject
      | throw s!"finishNative action must name a declaration requirement: {(toJson key).compress}"
    unless realization.role == key.name && actionableStages.contains key.name.toString do
      throw s!"finishNative action must match its declaration's native role: {(toJson key).compress}"
    return realization
  let mut requirements : Std.HashMap RequirementKey RequirementRow := {}
  for row in snapshot.requirements do
    if requirements.contains row.key then
      throw s!"duplicate frontier requirement {(toJson row.key).compress}"
    requirements := requirements.insert row.key row
  let rec verifyCompleteChain (fuel : Nat) (marks : Std.HashMap RequirementKey Bool)
      (key : RequirementKey) : Except String (Std.HashMap RequirementKey Bool) := do
    match marks[key]? with
    | some true => return marks
    | some false =>
      throw s!"finishNative action prerequisite cycle through {(toJson key).compress}"
    | none =>
      let some req := requirements[key]?
        | throw s!"finishNative action requires completed prerequisite {(toJson key).compress}"
      unless req.status == .complete do
        throw s!"finishNative action requires completed prerequisite {(toJson key).compress}"
      match fuel with
      | 0 => throw s!"finishNative action prerequisite cycle through {(toJson key).compress}"
      | fuel + 1 =>
        let mut marks := marks.insert key false
        for prereq in req.prerequisites do
          marks ← verifyCompleteChain fuel marks prereq
        return marks.insert key true
  let mut seenNative : Std.HashSet RequirementKey := {}
  let mut marks : Std.HashMap RequirementKey Bool := {}
  for row in snapshot.actions do
    let .finishNative key := row.action | continue
    if seenNative.contains key then
      throw s!"duplicate finishNative action for requirement: {(toJson key).compress}"
    let realization ← nativeRealization key
    unless row.anchors.contains realization do
      throw s!"finishNative action lacks its declaration's realization anchor: {(toJson key).compress}"
    let some req := requirements[key]?.filter (fun req => req.status == .pending && req.ordinaryNative)
      | throw s!"finishNative action requires an existing pending requirement for an ordinary native declaration: {(toJson key).compress}"
    marks := marks.insert key false
    for prereq in req.prerequisites do
      marks ← verifyCompleteChain requirements.size marks prereq
    marks := marks.erase key
    seenNative := seenNative.insert key
  for row in snapshot.requirements do
    if row.ordinaryNative && row.status == .pending && !seenNative.contains row.key then
      discard <| nativeRealization row.key
      throw s!"missing finishNative action for pending ordinary requirement: {(toJson row.key).compress}"

/-- The CLI joins these identities after decoding the manifest. Reject names
whose display encoding would redirect the join to another typed identity. -/
def publicKeyIssues (registry : Registry) (documents : Array DocumentKey := #[])
    (provenance : Array Provenance := #[]) : Array Diagnostic := Id.run do
  let check {α : Type} [ToJson α] [FromJson α] [BEq α] (key : α) : Option Diagnostic :=
    let json := toJson key
    if (fromJson? (α := α) json).toOption == some key then none
    else some {
      code := DiagnosticCode.unsupportedPublicFrontierKey, subject := json.compress
      message := "A frontier identity must round-trip through JSON" }
  let requirementKeys := Std.HashSet.ofArray
    (registry.contributions.retiredBlockers.map (·.retired) ++ registry.requirements.flatMap fun req =>
      (registry.resultForRequirement req.key).blockedBy.push req.key)
  return canonical (registry.translations.filterMap (check ·.key) ++
    requirementKeys.toArray.filterMap check ++
    registry.realizations.filterMap (fun model => model.context.system.bind check) ++
    registry.documents.flatMap (fun doc => (check doc.key).toArray ++ (check doc.format).toArray) ++
    documents.filterMap check ++ (canonical provenance).filterMap check)

private def creationTargets (r : Registry) (relation : Translation)
    (obligation : Policies.Obligation) : Array RealizationKey := Id.run do
  let some coverage := r.coverageResult relation.key | return #[]
  unless coverage.status == .blocked && coverage.blockedBy.isEmpty do return #[]
  let available (endpoint : Endpoint) :=
    let subject := Subject.realization endpoint.realization
    (r.contentAvailabilityFor subject).any (fun c => !c.unmaterialized && c.sourceIssues.isEmpty) &&
      !([Standing.missing, .stub].contains (r.standingFor subject))
  unless relation.source.all available do return #[]
  let mut missing := #[]
  for endpoint in relation.target do
    let key := endpoint.realization
    let stood := r.standingFor (.realization key)
    if stood == .missing || stood == .stub then
      if endpoint.role != .semantic || key.base != obligation.target ||
          !(r.realization? key).all (·.isPlanned) then return #[]
      missing := missing.push key
    else
      unless available endpoint do return #[]
      if endpoint.role == .semantic then
        match obligation.kind with
        | .formalization =>
          unless (r.realization? key).any (·.context.system.isSome) &&
              (r.resultFor (.realization key)).complete do return #[]
        | .informalization =>
          unless (r.realization? key).any (fun model => proseDeliveryReady model r.document? r.object?) do
            return #[]
  if (r.correspondenceResult relation.key).isNone &&
      relation.required.any (fun key => !(r.resultForRequirement key).complete) then return #[]
  return missing

private def citationCheck (r : Registry) (roles : Policies.DestinationRoleFlags)
    (edge : UseEdge) (target : RealizationKey) (destination : RealizationBase) : CitationCheck :=
  let sameOrigin := match edge.authoredSelector with
    | .bare .. => true
    | .exact key => key.origin == edge.source.origin
    | .reachedBase base _ => base.origin == edge.source.origin
  let onsite := sameOrigin && edge.selectedTargets.any fun key =>
    key.origin == edge.source.origin && (r.realization? key).any (! ·.isPlanned)
  let roles := #[`statement] ++ (if roles.implementation then #[`implementation] else #[]) ++
    (if roles.proof && edge.authoredSelector.demand == .complete then #[`proof] else #[])
  let keys := roles.map destination.keyFor
  let outstanding := canonical (keys.filter fun key => !(r.resultFor (.realization key)).complete)
  let status :=
    if outstanding.isEmpty then .complete
    else if onsite || keys.any (fun key =>
      (r.realization? key).any (! ·.isPlanned) && (r.resultFor (.realization key)).status != .unassessed) then .pending
    else .unassessed
  { target, destination, status, outstanding }

/-- Compute readiness once from admitted facts. Traversal and query code only
follow exact keys and present these decisions. -/
def capture (r : Registry) (uses : Array UseEdge) (ordinary : Std.HashSet RequirementKey)
    (owners : Std.HashMap TranslationKey Policies.Obligation)
    (roles : Policies.DestinationRoles)
    (sourceDiagnostics : Array NodeDiagnostic := #[]) : Snapshot := Id.run do
  let bySource := (uses.mapIdx (fun i edge => (i, edge))).foldl
    (init := ({} : Std.HashMap RealizationKey (Array (Nat × UseEdge)))) fun out (i, edge) =>
      if edge.edgePurpose == .citation then
        out.alter edge.source fun found => some ((found.getD #[]).push (i, edge))
      else out
  let mut uses := uses
  let mut actions := #[]
  let mut policyTargets : Std.HashSet RealizationKey := {}
  let mut requirements := #[]
  for req in r.requirements do
    let result := r.resultForRequirement req.key
    let ordinaryNative := ordinary.contains req.key
    requirements := requirements.push {
      key := req.key, prerequisites := req.prerequisites, status := result.status, ordinaryNative }
    if let .declaration key _ := req.key.subject then
      -- A pending native contract has an available provider and every direct
      -- prerequisite is closure-complete. Otherwise the Registry returns blocked.
      if ordinaryNative && result.status == .pending then
        actions := actions.push { action := .finishNative req.key, anchors := #[key] }
    if let some owner := req.key.subject.translation? then
      if let some relation := r.translation? owner then
        if [Standing.awaitingReview, .reviewOutOfDate].contains (r.reviewStandingFor req.key) then
          let anchors := (relation.source ++ relation.target).filterMap fun endpoint =>
            if endpoint.role == .semantic then some endpoint.realization else none
          actions := actions.push { action := .reviewCorrespondence owner req.key, anchors }
  let demands := r.proofTargets.filterMap fun request => do
    guard ((r.resultForRequirement request).status == .pending)
    request.subject.realization?
  for (owner, obligation) in owners.toArray do
    let some relation := r.translation? owner | continue
    if !demands.isEmpty then
      for endpoint in relation.target do
        if endpoint.role == .semantic then policyTargets := policyTargets.insert endpoint.realization
    let sources := match obligation.slot with
      | .statement => #[obligation.source]
      | .proof | .proofCoverage => canonical #[obligation.source, obligation.source.base.keyFor `statement]
    let edges := sources.flatMap fun source => bySource[source]?.getD #[]
    for target in creationTargets r relation obligation do
      let mut ready := true
      for (i, edge) in edges do
        let destination := { obligation.target with node := edge.authoredSelector.node }
        let check := citationCheck r (roles.get destination) edge target destination
        uses := uses.modify i fun use => { use with citationChecks := use.citationChecks.push check }
        ready := ready && check.status == .complete
      if ready then
        actions := actions.push { action := .createTarget target, anchors := #[obligation.source] }
  -- Preserve the policy's existing citation and prerequisite gates when
  -- it already owns this target. Otherwise the goal itself requests work.
  for target in demands do
    unless policyTargets.contains target do
      actions := actions.push { action := .createTarget target, anchors := #[target] }
  let semantic (endpoints : Array Endpoint) := endpoints.filterMap fun endpoint =>
    if endpoint.role == .semantic then some endpoint.realization else none
  let relations := r.translations.map fun relation => {
    key := relation.key, kind := relation.kind
    source := semantic relation.source, target := semantic relation.target
    standing := r.standingFor (.translation relation.key) : RelationIncidence }
  return {
    relations
    uses := uses.map fun use => { use with citationChecks := canonical use.citationChecks }
    requirements, actions := canonical actions
    sourceDiagnostics := canonical sourceDiagnostics }

end Informal.Frontier
