/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.Commands.Summary.Collect
import VersoBlueprint.RenderModel
import VersoBlueprintTests.BlueprintRealizationCapture

open Lean Elab Command Term
open Informal Data Graph Realizations Translations

namespace Verso.VersoBlueprintTests.BlueprintSummaryStatus

set_option linter.defProp false in
@[blueprint "summary.proofDef"]
def proofDef : True := by sorry

@[blueprint "summary.computation"]
def computation : Nat := by sorry

@[blueprint "summary.mixedBodies"]
theorem mixedProof : True := True.intro

@[blueprint "summary.mixedBodies"]
def mixedImplementation : Nat := by sorry

open Verso Genre Manual in
#docs (Manual) bodylessWithMarkupProof "External Markdown proof coverage" :=
:::::::
:::theorem "summary.externalProofOnly"
:::

```md "summary.externalProofOnly" (slot := proof)
An external Markdown proof.
```
:::::::

private def ensure (condition : Bool) (message : String) : TermElabM Unit :=
  unless condition do throwError message

private def obtain [Repr ε] (value : Except ε α) : TermElabM α :=
  match value with
  | .ok value => pure value
  | .error issue => throwError "Capture failed: {repr issue}"

run_cmd liftTermElabM do
  let counts : Commands.EntryStatusCounts := { completedDepsNo := 1 }
  ensure ((Commands.statusCountsText counts).contains "native checks complete, prerequisites unfinished: 1")
    "Summary text must identify the selected Blueprint prerequisites tracked by this count"
  let snapshot ← obtain (← Assessment.run)
  let summary ← liftM (m := CoreM) (Commands.buildSummary snapshot)
  let assessments := snapshot.assessmentMap
  let assessmentFor (label : Name) := assessments.getD label default
  let state := Environment.informalExt.getState (← getEnv)
  let labels := snapshot.registry.nodes.map (·.label)
  let report := snapshot.completion
  let compact := snapshot.completionIndex
  ensure (compact.progress.blueprint == report.blueprint && compact.progress.nodes == report.nodes &&
      compact.progress.unassessedNodes == report.unassessedNodes &&
      labels.all (fun label => compact.byNode[label]? == report.node? label) &&
      summary.completion == some compact.progress)
    "Site progress must match the detailed selection across all admitted nodes"
  let preparedNodes := TraversalIndex.Nodes.capture state (some snapshot) (fun label => assessments.get? label)
  let preparedGraph := Graph.buildModel snapshot labels (assessmentFor := assessmentFor)
  let preparedSummary ← liftM (m := CoreM) (Commands.buildSummary snapshot (assessmentFor := assessmentFor))
  ensure (assessments.toArray.size == labels.size &&
      toJson preparedNodes == toJson (TraversalIndex.Nodes.capture state (some snapshot)) &&
      toJson preparedGraph == toJson (Graph.buildModel snapshot labels) &&
      toJson preparedSummary == toJson summary)
    "Precomputed assessments must produce the same render nodes, graph, and summary as standalone capture"
  ensure (summary.totalEntries == snapshot.registry.nodes.size)
    "Summary inventory must come from admitted realization nodes"
  ensure (summary.pendingInformalEntries.any (·.label == Name.mkSimple "capture.complete"))
    "Optional prose assessment must not erase informational missing-prose coverage"
  let externalProof := Name.mkSimple "summary.externalProofOnly"
  let raw := Capture.Raw.ofState (← Environment.resolvedState)
  let proofOnly ← obtain (Assessment.evaluate (Capture.plan {
    raw with nodes := raw.nodes.filter (·.1 == externalProof), authored := #[] }) {})
  let proofSummary ← liftM (m := CoreM) (Commands.buildSummary proofOnly)
  ensure (proofOnly.registry.realizations.any (fun model =>
      model.key.node == externalProof && model.documents.any fun key =>
        (proofOnly.registry.document? key).any (·.format == `markdown)) &&
    proofSummary.totalEntries == 1 && proofSummary.informalOnlyEntries == 0)
    "A Markdown proof attachment must leave an otherwise bodyless theorem without a statement"
  ensure (summary.leanDecls > 0 && summary.incompleteDecls > 0)
    "Summary native counts should come from captured declaration requirements"
  ensure (summary.incompleteDetails.any (·.label == Name.mkSimple "capture.admitted"))
    "Detailed native debt should retain the freshly checked provider status"

  let cases : Array (String × Data.NodeKind × Option Validation.Standing × ProofStatus) := #[
    ("capture.admitted", .theorem, some .unfinished, .incomplete),
    ("summary.proofDef", .definition, some .unfinished, .incomplete),
    ("summary.computation", .definition, none, .none)]
  let graph := Graph.buildModel snapshot (cases.map fun c => Name.mkSimple c.1) |>.finish "proof-roles" {}
  for (name, kind, proofStanding, status) in cases do
    let label := Name.mkSimple name
    let some node := graph.nodes.find? (·.label == label)
      | throwError "Missing graph node {label}"
    ensure (node.kind == some kind && node.proofStatus == status &&
      (snapshot.assessmentFor label).proof == proofStanding)
      s!"{label}: graph and capture should distinguish mathematical proofs from computations"
  let mixedLabel := Name.mkSimple "summary.mixedBodies"
  let mixed := snapshot.assessmentFor mixedLabel
  let mixedGraph := Graph.buildModel snapshot #[mixedLabel] |>.finish "mixed-bodies" {}
  let some mixedNode := mixedGraph.nodes.find? (·.label == mixedLabel)
    | throwError "Missing mixed native node"
  ensure (mixed.proof == some .complete && mixed.implementation == some .unfinished && !mixed.isComplete &&
    mixedNode.proofStatus == .formalized && mixedNode.actionableStage == some "implementation")
    "The proof and unfinished implementation must remain visible on their separate axes"
  let wire := toJson mixed
  ensure ((wire.getObjValAs? Validation.Standing "proof").toOption == some .complete &&
      (wire.getObjValAs? Validation.Standing "implementation").toOption == some .unfinished)
    "The serialized mixed node must distinguish its checked proof from its unfinished implementation"
  let unfinishedDefinitionProofs := snapshot.registry.nodes.countP fun node =>
    node.kind == .definition && (snapshot.assessmentFor node.label).proof.any (!·.isLocallyComplete)
  ensure (unfinishedDefinitionProofs > 0 && summary.definitionStatus.noProof == unfinishedDefinitionProofs)
    "The summary must count unfinished mathematical proofs among definition nodes"
  let complete := snapshot.assessmentFor (Name.mkSimple "capture.complete")
  let dependent := snapshot.assessmentFor (Name.mkSimple "capture.dependent")
  let proseStatement := (⟨Name.mkSimple "capture.complete", `blueprintFixtures, `docstring, `statement⟩ : RealizationKey)
  ensure ((snapshot.registry.realization? proseStatement).isSome &&
    (snapshot.registry.resultFor (.realization proseStatement)).status == .unassessed)
    "The real docstring must remain present and unassessed without an authored review"
  let missingProse := snapshot.registry.realization?
    ((⟨Name.mkSimple "capture.complete", `blueprintFixtures, `verso, `proof⟩ : RealizationKey))
  ensure missingProse.isNone
    "Missing optional prose argument must not manufacture a realization or a validation obligation"
  ensure (complete.proof == some .complete && complete.isComplete)
    "Native proof and its own realization closure should be counted complete"
  ensure (dependent.proof == some .waiting && dependent.isLocallyComplete)
    "Native proof completion should remain separate from unfinished Blueprint dependencies"
  let wrongExpected := snapshot.assessmentFor (Name.mkSimple "capture.wrongExpected")
  ensure (wrongExpected.statement == some .complete && wrongExpected.proof == some .unfinished)
    "An expected proposition mismatch must be reflected in the proof standing"
  let expectedKey : RequirementKey := ⟨.realization
    ⟨Name.mkSimple "capture.wrongExpected", `blueprintFixtures, `lean, `proof⟩, `expectedProof⟩
  ensure ((snapshot.registry.requirement? expectedKey).isSome &&
    !(snapshot.registry.resultForRequirement expectedKey).complete)
    "The exact independent expectation must remain present and unfinished"
  ensure (!summary.incompleteDetails.any (·.label == Name.mkSimple "capture.wrongExpected"))
    "A separate expected proposition mismatch must not enter the native code debt list"
  let completeRequirements := snapshot.registry.nodes.countP fun node =>
    (snapshot.assessmentFor node.label).isComplete
  ensure (summary.coverageSplit.requirementsComplete == completeRequirements &&
    summary.totalStatus.completed == completeRequirements)
    "The native requirements counters must reflect the registry standings"
  let localCompletePendingRequirements := snapshot.registry.nodes.foldl (init := 0) fun total node =>
    let assessment := snapshot.assessmentFor node.label
    if assessment.isLocallyComplete && !assessment.isComplete then total + 1 else total
  ensure (summary.coverageSplit.nativeCompleteRequirementsPending == localCompletePendingRequirements)
    "The summary bucket must count unfinished ordinary native requirements"

/--
warning: Label «summary.forwardAxiom»: external Lean name 'Verso.VersoBlueprintTests.BlueprintSummaryStatus.declaredLaterAxiom' could not be resolved in current namespace/open declarations; keeping parsed name
-/
#guard_msgs in
#docs (Verso.Genre.Manual) forwardAxiomDoc "Forward axiom attachment" :=
:::::::
:::theorem "summary.forwardAxiom" (lean := "Verso.VersoBlueprintTests.BlueprintSummaryStatus.declaredLaterAxiom")
The declaration is still missing when this attachment is registered.
:::
:::::::

axiom declaredLaterAxiom : True

#docs (Verso.Genre.Manual) resolvedAxiomDoc "Resolved axiom attachment" :=
:::::::
:::theorem "summary.resolvedAxiom" (lean := "declaredLaterAxiom")
This attachment resolves the axiom when registered.
:::
:::::::

run_cmd liftTermElabM do
  let forward := Name.mkSimple "summary.forwardAxiom"
  let resolved := Name.mkSimple "summary.resolvedAxiom"
  let declaration := ``declaredLaterAxiom
  let state := Environment.informalExt.getState (← getEnv)
  let attached (label : Name) (present : Bool) := (state.inventory.get? label).any fun node =>
    (node.nativeRefsOn `statement).any fun ref => ref.canonical == declaration && ref.present == present
  ensure (attached forward false && attached resolved true)
    "The two attachment controls must share a canonical name but differ in registration-time resolution"

  let snapshot ← obtain (← Assessment.run)
  let forwardAssessment := snapshot.assessmentFor forward
  let resolvedAssessment := snapshot.assessmentFor resolved
  ensure (resolvedAssessment.axiomLike && !resolvedAssessment.isComplete)
    "The resolved attachment must retain its checked axiom status"
  ensure (forwardAssessment.hasNative && !forwardAssessment.axiomLike &&
      !forwardAssessment.isComplete)
    "The forward attachment borrowed the resolved attachment's axiom status"
  let summary ← liftM (m := CoreM) (Commands.buildSummary snapshot)
  ensure ((summary.axiomIndex.filter (·.leanObjects.contains declaration)).map (·.label) == [resolved] &&
      summary.missingLeanDecls.any (fun item => item.label == forward && item.canonical == declaration))
    "The summary must list the resolved axiom once and report the unresolved attachment as missing"

-- A resolved attachment keeps its checked axiom status when its owning source
-- association fails: the source failure is reported, not the axiom hidden.
run_cmd liftTermElabM do
  let forward := Name.mkSimple "summary.forwardAxiom"
  let resolved := Name.mkSimple "summary.resolvedAxiom"
  let declaration := ``declaredLaterAxiom
  let raw := Capture.Raw.ofState (← Environment.resolvedState)
  let some (_, node) := raw.nodes.find? (·.1 == resolved) | throwError "Missing resolved axiom control"
  let #[association] := node.nativeAssociations | throwError "Expected one resolved axiom attachment"
  let some range := association.reference.range? | throwError "Expected a recorded declaration range"
  -- A stale recorded range fails source preparation, never the native check.
  let stale := { association with reference := { association.reference with
    range? := some { range with charUtf16 := range.charUtf16 + 1 } } }
  let plan := Capture.plan { raw with nodes := raw.nodes.map fun (label, accepted) =>
    (label, if label == resolved then { accepted with nativeAssociations := #[stale] } else accepted) }
  let snapshot ← obtain (Assessment.evaluate plan (← obtain (← Capture.observe plan)))
  let failed := (snapshot.nativeRealizationsFor resolved).any fun model => model.declarations.any fun d =>
    d.object.native == declaration.toString && !d.sourceIssues.isEmpty
  ensure (failed && snapshot.sourceDiagnostics.nodes.any fun (label, issue) =>
      label == resolved && issue.code == "source-association-unavailable")
    "The stale attachment must fail its owning source association at this label"
  ensure (snapshot.assessmentFor resolved).axiomLike
    "A failed source association hid the resolved attachment's checked axiom status"
  ensure (!(snapshot.assessmentFor forward).axiomLike)
    "The forward attachment borrowed the resolved attachment's axiom status"

  -- Role disagreement rejects a label's local check while retaining its
  -- required key. An agreeing sibling on the same real Lean axiom must not
  -- lend its accepted check's axiom status to the disagreeing label.
  let siblingAssociation := { association with
    realization := ⟨forward, `blueprintFixtures, `lean⟩
    reference := { association.reference with selectionRange? := none } }
  let siblingPlan := Capture.plan { raw with nodes := raw.nodes.map fun (label, accepted) =>
    (label, if label == forward then { accepted with nativeAssociations := #[siblingAssociation] } else accepted) }
  let siblingObs ← obtain (← Capture.observe siblingPlan)
  let disagreeingObs := { siblingObs with
    native := siblingObs.native.map fun entry =>
      if entry.request.name == declaration && entry.request.selectionRange?.isNone then
        { entry with result := entry.result.map fun prepared => { prepared with roles := #[`statement, `proof] } }
      else entry }
  let siblingSnapshot ← obtain (Assessment.evaluate siblingPlan disagreeingObs)
  ensure (siblingSnapshot.sourceDiagnostics.nodes.any fun (label, issue) =>
      label == forward && issue.code == "native-role-disagreement")
    "Mutated sibling roles must trigger native-role-disagreement on the disagreeing label"
  ensure (siblingSnapshot.assessmentFor resolved).axiomLike
    "Agreeing sibling must keep its accepted axiom status"
  ensure (!(siblingSnapshot.assessmentFor forward).axiomLike)
    "Disagreeing attachment borrowed its agreeing sibling's axiom status"

  -- An authored check using a native validator on an ordinary declaration must
  -- not be miscounted as an incomplete generated native declaration in summary.
  let completeLabel := Name.mkSimple "capture.complete"
  let baseSnapshot ← obtain (← Assessment.run)
  let some proofModel := (baseSnapshot.nativeRealizationsFor completeLabel).find? (·.key.role == `proof)
    | throwError "Missing proof realization on capture.complete"
  let some completeDecl := proofModel.declarations[0]?
    | throwError "Missing declaration on capture.complete proof realization"
  let authoredCheck : Validation.Requirement := {
    key := ⟨.declaration proofModel.key completeDecl.object, `extraCompleteness⟩
    expected := .check Validation.NativeLean.bodyValidator
    coverage := .dependencyClosure }
  let authoredRecord : Environment.AuthoringRecord := {
    provenance := {
      id := `summaryAuthoredNativeCheck
      moduleName := (← getEnv).mainModule
      source := (← getFileName) }
    project := completeDecl.object.context.project
    authored := { requirements := #[authoredCheck] } }
  let authoredPlan := Capture.plan { raw with authored := raw.authored.push authoredRecord }
  let withAuthored ← obtain (Assessment.evaluate authoredPlan (← obtain (← Capture.observe authoredPlan)))
  ensure (withAuthored.registry.requirement? authoredCheck.key |>.isSome)
    "Authored check using native validator must be admitted into the snapshot registry"
  let baseSummary ← liftM (m := CoreM) (Commands.buildSummary baseSnapshot)
  let withAuthoredSummary ← liftM (m := CoreM) (Commands.buildSummary withAuthored)
  ensure (withAuthoredSummary.incompleteDecls == baseSummary.incompleteDecls)
    "Authored check with native validator inflated ordinary summary incompleteDecls"

run_cmd liftTermElabM do
  let original ← getEnv
  try
    let body : Data.InformalBody := {
      blocks := #[.para #[.text "A curated statement."]], sourceText := some "A curated statement." }
    let cases : Array (Name × Name × SourceData.ProviderPayload × Nat) := #[
      (`markdownBody, `markdown, .prose body, 1),
      (`versoBody, `verso, .prose body, 1),
      (`versoText, `verso, .text "Raw annotation.", 0),
      (`missingBodyText, `verso, .prose { body with sourceText := none }, 0)]
    for (name, format, payload, expected) in cases do
      let label := `summaryCurated ++ name
      let source : SourceData.SourceSelection := {
        destination := ⟨⟨label, `blueprintFixtures, format⟩, some `statement⟩
        document := ⟨Context.prose `blueprintFixtures, "fixture"⟩, payload
        source := .unavailable "Synthetic fixture has no physical path" }
      let some _ ← Environment.contribute label { introduces := true, kind := some .lemma, sources := #[source] }
        | throwError "Could not register the curated coverage fixture {label}"
      let raw := Capture.Raw.ofState (← Environment.resolvedState)
      let snapshot ← obtain (Assessment.evaluate (Capture.plan {
        raw with nodes := raw.nodes.filter (·.1 == label), authored := #[] }) {})
      let summary ← liftM (m := CoreM) (Commands.buildSummary snapshot)
      ensure (summary.totalEntries == 1 && summary.informalOnlyEntries == expected)
        s!"Incorrect curated coverage for {label}: {summary.informalOnlyEntries}"
  finally
    setEnv original

-- Summary coverage must follow the effective default statement source rather than
-- clearing "Missing informal coverage" when only a non-default alternative is available.
open Verso Genre Manual in
#docs (Manual) defaultCoverageControls "Default statement coverage controls" :=
:::::::
:::theorem "summary.defaultMissing" (lean := "RealizationCaptureFixture.groupedAdmitted, RealizationCaptureFixture.groupedComplete") (leanDocstring := "RealizationCaptureFixture.groupedAdmitted")
:::

:::proof "summary.defaultMissing"
An available informal proof.
:::

:::theorem "summary.defaultMissingWithAlt" (lean := "RealizationCaptureFixture.groupedAdmitted, RealizationCaptureFixture.groupedComplete") (leanDocstring := "RealizationCaptureFixture.groupedAdmitted")
:::

:::proof "summary.defaultMissingWithAlt"
An available informal proof.
:::

:::theorem "summary.defaultAuthoredControl" (lean := "RealizationCaptureFixture.groupedAdmitted, RealizationCaptureFixture.groupedComplete") (leanDocstring := "RealizationCaptureFixture.groupedAdmitted")
An authored default statement.
:::

:::proof "summary.defaultAuthoredControl"
An available informal proof.
:::
:::::::

run_cmd liftTermElabM do
  let original ← getEnv
  try
    let missing := Name.mkSimple "summary.defaultMissing"
    let withAlt := Name.mkSimple "summary.defaultMissingWithAlt"
    let authored := Name.mkSimple "summary.defaultAuthoredControl"
    let env ← getEnv
    let altDecl := ``RealizationCaptureFixture.groupedComplete
    let some altIdx := env.getModuleIdxFor? altDecl
      | throwError "Expected imported alternative declaration"
    let some altModule := env.header.moduleNames[altIdx.toNat]?
      | throwError "Expected module name for alternative declaration"
    let altDoc : SourceData.AdoptedDocstring := {
      consumerModule := env.mainModule
      canonical := altDecl
      moduleName := altModule
      package := env.getModulePackageByIdx? altIdx }
    let some directiveSource := (Environment.informalExt.getState env).inventory.get? withAlt
      |>.bind (·.adoptedStatement?.map (·.source))
      | throwError "Expected directive source location for alternative adoption"
    let origin := Name.str ((altDoc.package.map String.toName).getD `blueprintFixtures) "alternate"
    let altKey : RealizationKey := ⟨withAlt, origin, `docstring, `statement⟩
    let altSource : SourceData.SourceSelection := {
      destination := ⟨altKey.base, some altKey.role⟩
      document := ⟨Context.prose `blueprintFixtures, SourceData.modulePath altModule⟩
      payload := .namedDocstring altDoc
      source := directiveSource }
    let some _ ← Environment.contribute withAlt { sources := #[altSource] }
      | throwError "Could not register the alternative statement realization"
    let snapshot ← obtain (← Assessment.run)
    ensure ((snapshot.registry.realization? altKey).any fun r =>
        r.documents.any fun docKey =>
          (snapshot.registry.document? docKey).any fun doc => !doc.text.trimAscii.isEmpty)
      "The verified alternative must remain selectable in its own realization"
    let summary ← liftM (m := CoreM) (Commands.buildSummary snapshot)
    let pending := summary.pendingInformalEntries.map (·.label)
    ensure (pending.contains missing && pending.contains withAlt && !pending.contains authored)
      s!"Summary coverage must track the effective default statement (pending: {pending})"
  finally
    setEnv original

end Verso.VersoBlueprintTests.BlueprintSummaryStatus
