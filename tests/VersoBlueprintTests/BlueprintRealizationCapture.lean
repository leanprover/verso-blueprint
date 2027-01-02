/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Realizations.Completion
import VersoBlueprintTests.Blueprint.Support
import VersoBlueprintTests.BlueprintCanonicalSourcePersistence.Attachment
import VersoBlueprintTests.BlueprintRealizationCapture.FenceOwner
import VersoBlueprintTests.BlueprintRealizationCapture.IncrementalFenceOwner
import VersoBlueprint.Realizations.Assessment
import VersoBlueprint.Realizations.Authoring

open Lean Meta Elab Command Term Informal
open Realizations Validation Translations

set_option trace.blueprint.capture true

namespace RealizationCaptureFixture

-- Recipe steps are projections of raw registrations, never independent inputs.
#check_failure (fun (p : Informal.Realizations.Capture.Plan) => { p with ordinary := #[] })

-- The render helper cannot be used as a shortcut to replayable evidence.
#check_failure (Assessment.elabRender fun snapshot => pure snapshot)

/-- Native validity does not require an independent restatement. -/
@[blueprint "capture.complete"]
theorem complete : True := True.intro

/-- An admitted native proof remains unfinished. -/
@[blueprint "capture.admitted"]
theorem admitted : True := by sorry

/-- A clean local proof with an unfinished mathematical prerequisite. -/
@[blueprint "capture.dependent" (proofUses := ["capture.admitted"])]
theorem dependent : True := True.intro

/-- Missing labels remain visible and block the Blueprint closure. -/
@[blueprint "capture.missing" (uses := ["capture.absent"])]
theorem missing : True := True.intro

/-- Forward references are collected before selection. -/
@[blueprint "capture.cycleA" (uses := ["capture.cycleB"])]
theorem cycleA : True := True.intro

/-- Cycles use the existing evaluator and cannot certify themselves. -/
@[blueprint "capture.cycleB" (uses := ["capture.cycleA"])]
theorem cycleB : True := True.intro

/-- One concept can select several native declarations. -/
@[blueprint "capture.grouped"]
theorem groupedComplete : True := True.intro

@[blueprint "capture.grouped"]
theorem groupedAdmitted : True := by sorry

/-- A multi-declaration target requires every selected declaration. -/
@[blueprint "capture.groupedDependent" (uses := ["capture.grouped"]) (proofUses := ["capture.grouped"])]
theorem groupedDependent : True := True.intro

/-- A local proof hole cannot make a cycle actionable. -/
@[blueprint "capture.holeCycle" (proofUses := ["capture.holeBack"])]
theorem holeCycle : True := by sorry

@[blueprint "capture.holeBack" (proofUses := ["capture.holeCycle"])]
theorem holeBack : True := True.intro

private def ensure (condition : Bool) (message : String) : TermElabM Unit :=
  unless condition do throwError message

private def obtain [Repr ε] (value : Except ε α) : TermElabM α :=
  match value with | .ok value => pure value | .error issues => throwError "{repr issues}"

private def key (label : String) (declaration : Name) (name : Name := `proof) : RequirementKey :=
  .named (.declaration ((⟨Name.mkSimple label, `blueprintFixtures, `lean, `proof⟩ : RealizationKey))
    ⟨⟨some `lean, `blueprintFixtures⟩, declaration.toString⟩) name

