/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintGraph.Shared

namespace Verso.VersoBlueprintTests.BlueprintGraph.Basics

open Lean
open Informal
open Informal.Data
open Informal.Environment
open Informal.Graph
open Informal.Realizations
open Verso.VersoBlueprintTests.BlueprintGraph.Shared

theorem statusAdmittedHelper : True := by
  sorry

theorem statusConsumer : True := statusAdmittedHelper

theorem statusUsesProofInType : statusAdmittedHelper = True.intro := Eq.refl True.intro

def statusSpec : Prop := by sorry

theorem statusAdmitted (_h : statusSpec) : True := by sorry

theorem statusComposed (h : statusSpec) : True := statusAdmitted h

/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let env ← getEnv
    let some admitted := env.find? `Verso.VersoBlueprintTests.BlueprintGraph.Basics.statusAdmitted
      | return false
    let some composed := env.find? `Verso.VersoBlueprintTests.BlueprintGraph.Basics.statusComposed
      | return false
    let admittedStatus ← analyzeDeclaration admitted.name
    let composedStatus ← analyzeDeclaration composed.name
    let statementDependency : SorryInfo := { location := .statement, origin := .dependency }
    let proofDirect : SorryInfo := { location := .proof, origin := .direct }
    let proofDependency : SorryInfo := { location := .proof, origin := .dependency }
    return admittedStatus == .incomplete { knownSorry := #[statementDependency, proofDirect] } &&
      composedStatus == .incomplete { knownSorry := #[statementDependency, proofDependency] }

def statusGap : Type := by sorry

structure StatusRecord where
  payload : statusGap

structure StatusCompleteRecord where
  payload : Nat

structure StatusDirectRecord where
  payload : (by sorry : Type)

theorem statusDirectTypeOnly (_h : (by sorry : Prop)) : True := True.intro

/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let some info := (← getEnv).find? `Verso.VersoBlueprintTests.BlueprintGraph.Basics.StatusDirectRecord
      | return false
    let status ← analyzeDeclaration info.name
    let some theoremInfo := (← getEnv).find? `Verso.VersoBlueprintTests.BlueprintGraph.Basics.statusDirectTypeOnly
      | return false
    let typeOnly ← analyzeDeclaration theoremInfo.name
    return status == .incomplete { knownSorry := #[{ location := .statement }] } && typeOnly == status

/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let env ← getEnv
    let some record := env.find? `Verso.VersoBlueprintTests.BlueprintGraph.Basics.StatusRecord
      | return false
    let some complete := env.find? `Verso.VersoBlueprintTests.BlueprintGraph.Basics.StatusCompleteRecord
      | return false
    let recordAxioms ← collectAxioms record.name
    let recordStatus ← analyzeDeclaration record.name
    let completeStatus ← analyzeDeclaration complete.name
    let assessment : Realizations.NodeAssessment := {
      hasNativeDeclarations := true
      hasNativeBodyRequirement := true
      nativeStatementComplete := false
      nativeBodyComplete := false
      statementDependenciesComplete := false
      proofDependenciesComplete := false
    }
    let (statement, proof) := Graph.statusesForAssessment assessment
    return recordAxioms.contains ``sorryAx &&
      recordStatus.hasTypeGap && recordStatus.dependsOnSorry &&
      !recordStatus.containsExplicitSorry && statement == .blocked && proof == .none &&
      completeStatus.isProved

/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let env ← getEnv
    let some helper := env.find? `Verso.VersoBlueprintTests.BlueprintGraph.Basics.statusAdmittedHelper
      | return false
    let some consumer := env.find? `Verso.VersoBlueprintTests.BlueprintGraph.Basics.statusConsumer
      | return false
    let helperStatus ← analyzeDeclaration helper.name
    let consumerStatus ← analyzeDeclaration consumer.name
    let some axiomInfo := env.find? `Verso.VersoBlueprintTests.BlueprintGraph.Shared.external_axiom_decl
      | return false
    let hiddenHelper : ConstantInfo := .axiomInfo {
      name := helper.name, levelParams := helper.levelParams, type := helper.type, isUnsafe := false }
    let unknown : ConstantInfo := .axiomInfo {
      name := `unknownBodyAccessDeclaration, levelParams := [], type := axiomInfo.type, isUnsafe := false }
    let accessCases :=
      (match ConstantInfo.blueprintBodyAccess env consumer with
        | .available _ => true
        | _ => false) &&
      (match ConstantInfo.blueprintBodyAccess env axiomInfo with
        | .absent => true
        | _ => false) &&
      (match ConstantInfo.blueprintBodyAccess env hiddenHelper with
        | .unavailable => true
        | _ => false) &&
      (match ConstantInfo.blueprintBodyAccess env unknown with
        | .unavailable => true
        | _ => false)
    return accessCases && helperStatus.containsExplicitSorry &&
      consumerStatus.dependsOnSorry &&
      !consumerStatus.containsExplicitSorry &&
      consumerStatus.sorryRefCounts == (0, 0) && !consumerStatus.isProved

/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let env ← getEnv
    let some axiomInfo := env.find? `Verso.VersoBlueprintTests.BlueprintGraph.Shared.external_axiom_decl
      | return false
    let some defInfo := env.find? `Verso.VersoBlueprintTests.BlueprintGraph.Shared.external_def_decl
      | return false
    let axiomStatus ← analyzeDeclaration axiomInfo.name
    let defStatus ← analyzeDeclaration defInfo.name
    pure (
      axiomStatus == .axiomLike &&
      defStatus == .proved
    )

/-- info: true -/
#guard_msgs in
#eval
  let status : Data.ProvedStatus :=
    .incomplete { knownSorry := #[{ location := .statement, refs? := some 2 }, { location := .proof, refs? := some 3 }] }
  Data.NodeKind.definition.isTheoremLike = false &&
  Data.NodeKind.proposition.isTheoremLike &&
  Data.NodeKind.theorem.isTheoremLike &&
  status.sorryLocationText = "in statement and proof" &&
  status.statusLabel = "contains sorry" &&
  status.sorryRefCounts = (2, 3) &&
  status.mergeConservative .proved == status &&
  Data.ProvedStatus.mergeConservative .proved status == status

/-- info: true -/
#guard_msgs in
#eval
  let sorryStatus : Data.ProvedStatus :=
    .incomplete { knownSorry := #[{ location := .proof, refs? := some 1 }] }
  let inheritedStatus : Data.ProvedStatus :=
    .incomplete { knownSorry := #[{ location := .proof, origin := .dependency }] }
  let sorryView := sorryStatus.presentation
  let inheritedView := inheritedStatus.presentation
  let missingView := Data.ProvedStatus.proved.presentation (present := false)
  let axiomView := Data.ProvedStatus.axiomLike.presentation
  sorryView.summaryText == "sorry in proof" &&
    inheritedStatus.statusLabel == "depends on sorry" &&
    inheritedView.summaryText == "depends on sorry in proof" &&
    inheritedView.externalHeaderText == "depends on sorry" &&
    sorryView.externalPanelText == "contains sorry in proof" &&
    sorryView.externalHeaderText == "contains sorry" &&
    sorryView.codeDeclClass == "bp_code_decl_status_warning" &&
    sorryView.externalDeclClass == "bp_external_decl_sorry" &&
    missingView.summaryText == "missing declaration" &&
    missingView.externalHeaderText == "missing" &&
    missingView.codeDeclClass == "bp_code_decl_status_missing" &&
    axiomView.summaryText == "axiom-like (no body)" &&
    axiomView.codeDeclClass == "bp_code_decl_status_axiom"

/-- info: true -/
#guard_msgs in
#eval
  let statementDirect : SorryInfo := { location := .statement, refs? := some 2 }
  let statementInherited : SorryInfo := { location := .statement, origin := .dependency }
  let proofDirect : SorryInfo := { location := .proof, refs? := some 3 }
  let proofInherited : SorryInfo := { location := .proof, origin := .dependency }
  let unknown : SorryInfo := { location := .unknown, origin := .unknown }
  let a : ProvedStatus := .incomplete { knownSorry := #[statementDirect, proofInherited, unknown] }
  let b : ProvedStatus := .incomplete { knownSorry := #[statementInherited, proofDirect] }
  let merged := a.mergeConservative b
  let emptyMerged := (ProvedStatus.incomplete { knownSorry := #[] }).mergeConservative
    (.incomplete { knownSorry := #[proofInherited] })
  let expected := #[statementDirect, proofInherited, unknown, statementInherited, proofDirect]
  merged == .incomplete { knownSorry := expected } &&
    merged.hasTypeGap && merged.hasProofGap && merged.hasUnlocalizedSorry &&
    merged.containsExplicitSorry && merged.dependsOnSorry &&
    merged.sorryRefCounts == (2, 3) &&
    merged.mergeConservative a == merged && merged.mergeConservative b == merged &&
    merged.mergeConservative merged == merged &&
    ((ProvedStatus.incomplete { knownSorry := #[] }).mergeConservative (.incomplete { knownSorry := #[] })).isIncomplete &&
    emptyMerged.hasUnverifiedCoverage && emptyMerged.dependsOnSorry && emptyMerged.hasProofGap &&
    emptyMerged.blocksStatementCompletion .theorem

/-- info: true -/
#guard_msgs in
#eval
  let unknown : ProvedStatus := .incomplete { knownSorry := #[{ location := .unknown, origin := .unknown }] }
  unknown.isIncomplete && !unknown.hasTypeGap && !unknown.hasProofGap &&
    !unknown.containsExplicitSorry && !unknown.dependsOnSorry &&
    unknown.statusLabel == "sorry detected" &&
    unknown.presentation.summaryText == "sorry detected location unknown" &&
    unknown.withDirectRefCounts 2 3 == unknown &&
    unknown.blocksStatementCompletion .theorem && unknown.blocksProofCompletion &&
    (match fromJson? (α := ProvedStatus) (toJson unknown) with
     | .ok roundTrip => roundTrip == unknown
     | .error _ => false)

/-- info: true -/
#guard_msgs in
#eval
  let rejects (location origin : String) :=
    match fromJson? (α := SorryInfo) (Json.mkObj [
      ("location", Json.str location), ("origin", Json.str origin)]) with
    | .error _ => true
    | .ok _ => false
  rejects "invalid" "unknown" && rejects "unknown" "invalid"

/-- info: true -/
#guard_msgs in
#eval
  let status : ProvedStatus := .incomplete { knownSorry := #[{ location := .proof, refs? := some 2 }] }
  let newer : ProvedStatus := .incomplete { knownSorry := #[{ location := .proof, refs? := some 4 }] }
  let inherited : ProvedStatus := .incomplete { knownSorry := #[{ location := .proof, origin := .dependency }] }
  (status.mergeConservative newer).sorryRefCounts == (0, 4) &&
    ((status.mergeConservative inherited).withDirectRefCounts 0 5).sorryRefCounts == (0, 5)

-- A fast positive witness is a partial inspection, never an absence certificate.
-- A clean search still closes its full graph before it can complete.
/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let blocked := `Verso.VersoBlueprintTests.BlueprintGraph.Basics.statusConsumer
    let (early, _) ← (inspectSorryDependencies #[blocked] (stopAtBlocker := true)).run {}
    let (full, _) ← (inspectSorryDependencies #[blocked]).run {}
    let clean := `Verso.VersoBlueprintTests.BlueprintGraph.Basics.StatusCompleteRecord
    let (verified, _) ← (inspectSorryDependencies #[clean] (stopAtBlocker := true)).run {}
    return early.hasSorry && !early.isComplete && full.hasSorry && !full.isComplete &&
      early.declarations.size < full.declarations.size && verified.isComplete

-- Batch certification covers each root, while mixed batches keep distinct
-- evidence and policy. A blocker in one root must not contaminate a clean root.
/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let clean := `Verso.VersoBlueprintTests.BlueprintGraph.Basics.StatusCompleteRecord
    let blocked := `Verso.VersoBlueprintTests.BlueprintGraph.Basics.statusConsumer
    let axiomName := `Verso.VersoBlueprintTests.BlueprintGraph.Shared.external_axiom_decl
    let cleanResults ← analyzeDeclarations #[clean, ``True.intro]
    let axiomResults ← analyzeDeclarations #[clean, axiomName]
    let mixed ← analyzeDeclarations #[clean, blocked, axiomName, `unknownBatchRoot]
    return cleanResults.size == 2 && cleanResults.all (·.isProved) &&
      axiomResults.size == 2 && axiomResults[0]!.isProved && axiomResults[1]!.isAxiomLike &&
      mixed.size == 4 && mixed[0]!.isProved && mixed[1]!.dependsOnSorry &&
      mixed[2]!.isAxiomLike && mixed[3]!.isUnverified &&
      (← analyzeDeclarations #[]).isEmpty

-- This union crosses the recursor's back-links. Count actual inspections and
-- visits before and after per-root checks and an expectation on a covered member.
/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let roots := #[``StatusCompleteRecord, ``StatusCompleteRecord.rec, ``StatusCompleteRecord.rec]
    let (union, _) ← (inspectSorryDependencies roots).run {}
    let edgeCount := union.declarations.toList.foldl
      (fun count (_, inspected) => count + inspected.dependencies.size) 0
    let (first, _) ← (inspectSorryDependencies #[``StatusCompleteRecord]).run {}
    let (second, _) ← (inspectSorryDependencies #[``StatusCompleteRecord.rec]).run {}
    let overlapping := first.declarations.size + second.declarations.size > union.declarations.size
    for order in #[roots, roots.reverse] do
      let session ← newSorryInspectionSession
      session.prepare order
      unless (← order.mapM session.analyzeDeclaration).all (·.isProved) do return false
      unless ← session.checkDependencies #[``StatusCompleteRecord.mk] do return false
      let work ← session.work
      unless work.declarationInspections == union.declarations.size &&
          work.edgeVisits == edgeCount && work.certificateScans == 1 do return false
    return overlapping

/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let roots := #[``StatusCompleteRecord, ``StatusRecord, ``statusAdmittedHelper, ``statusUsesProofInType,
      ``external_axiom_decl, `unknownBatchRoot, ``StatusCompleteRecord]
    for order in #[roots, roots.reverse] do
      let session ← newSorryInspectionSession
      session.prepare order
      unless (← order.mapM session.analyzeDeclaration) == (← order.mapM analyzeDeclaration) do
        return false
      let statementOnly ← session.analyzeDeclaration ``statusUsesProofInType
      unless statementOnly.hasTypeGap && !statementOnly.hasProofGap do return false
      let work ← session.work
      discard <| order.mapM session.analyzeDeclaration
      let replay ← session.work
      unless work.certificateScans > 1 && work.certificateScans == replay.certificateScans &&
          work.edgeVisits == replay.edgeVisits && work.declarationInspections == replay.declarationInspections do
        return false
    return true

-- An interrupted preparation publishes no inspections or coverage. A session
-- also refuses a different environment, even when its selected name still exists.
/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let session ← newSorryInspectionSession
    let token ← IO.CancelToken.new
    token.set
    let context : Core.Context ← read
    let state : Core.State ← get
    let attempted ← liftM <| ((session.prepare #[``StatusCompleteRecord]).run'
      { context with cancelTk? := some token } state).toBaseIO
    let interrupted := match attempted with
      | .error exception => exception.isInterrupt
      | .ok _ => false
    let started ← IO.getNumHeartbeats
    let attempted ← liftM <| ((session.prepare #[``StatusCompleteRecord.rec]).run'
      { context with initHeartbeats := started, maxHeartbeats := 100 } state).toBaseIO
    let exhausted := match attempted with
      | .error exception => exception.isMaxHeartbeat
      | .ok _ => false
    let stopped ← session.work
    session.prepare #[``StatusCompleteRecord]
    let env ← getEnv
    let rejected ← withEnv (env.setMainModule `OtherInspectionEnvironment) do
      try
        discard <| session.analyzeDeclaration ``StatusCompleteRecord
        pure false
      catch _ =>
        pure true
    return interrupted && exhausted && stopped.declarationInspections == 0 && stopped.edgeVisits == 0 &&
      stopped.certificateScans == 0 && rejected &&
      (← session.analyzeDeclaration ``StatusCompleteRecord).isProved

-- Closed cycles are legitimate. Open boundaries, hidden bodies, missing roots,
-- and holes anywhere in a cycle must all prevent production completion.
/-- info: true -/
#guard_msgs in
#eval
  let a : InspectedDeclaration := { dependencies := #[`b] }
  let b : InspectedDeclaration := { dependencies := #[`a] }
  let closed : InspectedDeclarations := ({} : InspectedDeclarations).insert `a a |>.insert `b b
  let inspect (graph : InspectedDeclarations) : SorryInspection := { roots := #[`a], declarations := graph }
  let hole := closed.insert `b { b with dependencies := #[`a, ``sorryAx] }
    |>.insert ``sorryAx {}
  let hidden := closed.insert `b { b with unverified := some .bodyUnavailable }
  let unchecked := closed.insert `b { b with unverified := some .uncheckedExpression }
  let openGraph := closed.erase `b
  let absent : SorryInspection := { roots := #[`absent], declarations := closed }
  (ProvedStatus.ofInspection (inspect closed) {}).isProved &&
    #[inspect hole, inspect hidden, inspect unchecked, inspect openGraph, absent].all
      (fun inspection => !(ProvedStatus.ofInspection inspection {}).isProved) &&
    !(ProvedStatus.ofInspection (inspect closed) { knownSorry := #[{ location := .unknown }] }).isProved &&
    !(ProvedStatus.ofInspection (inspect closed) { unverified := #[{}] }).isProved

/-- info: true -/
#guard_msgs in
#eval
  let defaultStatus : ProvedStatus := default
  let empty : ProvedStatus := .incomplete {}
  let inherited : ProvedStatus := .incomplete { knownSorry := #[{ location := .proof, origin := .dependency }] }
  let mixed := empty.mergeConservative inherited
  let unassessed : NodeAssessment := {}
  let blockedProof : NodeAssessment := {
    hasNativeDeclarations := true
    hasNativeBodyRequirement := true
    nativeStatementComplete := true
    nativeBodyComplete := false
    statementDependenciesComplete := true
    proofDependenciesComplete := false
  }
  let readyProof := { blockedProof with proofDependenciesComplete := true }
  defaultStatus.isUnverified && !defaultStatus.hasKnownSorry &&
    empty.sorryRefCounts == (0, 0) && !empty.isProved &&
    empty.blocksStatementCompletion .theorem && empty.blocksProofCompletion &&
    mixed.hasKnownSorry && mixed.hasUnverifiedCoverage &&
    mixed.mergeConservative .proved == mixed &&
    Graph.statusesForAssessment unassessed == (.unassessed, .unassessed) &&
    Graph.actionableStageForAssessment? blockedProof == none &&
    Graph.actionableStageForAssessment? readyProof == some "proof"

-- Provider status aggregation preserves independent blocker observations.
/-- info: true -/
#guard_msgs in
#eval
  let gap : ProvedStatus := .incomplete { knownSorry := #[{
    location := .proof, origin := .dependency }] }
  let uncertainty : ProvedStatus := .incomplete {}
  let combined := gap.mergeConservative uncertainty
  combined.hasProofGap && combined.hasKnownSorry && combined.hasUnverifiedCoverage &&
    combined.dependsOnSorry && combined.mergeConservative .proved == combined

/-- info: 'Informal.Data.ProvedStatus.mergeConservative_proved_left' depends on axioms: [propext, Classical.choice] -/
#guard_msgs in
#print axioms ProvedStatus.mergeConservative_proved_left

/-- info: 'Informal.Data.ProvedStatus.mergeConservative_proved_right' depends on axioms: [propext, Classical.choice] -/
#guard_msgs in
#print axioms ProvedStatus.mergeConservative_proved_right

/-- info: 'Informal.Data.ProvedStatus.ofInspection_not_reachable' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms ProvedStatus.ofInspection_not_reachable

/-- info: 'Informal.Data.certifiedNoSorry_mergeCertified' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms certifiedNoSorry_mergeCertified

/-- info: 'Informal.Data.certifiedNoSorryModulo_not_reachable' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms certifiedNoSorryModulo_not_reachable

private def scalingClean0 (r : StatusCompleteRecord) : Nat := r.payload
private def scalingClean1 (r : StatusCompleteRecord) : Nat := Nat.succ (scalingClean0 r)
private def scalingClean2 (r : StatusCompleteRecord) : Nat := Nat.succ (scalingClean1 r)
private def scalingClean3 (r : StatusCompleteRecord) : Nat := Nat.succ (scalingClean2 r)
private def scalingClean4 (r : StatusCompleteRecord) : Nat := Nat.succ (scalingClean3 r)
private def scalingClean5 (r : StatusCompleteRecord) : Nat := Nat.succ (scalingClean4 r)
private def scalingClean6 (r : StatusCompleteRecord) : Nat := Nat.succ (scalingClean5 r)
private def scalingClean7 (r : StatusCompleteRecord) : Nat := Nat.succ (scalingClean6 r)
private theorem scalingUser0 (r : StatusCompleteRecord) : scalingClean7 r = scalingClean7 r := rfl
private theorem scalingUser1 (r : StatusCompleteRecord) : scalingClean7 r = scalingClean7 r := rfl
private theorem scalingUser2 (r : StatusCompleteRecord) : scalingClean7 r = scalingClean7 r := rfl
private theorem scalingUser3 (r : StatusCompleteRecord) : scalingClean7 r = scalingClean7 r := rfl
private theorem scalingUser4 (r : StatusCompleteRecord) : scalingClean7 r = scalingClean7 r := rfl
private theorem scalingUser5 (r : StatusCompleteRecord) : scalingClean7 r = scalingClean7 r := rfl
private theorem scalingUser6 (r : StatusCompleteRecord) : scalingClean7 r = scalingClean7 r := rfl
private theorem scalingUser7 (r : StatusCompleteRecord) : scalingClean7 r = scalingClean7 r := rfl
private theorem scalingUser8 (r : StatusCompleteRecord) : scalingClean7 r = scalingClean7 r := rfl
private theorem scalingUser9 (r : StatusCompleteRecord) : scalingClean7 r = scalingClean7 r := rfl

-- Monotonic certified-region scaling: even when a batch contains a sorry root so
-- `prepare` cannot certify the whole batch at once, subsequent proved roots
-- reuse and monotonically grow `state.verified` instead of re-traversing shared
-- closures on every declaration.
/--
info: true
---
warning: declaration uses `sorry`
-/
#guard_msgs in
#eval
  show CoreM Bool from do
    let cleanRoots := #[
      ``scalingUser0, ``scalingUser1, ``scalingUser2, ``scalingUser3, ``scalingUser4,
      ``scalingUser5, ``scalingUser6, ``scalingUser7, ``scalingUser8, ``scalingUser9
    ]
    let mixed := #[``statusAdmittedHelper] ++ cleanRoots
    let (union, _) ← (inspectSorryDependencies cleanRoots).run {}
    let unionEdges := union.declarations.toList.foldl
      (fun count (_, inspected) => count + inspected.dependencies.size) 0
    let mut sumSeparateEdges : Nat := 0
    for root in cleanRoots do
      let (single, _) ← (inspectSorryDependencies #[root]).run {}
      sumSeparateEdges := sumSeparateEdges + single.declarations.toList.foldl
        (fun count (_, inspected) => count + inspected.dependencies.size) 0
    for order in #[mixed, mixed.reverse] do
      let session ← newSorryInspectionSession
      session.prepare order
      let results ← order.mapM session.analyzeDeclaration
      let baseline ← order.mapM analyzeDeclaration
      unless results == baseline do
        throwError "mismatch results vs baseline"
      unless (results.filter (·.isProved)).size == cleanRoots.size do
        throwError "provedCount={(results.filter (·.isProved)).size} expected={cleanRoots.size}"
      -- Measure only the incremental work across the 10 clean roots after `statusAdmittedHelper`
      -- has failed `prepare`: without monotonic `verified` growth, every clean root re-walks
      -- `scalingClean7 .. StatusCompleteRecord` (`sumSeparateEdges`); with monotonic growth,
      -- the shared closure is walked once (`<= unionEdges`).
      let session2 ← newSorryInspectionSession
      session2.prepare mixed
      discard <| session2.analyzeDeclaration ``statusAdmittedHelper
      let beforeClean ← session2.work
      unless (← cleanRoots.mapM session2.analyzeDeclaration).all (·.isProved) do
        throwError "clean roots not all proved"
      let afterClean ← session2.work
      let cleanEdgeVisits := afterClean.edgeVisits - beforeClean.edgeVisits
      unless cleanEdgeVisits <= unionEdges && cleanEdgeVisits * 4 < sumSeparateEdges do
        throwError "cleanEdgeVisits={cleanEdgeVisits} unionEdges={unionEdges} sumSeparateEdges={sumSeparateEdges}"
    -- P3 check: a cold session inspecting an admitted theorem checks three
    -- certificates (whole, statement, proof) and reports `certificateScans == 3`.
    let coldAdmitted ← newSorryInspectionSession
    let admittedStatus ← coldAdmitted.analyzeDeclaration ``statusAdmittedHelper
    let admittedWork ← coldAdmitted.work
    unless !admittedStatus.isProved && admittedWork.certificateScans == 3 do
      throwError "cold admitted scans={admittedWork.certificateScans} expected=3"
    -- P2 check: CertifiedSorryRegion pins BOTH its verified boundary AND its
    -- immediate inspection cache to one environment snapshot. Reusing a region
    -- certified on a proved theorem in envA directly inside envB (where the
    -- same theorem name is admitted with `sorryAx`) must perform fresh
    -- declaration inspections and refuse certification.
    let targetName := `Verso.VersoBlueprintTests.BlueprintGraph.Basics.crossEnvSyntheticTarget
    let provedDecl : Lean.Declaration := .thmDecl {
      name := targetName, levelParams := [], type := mkConst ``True
      value := mkConst ``True.intro }
    let sorryVal := mkApp2 (mkConst (Name.mkSimple "sorryAx") [Level.zero]) (mkConst ``True) (mkConst ``false)
    let admittedDecl : Lean.Declaration := .thmDecl {
      name := targetName, levelParams := [], type := mkConst ``True
      value := sorryVal }
    let envA ← withoutModifyingEnv do
      Lean.addDecl provedDecl
      getEnv
    let envB ← withoutModifyingEnv do
      let savedLog ← Core.getMessageLog
      Lean.addDecl admittedDecl
      Core.setMessageLog savedLog
      getEnv
    let (_, completeA, regionA) ← withEnv envA <|
      (CertifiedSorryRegion.empty envA).inspectAndExtend #[targetName]
    unless completeA && regionA.containsIn envA targetName && !regionA.containsIn envB targetName do
      throwError "expected clean certificate for targetName in envA only"
    let (inspB, completeB, regionB) ← withEnv envB <|
      regionA.inspectAndExtend #[targetName]
    unless !completeB && !regionB.containsIn envB targetName &&
        regionB.workStats.declarationInspections > 0 && inspB.hasSorry do
      throwError "cross-environment reuse failed to reset immediate cache and catch sorry"
    return true

end Verso.VersoBlueprintTests.BlueprintGraph.Basics
