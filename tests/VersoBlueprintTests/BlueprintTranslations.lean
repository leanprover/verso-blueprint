/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Realizations.Completion
import VersoBlueprintTests.BlueprintRealizations
import VersoBlueprint.Informal.RealizationDisplay

/-! Additional pure P01-P22 controls. All provider/check/review facts are MOCKS;
these are not end-to-end Flag, MaxNat, source import, or browser tests. -/

namespace VersoBlueprintTests.BlueprintTranslations

open Lean Informal.Realizations Informal.Validation Informal.Translations
open BlueprintRealizations

-- This fact is a pure-fixture MOCK; it is not a kernel check.
def mockOwnType : Observation := .check {
  validator := NativeLean.ownTypeValidator, declaration := some leanObject,
  proposition := true, outcome := .passed, coverage := .dependencyClosure }

#eval show IO Unit from do
  let deliverable : DocumentKey := ⟨leanContext, "SeparateDeliverable.lean"⟩
  let subject := Subject.realization leanProofKey
  for (ordinary, text, expected) in #[
      (false, "Delivered Lean source", Standing.complete),
      (false, "", .unassessed),
      (true, "", .complete)] do
    let input := { fixture with
      documents := fixture.documents.push (contribution `deliverable { key := deliverable, format := `lean, text })
      realizations := fixture.realizations.map fun record =>
        if record.value.key == leanProofKey then
          { record with
            provenance.generated := ordinary
            value.body := .materialized record.value.declarations #[deliverable] }
        else record }
    let r ← registry (← withMockEvidence input `proof proofKey (mockProof goal leanObject))
    let display := (Informal.RealizationDisplay.Index.build r).node leanProofKey.node
    expect "a supplemental document is independent of the declaration check only for ordinary Lean standing"
      (r.isOrdinaryNativeRealization leanProofKey == ordinary &&
        (r.resultForRequirement proofKey).complete && r.standingFor subject == expected &&
        (display.realizations.find? (·.key == leanProofKey)).any fun card =>
          card.standing == expected &&
          (if !ordinary && text.isEmpty then card.reasons.any (·.code == DiagnosticCode.contentUnavailable)
           else (display.explainRealization? card).isNone))

#eval show IO Unit from do
  let reviewNode := `sameSpelledReviews
  let target := { informalKey with node := reviewNode }
  let keys : Array RequirementKey :=
    #[`editorial.review, Name.mkSimple "editorial.review"].map fun name => .named (.realization target) name
  let input := { fixture with
    nodes := fixture.nodes.push (contribution `reviewNode { label := reviewNode, title := "Editorial reviews" })
    realizations := fixture.realizations.push (contribution `reviewedProse {
      key := target, context := informalContext, body := .materialized #[] #[proseDoc], required := keys })
    requirements := (fixture.requirements.map fun record =>
      if record.value.key == proofKey then { record with value.prerequisites := keys } else record) ++
      (keys.mapIdx fun i key => contribution (Name.num `editorialReview i) {
        key, expected := .review `editorial `reviewer }) }
  let r ← registry (← withMockEvidence input `proof proofKey (mockProof goal leanObject))
  let node := (Informal.RealizationDisplay.Index.build r).node leanProofKey.node
  let showsBoth (rows : Array Informal.RealizationDisplay.Requirement) :=
    rows.size == 2 && keys.all fun key => rows.any fun row => row.ref.key == key && row.name == "editorial.review"
  expect "the lossless keys preserve both prerequisites and both explanation causes"
    (showsBoth node.prerequisites && (node.realizations.find? (·.key == leanProofKey)).any fun card =>
      (node.explainRealization? card).any fun why =>
        showsBoth why.causes && why.blocking.any fun req =>
          req.ref.key == proofKey && keys.all fun key => req.waitsOn.any (·.key == key))

-- P02/P03: translating a statement differs from completing a full theorem port.
#eval show IO Unit from do
  let reviewed ← withMockEvidence fixture `review reviewKey mockReview
  let r ← registry reviewed
  expect "P02: statement translation complete" ((r.resultFor (.translation translationKey)).complete)
  expect "P02: target proof still pending" (!(r.resultForRequirement proofKey).complete)
  let full : Input := { fixture with translations := fixture.translations.map fun c =>
    { c with value := { c.value with required := #[proofKey] } } }
  let checked ← withMockEvidence full `proof proofKey mockProof
  let r ← registry checked
  expect "P03: target proof checked" ((r.resultForRequirement proofKey).complete)
  expect "P03: correspondence still pending" ((r.resultFor (.translation translationKey)).status == Status.pending)
  let checkedAndReviewed ← withMockEvidence checked `review reviewKey mockReview
  let r ← registry checkedAndReviewed
  expect "P03: explicit full contract complete" ((r.resultFor (.translation translationKey)).complete)

-- A lint result cannot establish mathematical `proves` support. Exact own-type
-- support is sufficient for the minimum route, but it cannot bypass another
-- required judgment on that relation.
#eval show IO Unit from do
  let relationKey : TranslationKey := .authored `fixture `formal_proof
  let lintKey : RequirementKey := .named (.translation relationKey) `lint
  let lintOnly : Input := { fixture with
    translations := fixture.translations.push <| contribution `formalProof {
      key := relationKey, kind := .proves, source := #[leanProofKey], target := #[leanKey], required := #[lintKey] }
    requirements := fixture.requirements.push <| contribution `lintRequirement {
      key := lintKey, expected := .check `lean.lint } }
  let linted ← withMockEvidence lintOnly `lintPassed lintKey
    (.check { validator := `lean.lint, outcome := .passed })
  let r ← registry linted
  expect "proves: lint-only contract has no mathematical support"
    ((r.resultForRequirement lintKey).complete &&
      (r.resultFor (.translation relationKey)).status == Status.unassessed &&
      hasIssue (r.resultFor (.translation relationKey)) "missing-mathematical-support")
  let lintFailed ← withMockEvidence lintOnly `lintFailed lintKey
    (.check { validator := `lean.lint, outcome := .failed })
  let r ← registry lintFailed
  let result := r.resultFor (.translation relationKey)
  expect "proves: missing mathematical support preserves the failed check reason"
    (result.status == .unassessed && !result.localComplete &&
      hasIssue result "missing-mathematical-support" && hasIssue result "check-not-passed")

  let supportKey : RequirementKey := .named (.translation relationKey) `own_type_support
  let aliceReview : RequirementKey := .named (.translation relationKey) `alice_mathematical_review
  let supported : Input := { fixture with
    translations := fixture.translations.push <| contribution `formalProof {
      key := relationKey, kind := .proves, source := #[leanProofKey], target := #[leanKey],
      required := #[supportKey, aliceReview] }
    requirements := fixture.requirements ++ #[
      contribution `ownTypeRequirement { key := supportKey, expected := .proves leanObject },
      contribution `aliceReviewRequirement {
        key := aliceReview, expected := .review `mathematicalProof `Alice }] }
  let supported ← withMockEvidence supported `ownTypePassed supportKey mockOwnType
  let rejectedReview ← withMockEvidence supported `aliceRejected aliceReview
    (.review { criterion := `mathematicalProof, reviewer := `Alice, outcome := .failed })
  let r ← registry rejectedReview
  expect "proves: exact native support is independently complete"
    ((r.resultForRequirement supportKey).complete)
  expect "proves: required negative review still blocks conjunction"
    ((r.resultForRequirement aliceReview).status == Status.pending &&
      hasIssue (r.resultForRequirement aliceReview) "review-not-accepted" &&
      (r.resultFor (.translation relationKey)).status == Status.pending &&
      !(r.resultFor (.translation relationKey)).complete)

-- Additional claims stay conjunctive even on a native `proves` relation.
-- All observations here are explicit MOCK input to the pure admission API.
#eval show IO Unit from do
  let relationKey : TranslationKey := .authored `fixture `proof_with_extra_claim
  let support : RequirementKey := .named (.translation relationKey) `nativeSupport
  let extraClaim : ClaimKey := ⟨relationKey, `explanation⟩
  let review : RequirementKey := .named (.claim extraClaim) `aliceReview
  let base : Input := { fixture with
    translations := fixture.translations.push <| contribution `extraProofRelation {
      key := relationKey, kind := .proves, source := #[leanProofKey], target := #[leanKey],
      required := #[support] }
    requirements := fixture.requirements.push <| contribution `extraNativeSupport {
      key := support, expected := .proves leanObject } }
  let r ← registry (← withMockEvidence base `extraNativePassed support mockOwnType)
  expect "extra claim: no extra claim is required by native own-type support"
    ((r.resultFor (.translation relationKey)).complete)
  let withClaim : Input := { base with claims := base.claims.push <| contribution `extraClaim {
    key := extraClaim, interpretation := "The proof explanation has been independently reviewed." } }
  let r ← registry (← withMockEvidence withClaim `extraNativePassed support mockOwnType)
  expect "extra claim: native support cannot fill an absent claim contract"
    ((r.resultForRequirement support).complete &&
      (r.resultFor (.claim extraClaim)).status == .unassessed &&
      (r.resultFor (.translation relationKey)).status == .unassessed)
  let contracted : Input := { withClaim with
    claims := withClaim.claims.map fun c =>
      if c.value.key == extraClaim then { c with value := { c.value with required := #[review] } } else c
    requirements := withClaim.requirements.push <| contribution `extraReviewRequirement {
      key := review, expected := .review `exposition `AliceMock } }
  let checked ← withMockEvidence contracted `extraNativePassed support mockOwnType
  let r ← registry checked
  expect "extra claim: declared review awaits a judgment"
    ((r.resultForRequirement support).complete && (r.resultFor (.translation relationKey)).status == .pending)
  for outcome in #[Outcome.failed, .passed] do
    let reviewed ← withMockEvidence checked `mockExtraReview review
      (.review { criterion := `exposition, reviewer := `AliceMock, outcome })
    let r ← registry reviewed
    expect "extra claim: only selected approval completes the conjunction"
      ((r.resultForRequirement support).complete &&
        (r.resultFor (.claim extraClaim)).complete == (outcome == .passed) &&
        (r.resultFor (.translation relationKey)).complete == (outcome == .passed))

-- A missing claim contract keeps the translation unassessed while other claims
-- retain their own rejected and blocked assessments.
#eval show IO Unit from do
  let blockedClaim : ClaimKey := ⟨translationKey, `blockedClaim⟩
  let blockedReview : RequirementKey := .named (.claim blockedClaim) `correspondence_review
  for name in #[`a_uncontracted, `z_uncontracted] do
    let uncontractedClaim : ClaimKey := ⟨translationKey, name⟩
    let input : Input := { fixture with
      claims := fixture.claims ++ #[
        contribution `blockedClaim {
          key := blockedClaim, interpretation := "Provider assessment", required := #[blockedReview] },
        contribution `uncontractedClaim { key := uncontractedClaim, interpretation := "Unassessed claim" }]
      requirements := fixture.requirements.push <| contribution `blockedReview {
        key := blockedReview, expected := .review `statement_correspondence `MockReviewer
        prerequisites := #[proofKey] } }
    let input ← withMockEvidence input `rejectedClaimReview reviewKey
      (.review { criterion := `statement_correspondence, reviewer := `MockReviewer, outcome := .failed })
    let input ← withMockEvidence input `unavailableClaimReview blockedReview
      (.review { criterion := `statement_correspondence, reviewer := `MockReviewer, outcome := .unavailable })
    for input in #[input, reverseInput input] do
      let r ← registry input
      let rejected := r.resultFor (.claim claimKey)
      let blocked := r.resultFor (.claim blockedClaim)
      let result := r.resultFor (.translation translationKey)
      expect "mixed claims: sibling review outcomes remain independent"
        (rejected.status == .pending && hasIssue rejected "review-not-accepted" &&
          blocked.status == .blocked && blocked.blockedBy == #[proofKey] &&
          hasIssue blocked "validation-unavailable" &&
          (r.resultFor (.claim uncontractedClaim)).status == .unassessed)
      expect "mixed claims: unassessed translation includes both sibling reasons"
        (result.status == .unassessed && !result.localComplete &&
          result.blockedBy == #[proofKey] &&
          result.diagnostics == canonical (rejected.diagnostics ++ blocked.diagnostics))

-- P05/P06: independent MaxNat-shaped goal descriptors, not actual project checks.
#eval show IO Unit from do
  let ownershipGoal := { goal with fingerprint :=
    "forall k : Nat, MaxNatCoreRel.rel (uPredOwnM (M := natSI.maxNatUR) (MaxNat.mk k)) (UPred.ownM (M := Iris.MaxNat) (Iris.MaxNat.ofNat k)); packages=canonical; relation=x.car=xi.toNat" }
  let ownership : Input := { fixture with requirements := fixture.requirements.map fun c =>
    if c.value.key == proofKey then { c with value := { c.value with expected := .proof ownershipGoal leanObject } } else c }
  let full : Input := { ownership with translations := ownership.translations.map fun c =>
    { c with value := { c.value with required := #[proofKey] } } }
  let checked ← withMockEvidence full `ownership proofKey (mockProof ownershipGoal)
  let checked ← withMockEvidence checked `interpretation reviewKey mockReview
  let r ← registry checked
  expect "P05: selected ownership-shaped contract" ((r.resultFor (.translation translationKey)).complete)
  let thresholdGoal := { ownershipGoal with fingerprint := "forall k, maxNatBupdThresholdRelated k" }
  let wrong ← withMockEvidence full `threshold proofKey (mockProof thresholdGoal)
  let r ← registry wrong
  expect "P06: threshold is not ownership" (hasIssue (r.resultForRequirement proofKey) "wrong-proof")
  let conditionalGoal := { ownershipGoal with fingerprint :=
    "forall B : ResourceBridge LM IM, B.rel a ai -> B.relPred (ownM a) (ownM ai)" }
  let wrong ← withMockEvidence full `conditional proofKey (mockProof conditionalGoal)
  let r ← registry wrong
  expect "P06: missing bridge/premise instantiation" (!(r.resultForRequirement proofKey).complete)

-- P08/P16: conjunction and explicit selection, with two alternatives in one context.
#eval show IO Unit from do
  let otherObject := { leanObject with native := "Fixture.second_required_declaration" }
  let otherProof : RequirementKey := .named (.declaration leanProofKey otherObject) `complete_proof
  let otherGoal := { goal with fingerprint := "Second independently expected proposition" }
  let alternativeBase : RealizationBase := ⟨leanKey.node, `alternative, `lean⟩
  let alternativeKey := alternativeBase.keyFor `proof
  let alternativeProof : RequirementKey := .named (.declaration alternativeKey leanObject) `complete_proof
  let alternative : Realization := {
    key := alternativeKey, context := leanContext
    body := .materialized #[{ object := leanObject, projection := .implementation, required := #[alternativeProof] }] #[] }
  let input : Input := { fixture with
    objects := fixture.objects.push <| contribution `secondObject {
      key := otherObject, resolution := .resolved, document := some leanDoc }
    realizations := (fixture.realizations.map fun c =>
      if c.value.key == leanProofKey then { c with value := { c.value with
        body := .materialized (c.value.declarations.push {
          object := otherObject, projection := .implementation, required := #[otherProof] }) c.value.documents } }
      else c).push (contribution `alternative alternative)
    requirements := fixture.requirements ++ #[
      contribution `secondRequirement { key := otherProof, expected := .proof otherGoal otherObject },
      contribution `alternativeRequirement { key := alternativeProof, expected := .proof goal leanObject }] }
  let input ← withMockEvidence input `firstProof proofKey mockProof
  let input ← withMockEvidence input `alternativeProof alternativeProof mockProof
  let r ← registry input
  expect "P08: required declarations conjunctive" (!(r.resultFor (.realization leanProofKey)).complete)
  expect "P08: alternative complete independently" ((r.resultFor (.realization alternativeKey)).complete)
  match r.selectRequirement {
      node := leanKey.node, context := leanContext
      role := some `proof, requirement := `complete_proof } with
  | .error d => expect "P16: ambiguous alternative" (d.code == "ambiguous-prerequisite")
  | .ok _ => throw <| IO.userError "Ambiguous selection chose a complete alternative"
  match r.selectRequirement {
      node := leanKey.node, context := leanContext, origin := some `absent
      requirement := `complete_proof } with
  | .error d => expect "P16: missing selection" (d.code == "missing-prerequisite")
  | .ok _ => throw <| IO.userError "Missing selection succeeded"
  let input ← withMockEvidence input `secondProof otherProof (mockProof otherGoal otherObject)
  let r ← registry input
  expect "P08: all required declarations complete" ((r.resultFor (.realization leanProofKey)).complete)
  match r.selectRequirement {
      node := leanKey.node, context := leanContext
      role := some `proof, requirement := `complete_proof } with
  | .error d => expect "P16: two complete alternatives still ambiguous" (d.code == "ambiguous-prerequisite")
  | .ok _ => throw <| IO.userError "Completeness supplied an implicit alternative selection"
  let unresolvedMember : Input := { input with objects := input.objects.map fun c =>
    if c.value.key == otherObject then { c with value := { c.value with resolution := .missing } } else c }
  let r ← registry unresolvedMember
  expect "P08/P21: independent proof retained despite missing other member"
    ((r.resultForRequirement proofKey).complete &&
      (r.resultFor (.realization leanProofKey)).status == Status.blocked)

-- Reversing owned declaration order preserves the contracted sibling's reason.
#eval show IO Unit from do
  let uncontractedObject := { leanObject with native := "Fixture.uncontracted" }
  for reverse in #[false, true] do
    let input : Input := { fixture with
      objects := fixture.objects.push <| contribution `uncontractedObject {
        key := uncontractedObject, resolution := .resolved }
      realizations := fixture.realizations.map fun c =>
        if c.value.key == leanProofKey then
          let declarations := c.value.declarations.push { object := uncontractedObject }
          { c with value := { c.value with body := .materialized (if reverse then declarations.reverse else declarations) c.value.documents } }
        else c }
    for (outcome, status, code) in #[(Outcome.failed, Status.pending, "proof-not-complete"),
        (.unavailable, .blocked, "validation-unavailable")] do
      let observed ← withMockEvidence input `contractedProof proofKey
        (.proof { witness := leanObject, actualType := some goal, outcome, coverage := .dependencyClosure })
      let r ← registry observed
      let contracted := r.resultFor (.declaration leanProofKey leanObject)
      let result := r.resultFor (.realization leanProofKey)
      expect "mixed declarations: sibling proof outcomes remain independent"
        (contracted.status == status && hasIssue contracted code &&
          (r.resultFor (.declaration leanProofKey uncontractedObject)).status == .unassessed)
      expect "mixed declarations: unassessed realization includes the sibling reason"
        (result.status == .unassessed && !result.localComplete && result.diagnostics == contracted.diagnostics)

-- Shared prerequisites appear once in an aggregate and keep their exact wire keys.
#eval show IO Unit from do
  let input : Input := { fixture with
    translations := fixture.translations.map fun record => { record with value.required := #[relationReviewKey] }
    requirements := fixture.requirements.map fun record =>
      if record.value.key == reviewKey || record.value.key == relationReviewKey then
        { record with value.prerequisites := #[proofKey] }
      else record }
  let input ← withMockEvidence input `blockedClaimApproval reviewKey mockReview
  let input ← withMockEvidence input `blockedRelationApproval relationReviewKey mockReview
  let r ← registry input
  let result := r.resultForRequirement reviewKey
  expect "blockedBy: an unfinished prerequisite blocks a locally complete review"
    (result.status == .blocked && result.localComplete && result.blockedBy == #[proofKey] &&
      (r.localResult reviewKey).blockedBy.isEmpty)
  expect "blockedBy: aggregate deduplicates shared prerequisites"
    ((r.requiredFor (.translation translationKey)).size == 2 &&
      (r.resultFor (.translation translationKey)).blockedBy == #[proofKey])
  expect "blockedBy: serialized result exposes the exact requirement key"
    (((toJson result).getObjVal? "blockedBy").toOption == some (toJson #[proofKey]))
  let completed ← registry (← withMockEvidence input `completedPrerequisite proofKey mockProof)
  let results := #[completed.resultForRequirement reviewKey, completed.resultFor (.translation translationKey)]
  expect "blockedBy: complete results have no blockers"
    (results.all fun result => result.complete && result.blockedBy.isEmpty)
  let unknown := r.resultForRequirement (RequirementKey.named proofKey.subject `unknown)
  expect "blockedBy: absent requirements are blocked locally"
    (unknown.status == .blocked && unknown.blockedBy.isEmpty)

-- Typed registry lookups join blockers even when distinct keys share a JSON spelling.
#eval show IO Unit from do
  let awaited : RequirementKey := .named proofKey.subject (Name.mkSimple "foo.bar»")
  let satisfied : RequirementKey := .named proofKey.subject (Name.str (Name.mkSimple "foo") "bar»")
  expect "typed registry: distinct requirement keys collide on the wire"
    (awaited != satisfied && toJson awaited == toJson satisfied)
  let requirements := fixture.requirements.map fun record =>
    if record.value.key == proofKey then { record with value.prerequisites := #[awaited] } else record
  let input : Input := { fixture with
    requirements := requirements ++ #[
      contribution `awaited { key := awaited, expected := .check `lint },
      contribution `satisfied { key := satisfied, expected := .check `lint }] }
  let input ← withMockEvidence input `satisfiedCheck satisfied (.check { validator := `lint, outcome := .passed })
  let r ← registry (← withMockEvidence input `locallyCheckedProof proofKey mockProof)
  let result := r.resultForRequirement proofKey
  let blockers := result.blockedBy.filterMap r.requirement?
  expect "typed registry: lossless join resolves only the unfinished blocker"
    ((r.localResult proofKey).complete && result.status == .blocked &&
      blockers.map (·.key) == #[awaited] && blockers.all (fun req => (r.resultForRequirement req.key).status == .pending) &&
      (r.resultForRequirement satisfied).complete)
  let some evidence := (r.evidenceForRequirement satisfied)[0]?
    | throw <| IO.userError "Missing suitable evidence"
  expect "the evidence binds to the satisfied key"
    (r.bindingFor satisfied == some evidence.binding && r.requirement? evidence.requirement == r.requirement? satisfied)

#eval show IO Unit from do
  let passed : RequirementKey := .named proofKey.subject `alreadyComplete
  let requirements := fixture.requirements.map fun c =>
    if c.value.key == proofKey then
      { c with value.prerequisites := #[reviewKey, relationReviewKey, passed] }
    else if c.value.key == reviewKey then { c with value.prerequisites := #[proofKey] }
    else c
  let cyclic : Input := { fixture with
    requirements := requirements.push <| contribution `cycleExternalCheck {
      key := passed, expected := .check `lint } }
  let input ← withMockEvidence cyclic `externalPassed passed (.check { validator := `lint, outcome := .passed })
  let input ← withMockEvidence input `proof proofKey mockProof
  let input ← withMockEvidence input `review reviewKey mockReview
  let r ← registry input
  let snapshot : Informal.Realizations.Assessment.Snapshot := { registry := r, uses := #[] }
  expect "Completion retains the cycle and leaves internal prerequisites under their roots"
    (snapshot.completionIndex.progress.blueprint == ⟨0, 2⟩ &&
      snapshot.completionItems.all (fun item => item.result.status == .blocked &&
        item.result.blockedBy.contains proofKey))
  for key in #[proofKey, reviewKey] do
    let result := r.resultForRequirement key
    expect "P12: local validation retained" result.localComplete
    expect "P12: cycle blockers include its members and unfinished external prerequisites"
      (result.status == .blocked && (r.resultForRequirement passed).complete &&
        result.blockedBy == canonical #[proofKey, reviewKey, relationReviewKey] &&
        hasIssue result "requirement-cycle")
  let reverseKey : TranslationKey := .authored `fixture `lean_to_rocq
  let reverseClaim : ClaimKey := ⟨reverseKey, `reverse_correspondence⟩
  let reverseReview : RequirementKey := .named (.claim reverseClaim) `correspondence_review
  let bidirectional : Input := { fixture with
    translations := fixture.translations.push <| contribution `reverseTranslation {
      key := reverseKey, source := #[leanKey], target := #[rocqKey] }
    claims := fixture.claims.push <| contribution `reverseClaim {
      key := reverseClaim, interpretation := "Separately reviewed reverse claim", required := #[reverseReview] }
    requirements := fixture.requirements.push <| contribution `reverseRequirement {
      key := reverseReview, expected := .review `statement_correspondence `MockReviewer } }
  let input ← withMockEvidence bidirectional `review reviewKey mockReview
  let input ← withMockEvidence input `reverseReview reverseReview mockReview
  let r ← registry input
  expect "P13: legitimate reverse correspondence" (r.translations.all fun t => (r.resultFor (.translation t.key)).complete)

-- P14/P15: pure selection/requirement controls. Existing Graph/autoDeps adapters
-- are deliberately untouched and still need their later integration regressions.
#eval show IO Unit from do
  let proseReview : RequirementKey := .named (.realization informalKey) `proofread
  let input : Input := { fixture with
    realizations := fixture.realizations.map fun c =>
      if c.value.key == informalKey then { c with value := { c.value with required := #[proseReview] } }
      else c
    requirements := (fixture.requirements.map fun c =>
      if c.value.key == reviewKey then { c with value := { c.value with prerequisites := #[proofKey] } } else c).push
      (contribution `proseRequirement { key := proseReview, expected := .review `proofreading `MockReviewer }) }
  let input ← withMockEvidence input `proseReview proseReview
    (.review { criterion := `proofreading, reviewer := `MockReviewer, outcome := .passed })
  let input ← withMockEvidence input `translationReview reviewKey mockReview
  let r ← registry input
  expect "P14: complete informal statement" ((r.resultFor (.realization informalKey)).complete)
  expect "P14: selected Lean proof still blocks" ((r.resultForRequirement reviewKey).status == Status.blocked)
  match r.selectRequirement {
      node := leanKey.node, context := leanContext, origin := some leanProofKey.origin
      role := some `proof, requirement := `complete_proof } with
  | .ok selected => expect "P14: explicit default Lean proof selection" (selected == proofKey)
  | .error d => throw <| IO.userError s!"Unexpected selection failure: {repr d}"
  let cross : Input := { input with
    evidence := #[]
    requirements := input.requirements.map fun c =>
      if c.value.key == proseReview then { c with value := { c.value with prerequisites := #[proofKey] } } else c }
  let cross ← withMockEvidence cross `proseReview proseReview
    (.review { criterion := `proofreading, reviewer := `MockReviewer, outcome := .passed })
  let r ← registry cross
  expect "P15: distinct realizations of same node"
    (proseReview.subject.realization? == some informalKey && proofKey.subject.realization? == some leanProofKey &&
      informalKey.node == leanKey.node && informalKey != leanKey)
  expect "P15: genuine same-label constraint retained"
    ((r.requirement? proseReview).any (·.prerequisites == #[proofKey]) &&
      (r.resultForRequirement proseReview).localComplete && (r.resultForRequirement proseReview).status == Status.blocked)

-- P18/P20: conflicts at every semantic contract key; grouped endpoints aren't
-- expanded into pairwise claims or inferred compositions.
#eval show IO Unit from do
  let badTranslation : Input := { fixture with
    translations := fixture.translations.push <|
    contribution `conflictTranslation { fixture.translations[0]!.value with required := #[proofKey] } }
  let badClaim : Input := { fixture with
    claims := fixture.claims.push <|
    contribution `conflictClaim { fixture.claims[0]!.value with interpretation := "Incompatible relation" } }
  let badRequirement : Input := { fixture with
    requirements := fixture.requirements.push <|
    contribution `conflictRequirement { fixture.requirements[0]!.value with coverage := .dependencyClosure } }
  for input in #[badTranslation, badClaim, badRequirement] do
    expect "P18: conflicting contract" (rejectsWith input "semantic-conflict")
  let splitKey : RealizationKey := ⟨`split_target, `blueprintFixtures, `lean, `statement⟩
  let split : Input := { fixture with
    nodes := fixture.nodes.push <| contribution `splitNode { label := splitKey.node, title := "Split target" }
    realizations := fixture.realizations.push <| contribution `splitRealization {
      key := splitKey, context := leanContext, body := .materialized #[] #[leanDoc] }
    translations := fixture.translations.map fun c => { c with value := { c.value with target := #[leanKey, splitKey] } } }
  let r ← registry split
  expect "P20: one-to-many across nodes" (r.translations.size == 1 && r.claims.size == 1)
  expect "P20: joint group remains explicit" ((r.translation? translationKey).any (·.target.size == 2))
  let merged : Input := { split with translations := split.translations.map fun c =>
    { c with value := { c.value with source := #[leanKey, splitKey], target := #[rocqKey] } } }
  let r ← registry merged
  expect "P20: many-to-one without inferred claims" (r.translations.size == 1 && r.claims.size == 1)

-- P22: no task fields or rendered-graph dependency exist in this registry API.
#eval show IO Unit from do
  let blocked : Input := { fixture with requirements := fixture.requirements.map fun c =>
    if c.value.key == reviewKey then { c with value := { c.value with prerequisites := #[proofKey] } } else c }
  let r ← registry blocked
  expect "P22: all translations visible" (r.translations.size == 1)
  expect "P22: unfinished contains blocked" (r.unfinished.size == 1 && r.actionable.isEmpty)
  let checked ← withMockEvidence blocked `proof proofKey mockProof
  let r ← registry checked
  expect "P22: now actionable awaiting review" (r.unfinished.size == 1 && r.actionable.size == 1)

-- Independent review R1: an external obligation cannot replace validation of
-- the claim itself. The original review is genuine for its own MOCK subject.
#eval show IO Unit from do
  let otherTranslation : TranslationKey := .authored `fixture `other_port
  let otherClaim : ClaimKey := ⟨otherTranslation, `other_claim⟩
  let borrowed : Input := { fixture with
    translations := fixture.translations.push <| contribution `otherTranslation {
      key := otherTranslation, source := #[leanKey], target := #[rocqKey] }
    claims := fixture.claims.push <| contribution `otherClaim {
      key := otherClaim, interpretation := "A different unreviewed reverse claim"
      required := #[reviewKey] } }
  expect "R1: borrowing another claim's review must fail admission"
    (rejectsWith borrowed "wrong-claim-subject")
  let siblingClaim : ClaimKey := ⟨translationKey, `unreviewed_sibling⟩
  let sibling : Input := { fixture with claims := fixture.claims.push <| contribution `siblingClaim {
    key := siblingClaim, interpretation := "Another claim in the same translation", required := #[reviewKey] } }
  expect "R1: a sibling claim's review is not local validation"
    (rejectsWith sibling "wrong-claim-subject")

-- An external review may be a prerequisite, but the second claim still needs
-- its own validation, bound to its own interpretation/assumptions/endpoints.
#eval show IO Unit from do
  let otherTranslation : TranslationKey := .authored `fixture `other_port
  let otherClaim : ClaimKey := ⟨otherTranslation, `other_claim⟩
  let otherReview : RequirementKey := .named (.claim otherClaim) `own_review
  let input : Input := { fixture with
    translations := fixture.translations.push <| contribution `otherTranslation {
      key := otherTranslation, source := #[leanKey], target := #[rocqKey] }
    claims := fixture.claims.push <| contribution `otherClaim {
      key := otherClaim, interpretation := "Independently reviewed reverse claim", required := #[otherReview] }
    requirements := fixture.requirements.push <| contribution `otherRequirement {
      key := otherReview, expected := .review `statement_correspondence `MockReviewer, prerequisites := #[reviewKey] } }
  let reviewedOriginal ← withMockEvidence input `originalReview reviewKey mockReview
  let r ← registry reviewedOriginal
  expect "R1: external review alone leaves own claim pending"
    ((r.resultFor (.translation otherTranslation)).status == Status.pending)
  let reviewedBoth ← withMockEvidence reviewedOriginal `ownReview otherReview mockReview
  let r ← registry reviewedBoth
  expect "R1: own validation plus explicit external prerequisite completes" ((r.resultFor (.translation otherTranslation)).complete)
  let changedInterpretation : Input := { reviewedBoth with claims := reviewedBoth.claims.map fun c =>
    if c.value.key == otherClaim then { c with value := { c.value with interpretation := "Changed claim" } } else c }
  let changedAssumptions : Input := { reviewedBoth with claims := reviewedBoth.claims.map fun c =>
    if c.value.key == otherClaim then { c with value := { c.value with assumptions := #["new premise"] } } else c }
  let changedSelection : Input := { reviewedBoth with translations := reviewedBoth.translations.map fun c =>
    if c.value.key == otherTranslation then { c with value := { c.value with
      target := #[leanProofKey] } } else c }
  for changed in #[changedInterpretation, changedAssumptions, changedSelection] do
    let current ← registry changed
    expect "R1: own changed claim cannot retain completed translation" (!(current.resultFor (.translation otherTranslation)).complete)
    expect "R1: own review is stale" (hasIssue (current.localResult otherReview) "stale-content")
    expect "R1: original claim review remains independent"
      (current.bindingFor reviewKey == r.bindingFor reviewKey && (current.resultForRequirement reviewKey).complete)

-- Cross-node mathematical obligations remain legal and reuse one checked
-- theorem requirement/evidence for its declaration and proof realization.
#eval show IO Unit from do
  let obligationRealization := (⟨`external_obligation, `blueprintFixtures, `lean, `proof⟩ : RealizationKey)
  let obligationContext : Context := ⟨some `lean, `obligations_project⟩
  let obligationDocument : DocumentKey := ⟨obligationContext, "MockExternalObligation.lean"⟩
  let obligationObject : ObjectKey := ⟨obligationContext, "Fixture.external_preservation"⟩
  let obligationRole := obligationRealization
  let obligationProof : RequirementKey := .named (.declaration obligationRole obligationObject) `preservation
  let obligationGoal : Goal := {
    context := obligationContext, fingerprint := "Independently expected preservation relation"
    documents := #[obligationDocument] }
  let obligationDeclaration : Informal.Realizations.Declaration := {
    object := obligationObject
    projection := .implementation
    required := #[obligationProof]
  }
  let input : Input := { fixture with
    nodes := fixture.nodes.push <| contribution `obligationNode {
      label := obligationRealization.node, title := "External mathematical obligation" }
    documents := fixture.documents.push <| contribution `obligationDocument {
      key := obligationDocument, format := `lean, text := "MOCK independent preservation theorem source" }
    objects := fixture.objects.push <| contribution `obligationObject {
      key := obligationObject, resolution := .resolved, document := some obligationDocument }
    realizations := fixture.realizations.push <| contribution `obligationRealization {
      key := obligationRole, context := obligationContext
      body := .materialized #[obligationDeclaration] #[] }
    requirements := (fixture.requirements.map fun c =>
      if c.value.key == reviewKey then { c with value := { c.value with prerequisites := #[obligationProof] } } else c).push
      (contribution `obligationProof { key := obligationProof, expected := .proof obligationGoal obligationObject }) }
  let reviewed ← withMockEvidence input `interpretation reviewKey mockReview
  let r ← registry reviewed
  expect "R1: local review cannot skip external mathematical obligation"
    ((r.localResult reviewKey).complete && (r.resultFor (.translation translationKey)).status == Status.blocked)
  let proved ← withMockEvidence reviewed `preservation obligationProof (mockProof obligationGoal obligationObject)
  let r ← registry proved
  expect "R1: linked cross-node obligation permits completion" ((r.resultFor (.translation translationKey)).complete)
  expect "R1: one theorem validation shared across declaration and proof realization"
    ((r.resultFor (.realization obligationRole)).complete &&
      (r.resultFor (.declaration obligationRole obligationObject)).complete &&
      (r.evidence.filter fun e => match e.observation with | .proof _ => true | _ => false).size == 1)
  let changedContract : Input := { proved with requirements := proved.requirements.map fun c =>
    if c.value.key == obligationProof then { c with value := { c.value with
      expected := .proof { obligationGoal with fingerprint := "Changed preservation proposition" } obligationObject } } else c }
  let current ← registry changedContract
  expect "R1/P10: changing prerequisite content leaves local review current but blocks closure"
    ((current.localResult reviewKey).complete && current.bindingFor reviewKey == r.bindingFor reviewKey &&
      hasIssue (current.resultForRequirement obligationProof) "stale-content" &&
      !(current.resultFor (.translation translationKey)).complete)

/-- MOCK inputs reproducing the proof-only missing helper. No canonical sources
are checked. The original proof requirement is owned by the proof realization and declaration. -/
def withMissingProofHelper : IO Input := do
  let helper := { leanObject with native := "Fixture.proof_only_helper" }
  let helperProof : RequirementKey := .named (.declaration leanProofKey helper) `complete_proof
  let helperGoal : Goal := { goal with fingerprint := "Helper proposition" }
  let helperDeclaration : Informal.Realizations.Declaration := {
    object := helper
    projection := .implementation
    required := #[helperProof]
  }
  let input : Input := { fixture with
    realizations := fixture.realizations.map fun c =>
      if c.value.key == leanProofKey then { c with value := { c.value with
        body := .materialized (c.value.declarations.push helperDeclaration) c.value.documents } } else c
    requirements := fixture.requirements.push <| contribution `helperRequirement {
      key := helperProof, expected := .proof helperGoal helper } }
  let input ← withMockEvidence input `goodProof proofKey mockProof
  withMockEvidence input `currentReview reviewKey mockReview

-- Independent review R2: whole-realization availability must not leak into a
-- declaration query or a statement-only endpoint selection.
#eval show IO Unit from do
  let base ← withMissingProofHelper
  let r ← registry base
  expect "R2: original local proof retained" ((r.resultForRequirement proofKey).complete)
  expect "R2: available declaration remains complete" ((r.resultFor (.declaration leanProofKey leanObject)).complete)
  expect "R2: selected statement port remains complete" ((r.resultFor (.translation translationKey)).complete)
  expect "R2: required proof work remains blocked" ((r.resultFor (.realization leanProofKey)).status == Status.blocked)
  expect "R2: statement realization without its own contract remains unassessed"
    ((r.resultFor (.realization leanKey)).status == Status.unassessed)
  let proofTarget : Input := { base with translations := base.translations.map fun c =>
    { c with value := { c.value with target := #[{ realization := leanProofKey }] } } }
  let proofTarget ← withMockEvidence proofTarget `selectedReview reviewKey mockReview
  let current ← registry proofTarget
  expect "R2: selecting the proof realization retains its missing-helper blocker"
    ((current.resultFor (.translation translationKey)).status == Status.blocked &&
      (current.resultFor (.declaration leanProofKey leanObject)).complete)

-- A current-selection conflict remains pending with available content and is
-- still reported when unrelated source unavailability blocks the assessment.
#eval show IO Unit from do
  let conflicting : Input := { fixture with reviewSelections := #[
    contribution `firstCurrentReview { requirement := reviewKey, judgment := some `firstJudgment },
    contribution `secondCurrentReview { requirement := reviewKey, judgment := some `secondJudgment }] }
  let available ← registry conflicting
  expect "review selection conflict with available content stays pending"
    ((available.localResult reviewKey).status == Status.pending &&
      hasIssue (available.localResult reviewKey) "conflicting-review-selections")
  let unavailableDocuments := conflicting.documents.map fun c =>
    if c.value.key == rocqDoc then { c with value := { c.value with text := "" } } else c
  let unavailableInput := { conflicting with documents := unavailableDocuments }
  let unavailable ← registry unavailableInput
  expect "review selection conflict remains visible alongside unavailable content"
    ((unavailable.localResult reviewKey).status == Status.blocked &&
      hasIssue (unavailable.localResult reviewKey) "conflicting-review-selections" &&
      hasIssue (unavailable.localResult reviewKey) "content-unavailable")

-- Independent review R3: nonempty endpoint IDs/role names are not content.
#eval show IO Unit from do
  let empty : Input := { fixture with
    realizations := fixture.realizations.map fun c =>
      if c.value.key == leanKey || c.value.key == rocqKey || c.value.key == leanProofKey then
        { c with value := { c.value with body := .planned, required := #[] } }
      else c
    requirements := fixture.requirements.filter (·.value.key == reviewKey)
    bindingInputs := #[] }
  let prior ← withMockEvidence fixture `emptyReview reviewKey mockReview
  let r ← registry { empty with evidence := prior.evidence, reviewSelections := prior.reviewSelections }
  let result := r.resultFor (.translation translationKey)
  expect "R3: current review cannot complete content-free selected endpoints"
    (!result.complete && (r.bindingFor reviewKey).isNone && hasIssue result DiagnosticCode.plannedRealization)

-- Unselected content and the other endpoint cannot rescue an empty selected
-- realization; existing canonical documents must themselves contain source bytes.
#eval show IO Unit from do
  let prior ← withMockEvidence fixture `emptySelectedReview reviewKey mockReview
  for emptyKey in #[rocqKey, leanKey] do
    let emptySubject : Subject :=
      if emptyKey == rocqKey then .declaration rocqKey rocqObject
      else .declaration leanKey leanObject
    let emptySelected : Input := { fixture with
      realizations := (fixture.realizations.map fun c =>
        if c.value.key == emptyKey then { c with value := { c.value with body := .planned } } else c)
      bindingInputs := fixture.bindingInputs.filter (·.value.subject != emptySubject)
    }
    let r ← registry { emptySelected with evidence := prior.evidence, reviewSelections := prior.reviewSelections }
    expect "R3: unrelated proof content or other endpoint cannot fill selected statement"
      (!(r.resultFor (.translation translationKey)).complete && hasIssue (r.localResult reviewKey) DiagnosticCode.plannedRealization)
  let whitespace : Input := { fixture with documents := fixture.documents.map fun c =>
    if c.value.key == rocqDoc then { c with value := { c.value with text := " \n\t" } } else c }
  let input ← withMockEvidence whitespace `whitespaceReview reviewKey mockReview
  let r ← registry input
  expect "R3: empty canonical bytes do not supply selected content"
    (!(r.resultFor (.translation translationKey)).complete && hasIssue (r.localResult reviewKey) "content-unavailable")
  -- A Lean declaration's content is established by the environment, not by a
  -- document: blank bytes do not block it, a missing semantic descriptor does.
  let leanWhitespace : Input := { fixture with documents := fixture.documents.map fun c =>
    if c.value.key == leanDoc then { c with value := { c.value with text := " \n\t" } } else c }
  let input ← withMockEvidence leanWhitespace `leanWhitespaceReview reviewKey mockReview
  let r ← registry input
  expect "R3: a Lean declaration needs no document bytes"
    ((r.localResult reviewKey).complete && !hasIssue (r.localResult reviewKey) "content-unavailable")
  -- The MOCK evidence helper supplies missing descriptors, so remove it afterwards.
  let input ← withMockEvidence fixture `noDescriptorReview reviewKey mockReview
  let r ← registry { input with
    bindingInputs := input.bindingInputs.filter (·.value.subject != .declaration leanKey leanObject) }
  expect "R3: a selected Lean declaration still needs its semantic descriptor"
    (!(r.localResult reviewKey).complete && hasIssue (r.localResult reviewKey) "semantic-context-unavailable")
  let leanEmpty := { leanDoc with path := "EmptyStatement.lean" }
  let rocqEmpty := { rocqDoc with path := "EmptyStatement.v" }
  let noStatements : Input := { fixture with
    documents := fixture.documents ++ #[
      contribution `leanEmpty { key := leanEmpty, format := `lean, text := "" },
      contribution `rocqEmpty { key := rocqEmpty, format := `rocq, text := "" }]
    realizations := fixture.realizations.map fun c =>
      if c.value.key == leanKey then { c with value.body := .materialized #[] #[leanEmpty] }
      else if c.value.key == rocqKey then { c with value.body := .materialized #[] #[rocqEmpty] }
      else c
    bindingInputs := (fixture.bindingInputs.filter fun c =>
      c.value.subject != (.declaration leanKey leanObject) &&
      c.value.subject != (.declaration rocqKey rocqObject))
  }
  let correspondenceDocument : DocumentKey := ⟨leanContext, "MockCorrespondence.lean"⟩
  let correspondenceObject : ObjectKey := ⟨leanContext, "Fixture.correspondence"⟩
  let correspondenceGoal : Goal := {
    context := leanContext, fingerprint := "MOCK formal correspondence proposition"
    documents := #[correspondenceDocument] }
  let proofContract : Input := { noStatements with
    documents := noStatements.documents.push <| contribution `correspondenceDocument {
      key := correspondenceDocument, format := `plain, text := "MOCK independent correspondence witness source" }
    objects := noStatements.objects.push <| contribution `correspondenceObject {
      key := correspondenceObject, resolution := .resolved, document := some correspondenceDocument }
    requirements := noStatements.requirements.map fun c =>
      if c.value.key == reviewKey then { c with value := { c.value with
        expected := .proof correspondenceGoal correspondenceObject } } else c }
  let input ← withMockEvidence proofContract `correspondenceProof reviewKey (mockProof correspondenceGoal correspondenceObject)
  let input ← withMockEvidence input `localWitness proofKey mockProof
  let r ← registry input
  expect "R3: even a claim-owned proof needs actual selected content"
    (!(r.resultForRequirement reviewKey).complete && hasIssue (r.localResult reviewKey) "content-unavailable")
  expect "R3: independent local theorem proof remains checked" ((r.resultForRequirement proofKey).complete)

-- Formal content can come from a declaration's canonical source: no duplicate
-- prose document or second checked theorem is needed for statement/proof views.
#eval show IO Unit from do
  let declarationBacked : Input := { fixture with realizations := fixture.realizations.map fun c =>
    if c.value.key == leanKey || c.value.key == rocqKey || c.value.key == leanProofKey then { c with value := { c.value with body := .materialized c.value.declarations #[] } } else c }
  let input ← withMockEvidence declarationBacked `declarationReview reviewKey mockReview
  let r ← registry input
  expect "R3: selected statement declarations provide content without prose documents"
    ((r.resultFor (.translation translationKey)).complete && !(r.resultForRequirement proofKey).complete)
  let input ← withMockEvidence input `sharedProof proofKey mockProof
  let r ← registry input
  expect "R2/R3: one proof requirement supports its existing declaration and realization"
    ((r.resultFor (.declaration leanProofKey leanObject)).complete && (r.resultFor (.realization leanProofKey)).complete)
  let wholeDeclaration : Input := { fixture with
    realizations := fixture.realizations.map fun c =>
      if c.value.key == leanKey || c.value.key == rocqKey || c.value.key == leanProofKey then
        { c with value := { c.value with body := .materialized (c.value.declarations.map fun d => { d with required := #[] }) #[] } } else c
    requirements := fixture.requirements.filter (·.value.key == reviewKey)
    bindingInputs := fixture.bindingInputs.filter (·.value.name == NativeLean.sourceContext)
    translations := fixture.translations.map fun c => { c with value := { c.value with source := #[rocqKey], target := #[leanKey] } } }
  let input ← withMockEvidence wholeDeclaration `wholeReview reviewKey mockReview
  let r ← registry input
  expect "R3: whole formal realization can use declarations without invented roles" ((r.resultFor (.translation translationKey)).complete)

-- Declaration ownership references existing associations and is checked at admission.
#eval show IO Unit from do
  let unknown := { leanObject with native := "Fixture.not_associated" }
  let bad : Input := { fixture with realizations := fixture.realizations.map fun c =>
    if c.value.key == leanKey then { c with value := { c.value with
      body := .materialized #[{ object := unknown, projection := .statement }] c.value.documents } } else c }
  expect "R2: stale semantic descriptors cannot follow a declaration to another owner"
    (rejectsWith bad "invalid-binding-input")

-- A declaration subject fixes the witness even if a realization or prerequisite
-- refers to the contract without listing it in the declaration's required array.
#eval show IO Unit from do
  let sibling := { leanObject with native := "Fixture.other_theorem" }
  let input : Input := { fixture with
    objects := fixture.objects.push <| contribution `otherTheorem {
      key := sibling, resolution := .resolved }
    requirements := fixture.requirements.map fun record =>
      if record.value.key == reviewKey then
        { record with value.prerequisites := #[proofKey] }
      else record }
  for (onDeclaration, onRealization) in #[(true, false), (false, true), (false, false)] do
    let declarations : Array Informal.Realizations.Declaration := #[{
      object := leanObject, projection := .implementation
      required := if onDeclaration then #[proofKey] else #[] },
      { object := sibling, projection := .implementation }]
    let attached : Input := { input with realizations := input.realizations.map fun record =>
      if record.value.key == leanProofKey then
        { record with value := { record.value with
          required := if onRealization then #[proofKey] else #[]
          body := .materialized declarations record.value.documents } }
      else record }
    let checked ← withMockEvidence attached `checkedOwnWitness proofKey mockProof
    let registry ← registry checked
    expect "declaration proof: the exact owned witness passes through every attachment path"
      (registry.resultForRequirement proofKey).complete
    let wrongWitness : Input := { checked with requirements := checked.requirements.map fun record =>
      if record.value.key == proofKey then
        { record with value.expected := .proof goal sibling }
      else record }
    expect "declaration proof: a resolved sibling cannot supply the witness through any attachment path"
      (rejectsWith wrongWitness "wrong-witness")

-- Realization-scoped proof evidence needs an owned witness before it can
-- discharge the downstream prerequisite, even if the object resolved globally.
#eval show IO Unit from do
  let unowned := { leanObject with native := "Fixture.unowned_theorem" }
  let ownProof : RequirementKey := .named (.realization leanProofKey) `realization_proof
  let input : Input := { fixture with
    objects := fixture.objects.push <| contribution `unownedWitness {
      key := unowned, resolution := .resolved }
    realizations := fixture.realizations.map fun record =>
      if record.value.key == leanProofKey then { record with value.required := #[ownProof] } else record
    requirements := fixture.requirements.map fun record =>
      if record.value.key == reviewKey then
        { record with value.prerequisites := #[ownProof] }
      else record }
  for (witness, owned) in #[(leanObject, true), (unowned, false)] do
    let contract := contribution `realizationProof { key := ownProof, expected := .proof goal witness }
    let input := { input with requirements := input.requirements.push contract }
    let checked ← withMockEvidence input `checkedRealizationWitness ownProof (mockProof goal witness)
    let reviewed ← withMockEvidence checked `reviewWithProofPrerequisite reviewKey mockReview
    let registry ← registry reviewed
    let proof := registry.resultForRequirement ownProof
    expect "realization proof: only an owned witness discharges its contract and downstream prerequisite"
      (proof.complete == owned &&
        (registry.localResult reviewKey).complete &&
        (registry.resultForRequirement reviewKey).complete == owned)
    unless owned do
      expect "realization proof: missing ownership is a source diagnostic"
        (proof.status == .blocked && hasIssue proof "unknown-declaration" &&
          hasIssue proof "witness-unavailable")

-- A relation's foreign witness and separately named goal source are selected
-- alongside the endpoints. All proof observations in this fixture are mocks.
#eval show IO Unit from do
  let witness := { rocqObject with native := "Foreign.externalProof" }
  let witnessDoc : DocumentKey := ⟨rocqContext, "ExternalProof.v"⟩
  let goalDoc : DocumentKey := ⟨rocqContext, "GoalOnly.v"⟩
  let goal := { goal with context := rocqContext, documents := #[goalDoc] }
  let foreignProof : RequirementKey := .named (.claim claimKey) `foreignProof
  let input : Input := { fixture with
    documents := fixture.documents ++ #[
      contribution `foreignProofSource { key := witnessDoc, format := `rocq, text := "MOCK old witness proof" },
      contribution `foreignGoalSource { key := goalDoc, format := `rocq, text := "MOCK separately authored goal" }]
    objects := fixture.objects.push (contribution `foreignWitness {
      key := witness, resolution := .resolved, document := some witnessDoc })
    claims := fixture.claims.map fun record => { record with value.required := #[foreignProof] }
    requirements := fixture.requirements.push (contribution `foreignProof {
      key := foreignProof, expected := .proof goal witness }) }
  let input ← withMockEvidence input `boundNativeProof proofKey mockProof
  let input ← withMockEvidence input `boundForeignProof foreignProof (mockProof goal witness)
  let before ← registry input
  expect "foreign witness: original evidence completes the claim and translation"
    ((before.resultForRequirement foreignProof).complete && (before.resultFor (.translation translationKey)).complete)
  let edit (key : DocumentKey) (text : String) : Input :=
    { input with documents := input.documents.map fun record =>
      if record.value.key == key then { record with value.text := text } else record }
  let changed ← registry (edit witnessDoc "MOCK different witness proof")
  let relocatedDoc := { witnessDoc with path := "relocated/ExternalProof.v" }
  let relocated ← registry { input with
    documents := input.documents.map fun record =>
      if record.value.key == witnessDoc then { record with value.key := relocatedDoc } else record
    objects := input.objects.map fun record =>
      if record.value.key == witness then { record with value.document := some relocatedDoc } else record }
  for current in #[changed, relocated] do
    let result := current.resultForRequirement foreignProof
    expect "foreign witness: bytes and identity each stale a previously checked proof"
      (current.bindingFor foreignProof != before.bindingFor foreignProof &&
        result.status == .pending && hasIssue result "stale-content" &&
        !(current.resultFor (.translation translationKey)).complete &&
        current.bindingFor proofKey == before.bindingFor proofKey &&
        (current.resultForRequirement proofKey).complete)
  let emptyGoal ← registry (edit goalDoc " ")
  let proof := emptyGoal.resultForRequirement foreignProof
  expect "foreign proof: empty selected goal source blocks current assessment"
    (proof.status == .blocked && hasIssue proof "content-unavailable" &&
      !hasIssue proof "witness-unavailable" &&
      emptyGoal.bindingFor foreignProof != before.bindingFor foreignProof &&
      (emptyGoal.resultFor (.translation translationKey)).status == .blocked)
  let emptyWitness ← registry (edit witnessDoc "")
  let proof := emptyWitness.resultForRequirement foreignProof
  expect "foreign proof: empty witness source retains the exact witness diagnostic"
    (proof.status == .blocked && hasIssue proof "content-unavailable" && hasIssue proof "witness-unavailable")

-- A proof scoped to the realization selects the whole owner. A separate
-- declaration-local proof still selects only its witness. Both are mock checks.
#eval show IO Unit from do
  let jointProof : RequirementKey := .named (.realization leanProofKey) `jointProof
  let extraDoc : DocumentKey := ⟨leanContext, "OwnedExtra.lean"⟩
  let sibling := { leanObject with native := "Fixture.sibling" }
  let siblingIssue : Diagnostic := {
    code := "sibling-source-unavailable", subject := sibling.native
    message := "MOCK selected sibling source is unavailable" }
  let input : Input := { fixture with
    documents := fixture.documents.push (contribution `extraSource {
      key := extraDoc, format := `plain, text := "MOCK source selected by the whole realization" })
    objects := fixture.objects.push (contribution `siblingObject { key := sibling, resolution := .resolved })
    bindingInputs := fixture.bindingInputs.push (contribution `siblingSemantics {
      subject := .declaration leanProofKey sibling, name := NativeLean.sourceContext
      content := "MOCK selected sibling implementation semantics" })
    realizations := fixture.realizations.map fun record =>
      if record.value.key != leanProofKey then record else { record with value := {
        record.value with
        body := .materialized (record.value.declarations.push { object := sibling }) #[extraDoc]
        required := #[jointProof] } }
    requirements := (fixture.requirements.map fun record =>
      if record.value.key == reviewKey then { record with value.prerequisites := #[jointProof] }
      else record).push (contribution `jointRequirement { key := jointProof, expected := .proof goal leanObject }) }
  let input ← withMockEvidence input `localProofPassed proofKey mockProof
  let input ← withMockEvidence input `jointProofPassed jointProof mockProof
  let input ← withMockEvidence input `reviewPassed reviewKey mockReview
  let before ← registry input
  expect "realization proof: available owner and sibling allow the proof and dependent review"
    ((before.resultForRequirement jointProof).complete && (before.resultForRequirement reviewKey).complete)
  let emptyDoc : Input := { input with documents := input.documents.map fun record =>
    if record.value.key == extraDoc then { record with value.text := "" } else record }
  let badSibling : Input := { input with realizations := input.realizations.map fun record =>
    if record.value.key != leanProofKey then record else { record with value := {
      record.value with body := .materialized (record.value.declarations.map fun declaration =>
        if declaration.object == sibling then { declaration with sourceIssues := #[siblingIssue] }
        else declaration) record.value.documents } } }
  for (candidate, issue) in #[(emptyDoc, "content-unavailable"), (badSibling, siblingIssue.code)] do
    let current ← registry candidate
    let joint := current.resultForRequirement jointProof
    let downstream := current.resultForRequirement reviewKey
    expect "realization proof: unavailable owner content blocks proof and dependent review"
      ((current.resultFor (.realization leanProofKey)).status == .blocked &&
        joint.status == .blocked && hasIssue joint issue && !hasIssue joint "witness-unavailable" &&
        (current.localResult reviewKey).complete && downstream.status == .blocked &&
        hasIssue downstream "unfinished-prerequisite")
    expect "declaration proof: selected sibling and whole-owner document do not widen a native proof"
      (current.bindingFor proofKey == before.bindingFor proofKey && (current.resultForRequirement proofKey).complete)

-- Prerequisite order and repetition are irrelevant to the contract, while
-- producer replay still checks the original records exactly.
#eval show IO Unit from do
  let set := canonical #[proofKey, relationReviewKey]
  let baseline : Input := { fixture with requirements := fixture.requirements.map fun record =>
    if record.value.key == reviewKey then { record with value.prerequisites := set } else record }
  let checked ← withMockEvidence baseline `normalizedProof proofKey mockProof
  let checked ← withMockEvidence checked `normalizedRelationReview relationReviewKey mockReview
  let checked ← withMockEvidence checked `normalizedClaimReview reviewKey mockReview
  let before ← registry checked
  let repeated := set.reverse.push proofKey
  let original ← match checked.requirements.find? (·.value.key == reviewKey) with
    | some record => pure record
    | none => throw <| IO.userError "Missing prerequisite normalization fixture"
  let equivalent := contribution `equivalentClaimReview { original.value with prerequisites := repeated }
  let merged : Input := { checked with requirements := checked.requirements.push equivalent }
  for candidate in #[merged, reverseInput merged] do
    let admitted ← registry candidate
    expect "prerequisites: order and repetition do not change the contract or its binding"
      (admitted.requirements == before.requirements &&
        (admitted.requirement? reviewKey).any (·.prerequisites == set) &&
        admitted.bindingFor reviewKey == before.bindingFor reviewKey &&
        (admitted.resultForRequirement reviewKey).complete)
    expect "prerequisites: inspection retains all original producer records"
      (admitted.contributions.requirements == candidate.requirements)
  let different := { equivalent with value.prerequisites := #[proofKey] }
  let collision := { original with value.prerequisites := repeated }
  expect "prerequisites: changing the set still conflicts"
    (rejectsWith { checked with requirements := checked.requirements.push different } "semantic-conflict")
  expect "prerequisites: one producer cannot replay a different raw record"
    (rejectsWith { checked with requirements := checked.requirements.push collision } "producer-collision")

-- Pilot relocation boundary: these are MOCK observations, not replayed Rocq or
-- Lean checks. Today DocumentKey.path participates in identity and bindings.
#eval show IO Unit from do
  let downstream : TranslationKey := .authored `fixture `dependent_port
  let downstreamClaim : ClaimKey := ⟨downstream, `correspondence⟩
  let downstreamReview : RequirementKey := .named (.claim downstreamClaim) `correspondence_review
  let input : Input := { fixture with
    translations := fixture.translations.push <| contribution `dependentTranslation {
      key := downstream, source := #[rocqKey], target := #[leanKey] }
    claims := fixture.claims.push <| contribution `dependentClaim {
      key := downstreamClaim, interpretation := "Dependent MOCK relation", required := #[downstreamReview] }
    requirements := fixture.requirements.push <| contribution `dependentReview {
      key := downstreamReview, expected := .review `statement_correspondence `MockReviewer, prerequisites := #[reviewKey] } }
  let input ← withMockEvidence input `nativeProof proofKey mockProof
  let input ← withMockEvidence input `upstreamReview reviewKey mockReview
  let input ← withMockEvidence input `downstreamReview downstreamReview mockReview
  let before ← registry input
  expect "pilot: initial contracts complete"
    ((before.resultFor (.translation translationKey)).complete && (before.resultFor (.translation downstream)).complete)
  -- Change only the Rocq document key and every reference to it. Preserve bytes,
  -- semantic inputs, authored relations, requirement identities and old evidence.
  let moved := { rocqDoc with path := "relocated/MockFlag.v" }
  let relocate (key : DocumentKey) := if key == rocqDoc then moved else key
  let relocated : Input := { input with
    documents := input.documents.map fun c => { c with value := { c.value with key := relocate c.value.key } }
    objects := input.objects.map fun c => { c with value := { c.value with document := c.value.document.map relocate } }
    realizations := input.realizations.map fun c => { c with value := { c.value with
      body := .materialized c.value.declarations (c.value.documents.map relocate) } } }
  let after ← registry relocated
  expect "pilot: untouched native proof remains complete" ((after.resultForRequirement proofKey).complete)
  for key in #[reviewKey, downstreamReview] do
    expect "pilot: changed identity makes old review locally stale"
      (after.bindingFor key != before.bindingFor key &&
        (after.localResult key).status == .pending && hasIssue (after.localResult key) "stale-content")
  expect "pilot: upstream pending, downstream blocked"
    ((after.resultFor (.translation translationKey)).status == .pending &&
      (after.resultFor (.translation downstream)).status == .blocked)
  expect "pilot: only upstream translation actionable"
    (after.actionable.map (·.key) == #[translationKey])
  -- Fresh provider output is not a replacement correspondence review.
  let rechecked ← withMockEvidence relocated `freshNativeProof proofKey mockProof
  let current ← registry rechecked
  expect "pilot: native checking cannot renew reviews"
    ((current.localResult reviewKey).status == .pending && (current.localResult downstreamReview).status == .pending)

-- Logical project namespaces already distinguish equal document path spellings.
#eval show IO Unit from do
  let other := { leanDoc with context := { leanContext with project := `otherPackage } }
  let input := { fixture with documents := fixture.documents.push <| contribution `otherPackageDoc {
    key := other, format := `plain, text := "MOCK distinct project source" } }
  let r ← registry input
  expect "pilot: same path in different projects is distinct"
    (other != leanDoc && r.documents.size == fixture.documents.size + 1)
  let conflicting := { input with documents := input.documents.push <| contribution `conflictingDocument {
    key := leanDoc, format := `lean, text := "MOCK changed bytes under the same identity" } }
  expect "pilot: conflicting bytes under one identity reject atomically"
    (rejectsWith conflicting "semantic-conflict")

-- Names are descriptive. The typed key alone determines a provider input's owner.
#eval show IO Unit from do
  let gate : RequirementKey := .named reviewKey.subject `firstSelection
  let sibling : RequirementKey := .named reviewKey.subject `secondSelection
  let base : Input := { fixture with requirements := fixture.requirements ++ #[
    contribution `firstGate { key := gate, expected := .check dependencySelectionValidator },
    contribution `secondGate { key := sibling, expected := .check dependencySelectionValidator }] }
  let original ← registry base
  for name in #[`lean.expectedContext.foo, `blueprint.selectedUses.foo] do
    let input : BindingInput := { subject := reviewKey.subject, name, content := "Subject descriptor" }
    let changed ← registry { base with bindingInputs := base.bindingInputs.push (contribution `subjectInput input) }
    expect "binding input: a contract-like name still binds the subject review"
      (original.bindingFor reviewKey != changed.bindingFor reviewKey)
  let first : BindingInput := {
    subject := reviewKey.subject, name := selectedUses, requirement := some gate, content := "First target" }
  let second := { first with requirement := some sibling, content := "Second target" }
  let withScopedInputs (first : BindingInput) : Input := { base with bindingInputs := base.bindingInputs ++ #[
    contribution `firstInput first, contribution `secondInput second] }
  let before ← registry (withScopedInputs first)
  let after ← registry (withScopedInputs { first with content := "Changed first target" })
  expect "binding input: scoped content binds only the owning contract"
    (before.bindingFor gate != after.bindingFor gate &&
      original.bindingFor sibling != before.bindingFor sibling && before.bindingFor sibling == after.bindingFor sibling &&
      before.bindingFor reviewKey == original.bindingFor reviewKey && after.bindingFor reviewKey == original.bindingFor reviewKey)
  expect "binding input: encoding distinguishes the owner at identical content"
    (BindingEncoding.bindingInput first != BindingEncoding.bindingInput { first with requirement := some sibling } &&
      BindingEncoding.bindingInput first != BindingEncoding.bindingInput { first with requirement := none })
  for key in #[(RequirementKey.named gate.subject `absent), proofKey] do
    let invalid := withScopedInputs { first with requirement := some key }
    expect "binding input: dangling and cross-subject owners fail admission"
      (match admit invalid with
      | .ok _ => false
      | .error issues => issues.any fun issue =>
          issue.code == DiagnosticCode.invalidBindingInput && issue.subject == (toJson key).compress)

-- Direct selected content controls review identity. A proof used only as a
-- completion prerequisite is checked independently; selecting that proof as an
-- endpoint makes its content part of the reviewed claim. All facts are MOCKS.
#eval show IO Unit from do
  -- The statement endpoint is reviewed; the separately owned proof is only a
  -- prerequisite to completion.
  let statementInput : Input := { fixture with
    translations := (fixture.translations.map fun c =>
      { c with value := { c.value with target := #[{ realization := leanKey }] } })
    requirements := (fixture.requirements.map fun c =>
      if c.value.key == reviewKey then { c with value := { c.value with prerequisites := #[proofKey] } }
      else c)
  }
  let input ← withMockEvidence statementInput `selectedProof proofKey mockProof
  let input ← withMockEvidence input `selectedStatementReview reviewKey mockReview
  let before ← registry input
  expect "selection: current statement review and proof prerequisite complete"
    ((before.localResult reviewKey).complete && (before.resultFor (.translation translationKey)).complete)
  let proofOnly : Input := { input with bindingInputs := input.bindingInputs.map fun c =>
    if (c.value.subject == .declaration leanProofKey leanObject && c.value.name == NativeLean.sourceContext) ||
        (c.value.requirement == some proofKey && c.value.name == NativeLean.expectedContext) then
      { c with value := { c.value with content := c.value.content ++ " own proof changed" } } else c }
  let after ← registry proofOnly
  expect "selection: proof-only prerequisite change preserves statement review binding"
    (after.bindingFor reviewKey == before.bindingFor reviewKey && (after.localResult reviewKey).complete)
  expect "selection: changed proof check is stale and still gates completion"
    (!(after.resultForRequirement reviewKey).complete && !(after.localResult proofKey).complete)
  let statementOnly : Input := { input with bindingInputs := input.bindingInputs.map fun c =>
    if c.value.subject == (.declaration leanKey leanObject) && c.value.name == NativeLean.statementContext then
      { c with value := { c.value with content := c.value.content ++ " statement changed" } } else c }
  let statementChanged ← registry statementOnly
  let delivery (r : Registry) : Informal.Realizations.Assessment.Snapshot := { registry := r, uses := #[] }
  let delivered (r : Registry) := (delivery r).completionIndex.progress.blueprint.complete
  expect "Stale approval and failed prerequisite closure both prevent delivery"
    (delivered before && !delivered after && !delivered statementChanged &&
      (delivery statementChanged).completionItems.any (fun i =>
        i.request == .correspondence translationKey && hasIssue i.result DiagnosticCode.staleContent))
  expect "selection: selected statement edit invalidates review"
    (statementChanged.bindingFor reviewKey != before.bindingFor reviewKey &&
      hasIssue (statementChanged.localResult reviewKey) "stale-content")
  let missing : Input := { input with bindingInputs := input.bindingInputs.filter fun c =>
    !(c.value.subject == .declaration leanKey leanObject && c.value.name == NativeLean.statementContext) }
  let missing ← registry missing
  expect "selection: missing selected statement semantics cannot accept review"
    ((missing.localResult reviewKey).status == .blocked &&
      hasIssue (missing.localResult reviewKey) "semantic-context-unavailable")
  -- The native declaration selection is interpreted by its checked statement
  -- descriptor; changing the file's incidental bytes adds no second selection.
  let proseBefore ← registry input
  let proseAfter ← registry { input with documents := input.documents.map fun c =>
    if c.value.key == leanDoc then { c with value := { c.value with text := "MOCK changed document-only source" } } else c }
  expect "selection: native statement semantics replace incidental file bytes"
    (proseBefore.bindingFor reviewKey == proseAfter.bindingFor reviewKey)
  -- Unknown facts remain conservative on selected subjects. The separate proof
  -- realization is not selected merely because its requirement gates completion.
  for (subject, selected) in #[(Subject.declaration leanKey leanObject, true),
      (.realization leanKey, true), (.realization leanProofKey, false)] do
    let custom := contribution `customProviderInput {
      subject, name := `customProvider.policy, content := "MOCK policy A" }
    let withCustom : Input := { input with bindingInputs := input.bindingInputs.push custom }
    let customBefore ← registry withCustom
    for replacement in #[{ custom.value with content := "MOCK policy B" },
        { custom.value with name := `customProvider.otherPolicy }] do
      let changed := { input with bindingInputs := input.bindingInputs.push { custom with value := replacement } }
      let customAfter ← registry changed
      expect "selection: provider facts bind only when their realization is selected"
        ((customBefore.bindingFor reviewKey != customAfter.bindingFor reviewKey) == selected)
  -- What a dependency selected is another node's shape. It binds its own
  -- selection contract and never a review of the selected statement.
  let selectionKey : RequirementKey := .named (.declaration leanKey leanObject) (`statement ++ `dependencySelection)
  let selection (content : String) : Input := { input with
    requirements := input.requirements.push <| contribution `selectionContract {
      key := selectionKey, expected := .check dependencySelectionValidator }
    bindingInputs := input.bindingInputs.push <| contribution `selectionDescriptor {
      subject := selectionKey.subject, name := selectedUses, requirement := some selectionKey, content } }
  let selectedTheorem ← registry (selection "MOCK dependency selects a theorem")
  let selectedDefinition ← registry (selection "MOCK dependency selects a definition")
  expect "selection: a dependency's selected target does not stale the statement review"
    (selectedTheorem.bindingFor reviewKey == before.bindingFor reviewKey &&
      selectedDefinition.bindingFor reviewKey == before.bindingFor reviewKey)
  expect "selection: a dependency's selected target binds its own selection contract"
    (selectedTheorem.bindingFor selectionKey != selectedDefinition.bindingFor selectionKey)
  -- A subject cannot publish a reference to a contract nobody supplied. In the
  -- base fixture only the proof declaration's `required` list names `proofKey`.
  let noProofContract : Input := { fixture with
    requirements := fixture.requirements.filter (·.value.key != proofKey)
    bindingInputs := fixture.bindingInputs.filter (·.value.requirement != some proofKey) }
  expect "selection: the removed contract is referenced by no prerequisite"
    (!(noProofContract.requirements.any (·.value.prerequisites.contains proofKey)))
  expect "selection: a required contract must exist in the same admitted input"
    (match admit noProofContract with
      | .ok _ => false
      | .error issues => issues.any fun issue => issue.code == "unknown-requirement" &&
          issue.subject == (toJson proofKey).compress && issue.message == "Missing contract requirement")
  let sibling : RequirementKey := .named (.claim claimKey) `independent_review
  let siblingContract := contribution `siblingReview { key := sibling, expected := .review `independent `MockReviewer }
  let withSibling : Input := { input with
    claims := input.claims.map fun c =>
      if c.value.key == claimKey then { c with value := { c.value with required := #[reviewKey, sibling] } } else c
    requirements := input.requirements.push siblingContract }
  let siblingRegistry ← registry withSibling
  expect "selection: adding a sibling obligation does not stale the local review"
    (siblingRegistry.bindingFor reviewKey == before.bindingFor reviewKey)
  let noteKey := (⟨leanKey.node, `unselected_notes, `lean, `account⟩ : RealizationKey)
  let noteModel : Informal.Realizations.Realization := {
    key := noteKey

    context := leanContext
    body := .materialized #[] #[leanDoc]
  }
  let noteContribution := contribution `unselectedNotes noteModel
  let unselected : Input := { input with realizations := input.realizations.push noteContribution }
  let unselected ← registry unselected
  expect "selection: unselected realization does not disturb endpoint review"
    (unselected.bindingFor reviewKey == before.bindingFor reviewKey)
  let explicitProofSelection : Input := { input with translations := input.translations.map fun c =>
    if c.value.key == translationKey then { c with value := { c.value with target := #[leanProofKey] } } else c }
  let proofBinding ← registry explicitProofSelection
  expect "selection: direct proof endpoint binds proof content"
    (proofBinding.bindingFor reviewKey != before.bindingFor reviewKey)

-- Batch 2 regressions: every contract-scoped input binds its exact requirement,
-- and unavailable subject sources preserve prerequisite blockers.
#eval show IO Unit from do
  let withContractInput (mapping : String) : Input := { fixture with
    bindingInputs := fixture.bindingInputs.push <| contribution `customContractInput {
      subject := reviewKey.subject, name := `provider.mapping
      requirement := some reviewKey, content := mapping } }
  let approved ← withMockEvidence (withContractInput "MOCK mapping A") `contractMappingReview reviewKey mockReview
  let before ← registry approved
  expect "contract input: initial review completes"
    ((before.localResult reviewKey).complete && (before.resultFor (.claim claimKey)).complete)
  let edited : Input := { approved with bindingInputs := approved.bindingInputs.map fun c =>
    if c.value.requirement == (some reviewKey) && c.value.name == `provider.mapping then
      { c with value := { c.value with content := "MOCK mapping B" } } else c }
  let after ← registry edited
  expect "contract input: editing custom contract input changes binding and stales saved approval"
    (after.bindingFor reviewKey != before.bindingFor reviewKey &&
      !(after.localResult reviewKey).complete &&
      hasIssue (after.localResult reviewKey) DiagnosticCode.staleContent)
  let emptyEndpoint : Input := { fixture with documents := fixture.documents.map fun c =>
    if c.value.key == rocqDoc then { c with value := { c.value with text := "" } } else c }
  let pureUnavailable ← registry emptyEndpoint
  expect "unavailable source: pure source failure keeps empty blockedBy"
    ((pureUnavailable.resultFor (.claim claimKey)).status == .blocked &&
      (pureUnavailable.resultFor (.claim claimKey)).blockedBy.isEmpty &&
      (pureUnavailable.resultFor (.translation translationKey)).status == .blocked &&
      (pureUnavailable.resultFor (.translation translationKey)).blockedBy.isEmpty)
  let unavailableWithPrereq : Input := { emptyEndpoint with requirements := emptyEndpoint.requirements.map fun c =>
    if c.value.key == reviewKey then { c with value := { c.value with prerequisites := #[proofKey] } } else c }
  let combined ← registry unavailableWithPrereq
  let claimResult := combined.resultFor (.claim claimKey)
  let translationResult := combined.resultFor (.translation translationKey)
  expect "unavailable source: prerequisite blockers survive subject source unavailability"
    ((combined.resultForRequirement reviewKey).blockedBy == #[proofKey] &&
      claimResult.status == .blocked && claimResult.blockedBy == #[proofKey] &&
      hasIssue claimResult DiagnosticCode.contentUnavailable &&
      translationResult.status == .blocked && translationResult.blockedBy == #[proofKey] &&
      hasIssue translationResult DiagnosticCode.contentUnavailable)
  expect "unavailable source: the claim's result serializes the preserved blockedBy"
    (((toJson claimResult).getObjVal? "blockedBy").toOption == some (toJson #[proofKey]))

#eval show IO Unit from do
  for (kind, name) in #[
      (TranslationKind.correspondence, "correspondence"), (.proves, "proves"),
      (.formalization, "formalization"), (.informalization, "informalization")] do
    expect "Translation kind keeps its existing Name wire encoding"
      (toJson kind == toJson (Name.mkSimple name) &&
        (fromJson? (α := TranslationKind) (toJson kind)).toOption == some kind)
  expect "The closed kind codec rejects unknown names"
    ((fromJson? (α := TranslationKind) (.str "custom")).toOption.isNone)
  for (role, tag) in #[(EndpointRole.semantic, "target"), (.context, "context")] do
    expect "Endpoint role keeps its JSON and binding tag"
      (role.tag == tag && toJson role == .str tag &&
        (fromJson? (α := EndpointRole) (.str tag)).toOption == some role)
  expect "The internal role constructor name is excluded from the wire codec"
    ((fromJson? (α := EndpointRole) (.str "semantic")).toOption.isNone)
  let model := fixture.realizations[0]!.value
  for body in #[model.body, .planned] do
    let model := { model with body }
    let expected := Json.mkObj [
      ("key", toJson model.key), ("context", toJson model.context),
      ("required", toJson model.required), ("stub", toJson (body matches .planned)),
      ("documents", toJson model.documents), ("declarations", toJson model.declarations)]
    expect "Realization reports retain their flat JSON schema" (toJson model == expected)
  let reqKey : RequirementKey := .named (.realization { model.key with role := `required }) `review
  let bound := { model.key with role := `bound }
  let input : Input := {
    nodes := fixture.nodes, realizations := #[fixture.realizations[0]!]
    translations := fixture.translations
    requirements := #[contribution `review { key := reqKey, expected := .review `agreement `Reviewer }]
    bindingInputs := #[contribution `binding { subject := .realization bound, name := `source, content := "input" }] }
  expect "Capture collects typed realization keys from every reference family"
    (input.allReferencedRealizationKeys == canonical #[leanKey, rocqKey, { model.key with role := `required }, bound])

section PendingEndpoints

private def pendingTarget : RealizationKey := ⟨`newPort, `Edition, `lean, `proof⟩
private def pendingSource : RealizationKey := ⟨`newPort, `Edition, `verso, `statement⟩
private def contextualKey : RealizationKey := ⟨`newPort, `Notes, `markdown, `statement⟩
private def formalizationKey : TranslationKey := .authored `Edition `formalize
private def portReview : RequirementKey := .named (.translation formalizationKey) `review
private def targetCheck : RequirementKey := .named (.realization pendingTarget) `validate
private def portContext := Context.forSystem `lean `Edition
private def portDoc : DocumentKey := ⟨portContext, "Port.lean"⟩
private def notesDoc : DocumentKey := ⟨Context.prose `Notes, "notes.md"⟩

private def pendingInput (targets : Array Endpoint := #[pendingTarget]) : Input :=
  let sourceContext := Context.prose `Edition
  let sourceDoc : DocumentKey := ⟨sourceContext, "port.verso"⟩
  {
    nodes := #[contribution `portNode { label := pendingTarget.node, title := "A proposed formalization" }]
    documents := #[
      contribution `portProse { key := sourceDoc, format := `verso, text := "Statement of P" },
      contribution `portCode { key := portDoc, format := `lean, text := "The checked target" },
      contribution `portNotes { key := notesDoc, format := `markdown, text := "Background" }]
    realizations := #[contribution `proseModel {
      key := pendingSource, context := sourceContext, body := .materialized #[] #[sourceDoc] }]
    translations := #[contribution `formalization {
      key := formalizationKey, kind := .formalization, source := #[pendingSource], target := targets }]
    vocab := ⟨#[⟨`Edition, `lean, #[]⟩, ⟨`Notes, `markdown, #[]⟩]⟩
  }

private def requirePortReview (input : Input) : Input :=
  { input with
    translations := input.translations.map fun c =>
      { c with value.required := c.value.required.push portReview }
    requirements := input.requirements.push (contribution `portReview {
      key := portReview, expected := .review `statement_correspondence `MockReviewer }) }

private def withTarget (input : Input) (model : Realization) : Input :=
  { input with realizations := input.realizations.push (contribution `portTarget model) }

private def assessedTarget (input : Input) : Input :=
  let model : Realization := {
    key := pendingTarget, context := portContext, body := .materialized #[] #[portDoc], required := #[targetCheck] }
  { withTarget input model with
    requirements := input.requirements.push (contribution `portCheck {
      key := targetCheck, expected := .check `mock_target }) }

#eval show IO Unit from do
  let base := pendingTarget.base
  let statement := base.keyFor `statement
  let proof := base.keyFor `proof
  let input := requirePortReview (pendingInput)
  let target (key : RealizationKey) := requirePortReview (pendingInput #[key])
  let subject := Subject.translation formalizationKey
  let blocked (r : Registry) (s : Subject) (code : String) :=
    let result := r.resultFor s
    result.status == .blocked && hasIssue result code
  expect "N1c: missing node has precedence over unknown vocabulary"
    (rejectsWith (target ⟨`missingNode, `absent, `laen, `proff⟩) DiagnosticCode.missingNode)
  for key in #[{ proof with origin := `absent }, { proof with format := `laen },
      { proof with role := `proff }, { proof with role := .anonymous }] do
    expect "N1c: unknown endpoint vocabulary rejects" (rejectsWith (target key) DiagnosticCode.unknownVocabulary)
  let r ← registry input
  expect "N1c: declared and observed vocabulary are combined"
    (r.vocab.entries == canonical #[
      ⟨`Edition, `lean, canonical #[`statement, `proof, `implementation]⟩,
      ⟨`Edition, `verso, canonical #[`statement, `proof]⟩,
      ⟨`Notes, `markdown, canonical #[`statement, `proof]⟩])
  expect "N1c: valid missing endpoint is admitted, blocked, and has no review binding"
    ((r.endpointAdmissionIssue? ⟨proof, .semantic⟩).isNone && (r.bindingFor portReview).isNone &&
      blocked r subject DiagnosticCode.missingRealization)
  let claim : ClaimKey := ⟨formalizationKey, `claim⟩
  let claimReview : RequirementKey := .named (.claim claim) `review
  let r ← registry { input with
    claims := #[contribution `claim { key := claim, interpretation := "Alignment", required := #[claimReview] }]
    requirements := input.requirements.push (contribution `claimReview {
      key := claimReview, expected := .review `alignment `MockReviewer }) }
  expect "N1c: missing endpoint also removes the attached claim binding"
    ((r.bindingFor claimReview).isNone && blocked r (.claim claim) DiagnosticCode.missingRealization)
  let implementation : Realization := {
    key := base.keyFor `implementation, context := portContext, body := .materialized #[] #[portDoc] }
  let r ← registry (withTarget input implementation)
  expect "N1c: an implementation cannot fill the missing proof"
    (blocked r subject DiagnosticCode.missingRealization && (r.bindingFor portReview).isNone)

  let classified := { input with baseClassifications := #[(base, #[`statement])] }
  expect "N1c: complete Prop-definition classification excludes the missing proof"
    (rejectsWith classified DiagnosticCode.roleNotApplicable)
  let badClass := { input with baseClassifications := #[(base, #[`statement]), (base, #[`proof])] }
  for candidate in #[badClass, reverseInput badClass] do
    expect "N1c: competing complete classifications reject in either order"
      (rejectsWith candidate DiagnosticCode.semanticConflict)
  expect "N1c: empty names in vocabulary reject"
    (rejectsWith { input with vocab.entries := #[⟨.anonymous, `lean, #[`statement]⟩] } DiagnosticCode.unknownVocabulary)
  for baseClasses in #[#[(base, #[Name.anonymous])], #[({ base with origin := .anonymous }, #[`proof])]] do
    expect "N1c: invalid complete role evidence rejects"
      (rejectsWith { input with baseClassifications := baseClasses } DiagnosticCode.invalidRealization)
  let stub : Realization := { key := proof, context := portContext, body := .planned, required := #[targetCheck] }
  let planned := { withTarget classified stub with
    requirements := classified.requirements.push (contribution `portCheck {
      key := targetCheck, expected := .check `mock_target }) }
  let r ← registry { planned with evidence := #[contribution `falseApproval {
    id := `falseApproval, requirement := targetCheck, binding := "forced stub binding",
    observation := .check { validator := `mock_target, outcome := .passed } }] }
  expect "N1c: a stub takes precedence over classification and cannot consume evidence"
    ((r.endpointAdmissionIssue? ⟨proof, .semantic⟩).isNone && (r.bindingFor targetCheck).isNone &&
      (r.bindingFor portReview).isNone && blocked r (.realization proof) DiagnosticCode.plannedRealization &&
      blocked r subject DiagnosticCode.plannedRealization &&
      hasIssue (r.localResult targetCheck) DiagnosticCode.plannedRealization)
  let withBoth := { planned with realizations := planned.realizations.push (contribution `implementation implementation) }
  let r ← registry withBoth
  expect "N1c: a materialized implementation leaves a proof stub blocked"
    (blocked r subject DiagnosticCode.plannedRealization && (r.bindingFor portReview).isNone)

  let empty : Realization := { key := proof, context := portContext }
  expect "N1c: a materialized realization requires a document or declaration selection"
    (rejectsWith (withTarget input empty) DiagnosticCode.invalidRealization)
  let r ← registry (withTarget (pendingInput) { empty with body := .materialized #[] #[portDoc] })
  expect "N1c: present content without a contract is unassessed and blocks target coverage"
    ((r.resultFor (.realization proof)).status == .unassessed &&
      blocked r subject DiagnosticCode.unassessedTarget)
  let present := { empty with key := statement, body := .materialized #[] #[portDoc] }
  let r ← registry (withTarget (target statement) present)
  expect "N1c: a materialized statement remains structurally admitted"
    ((r.endpointAdmissionIssue? ⟨statement, .semantic⟩).isNone)

#eval show IO Unit from do
  let contextual : Endpoint := ⟨contextualKey, .context⟩
  let contextualCheck : RequirementKey := .named (.realization contextualKey) `notes_check
  let targets := #[⟨pendingTarget, .semantic⟩, contextual]
  let base := assessedTarget (pendingInput targets)
  let contextModel : Realization := {
    key := contextualKey, context := notesDoc.context, body := .materialized #[] #[notesDoc] }
  let model := contribution `notesModel contextModel
  let input := { base with realizations := base.realizations.push model }
  let subject := Subject.translation formalizationKey
  let passing := Observation.check { validator := `mock_target, outcome := .passed }
  let r ← registry input
  expect "N1c: a pending semantic target keeps formalization pending" ((r.resultFor subject).status == .pending)
  let checked ← withMockEvidence input `targetPassed targetCheck passing
  let r ← registry checked
  expect "N1c: formalization without review reports target coverage"
    ((r.resultFor subject).complete && (r.resultFor (.realization contextualKey)).status == .unassessed)
  let notesPending := { checked with
    realizations := checked.realizations.map fun record =>
      if record.value.key == contextualKey then { record with value.required := #[contextualCheck] } else record
    requirements := checked.requirements.push (contribution `notesCheck {
      key := contextualCheck, expected := .check `mock_notes }) }
  let r ← registry notesPending
  expect "N1c: a pending context contract does not gate formal target coverage"
    ((r.resultFor subject).complete && (r.resultForRequirement contextualCheck).status == .pending)
  let unavailable ← withMockEvidence input `targetUnavailable targetCheck
    (.check { validator := `mock_target, outcome := .unavailable })
  let r ← registry unavailable
  expect "N1c: blocked target diagnostics reach the formalization"
    ((r.resultFor subject).status == .blocked && hasIssue (r.resultFor subject) DiagnosticCode.validationUnavailable)
  let blockedTarget := { notesPending with requirements := notesPending.requirements.map fun record =>
    if record.value.key == targetCheck then { record with value.prerequisites := #[contextualCheck] } else record }
  let r ← registry (← withMockEvidence blockedTarget `checkedBlocked targetCheck passing)
  expect "N1c: target's own unfinished prerequisites remain blockers"
    ((r.resultFor subject).status == .blocked && (r.resultFor subject).blockedBy == #[contextualCheck])

  let reviewInput := requirePortReview checked
  let reviewed ← withMockEvidence reviewInput `approvedPort portReview mockReview
  let current ← registry reviewed
  expect "N1c: complete targets and a current review complete formalization" ((current.resultFor subject).complete)
  let r ← registry { reviewed with evidence := reviewed.evidence.filter (·.value.requirement != targetCheck) }
  expect "N1c: a passing review cannot discharge a pending target"
    ((r.localResult portReview).complete && (r.resultFor subject).status == .pending)
  let r ← registry { reviewed with evidence := reviewed.evidence.map fun c =>
    if c.value.requirement == portReview then
      { c with value.binding := "vbp-binding-sha256-v5:0868d0b7c3f56928c2f8e7ab6ce6b2b76e2d572d154cbe95e23ef8f2f86e9937" }
    else c }
  expect "N1c: old v5 review evidence stays stale at the release boundary"
    ((r.resultFor subject).status == .pending && hasIssue (r.resultFor subject) DiagnosticCode.staleContent)
  let edited := { reviewed with documents := reviewed.documents.map fun c =>
    if c.value.key == notesDoc then { c with value.text := "Edited background" } else c }
  let r ← registry edited
  expect "N1c: context content binds reviews while target checks are independent"
    (r.bindingFor portReview != current.bindingFor portReview &&
      r.bindingFor targetCheck == current.bindingFor targetCheck &&
      (r.resultForRequirement targetCheck).complete && hasIssue (r.resultFor subject) DiagnosticCode.staleContent)
  let noContext := { reviewed with realizations := reviewed.realizations.filter (·.value.key != contextualKey) }
  let stubModel := { model with value := { contextModel with body := .planned } }
  let stubContext := { noContext with realizations := noContext.realizations.push stubModel }
  for (candidate, code) in #[(noContext, DiagnosticCode.missingRealization),
      (stubContext, DiagnosticCode.plannedRealization)] do
    let r ← registry candidate
    expect "N1c: missing or stub context blocks assessment and leaves no review binding"
      ((r.bindingFor portReview).isNone && (r.resultFor subject).status == .blocked && hasIssue (r.resultFor subject) code)

  let claim : ClaimKey := ⟨formalizationKey, `uncontracted⟩
  let r ← registry { checked with claims := #[contribution `uncontracted {
    key := claim, interpretation := "A claim requiring its own contract" }] }
  expect "N1c: an uncontracted claim keeps formalization unassessed" ((r.resultFor subject).status == .unassessed)

  let invalid (source target : Array Endpoint) := { input with translations := input.translations.map fun c =>
    { c with value.source := source, value.target := target } }
  expect "N1c: a context-only source array cannot pass"
    (rejectsWith (invalid #[contextual] #[pendingTarget]) DiagnosticCode.invalidEndpoints)
  expect "N1c: a context-only target array cannot pass"
    (rejectsWith (invalid #[pendingSource] #[contextual]) DiagnosticCode.invalidEndpoints)
  expect "N1c: duplicate target keys reject even across endpoint roles"
    (rejectsWith (invalid #[pendingSource] #[pendingTarget, ⟨pendingTarget, .context⟩]) DiagnosticCode.invalidEndpoints)
  expect "N1c: duplicate source keys reject even across endpoint roles"
    (rejectsWith (invalid #[pendingSource, ⟨pendingSource, .context⟩] targets) DiagnosticCode.invalidEndpoints)
  for kind in #[TranslationKind.formalization, .correspondence] do
    for source in #[#[⟨pendingTarget, .semantic⟩], #[⟨pendingSource, .semantic⟩, ⟨pendingTarget, .context⟩]] do
      let overlap := invalid source #[pendingTarget]
      let overlap := { overlap with translations := overlap.translations.map fun c => { c with value.kind := kind } }
      expect "A realization cannot occur on both sides, even with different endpoint roles"
        (rejectsWith overlap DiagnosticCode.invalidEndpoints)
  let wrongProof := { input with translations := input.translations.map fun c => { c with value.kind := .proves } }
  expect "N1c: proves cannot use a context endpoint"
    (rejectsWith wrongProof DiagnosticCode.wrongProofEndpoints)

  let orderInput := { reviewed with baseClassifications := #[
    (pendingTarget.base, #[`statement, `proof]), (contextualKey.base, #[`statement]),
    (pendingTarget.base, #[`proof, `statement, `proof])] }
  let a ← registry orderInput
  let b ← registry (reverseInput orderInput)
  expect "N1c: reordering all inputs preserves vocabulary, bindings, and assessment"
    (a.vocab == b.vocab && a.contributions.baseClassifications == b.contributions.baseClassifications &&
      a.bindingFor portReview == b.bindingFor portReview &&
      a.resultFor subject == b.resultFor subject && (b.resultFor subject).complete)

#eval show IO Unit from do
  let stubCheck : RequirementKey := .named (.realization pendingTarget) `plannedCheck
  let base := assessedTarget (pendingInput)
  let stub := contribution `plannedTarget {
    key := pendingTarget, context := portContext, body := .planned, required := #[stubCheck] }
  let merged := { base with
    realizations := base.realizations.push stub
    requirements := base.requirements.push (contribution `plannedCheck {
      key := stubCheck, expected := .check `planned_validator }) }
  let checked ← withMockEvidence merged `contentPass targetCheck
    (.check { validator := `mock_target, outcome := .passed })
  let approved ← withMockEvidence checked `plannedPass stubCheck
    (.check { validator := `planned_validator, outcome := .passed })
  let subject := Subject.realization pendingTarget
  let pending ← registry checked
  let forward ← registry approved
  let reversed ← registry (reverseInput approved)
  expect "N1c: a materialized stub retains and waits for its planning requirements"
    ((pending.resultForRequirement targetCheck).complete && (pending.resultFor subject).status == .pending &&
      (forward.realization? pendingTarget).any (fun model =>
        !model.isPlanned && model.documents == #[portDoc] && model.required == canonical #[targetCheck, stubCheck]))
  expect "N1c: composing compatible stub and content in either order preserves bindings and results"
    (forward.contributions.realizations.contains stub &&
      forward.realization? pendingTarget == reversed.realization? pendingTarget &&
      (#[stubCheck, targetCheck].all fun key =>
        (forward.bindingFor key).isSome && forward.bindingFor key == reversed.bindingFor key) &&
      (forward.resultFor subject).complete && forward.resultFor subject == reversed.resultFor subject)
  let content := base.realizations.filter (·.value.key == pendingTarget)
  let withStub (record : Contribution Realization) := { base with realizations := base.realizations.push record }
  let wrongContext := withStub { stub with value.context := Context.forSystem `lean `OtherEdition }
  for candidate in #[wrongContext, reverseInput wrongContext] do
    expect "N1c: stub/content context disagreement retains both provenances"
      (match admit candidate with
       | .ok _ => false
       | .error issues => issues.any fun issue => issue.code == DiagnosticCode.semanticConflict &&
          issue.provenance == canonical (#[stub.provenance] ++ content.map (·.provenance)))
  let some model := content[0]? | throw <| IO.userError "Missing fixture content"
  for conflicting in #[{ model.value with body := .materialized #[] #[] }, { model.value with required := #[] }] do
    expect "N1c: two different content definitions still conflict"
      (rejectsWith (withStub (contribution `conflictingBody conflicting)) DiagnosticCode.semanticConflict)
  expect "N1c: normalization does not hide a producer collision"
    (rejectsWith { merged with realizations := base.realizations.push { stub with provenance := model.provenance } }
      DiagnosticCode.producerCollision)
  let onlyStubs := { merged with realizations :=
    (merged.realizations.filter (·.value.key != pendingTarget)) ++
      #[stub, contribution `anotherPlan { stub.value with required := #[targetCheck] }] }
  let r ← registry (reverseInput onlyStubs)
  expect "N1c: compatible stubs compose their planning requirements without materializing"
    ((r.realization? pendingTarget).any (fun model => model.isPlanned && model.required == canonical #[targetCheck, stubCheck]) &&
      (r.bindingFor stubCheck).isNone && hasIssue (r.resultFor subject) DiagnosticCode.plannedRealization)

#eval show IO Unit from do
  let second : RealizationKey := { pendingTarget with role := `statement }
  let base := requirePortReview (assessedTarget (pendingInput #[pendingTarget, second]))
  let full := { base with realizations := base.realizations.push (contribution `secondTarget {
    key := second, context := portContext, body := .materialized #[] #[portDoc] }) }
  let unavailable ← withMockEvidence full `unavailableTarget targetCheck
    (.check { validator := `mock_target, outcome := .unavailable })
  let approved ← withMockEvidence unavailable `oldApproval portReview mockReview
  for (candidate, reviewCode) in #[(unavailable, DiagnosticCode.noCurrentReview),
      (approved, DiagnosticCode.missingBinding)] do
    let missing := { candidate with realizations := candidate.realizations.filter (·.value.key != second) }
    let stubbed := { candidate with realizations := candidate.realizations.map fun record =>
      if record.value.key == second then { record with value.body := .planned } else record }
    for (input, contentCode) in #[(missing, DiagnosticCode.missingRealization), (stubbed, DiagnosticCode.plannedRealization)] do
      let r ← registry input
      let result := r.resultFor (.translation formalizationKey)
      expect "N1c: a relation result preserves independent content, target, and review blockers"
        (result.status == .blocked && hasIssue result contentCode &&
          hasIssue result DiagnosticCode.validationUnavailable && hasIssue result reviewCode &&
          !hasIssue result DiagnosticCode.unknownSubject &&
          (reviewCode != DiagnosticCode.missingBinding || !hasIssue result DiagnosticCode.noCurrentReview))

#eval show IO Unit from do
  let statement : RealizationKey := { pendingTarget with role := `statement }
  let base := requirePortReview (pendingInput #[statement])
  let relationInput := { base with
    translations := base.translations.map fun c =>
      { c with value.kind := .proves, value.source := #[pendingTarget] }
    requirements := base.requirements.map fun c =>
      { c with value.expected := .review mathematicalProofCriterion `MockReviewer }
    realizations := base.realizations.push (contribution `statementModel {
      key := statement, context := portContext, body := .materialized #[] #[portDoc] }) }
  let proof : Realization := { key := pendingTarget, context := portContext, body := .materialized #[] #[portDoc] }
  let stub : Realization := { proof with body := .planned }
  expect "N1c: a mathematical review cannot use an absent proves endpoint"
    (rejectsWith relationInput DiagnosticCode.wrongProofEndpoints)
  expect "N1c: a mathematical review cannot use a planning stub as a proves endpoint"
    (rejectsWith (withTarget relationInput stub) DiagnosticCode.wrongProofEndpoints)
  let materialized ← registry (withTarget relationInput proof)
  expect "N1c: materialized semantic endpoints admit the review-backed proves relation"
    ((materialized.bindingFor portReview).isSome)
  let unknown := { relationInput with translations := relationInput.translations.map fun record =>
    { record with value.source := #[⟨{ pendingTarget with format := `unknown_format }, .semantic⟩] } }
  expect "N1c: proves materialization checks preserve the endpoint vocabulary diagnostic"
    (rejectsWith unknown DiagnosticCode.unknownVocabulary && !rejectsWith unknown DiagnosticCode.wrongProofEndpoints)

  let stubCheck : RequirementKey := .named (.realization pendingTarget) `plannedCheck
  let formalization := requirePortReview (assessedTarget (pendingInput))
  let empty : Input := { formalization with
    realizations := formalization.realizations.map fun (record : Contribution Realization) =>
      if record.value.key == pendingTarget then { record with value.body := .materialized #[] #[] } else record }
  let planned := { empty with
    realizations := empty.realizations.push (contribution `plannedTarget { stub with required := #[stubCheck] })
    requirements := empty.requirements.push (contribution `plannedCheck {
      key := stubCheck, expected := .check `planned_validator }) }
  for candidate in #[planned, reverseInput planned] do
    expect "N1c: an empty materialized body remains invalid alongside a plan in either order"
      (rejectsWith candidate DiagnosticCode.invalidRealization)


#eval show IO Unit from do
  let custom : RealizationKey := { pendingTarget with role := `transport }
  let other := { custom with origin := `OtherEdition }
  let base := { pendingInput #[custom] with
    vocab := ⟨#[⟨custom.origin, custom.format, #[custom.role]⟩, ⟨other.origin, other.format, #[]⟩]⟩ }
  let r ← registry base
  expect "scoped vocabulary allows an absent custom role only at its declared origin and format"
    ((r.endpointAdmissionIssue? ⟨custom, .semantic⟩).isNone &&
      (r.endpointAdmissionIssue? ⟨other, .semantic⟩).any (·.code == DiagnosticCode.unknownVocabulary))
  let exact ← registry <| withTarget (pendingInput #[custom])
    { key := custom, context := portContext, body := .planned }
  let sibling := { custom with node := `secondPort }
  let withSibling := { pendingInput #[custom] with
    nodes := base.nodes.push (contribution `secondPort { label := sibling.node, title := "Another port" }) }
  let registered ← registry <| withTarget withSibling { key := custom, context := portContext, body := .planned }
  expect "an exact custom planning key does not export its role even to an absent sibling in its own scope"
    ((exact.endpointAdmissionIssue? ⟨custom, .semantic⟩).isNone &&
      (registered.endpointAdmissionIssue? ⟨sibling, .semantic⟩).any (·.code == DiagnosticCode.unknownVocabulary))
  for entry in #[⟨.anonymous, `lean, #[`proof]⟩, ⟨`Edition, .anonymous, #[`proof]⟩,
      (⟨`Edition, `lean, #[.anonymous]⟩ : VocabEntry)] do
    expect "scoped vocabulary rejects empty origins, formats, and role names"
      (rejectsWith { base with vocab.entries := #[entry] } DiagnosticCode.unknownVocabulary)

private def passedTarget : Observation :=
  .check { validator := `mock_target, outcome := .passed }

#eval show IO Unit from do
  let statement := { pendingTarget with role := `statement }
  let checked : RequirementKey := .named (.realization statement) `validate
  let base := requirePortReview (assessedTarget (pendingInput #[statement, pendingTarget]))
  let full := { base with
    realizations := base.realizations.push (contribution `checkedStatement {
      key := statement, context := portContext, body := .materialized #[] #[portDoc], required := #[checked] })
    requirements := base.requirements.push (contribution `statementCheck {
      key := checked, expected := .check `mock_target }) }
  let reviewed ← withMockEvidence (← withMockEvidence full `checked checked passedTarget)
    `approved portReview mockReview
  let r ← registry reviewed
  expect "formalization review completes independently of the pending proof coverage and vouches through the checked statement"
    ((r.coverageResult formalizationKey).any (·.status == .pending) &&
      (r.correspondenceResult formalizationKey).any (·.complete) &&
      (r.resultFor (.translation formalizationKey)).status == .pending &&
      r.isLinkedRealization pendingSource && r.linkedRealizations.contains pendingSource)
  let constrained ← registry { reviewed with translations := reviewed.translations.map fun c =>
    { c with value.required := c.value.required.push targetCheck } }
  expect "the same open proof gates correspondence and linking when explicitly required"
    (constrained.bindingFor portReview == r.bindingFor portReview &&
      (constrained.localResult portReview).complete &&
      (constrained.correspondenceResult formalizationKey).any (·.status == .pending) &&
      !constrained.isLinkedRealization pendingSource &&
      !constrained.linkedRealizations.contains pendingSource)
  let claim : ClaimKey := ⟨formalizationKey, `uncontracted⟩
  let uncontracted ← registry (← withMockEvidence { full with
    claims := #[contribution `uncontractedClaim { key := claim, interpretation := "Unchecked claim" }] }
    `approved portReview mockReview)
  expect "even a passing direct review cannot assess an uncontracted attached claim"
    ((uncontracted.localResult portReview).complete &&
      (uncontracted.correspondenceResult formalizationKey).any (·.status == .unassessed) &&
      (uncontracted.resultFor (.translation formalizationKey)).status == .unassessed)

#eval show IO Unit from do
  let object : ObjectKey := ⟨portContext, "Port.proof"⟩
  let sibling : RealizationKey := { pendingTarget with origin := `SiblingEdition }
  let parentSubject := Subject.realization pendingTarget
  let declarationSubject := Subject.declaration pendingTarget object
  let siblingSubject := Subject.declaration sibling object
  let proof : RequirementKey := .named declarationSubject `proof
  let siblingProof : RequirementKey := .named siblingSubject `proof
  let retired : RequirementKey := .named declarationSubject `retiredReview
  let goal : Goal := { context := portContext, fingerprint := "Port.proof proposition" }
  let model (key : RealizationKey) (req : RequirementKey) : Realization :=
    { key, context := portContext
      body := .materialized #[{ object, projection := .implementation, required := #[req] }] #[] }
  let base := requirePortReview (pendingInput)
  let input := { base with
    objects := #[contribution `sharedObject { key := object, resolution := .resolved }]
    realizations := base.realizations ++ #[
      contribution `proofModel (model pendingTarget proof),
      contribution `siblingModel (model sibling siblingProof)]
    requirements := base.requirements ++ #[
      contribution `proof { key := proof, expected := .proof goal object },
      contribution `siblingProof { key := siblingProof, expected := .proof goal object }]
    bindingInputs := #[contribution `proofSource {
      subject := declarationSubject, name := NativeLean.sourceContext, content := "Checked proof bytes" }] }
  let input ← withMockEvidence input `proofPassed proof (mockProof goal object)
  let input ← withMockEvidence input `siblingPassed siblingProof (mockProof goal object)
  let approved ← withMockEvidence input `approved portReview mockReview
  let control ← registry approved
  expect "the reviewed declaration vouches for the opposite prose before retirement"
    ((control.resultFor parentSubject).complete && control.standingFor (.realization pendingSource) == .linked)
  let r ← registry { approved with retiredBlockers := #[
    ⟨.subject declarationSubject, retired, DiagnosticCode.retiredObligation⟩] }
  let blocked (result : Result) :=
    result.status == .blocked && result.blockedBy == #[retired] && hasIssue result DiagnosticCode.retiredObligation
  let snapshot : Informal.Realizations.Assessment.Snapshot := { registry := r, uses := #[] }
  let items := snapshot.completionItems
  expect "An independent successful sibling cannot substitute for retired work"
    (items.any (fun i => i.request == .subject parentSubject && blocked i.result) &&
      items.any (fun i => i.request == .subject (.realization sibling) && i.result.complete) &&
      items.any (fun i => i.request == .coverage formalizationKey && blocked i.result) &&
      items.any (fun i => i.request == .correspondence formalizationKey && i.result.complete) &&
      !snapshot.completionIndex.progress.blueprint.complete)
  expect "a retired declaration root blocks its exact owner and target coverage while the review stays current"
    ((r.localResult proof).complete && (r.localResult portReview).complete &&
      blocked (r.resultFor declarationSubject) && blocked (r.resultFor parentSubject) &&
      (r.coverageResult formalizationKey).any blocked &&
      (r.correspondenceResult formalizationKey).any (·.complete) &&
      r.standingFor (.realization pendingSource) == .unassessed && !r.isLinkedRealization pendingSource)
  expect "a sibling realization of the same declaration keeps its independent assessment"
    (r.hasSubject declarationSubject && r.hasSubject siblingSubject &&
      !r.hasSubject (.declaration sibling { object with native := "Port.unknown" }) &&
      (r.resultFor siblingSubject).complete && (r.resultFor (.realization sibling)).complete)
  expect "the declaration, parent and coverage retain the same retired root"
    (blocked (r.resultFor declarationSubject) && blocked (r.resultFor (.realization pendingTarget)) &&
      (r.coverageResult formalizationKey).any blocked &&
      blocked (r.resultFor (.translation formalizationKey)) &&
      r.standingFor (.realization pendingTarget) == .waiting)

#eval show IO Unit from do
  let base := assessedTarget (pendingInput)
  let corr := { base with translations := base.translations.map fun c =>
    { c with value.kind := .correspondence, value.required := #[targetCheck] } }
  let r ← registry (← withMockEvidence corr `proofPassed targetCheck passedTarget)
  expect "passing a target proof supplies no mathematical correspondence contract"
    ((r.resultForRequirement targetCheck).complete && (r.resultFor (.realization pendingTarget)).complete &&
      (r.coverageResult formalizationKey).isNone &&
      (r.correspondenceResult formalizationKey).any (·.status == .unassessed) &&
      (r.resultFor (.translation formalizationKey)).status == .unassessed && !r.isLinkedRealization pendingSource)

#eval show IO Unit from do
  let base := assessedTarget (pendingInput)
  let delivery := { base with translations := base.translations.map fun c =>
    { c with value.kind := .informalization, value.source := #[pendingTarget], value.target := #[pendingSource] } }
  let checked ← withMockEvidence delivery `sourcePassed targetCheck passedTarget
  let r ← registry checked
  expect "informalization delivers available prose without assessing or linking it"
    ((r.coverageResult formalizationKey).any (·.complete) &&
      (r.correspondenceResult formalizationKey).isNone &&
      (r.resultFor (.translation formalizationKey)).complete &&
      (r.resultFor (.realization pendingSource)).status == .unassessed && !r.isLinkedRealization pendingSource)
  let reviewed ← withMockEvidence (requirePortReview checked) `deliveryApproved portReview mockReview
  let r ← registry reviewed
  expect "a direct review is sufficient for informalization correspondence and linking"
    ((r.claimsForTranslation formalizationKey).isEmpty &&
      (r.coverageResult formalizationKey).any (·.complete) &&
      (r.correspondenceResult formalizationKey).any (·.complete) && r.isLinkedRealization pendingSource)
  let blank := { checked with documents := checked.documents.map fun row =>
    if row.value.format == `verso then { row with value.text := "  " } else row }
  let stub := { checked with realizations := checked.realizations.map fun row =>
    if row.value.key == pendingSource then { row with value.body := .planned } else row }
  let missing := { checked with
    realizations := checked.realizations.filter (·.value.key != pendingSource)
    vocab.entries := checked.vocab.entries.push ⟨pendingSource.origin, pendingSource.format, #[]⟩ }
  for (input, code) in #[(blank, DiagnosticCode.contentUnavailable), (stub, DiagnosticCode.plannedRealization),
      (missing, DiagnosticCode.missingRealization)] do
    let r ← registry input
    expect "delivery coverage blocks when its prose is blank, planned, or missing"
      ((r.coverageResult formalizationKey).any (fun result => result.status == .blocked && hasIssue result code))

  let native : RealizationKey := { pendingTarget with role := `statement }
  let object : ObjectKey := ⟨portContext, "Port.nativeStatement"⟩
  let withNativeTarget := { checked with
    objects := #[contribution `nativeObject { key := object, resolution := .resolved }]
    realizations := checked.realizations.push (contribution `nativeTarget {
      key := native, context := portContext
      body := .materialized #[{ object, projection := .statement }] #[] }) }
  for targets in #[#[native], #[pendingSource, native]] do
    let r ← registry { withNativeTarget with translations := withNativeTarget.translations.map fun c =>
      { c with value.target := targets.map fun key => ⟨key, .semantic⟩ } }
    let blocked (result : Result) := result.status == .blocked && hasIssue result DiagnosticCode.contentUnavailable
    expect "a documentless native target blocks delivery both alone and beside a valid prose target"
      ((r.coverageResult formalizationKey).any blocked && blocked (r.resultFor (.translation formalizationKey)))

  let jsonDocKey : DocumentKey := { context := Context.prose `Edition, path := "metrics.json" }
  let jsonRealKey : RealizationKey := { pendingSource with format := `json }
  let versoJsonKey : RealizationKey := { pendingSource with role := `proof }
  let withJsonTargets : Input := { checked with
    documents := checked.documents.push (contribution `jsonDoc {
      key := jsonDocKey, format := `json, text := "{\"jobs\":15}" })
    realizations := (checked.realizations.push (contribution `jsonTarget {
      key := jsonRealKey, context := Context.prose `Edition
      body := .materialized #[] #[jsonDocKey] })).push (contribution `versoJsonTarget {
      key := versoJsonKey, context := Context.prose `Edition
      body := .materialized #[] #[jsonDocKey] }) }
  for targets in #[#[jsonRealKey], #[versoJsonKey], #[pendingSource, jsonRealKey], #[pendingSource, versoJsonKey]] do
    let r ← registry { withJsonTargets with translations := withJsonTargets.translations.map fun c =>
      { c with value.target := targets.map fun key => ⟨key, .semantic⟩ } }
    let blocked (result : Result) := result.status == .blocked && hasIssue result DiagnosticCode.contentUnavailable
    expect "a non-prose JSON target blocks informalization delivery (both json key and verso key, alone or beside valid prose)"
      ((r.coverageResult formalizationKey).any blocked && blocked (r.resultFor (.translation formalizationKey)))

  let proseDocKey : DocumentKey := { context := Context.prose `Edition, path := "mixed-prose.md" }
  let mixedKey : RealizationKey := { pendingSource with role := `proof }
  for docs in #[#[proseDocKey, jsonDocKey], #[jsonDocKey, proseDocKey]] do
    let mixedInput : Input := { checked with
      documents := (checked.documents.push (contribution `jsonDoc {
        key := jsonDocKey, format := `json, text := "{\"jobs\":15}" })).push (contribution `proseDoc {
        key := proseDocKey, format := `verso, text := "Delivered prose" })
      realizations := checked.realizations.push (contribution `mixedTarget {
        key := mixedKey, context := Context.prose `Edition
        body := .materialized #[] docs })
      translations := checked.translations.map fun c =>
        { c with value.target := #[⟨mixedKey, .semantic⟩] } }
    let r ← registry mixedInput
    expect "a prose target with an accompanying JSON document completes regardless of document order"
      ((r.coverageResult formalizationKey).any (·.complete) && (r.resultFor (.translation formalizationKey)).complete)

#eval show IO Unit from do
  let base := assessedTarget (pendingInput)
  let other : TranslationKey := .authored `Edition `unrelatedFormalization
  let corr : TranslationKey := .authored `Edition `uncontractedCorrespondence
  let claim : ClaimKey := ⟨formalizationKey, `retiredClaim⟩
  let retired : RequirementKey := .named (.translation formalizationKey) `retiredReview
  let holder : Subject := .translation formalizationKey
  let shared := { base with
    claims := #[contribution `claim { key := claim, interpretation := "Claim with removed review" }]
    translations := base.translations ++ #[
      contribution `unrelated { key := other, kind := .formalization, source := #[pendingSource], target := #[pendingTarget] },
      contribution `corr { key := corr, kind := .correspondence, source := #[pendingSource], target := #[pendingTarget] }]
    retiredBlockers := #[
      ⟨.subject holder, retired, DiagnosticCode.retiredObligation⟩,
      ⟨.subject (.realization pendingSource), retired, DiagnosticCode.retiredObligation⟩,
      ⟨.subject (.claim claim), retired, DiagnosticCode.proofCoverageCorrespondenceDisallowed⟩,
      ⟨.subject (.translation corr), retired, DiagnosticCode.retiredObligation⟩,
      ⟨.subject holder, retired, DiagnosticCode.retiredObligation⟩] }
  let checked ← withMockEvidence shared `proofPassed targetCheck passedTarget
  let r ← registry checked
  for subject in #[holder, .realization pendingSource, .claim claim, .translation corr] do
    let result := r.resultFor subject
    let expected := if subject == .translation corr then Status.unassessed else .blocked
    let code := if subject == .claim claim then DiagnosticCode.proofCoverageCorrespondenceDisallowed
      else DiagnosticCode.retiredObligation
    expect s!"retirement blocks {repr subject} and names the exact retired requirement"
      (result.status == expected && result.blockedBy == #[retired] && hasIssue result code &&
        r.standingFor subject == .unassessed)
  let unchecked := Subject.realization pendingSource
  expect "a retired obligation supplies no local pass to unchecked prose"
    ((r.requiredFor unchecked).isEmpty && !(r.resultFor unchecked).localComplete &&
      r.standingFor unchecked == .unassessed)
  let claimOnly ← registry { checked with
    retiredBlockers := checked.retiredBlockers.filter (·.holder == .subject (.claim claim)) }
  expect "a retired claim root blocks its parent correspondence without a retired parent root"
    ((claimOnly.coverageResult formalizationKey).any (·.complete) &&
      (claimOnly.correspondenceResult formalizationKey).any (fun result => result.status == .blocked &&
        result.blockedBy == #[retired] && hasIssue result DiagnosticCode.proofCoverageCorrespondenceDisallowed) &&
      (claimOnly.resultFor holder).status == .blocked && !claimOnly.isLinkedRealization pendingSource)
  let withoutClaim ← registry { checked with
    claims := #[]
    retiredBlockers := checked.retiredBlockers.filter (·.holder != .subject (.claim claim)) }
  expect "a retired direct subject requirement gates coverage on a contractless formalization"
    ((withoutClaim.coverageResult formalizationKey).any (fun result => result.status == .blocked &&
      result.blockedBy == #[retired]) && (withoutClaim.correspondenceResult formalizationKey).isNone)
  let reviewed ← registry (← withMockEvidence (requirePortReview withoutClaim.contributions)
    `approval portReview mockReview)
  expect "a current review cannot clear a retired root on contracted correspondence"
    ((reviewed.localResult portReview).complete &&
      (reviewed.coverageResult formalizationKey).any (·.complete) &&
      (reviewed.correspondenceResult formalizationKey).any (fun result =>
        result.status == .blocked && result.blockedBy == #[retired]) &&
      !reviewed.isLinkedRealization pendingSource)
  let reversed ← registry (reverseInput checked)
  expect "retired blockers normalize without blocking an unrelated relation with the same checked target"
    (r.contributions.retiredBlockers.size == 4 &&
      r.contributions.retiredBlockers == reversed.contributions.retiredBlockers &&
      (r.resultFor (.translation other)).complete && (r.resultFor (.realization pendingTarget)).complete)
  let dependent : RequirementKey := .named (.realization pendingSource) `dependsOnProof
  let direct := RequirementKey.named retired.subject `directRoot
  let sibling : RequirementKey := .named targetCheck.subject `independentCheck
  let closure := { base with
    realizations := base.realizations.map fun c => if c.value.key == pendingSource then
      { c with value.required := #[dependent] } else c
    requirements := base.requirements ++ #[
      contribution `sibling { key := sibling, expected := .check `mock_target },
      contribution `dependent { key := dependent, expected := .check `mock_target, prerequisites := #[targetCheck] }]
    retiredBlockers := #[
      ⟨.requirement targetCheck, retired, DiagnosticCode.retiredObligation⟩,
      ⟨.requirement targetCheck, retired, DiagnosticCode.retiredObligation⟩,
      ⟨.subject targetCheck.subject, direct, DiagnosticCode.retiredObligation⟩] }
  let closure ← withMockEvidence (← withMockEvidence closure `proofPassed targetCheck passedTarget)
    `dependentPassed dependent passedTarget
  let r ← registry (← withMockEvidence closure `siblingPassed sibling passedTarget)
  expect "a retired prerequisite affects only its holder among checks on the same subject"
    (r.resultForRequirement sibling).complete
  expect "retired prerequisites block local passes and propagate the retired identity transitively"
    (r.contributions.retiredBlockers.size == 2 && (r.resultFor targetCheck.subject).blockedBy.contains direct &&
      #[targetCheck, dependent].all fun key =>
        let result := r.resultForRequirement key
        (r.localResult key).complete && result.status == .blocked && result.blockedBy.contains retired && !result.blockedBy.contains direct &&
          result.diagnostics.any (fun d => d.code == DiagnosticCode.retiredObligation &&
            d.subject == (toJson retired).compress) && r.standingFor key.subject == .waiting)

#eval show IO Unit from do
  let q : RequirementKey := .named (.realization pendingSource) `q
  let q₂ : RequirementKey := .named (.realization pendingSource) `q₂
  let base := requirePortReview (assessedTarget (pendingInput))
  let withoutPrereqs ← withMockEvidence base `approval portReview mockReview
  let original ← registry withoutPrereqs
  let retire (input : Input) (retired : RequirementKey) : Input :=
    { input with retiredBlockers := #[⟨.requirement portReview, retired, DiagnosticCode.retiredObligation⟩] }
  let withRetired ← registry (retire withoutPrereqs q)
  let replaced ← registry (retire withoutPrereqs q₂)
  expect "adding or replacing a retired prerequisite changes the exact v6 binding"
    ((original.localResult portReview).complete && original.bindingFor portReview != withRetired.bindingFor portReview &&
      withRetired.bindingFor portReview != replaced.bindingFor portReview &&
      original.bindingFor portReview != replaced.bindingFor portReview)
  for (r, retired) in #[(withRetired, q), (replaced, q₂)] do
    let loc := r.localResult portReview
    let closed := r.resultForRequirement portReview
    expect "a saved approval without prerequisites is stale when a retired identity is introduced"
      (hasIssue loc DiagnosticCode.staleContent && !loc.complete &&
        closed.status == .blocked && closed.blockedBy == #[retired])
  let withLive := { base with
    requirements := (base.requirements.map fun c =>
      if c.value.key == portReview then { c with value.prerequisites := #[q] } else c).push
      (contribution `livePrerequisite { key := q, expected := .check `mock_target }) }
  let withLive ← withMockEvidence withLive `prerequisitePassed q passedTarget
  let withLive ← withMockEvidence withLive `approval portReview mockReview
  let live ← registry withLive
  let archived ← registry (retire { withLive with
    requirements := (withLive.requirements.filter (·.value.key != q)).map fun c =>
      if c.value.key == portReview then { c with value.prerequisites := #[] } else c
    evidence := withLive.evidence.filter (·.value.requirement != q) } q)
  let result := archived.resultForRequirement portReview
  expect "retiring the same prerequisite preserves its approved binding while blocking closure"
    ((live.resultForRequirement portReview).complete &&
      archived.bindingFor portReview == live.bindingFor portReview && (archived.localResult portReview).complete &&
      (archived.requirement? portReview).any (·.prerequisites.isEmpty) &&
      result.status == .blocked && result.blockedBy == #[q] && hasIssue result DiagnosticCode.retiredObligation)

-- A claim-only relation binds both sides and its context; a coverage-only
-- relation shares a reviewed endpoint but also has an unchecked prose target.
#eval show IO Unit from do
  let contextKey : RealizationKey := ⟨`background, `fixture, `verso, `statement⟩
  let contextDoc : DocumentKey := ⟨informalContext, "Background.lean"⟩
  let deliveryKey : TranslationKey := .authored `fixture `deliverProse
  let goalKey : RequirementKey := .named (.claim claimKey) `foreignWitness
  let goalDoc : DocumentKey := ⟨rocqContext, "SeparateGoal.v"⟩
  let witnessDoc : DocumentKey := ⟨rocqContext, "SeparateWitness.v"⟩
  let witness : ObjectKey := ⟨rocqContext, "External.witness"⟩
  let goal : Goal := { context := rocqContext, fingerprint := "goal:independent", documents := #[goalDoc] }
  let input : Input := { fixture with
    nodes := fixture.nodes ++ #[
      contribution `background { label := contextKey.node, title := "Context only" },
      contribution `detached { label := `detached, title := "No realizations" }]
    documents := fixture.documents ++ #[
      contribution `contextDoc { key := contextDoc, format := `verso, text := "Auxiliary prose" },
      contribution `goalDoc { key := goalDoc, format := `rocq, text := "Independent goal" },
      contribution `witnessDoc { key := witnessDoc, format := `rocq, text := "Independent witness" }]
    objects := fixture.objects.push (contribution `witness {
      key := witness, resolution := .resolved, document := some witnessDoc })
    realizations := fixture.realizations.push (contribution `contextModel {
      key := contextKey, context := informalContext, body := .materialized #[] #[contextDoc] })
    translations := (fixture.translations.map fun row =>
      { row with value.kind := .formalization, value.target := #[leanProofKey] }).push (contribution `delivery {
        key := deliveryKey, kind := .informalization, source := #[leanProofKey], target := #[informalKey] })
    claims := fixture.claims.map fun row => { row with value.required := row.value.required.push goalKey }
    requirements := (fixture.requirements.filter (·.value.key != relationReviewKey)).push
      (contribution `goalCheck { key := goalKey, expected := .proof goal witness })
    vocab := ⟨#[⟨contextKey.origin, contextKey.format, #[]⟩]⟩ }

  for contextInSource in #[true, false] do
    let withContext := { input with translations := input.translations.map fun row =>
      if row.value.key != translationKey then row else
        if contextInSource then { row with value.source := row.value.source.push ⟨contextKey, .context⟩ }
        else { row with value.target := row.value.target.push ⟨contextKey, .context⟩ } }
    let checked ← withMockEvidence withContext `foreignWitness goalKey (mockProof goal witness)
    let checked ← withMockEvidence checked `leanProof proofKey (mockProof BlueprintRealizations.goal)
    let approved ← withMockEvidence checked `approvedReview reviewKey mockReview
    let missing := { approved with realizations := approved.realizations.filter (·.value.key != contextKey) }
    let stub := { approved with realizations := approved.realizations.map fun row =>
      if row.value.key == contextKey then { row with value.body := .planned } else row }
    for (candidate, unavailableCode) in #[(approved, none), (stub, some DiagnosticCode.plannedRealization),
        (missing, some DiagnosticCode.missingRealization)] do
      let materialized := unavailableCode.isNone
      let demand ← registry candidate
      let eager ← match admitWithDemandMode candidate false with
        | .ok r => pure r
        | .error diagnostics => throw <| IO.userError s!"Eager evaluator rejected {repr diagnostics}"
      expect "demand and eager bindings, requirement availability, review selection and closure agree"
        (demand.requirements.all fun req =>
          demand.bindingFor req.key == eager.bindingFor req.key &&
          demand.requirementAvailabilityFor req.key == eager.requirementAvailabilityFor req.key &&
          (match demand.selectedReview req.key, eager.selectedReview req.key with
           | .ok a, .ok b => a == b
           | .error a, .error b => a == b
           | _, _ => false) &&
          demand.localResult req.key == eager.localResult req.key &&
          demand.resultForRequirement req.key == eager.resultForRequirement req.key)
      let subjects := #[Subject.realization contextKey, .realization informalKey,
        .declaration leanProofKey leanObject, .realization rocqKey, .declaration rocqKey rocqObject,
        .translation translationKey, .translation deliveryKey, .claim claimKey]
      expect "demand preserves availability, including materialization, even for subjects with no digest demand"
        (subjects.all fun subject =>
          demand.contentAvailabilityFor subject == eager.contentAvailabilityFor subject &&
          demand.resultFor subject == eager.resultFor subject)
      let projectionMatches (result : Result) :=
        match unavailableCode with
        | none => result.complete
        | some code => result.status == .blocked && hasIssue result code
      expect "context availability gates both projections and claim-only bindings while unrelated delivery stays complete"
        ((demand.bindingFor reviewKey).isSome == materialized &&
          (demand.bindingFor goalKey).isSome == materialized &&
          (demand.coverageResult translationKey).any projectionMatches &&
          (demand.correspondenceResult translationKey).any projectionMatches &&
          (demand.contentAvailabilityFor (.translation translationKey)).any (·.unmaterialized) == !materialized &&
          (demand.coverageResult deliveryKey).any (·.complete) &&
          (demand.correspondenceResult deliveryKey).isNone)
      let demandDisplay := Informal.RealizationDisplay.Index.build demand
      let eagerDisplay := Informal.RealizationDisplay.Index.build eager
      for node in #[leanKey.node, contextKey.node, `detached, `unknown] do
        expect "demand and eager displays agree, including context-only incidences"
          (demandDisplay.node node == eagerDisplay.node node)
      let display := demandDisplay.node contextKey.node
      expect "context-only display includes the incident link, proof and claim review evidence"
        (display.links.map (·.key) == #[translationKey] && display.links.any (fun link =>
          link.claims.any fun claim => claim.name == claimKey.name.toString &&
            claim.requirements.any (·.name == "foreignWitness") &&
            claim.requirements.any (fun req => req.name == "correspondence_review" && !req.evidence.isEmpty)))
      expect "the exact proof contract keeps its selected goal document"
        ((demand.document? goalDoc).isSome && (demand.requirement? goalKey).any fun req =>
          match req.expected with
          | .proof goal _ => goal.documents.contains goalDoc
          | _ => false)

end PendingEndpoints

section Standing

private def allStandings : Array Standing :=
  #[.missing, .stub, .unfinished, .unassessed, .reviewOutOfDate,
    .awaitingReview, .waiting, .linked, .complete]

-- Wire round-trip and kebab-case JSON encoding for Validation.Standing.
#eval show IO Unit from do
  for s in allStandings do
    expect s!"standing: wire round-trip for {repr s}"
      (Standing.ofWireName? s.wireName == some s &&
        (fromJson? (toJson s) : Except String Standing).toOption == some s)
  expect "standing: kebab-case wire strings match contract"
    (Standing.reviewOutOfDate.wireName == "review-out-of-date" &&
      Standing.awaitingReview.wireName == "awaiting-review" &&
      Standing.ofWireName? "bogus" == none)

-- Standing precedence, display projection, and soundness gates.
#eval show IO Unit from do
  let proseKey : RealizationKey := ⟨`standing_node, `proj, `verso, `statement⟩
  let leanKey : RealizationKey := ⟨`standing_node, `proj, `lean, `statement⟩
  let ctxKey : RealizationKey := ⟨`standing_node, `proj, `lean, `context⟩
  let depKey : RealizationKey := ⟨`standing_dep, `proj, `lean, `statement⟩
  let proseCtx : Context := { project := `proj, system := none }
  let leanCtx : Context := { project := `proj, system := some `lean }
  let proseDoc : DocumentKey := { context := proseCtx, path := "Standing.md" }
  let leanDoc : DocumentKey := { context := leanCtx, path := "Standing.lean" }
  let ctxDoc : DocumentKey := { context := leanCtx, path := "StandingCtx.lean" }
  let depDoc : DocumentKey := { context := leanCtx, path := "StandingDep.lean" }
  let leanCheck : RequirementKey := .named (.realization leanKey) `check1
  let leanCheck2 : RequirementKey := .named (.realization leanKey) `check2
  let ctxCheck : RequirementKey := .named (.realization ctxKey) `ctxCheck
  let depCheck : RequirementKey := .named (.realization depKey) `depCheck
  let formKey : TranslationKey := .authored `proj `standing_form
  let formClaim : ClaimKey := ⟨formKey, `correspondence⟩
  let claimReview : RequirementKey := .named (.claim formClaim) `claimReview
  let passCheck : Observation := .check { validator := `v1, outcome := .passed, coverage := .dependencyClosure }
  let failCheck : Observation := .check { validator := `v1, outcome := .failed, coverage := .dependencyClosure, explanation := "MOCK sorry" }
  let unavailCheck : Observation := .check { validator := `v2, outcome := .unavailable, coverage := .dependencyClosure, explanation := "MOCK offline" }
  let passReview : Observation := .review { criterion := `corr, reviewer := `Alice, outcome := .passed, coverage := .dependencyClosure }
  let rejectReview : Observation := .review { criterion := `corr, reviewer := `Alice, outcome := .failed, coverage := .dependencyClosure, explanation := "MOCK mismatch" }

  let baseInput : Input := {
    vocab := ⟨#[⟨`proj, `lean, #[`context]⟩]⟩
    nodes := #[contribution `n1 { label := `standing_node, title := "Standing Node" },
      contribution `n2 { label := `standing_dep, title := "Standing Dep" }]
    documents := #[
      contribution `d1 { key := proseDoc, format := `verso, text := "Prose statement" },
      contribution `d2 { key := leanDoc, format := `lean, text := "Lean statement" },
      contribution `d3 { key := ctxDoc, format := `lean, text := "Lean context" },
      contribution `d4 { key := depDoc, format := `lean, text := "Lean dep" }]
    realizations := #[
      contribution `rProse { key := proseKey, context := proseCtx, body := .materialized #[] #[proseDoc] },
      contribution `rLean { key := leanKey, context := leanCtx, body := .materialized #[] #[leanDoc], required := #[leanCheck] },
      contribution `rCtx { key := ctxKey, context := leanCtx, body := .materialized #[] #[ctxDoc], required := #[ctxCheck] },
      contribution `rDep { key := depKey, context := leanCtx, body := .materialized #[] #[depDoc], required := #[depCheck] }]
    translations := #[contribution `tForm {
      key := formKey, kind := .formalization
      source := #[⟨proseKey, .semantic⟩]
      target := #[⟨leanKey, .semantic⟩, ⟨ctxKey, .context⟩] }]
    requirements := #[
      contribution `qLean { key := leanCheck, expected := .check `v1, coverage := .dependencyClosure },
      contribution `qCtx { key := ctxCheck, expected := .check `v1, coverage := .dependencyClosure },
      contribution `qDep { key := depCheck, expected := .check `v1, coverage := .dependencyClosure }] }

  -- 1. Missing subject and missing endpoint.
  let missingTargetInput := { baseInput with
    realizations := baseInput.realizations.filter (·.value.key != leanKey)
    requirements := baseInput.requirements.filter (·.value.key != leanCheck) }
  let rMissing ← registry missingTargetInput
  expect "standing: absent subject reports missing"
    (rMissing.standingFor (.realization leanKey) == .missing)
  expect "standing: translation with missing target reports missing"
    (rMissing.standingFor (.translation formKey) == .missing)

  -- 2. Stub realization and translation touching stub (missing beats stub).
  let stubTargetInput := { baseInput with
    realizations := baseInput.realizations.map fun c =>
      if c.value.key == leanKey then { c with value := { c.value with body := .planned } } else c }
  let rStub ← registry stubTargetInput
  expect "standing: stub realization and incident translation report stub"
    (rStub.standingFor (.realization leanKey) == .stub &&
      rStub.standingFor (.translation formKey) == .stub)
  let missingAndStub := { stubTargetInput with
    realizations := stubTargetInput.realizations.filter (·.value.key != ctxKey)
    requirements := stubTargetInput.requirements.filter (·.value.key != ctxCheck) }
  let rMissingStub ← registry missingAndStub
  expect "standing: missing endpoint takes precedence over stub endpoint"
    (rMissingStub.standingFor (.translation formKey) == .missing)

  -- 3 & 4. Known failure (unfinished) beats unavailable provider (unassessed),
  -- both across separate requirements AND on the same requirement in either order;
  -- absent, stale-only, wrong-validator, or passing subject-only non-review evidence
  -- reports unassessed (never unfinished), while failing subject-only reports unfinished.
  let twoChecks := { baseInput with
    realizations := baseInput.realizations.map fun c =>
      if c.value.key == leanKey then { c with value.required := #[leanCheck, leanCheck2] } else c
    requirements := baseInput.requirements.push (contribution `qLean2 { key := leanCheck2, expected := .check `v2 }) }
  let bothBad ← withMockEvidence twoChecks `eFail leanCheck failCheck
  let bothBad ← withMockEvidence bothBad `eUnavail leanCheck2 unavailCheck
  let rBothBad ← registry bothBad
  expect "standing: active failure beats unavailable check across requirements"
    (rBothBad.standingFor (.realization leanKey) == .unfinished)
  let unavailSame : Observation := .check { validator := `v1, outcome := .unavailable, coverage := .dependencyClosure, explanation := "MOCK offline same" }
  let sameReqFailFirst ← withMockEvidence baseInput `eSameFail leanCheck failCheck
  let sameReqFailFirst ← withMockEvidence sameReqFailFirst `eSameUnavail leanCheck unavailSame
  let sameReqUnavailFirst ← withMockEvidence baseInput `eSameUnavail leanCheck unavailSame
  let sameReqUnavailFirst ← withMockEvidence sameReqUnavailFirst `eSameFail leanCheck failCheck
  for candidate in #[sameReqFailFirst, sameReqUnavailFirst] do
    let rSame ← registry candidate
    expect "standing: failed + unavailable observations on the same requirement report unfinished in either order"
      (rSame.standingFor (.realization leanKey) == .unfinished)
  let onlyUnavail ← withMockEvidence twoChecks `ePass leanCheck passCheck
  let onlyUnavail ← withMockEvidence onlyUnavail `eUnavail leanCheck2 unavailCheck
  let rUnavail ← registry onlyUnavail
  expect "standing: unavailable check without active failure reports unassessed"
    (rUnavail.standingFor (.realization leanKey) == .unassessed)
  let rAbsent ← registry baseInput
  expect "standing: absent non-review evidence reports unassessed (not unfinished)"
    (rAbsent.standingFor (.realization leanKey) == .unassessed &&
      rAbsent.standingFor (.realization ctxKey) == .unassessed)
  let staleNonReviewBase ← withMockEvidence baseInput `ePassBeforeEdit leanCheck passCheck
  let staleNonReview := { staleNonReviewBase with documents := staleNonReviewBase.documents.map fun c =>
    if c.value.key == leanDoc then { c with value.text := "Edited lean statement" } else c }
  let rStaleNonReview ← registry staleNonReview
  expect "standing: stale-only non-review evidence reports unassessed (not unfinished)"
    (rStaleNonReview.standingFor (.realization leanKey) == .unassessed)
  let passSubjectOnly : Observation := .check { validator := `v1, outcome := .passed, coverage := .subject }
  let failSubjectOnly : Observation := .check { validator := `v1, outcome := .failed, coverage := .subject, explanation := "MOCK local fail" }
  let wrongValidatorObs : Observation := .check { validator := `other_validator, outcome := .failed, coverage := .dependencyClosure, explanation := "MOCK other" }
  let rPassSubjectOnly ← registry (← withMockEvidence baseInput `ePassSubj leanCheck passSubjectOnly)
  let rFailSubjectOnly ← registry (← withMockEvidence baseInput `eFailSubj leanCheck failSubjectOnly)
  let rWrongValidator ← registry (← withMockEvidence baseInput `eWrongVal leanCheck wrongValidatorObs)
  expect "standing: passing subject-only check and unrelated validator stay unassessed, while failing subject-only reports unfinished"
    (rPassSubjectOnly.standingFor (.realization leanKey) == .unassessed &&
      rWrongValidator.standingFor (.realization leanKey) == .unassessed &&
      rFailSubjectOnly.standingFor (.realization leanKey) == .unfinished)

  -- Passing proof observation with omitted actualType stays unassessed,
  -- mismatched actualType reports unfinished, matching actualType completes.
  let proofObj : ObjectKey := { context := leanCtx, native := "Standing.proofDecl" }
  let proofRealKey : RealizationKey := ⟨`standing_node, `proj, `lean, `proof⟩
  let proofReq : RequirementKey := .named (.declaration proofRealKey proofObj) `proofGoal
  let expectedGoal : Goal := { context := leanCtx, fingerprint := "goal:P" }
  let wrongGoal : Goal := { context := leanCtx, fingerprint := "goal:Q" }
  let proofBase : Input := {
    nodes := #[contribution `pgn { label := `standing_node, title := "Proof Goal Node" }]
    objects := #[contribution `pgo { key := proofObj, resolution := .resolved }]
    realizations := #[contribution `pgr {
      key := proofRealKey, context := leanCtx
      body := .materialized #[{ object := proofObj, projection := .implementation, required := #[proofReq] }] #[] }]
    requirements := #[contribution `pgq {
      key := proofReq, expected := .proof expectedGoal proofObj, coverage := .dependencyClosure }]
    bindingInputs := #[
      contribution `pgb1 { subject := .declaration proofRealKey proofObj, name := NativeLean.sourceContext, content := "body" },
      contribution `pgb2 { subject := .declaration proofRealKey proofObj, requirement := some proofReq, name := NativeLean.expectedContext, content := "goal:P" }] }
  let mkProofObs (actualType : Option Goal) : Observation :=
    .proof { witness := proofObj, actualType, outcome := .passed, coverage := .dependencyClosure }
  let rProofNone ← registry (← withMockEvidence proofBase `pgeNone proofReq (mkProofObs none))
  let rProofWrong ← registry (← withMockEvidence proofBase `pgeWrong proofReq (mkProofObs (some wrongGoal)))
  let rProofMatch ← registry (← withMockEvidence proofBase `pgeMatch proofReq (mkProofObs (some expectedGoal)))
  expect "standing: passing proof with omitted actualType is unassessed, wrong actualType is unfinished, matching actualType completes"
    (!(rProofNone.resultFor (.declaration proofRealKey proofObj)).complete &&
      rProofNone.standingFor (.declaration proofRealKey proofObj) == .unassessed &&
      rProofNone.standingFor (.realization proofRealKey) == .unassessed &&
      !(rProofWrong.resultFor (.declaration proofRealKey proofObj)).complete &&
      rProofWrong.standingFor (.declaration proofRealKey proofObj) == .unfinished &&
      rProofWrong.standingFor (.realization proofRealKey) == .unfinished &&
      (rProofMatch.resultFor (.declaration proofRealKey proofObj)).complete &&
      rProofMatch.standingFor (.declaration proofRealKey proofObj) == .complete &&
      rProofMatch.standingFor (.realization proofRealKey) == .complete)

  -- 5, 6, 7, 8, 9, 10. Coverage-only formalization vs review-backed correspondence.
  let covOnly ← withMockEvidence baseInput `ePass leanCheck passCheck
  let covWithFailingCtx ← withMockEvidence covOnly `eCtxFail ctxCheck failCheck
  let rCov ← registry covWithFailingCtx
  expect "standing: coverage-only formalization completes even when context endpoint is unfinished"
    (rCov.standingFor (.realization leanKey) == .complete &&
      rCov.standingFor (.realization ctxKey) == .unfinished &&
      rCov.standingFor (.translation formKey) == .complete)
  expect "standing: coverage-only formalization NEVER marks unchecked prose as linked"
    (rCov.standingFor (.realization proseKey) == .unassessed)
  let rCovWaiting ← registry baseInput
  expect "standing: coverage-only formalization with incomplete target reports waiting"
    (rCovWaiting.standingFor (.translation formKey) == .waiting)

  -- Structural local contract gap (uncontracted claim on formalization with open target)
  -- reports unassessed rather than waiting.
  let uncontractedClaimKey : ClaimKey := ⟨formKey, `uncontracted⟩
  let uncontractedClaimInput := { baseInput with
    claims := #[contribution `cEmpty { key := uncontractedClaimKey, interpretation := "MOCK bare claim", required := #[] }] }
  let rUncontracted ← registry uncontractedClaimInput
  expect "standing: uncontracted claim on formalization with open target reports unassessed (not waiting)"
    (rUncontracted.standingFor (.translation formKey) == .unassessed &&
      rUncontracted.standingFor (.claim uncontractedClaimKey) == .unassessed)

  -- Add explicit correspondence claim + review requirement.
  let reviewedBase := { covOnly with
    claims := #[contribution `cForm { key := formClaim, interpretation := "MOCK alignment", required := #[claimReview] }]
    requirements := covOnly.requirements.push (contribution `qReview {
      key := claimReview, expected := .review `corr `Alice, coverage := .dependencyClosure }) }
  let rAwaiting ← registry reviewedBase
  expect "standing: missing review reports awaitingReview"
    (rAwaiting.standingFor (.claim formClaim) == .awaitingReview &&
      rAwaiting.standingFor (.translation formKey) == .awaitingReview &&
      rAwaiting.standingFor (.realization proseKey) == .unassessed)
  let rejected ← withMockEvidence reviewedBase `eReject claimReview rejectReview
  let rRejected ← registry rejected
  expect "standing: rejected review reports unfinished (not awaitingReview)"
    (rRejected.standingFor (.claim formClaim) == .unfinished &&
      rRejected.standingFor (.translation formKey) == .unfinished)
  let rejectSubj : Observation := .review { criterion := `corr, reviewer := `Alice, outcome := .failed, coverage := .subject, explanation := "MOCK partial reject" }
  let rRejectSubj ← registry (← withMockEvidence reviewedBase `eRejectSubj claimReview rejectSubj)
  let unavailReview : Observation := .review { criterion := `corr, reviewer := `Alice, outcome := .unavailable, coverage := .dependencyClosure, explanation := "MOCK offline reviewer" }
  let rUnavailReview ← registry (← withMockEvidence reviewedBase `eUnavailRev claimReview unavailReview)
  expect "standing: rejected partial-coverage review reports unfinished while unavailable review reports unassessed"
    (rRejectSubj.standingFor (.claim formClaim) == .unfinished &&
      rUnavailReview.standingFor (.claim formClaim) == .unassessed)
  let approved ← withMockEvidence reviewedBase `eApprove claimReview passReview
  let rApproved ← registry approved
  expect "standing: complete correspondence marks unchecked prose as linked and completes translation"
    (rApproved.standingFor (.claim formClaim) == .complete &&
      rApproved.standingFor (.translation formKey) == .complete &&
      rApproved.standingFor (.realization proseKey) == .linked &&
      rApproved.claimsForTranslation formKey == rApproved.claims.filter (·.key.translation == formKey))
  let stale := { approved with documents := approved.documents.map fun c =>
    if c.value.key == proseDoc then { c with value.text := "Edited prose statement" } else c }
  let rStale ← registry stale
  expect "standing: edited content turns selected review into reviewOutOfDate and drops linked"
    (rStale.standingFor (.claim formClaim) == .reviewOutOfDate &&
      rStale.standingFor (.translation formKey) == .reviewOutOfDate &&
      rStale.standingFor (.realization proseKey) == .unassessed)

  -- Review whose Lean semantic descriptor is missing (semantic-context-unavailable)
  -- reports unassessed, NOT awaitingReview, even with a selected passing judgment.
  let semObj : ObjectKey := { context := leanCtx, native := "Standing.semDecl" }
  let semLeanKey : RealizationKey := ⟨`standing_node, `proj, `lean, `statement⟩
  let semCheck : RequirementKey := .named (.declaration semLeanKey semObj) `semDeclCheck
  let semRelKey : TranslationKey := .authored `proj `standing_sem_form
  let semClaimKey : ClaimKey := ⟨semRelKey, `corr⟩
  let semReviewReq : RequirementKey := .named (.claim semClaimKey) `semReview
  let semInput : Input := {
    nodes := #[contribution `sn { label := `standing_node, title := "Semantic Review Node" }]
    documents := #[contribution `sd { key := proseDoc, format := `verso, text := "Prose" }]
    objects := #[contribution `so { key := semObj, resolution := .resolved }]
    realizations := #[
      contribution `srProse { key := proseKey, context := proseCtx, body := .materialized #[] #[proseDoc] },
      contribution `srLean {
        key := semLeanKey, context := leanCtx
        body := .materialized #[{ object := semObj, projection := .statement, required := #[semCheck] }] #[] }]
    translations := #[contribution `st {
      key := semRelKey, kind := .formalization
      source := #[⟨proseKey, .semantic⟩], target := #[⟨semLeanKey, .semantic⟩] }]
    claims := #[contribution `sc { key := semClaimKey, interpretation := "MOCK alignment", required := #[semReviewReq] }]
    requirements := #[
      contribution `sqCheck { key := semCheck, expected := .check `v1 },
      contribution `sqRev { key := semReviewReq, expected := .review `corr `Alice }]
    bindingInputs := #[
      contribution `sb { subject := .declaration semLeanKey semObj, name := NativeLean.statementContext, content := "stmt" }] }
  let semChecked ← withMockEvidence semInput `seCheck semCheck passCheck
  let semApproved ← withMockEvidence semChecked `seRev semReviewReq passReview
  let semMissingDescriptor := { semApproved with bindingInputs := #[] }
  let rSemMissing ← registry semMissingDescriptor
  expect "standing: unavailable semantic descriptor on reviewed claim reports unassessed (not awaitingReview)"
    (rSemMissing.standingFor (.claim semClaimKey) == .unassessed &&
      rSemMissing.standingFor (.translation semRelKey) == .unassessed &&
      rSemMissing.standingFor (.realization proseKey) == .unassessed)

  -- Opposite-side peer rule for `linked`: a complete co-source beside an unchecked
  -- co-source and unchecked target MUST NOT mark the unchecked co-source as linked.
  let coSourceChecked : RealizationKey := ⟨`standing_node, `proj, `lean, `statement⟩
  let coSourceUnchecked : RealizationKey := ⟨`standing_node, `proj, `verso, `statement⟩
  let targetUnchecked : RealizationKey := ⟨`standing_node, `proj, `verso, `context⟩
  let coTargetDoc : DocumentKey := { context := proseCtx, path := "StandingTarget.md" }
  let coRelKey : TranslationKey := .authored `proj `standing_cosource
  let coClaimKey : ClaimKey := ⟨coRelKey, `corr⟩
  let coRevReq : RequirementKey := .named (.claim coClaimKey) `coReview
  let coInput : Input := {
    nodes := #[contribution `cn { label := `standing_node, title := "CoSource Node" }]
    documents := #[
      contribution `cd1 { key := proseDoc, format := `verso, text := "Prose A" },
      contribution `cd2 { key := leanDoc, format := `lean, text := "Lean A" },
      contribution `cd3 { key := coTargetDoc, format := `verso, text := "Prose Target" }]
    realizations := #[
      contribution `cr1 { key := coSourceChecked, context := leanCtx, body := .materialized #[] #[leanDoc], required := #[leanCheck] },
      contribution `cr2 { key := coSourceUnchecked, context := proseCtx, body := .materialized #[] #[proseDoc] },
      contribution `cr3 { key := targetUnchecked, context := proseCtx, body := .materialized #[] #[coTargetDoc] }]
    translations := #[contribution `ct {
      key := coRelKey, kind := .correspondence
      source := #[⟨coSourceChecked, .semantic⟩, ⟨coSourceUnchecked, .semantic⟩]
      target := #[⟨targetUnchecked, .semantic⟩] }]
    claims := #[contribution `cc { key := coClaimKey, interpretation := "MOCK multi-source corr", required := #[coRevReq] }]
    requirements := #[
      contribution `cq1 { key := leanCheck, expected := .check `v1 },
      contribution `cq2 { key := coRevReq, expected := .review `corr `Alice }] }
  let coEv ← withMockEvidence coInput `ce1 leanCheck passCheck
  let coEv ← withMockEvidence coEv `ce2 coRevReq passReview
  let rCo ← registry coEv
  expect "standing: linked requires a complete opposite-side semantic peer (co-source cannot vouch for co-source)"
    (rCo.standingFor (.translation coRelKey) == .complete &&
      rCo.standingFor (.realization coSourceChecked) == .complete &&
      rCo.standingFor (.realization targetUnchecked) == .linked &&
      rCo.standingFor (.realization coSourceUnchecked) == .unassessed &&
      rCo.linkedRealizations.contains targetUnchecked &&
      !rCo.linkedRealizations.contains coSourceUnchecked &&
      rCo.isLinkedRealization targetUnchecked &&
      !rCo.isLinkedRealization coSourceUnchecked)

  -- Unreviewed informalization (0 claims and 0 translation-owned reviews) is NOT
  -- correspondence-eligible and MUST NOT mark an unchecked peer as linked.
  let infRelKey : TranslationKey := .authored `proj `standing_inf
  let infCheckReq : RequirementKey := .named (.translation infRelKey) `infCheck
  let infInput : Input := {
    nodes := #[contribution `in1 { label := `standing_node, title := "Inf Node" }]
    documents := #[
      contribution `id1 { key := proseDoc, format := `verso, text := "Prose" },
      contribution `id2 { key := leanDoc, format := `lean, text := "Lean" }]
    realizations := #[
      contribution `irLean { key := leanKey, context := leanCtx, body := .materialized #[] #[leanDoc], required := #[leanCheck] },
      contribution `irProse { key := proseKey, context := proseCtx, body := .materialized #[] #[proseDoc] }]
    translations := #[contribution `it {
      key := infRelKey, kind := .informalization
      source := #[⟨leanKey, .semantic⟩], target := #[⟨proseKey, .semantic⟩]
      required := #[infCheckReq] }]
    requirements := #[
      contribution `iq1 { key := leanCheck, expected := .check `v1, coverage := .dependencyClosure },
      contribution `iq2 { key := infCheckReq, expected := .check `v1, coverage := .dependencyClosure }] }
  let infEv ← withMockEvidence infInput `ie1 leanCheck passCheck
  let infEv ← withMockEvidence infEv `ie2 infCheckReq passCheck
  let rInf ← registry infEv
  expect "standing: unreviewed informalization is not correspondence-eligible and never marks unchecked prose as linked"
    (!attestsCorrespondence .informalization false &&
      (rInf.translation? infRelKey).any (!rInf.isCorrespondenceEligible ·) &&
      rInf.standingFor (.realization proseKey) == .unassessed &&
      !rInf.linkedRealizations.contains proseKey)

  -- Completed proves relation NEVER marks an unchecked statement realization as linked.
  let provesProofKey : RealizationKey := ⟨`standing_node, `proj, `lean, `proof⟩
  let provesStmtKey : RealizationKey := ⟨`standing_node, `proj, `lean, `statement⟩
  let provesObj : ObjectKey := { context := leanCtx, native := "Standing.thm" }
  let provesRelKey : TranslationKey := .authored `proj `standing_proves
  let provesProofReq : RequirementKey := .named (.declaration provesProofKey provesObj) `proofCheck
  let provesRelReq : RequirementKey := .named (.translation provesRelKey) `ownType
  let provesInput : Input := {
    nodes := #[contribution `pn { label := `standing_node, title := "Proves Node" }]
    objects := #[contribution `po { key := provesObj, resolution := .resolved }]
    realizations := #[
      contribution `prProof {
        key := provesProofKey, context := leanCtx
        body := .materialized #[{ object := provesObj, projection := .implementation, required := #[provesProofReq] }] #[] },
      contribution `prStmt {
        key := provesStmtKey, context := leanCtx
        body := .materialized #[{ object := provesObj, projection := .statement, required := #[] }] #[] }]
    translations := #[contribution `pt {
      key := provesRelKey, kind := .proves
      source := #[⟨provesProofKey, .semantic⟩], target := #[⟨provesStmtKey, .semantic⟩]
      required := #[provesRelReq] }]
    requirements := #[
      contribution `pq1 { key := provesProofReq, expected := .check `v1 },
      contribution `pq2 { key := provesRelReq, expected := .proves provesObj }]
    bindingInputs := #[
      contribution `pb1 { subject := .declaration provesProofKey provesObj, name := NativeLean.sourceContext, content := "body" },
      contribution `pb2 { subject := .declaration provesStmtKey provesObj, name := NativeLean.statementContext, content := "stmt" }] }
  let provesEv ← withMockEvidence provesInput `pe1 provesProofReq passCheck
  let provesEv ← withMockEvidence provesEv `pe2 provesRelReq
    (.check { validator := NativeLean.ownTypeValidator, declaration := some provesObj,
              outcome := .passed, proposition := true, coverage := .dependencyClosure })
  let rProves ← registry provesEv
  expect "standing: completed proves relation stays complete and NEVER marks unchecked statement as linked"
    (rProves.standingFor (.translation provesRelKey) == .complete &&
      rProves.standingFor (.realization provesProofKey) == .complete &&
      rProves.standingFor (.realization provesStmtKey) == .unassessed &&
      !rProves.linkedRealizations.contains provesStmtKey)

  let retiredProof : RequirementKey := .named (.translation provesRelKey) `retiredReview
  let rRetiredProves ← registry { provesEv with retiredBlockers := #[
    ⟨.subject (.translation provesRelKey), retiredProof, DiagnosticCode.retiredObligation⟩] }
  let provesResult := rRetiredProves.resultFor (.translation provesRelKey)
  expect "native own-type support cannot clear a retired proves obligation"
    ((rRetiredProves.localResult provesRelReq).complete && provesResult.status == .blocked &&
      provesResult.blockedBy == #[retiredProof] && rRetiredProves.coverageResult provesRelKey == none &&
      rRetiredProves.correspondenceResult provesRelKey == none &&
      rRetiredProves.standingFor (.translation provesRelKey) == .waiting)

  -- Provider-confirmed missing declaration reports missing, while ambiguous/unsupported stay unassessed.
  let declObj : ObjectKey := { context := leanCtx, native := "Standing.decl" }
  let declRealKey : RealizationKey := ⟨`standing_node, `proj, `lean, `statement⟩
  let declReq : RequirementKey := .named (.declaration declRealKey declObj) `declCheck
  let mkDeclInput (resolution : Resolution) : Input := {
    nodes := #[contribution `dn { label := `standing_node, title := "Decl Node" }]
    objects := #[contribution `do1 { key := declObj, resolution, explanation := "MOCK resolution" }]
    realizations := #[contribution `dr {
      key := declRealKey, context := leanCtx
      body := .materialized #[{ object := declObj, projection := .statement, required := #[declReq] }] #[] }]
    requirements := #[contribution `dq { key := declReq, expected := .check `v1 }]
    bindingInputs := #[
      contribution `db { subject := .declaration declRealKey declObj, name := NativeLean.statementContext, content := "stmt" }] }
  let rMissingObj ← registry (mkDeclInput .missing)
  let rAmbigObj ← registry (mkDeclInput .ambiguous)
  let rUnsuppObj ← registry (mkDeclInput .unsupported)
  expect "standing: provider-confirmed missing object reports missing on declaration and realization"
    (rMissingObj.standingFor (.declaration declRealKey declObj) == .missing &&
      rMissingObj.standingFor (.realization declRealKey) == .missing)
  expect "standing: ambiguous and unsupported objects stay unassessed (distinct from missing)"
    (rAmbigObj.standingFor (.declaration declRealKey declObj) == .unassessed &&
      rAmbigObj.standingFor (.realization declRealKey) == .unassessed &&
      rUnsuppObj.standingFor (.declaration declRealKey declObj) == .unassessed &&
      rUnsuppObj.standingFor (.realization declRealKey) == .unassessed)

  -- Local passes retain their standing when prerequisites are unfinished or cyclic.
  let prereqBase := { baseInput with
    requirements := baseInput.requirements.map fun c =>
      if c.value.key == leanCheck then { c with value.prerequisites := #[depCheck] } else c }
  let prereqInput ← withMockEvidence prereqBase `ePassPrereq leanCheck passCheck
  let rWaiting ← registry prereqInput
  expect "standing: locally complete realization waiting on unfinished prerequisite reports waiting"
    (rWaiting.standingFor (.realization leanKey) == .waiting &&
      rWaiting.standingFor (.translation formKey) == .waiting)
  let cycleBase := { prereqBase with
    requirements := prereqBase.requirements.map fun c =>
      if c.value.key == depCheck then { c with value.prerequisites := #[leanCheck] } else c }
  let cycleInput ← withMockEvidence cycleBase `ePassCycle leanCheck passCheck
  let rCycle ← registry cycleInput
  expect "standing: an independently passing check in a cycle reports waiting"
    (rCycle.standingFor (.realization leanKey) == .waiting)
  expect "standing: a cyclic check without a local pass reports unfinished"
    (rCycle.standingFor (.realization depKey) == .unfinished)

  let display := (Informal.RealizationDisplay.Index.build rApproved).node `standing_node
  expect "the display uses the registry's standing and exact correspondence witnesses"
    ((display.realizations.find? (·.key == proseKey)).any (·.standing == .linked) &&
      (display.realizations.find? (·.key == leanKey)).any (·.standing == .complete) &&
      (display.links.find? (·.key == formKey)).any (fun link => link.standing == .complete &&
        link.claims.any (fun claim => claim.name == formClaim.name.toString && claim.standing == .complete)) &&
      rApproved.linkedWitnessesFor proseKey == #[formKey] &&
      rApproved.linkedRealizations.contains proseKey && rApproved.isLinkedRealization proseKey &&
      rApproved.linkedRealizations.contains leanKey == rApproved.isLinkedRealization leanKey)

  -- Shared failing formalization target: batch linkedRealizations and single-key
  -- isLinkedRealization agree (empty) without crediting any prose endpoint.
  let failingReviewedBase := { baseInput with
    claims := #[contribution `cForm { key := formClaim, interpretation := "MOCK alignment", required := #[claimReview] }]
    requirements := baseInput.requirements.push (contribution `qReview {
      key := claimReview, expected := .review `corr `Alice, coverage := .dependencyClosure }) }
  let failingTarget ← withMockEvidence failingReviewedBase `eFailShared leanCheck failCheck
  let failingTarget ← withMockEvidence failingTarget `eApproveShared claimReview passReview
  let rSharedFail ← registry failingTarget
  expect "standing: formalization with passing review but failing target is never linked (batch/single parity)"
    (rSharedFail.standingFor (.realization leanKey) == .unfinished &&
      !rSharedFail.linkedRealizations.contains proseKey &&
      !rSharedFail.isLinkedRealization proseKey && (rSharedFail.linkedWitnessesFor proseKey).isEmpty &&
      rSharedFail.standingFor (.realization proseKey) == .unassessed)

end Standing

end VersoBlueprintTests.BlueprintTranslations
