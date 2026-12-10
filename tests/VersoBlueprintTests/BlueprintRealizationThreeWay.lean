/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Realizations.Authoring
import VersoBlueprint.Realizations.Capture
import VersoBlueprint.Informal.RealizationDisplay
import VersoBlueprintTests.BlueprintRealizationAdapter.Provider

/-! One source-backed example through the existing opt-in APIs. Only the native
Lean proof is actually checked. Rocq identity is an authored reference with
unsupported resolution; readable source/config and Qed establish no foreign
checking. No successful foreign observation or human review is supplied. -/

open Lean Elab Term Command
open Informal.Realizations Informal.Validation Informal.Translations

namespace VersoBlueprintTests.BlueprintRealizationThreeWay

private def sourcePath := "tests/fixtures/realizations/rocq/Flag.v"
private def configPath := "tests/fixtures/realizations/rocq/_RocqProject"
private def sourceText : String := include_str "../fixtures/realizations/rocq/Flag.v"
private def configText : String := include_str "../fixtures/realizations/rocq/_RocqProject"

private def authored (id : Name) (value : α) : Contribution α := {
  provenance := {
    id := `threeWayFlag ++ id
    moduleName := `VersoBlueprintTests.BlueprintRealizationThreeWay
    source := "tests/VersoBlueprintTests/BlueprintRealizationThreeWay.lean" }
  value }

private def ensure (condition : Bool) (message : String) : TermElabM Unit :=
  unless condition do throwError message

private def obtain [Repr ε] (value : Except ε α) : TermElabM α :=
  match value with
  | .ok value => pure value
  | .error error => throwError "Unexpected rejection: {repr error}"

private def binding (r : Registry) (key : RequirementKey) : TermElabM String := do
  let some value := r.bindingFor key | throwError "Missing binding"
  return value

private def statusText (result : Result) : String :=
  match result.status with
  | .complete => "complete"
  | .unassessed => "unassessed"
  | .pending => "pending"
  | .blocked => "blocked"

private def flagSpecification : Prop :=
  ∀ flag : RealizationAdapterFixture.Flag,
    RealizationAdapterFixture.toggle (RealizationAdapterFixture.toggle flag) = flag