private def goalKey (label : String) : RequirementKey :=
  .named (.realization ⟨Name.mkSimple label, `blueprintFixtures, `lean, `proof⟩) `expectedProof

private def implementationKey (label : String) (declaration : Name) : RequirementKey :=
  .named (.declaration ((⟨Name.mkSimple label, `blueprintFixtures, `lean, `implementation⟩ : RealizationKey))
    ⟨⟨some `lean, `blueprintFixtures⟩, declaration.toString⟩) `implementation

private def resolvedRaw : CoreM Capture.Raw := do
  return Capture.Raw.ofState (← Environment.resolvedState)

-- Real imported sources and fresh kernel observations; no mocked provider facts.
run_cmd liftTermElabM do
  let rawBefore := Environment.informalExt.getState (← getEnv)
  let before ← Environment.resolvedState
  ensure before.authoringRecords.isEmpty "Control accidentally enrolled opt-in defaults"
  let start ← IO.monoMsNow
  let plan := Capture.plan (Capture.Raw.ofState before)
  let reads ← IO.mkRef (#[] : Array System.FilePath)
  let observations ← obtain (← Capture.observe plan fun path => do
    reads.modify (·.push path)
    IO.FS.readFile path)
  let observedAt ← IO.monoMsNow
  let snapshot ← obtain (Assessment.evaluate plan observations)
  let evaluatedAt ← IO.monoMsNow
  let elapsed := evaluatedAt - start
  logInfo m!"split phases: observe {observedAt - start} ms; evaluate {evaluatedAt - observedAt} ms"
  let paths ← reads.get
  ensure (paths.isEmpty && plan.documents.isEmpty && observations.documents.isEmpty &&
    !observations.native.isEmpty && !observations.documented.isEmpty &&
    observations.native.any (·.request.name == `storedInline))
    "Compiled inline Lean, docstrings and authored prose must perform no source reads"
  let reversed : Capture.Observations := {
    documents := observations.documents.reverse, native := observations.native.reverse
    documented := observations.documented.reverse
    checks := observations.checks.reverse, specifications := observations.specifications.reverse
    expected := observations.expected.reverse }
  let replay ← obtain (Assessment.evaluate plan reversed)
  ensure (snapshot.registry.contributions == replay.registry.contributions &&
    snapshot.sourceDiagnostics == replay.sourceDiagnostics && reprStr snapshot.uses == reprStr replay.uses)
    "Observation insertion order changed exact contributions, bindings, diagnostics or selected-use metadata"
  let nativeInventory (s : Assessment.Snapshot) := s.nativeChecks.map fun c =>
    (c.declaration, c.kind, c.statement, c.body, c.status)
  ensure (nativeInventory snapshot == nativeInventory replay) "Observation order changed native inventory"
  let published (s : Assessment.Snapshot) :=
    let (counts, frontier, documents) := s.completionWithFrontier
    toJson (counts.progress, frontier, documents)
  let _ ← Assessment.elabRender fun projected => do
    ensure (nativeInventory snapshot == nativeInventory projected &&
        snapshot.sourceDiagnostics == projected.sourceDiagnostics &&
        published snapshot == published projected &&
        snapshot.registry.nodes.all fun node =>
          snapshot.assessmentFor node.label == projected.assessmentFor node.label)
      "Fresh render projection changed validation, diagnostics or the published frontier"
    ensure (projected.registry.bindingInputs.size < snapshot.registry.bindingInputs.size)
      "The fresh render fixture must exercise deferred native fingerprints"
    let selections := snapshot.registry.requirements.filter (·.expected == .check dependencySelectionValidator)
    ensure (!selections.isEmpty && selections.all fun r =>
        (snapshot.registry.bindingFor r.key).isSome &&
        projected.registry.bindingFor r.key == snapshot.registry.bindingFor r.key)
      "Dependency selections lost their exact bindings during render"
    return ({} : Informal.RenderModel)
  -- Answers are identified by the request they answer, not by a plan position.
  -- A separately built plan of the same source state, whose requests sit at
  -- different positions, accepts the same answers and yields the same snapshot.
  let rebuiltRaw ← resolvedRaw
  let reorderedPlan := Capture.plan { rebuiltRaw with nodes := rebuiltRaw.nodes.reverse }
  ensure (reorderedPlan.checks.map (·.witness) != plan.checks.map (·.witness))
    "Cross-plan control must place its requests at different positions"
  let crossPlan ← obtain (Assessment.evaluate reorderedPlan observations)
  let registryView (s : Assessment.Snapshot) := (s.registry.nodes, s.registry.documents, s.registry.objects,
    s.registry.realizations, s.registry.requirements, s.registry.evidence, s.registry.bindingInputs)
  ensure (registryView snapshot == registryView crossPlan && snapshot.sourceDiagnostics == crossPlan.sourceDiagnostics &&
    snapshot.frontier.sourceDiagnostics == crossPlan.frontier.sourceDiagnostics &&
    snapshot.frontier.actions == crossPlan.frontier.actions &&
    snapshot.registry.nodes.all fun node =>
      snapshot.assessmentFor node.label == crossPlan.assessmentFor node.label &&
      snapshot.sourceDiagnosticsFor node.label == crossPlan.sourceDiagnosticsFor node.label &&
      toJson (snapshot.frontier.uses.filter (·.source.node == node.label)) ==
        toJson (crossPlan.frontier.uses.filter (·.source.node == node.label)))
    "Answers observed for one plan must serve a separately built plan of the same source state"
  -- Fault injection only at the pure boundary; successful facts come from real
  -- providers, never mocked proof success.
  let rejects (code : String) (batch : Capture.Observations) : TermElabM Unit := do
    match Assessment.evaluate plan batch with
    | .ok _ => throwError "Malformed observation batch was admitted: {code}"
    | .error issues => ensure (issues.any (·.code == code)) s!"Wrong batch rejection: {repr issues}"
  let some documented := observations.documented.find? fun entry =>
      entry.result.toOption.any (·.format == `markdown)
    | throwError "Missing a compiled Markdown answer"
  let .ok markdown := documented.result | throwError "Missing the Markdown control"
  let edited ← obtain (Assessment.evaluate plan { observations with
    documented := observations.documented.map fun entry =>
      if entry.request == documented.request then
        { entry with result := .ok { markdown with format := `unexpected } }
      else entry })
  let sources := plan.ordinary.flatMap fun node =>
    node.realizations.flatMap fun step =>
      step.sources.filterMap fun source =>
        if (source.documented.bind Except.toOption) == some documented.request then some source.source else none
  ensure (!sources.isEmpty && sources.all (fun source =>
    let key := source.selectedDocumentKey
    snapshot.docstringBlocks.contains key && !edited.docstringBlocks.contains key &&
      (edited.registry.documents.find? (·.key == key)).any (·.text.isEmpty)) &&
    edited.diagnostics.any (·.code == DiagnosticCode.sourceFormatUnavailable))
    "An unknown documented format verified a Markdown selection"

  let label := Name.mkSimple "capture.complete"
  let malformedNodes := rebuiltRaw.nodes.map fun (name, node) =>
    (name, if name != label then node else
      { node with nativeAssociations := node.nativeAssociations.map fun association =>
        { association with realization.format := `rocq } })
  let malformed := Capture.plan { rebuiltRaw with nodes := malformedNodes }
  let .error malformedIssues := Assessment.evaluate malformed observations
    | throwError "A foreign-format envelope admitted an ordinary Lean declaration"
  ensure (malformedIssues.any (·.code == DiagnosticCode.wrongNativeContext))
    "A native association must validate its format at the public capture boundary"
  let inlineNodes := rebuiltRaw.nodes.map fun (name, node) =>
    (name, { node with sources := node.sources.map fun source =>
      if source.payload matches .leanInline _ then { source with destination.realization.format := `rocq }
      else source })
  let inlinePlan := Capture.plan { rebuiltRaw with nodes := inlineNodes }
  let .error inlineIssues := Assessment.evaluate inlinePlan observations
    | throwError "A foreign-format inline envelope admitted an ordinary Lean declaration"
  ensure (inlineIssues.any (·.code == "source-payload-context"))
    "A compiled inline selection must validate its format at the public capture boundary"

  let fake : SourceData.SourceSelection := {
    destination := ⟨⟨label, `alternate, `lean⟩, some `proof⟩
    document := ⟨Context.forSystem `lean `alternate, "alternate.txt"⟩
    source := .unavailable "Pure capture fixture"
    payload := .text "not a compiled declaration" }
  let fakeUse : AuthoredUse := {
    source := fake.destination.keyFor `proof, target := .bare `missingAlternativeTarget .complete }
  let fakeNodes := rebuiltRaw.nodes.map fun (name, node) =>
    (name, if name != label then node else
      { node with sources := node.sources.push fake, authoredUses := node.authoredUses.push fakeUse })
  let fakePlan := Capture.plan { rebuiltRaw with nodes := fakeNodes }
  let withText ← obtain (Assessment.evaluate fakePlan observations)
  let summary := withText.assessmentFor label
  ensure ((withText.registry.realization? (fake.destination.keyFor `proof)).isSome &&
    (withText.nativeRealizationsFor label).all (·.key.origin != `alternate) &&
    summary.isComplete)
    "An ordinary text realization masqueraded as an attached Lean declaration"

  let some native := observations.native[0]? | throwError "Missing actual native request"
  rejects "duplicate-observation" { observations with native := observations.native.push native }
  let unrequested ← obtain (Assessment.evaluate plan { observations with native := observations.native.push {
    native with request := { native.request with name := `unrequestedDeclaration } } })
  ensure (unrequested.registry.contributions == snapshot.registry.contributions &&
    unrequested.sourceDiagnostics == snapshot.sourceDiagnostics)
    "An unrequested compiled answer changed the snapshot"
  for batch in #[
      { observations with native := observations.native.extract 1 observations.native.size },
      { observations with documented := observations.documented.extract 1 observations.documented.size },
      { observations with checks := observations.checks.extract 1 observations.checks.size }] do
    rejects "missing-observation" batch
  let some check := observations.checks[0]? | throwError "Missing actual check control"
  let .ok checked := check.result | throwError "Expected a real checked declaration"
  rejects "mismatched-observation" { observations with checks := observations.checks.modify 0 fun entry =>
    { entry with result := .ok { checked with declaration := { checked.declaration with native := "wrong.witness" } } } }
  let some proofAnswer := observations.checks.find? (·.request.witness.native == (``complete).toString)
    | throwError "Missing checked theorem"
  let .ok proofValue := proofAnswer.result | throwError "Expected a real theorem observation"
  ensure (proofValue.classification == some .proofValued && proofValue.body.proposition &&
    proofValue.roles == #[.statement, .proof] &&
    proofValue.statement.outcome == .passed && proofValue.body.outcome == .passed)
    "The role controls must start from a genuinely checked proof"
  let unknown := NativeLean.CheckedDeclaration.ofClassification proofValue.declaration none
    proofValue.status proofValue.assumptions
  ensure (unknown.roles.isEmpty && unknown.statement.outcome == .unavailable &&
    unknown.body.outcome == .unavailable && !unknown.body.proposition)
    "An unavailable classification cannot derive any passing check even from a complete inspection"
  logInfo m!"ordinary capture: {snapshot.registry.nodes.size} nodes in {elapsed} ms"
  let registry := snapshot.registry
  -- Public consumer projections retain native validity separately from Blueprint
  -- prerequisites, and do not borrow validity from a complete sibling.
  let completeView := snapshot.assessmentFor (Name.mkSimple "capture.complete")
  ensure (completeView.statement == some .complete && completeView.proof == some .complete &&
    completeView.isComplete) "Complete public assessment lost its native checks"
  let admittedView := snapshot.assessmentFor (Name.mkSimple "capture.admitted")
  ensure (admittedView.statement == some .complete && admittedView.proof == some .unfinished) "Public assessment hid an admitted native body"
  for label in #["capture.dependent", "capture.missing", "capture.cycleA", "capture.groupedDependent"] do
    let view := snapshot.assessmentFor (Name.mkSimple label)
    ensure (view.proof == some .waiting && view.isLocallyComplete && !view.isComplete)
      s!"Public assessment conflated local proof and prerequisites for {label}"
  let groupedView := snapshot.assessmentFor (Name.mkSimple "capture.grouped")
  ensure (groupedView.statement == some .complete && groupedView.proof == some .unfinished) "Public assessment borrowed the complete sibling's proof"
  -- Statement-only is a legal theorem-shaped classification in isolation.
  -- It cannot override the same declaration's independently prepared proof role.
  let some admittedAnswer := observations.checks.find? (·.request.witness.native == (toString ``groupedAdmitted))
    | throwError "Missing the genuinely admitted sibling's check"
  let .ok admittedCheck := admittedAnswer.result | throwError "Missing classified admitted sibling"
  let weakenedCheck := { admittedCheck with classification := some .axiomStatement }
  ensure (admittedCheck.roles == #[.statement, .proof] && admittedCheck.body.outcome == .failed &&
      weakenedCheck.roles == #[.statement])
    "Disagreement control must retain failed proof evidence and an axiom statement replay"
  let disagreement ← obtain (Assessment.evaluate plan { observations with checks := observations.checks.map fun answer =>
    if answer.request == admittedAnswer.request then { answer with result := .ok weakenedCheck } else answer })
  let groupedLabel := Name.mkSimple "capture.grouped"
  let disagreed := disagreement.assessmentFor groupedLabel
  let admittedProof := key "capture.grouped" ``groupedAdmitted
  let cleanProof := key "capture.grouped" ``groupedComplete
  ensure (disagreement.registry.contributions.baseClassifications.all fun (base, _) =>
    base.node != Name.mkSimple "capture.grouped")
    "A role-disagreeing sibling must withhold the base's complete role classification"
  ensure (!disagreed.statementLocallyComplete && disagreed.proof.any (!·.isLocallyComplete) &&
    (disagreement.registry.requirement? admittedProof).isSome &&
    !(disagreement.registry.localResult admittedProof).complete &&
    !(disagreement.registry.resultForRequirement admittedProof).complete &&
    (disagreement.registry.resultForRequirement cleanProof).complete)
    "Disagreement erased a failed proof obligation or discredited the checked sibling"
  ensure (disagreement.sourceDiagnostics.nodes.any fun (label, diagnostic) =>
    label == groupedLabel && diagnostic.code == "native-role-disagreement" &&
      diagnostic.subject == admittedCheck.declaration.native)
    "Replay disagreement lost its precise declaration and node diagnostic"
  ensure (snapshot.registry.requirements.any fun req =>
    req.key.subject.realization?.any (·.node == Name.mkSimple "capture.complete"))
    "Registry omitted the captured exact native contracts"
  ensure ((fromJson? (α := NodeAssessment) (toJson completeView)).toOption == some completeView)
    "Serializable captured assessment did not round-trip"
  -- Display edges remain inspectable. Replaying edge inventories cannot
  -- change the assessment once the registry has admitted the requirements.
  let label := Name.mkSimple "capture.complete"
  let some failedUse := snapshot.uses.find? (·.source == Name.mkSimple "capture.missing")
    | throwError "Missing actual unresolved selection control"
  let nativeUse := { failedUse with
    use.source := ⟨label, `blueprintFixtures, `lean, `proof⟩ }
  let foreignUse := { nativeUse with use.source := ⟨label, `rocqTranslation, `rocq, `proof⟩ }
  let foreignContext := { nativeUse with sourceContext := Context.forSystem `lean `otherProject }
  let completeUse := { nativeUse with
    use.target := .bare label .complete
    diagnostic := none
    requirements := #[key "capture.complete" `RealizationCaptureFixture.complete] }
  for uses in #[#[foreignUse], #[foreignContext], #[foreignUse, nativeUse], #[foreignUse, completeUse]] do
    let withUseSnapshot := snapshot.withUses uses
    let view := withUseSnapshot.assessmentFor label
    ensure (view == completeView) "Display-only edges changed the admitted native standings"
    let inventory := withUseSnapshot.frontier.uses.filter (·.source.node == label)
    ensure (inventory.size == uses.size)
      "Full edge inventory lost foreign or unresolved uses"
    ensure ((fromJson? (α := NodeAssessment) (toJson view)).toOption == some view)
      "Role standings did not survive the public assessment round-trip"
  let missingModel := `capture.noNativeModel
  let view := (snapshot.withUses #[{ nativeUse with use.source.node := missingModel }]).assessmentFor missingModel
  ensure (!view.hasNative)
    "A missing native realization was treated as selecting native prerequisites"
  let foreignKey := (⟨Name.mkSimple "storage.source", `rocqTranslation, `rocq, `implementation⟩ : RealizationKey)
  let some foreign := registry.realization? foreignKey | throwError "Imported named realization disappeared"
  ensure (foreign.context.system == some `rocq && foreign.key.role == `implementation &&
      foreign.declarations.isEmpty && (registry.resultFor (.realization foreignKey)).status == .unassessed)
    "Foreign source borrowed a native declaration or validation"
  ensure (before.inventory.get? (Name.mkSimple "storage.source") |>.any fun node =>
      node.sources.any fun source => source.destination.realization == ⟨Name.mkSimple "storage.source", `rocqTranslation, `rocq⟩ &&
        source.destination.role == some `implementation)
    "Accepted source inventory flattened the imported named destination"
  ensure snapshot.diagnostics.isEmpty s!"Unexpected source/provider diagnostics: {repr snapshot.diagnostics}"
  ensure (registry.nodes.size == before.inventory.size) "Capture omitted ordinary accepted concepts"
  ensure ((registry.resultForRequirement (key "capture.complete" `RealizationCaptureFixture.complete)).complete)
    "Complete native theorem did not complete"
  ensure (!(registry.resultForRequirement (key "capture.admitted" `RealizationCaptureFixture.admitted)).complete)
    "Admitted theorem completed"
  let frontier := snapshot.frontier
  let pending := key "capture.admitted" ``admitted
  let blocked := key "capture.holeCycle" ``holeCycle
  ensure ((registry.localResult blocked).status == .pending &&
      (registry.resultForRequirement blocked).status == .blocked &&
      (registry.resultForRequirement blocked).blockedBy.contains blocked &&
      !frontier.actions.any (·.action == .finishNative blocked))
    "A local proof hole in a prerequisite cycle must not offer a repair"
  let #[repair] := frontier.actions.filter (·.action == .finishNative pending)
    | throwError "An independent unfinished proof must offer exactly one action"
  ensure (repair.anchors == pending.subject.realization?.toArray)
    "The native repair must point to its exact proof realization"
  for (label, declaration) in #[("capture.dependent", `RealizationCaptureFixture.dependent),
      ("capture.missing", `RealizationCaptureFixture.missing),
      ("capture.cycleA", `RealizationCaptureFixture.cycleA),
      ("capture.cycleB", `RealizationCaptureFixture.cycleB),
      ("capture.groupedDependent", `RealizationCaptureFixture.groupedDependent)] do
    let requirement := key label declaration
    ensure ((registry.localResult requirement).complete && !(registry.resultForRequirement requirement).complete)
      s!"Native proof and Blueprint closure were conflated for {label}"
    ensure (!frontier.actions.any (·.action == .finishNative requirement))
      s!"A blocked proof offered a native action for {label}"
  ensure (snapshot.uses.any fun use => use.reference.label == Name.mkSimple "capture.absent" &&
    match use.selected with | .error diagnostic => diagnostic.code == DiagnosticCode.missingNode | _ => false)
    "Missing edge disappeared or became an invented target requirement"
  let displayLeft := Name.mkSimple "foo.bar»"
  let displayRight := Name.str (Name.mkSimple "foo") "bar»"
  ensure (displayLeft != displayRight && reprStr displayLeft == reprStr displayRight)
    "Producer-identity collision fixture no longer has equal display spellings"
  let some (_, baseNode) := before.inventory.toArray[0]? | throwError "Missing node metadata fixture"
  let accepted : Data.NodeInventory := { baseNode with
    sources := #[], authoredUses := #[], inferredUses := #[], nativeAssociations := #[] }
  let pending : NameSet := (({} : NameSet).insert displayLeft).insert displayRight
  let collisionRaw : Capture.Raw := {
    nodes := #[(displayLeft, accepted), (displayRight, accepted)]
    registered := pending, facts := [], authored := #[], initialIssues := #[] }
  let collisionPlan := Capture.plan collisionRaw
  match Assessment.evaluate collisionPlan {} with
  | .ok _ => throwError "Capture accepted names that cannot round-trip through public graph JSON"
  | .error issues => ensure (issues.any (·.code == "unsupported-public-label")) "Unsupported public names need a specific capture diagnostic"
  let flat := Name.mkSimple "public.dotted"
  let hierarchical := Name.str `public "dotted"
  ensure (flat != hierarchical && flat.toString.toName == flat && hierarchical.toString.toName == hierarchical &&
    Data.Label.publicString flat == Data.Label.publicString hierarchical)
    "Public spelling collision must be between individually round-tripping names"
  let publicRaw : Capture.Raw := { collisionRaw with
    nodes := #[(flat, accepted), (hierarchical, accepted)]
    registered := (({} : NameSet).insert flat).insert hierarchical }
  for nodes in #[publicRaw.nodes, publicRaw.nodes.reverse] do
    let publicPlan := Capture.plan { publicRaw with nodes }
    match Assessment.evaluate publicPlan {} with
    | .ok _ => throwError "Capture accepted ambiguous graph/CLI labels"
    | .error issues => ensure (issues.any (·.code == "ambiguous-public-label")) "Public label collisions need a specific capture diagnostic"
  for label in #[flat, hierarchical] do
    let singlePlan := Capture.plan { publicRaw with nodes := #[(label, accepted)] }
    let single ← obtain (Assessment.evaluate singlePlan {})
    ensure (single.registry.nodes.size == 1) "Either public spelling is supported when unambiguous"
  -- Unresolved targets also enter the public graph, and must not alias a node.
  let withUse : Data.NodeInventory := { accepted with authoredUses := #[{
      source := ⟨flat, `blueprintFixtures, `verso, `statement⟩, target := .bare hierarchical }] }
  let targetPlan := Capture.plan { publicRaw with nodes := #[(flat, withUse)] }
  match Assessment.evaluate targetPlan {} with
  | .ok _ => throwError "Unresolved dependency target aliased a public node label"
  | .error issues => ensure (issues.any (·.code == "ambiguous-public-label")) "Missing target alias diagnostic"
  let withGroup (parent : Name) : Data.NodeInventory := { accepted with
    parent := some parent }
  let groupRaw : Capture.Raw := { publicRaw with
    nodes := #[(`firstGroupNode, withGroup flat), (`secondGroupNode, withGroup hierarchical)]
    registered := (({} : NameSet).insert `firstGroupNode).insert `secondGroupNode }
  match Assessment.evaluate (Capture.plan groupRaw) {} with
  | .ok _ => throwError "Capture accepted ambiguous parent group labels"
  | .error issues => ensure (issues.any (·.code == "ambiguous-public-label")) "Missing group alias diagnostic"
  let separateNamespaces ← obtain (Assessment.evaluate
    (Capture.plan { publicRaw with nodes := #[(flat, withGroup hierarchical)] }) {})
  ensure (separateNamespaces.registry.nodes.size == 1) "Node and group label namespaces must stay independent"
  ensure (toJson displayLeft == toJson displayRight)
    "Realization identity collision fixture must retain equal display JSON spellings"
  let some (docLabel, docNode, docSource) := plan.ordinary.findSome? fun node =>
      node.realizations.findSome? fun realization =>
        realization.sources.findSome? fun sourceStep =>
          match sourceStep.source.payload, sourceStep.documented with
          | .ownDocstring _, some (.ok _) => some (node.label, node.accepted, sourceStep.source)
          | _, _ => none
    | throwError "Missing actual attribute-owned Verso source for destination identity control"
  let docLeft := { docSource with destination := { docSource.destination with
    realization := { docSource.destination.realization with origin := displayLeft } } }
  let docRight := { docSource with destination := { docSource.destination with
    realization := { docSource.destination.realization with origin := displayRight } } }
  -- Keep the canonical default so the alternatives reach public-key validation.
  let docAccepted := { docNode with sources := #[docSource, docLeft, docRight] }
  let docRaw : Capture.Raw := {
    nodes := #[(docLabel, docAccepted)]
    registered := ({} : NameSet).insert docLabel
    facts := before.factRecords.filter (·.label == docLabel)
    authored := #[]
    initialIssues := #[] }
  let docPlan := Capture.plan docRaw
  ensure (docLeft.selectedDocumentKey != docRight.selectedDocumentKey)
    "The internal docstring selection keys must retain distinct typed source owners"
  let observed ← obtain (← Capture.observe docPlan)
  let .error issues := Assessment.evaluate docPlan observed
    | throwError "Capture published colliding public realization keys"
  ensure (issues.any (·.code == DiagnosticCode.unsupportedPublicRealizationKey))
    s!"Capture lost the realization-key collision diagnostic: {repr issues}"
  let sourceKey := docSource.destination.keyFor `statement
  let missingEndpoints := #[displayLeft, displayRight].map fun format =>
    { sourceKey with format }
  let sources : Array DocumentRequest := #[
    ⟨⟨docSource.document.context, "tests/fixtures/realizations/rocq/Flag.v"⟩, displayLeft⟩,
    ⟨⟨docSource.document.context, "tests/fixtures/realizations/rocq/_RocqProject"⟩, displayRight⟩]
  let pendingRaw : Capture.Raw := { docRaw with
    nodes := #[(docLabel, { docNode with sources := #[docSource] })]
    authored := #[{
      provenance := {
        id := `pendingEndpointFormats, moduleName := ← getMainModule, source := "pending endpoint formats" }
      project := docSource.document.context.project
      authored := {
        sources
        translations := #[{
          key := .authored docSource.document.context.project `pendingFormatRelation
          source := #[sourceKey], target := missingEndpoints.map (fun key => ⟨key, .semantic⟩) }] } }] }
  let pendingPlan := Capture.plan pendingRaw
  let answers ← obtain (← Capture.observe pendingPlan (fun _ => pure "External format witness"))
  ensure (answers.documents.size == 2 &&
      answers.documents.all (fun answer => answer.result.1.text == "External format witness" && answer.result.2.isEmpty))
    "Both pending formats must come from successful authored document observations"
  let .error pendingIssues := Assessment.evaluate pendingPlan answers
    | throwError "Capture published colliding public keys for pending translation endpoints"
  ensure (pendingIssues.any (·.code == DiagnosticCode.unsupportedPublicRealizationKey))
    s!"Pending endpoint keys escaped wire validation: {repr pendingIssues}"
  let grouped := (⟨Name.mkSimple "capture.grouped", `blueprintFixtures, `lean, `proof⟩ : RealizationKey)
  let some groupedModel := registry.realization? grouped | throwError "Missing multi-declaration realization"
  ensure (groupedModel.declarations.size == 2 && !(registry.resultFor (.realization grouped)).complete &&
    (registry.resultForRequirement (key "capture.grouped" `RealizationCaptureFixture.groupedComplete)).complete &&
    !(registry.resultForRequirement (key "capture.grouped" `RealizationCaptureFixture.groupedAdmitted)).complete)
    "Complete sibling lent its native validity to an admitted declaration"
  let inlineKey := implementationKey "storage.source" `storedInline
  ensure ((registry.localResult inlineKey).complete && (registry.resultForRequirement inlineKey).complete)
    "Missing citations on imported prose must leave the imported inline definition complete"
  let some acceptedSources := before.inventory.get? (Name.mkSimple "storage.source")
    | throwError "Missing accepted heterogeneous-source fixture"
  let allSourceSteps := plan.ordinary.flatMap fun node => node.realizations.flatMap (·.sources)
  for source in acceptedSources.sources do
    let some role := source.destination.role | continue
    let model := source.destination.realization.keyFor role
    ensure (registry.realization? model |>.isSome) s!"Missing ordinary source role {model.address}"
    ensure ((registry.resultFor (.realization model)).status == .unassessed)
      s!"Source presence invented validation for {model.address}"
  for document in registry.documents do
    ensure (document.key.path.startsWith "module:") "Compiled source key must be module-relative"
    let some sourceStep := allSourceSteps.find? (·.source.selectedDocumentKey == document.key)
      | throwError "Selected document lost its source owner"
    let expectedText ← match sourceStep.documented with
      | none => obtain sourceStep.source.selectedText
      | some (.error issue) => throwError "Selected native docstring was unavailable: {repr issue}"
      | some (.ok request) =>
        let some provider := observations.documented.find? (·.request == request)
          | throwError "Selected native docstring lost its provider observation"
        match provider.result with
        | .ok documented => obtain documented.content
        | .error issue => throwError "Selected native docstring provider failed: {repr issue}"
    ensure (document.text == expectedText) "Selected document differs from the compiled content"
  for evidence in registry.evidence do
    ensure (registry.bindingFor evidence.requirement == some evidence.binding) "Observation belongs to another candidate"
  ensure ((registry.requirements.filter (fun req => req.key matches .named _ `expectedProof)).isEmpty)
    "Capture invented independent expected propositions"
  let after := Environment.informalExt.getState (← getEnv)
  ensure (reprStr rawBefore == reprStr after) "Capture mutated persistent Blueprint state"

-- Only explicit external inputs may use the document reader.
run_cmd liftTermElabM do
  let external : DocumentKey := ⟨⟨some `rocq, `blueprintFixtures⟩, "tests/fixtures/realizations/rocq/Flag.v"⟩
  let sameFile := { external with context.project := `otherProject }
  let leanFile := { external with path := "tests/VersoBlueprintTests/BlueprintRealizationCapture.lean" }
  let absolute := { external with path := "/unavailable/Flag.v" }
  let raw : Capture.Raw := {
    nodes := #[], registered := {}, facts := [], initialIssues := #[]
    authored := #[{
      provenance := { id := `externalSources, moduleName := ← getMainModule, source := "external source test" }
      project := `blueprintFixtures
      authored := { sources := #[external, sameFile, leanFile, absolute].map (⟨·, `rocq⟩) } }] }
  let plan := Capture.plan raw
  let reads ← IO.mkRef 0
  let observations ← obtain (← Capture.observe plan (fun path => do
    reads.modify (· + 1)
    IO.FS.readFile path))
  let snapshot ← obtain (Assessment.evaluate plan observations)
  let first := snapshot.registry.document? external
  ensure ((← reads.get) == 1 && first.any (·.text.contains "Theorem toggle_involutive") &&
    first.any (·.format == `rocq) && first.map (·.text) == (snapshot.registry.document? sameFile).map (·.text) &&
    snapshot.sourceDiagnostics.documents.size == 2 &&
    snapshot.sourceDiagnostics.documents.all (·.2.code == "invalid-external-source"))
    "Capture must read the relative external file once and reject Lean and absolute inputs"
  match Assessment.evaluate plan { observations with documents := #[] } with
  | .error issues => ensure (issues.any (·.code == "missing-observation")) "Wrong missing document diagnostic"
  | .ok _ => throwError "Capture evaluated an authored external document without its observation"

run_cmd liftTermElabM do
  let label := Name.mkSimple "storage.source"
  let state ← Environment.resolvedState
  let some registered := state.inventory.get? label | throwError "Missing fenced source fixture"
  let sources := registered.sources.filter fun source =>
    source.format == `tex || source.context.system == some `rust
  let texSources := sources.filter (·.format == `tex)
  let some firstTex := texSources[0]? | throwError "Missing first TeX fence"
  let some secondTex := texSources[1]? | throwError "Missing second TeX fence"
  let some rust := sources.find? (·.context.system == some `rust) | throwError "Missing Rust fence"
  ensure (firstTex.document == secondTex.document && firstTex.selectedDocumentKey != secondTex.selectedDocumentKey)
    "Two TeX fences in a shared source file must own distinct documents"
  let review (source : SourceData.SourceSelection) : RequirementKey := .named (.realization (source.destination.keyFor (source.destination.role.getD .anonymous))) `review
  let raw : Capture.Raw := {
    nodes := #[(label, { registered with sources, authoredUses := #[], inferredUses := #[], nativeAssociations := #[] })]
    registered := ({} : NameSet).insert label, facts := [], initialIssues := #[]
    authored := #[{
      provenance := { id := `fenceReview, moduleName := ← getMainModule, source := ← getFileName }
      project := `blueprintFixtures
      authored := { requirements := sources.map fun source =>
        { key := review source, expected := .review `statementCorrespondence `MockReviewer } } }] }
  let captureWith (raw : Capture.Raw) (reader : System.FilePath → IO String) : TermElabM Assessment.Snapshot := do
    let plan := Capture.plan raw
    let observations ← obtain (← Capture.observe plan reader)
    obtain (Assessment.evaluate plan observations)
  let selectedText (snapshot : Assessment.Snapshot) (source : SourceData.SourceSelection) : Option String :=
    (snapshot.registry.documents.find? (·.key == source.selectedDocumentKey)).map (·.text)
  let real ← captureWith raw IO.FS.readFile
  ensure (real.diagnostics.isEmpty && real.registry.documents.size == sources.size &&
    selectedText real firstTex == some "\\forall x,\\;𝒫(x)\n" &&
    selectedText real secondTex == some "A second TeX source in the same file.\n" &&
    selectedText real rust == some "fn example() -> &'static str { \"𝒫::bad»name\" }\n")
    s!"Fenced selections did not retain their exact authored bytes: {repr real.registry.documents}"

-- Indented vs column-0 fenced Markdown/Rust blocks with identical unindented
-- first lines must bind their parser-interpreted per-line indentation so a
-- saved approval cannot survive a prose-to-code meaning change.
set_option doc.verso true in
open Verso.Genre in
#docs (Manual) fenceIndentIndentedDoc "Indented Fence Fixture" :=
:::::::
  ```md "capture.fence.indent.indented"
  # Heading
    second
  ```

  ```rust "capture.fence.indent.indented"
  fn example() {
    let x = 1;
  }
  ```
:::::::

set_option doc.verso true in
open Verso.Genre in
#docs (Manual) fenceIndentColumnZeroDoc "Column-Zero Fence Fixture" :=
:::::::
```md "capture.fence.indent.colzero"
# Heading
    second
```

```rust "capture.fence.indent.colzero"
fn example() {
    let x = 1;
}
```
:::::::

run_cmd liftTermElabM do
  let state ← Environment.resolvedState
  let indentedLabel := Name.mkSimple "capture.fence.indent.indented"
  let colZeroLabel := Name.mkSimple "capture.fence.indent.colzero"
  let sharedLabel := Name.mkSimple "capture.fence.indent.shared"
  let some indentedNode := state.inventory.get? indentedLabel
    | throwError "Missing indented fence regression node"
  let some colZeroNode := state.inventory.get? colZeroLabel
    | throwError "Missing column-zero fence regression node"
  let rebase (node : Data.NodeInventory) : Data.NodeInventory :=
    { node with
      sources := node.sources.map fun source =>
        { source with
          destination := { source.destination with
            realization := { source.destination.realization with node := sharedLabel } } }
      authoredUses := #[], inferredUses := #[]
      nativeAssociations := #[] }
  let build1 := rebase indentedNode
  let build2 := rebase colZeroNode
  let review (source : SourceData.SourceSelection) : RequirementKey :=
    .named (.realization (source.destination.keyFor (source.destination.role.getD .anonymous))) `review
  let captureBuild (node : Data.NodeInventory)
      (reviews : Array Validation.ReviewJudgment := #[])
      (reviewSelections : Array Validation.ReviewSelection := #[]) : TermElabM Assessment.Snapshot := do
    let raw : Capture.Raw := {
      nodes := #[(sharedLabel, node)]
      registered := ({} : NameSet).insert sharedLabel
      facts := []
      initialIssues := #[]
      authored := #[{
        provenance := { id := `fenceIndentReview, moduleName := ← getMainModule, source := ← getFileName }
        project := `blueprintFixtures
        authored := {
          requirements := node.sources.map fun source =>
            { key := review source, expected := .review `statementCorrespondence `MockReviewer }
          reviews
          reviewSelections } }] }
    let plan := Capture.plan raw
    let observations ← obtain (← Capture.observe plan IO.FS.readFile)
    obtain (Assessment.evaluate plan observations)
  let selectedText (snapshot : Assessment.Snapshot) (source : SourceData.SourceSelection) : Option String :=
    (snapshot.registry.documents.find? (·.key == source.selectedDocumentKey)).map (·.text)
  let snap1 ← captureBuild build1
  let some md1 := build1.sources.find? (·.format == `markdown) | throwError "Missing build 1 md source"
  let some rust1 := build1.sources.find? (·.context.system == some `rust) | throwError "Missing build 1 rust source"
  let some md2 := build2.sources.find? (·.format == `markdown) | throwError "Missing build 2 md source"
  let some rust2 := build2.sources.find? (·.context.system == some `rust) | throwError "Missing build 2 rust source"
  ensure (selectedText snap1 md1 == some "# Heading\n  second\n" &&
    selectedText snap1 rust1 == some "fn example() {\n  let x = 1;\n}\n")
    s!"Indented fence build selected wrong body: {repr snap1.registry.documents}"
  let mut approvals : Array Validation.ReviewJudgment := #[]
  let mut selections : Array Validation.ReviewSelection := #[]
  for source in #[md1, rust1] do
    let req := review source
    let some binding := snap1.registry.bindingFor req
      | throwError "Missing build 1 review binding for {repr req}"
    let id := Name.str source.format "indentApproval"
    approvals := approvals.push {
      id, requirement := req, binding
      observation := {
        criterion := `statementCorrespondence
        reviewer := `MockReviewer
        outcome := .passed
        explanation := "Approved indented fence build" } }
    selections := selections.push { requirement := req, judgment := some id }
  let approved1 ← captureBuild build1 approvals selections
  for source in #[md1, rust1] do
    let res := approved1.registry.localResult (review source)
    ensure res.complete s!"Saved approval did not complete indented fence build: {repr res}"
  let snap2 ← captureBuild build2 approvals selections
  ensure (selectedText snap2 md2 == some "# Heading\n    second\n" &&
    selectedText snap2 rust2 == some "fn example() {\n    let x = 1;\n}\n")
    s!"Column-zero fence build selected wrong body: {repr snap2.registry.documents}"
  for (s1, s2) in #[(md1, md2), (rust1, rust2)] do
    let req := review s2
    let some b1 := snap1.registry.bindingFor (review s1) | throwError "Missing build 1 binding"
    let some b2 := snap2.registry.bindingFor req | throwError "Missing build 2 binding"
    let res := snap2.registry.localResult req
    ensure (b1 != b2 && !res.complete && res.diagnostics.any (·.code == DiagnosticCode.staleContent))
      s!"Saved approval from indented fence survived indentation change on {s2.format}: b1={b1}, b2={b2}, res={repr res}"

-- Display paths cannot grant a module ownership of an inline declaration.
run_cmd liftTermElabM do
  let env ← getEnv
  let path := "unqualified-old-file.lean"
  let native := ``CaptureFenceOwner.unrelatedNative
  let owner := `VersoBlueprintTests.BlueprintRealizationCapture.FenceOwner
  let labels := #[
    ("capture.inlineOwnerMissing", Name.anonymous),
    ("capture.inlineOwnerMismatch", ← getMainModule),
    ("capture.inlineOwnerMatched", owner)]
  try
    for (label, moduleName) in labels do
      let label := Name.mkSimple label
      let selection : SourceData.SourceSelection := {
        destination := ⟨⟨label, `blueprintFixtures, `lean⟩, none⟩
        document := ⟨⟨some `lean, `blueprintFixtures⟩, path⟩
        source := .found { path, range := default }
        payload := .leanInline { moduleName, definedDefs := #[{ kind := .defn, name := native }] } }
      let some _ ← Environment.contribute label { introduces := true, sources := #[selection] }
        | throwError "Inline test registration rejected"
    let raw ← resolvedRaw
    let plan := Capture.plan { raw with
      nodes := raw.nodes.filter (fun (label, _) => labels.any (fun entry => label == Name.mkSimple entry.1)),
      authored := #[] }
    let observations ← obtain (← Capture.observe plan)
    let snapshot ← obtain (Assessment.evaluate plan observations)
    for (label, moduleName) in labels do
      let view := snapshot.assessmentFor (Name.mkSimple label)
      let issue := snapshot.sourceDiagnostics.nodes.any fun (node, diagnostic) =>
        node == Name.mkSimple label &&
          diagnostic.code == (if moduleName.isAnonymous then "invalid-source-request" else "source-association-unavailable") &&
          diagnostic.subject == native.toString
      let accepted := moduleName == owner
      ensure (issue == !accepted && view.isComplete == accepted &&
        (snapshot.registry.localResult (implementationKey label native)).complete == accepted)
        s!"Capture did not enforce the typed inline source owner for {label}"
  finally
    setEnv env

-- Module DocumentKeys preserve the typed distinction even when pretty-printing collides.
run_cmd liftTermElabM do
  let env ← getEnv
  let atomic := Name.mkSimple "foo.bar»"
  let nested := Name.str (Name.mkSimple "foo") "bar»"
  ensure (atomic != nested && atomic.toString == nested.toString) "Expected ambiguous printed module names"
  let documentKey (moduleName : Name) : TermElabM DocumentKey := do
    setEnv (env.setMainModule moduleName)
    let source ← Environment.sourceAt `moduleKeyFixture `blueprintFixtures (some `statement) none `verso
      (.text "module key fixture") .missing
    return source.document
  try
    let atomicKey ← documentKey atomic
    let nestedKey ← documentKey nested
    ensure (atomicKey.context == nestedKey.context && atomicKey.path != nestedKey.path &&
      atomicKey.context.system.isNone && atomicKey.provider == `lean)
      "Distinct typed module names selected the same logical document path"
  finally
    setEnv env

-- Source-association diagnostics retain typed ownership and readable subjects. They appear
-- on the owning non-Lean node's assessment and do not leak to another node.
run_cmd liftTermElabM do
  let state ← Environment.resolvedState
  let label := Name.mkSimple "storage.source"
  let .some registered := state.inventory.get? label | throwError "Missing foreign-source diagnostic fixture"
  let destination : SourceData.SourceDestination := ⟨⟨label, `rocqTranslation, `rocq⟩, some `implementation⟩
  let .some source := registered.sources.find? (·.destination == destination)
    | throwError "Missing arbitrary non-Lean source for diagnostic fixture"
  let source := { source with source := Data.SourceLocationResult.unavailable "test source range unavailable" }
  let selected : Data.NodeInventory := { registered with
    sources := #[source], authoredUses := #[], inferredUses := #[], nativeAssociations := #[] }
  let unrelatedLabel := `capture.diagnosticUnrelated
  let unrelated : Data.NodeInventory := { registered with
    sources := #[], authoredUses := #[], inferredUses := #[], nativeAssociations := #[] }
  let pending := ({} : NameSet).insert label |>.insert unrelatedLabel
  let raw : Capture.Raw := {
    nodes := #[(label, selected), (unrelatedLabel, unrelated)]
    registered := pending, facts := [], authored := #[], initialIssues := #[] }
  let plan := Capture.plan raw
  let observations ← obtain (← Capture.observe plan)
  let snapshot ← obtain (Assessment.evaluate plan observations)
  let diagnostics (node : Name) := snapshot.sourceDiagnosticsFor node
  let hasUnavailableSource (items : Array Diagnostic) := items.any fun item =>
    item.code == "source-association-unavailable"
  ensure (hasUnavailableSource (diagnostics label))
    "Owning non-Lean node dropped its unavailable source-location diagnostic"
  ensure (!(hasUnavailableSource (diagnostics unrelatedLabel)))
    "Unavailable non-Lean source diagnostic leaked to an unrelated node"
  ensure ((diagnostics label).any fun item =>
    item.subject == "«storage.source»/rocqTranslation/rocq/implementation")
    "Source-association diagnostic exposed an opaque identity instead of its readable destination"
  ensure (snapshot.frontier.sourceDiagnostics.any fun entry =>
    entry.node == label && entry.diagnostic.code == "source-association-unavailable")
    "Frontier snapshot omitted the owning node's source-association diagnostic"
  -- Injected diagnostic metadata only: the admitted registry and all actual
  -- observations are unchanged. Equal paths in different contexts are distinct.
  let documentIssue : Diagnostic := {
    code := "test-document-failure", subject := "provider input", message := "Injected document failure" }
  for (document, belongs) in #[(source.selectedDocumentKey, true),
      ({ source.selectedDocumentKey with context := { source.context with project := `unrelatedProject } }, false)] do
    let scopedSnapshot := snapshot.withSourceDiagnostics { documents := #[(document, documentIssue)] }
    let errors := scopedSnapshot.sourceDiagnosticsFor label
    ensure (errors.contains documentIssue == belongs)
      "Document diagnostics did not use the full system/project/path identity"
    ensure (scopedSnapshot.frontier.sourceDiagnostics.any (fun entry =>
      entry.node == label && entry.diagnostic == documentIssue) == belongs)
      "Frontier sourceDiagnostics did not match scoped node document diagnostics"
    ensure (scopedSnapshot.frontier.sourceDiagnostics.any (fun entry =>
      entry.node.isAnonymous && entry.document == some document && entry.diagnostic == documentIssue) == !belongs)
      "Unattached document diagnostic must retain its DocumentKey under .anonymous in frontier.sourceDiagnostics"
    ensure (scopedSnapshot.diagnostics.contains documentIssue)
      "An unattached document error disappeared from the aggregate capture diagnostics"
  -- Two distinct unattached DocumentKeys carrying identical errors must not collapse,
  -- and must survive persisted Frontier.Snapshot JSON round-trip.
  let docA : DocumentKey := { context := Context.forSystem `rocq `PackageA, path := "missing.v" }
  let docB : DocumentKey := { context := Context.forSystem `rocq `PackageB, path := "missing.v" }
  let multiDocSnapshot := snapshot.withSourceDiagnostics { documents := #[(docA, documentIssue), (docB, documentIssue)] }
  let (_, exported, _) := multiDocSnapshot.completionWithFrontier
  let decodedFrontier ← obtain (fromJson? (α := Informal.Frontier.Snapshot) (toJson exported))
  let unattachedRows := decodedFrontier.sourceDiagnostics.filter (·.diagnostic == documentIssue)
  ensure (unattachedRows.size == 2 &&
    unattachedRows.any (fun r => r.node.isAnonymous && r.document == some docA) &&
    unattachedRows.any (fun r => r.node.isAnonymous && r.document == some docB))
    "Distinct unattached document failures must stay distinct through persisted frontier JSON round-trip"
  -- Document keys whose Lean names fail JSON round-trip must be rejected by capture.
  for badProject in #[Name.mkSimple "foo.bar»", Name.str (.mkSimple "foo") "bar»"] do
    let badDoc : DocumentKey := { context := Context.forSystem `rocq badProject, path := "missing.v" }
    let issues := Informal.Frontier.publicKeyIssues snapshot.registry #[badDoc]
    ensure (issues.any (·.code == DiagnosticCode.unsupportedPublicFrontierKey))
      s!"Unroundtrippable document key project {badProject} must be rejected by Frontier.publicKeyIssues"
    let badRaw : Capture.Raw := {
      raw with
      nodes := #[(label, { selected with
        sources := selected.sources.map fun s =>
          { s with document := { s.document with context := { s.document.context with project := badProject } } } })]
    }
    let badPlan := Capture.plan badRaw
    let badObs ← obtain (← Capture.observe badPlan)
    match Assessment.evaluate badPlan badObs with
    | .ok _ => throwError s!"Capture admitted an unroundtrippable document key project {badProject}"
    | .error captureIssues =>
      ensure (captureIssues.any (·.code == DiagnosticCode.unsupportedPublicFrontierKey))
        s!"Expected unsupported-public-frontier-key for {badProject}, got {repr captureIssues}"

-- Prose selections take their text from the compiled syntax, not from a file
-- read at capture. With a reader that fails for every path, a prose-only
-- realization keeps its exact selected text, selected document key and binding.
run_cmd liftTermElabM do
  let state ← Environment.resolvedState
  let label := Name.mkSimple "storage.source"
  let .some registered := state.inventory.get? label | throwError "Missing prose source fixture"
  let proseSources := registered.sources.filter fun source => source.payload matches .prose ..
  let some prose := proseSources[0]? | throwError "Missing directive prose source"
  let some role := prose.destination.role | throwError "Directive prose needs a role"
  let model := prose.destination.realization.keyFor role
  let review : RequirementKey := .named (.realization model) `correspondence
  let raw : Capture.Raw := {
    nodes := #[(label, { registered with sources := proseSources, authoredUses := #[], inferredUses := #[], nativeAssociations := #[] })]
    registered := ({} : NameSet).insert label, facts := [], initialIssues := #[]
    authored := #[{
      provenance := { id := `proseOnlyReview, moduleName := ← getMainModule, source := ← getFileName }
      project := `blueprintFixtures
      authored := { requirements := #[{ key := review, expected := .review `statementCorrespondence `MockReviewer }] } }] }
  let plan := Capture.plan raw
  ensure plan.documents.isEmpty "A prose-only realization must not request a source document"
  let captureWith (reader : System.FilePath → IO String) : TermElabM Assessment.Snapshot := do
    let observations ← obtain (← Capture.observe plan reader)
    obtain (Assessment.evaluate plan observations)
  let real ← captureWith IO.FS.readFile
  let unreadable ← captureWith fun path => throw (IO.userError s!"injected unreadable source {path}")
  let expectedText ← obtain prose.selectedText
  let selected (snapshot : Assessment.Snapshot) :=
    snapshot.registry.documents.find? (·.key == prose.selectedDocumentKey)
  ensure (!expectedText.trimAscii.isEmpty && (selected real).map (·.text) == some expectedText &&
    selected unreadable == selected real &&
    (unreadable.registry.realization? model).map (·.documents) == some #[prose.selectedDocumentKey] &&
    (real.registry.bindingFor review).isSome &&
    unreadable.registry.bindingFor review == real.registry.bindingFor review &&
    unreadable.diagnostics == real.diagnostics)
    "A prose selection must keep its compiled text, selected key and binding when no source file can be read"

-- A plain native declaration is prepared from the compiled environment, not from
-- its owning file. With a reader that fails for every path, a node with a plain
-- native theorem (no doc-comment prose, no inline block) keeps the same native
-- check results, realization completion and bindings as under the real reader.
run_cmd liftTermElabM do
  let state ← Environment.resolvedState
  let label := Name.mkSimple "capture.complete"
  let .some registered := state.inventory.get? label | throwError "Missing plain native fixture"
  let proofModel := (⟨label, `blueprintFixtures, `lean, `proof⟩ : RealizationKey)
  let review : RequirementKey := .named (.realization proofModel) `proofReview
  let raw : Capture.Raw := {
    nodes := #[(label, { registered with sources := #[], authoredUses := #[], inferredUses := #[] })]
    registered := ({} : NameSet).insert label, facts := [], initialIssues := #[]
    authored := #[{
      provenance := { id := `plainNativeReview, moduleName := ← getMainModule, source := ← getFileName }
      project := `blueprintFixtures
      authored := { requirements := #[{ key := review, expected := .review `proofCorrespondence `MockReviewer }] } }] }
  let plan := Capture.plan raw
  ensure (plan.documents.isEmpty && plan.documented.isEmpty && !plan.native.isEmpty)
    "The control must request only plain native declarations"
  let captureWith (reader : System.FilePath → IO String) : TermElabM Assessment.Snapshot := do
    let observations ← obtain (← Capture.observe plan reader)
    obtain (Assessment.evaluate plan observations)
  let real ← captureWith IO.FS.readFile
  let unreadable ← captureWith fun path => throw (IO.userError s!"injected unreadable source {path}")
  let checks (snapshot : Assessment.Snapshot) := reprStr (snapshot.nativeChecks.map fun checked =>
    (checked.declaration, checked.roles, checked.statement, checked.body, checked.status))
  let completion (snapshot : Assessment.Snapshot) := snapshot.registry.realizations.map fun model =>
    (model.key, (snapshot.registry.resultFor (.realization model.key)).status)
  let bindings (snapshot : Assessment.Snapshot) := snapshot.registry.requirements.map fun requirement =>
    (requirement.key, snapshot.registry.bindingFor requirement.key)
  ensure ((real.registry.resultFor (.realization proofModel)).complete && (real.registry.bindingFor review).isSome &&
    real.registry.documents.isEmpty && real.diagnostics.isEmpty)
    "The plain native control must complete its proof realization without any source document"
  ensure (checks unreadable == checks real && completion unreadable == completion real &&
    bindings unreadable == bindings real && unreadable.diagnostics == real.diagnostics)
    "A plain native declaration must keep its checks, completion and bindings when no source file can be read"
  let mirror := Name.mkSimple "capture.plainMirror"
  let mirrorNode := { registered with
    sources := #[], authoredUses := #[], inferredUses := #[]
    nativeAssociations := registered.nativeAssociations.map fun association => { association with
      realization := { association.realization with node := mirror }
      reference := (association.reference.mapBinding fun b => { b with
        provenance := .inWorkspace `WrongMirrorOwner "definitely-missing.lean" }) } }
  let duplicate := Capture.plan { raw with
    nodes := raw.nodes.push (mirror, mirrorNode), registered := raw.registered.insert mirror }
  let duplicateObservations ← obtain (← Capture.observe duplicate)
  let duplicateSnapshot ← obtain (Assessment.evaluate duplicate duplicateObservations)
  ensure (duplicate.checks.size == 2 && duplicateObservations.checks.size == 1 &&
    duplicateSnapshot.nativeChecks.size == 1 &&
    (duplicateSnapshot.assessmentFor label).isComplete &&
    !(duplicateSnapshot.assessmentFor mirror).isComplete &&
    duplicateSnapshot.sourceDiagnostics.nodes.any (·.1 == mirror))
    "One shared native check must retain owner-specific source availability and completion"

-- A plain native declaration is captured using only its compiled owner and
-- ranges, even with a reader that rejects every path.
run_cmd liftTermElabM do
  let state ← Environment.resolvedState
  let label := Name.mkSimple "storage.native"
  let owner := `VersoBlueprintTests.BlueprintCanonicalSourcePersistence.Owner
  let .some registered := state.inventory.get? label | throwError "Missing imported plain native fixture"
  for provenance in [Informal.Data.ExternalDeclProvenance.outWorkspace owner none, .unknown] do
    let associations := registered.nativeAssociations.map fun association => { association with
      reference := (association.reference.mapBinding fun b => { b with provenance := provenance }) }
    ensure (!associations.isEmpty && associations.all (·.reference.provenance.sourcePath?.isNone))
      "The control must record no owning source path"
    let raw : Capture.Raw := {
      nodes := #[(label, { registered with sources := #[], authoredUses := #[], inferredUses := #[], nativeAssociations := associations })]
      registered := ({} : NameSet).insert label, facts := [], authored := #[], initialIssues := #[] }
    let plan := Capture.plan raw
    let observations ← obtain (← Capture.observe plan fun _ => throw (IO.userError "Unexpected source read"))
    let snapshot ← obtain (Assessment.evaluate plan observations)
    let implementation := (⟨label, `blueprintFixtures, `lean, `implementation⟩ : RealizationKey)
    ensure (!observations.native.isEmpty && observations.native.all (fun entry =>
      entry.request.moduleName? == provenance.moduleName? && entry.result.toOption.any (·.moduleName == owner)) && snapshot.diagnostics.isEmpty &&
      (snapshot.registry.resultFor (.realization implementation)).complete)
      "A plain native declaration must complete without a source read"

-- Docstrings from Lean fences and incremental documents come from the same
-- compiled metadata as top-level declarations.
run_cmd liftTermElabM do
  let raw ← resolvedRaw
  for (label, comment) in #[("capture.fencedAttribute", "A fenced declaration owns this 𝒫 comment."),
      ("capture.incrementalFencedAttribute", "An own comment in an incremental document.")] do
    let label := Name.mkSimple label
    let some (_, node) := raw.nodes.find? (·.1 == label) | throwError "Missing fenced declaration"
    let some source := node.sources.find? (·.ownDocstring.isSome) | throwError "Missing compiled docstring"
    let plan := Capture.plan { raw with nodes := #[(label, node)], facts := raw.facts.filter (·.label == label) }
    let observed ← obtain (← Capture.observe plan fun _ => throw (IO.userError "Unexpected source read"))
    let snapshot ← obtain (Assessment.evaluate plan observed)
    ensure (observed.documents.isEmpty && snapshot.sourceDiagnostics.nodes.isEmpty &&
      (snapshot.registry.document? source.selectedDocumentKey).any (·.text.trimAscii.toString == comment))
      "A fenced definition lost its direct compiled docstring"

-- Specifications remain independently authored, with all producer sites retained.
def expectedTrue : Prop := True
def expectedFalse : Prop := False

namespace ScopedSource
scoped notation "scopedSourceTruth" => True
end ScopedSource

open scoped _root_.RealizationCaptureFixture.ScopedSource in
def expectedScoped : Prop := scopedSourceTruth

set_option pp.universes true in
def expectedOption : Prop := True

open scoped _root_.RealizationCaptureFixture.ScopedSource in
set_option pp.universes true in
def expectedNested : Prop := scopedSourceTruth

section
open scoped _root_.RealizationCaptureFixture.ScopedSource
def expectedModuleOpen : Prop := scopedSourceTruth
end

-- Actual owned propositions and native proof, through ordinary authoring and
-- capture. The compiled declaration retains both original ranges.
run_cmd liftTermElabM do
  let originalEnv ← getEnv
  for expected in #[``expectedTrue, ``expectedOption, ``expectedModuleOpen,
      ``expectedScoped, ``expectedNested] do
    try
      Authoring.configureProject `blueprintFixtures
      Authoring.expectNative `sourceWrapper (Name.mkSimple "capture.complete") expected
      let snapshot ← obtain (← Assessment.run)
      ensure ((snapshot.registry.resultForRequirement
        (goalKey "capture.complete")).complete)
        s!"Owned expected proposition lost its exact source association: {expected}"
      let some ranges ← findDeclarationRanges? expected
        | throwError "Missing original expected-proposition ranges"
      ensure (ranges.range.pos.line > 0 && ranges.selectionRange.pos.line > 0)
        "Compiled specification must retain named declaration ranges"
    finally
      setEnv originalEnv

run_cmd liftCoreM <| Authoring.configureProject `blueprintFixtures
run_cmd liftCoreM <| Authoring.expectNative `expectedComplete (Name.mkSimple "capture.complete") `RealizationCaptureFixture.expectedTrue

-- Withdraw only the native attachment. The independent request still names
-- the same proof role, without adding content or a policy to this node.
run_cmd liftTermElabM do
  let label := Name.mkSimple "capture.complete"
  let target : RealizationKey := ⟨label, `blueprintFixtures, `lean, `proof⟩
  let goal := goalKey "capture.complete"
  let raw ← resolvedRaw
  let some (_, node) := raw.nodes.find? (·.1 == label) | throwError "Missing goal fixture"
  let raw := { raw with
    nodes := #[(label, node)]
    facts := raw.facts.filter (·.label == label)
    authored := raw.authored.filter fun record => record.nativeGoals.any (·.1 == label) }
  let absent := { raw with facts := [], nodes := #[(label, { node with
    nativeAssociations := #[], sources := #[], authoredUses := #[], inferredUses := #[], planning := #[] })] }
  let plan := Capture.plan absent
  let observations ← obtain (← Capture.observe plan)
  let pending ← obtain (Assessment.evaluate plan observations)
  let r := pending.registry
  let some request := r.requirement? goal | throwError "Lost the request with its witness"
  let .proofTarget requested := request.expected | throwError "Expected an independent proof target"
  -- A proof request names a realization. Any other subject is rejected, never dropped.
  let elsewhere := { r.contributions with requirements := r.contributions.requirements.map fun c =>
    if c.value.key == goal then { c with value.key := .named (.translation (.authored target.origin `elsewhere)) `expectedProof }
    else c }
  match Translations.admit elsewhere with
  | .error issues =>
    ensure (issues.any (·.code == DiagnosticCode.invalidRequirement)) "Wrong diagnostic for a misplaced proof request"
  | .ok _ => throwError "A proof request on a non-realization subject was admitted"
  ensure (r.realizations.isEmpty && r.evidence.isEmpty && (r.bindingFor goal).isNone &&
    (r.resultForRequirement goal).status == .pending && pending.diagnostics.isEmpty &&
    pending.frontier.actions.map (·.action) == #[.createTarget target])
    "A goal should create work with no plan, policy, content, evidence or missing-source warning"
  -- Applying policy to the same target must preserve its source and citation
  -- gates. A second unguarded creation action would incorrectly bypass them.
  let prose := { target with format := `verso, role := `statement }
  let doc : DocumentKey := ⟨Context.prose target.origin, "test.verso"⟩
  let source : Contribution Realization := {
    value := { key := prose, context := doc.context, body := .materialized #[] #[doc] }
    provenance := { id := `prose, moduleName := `test } }
  let policy : TranslationPolicy := {
    kind := .formalization, sourceOrigin := target.origin, sourceFormat := `verso
    targetOrigin := target.origin, targetFormat := `lean }
  let policyInput : Translations.Input := { r.contributions with
    documents := #[{ value := { key := doc, format := `verso, text := "Claim" }
                     provenance := { id := `document, moduleName := `test } }]
    realizations := #[source] }
  let statementOnly := #[(target.base, #[`statement])]
  let control ← obtain (Policies.expand { policyInput with
    baseClassifications := statementOnly, requirements := #[] } #[policy] {})
  ensure (!(control.destinationRoles.get target.base).proof)
    "A statement alone must not request a proof"
  for classifications in #[#[], statementOnly] do
    let expanded ← obtain (Policies.expand { policyInput with
      baseClassifications := classifications } #[policy] {})
    let registry ← obtain (Translations.admit expanded.input)
    ensure (registry.contributions.baseClassifications == classifications &&
        (registry.realization? target).isNone)
      "A proof request must preserve the observed roles and leave the witness absent"
    let actions (uses : Array Frontier.UseEdge) :=
      (Frontier.capture registry uses {} expanded.policyOverrides expanded.destinationRoles).1.actions.filter
        (·.action == .createTarget target)
    ensure ((actions #[]).map (·.anchors) == #[#[prose]])
      "An explicit requirement must share the policy creation action"
    let citation : Frontier.UseEdge := {
      source := prose, authoredSelector := .bare `other .statement, selectedTargets := #[]
      edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular
      defaultVisible := true }
    ensure (actions #[citation]).isEmpty "A proof request bypassed an unresolved policy citation"
  let display := (RealizationDisplay.Index.build r pending.specificationNames).node label
  let #[shown] := display.proofTargets | throwError "A request without a witness must be visible"
  ensure (display.realizations.isEmpty && shown.ref.key == goal &&
    shown.specifications == #["RealizationCaptureFixture.expectedTrue"] &&
    display.explanations.any (fun row => row.kind == "proof-target" && row.start == some shown.ref))
    "The pending proof must be addressable by goal and specification without a fictitious realization"
  let decoded ← obtain (fromJson? (α := RealizationDisplay.Node) (toJson display))
  ensure (decoded == display) "Proof demand changed during round trip"
  let mismatched := { observations with goals := observations.goals.map fun entry =>
    { entry with result := .ok { requested with context := Context.forSystem `lean `Other } } }
  match Assessment.evaluate plan mismatched with
  | .error issues => ensure (issues.any (·.code == "mismatched-observation")) "Wrong goal ownership diagnostic"
  | .ok _ => throwError "A request borrowed a checked specification from another project"
  match Assessment.evaluate plan { observations with goals := #[] } with
  | .error issues => ensure (issues.any (·.code == "missing-observation")) "Wrong absent goal diagnostic"
  | .ok _ => throwError "A pending goal still requires validation"
  let filledPlan := Capture.plan raw
  let filled ← obtain (Assessment.evaluate filledPlan (← obtain (← Capture.observe filledPlan)))
  let some bound := filled.registry.requirement? goal | throwError "Changed identity on attachment"
  let .proof checked _ := bound.expected | throwError "Missing bound proof"
  ensure (checked == requested && (filled.registry.resultForRequirement goal).complete &&
    (filled.registry.bindingFor goal).isSome && !filled.frontier.actions.any (·.action == .createTarget target))
    "The same goal must check its attached witness and retire its creation action"
  let withdrawn ← obtain (Assessment.evaluate plan observations)
  ensure (withdrawn.registry.contributions == r.contributions)
    "Removing a witness must recover the original request without stale evidence"
  let noDemand := Capture.plan { absent with authored := #[] }
  let empty ← obtain (Assessment.evaluate noDemand {})
  ensure (empty.registry.requirements.isEmpty && empty.frontier.actions.isEmpty)
    "An unrequested address alone cannot introduce work"
  let #[item] := pending.completionItems | throwError "A missing proof is one obligation"
  ensure (item.request == .requirement goal && item.result.status == .pending &&
      pending.completionIndex.byNode[label]? == some ⟨0, 1⟩ &&
      !pending.completionIndex.progress.blueprint.complete &&
      filled.completionItems.any (fun i => i.request == item.request && i.result.complete) &&
      filled.completionIndex.progress.blueprint.complete &&
      withdrawn.completionItems == pending.completionItems &&
      !empty.completionIndex.progress.blueprint.assessed)
    "The goal must keep its identity through attachment and withdrawal without becoming optional"
  let unknown := Capture.plan { absent with nodes := #[] }
  match ← Capture.observe unknown with
  | .error issues => ensure (issues.any (·.code == DiagnosticCode.missingNode)) "Wrong missing node diagnostic"
  | .ok _ => throwError "A goal must not introduce its own node"

run_cmd liftTermElabM do
  let plan := Capture.plan (← resolvedRaw)
  let observations ← obtain (← Capture.observe plan)
  let snapshot ← obtain (Assessment.evaluate plan observations)
  ensure ((snapshot.registry.resultForRequirement (goalKey "capture.complete")).complete)
    "Independently authored expected proposition did not check"
  let replay ← obtain (Assessment.evaluate plan { observations with
    specifications := observations.specifications.reverse, expected := observations.expected.reverse })
  ensure (replay.registry.contributions == snapshot.registry.contributions)
    "Expected-goal table order changed provenance, goal documents or bindings"
  let rejects (code : String) (batch : Capture.Observations) : TermElabM Unit := do
    match Assessment.evaluate plan batch with
    | .ok _ => throwError "Malformed authored observation batch was admitted"
    | .error issues => ensure (issues.any (·.code == code)) s!"Wrong authored batch rejection: {repr issues}"
  rejects "missing-observation" { observations with specifications := #[] }
  rejects "missing-observation" { observations with expected := #[] }
  let some expected := observations.expected[0]? | throwError "Missing expected-goal result control"
  let originalChecked ← obtain expected.result
  let semanticDiagnostic : Diagnostic := {
    code := "semantic-context-unavailable"
    subject := "Unrelated.TransitiveDependency"
    message := "Injected failure for diagnostic propagation control" }
  let failingSemantics : NativeLean.SemanticContext := fun _ _ _ => pure (.error semanticDiagnostic)
  let checkedWithoutContext ← obtain (← NativeLean.check `blueprintFixtures
    originalChecked.observation.witness (mkCIdent expected.request.expected) #[] failingSemantics)
  ensure (checkedWithoutContext.semanticContext.isNone &&
    checkedWithoutContext.semanticDiagnostics == #[semanticDiagnostic])
    "Native expected-goal check dropped its semantic-context failure"
  let failedSemantics : Capture.Observations := { observations with
    expected := observations.expected.modify 0 fun entry => { entry with result := .ok checkedWithoutContext } }
  let preserved ← obtain (Assessment.evaluate plan failedSemantics)
  ensure (preserved.diagnostics.contains semanticDiagnostic)
    "Expected-proof semantic-context failure was dropped during capture evaluation"
  let assertScoped (snapshot : Assessment.Snapshot) (diagnostic : Diagnostic) : TermElabM Unit := do
    for (label, belongs) in #[("capture.complete", true), ("capture.admitted", false)] do
      let errors := snapshot.sourceDiagnosticsFor (Name.mkSimple label)
      ensure (errors.contains diagnostic == belongs)
        "Transitive semantic failure lost its owning node or leaked to a sibling in the same source file"
  assertScoped preserved semanticDiagnostic
  -- Generic provider subjects must be scoped by the request too. These are
  -- injected failures, not fabricated successful validation observations.
  let genericDiagnostic := { semanticDiagnostic with subject := "native" }
  let genericFailure := { checkedWithoutContext with semanticDiagnostics := #[genericDiagnostic] }
  let generic ← obtain (Assessment.evaluate plan { observations with
    expected := observations.expected.modify 0 fun entry => { entry with result := .ok genericFailure } })
  assertScoped generic genericDiagnostic
  let nativeFailure := { observations with native := observations.native.map fun entry =>
    if entry.request.name != ``complete then entry else
      { entry with result := entry.result.map fun prepared => { prepared with
        semanticContext := none, statementContext := none, semanticDiagnostics := #[semanticDiagnostic] } } }
  let native ← obtain (Assessment.evaluate plan nativeFailure)
  assertScoped native semanticDiagnostic
  rejects "duplicate-observation" { observations with expected := observations.expected.push expected }
  -- An answer to a request this plan does not make is ignored.
  let unrequestedAnswer := { expected with request := { expected.request with expected := `unrequestedExpectation } }
  let unrequested ← obtain (Assessment.evaluate plan
    { observations with expected := observations.expected.push unrequestedAnswer })
  ensure (unrequested.registry.contributions == snapshot.registry.contributions)
    "An unrequested expected-goal answer changed the snapshot"
  -- The request identifies its witness. Compiled goal answers carry no documents.
  let wrongWitness := { expected.request.witness with native := "Other.witness" }
  rejects "missing-observation" { observations with expected := observations.expected.modify 0 fun entry =>
    { entry with request := { entry.request with witness := wrongWitness } } }
  let unrelated : DocumentKey := ⟨⟨some `rocq, `unrequested⟩, "foreign.v"⟩
  rejects "mismatched-observation" { observations with expected := observations.expected.modify 0 fun entry =>
    { entry with result := .ok { originalChecked with goal := { originalChecked.goal with documents := #[unrelated] } } } }
  rejects "missing-observation" { observations with specifications := observations.specifications.modify 0 fun entry =>
    { entry with request := { entry.request with expected := `wrongSpecification } } }
  let env ← getEnv
  try
    Authoring.expectNative `competingExpectation (Name.mkSimple "capture.complete") `RealizationCaptureFixture.expectedFalse
    match ← Assessment.run with
    | .ok _ => throwError "Competing specification was silently overwritten"
    | .error issues => ensure (issues.any (·.code == "semantic-conflict")) s!"Wrong specification rejection: {repr issues}"
  finally setEnv env

-- A compiled specification requires no document observation.
run_cmd liftTermElabM do
  let plan := Capture.plan (← resolvedRaw)
  let reads ← IO.mkRef 0
  let observed ← obtain (← Capture.observe plan (fun _ => do
    reads.modify (· + 1)
    throw (IO.userError "Unexpected source read")))
  let snapshot ← obtain (Assessment.evaluate plan observed)
  ensure ((← reads.get) == 0 && observed.documents.isEmpty &&
    (snapshot.registry.resultForRequirement (goalKey "capture.complete")).complete)
    "A compiled expectation must be checked without opening its specification file"

run_cmd liftTermElabM do
  let env ← getEnv
  try
    Authoring.expectNative `ambiguousWitness (Name.mkSimple "capture.grouped") `RealizationCaptureFixture.expectedTrue
    match ← Assessment.run with
    | .ok _ => throwError "Node-level specification silently selected one of multiple declarations"
    | .error issues => ensure (issues.any (·.code == "ambiguous-native-expectation")) "Wrong multi-witness diagnostic"
  finally setEnv env

private def withDifferentRange (association : SourceData.NativeAssociation) :
    TermElabM SourceData.NativeAssociation := do
  let some ranges ← findDeclarationRanges? association.reference.requestName
    | throwError "Missing compiled ranges for replay control"
  let range? := if association.reference.range?.isSome then none else some ranges.range.toLspRange
  return { association with reference := association.reference.mapBinding fun b => { b with range? } }

-- Two distinct range snapshots of one declaration must agree when both prepare.
run_cmd liftTermElabM do
  let raw ← resolvedRaw
  let target := Name.mkSimple "capture.complete"
  let some (_, node) := raw.nodes.find? (·.1 == target) | throwError "Missing native source control"
  let #[association] := node.nativeAssociations | throwError "Expected one registered native source"
  let alternate ← withDifferentRange association
  let some alternateRequest := Capture.NativeRequest.ofAssociation? alternate | throwError "Expected bound control"
  let planFor (associations : Array SourceData.NativeAssociation) :=
    Capture.plan { raw with nodes := #[(target, { node with nativeAssociations := associations })], authored := #[] }
  let plan := planFor #[association, alternate]
  let reversed := planFor #[alternate, association]
  let observed ← obtain (← Capture.observe plan)
  ensure (observed.native.size == 2 && observed.native.all (·.result.isOk) &&
    observed.native.any (·.request == alternateRequest))
    "Sibling control must exercise distinct successful source requests for one declaration"
  let proofKey := key "capture.complete" ``complete
  let snapshot ← obtain (Assessment.evaluate plan observed)
  ensure (!snapshot.diagnostics.any (·.code == "source-unavailable") &&
    (snapshot.registry.resultForRequirement proofKey).complete)
    "An unreadable recorded owning path blocked a passed native check"
  let reverseControl ← obtain (Assessment.evaluate reversed observed)
  ensure (snapshot.registry.bindingFor proofKey == reverseControl.registry.bindingFor proofKey &&
    (reverseControl.registry.resultForRequirement proofKey).complete)
    "Agreeing source requests changed the proof when reordered"
  for change in #[
      (fun (source : NativeSource.Prepared) => { source with roles := #[`statement] }),
      (fun source => { source with statementContext := some "changed statement descriptor" }),
      (fun source => { source with semanticContext := some "changed body descriptor" })] do
    let changed := { observed with native := observed.native.map fun answer =>
      if answer.request == alternateRequest then
        { answer with result := answer.result.map change }
      else answer }
    let first ← obtain (Assessment.evaluate plan changed)
    let second ← obtain (Assessment.evaluate reversed { changed with native := changed.native.reverse })
    for disputed in #[first, second] do
      let view := disputed.assessmentFor target
      ensure (!view.statementLocallyComplete && view.proof.any (!·.isLocallyComplete) && (disputed.registry.requirement? proofKey).isSome &&
        !(disputed.registry.localResult proofKey).complete &&
        !(disputed.registry.resultForRequirement proofKey).complete)
        "Conflicting sibling answers removed or completed a native requirement"
      ensure (disputed.sourceDiagnostics.nodes.any fun (label, diagnostic) =>
        label == target && diagnostic.code == "ambiguous-source" && diagnostic.subject == (toString ``complete))
        "Conflicting sibling answers lost their scoped owning-source diagnostic"
    ensure (first.sourceDiagnostics == second.sourceDiagnostics &&
      first.registry.bindingFor proofKey == second.registry.bindingFor proofKey)
      "Reordering conflicting siblings selected a different native source"

-- A dependency cannot choose between two ordinary custom bases for the same role.
run_cmd liftTermElabM do
  let state ← Environment.resolvedState
  let target := Name.mkSimple "capture.complete"
  let source := Name.mkSimple "capture.dependent"
  let some targetNode := state.inventory.get? target | throwError "Missing complete declaration"
  let some sourceNode := state.inventory.get? source | throwError "Missing proof dependent"
  let #[association] := targetNode.nativeAssociations | throwError "Expected one native attachment"
  let bases : Array RealizationBase := #[⟨target, `firstCustom, `lean⟩, ⟨target, `secondCustom, `lean⟩]
  let targetNode := { targetNode with
    sources := #[]
    nativeAssociations := bases.map fun realization => { association with realization } }
  let sourceNode := { sourceNode with
    sources := #[]
    inferredUses := #[]
    authoredUses := SourceData.usesFor ⟨source, `blueprintFixtures, `lean, `proof⟩ .complete #[{ label := target }] }
  let plan := Capture.plan { (Capture.Raw.ofState state) with
    nodes := #[(target, targetNode), (source, sourceNode)], authored := #[] }
  let observations ← obtain (← Capture.observe plan)
  let snapshot ← obtain (Assessment.evaluate plan observations)
  for base in bases do
    let some proof := snapshot.registry.realization? (base.keyFor `proof)
      | throwError "Missing custom proof realization"
    ensure (proof.declarations.map (·.object.native) == #[toString ``complete])
      "Both ordinary custom bases must own the same checked declaration"
  let #[use] := snapshot.uses | throwError "Expected one dependent proof use"
  let .error diagnostic := use.selected | throwError "Selected a competing origin"
  let proof := key "capture.dependent" ``dependent
  ensure (use.source == source && use.axis == `proof && diagnostic.code == DiagnosticCode.missingRealization && (snapshot.assessmentFor target).isComplete &&
    (snapshot.registry.localResult proof).complete && !(snapshot.registry.resultForRequirement proof).complete)
    "An unqualified dependency must never select a competing origin"
  for base in bases do
    let selected ← obtain (Elaboration.selectNativeTarget snapshot.registry.contributions
      (snapshot.nativeChecks.foldl (fun out check => out.insert check.declaration check)
        ({} : Std.HashMap ObjectKey NativeLean.CheckedDeclaration)) base .complete)
    ensure (selected.size == 1 && selected.all (fun contract => contract.subject.realization? == some (base.keyFor `proof)))
      "An explicit origin did not select its own proof"

-- Authored contracts cannot take over a generated dependency-selection gate.
run_cmd liftTermElabM do
  let env ← getEnv
  try
    let nativeProof := key "capture.dependent" ``dependent
    let selection := RequirementKey.named nativeProof.subject `proof.dependencySelection
    let baseline ← obtain (← Assessment.run)
    let some contract := baseline.registry.requirement? selection
      | throwError "Missing generated dependency-selection gate"
    ensure (contract.expected == .check dependencySelectionValidator)
      "Expected a generated selection check"
    Authoring.stage `dependencyGateCollision { requirements := #[contract] }
    let rejectsCollision (result : Except (Array Diagnostic) Assessment.Snapshot) : TermElabM Unit := do
      let .error issues := result
        | throwError "An authored duplicate took ownership of a generated dependency gate"
      ensure (issues.any fun issue =>
        issue.code == "semantic-conflict" && issue.subject == (toJson selection).compress &&
        issue.provenance.size == 2 && issue.provenance.any (·.generated) && issue.provenance.any (! ·.generated))
        s!"Expected a collision naming both producers, got {repr issues}"
    rejectsCollision (← Assessment.run)
    let raw ← resolvedRaw
    let forged := raw.authored.map fun record =>
      if record.authored.requirements.contains contract then
        { record with provenance.generated := true }
      else record
    ensure ((Environment.authoringRecordIssues forged).any (·.code == "invalid-authoring"))
      "A persisted authoring record cannot mark itself generated"
    let plan := Capture.plan { raw with authored := forged }
    let observations ← obtain (← Capture.observe plan)
    rejectsCollision (Assessment.evaluate plan observations)
  finally setEnv env

-- A Lean source may only contribute a recognized native role.
run_cmd liftTermElabM do
  let raw ← resolvedRaw
  let label := Name.mkSimple "capture.complete"
  let some (_, node) := raw.nodes.find? (·.1 == label) | throwError "Missing native role control"
  let #[association] := node.nativeAssociations | throwError "Expected one native attachment"
  let raw := { raw with nodes := #[(label, { node with sources := #[], authoredUses := #[], inferredUses := #[] })], authored := #[] }
  let observations ← obtain (← Capture.observe (Capture.plan raw))
  let absent := { association with
    placement := `unexpected
    reference := Data.ExternalRef.missing `RealizationCaptureFixture.unclassified }
  let plan := Capture.plan { raw with nodes := #[(label, {
    node with sources := #[], authoredUses := #[], inferredUses := #[], nativeAssociations := #[association, absent] })] }
  let rejectsUnknownRole {α : Type} (result : Except (Array Diagnostic) α) : TermElabM Unit := do
    let .error #[issue] := result | throwError "Expected a single unknown native role diagnostic"
    ensure (issue.code == "unknown-native-role" && issue.subject == (absent.keyFor `unexpected).address)
      s!"Wrong native role rejection: {repr issue}"
  rejectsUnknownRole (← Capture.observe plan)
  ensure (plan.native.all (·.name != absent.reference.written))
    "Unresolved work must never reach the native source provider"
  rejectsUnknownRole (Assessment.evaluate plan observations)

-- A proposition definition genuinely has one statement contract.
@[blueprint "capture.propositionOnly"]
def propositionOnly : Prop := True

-- A proof-shaped key can be authored with either role, but cannot supply an
-- ordinary proof owner for a node whose native declaration is a proposition.
run_cmd liftTermElabM do
  let env ← getEnv
  try
    let node := Name.mkSimple "capture.propositionOnly"
    let realization := (⟨node, `blueprintFixtures, `lean, `proof⟩ : RealizationKey)
    let context : Realizations.Context := ⟨some `lean, `blueprintFixtures⟩
    let witness : ObjectKey := ⟨context, "RealizationCaptureFixture.complete"⟩
    for role in #[`account, `proof] do
      setEnv env
      Authoring.stage `borrowedProofOwner {
        realizations := #[{ key := { realization with role }, context, body := .materialized #[{ object := witness }] #[] }] }
      Authoring.expectNative `borrowedExpectedProof node `RealizationCaptureFixture.expectedTrue
      match ← Assessment.run with
      | .ok snapshot =>
        let goal := goalKey "capture.propositionOnly"
        ensure (role == `account && (snapshot.registry.resultForRequirement goal).status == .pending &&
          (snapshot.registry.bindingFor goal).isNone)
          "An unrelated account cannot discharge the requested proof"
      | .error issues =>
        ensure (role == `proof && issues.any (·.code == "ambiguous-native-expectation"))
          s!"Wrong owner rejection: {repr issues}"
  finally setEnv env

-- A checked sibling cannot certify an absent member on either placement or
-- supply its contract to a dependent label.
run_cmd liftTermElabM do
  let env ← getEnv
  try
    let target := Name.mkSimple "capture.grouped"
    let dependent := Name.mkSimple "capture.groupedDependent"
    let absentName := `RealizationCaptureFixture.absentNative
    let absent : ObjectKey := ⟨⟨some `lean, `blueprintFixtures⟩, absentName.toString⟩
    for (replaced, placement) in #[(``groupedAdmitted, `statement), (``groupedAdmitted, `proof),
        (``groupedComplete, `proof)] do
      setEnv env
      Environment.modify fun state => Id.run do
        let some node := state.inventory.get? target | return state
        let associations := node.nativeAssociations.map fun association =>
          if association.reference.requestName == replaced then
            { association with placement, reference := association.reference.mapBinding fun b => { b with canonical := absentName } }
          else association
        return { state with inventory := state.inventory.insert target { node with nativeAssociations := associations } }
      let snapshot ← obtain (← Assessment.run)
      let missingRole := (⟨target, `blueprintFixtures, `lean, placement⟩ : RealizationKey)
      let missingResult := snapshot.registry.resultFor (.declaration missingRole absent)
      ensure (missingResult.status == .blocked && missingResult.diagnostics.any (·.code == "missing-declaration") &&
        (snapshot.registry.resultFor (.realization missingRole)).status == .blocked)
        "The missing declaration and its enclosing realization must retain blocked availability"
      if replaced == ``groupedAdmitted then
        ensure ((snapshot.registry.resultForRequirement (key "capture.grouped" ``groupedComplete)).complete)
          "The checked sibling must retain its precise passed proof"
      let mixed := snapshot.assessmentFor target
      ensure (mixed.hasMissing && mixed.proof == some (if placement == `statement then .complete else .missing) &&
        !mixed.isComplete)
        "A missing declaration must affect its own role without discrediting a checked proof in a sibling role"
      let frontier := snapshot.frontier
      let stageMap := frontier.actionableStageMap
      let expectedStage := if replaced == ``groupedComplete then some "proof" else none
      ensure (stageMap.get? target == expectedStage && frontier.sourceDiagnostics.any (fun row =>
        row.node == target && row.diagnostic.code == DiagnosticCode.missingDeclaration &&
          row.diagnostic.subject == absent.native))
        "Missing declarations must yield diagnostics while a sibling's ready proof remains actionable"
      let graph := (Graph.buildModel snapshot #[target] (actionableStages := stageMap)).finish "mixed" {}
      ensure (graph.nodes.any (fun node =>
        node.label == target && node.actionableStage == expectedStage &&
        node.statementStatus == (if mixed.statementLocallyComplete then .formalized else .blocked) &&
        node.proofStatus == (if placement == `statement then .formalized else .incomplete)) &&
        (fromJson? (α := Graph.GraphData) (toJson graph)).isOk)
        "The mixed graph node must preserve the exact ready proof action in its wire data"
      let selected := snapshot.uses.filter fun use => use.source == dependent && use.reference.label == target
      ensure (selected.size == 2 && selected.all (fun use =>
        match use.selected with
        | .error diagnostic => diagnostic.code == "missing-declaration" && diagnostic.subject == absent.native
        | .ok _ => false))
        s!"Both use axes must identify the same missing target declaration: {repr selected}"
      let dependentView := snapshot.assessmentFor dependent
      ensure (dependentView.statement == some .waiting && dependentView.proof == some .waiting &&
        dependentView.isLocallyComplete)
        "Failed target selection must block the dependent closure without erasing its local checks"
      let proposition := snapshot.assessmentFor (Name.mkSimple "capture.propositionOnly")
      ensure (proposition.statement == some .complete && !proposition.hasBodyRequirement &&
        proposition.isComplete &&
        (stageMap.get? (Name.mkSimple "capture.propositionOnly")).isNone)
        "A classified proposition definition must retain its legitimate statement-only completion"
  finally setEnv env

-- Rejected imported state cannot escape as a successful partial registry.
run_cmd liftTermElabM do
  let env ← getEnv
  try
    Environment.modify fun state => { state with importedConflicts := #[{
      kind := .node, label := `rejectedImportedNode, reasons := #["explicit negative import control"] }] }
    let before := Environment.informalExt.getState (← getEnv)
    match ← Assessment.run with
    | .ok _ => throwError "Import rejection produced a partial registry"
    | .error issues => ensure (issues.any (·.code == "imported-conflict")) "Lost import rejection"
    ensure (reprStr before == reprStr (Environment.informalExt.getState (← getEnv))) "Rejected capture mutated its input"
  finally setEnv env


-- An independently authored false expectation does not erase a valid native
-- proof or become satisfied merely because that proof checks against its own type.
@[blueprint "capture.wrongExpected"]
theorem wrongExpected : True := True.intro
run_cmd liftCoreM <| Authoring.expectNative `wrongExpectedGoal (Name.mkSimple "capture.wrongExpected") `RealizationCaptureFixture.expectedFalse

run_cmd liftTermElabM do
  let snapshot ← obtain (← Assessment.run)
  let assessment := snapshot.assessmentFor (Name.mkSimple "capture.wrongExpected")
  ensure (assessment.statement == some .complete && assessment.proof == some .unfinished)
    "A failing expectation on the proof realization must be reflected in the proof standing"
  ensure (!(snapshot.registry.resultForRequirement
    (goalKey "capture.wrongExpected")).complete)
    "Wrong expected proposition acquired a completed proof"
  ensure (!(snapshot.frontier.actionableStageMap.contains (Name.mkSimple "capture.wrongExpected")))
    "A wrong expected proposition must not suggest completing an already checked declaration"

-- The actual observation scope restores all three kinds of elaborator state
-- even when an unexpected exception escapes a provider. No provider success is
-- supplied by this test.
run_cmd liftTermElabM do
  let before := Environment.informalExt.getState (← getEnv)
  let sentinel ← mkFreshExprMVar (mkConst ``True)
  let metaBefore ← getMCtx
  let infoBefore ← getInfoState
  let result : Except (Array Diagnostic) Unit ← Capture.withObservationState do
    Environment.modify fun state => { state with authoringRecords := #[] }
    sentinel.mvarId!.assign (mkConst ``True.intro)
    discard <| mkFreshExprMVar (mkConst ``True)
    modifyInfoState fun state => { state with enabled := !state.enabled, trees := {} }
    throwError "deliberate observation exception"
  let .error issues := result | throwError "Observation exception escaped conversion"
  ensure (issues.size == 1 && issues[0]!.code == "capture-failed" &&
    issues[0]!.message == "deliberate observation exception") "Lost observation exception diagnostic"
  ensure (reprStr before == reprStr (Environment.informalExt.getState (← getEnv))) "Exception leaked environment mutation"
  ensure (!(← sentinel.mvarId!.isAssigned) && (← getMCtx).mvarCounter == metaBefore.mvarCounter)
    "Exception leaked metavariable mutation"
  let infoAfter ← getInfoState
  ensure (infoAfter.enabled == infoBefore.enabled && infoAfter.trees.size == infoBefore.trees.size)
    "Exception leaked info-state mutation"

-- Inject Lean's runtime heartbeat exception: this tests the resource-failure
-- boundary, not workload cost, and changes neither counters nor limits.
run_cmd liftTermElabM do
  let envBefore ← getEnv
  let sentinel ← mkFreshExprMVar (mkConst ``True)
  let metaBefore ← getMCtx
  let infoBefore ← getInfoState
  let tracesBefore ← getTraceState
  let caught ← tryCatchRuntimeEx
    (do
      let _ : Except (Array Diagnostic) Unit ← Capture.withObservationState do
        withOptions (·.setBool `trace.blueprint.capture.semantic true) do
          withTraceNode `blueprint.capture.semantic (fun _ => pure "injected observation budget failure") do
            modifyEnv (·.setMainModule `ObservationBudgetTemporary)
            sentinel.mvarId!.assign (mkConst ``True.intro)
            discard <| mkFreshExprMVar (mkConst ``True)
            modifyInfoState fun state => { state with enabled := !state.enabled, trees := {} }
            trace[blueprint.capture.semantic] "provider entered before injected resource exception"
            Core.throwMaxHeartbeat `observationBudgetTest `maxHeartbeats 1000
            return .ok ()
      pure false)
    (fun exception => do
      ensure exception.isMaxHeartbeat "Wrong exception escaped observation"
      pure true)
  ensure caught "Observation converted a resource failure into provider output"
  ensure (unsafe ptrEq envBefore (← getEnv)) "Resource failure leaked environment mutation"
  ensure (!(← sentinel.mvarId!.isAssigned) && (← getMCtx).mvarCounter == metaBefore.mvarCounter)
    "Resource failure leaked metavariable mutation"
  let infoAfter ← getInfoState
  ensure (infoAfter.enabled == infoBefore.enabled && infoAfter.trees.size == infoBefore.trees.size)
    "Resource failure leaked info-state mutation"
  ensure ((← getTraceState).traces.size > tracesBefore.traces.size)
    "Resource failure restoration discarded diagnostic traces"

-- Mix a genuinely statement-only proposition definition with a missing
-- proof attachment. There is no successfully classified body to mask the gap.
/--
warning: Label «capture.statementWithMissingProof»: external Lean name 'RealizationCaptureFixture.absentProof' could not be resolved in current namespace/open declarations; reference remains unresolved
-/
#guard_msgs in
set_option verso.blueprint.externalCode.strictResolve false in
#docs (Verso.Genre.Manual) missingBodyDoc "Missing native proof" :=
:::::::
:::definition "capture.statementWithMissingProof" (lean := "RealizationCaptureFixture.propositionOnly")
A native proposition has a separate proof attachment.
:::

:::proof "capture.statementWithMissingProof" (lean := "RealizationCaptureFixture.absentProof")
The proof attachment has not been declared.
:::
:::::::

@[blueprint "capture.implementationWithProofUse" (proofUses := ["capture.admitted"])]
def implementationWithProofUse : Nat := by sorry

@[blueprint "capture.localType"]
def badType : Fin ((sorry : Nat) + 1) := ⟨0, Nat.zero_lt_succ _⟩

-- A parsed name retained by a directive is not a resolved registration.
/--
warning: Label «capture.forwardNative»: external Lean name 'RealizationCaptureFixture.declaredLater' could not be resolved in current namespace/open declarations; reference remains unresolved
-/
#guard_msgs in
set_option verso.blueprint.externalCode.strictResolve false in
#docs (Verso.Genre.Manual) forwardDoc "Forward native name" :=
:::::::
:::theorem "capture.forwardNative" (lean := "RealizationCaptureFixture.declaredLater")
The native theorem is declared later in this module.
:::
:::::::

theorem declaredLater : True := True.intro

run_cmd liftTermElabM do
  let env ← getEnv
  let state ← Environment.resolvedState
  let plan := Capture.plan (Capture.Raw.ofState state)
  let observations ← obtain (← Capture.observe plan)
  let snapshot ← obtain (Assessment.evaluate plan observations)
  let stageMap := snapshot.frontier.actionableStageMap

  let mixedLabel := Name.mkSimple "capture.statementWithMissingProof"
  let context : Realizations.Context := ⟨some `lean, `blueprintFixtures⟩
  let statement := (⟨mixedLabel, `blueprintFixtures, `lean, `statement⟩ : RealizationKey)
  let propositionKey : RequirementKey := .named (.declaration statement ⟨context, toString ``propositionOnly⟩) `statement
  let missingProof := snapshot.registry.resultFor (.realization (statement.base.keyFor `proof))
  let mixed := snapshot.assessmentFor mixedLabel
  ensure ((snapshot.registry.localResult propositionKey).complete &&
    missingProof.status == .blocked && missingProof.diagnostics.any (·.code == "missing-declaration"))
    "Control must contain a passed native proposition and an unavailable proof attachment"
  ensure (mixed.statement == some .complete && mixed.proof == some .missing &&
    Graph.statusesForAssessment mixed (stageMap.get? mixedLabel) == (.formalized, .incomplete))
    "An unresolved proof placement must keep a body requirement beside a proposition-only declaration"

  let implementationLabel := Name.mkSimple "capture.implementationWithProofUse"
  let implementation := implementationKey "capture.implementationWithProofUse" ``implementationWithProofUse
  let prerequisite := key "capture.admitted" ``admitted
  let implementationView := snapshot.assessmentFor implementationLabel
  ensure ((snapshot.registry.requirement? implementation).any (·.prerequisites.contains prerequisite) &&
    !(snapshot.registry.resultForRequirement prerequisite).complete &&
    !(snapshot.registry.localResult implementation).complete)
    "The missing implementation must select the unfinished proof-axis prerequisite"
  let typeOnly : RequirementKey := .named (.declaration ⟨implementationLabel, `blueprintFixtures, `lean, `statement⟩
    ⟨context, toString ``implementationWithProofUse⟩) `statement
  ensure ((snapshot.registry.localResult typeOnly).complete &&
    implementationView.implementation == some .unfinished &&
    (Graph.statusesForAssessment implementationView (stageMap.get? implementationLabel)).1 == .blocked &&
    (stageMap.get? implementationLabel).isNone)
    "The graph must keep an implementation with an unfinished proof-axis prerequisite blocked"

  let localTypeLabel := Name.mkSimple "capture.localType"
  let localType : RequirementKey := .named (.declaration ⟨localTypeLabel, `blueprintFixtures, `lean, `statement⟩
    ⟨context, toString ``badType⟩) `statement
  let localImplementation := implementationKey "capture.localType" ``badType
  let localTypeView := snapshot.assessmentFor localTypeLabel
  ensure (!(snapshot.registry.localResult localType).complete &&
    (snapshot.registry.resultForRequirement localType).blockedBy.isEmpty &&
    (snapshot.registry.resultForRequirement localImplementation).blockedBy == #[localType] &&
    localTypeView.statement == some .unfinished &&
    stageMap.get? localTypeLabel == some "statement")
    "A local type hole must stay actionable even when it blocks the implementation"

  let forwardLabel := Name.mkSimple "capture.forwardNative"
  let forwardObject : ObjectKey := ⟨context, toString ``declaredLater⟩
  let forwardStatement := (⟨forwardLabel, `blueprintFixtures, `lean, `statement⟩ : RealizationKey)
  let forwardView := snapshot.assessmentFor forwardLabel
  ensure ((env.checked.get.find? ``declaredLater).isSome &&
    (← Environment.attachmentsForLeanDecl ``declaredLater).isEmpty)
    "Control must have a current declaration and an unresolved registration"
  let forwardResult := snapshot.registry.resultFor (.realization forwardStatement)
  ensure (!observations.checks.any (·.request.witness == forwardObject) &&
    !snapshot.nativeChecks.any (·.declaration == forwardObject) &&
    !snapshot.registry.hasSubject (.declaration forwardStatement forwardObject) &&
    forwardResult.status == .blocked && forwardResult.diagnostics.any (·.code == "missing-declaration") &&
    forwardView.statement == some .missing && !forwardView.isComplete)
    "A forward-only registration cannot acquire fresh native evidence from its parsed name"
  let some rendered := (Informal.RenderNode.capture state (some snapshot)).find? (·.label == forwardLabel)
    | throwError "Missing captured forward-reference panel"
  let some code := rendered.toBlockData.codeData | throwError "Missing forward-reference code panel"
  let #[reference] := code.displayExternalDecls | throwError "Expected one forward-reference panel entry"
  ensure (reference.requestName == ``declaredLater && !reference.present && reference.observedStatus == some .missing &&
    rendered.statementExternalChecks.isEmpty)
    "The forward-reference panel must agree with the declaration index and capture"
  let (_, targets) ← Informal.Widget.documentView env "file:///Forward.lean" forwardDoc.toPart (some snapshot) false
  ensure (targets == #[none]) "The editor cannot reveal a later declaration for a missing reference"
  let model ← RenderModel.ofSnapshot none snapshot
  let html ← Verso.VersoBlueprintTests.Blueprint.Support.renderManualBlocksHtml
    extension_impls% forwardDoc.toPart.content model
  ensure (html.render.contains "bp_code_link_status_missing" && html.render.contains "missing declaration")
    "The rendered forward-reference panel must display the missing declaration"

-- Another label registers the same spelling after its declaration exists.
attribute [blueprint "capture.resolvedLater"] declaredLater

run_cmd liftTermElabM do
  let snapshot ← obtain (← Assessment.run)
  let missing := Name.mkSimple "capture.forwardNative"
  let resolved := Name.mkSimple "capture.resolvedLater"
  let state ← Environment.resolvedState
  let panels := Informal.RenderNode.capture state (some snapshot)
  let checks (label : Name) := (panels.find? (·.label == label)).map (·.statementExternalChecks)
  let summary ← Commands.buildSummary snapshot
  ensure ((← Environment.attachmentsForLeanDecl ``declaredLater).map (·.node) == #[resolved] &&
    (snapshot.assessmentFor resolved).isComplete && !(snapshot.assessmentFor missing).isComplete &&
    checks resolved == some #[(``declaredLater, some .proved)] &&
    checks missing == some #[] &&
    summary.missingLeanDecls.any (fun row => row.label == missing && row.written == ``declaredLater) &&
    !summary.missingLeanDecls.any (·.label == resolved))
    "A resolved sibling must not supply its registration, panel status or summary to a forward reference"

-- A shared declaration's genuine check still needs evidence at each label.
run_cmd liftTermElabM do
  let state ← Environment.resolvedState
  let raw := Capture.Raw.ofState state
  let passed := Name.mkSimple "capture.complete"
  let incomplete := Name.mkSimple "capture.admitted"
  let disagreed := Name.mkSimple "capture.disagreed"
  let some passedNode := state.inventory.get? passed | throwError "Missing passed attachment"
  let some incompleteNode := state.inventory.get? incomplete | throwError "Missing incomplete attachment"
  let alternate ← (passedNode.nativeAssociations ++ incompleteNode.nativeAssociations).mapM fun association => do
    let association ← withDifferentRange association
    return { association with realization := { association.realization with node := disagreed } }
  let alternateRequests := alternate.filterMap Capture.NativeRequest.ofAssociation?
  let disagreedNode := { passedNode with sources := #[], nativeAssociations := alternate }
  let plan := Capture.plan { raw with
    nodes := #[(passed, passedNode), (incomplete, incompleteNode), (disagreed, disagreedNode)]
    registered := raw.registered.insert disagreed, authored := #[] }
  let observations ← obtain (← Capture.observe plan)
  ensure ((observations.native.filter (fun answer => alternateRequests.contains answer.request)).size == 2 &&
    observations.checks.size == 2) "The labels must share two checks and have distinct source requests"
  let changed := { observations with native := observations.native.map fun answer =>
    if !(alternateRequests.contains answer.request) then answer else
      { answer with result := answer.result.map fun prepared => { prepared with roles := #[`statement] } } }
  let snapshot ← obtain (Assessment.evaluate plan changed)
  ensure ((snapshot.sourceDiagnostics.nodes.filter fun (label, issue) =>
      label == disagreed && issue.code == "native-role-disagreement").size == 2 &&
    !(snapshot.assessmentFor disagreed).statementLocallyComplete &&
    (snapshot.assessmentFor passed).isComplete)
    "The disagreement must reject only the sibling label's native observations"
  let panels := Informal.RenderNode.capture { state with inventory := state.inventory.insert disagreed disagreedNode }
    (some snapshot)
  let checks (label : Name) := (panels.find? (·.label == label)).map (·.statementExternalChecks)
  let some checked := snapshot.nativeChecks.find? (·.declaration.native == toString ``admitted)
    | throwError "Missing genuine incomplete observation"
  ensure (checked.status.hasKnownSorry && checks passed == some #[(``complete, some .proved)] &&
    checks incomplete == some #[(``admitted, some checked.status)] &&
    (checks disagreed).any fun rows => rows.size == 2 && rows.all (·.2.isNone))
    "A disagreed label borrowed a passing or incomplete code-panel status"
  let summary ← Commands.buildSummary snapshot
  ensure (summary.incompleteDetails.any (fun row => row.label == incomplete &&
      row.decl == ``admitted && row.status == checked.status) &&
    !summary.incompleteDetails.any (·.label == disagreed))
    "A disagreed label borrowed another label's incomplete-declaration details"

-- Facet panels use the selected realization even when a label and object are shared.
run_cmd liftTermElabM do
  let state ← Environment.resolvedState
  let raw := Capture.Raw.ofState state
  let label := Name.mkSimple "storage.native"
  let some registered := state.inventory.get? label | throwError "Missing imported plain native fixture"
  let #[original] := registered.nativeAssociations | throwError "Expected one native attachment"
  ensure (original.placement == `statement) "Expected a statement panel for the original attachment"
  let alternate ← withDifferentRange { original with
    realization := { original.realization with origin := `alternate }
    placement := `proof }
  let some alternateRequest := Capture.NativeRequest.ofAssociation? alternate | throwError "Expected bound control"
  let node := { registered with sources := #[], authoredUses := #[], inferredUses := #[], nativeAssociations := #[original, alternate] }
  let plan := Capture.plan { raw with nodes := #[(label, node)], authored := #[] }
  let observations ← obtain (← Capture.observe plan)
  ensure (observations.native.size == 2 && observations.native.all (·.result.isOk) &&
    (observations.native.filter (·.request == alternateRequest)).size == 1 &&
    observations.checks.size == 1) "The two realizations must share a real check and have distinct source requests"
  let changed := { observations with native := observations.native.map fun answer =>
    if answer.request != alternateRequest then answer else
      { answer with result := answer.result.map fun prepared => { prepared with roles := #[`statement] } } }
  let snapshot ← obtain (Assessment.evaluate plan changed)
  let name := original.reference.requestName
  let object : ObjectKey := ⟨original.context, name.toString⟩
  let accepted : RequirementKey := .named (.declaration (original.realization.keyFor `implementation) object) `implementation
  let rejected : RequirementKey := .named (.declaration (alternate.realization.keyFor `statement) object) `statement
  ensure ((snapshot.registry.localResult accepted).complete && (snapshot.registry.requirement? rejected).isSome &&
    !(snapshot.registry.localResult rejected).complete &&
    snapshot.sourceDiagnostics.nodes.any (fun (owner, issue) =>
      owner == label && issue.code == "native-role-disagreement" && issue.subject == name.toString))
    "The replay must reject the alternate realization while keeping the original check"
  let panels := Informal.RenderNode.capture { state with inventory := state.inventory.insert label node } (some snapshot)
  let some panel := panels.find? (·.label == label) | throwError "Missing captured panels"
  ensure (panel.statementExternalChecks == #[(name, some .proved)] &&
    panel.proofExternalChecks == #[(name, none)])
    "A panel borrowed the status of another realization of the same declaration"

run_cmd liftTermElabM do
  let flat := Name.mkSimple "foo.bar»"
  let nested := Name.str (Name.mkSimple "foo") "bar»"
  let edge : Assessment.SelectedUse := {
    use := { source := ⟨`using, `blueprintFixtures, `lean, `proof⟩, target := .bare `target .complete }
    sourceContext := Context.forSystem `lean `blueprintFixtures }
  let withKey (name : Name) : Assessment.SelectedUse :=
    { edge with requirements := #[.named (.realization ⟨`target, `blueprintFixtures, `lean, `proof⟩) name] }
  ensure (toJson flat == toJson nested && flat != nested) "Control requires colliding display names"
  ensure ((withKey flat).bindingData != (withKey nested).bindingData)
    "Selected requirement identities must preserve typed names"
  let unresolved (code subject message : String) : Assessment.SelectedUse :=
    { edge with diagnostic := some { code, subject, message } }
  ensure ((unresolved DiagnosticCode.missingNode "target" "first wording").bindingData ==
      (unresolved DiagnosticCode.missingNode "Target Display" "reworded diagnostic").bindingData)
    "Unresolved use bindings must not depend on display subject or diagnostic wording"
  ensure ((unresolved DiagnosticCode.missingNode "target" "msg").bindingData !=
      (unresolved DiagnosticCode.ambiguousNativeContract "target" "msg").bindingData)
    "Unresolved use bindings must distinguish diagnostic codes"
  ensure ({ edge with use.origin := .manual }.bindingData !=
      { edge with use.origin := .automatic }.bindingData &&
      { edge with use.intent := .regular }.bindingData !=
      { edge with use.intent := .auxiliary }.bindingData)
    "Selected use bindings must distinguish origin and intent"

set_option doc.verso true in
/-- The value {Lean.Doc.lean}`x` is the owner's parameter. -/
@[blueprint "capture.bareOwnerHighlight"]
theorem bareOwnerHighlight (x : Nat) : x = x := rfl

set_option doc.verso true in
/-- The function {Lean.Doc.lean}`fun (x : Nat) => x` introduces a snippet binder. -/
@[blueprint "capture.bareSnippetHighlight"]
theorem bareSnippetHighlight (x : Nat) : x = x := rfl

set_option doc.verso true in
/-- The name {name}`x` selects the owner's parameter. -/
@[blueprint "capture.localNameDoc"]
theorem localNameDoc (x : Nat) : x = x := rfl

run_cmd liftTermElabM do
  let cases := #[
    (Name.mkSimple "capture.bareOwnerHighlight", ``bareOwnerHighlight, true),
    (Name.mkSimple "capture.bareSnippetHighlight", ``bareSnippetHighlight, true),
    (Name.mkSimple "capture.localNameDoc", ``localNameDoc, false)]
  let raw ← resolvedRaw
  let plan := Capture.plan { raw with
    nodes := raw.nodes.filter (fun (label, _) => cases.any (·.1 == label)), authored := #[] }
  let observations ← obtain (← Capture.observe plan)
  let snapshot ← obtain (Assessment.evaluate plan observations)
  for (label, declaration, unsupported) in cases do
    let rejected := snapshot.sourceDiagnostics.nodes.any fun (owner, diagnostic) =>
      owner == label && diagnostic.subject == declaration.toString &&
        diagnostic.code == "unsupported-docstring-extension" &&
        diagnostic.message == "Compiled highlighted local variable has no captured local-context binder identity"
    let statement := (⟨label, `blueprintFixtures, `versodocstring, `statement⟩ : RealizationKey)
    let some model := snapshot.registry.realization? statement
      | throwError "Missing compiled docstring realization for {label}"
    let #[key] := model.documents | throwError "Expected one docstring selection for {label}"
    let some document := snapshot.registry.documents.find? (·.key == key)
      | throwError "Missing compiled docstring selection for {label}"
    let checks := snapshot.nativeRealizationsFor label
    ensure (rejected == unsupported && document.text.isEmpty == unsupported &&
      !checks.isEmpty && checks.all (fun model =>
        snapshot.registry.standingFor (.realization model.key) == .complete) &&
      (snapshot.assessmentFor label).isComplete)
      s!"Expected exact local-context identity for {label} with native checks complete"

-- Staging an exact authored copy of a native proof contract must not break
-- downstream target selection before `connectUses` wires prerequisites.
@[blueprint "capture.chainBottom"]
theorem chainBottom : True := trivial

@[blueprint "capture.chainMiddle" (proofUses := ["capture.chainBottom"])]
theorem chainMiddle : True := chainBottom

@[blueprint "capture.chainTop" (proofUses := ["capture.chainMiddle"])]
theorem chainTop : True := chainMiddle

run_cmd liftTermElabM do
  let env ← getEnv
  try
    let bottom := Name.mkSimple "capture.chainBottom"
    let middle := Name.mkSimple "capture.chainMiddle"
    let top := Name.mkSimple "capture.chainTop"
    let middleProof := key "capture.chainMiddle" ``chainMiddle
    let topProof := key "capture.chainTop" ``chainTop
    let baseline ← obtain (← Assessment.run)
    let some middleContract := baseline.registry.requirement? middleProof
      | throwError "Missing generated proof contract for middle theorem"
    let topSelectedMiddle (snapshot : Assessment.Snapshot) : Bool :=
      match snapshot.uses.find? fun use =>
          use.source == top && use.axis == `proof && use.reference.label == middle with
      | some use => match use.selected with
        | .ok keys => keys == #[middleProof]
        | .error _ => false
      | none => false
    ensure ((baseline.assessmentFor bottom).isComplete &&
      (baseline.assessmentFor middle).isComplete &&
      (baseline.assessmentFor top).isComplete &&
      (baseline.registry.resultForRequirement topProof).complete &&
      topSelectedMiddle baseline)
      "Three-theorem chain baseline must select middle proof and complete"
    Authoring.stage `authoredMiddleProofCopy { requirements := #[middleContract] }
    let staged ← obtain (← Assessment.run)
    ensure (staged.registry.requirement? middleProof == some middleContract &&
      (staged.assessmentFor middle).isComplete &&
      (staged.assessmentFor top).isComplete &&
      (staged.registry.resultForRequirement topProof).complete &&
      topSelectedMiddle staged)
      "An identical authored copy of a native proof contract must not block downstream selection"
  finally setEnv env

-- `selectNativeTarget` must enforce the role-spec projection check on both axes.
run_cmd liftTermElabM do
  let target := Name.mkSimple "capture.wrongProjection"
  let context : Realizations.Context := ⟨some `lean, `blueprintFixtures⟩
  let object : ObjectKey := ⟨context, "RealizationCaptureFixture.wrongProjectionDef"⟩
  let realization := (⟨target, `blueprintFixtures, `lean, `implementation⟩ : RealizationKey)
  let implKey : RequirementKey := .named (.declaration realization object) `implementation
  let statement := realization.base.keyFor `statement
  let statementKey : RequirementKey := .named (.declaration statement object) `statement
  let generated : Realizations.Provenance := {
    id := `wrongProjectionGenerated, moduleName := `VersoBlueprint.Realizations.Capture
    source := "ordinary Blueprint source collection", generated := true }
  let mkInput (projection : ContentScope) : Translations.Input := {
    nodes := #[⟨generated, { label := target, title := "Wrong projection fixture" }⟩]
    realizations := #[⟨generated, {
      key := realization, context
      body := .materialized #[{ object, projection, required := #[implKey] }] #[] }⟩,
      ⟨generated, { key := statement, context, body := .materialized #[{ object, projection := .statement }] #[] }⟩]
    requirements := #[⟨generated, {
      key := implKey, expected := .check NativeLean.bodyValidator, coverage := .dependencyClosure
      prerequisites := #[statementKey] }⟩, ⟨generated, {
        key := statementKey, expected := .check NativeLean.statementValidator, coverage := .dependencyClosure }⟩] }
  let checked : NativeLean.CheckedDeclaration := {
    declaration := object
    classification := some .implementation
    status := .proved, assumptions := #[] }
  let checks : Std.HashMap ObjectKey NativeLean.CheckedDeclaration :=
    ({} : Std.HashMap ObjectKey NativeLean.CheckedDeclaration).insert object checked
  for axis in #[`statement, `proof] do
    match Elaboration.selectNativeTarget (mkInput .implementation) checks realization.base (if axis == `proof then .complete else .statement) with
    | .ok keys =>
      ensure (keys == #[implKey])
        s!"Valid implementation projection must select the implementation contract on {axis}"
    | .error issue =>
      throwError "Valid implementation projection rejected on {axis}: {repr issue}"
    match Elaboration.selectNativeTarget (mkInput .statement) checks realization.base (if axis == `proof then .complete else .statement) with
    | .ok keys =>
      throwError "Malformed statement projection on implementation realization was accepted on {axis}: {repr keys}"
    | .error issue =>
      ensure (issue.code == DiagnosticCode.invalidNativeContract)
        s!"Expected invalid-native-contract for wrong projection on {axis}, got {repr issue}"

-- Prose and a compiled docstring at the same origin have distinct formats.
run_cmd liftTermElabM do
  let label := Name.mkSimple "capture.complete"
  let raw ← resolvedRaw
  let some (_, node) := raw.nodes.find? (·.1 == label) | throwError "Missing mixed-origin fixture"
  let some statement := node.ownDocstringStatement? | throwError "Missing owned statement"
  let proof : SourceData.SourceSelection := {
    statement with
    destination.role := some `proof
    destination.realization.format := `verso
    payload := .prose { sourceText := some "Proof prose under the same base." } }
  let plan (sources : Array SourceData.SourceSelection) :=
    Capture.plan { raw with nodes := #[(label, { node with sources })], authored := #[] }
  let recipe := plan #[statement, proof]
  let snapshot ← obtain (Assessment.evaluate recipe (← obtain (← Capture.observe recipe)))
  let statementKey := statement.destination.keyFor `statement
  let proofKey := proof.destination.keyFor `proof
  ensure (statementKey.origin == proofKey.origin && statementKey.format != proofKey.format &&
    (snapshot.registry.realization? statementKey).isSome &&
    (snapshot.registry.realization? proofKey).isSome)
    "The sources at the same origin must stay separated by format"
  let secondProof := { proof with payload := .prose { sourceText := some "More proof prose." } }
  let combined := plan #[statement, proof, secondProof]
  let combinedSnapshot ← obtain (Assessment.evaluate combined (← obtain (← Capture.observe combined)))
  ensure ((combinedSnapshot.registry.realization? proofKey).any fun model =>
    model.documents.size == 2)
    "Sources of a role with the same origin must compose"

run_cmd liftTermElabM do
  let label := `foreignOnlySource
  let context := Context.forSystem `rocq `ForeignProject
  let base : RealizationBase := ⟨label, `blueprintFixtures, `rocq⟩
  let source : SourceData.SourceSelection := {
    destination := ⟨base, some `implementation⟩
    document := ⟨context, "foreign.v"⟩
    source := .unavailable "Synthetic fixture has no physical source"
    payload := .text "Example foreign source." }
  let existing := `foreignExisting
  let missing := `foreignDependency
  let selectors (node : Name) : Array AuthoredTarget :=
    #[.bare node .complete, .reachedBase { base with node } .complete]
  let uses := (selectors existing ++ selectors missing).map fun target =>
    ({ source := base.keyFor `implementation, target } : AuthoredUse)
  let raw : Capture.Raw := {
    nodes := #[(label, { sources := #[source], authoredUses := uses }), (existing, {})]
    registered := (({} : NameSet).insert label).insert existing
    facts := [], authored := #[], initialIssues := #[] }
  let snapshot ← obtain (Assessment.evaluate (Capture.plan raw) {})
  ensure ((snapshot.registry.realization? (base.keyFor `implementation)).any (·.context == context) &&
    snapshot.uses.size == uses.size && snapshot.uses.all (fun edge => edge.context == some context &&
      edge.targets.isEmpty && edge.selected.isOk == false))
    "A foreign-only realization must not synthesize a Lean dependency target"
  let frontier := snapshot.frontier
  for use in uses do
    let expected := if use.target.node == missing then DiagnosticCode.missingNode
      else DiagnosticCode.unavailableNativeContract
    ensure (frontier.uses.any fun edge => edge.authoredSelector == use.target &&
      edge.resolutionOutcome.diagnostic.any (·.code == expected))
      s!"Expected {expected} for foreign selector {repr use.target}"

run_cmd liftTermElabM do
  let label := `inlineRoleCheck
  let context := Context.forSystem `lean `Fixture
  let base : RealizationBase := ⟨label, `blueprintFixtures, `lean⟩
  let source : SourceData.SourceSelection := {
    destination := ⟨base, none⟩, document := ⟨context, "module:inline"⟩
    source := .unavailable "Synthetic fixture has no physical source"
    payload := .leanInline { moduleName := `Fixture } }
  let model : Realization := {
    key := base.keyFor `implementation, context
    body := .materialized #[] #[source.selectedDocumentKey] }
  ensure ((source.issues label model).isEmpty)
    "An inline registration without a role must accept the composed native role"
  let wrongBase := { model with key.origin := `different }
  ensure ((source.issues label wrongBase).any (·.code == "source-role-mismatch"))
    "A role-less inline registration must still match the realization base"

-- A mixed-origin label with one ready statement hole and one blocked sibling
-- produces `(ready, incomplete, "statement")` from its ready frontier action.
run_cmd Environment.modify fun state => { state with authoringProject? := none }

set_option verso.blueprint.project "QueueA" in
@[blueprint "capture-mixed-origin-statement" (docstring := false) (autoDeps := false)]
theorem mixedOriginStatementPending : ((sorry : Nat) = 0) := by sorry

set_option verso.blueprint.project "QueueB" in
@[blueprint "capture-mixed-origin-statement" (docstring := false) (autoDeps := false)]
theorem mixedOriginStatementBlocked : True := trivial

set_option verso.blueprint.project "QueueB" in
set_option verso.blueprint.standardPolicy false in
run_cmd liftTermElabM do
  let label := Name.mkSimple "capture-mixed-origin-statement"
  let some _ ← Environment.contribute label { uses := #[{
    source := ⟨label, `QueueB, `lean, `statement⟩
    target := .reachedBase ⟨Name.mkSimple "capture-mixed-origin-missing", `QueueB, `lean⟩ .complete
  }] } | throwError "could not register mixed-origin dependency"
  let snapshot ← obtain (← Assessment.run)
  let frontier := snapshot.frontier
  let model := (Graph.buildModel snapshot #[label] (actionableStages := frontier.actionableStageMap)).canonicalize
  let some node := model.nodes.find? (·.label == label) | throwError "missing mixed-origin graph node"
  ensure (node.statementStatus == .ready && node.proofStatus == .incomplete &&
      node.actionableStage == some "statement" && node.statusCoherenceError?.isNone)
    s!"unexpected mixed-origin graph status: {repr (node.statementStatus, node.proofStatus, node.actionableStage, node.statusCoherenceError?)}"

@[blueprint "capture.retired-wait" (docstring := false) (autoDeps := false)]
private theorem retiredWaitProof : True := trivial

open Verso Genre Manual in
#docs (Manual) retiredWaitDoc "Retired prerequisite" :=
:::::::
:::theorem "capture.retired-wait"
A compiled proof with a selected review whose proof-coverage prerequisite was quarantined.
:::
:::::::

run_cmd liftTermElabM do
  let node := Name.mkSimple "capture.retired-wait"
  let badName := Name.mkSimple "foo.bar»"
  for (requirementName, claimName) in #[(`review, `forbidden), (badName, `forbidden), (`review, badName)] do
    withoutModifyingEnv <| withOptions (·.erase `verso.blueprint.standardPolicy) do
      Authoring.configureProject `blueprintFixtures
      Verso.VersoBlueprintTests.Blueprint.Support.stageProofCoverageReview node (some requirementName) claimName
      if requirementName == badName || claimName == badName then
        let .error issues ← Assessment.run
          | throwError "Capture admitted a quarantined requirement key that cannot round-trip"
        ensure (issues.size == 1 && issues.all (·.code == DiagnosticCode.unsupportedPublicFrontierKey))
          s!"Expected the public-key diagnostic from capture, got {repr issues}"
      else
        let snapshot ← obtain (← Assessment.run)
        let proof : RealizationKey := ⟨node, `blueprintFixtures, `lean, `proof⟩
        let live : RequirementKey := .named (.realization proof) `selectedReview
        let result := snapshot.registry.resultForRequirement live
        ensure (result.status == .blocked && result.blockedBy.size == 1 &&
            result.diagnostics.any (·.code == DiagnosticCode.proofCoverageCorrespondenceDisallowed) &&
            result.blockedBy.all (fun key => (snapshot.registry.requirement? key).isNone))
          s!"The round-trippable retired prerequisite was lost: {repr result}"

end RealizationCaptureFixture
