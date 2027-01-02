/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Realizations.Records

public section

namespace Informal.Frontier

open Lean Realizations Translations Validation

/-- Actionable native stages in priority order. -/
def actionableStages : Array String := #["statement", "implementation", "proof"]

/-- Only ordinary native checks can offer a declaration action. A pending
check has an available provider and closure-complete prerequisites. -/
def nativeActions (registry : Registry) (ordinary : Std.HashSet RequirementKey) : Array ActionRow := Id.run do
  let mut actions := #[]
  for key in ordinary do
    let .declaration model _ := key.subject | continue
    if (registry.resultForRequirement key).status == .pending then
      actions := actions.push { action := .finishNative key, anchors := #[model] }
  return actions

/-- Project the highest-priority ready native contract for each concept. -/
def stagesForActions (actions : Array ActionRow) : NameMap String := Id.run do
  let mut stages : NameMap String := {}
  for row in actions do
    let .finishNative key := row.action | continue
    let .named (.declaration realization _) name := key | continue
    let rank := match name with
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

def Layout.Work.actionableStageMap (snapshot : Layout.Work α) : NameMap String :=
  stagesForActions snapshot.actions

/-- Ready native declaration contract actions in canonical action order.
Returns each ready `(requirement, realization, stage)` without collapsing
multiple actionable requirements on the same node. -/
def Layout.Work.readyNativeActions (snapshot : Layout.Work α)
    (includeNode : Name → Bool := fun _ => true) :
    Array (RequirementKey × RealizationKey × String) :=
  snapshot.actions.filterMap fun row => do
    let .finishNative key := row.action | none
    let .named (.declaration realization _) name := key | none
    let stage := name.toString
    guard (actionableStages.contains stage && includeNode realization.node)
    return (key, realization, stage)

/-- Ready Lean formalization creation targets in canonical order.
Shared by site census, `prose-backlog`, `work-queue`, and progress rollups. -/
def Layout.Work.readyLeanCreationTargets (snapshot : Layout.Work α)
    (includeNode : Name → Bool := fun _ => true) : Array RealizationKey :=
  canonical <| snapshot.actions.filterMap fun row => do
    let .createTarget target := row.action | none
    guard (target.format == `lean && includeNode target.node)
    return target

/-- Join actions to pending ordinary declaration rows and their exact anchors,
including off-site rows. The registry has already evaluated prerequisite closure
when assigning each status. -/
def Layout.Work.validateNativeActions (snapshot : Frontier.Work) : Except String Unit := do
  let nativeRealization (key : RequirementKey) : Except String RealizationKey := do
    let .named (.declaration realization _) name := key
      | throw s!"finishNative action must name a declaration requirement: {(toJson key).compress}"
    unless realization.role == name && actionableStages.contains name.toString do
      throw s!"finishNative action must match its declaration's native role: {(toJson key).compress}"
    return realization
  let indices ← snapshot.requirementIndices
  let requirement? (key : RequirementKey) := indices[key]?.bind fun i => snapshot.requirements[i]?
  let mut seenNative : Std.HashSet RequirementKey := {}
  for row in snapshot.actions do
    let .finishNative key := row.action | continue
    if seenNative.contains key then
      throw s!"duplicate finishNative action for requirement: {(toJson key).compress}"
    let realization ← nativeRealization key
    unless row.anchors.contains realization do
      throw s!"finishNative action lacks its declaration's realization anchor: {(toJson key).compress}"
    let some req := (requirement? key).filter (fun req => req.status == .pending && req.ordinaryNative)
      | throw s!"finishNative action requires an existing pending requirement for an ordinary native declaration: {(toJson key).compress}"
    for prereq in req.prerequisites do
      unless (requirement? prereq).any (·.status == .complete) do
        throw s!"finishNative action requires completed prerequisite {(toJson prereq).compress}"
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
    registry.claims.filterMap (check ·.key) ++ requirementKeys.toArray.filterMap check ++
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

private def citationCheck (r : Registry) (destinations : Policies.DestinationRoles)
    (edge : UseEdge) (target : RealizationKey) : CitationCheck :=
  let destination := edge.citationDestination target
  let roles := destinations.get destination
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
  { target, status, outstanding }

/-- Compute readiness once from admitted facts. Traversal and query code only
follow exact keys and present these decisions. -/
def capture (r : Registry) (uses : Array UseEdge) (ordinary : Std.HashSet RequirementKey)
    (policyOverrides : Std.HashMap TranslationKey Policies.Obligation)
    (roles : Policies.DestinationRoles)
    (sourceDiagnostics : Array NodeDiagnostic := #[])
    (specifications : Std.HashMap RealizationKey (Array Name) := {}) :
    Work × Array RealizationDocuments.Payload := Id.run do
  let (data, payloads) := records r specifications policyOverrides
  let bySource := (uses.mapIdx (fun i edge => (i, edge))).foldl
    (init := ({} : Std.HashMap RealizationKey (Array (Nat × UseEdge)))) fun out (i, edge) =>
      if edge.edgePurpose == .citation then
        out.alter edge.source fun found => some ((found.getD #[]).push (i, edge))
      else out
  let mut uses := uses
  let mut actions := nativeActions r ordinary
  let mut policyTargets : Std.HashSet RealizationKey := {}
  let mut requirements := #[]
  for req in data.requirements do
    let ordinaryNative := ordinary.contains req.key
    requirements := requirements.push { req with ordinaryNative }
    if let some owner := req.key.subject.translation? then
      if let some relation := r.translation? owner then
        if [Standing.awaitingReview, .reviewOutOfDate].contains (r.reviewStandingFor req.key) then
          let anchors := semanticKeys (relation.source ++ relation.target)
          actions := actions.push { action := .reviewCorrespondence req.key, anchors }
  let demands := r.proofTargets.filterMap fun request => do
    guard ((r.resultForRequirement request).status == .pending)
    request.subject.realization?
  for relation in r.translations do
    let some obligation := Policies.obligation? policyOverrides relation.key | continue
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
        let check := citationCheck r roles edge target
        uses := uses.modify i fun use => { use with citationChecks := use.citationChecks.push check }
        ready := ready && check.status == .complete
      if ready then
        actions := actions.push { action := .createTarget target, anchors := #[obligation.source] }
  -- Preserve the policy's existing citation and prerequisite gates when
  -- it already owns this target. Otherwise the goal itself requests work.
  for target in demands do
    unless policyTargets.contains target do
      actions := actions.push { action := .createTarget target, anchors := #[target] }
  return ({ data with
    uses := uses.map fun use => { use with citationChecks := canonical use.citationChecks }
    requirements, actions := canonical actions
    sourceDiagnostics := canonical sourceDiagnostics }, payloads)

end Informal.Frontier