/-- info: Flag: Lean proof=complete; Verso=unassessed; Verso-to-Lean=pending; Rocq-to-Lean=blocked; realizations=4; translations=2 -/
#guard_msgs in
run_cmd liftTermElabM do
  let label := Name.mkSimple "adapter.flag.involutive"
  let before ← Informal.Environment.getNodeInventory? label
  let labelsBefore ← Informal.Environment.attachmentsForLeanDecl `RealizationAdapterFixture.flagInvolutive
  let some node := before | throwError "Missing accepted Flag node"
  let #[association] := node.nativeAssociations | throwError "Expected one accepted Flag declaration"
  let project := association.context.project
  let witness : ObjectKey := ⟨association.context, association.reference.canonical.toString⟩
  let env ← getEnv
  let nativeRegistry ← try
    Authoring.configureProject project
    Authoring.expectNative `flagExpectation label ``flagSpecification
    let state := Informal.Environment.informalExt.getState (← getEnv)
    let raw := { Capture.Raw.ofState state with optionPolicies := some #[] }
    let plan := Capture.plan { raw with nodes := #[(label, node)] }
    let observations ← obtain (← Capture.observe plan)
    let snapshot ← obtain (Capture.evaluate plan observations)
    pure snapshot.registry
  finally
    setEnv env
  let native := nativeRegistry.contributions
  let some prose := nativeRegistry.realizations.find? (·.context.system == none)
    | throwError "Missing own Verso realization from ordinary capture"
  let informalKey := prose.key
  let proofRealization := association.realization.keyFor `proof
  let statementRealization := association.realization.keyFor `statement
  let proof : RequirementKey := ⟨.declaration proofRealization witness, `expectedProof⟩
  let some actualEvidence := nativeRegistry.evidence.find? (·.requirement == proof)
    | throwError "Missing captured expected proof evidence"
  let .proof observation := actualEvidence.observation
    | throwError "Expected a native proof observation"
  ensure (observation.witness == witness && observation.outcome == .passed)
    "Expected actual proof evidence from the selected Flag witness"
  let nativeBinding ← binding nativeRegistry proof
  ensure ((nativeRegistry.resultForRequirement proof).complete) "Actual native proof must complete"
  -- These equalities check build inputs/current bytes, not Rocq symbol resolution.
  let currentSource ← liftM <| IO.FS.readFile sourcePath
  let currentConfig ← liftM <| IO.FS.readFile configPath
  ensure (sourceText == currentSource && configText == currentConfig)
    "Compiled fixture bytes must equal current source and configuration"
  ensure (sourceText.contains "Theorem toggle_involutive" &&
    configText.startsWith "-Q . TranslationHarnessReuse\n") "Expected local source/config fixture"
  let rocqContext : Informal.Realizations.Context := ⟨some `rocq, `TranslationHarnessReuse⟩
  let rocqKey : RealizationKey := ⟨label, `«rocq-reference», `rocq, `statement⟩
  let rocqObject : ObjectKey := ⟨rocqContext, "TranslationHarnessReuse.Flag.toggle_involutive"⟩
  let sourceDoc : DocumentKey := ⟨rocqContext, sourcePath⟩
  let configDoc : DocumentKey := ⟨rocqContext, configPath⟩
  let versoTranslation : TranslationKey := ⟨project, `versoToLean⟩
  let rocqTranslation : TranslationKey := ⟨project, `rocqToLean⟩
  let versoClaim : ClaimKey := ⟨versoTranslation, `statement⟩
  let rocqClaim : ClaimKey := ⟨rocqTranslation, `statement⟩
  let versoReview : RequirementKey := ⟨.claim versoClaim, `correspondence⟩
  let rocqReview : RequirementKey := ⟨.claim rocqClaim, `correspondence⟩
  let input := { native with
    documents := native.documents ++ #[
      authored `rocqSource { key := sourceDoc, format := `rocq, text := sourceText },
      authored `rocqConfig { key := configDoc, format := `rocq, text := configText }]
    objects := native.objects.push (authored `rocqObject {
      key := rocqObject, resolution := .unsupported, document := some sourceDoc
      explanation := "Authored Rocq reference only: source-native resolver/checker is not connected" })
    realizations := native.realizations.push (authored `rocqRealization {
      key := rocqKey, context := rocqContext
      body := .materialized #[{ object := rocqObject, projection := .statement }] #[sourceDoc, configDoc] })
    translations := #[
      authored `versoTranslation {
        key := versoTranslation, source := #[{ realization := informalKey }]
        target := #[{ realization := statementRealization }], required := #[proof] },
      authored `rocqTranslation {
        key := rocqTranslation, source := #[{ realization := rocqKey }]
        target := #[{ realization := statementRealization }], required := #[proof] }]
    claims := #[
      authored `versoClaim {
        key := versoClaim, interpretation := "The Verso two-case account states toggle involution"
        required := #[versoReview] },
      authored `rocqClaim {
        key := rocqClaim
        interpretation := "Relate Rocq off/on to Lean off/on; this relation preserves toggle and the universal two-state involution statement"
        required := #[rocqReview] }]
    requirements := native.requirements ++ #[
      authored `versoReview { key := versoReview, expected := .review `statementCorrespondence `MockReviewer },
      authored `rocqReview { key := rocqReview, expected := .review `statementCorrespondence `MockReviewer }] }
  let r ← obtain (admit input)
  ensure (r.nodes.size == 1 && r.realizations.size == 4 && r.translations.size == 2)
    "One node has separate statement, proof, prose and Rocq realizations with two explicit translations"
  ensure ((r.realization? informalKey).isSome && (r.realization? statementRealization).isSome &&
    (r.realization? proofRealization).isSome &&
    (r.realization? rocqKey).isSome) "Existing identities remain discoverable"
  ensure ((← binding r proof) == nativeBinding && (r.resultForRequirement proof).complete)
    "Adding a blocked source does not stale independent actual native proof evidence"
  ensure ((r.resultFor (.realization informalKey)).status == .unassessed &&
      (r.resultFor (.realization proofRealization)).complete &&
      (r.realization? informalKey).any (fun model =>
        model.key.role == `statement && model.context.system == none))
    "Readable Verso source is not proofreading"
  ensure ((r.resultFor (.translation versoTranslation)).status == .pending &&
    (r.resultForRequirement versoReview).status == .pending) "Verso correspondence awaits its own review"
  let rocqResult := r.resultFor (.translation rocqTranslation)
  ensure (rocqResult.status == .blocked && (r.resultForRequirement rocqReview).status == .blocked &&
    rocqResult.diagnostics.any (·.code == "object-unavailable"))
    "Rocq endpoint must select its unresolved declaration, not readable documents alone"
  ensure (r.objects.any fun o => o.key == rocqObject && o.resolution == .unsupported &&
    o.explanation.contains "resolver/checker is not connected") "Preserve the actual capability gap"
  ensure (r.evidence == nativeRegistry.evidence)
    "Only actual native evidence exists; no foreign success or human review"
  ensure (r.unfinished.size == 2 && r.unfinished.any (·.key == rocqTranslation) &&
    r.actionable.size == 1 && r.actionable.any (·.key == versoTranslation))
    "Blocked work stays in unfinished inventory while actionable work excludes it"
  let checkResults (registry : Registry) : TermElabM Unit :=
    ensure ((registry.localResult proof).complete && (registry.resultForRequirement proof).complete &&
      (registry.resultFor (.realization informalKey)).status == .unassessed &&
      (registry.resultFor (.translation versoTranslation)).status == .pending &&
      (registry.resultFor (.translation rocqTranslation)).status == .blocked)
      "The registry preserves independent supplied-contract outcomes"
  checkResults r
  ensure ((r.realization? proofRealization).any (·.declarations.map (·.object) == #[witness]) &&
      (r.resultFor (.declaration proofRealization witness)).complete)
    "The selected native declaration's result remains independently inspectable"
  let some nativeContract := r.requirement? proof | throwError "Missing exact native proof contract"
  let displayOf (registry : Registry) := (Informal.RealizationDisplay.Index.build registry).node label
  let view := displayOf r
  ensure (r.bindingFor proof == some actualEvidence.binding && (actualEvidence.mismatch? nativeContract nativeBinding).isNone &&
      !(toJson view).compress.contains nativeBinding)
    "Display exposes the native outcome without copying its binding"

  let reordered := { input with
    nodes := input.nodes.reverse, documents := input.documents.reverse
    objects := input.objects.reverse, realizations := input.realizations.reverse
    translations := input.translations.reverse, claims := input.claims.reverse
    requirements := input.requirements.reverse, evidence := input.evidence.reverse
    bindingInputs := input.bindingInputs.reverse }
  let replayed : Input := {
    nodes := input.nodes ++ input.nodes, documents := input.documents ++ input.documents
    objects := input.objects ++ input.objects, realizations := input.realizations ++ input.realizations
    translations := input.translations ++ input.translations, claims := input.claims ++ input.claims
    requirements := input.requirements ++ input.requirements, evidence := input.evidence ++ input.evidence
    bindingInputs := input.bindingInputs ++ input.bindingInputs }
  for candidate in #[reordered, replayed] do
    let replayRegistry ← obtain (admit candidate)
    ensure (replayRegistry.nodes == r.nodes && replayRegistry.documents == r.documents &&
      replayRegistry.objects == r.objects && replayRegistry.realizations == r.realizations &&
      replayRegistry.translations == r.translations && replayRegistry.claims == r.claims &&
      replayRegistry.requirements == r.requirements && replayRegistry.evidence == r.evidence && displayOf replayRegistry == view)
      "Replay and top-level reordering preserve admitted facts and their display"
  let emptyRegistry ← obtain (admit {})
  ensure (emptyRegistry.requirements.isEmpty && emptyRegistry.evidence.isEmpty && displayOf emptyRegistry == {})
    "An empty registry invents no display assessment"

  -- Synthetic semantic-input mutation, retaining the actual native observation.
  -- Raw Lean file bytes are provenance, not the selected proposition's content.
  -- Change the exact expected-goal descriptor owned by this proof requirement.
  let staleInput := { input with bindingInputs := input.bindingInputs.map fun record =>
    if record.value.requirement == some proof && record.value.name == NativeLean.expectedContext then
      { record with value := { record.value with content := record.value.content ++ "-changed-statement" } }
    else record }
  let staleRegistry ← obtain (admit staleInput)
  let staleBinding ← binding staleRegistry proof
  ensure ((staleRegistry.evidenceForRequirement proof).contains actualEvidence &&
    actualEvidence.mismatch? nativeContract staleBinding == some "stale-content" &&
    (staleRegistry.resultForRequirement proof).status == .pending)
    "The unchanged native observation becomes unsuitable after a selected-content change"
  let staleId := actualEvidence.id ++ `syntheticStale
  let staleEvidence := { actualEvidence with id := staleId, binding := staleBinding }
  let mixed := { input with evidence := input.evidence.push (authored `staleEvidence staleEvidence) }
  let mixedRegistry ← obtain (admit mixed)
  checkResults mixedRegistry
  ensure ((mixedRegistry.evidenceForRequirement proof).contains staleEvidence &&
    staleEvidence.mismatch? nativeContract nativeBinding == some "stale-content")
    "Another suitable observation can complete a requirement without endorsing its stale evidence item"
  let rocqBinding ← binding r rocqReview
  let versoBinding ← binding r versoReview
  -- Synthetic in-memory content/contract mutations, not edits or certifications
  -- of the real Rocq development. They supply no new evidence.
  for document in #[sourceDoc, configDoc] do
    let changed := { input with documents := input.documents.map fun record =>
      if record.value.key == document then
        { record with value := { record.value with text := record.value.text ++ "\nmutation control\n" } }
      else record }
    let changedRegistry ← obtain (admit changed)
    checkResults changedRegistry
    ensure ((← binding changedRegistry rocqReview) != rocqBinding &&
      (← binding changedRegistry versoReview) == versoBinding &&
      (← binding changedRegistry proof) == nativeBinding && (changedRegistry.resultForRequirement proof).complete)
      "Selected source/config affects Rocq correspondence, not another account or the local proof"
  let changedClaim := { input with claims := input.claims.map fun record =>
    if record.value.key == rocqClaim then
      { record with value := { record.value with interpretation := record.value.interpretation ++ "; extra premise" } }
    else record }
  let changedRegistry ← obtain (admit changedClaim)
  checkResults changedRegistry
  ensure ((changedRegistry.claim? rocqClaim).any (·.interpretation.endsWith "; extra premise"))
    "The admitted claim retains the changed interpretation"
  ensure ((← binding changedRegistry rocqReview) != rocqBinding &&
    (← binding changedRegistry proof) == nativeBinding && (changedRegistry.resultForRequirement proof).complete)
    "Claim interpretation has its own binding, independent of the native theorem"
  -- Explicit empty/missing-source observations. Neither an absent provider nor
  -- an absent file can be repaired by some other readable/complete realization.
  let emptySource := { input with documents := input.documents.map fun record =>
    if record.value.key == sourceDoc then { record with value := { record.value with text := "" } } else record }
  let emptyRegistry ← obtain (admit emptySource)
  checkResults emptyRegistry
  ensure ((emptyRegistry.resultFor (.translation rocqTranslation)).status == .blocked &&
    (emptyRegistry.resultFor (.translation rocqTranslation)).diagnostics.any (·.code == "content-unavailable"))
    "Empty source is explicitly unavailable"
  let missingSource := { emptySource with objects := emptySource.objects.map fun record =>
    if record.value.key == rocqObject then
      { record with value := { record.value with
        resolution := .missing, document := none
        explanation := "Synthetic missing-source control" } }
    else record }
  let missingRegistry ← obtain (admit missingSource)
  checkResults missingRegistry
  ensure ((missingRegistry.object? rocqObject).any (·.resolution == .missing))
    "Admission retains the changed missing-source observation"
  ensure ((missingRegistry.resultFor (.translation rocqTranslation)).status == .blocked &&
    missingRegistry.unfinished.any (·.key == rocqTranslation) && (missingRegistry.resultForRequirement proof).complete)
    "Missing selected source remains discoverable without erasing the native proof"
  let wrongProject := { input with realizations := input.realizations.map fun record =>
    if record.value.key == rocqKey then
      { record with value := { record.value with context := ⟨some `rocq, `otherProject⟩ } }
    else record }
  match admit wrongProject with
  | .error issues => ensure (issues.any (·.code == "wrong-project")) "Wrong project must be explicit"
  | .ok _ => throwError "Same-spelled source reference must not be silently rebound to another project"
  let alternative := (⟨label, `alternativeSource, `rocq, `statement⟩ : RealizationKey)
  let withAlternative := { input with realizations := input.realizations.push (authored `alternative {
    key := alternative, context := rocqContext,
    body := .materialized #[] #[sourceDoc, configDoc] }) }
  let alternativeRegistry ← obtain (admit withAlternative)
  checkResults alternativeRegistry
  ensure ((alternativeRegistry.resultFor (.realization alternative)).status == .unassessed &&
    (alternativeRegistry.resultFor (.translation rocqTranslation)).status == .blocked &&
    (alternativeRegistry.resultForRequirement proof).complete)
    "A readable alternative is not silently selected instead of the authored Rocq endpoint"
  let after ← Informal.Environment.getNodeInventory? label
  ensure (reprStr before == reprStr after && labelsBefore ==
    (← Informal.Environment.attachmentsForLeanDecl `RealizationAdapterFixture.flagInvolutive))
    "Composition/querying does not mutate accepted Blueprint membership"
  logInfo m!"Flag: Lean proof={statusText (r.resultForRequirement proof)}; Verso={statusText (r.resultFor (.realization informalKey))}; Verso-to-Lean={statusText (r.resultFor (.translation versoTranslation))}; Rocq-to-Lean={statusText rocqResult}; realizations={r.realizations.size}; translations={r.translations.size}"

end VersoBlueprintTests.BlueprintRealizationThreeWay
