/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Translations

/-! Pure P01-P22 acceptance controls. ALL source resolution, proof, executable
check and review observations in this file are MOCK provider inputs. This does
not load/check the canonical Flag or MaxNat projects, run compilers, certify a
foreign theorem, or implement existing environment import/graph adapters. -/

namespace VersoBlueprintTests.BlueprintRealizations

open Lean Informal.Realizations Informal.Validation Informal.Translations

-- Replacing admitted input must recompute bindings through admission. The
-- public contributions accessor cannot update a Registry and retain old caches.
#check_failure (fun (r : Registry) => ({ r with contributions := ({} : Input) } : Registry))

def contribution (id : Name) (value : α) : Contribution α :=
  { provenance := { id, moduleName := `MockProvider, source := "synthetic-test-input" }, value }

def expect (label : String) (condition : Bool) : IO Unit :=
  unless condition do throw <| IO.userError s!"Acceptance control failed: {label}"

#eval show IO Unit from do
  let site : Provenance := { id := `wireSite, moduleName := `Wire.Module, source := "wire control", generated := true }
  let diagnostic : Diagnostic := { code := "test", subject := "wire", message := "λ", provenance := #[site] }
  let contribution : Contribution Nat := { provenance := site, value := 17 }
  let siteJson := Json.mkObj [("id", .str "wireSite"), ("moduleName", .str "Wire.Module"),
    ("source", .str "wire control"), ("generated", .bool true)]
  let diagnosticJson := Json.mkObj [("code", .str "test"), ("subject", .str "wire"),
    ("message", .str "λ"), ("provenance", .arr #[siteJson])]
  let contributionJson := Json.mkObj [("provenance", siteJson), ("value", toJson (17 : Nat))]
  expect "Diagnostic emits the provenance wire key" ((toJson diagnostic).compress == diagnosticJson.compress)
  expect "Contribution emits the provenance wire key" ((toJson contribution).compress == contributionJson.compress)

#eval show IO Unit from do
  let key : RealizationKey := ⟨`node, `model, `lean, `proof⟩
  let json := toJson key
  expect "the v5 key exposes all four fields and a readable address"
    (key.address == "node/model/lean/proof" && toString key == key.address &&
      json == Json.mkObj [("node", .str "node"), ("origin", .str "model"), ("format", .str "lean"), ("role", .str "proof")])
  let .error issues := admit {
    nodes := #[contribution `node { label := key.node, title := "Role control" }]
    realizations := #[contribution `model {
      key := { key with role := .anonymous }, context := Context.forSystem `lean `project, body := .planned }]
  } | throw <| IO.userError "An empty realization role was admitted"
  expect "empty roles use the role diagnostic" (issues.map (·.code) == #[DiagnosticCode.invalidRole])

def registry (input : Input) : IO Registry :=
  match admit input with
  | .ok value => pure value
  | .error issues => throw <| IO.userError s!"Unexpected structural rejection: {repr issues}"

def leanContext : Context := ⟨some `lean, `fixture⟩
def rocqContext : Context := ⟨some `rocq, `fixture⟩
def informalContext : Context := ⟨none, `fixture⟩
def leanBase : RealizationBase := ⟨`toggle_involutive, `lean_port, `lean⟩
def leanKey : RealizationKey := leanBase.keyFor `statement
def leanProofKey : RealizationKey := leanBase.keyFor `proof
def rocqBase : RealizationBase := ⟨`toggle_involutive, `rocq_reference, `rocq⟩
def rocqKey : RealizationKey := rocqBase.keyFor `statement
def informalKey : RealizationKey := (⟨`toggle_involutive, `informal, `verso, `statement⟩ : RealizationKey)
def leanDoc : DocumentKey := ⟨leanContext, "MockFlag.lean"⟩
def rocqDoc : DocumentKey := ⟨rocqContext, "MockFlag.v"⟩
def proseDoc : DocumentKey := ⟨informalContext, "MockExposition.lean"⟩
def leanObject : ObjectKey := ⟨leanContext, "Fixture.toggle_involutive"⟩
def rocqObject : ObjectKey := ⟨rocqContext, "TranslationHarnessReuse.Flag.toggle_involutive"⟩
def proofKey : RequirementKey := ⟨.declaration leanProofKey leanObject, `complete_proof⟩
def translationKey : TranslationKey := ⟨`fixture, `rocq_to_lean⟩
def claimKey : ClaimKey := ⟨translationKey, `statement_correspondence⟩
def reviewKey : RequirementKey := ⟨.claim claimKey, `correspondence_review⟩
def relationReviewKey : RequirementKey := ⟨.translation translationKey, `relation_correspondence_review⟩
def goal : Goal := {
  context := leanContext
  fingerprint := "forall flag : Fixture.Flag, Fixture.toggle (Fixture.toggle flag) = flag"
  documents := #[leanDoc] }

def fixture : Input := {
  nodes := #[contribution `node { label := `toggle_involutive, title := "Toggle involution" }]
  documents := #[
    contribution `leanDoc { key := leanDoc, format := `lean, text := "MOCK canonical Lean statement and proof bytes" },
    contribution `rocqDoc { key := rocqDoc, format := `rocq, text := "MOCK canonical Rocq statement and proof bytes" },
    contribution `proseDoc { key := proseDoc, format := `verso, text := "MOCK independent informal statement and two-case argument" }]
  objects := #[
    contribution `leanObject { key := leanObject, resolution := .resolved, document := some leanDoc },
    contribution `rocqObject { key := rocqObject, resolution := .resolved, document := some rocqDoc }]
  realizations := #[
    contribution `leanStatementRealization {
      key := leanKey, context := leanContext
      body := .materialized #[{ object := leanObject, projection := .statement }] #[] },
    contribution `leanProofRealization {
      key := leanProofKey, context := leanContext
      body := .materialized #[{ object := leanObject, projection := .implementation, required := #[proofKey] }] #[] },
    contribution `rocqStatementRealization {
      key := rocqKey, context := rocqContext
      body := .materialized #[{ object := rocqObject, projection := .statement }] #[rocqDoc] },
    contribution `proseRealization {
      key := informalKey, context := informalContext, body := .materialized #[] #[proseDoc] }]
  translations := #[contribution `translation {
    key := translationKey
    source := #[{ realization := rocqKey }]
    target := #[{ realization := leanKey }] }]
  claims := #[contribution `claim {
    key := claimKey, interpretation := "Related off/on constructors preserve toggle and involution"
    required := #[reviewKey] }]
  requirements := #[
    contribution `proofRequirement { key := proofKey, expected := .proof goal leanObject },
    contribution `reviewRequirement { key := reviewKey, expected := .review `statement_correspondence `MockReviewer },
    contribution `relationReviewRequirement {
      key := relationReviewKey, expected := .review `statement_correspondence `MockReviewer }]
  bindingInputs := #[
    contribution `mockLeanSemantics {
      subject := .declaration leanProofKey leanObject
      name := NativeLean.sourceContext, content := "MOCK current Lean semantic closure/provider context" },
    contribution `mockLeanStatementSemantics {
      subject := .declaration leanKey leanObject
      name := NativeLean.statementContext, content := "MOCK current Lean statement semantics" },
    contribution `mockRocqSemantics {
      subject := .declaration rocqKey rocqObject
      name := NativeLean.sourceContext, content := "MOCK current Rocq semantic closure/provider context" },
    contribution `mockExpectedSemantics {
      subject := proofKey.subject, name := NativeLean.expectedContext, requirement := some proofKey
      content := "MOCK independently expected proposition semantic closure/provider context" }]
}

/-- Explicit mock of a trusted language boundary. It does not check a Lean term. -/
def mockProof (g : Goal := goal) (witness : ObjectKey := leanObject) : Observation :=
  .proof { witness, actualType := some g, outcome := .passed, coverage := .dependencyClosure }

/-- Explicit mock review. No human reviewed the synthetic source. -/
def mockReview : Observation :=
  .review { criterion := `statement_correspondence, reviewer := `MockReviewer, outcome := .passed }

def withMockEvidence (input : Input) (id : Name) (key : RequirementKey) (observation : Observation) : IO Input := do
  -- Explicit MOCK expected-goal context for additional synthetic proof contracts.
  -- Supply the complete synthetic batch before any observation is bound; adding
  -- a semantic input later would correctly make an earlier connected review stale.
  let mut input := input
  for record in input.requirements do
    if let .proof .. := record.value.expected then
      let proof := record.value.key
      unless input.bindingInputs.any (fun record =>
          record.value.requirement == some proof && record.value.name == NativeLean.expectedContext) do
        let context := contribution (id ++ `mockExpectedContext ++ Name.num .anonymous input.bindingInputs.size) {
          subject := proof.subject, name := NativeLean.expectedContext, requirement := some proof
          content := "MOCK expected-goal semantic context" }
        input := { input with bindingInputs := input.bindingInputs.push context }
  for record in input.objects do
    let object := record.value.key
    if object.context.system == some `lean then
      for realization in input.realizations do
        if realization.value.declarations.any (·.object == object) then
          let subject := Subject.declaration realization.value.key object
          unless input.bindingInputs.any (fun record => record.value.subject == subject &&
              record.value.name == NativeLean.statementContext) do
            let context := contribution (id ++ `mockStatementContext ++ Name.num .anonymous input.bindingInputs.size) {
              subject, name := NativeLean.statementContext, content := "MOCK declaration statement semantics" }
            input := { input with bindingInputs := input.bindingInputs.push context }
  let r ← registry input
  let some binding := r.bindingFor key | throw <| IO.userError "Missing test requirement"
  let observedInput := { input with evidence := input.evidence.push <| contribution id { id, requirement := key, binding, observation } }
  match observation with
  | .review _ =>
    let requiresReview := observedInput.requirements.any fun record =>
      record.value.key == key && (match record.value.expected with | .review .. => true | _ => false)
    if requiresReview then
      return { observedInput with reviewSelections := observedInput.reviewSelections.filter (·.value.requirement != key) ++
        #[contribution (id ++ `selected) { requirement := key, judgment := some id }] }
    else
      return observedInput
  | _ => return observedInput

def reverseInput (input : Input) : Input := { input with
  nodes := input.nodes.reverse, documents := input.documents.reverse
  objects := input.objects.reverse, realizations := input.realizations.reverse
  translations := input.translations.reverse, claims := input.claims.reverse
  requirements := input.requirements.reverse, evidence := input.evidence.reverse
  bindingInputs := input.bindingInputs.reverse, reviewSelections := input.reviewSelections.reverse
  vocab := ⟨input.vocab.entries.reverse.map fun entry => { entry with roles := entry.roles.reverse }⟩
  retiredPrerequisites := input.retiredPrerequisites.reverse
  retiredSubjectRequirements := input.retiredSubjectRequirements.reverse
  baseClassifications := input.baseClassifications.reverse.map fun (base, roles) => (base, roles.reverse) }

def replay (input : Input) : Input := { input with
  nodes := input.nodes ++ input.nodes, documents := input.documents ++ input.documents
  objects := input.objects ++ input.objects, realizations := input.realizations ++ input.realizations
  translations := input.translations ++ input.translations, claims := input.claims ++ input.claims
  requirements := input.requirements ++ input.requirements, evidence := input.evidence ++ input.evidence
  bindingInputs := input.bindingInputs ++ input.bindingInputs, reviewSelections := input.reviewSelections ++ input.reviewSelections }

def rejectsWith (input : Input) (code : String) : Bool :=
  match admit input with
  | .ok _ => false
  | .error issues => issues.any (·.code == code)

def hasIssue (result : Result) (code : String) : Bool := result.diagnostics.any (·.code == code)

-- P01: independently authored accounts do not manufacture validation.
#eval show IO Unit from do
  let r ← registry fixture
  expect "P01: four direct realizations" (r.realizations.size == 4)
  expect "P01: prose unassessed" ((r.resultFor (.realization informalKey)).status == Status.unassessed)
  expect "P01: Lean proof pending" ((r.resultForRequirement proofKey).status == Status.pending)
  expect "P01: correspondence pending" (!(r.resultFor (.translation translationKey)).complete)
  expect "P01: proof realization pending" ((r.resultFor (.realization leanProofKey)).status == Status.pending)
  let observed ← withMockEvidence fixture `review reviewKey mockReview
  let unselected : Input := { observed with reviewSelections := #[] }
  let r ← registry unselected
  expect "P01: matching review evidence is not implicitly selected"
    ((r.localResult reviewKey).status == Status.pending && hasIssue (r.localResult reviewKey) "no-current-review")
  let withdrawn : Input := { observed with reviewSelections := #[contribution `withdrawnReview {
    requirement := reviewKey, judgment := none }] }
  let r ← registry withdrawn
  expect "P01: explicit withdrawal does not revive an older approval"
    ((r.localResult reviewKey).status == Status.pending && hasIssue (r.localResult reviewKey) "no-current-review")
  let unavailableSelection : Input := { observed with reviewSelections := #[contribution `successorReview {
    requirement := reviewKey, judgment := some `supersedingJudgment }] }
  let r ← registry unavailableSelection
  expect "P01: selected unavailable successor does not fall back to old approval"
    ((r.localResult reviewKey).status == Status.pending && hasIssue (r.localResult reviewKey) "missing-current-review")
  let namedReviewer : Input := { fixture with requirements := fixture.requirements.map fun c =>
    if c.value.key == reviewKey then { c with value := { c.value with
      expected := .review `statement_correspondence `Alice } } else c }
  let wrongReviewer ← withMockEvidence namedReviewer `bobReview reviewKey mockReview
  let r ← registry wrongReviewer
  expect "P01: another reviewer cannot satisfy an Alice obligation"
    (hasIssue (r.localResult reviewKey) "wrong-review" && !(r.localResult reviewKey).complete)

-- P04/P06: expected proposition and project are independent of a candidate.
#eval show IO Unit from do
  let wrongGoal := { goal with fingerprint := "True" }
  let wrong ← withMockEvidence fixture `wrong proofKey (mockProof wrongGoal)
  let r ← registry wrong
  expect "P04: unrelated complete theorem" (hasIssue (r.resultForRequirement proofKey) "wrong-proof")
  let otherProject := { leanObject with context := ⟨some `lean, `otherProject⟩ }
  let wrong ← withMockEvidence fixture `wrongProject proofKey (mockProof goal otherProject)
  let r ← registry wrong
  expect "P04: same-spelled foreign project" (!(r.resultForRequirement proofKey).complete)
  let partialProof : Observation := .proof {
    witness := leanObject, actualType := some goal, outcome := .passed, coverage := .subject }
  let partialInput ← withMockEvidence fixture `partial proofKey partialProof
  let r ← registry partialInput
  expect "P06: incomplete proof coverage" (hasIssue (r.resultForRequirement proofKey) "insufficient-coverage")
  let wrongKind ← withMockEvidence fixture `wrongKind proofKey mockReview
  let r ← registry wrongKind
  expect "P04: review cannot prove a theorem" (hasIssue (r.resultForRequirement proofKey) "wrong-evidence-kind")
  let missingType ← withMockEvidence fixture `missingType proofKey
    (.proof { witness := leanObject, outcome := .passed, coverage := .dependencyClosure })
  let r ← registry missingType
  expect "P04: passed flag without checked type insufficient" (!(r.resultForRequirement proofKey).complete)
  let proof ← withMockEvidence fixture `proof proofKey (mockProof { goal with documents := #[] })
  let r ← registry proof
  expect "P04: type identity distinct from source navigation" ((r.resultForRequirement proofKey).complete)

-- P07: empty or not-applicable validation cannot produce success.
#eval show IO Unit from do
  let r ← registry fixture
  expect "P07: empty requirements" (!(r.resultFor (.realization rocqKey)).complete)
  let noSource : Input := { fixture with translations := fixture.translations.map fun c =>
    { c with value := { c.value with source := #[] } } }
  expect "P07: empty endpoint" (rejectsWith noSource "invalid-endpoints")
  let notApplicable : Observation := .proof {
    witness := leanObject, outcome := .notApplicable }
  let input ← withMockEvidence fixture `na proofKey notApplicable
  let r ← registry input
  expect "P07: not applicable is not a proof" (!(r.resultForRequirement proofKey).complete)

-- P09/P10/P11: content binding is deterministic and never renewed by replay.
#eval show IO Unit from do
  let input ← withMockEvidence fixture `review reviewKey mockReview
  let r ← registry input
  let repeated ← registry (reverseInput (replay input))
  expect "P09: deterministic binding" (r.bindingFor reviewKey == repeated.bindingFor reviewKey)
  expect "P09/P17: evidence replay" (repeated.evidence.size == 1 && (repeated.resultForRequirement reviewKey).complete)
  let changedLookup : Input := { input with objects := input.objects.map fun c =>
    { c with value := { c.value with explanation := "MOCK different diagnostic wording" } } }
  let sameContent ← registry changedLookup
  expect "P09: lookup logs are not reviewed content"
    (sameContent.bindingFor reviewKey == r.bindingFor reviewKey && (sameContent.resultForRequirement reviewKey).complete)
  for document in #[leanDoc, rocqDoc] do
    let changed : Input := { input with documents := input.documents.map fun c =>
      if c.value.key == document then { c with value := { c.value with text := c.value.text ++ " changed" } } else c }
    let changedRegistry ← registry changed
    expect "P10: only foreign endpoint bytes bind; Lean uses checked semantics"
      (hasIssue (changedRegistry.resultForRequirement reviewKey) "stale-content" == (document == rocqDoc))
  let changedClaim : Input := { input with claims := input.claims.map fun c =>
    { c with value := { c.value with assumptions := #["new assumption"] } } }
  let changedRegistry ← registry changedClaim
  expect "P10: assumptions changed" (hasIssue (changedRegistry.resultForRequirement reviewKey) "stale-content")
  let changedMapping : Input := { input with claims := input.claims.map fun c =>
    { c with value := { c.value with interpretation := "MOCK changed correspondence mapping" } } }
  let changedRegistry ← registry changedMapping
  expect "P10: claim mapping changed" (hasIssue (changedRegistry.resultForRequirement reviewKey) "stale-content")
  let relationInput ← withMockEvidence fixture `relationReview relationReviewKey mockReview
  let relationEvidence ← registry relationInput
  expect "P10: relation-level review initially current" ((relationEvidence.localResult relationReviewKey).complete)
  let changedRelationMapping : Input := { relationInput with claims := relationInput.claims.map fun c =>
    { c with value := { c.value with interpretation := "MOCK changed relation mapping" } } }
  let changedRelationEvidence ← registry changedRelationMapping
  expect "P10: relation-level review binds its whole claim mapping"
    (hasIssue (changedRelationEvidence.resultForRequirement relationReviewKey) "stale-content")
  let changedSelection : Input := { input with translations := input.translations.map fun c =>
    { c with value := { c.value with target := #[{ realization := leanProofKey }] } } }
  let changedRegistry ← registry changedSelection
  expect "P10: selected realization changed" (hasIssue (changedRegistry.resultForRequirement reviewKey) "stale-content")
  let missingBinding : Input := { input with evidence := input.evidence.map fun c =>
    { c with value := { c.value with binding := "" } } }
  let r ← registry missingBinding
  expect "P11: missing binding" (!(r.resultForRequirement reviewKey).complete)
  let closureReview : Input := { fixture with requirements := fixture.requirements.map fun c =>
    if c.value.key == reviewKey then { c with value := { c.value with coverage := .dependencyClosure } } else c }
  let input ← withMockEvidence closureReview `partialReview reviewKey mockReview
  let r ← registry input
  expect "P11: partial review is not closure review" (hasIssue (r.resultForRequirement reviewKey) "insufficient-coverage")

-- A completion prerequisite is checked live but its content is not recursively
-- added to the statement review's assessed-content binding.
#eval show IO Unit from do
  let withObligation : Input := { fixture with
    requirements := fixture.requirements.map fun c =>
      if c.value.key == reviewKey then { c with value := { c.value with prerequisites := #[proofKey] } } else c }
  let input ← withMockEvidence withObligation `proof proofKey mockProof
  let input ← withMockEvidence input `review reviewKey mockReview
  let before ← registry input
  expect "P10: local review and proof prerequisite initially complete"
    ((before.localResult reviewKey).complete && (before.resultFor (.translation translationKey)).complete)
  let changedGoal : Goal := { goal with fingerprint := "Changed independently expected obligation" }
  let changed : Input := { input with requirements := input.requirements.map fun c =>
    if c.value.key == proofKey then { c with value := { c.value with expected := .proof changedGoal leanObject } } else c }
  let r ← registry changed
  expect "P10: prerequisite content change preserves local statement review"
    (r.bindingFor reviewKey == before.bindingFor reviewKey && (r.localResult reviewKey).complete)
  expect "P10: changed prerequisite evidence is stale and blocks enclosing result"
    (hasIssue (r.resultForRequirement proofKey) "stale-content" &&
      !(r.resultFor (.translation translationKey)).complete)

-- P17/P18/P19: replay, producer collisions, and semantic conflicts are different.
#eval show IO Unit from do
  let r ← registry (reverseInput fixture)
  expect "P19: forward/import order independent" (r.bindingFor proofKey == (← registry fixture).bindingFor proofKey)
  expect "P19: separate realization producers share node" (r.realizations.size == 4 && r.nodes.size == 1)
  let nodeConflict : Input := { fixture with
    nodes := fixture.nodes.push <|
    contribution `otherNode { label := `toggle_involutive, title := "Conflicting title" } }
  expect "P18: conflicting shared metadata" (rejectsWith nodeConflict "semantic-conflict")
  let collision : Input := { fixture with
    nodes := fixture.nodes.push <|
    contribution `node { label := `other, title := "Same producer ID, other node" } }
  expect "P18: producer collision" (rejectsWith collision "producer-collision")
  let first := fixture.realizations[0]!
  let conflicting : Input := { fixture with
    realizations := fixture.realizations.push <|
    contribution `otherProducer { first.value with body := .materialized #[] #[leanDoc] } }
  expect "P18: semantic key conflict across producers" (rejectsWith conflicting "semantic-conflict")
  match admit conflicting, admit (reverseInput conflicting) with
  | .error a, .error b =>
    expect "P18: deterministic diagnostics" (a == b)
    expect "P18: both producer sites retained" (a.any fun d => d.code == "semantic-conflict" && d.provenance.size == 2)
  | _, _ => throw <| IO.userError "Expected incompatible realization rejection"
  let duplicateProjection : Input := { fixture with
    realizations := fixture.realizations.map fun c =>
      if c.value.key == leanKey then { c with value := { c.value with
        body := .materialized (c.value.declarations.push {
          object := leanObject, projection := .implementation }) c.value.documents } }
      else c }
  expect "P18: one owner cannot assign two projections to the same object"
    (rejectsWith duplicateProjection "duplicate-declaration")
  let unresolved : Input := { fixture with
    requirements := fixture.requirements.push <| contribution `badReference {
    key := ⟨.realization ((⟨`missing, `blueprintFixtures, `lean, `proof⟩ : RealizationKey)), `required⟩, expected := .review `missing `MockReviewer } }
  expect "P19: unresolved subject rejected" (rejectsWith unresolved "invalid-requirement")

-- P21: missing/ambiguous/unsupported source and unavailable validators stay explicit.
#eval show IO Unit from do
  for resolution in #[Resolution.missing, .ambiguous, .unsupported] do
    let input : Input := { fixture with objects := fixture.objects.map fun c =>
      if c.value.key == rocqObject then { c with value := { c.value with resolution } } else c }
    let r ← registry input
    let result := r.resultFor (.translation translationKey)
    expect "P21: source provider unavailable"
      (result.status == Status.blocked && result.blockedBy.isEmpty && hasIssue result "object-unavailable")
    expect "P21: unfinished translation retained" (r.unfinished.size == 1 && r.actionable.isEmpty)
  let unavailableProof : Observation := .proof {
    witness := leanObject, outcome := .unavailable
    explanation := "MOCK checker unavailable" }
  let input ← withMockEvidence fixture `unavailable proofKey unavailableProof
  let r ← registry input
  let result := r.resultForRequirement proofKey
  expect "P21: validation provider unavailable without prerequisite blockers"
    (result.status == Status.blocked && result.blockedBy.isEmpty &&
      r.localResult proofKey == result && hasIssue result "validation-unavailable")

-- Open named executable validators accommodate lint/tests without declaring
-- either result to be a proof or a correspondence review. Still ALL MOCKS.
#eval show IO Unit from do
  let rustContext : Context := ⟨some `rust, `fixture⟩
  let rustKey : RealizationKey := ⟨leanKey.node, `rust_implementation, `rust, `implementation⟩
  let rustDoc : DocumentKey := ⟨rustContext, "MockFlag.rs"⟩
  let testsKey : RequirementKey := ⟨.realization rustKey, `tests⟩
  let input : Input := { fixture with
    documents := fixture.documents.push <| contribution `rustDoc { key := rustDoc, format := `rust, text := "MOCK Rust source" }
    realizations := fixture.realizations.push <| contribution `rustRealization {
      key := rustKey, context := rustContext, body := .materialized #[] #[rustDoc], required := #[testsKey] }
    requirements := fixture.requirements.push <| contribution `rustTests {
      key := testsKey, expected := .check `rust.flag_tests } }
  let wrong ← withMockEvidence input `wrongValidator testsKey
    (.check { validator := `verso.prose_lint, outcome := .passed })
  let r ← registry wrong
  expect "named tests: lint result is insufficient" (hasIssue (r.resultForRequirement testsKey) "wrong-validator")
  let passed ← withMockEvidence input `rustTestsPassed testsKey
    (.check { validator := `rust.flag_tests, outcome := .passed })
  let r ← registry passed
  expect "named tests: selected contract complete" ((r.resultFor (.realization rustKey)).complete)
  expect "named tests: no effect on Lean proof" (!(r.resultForRequirement proofKey).complete)

-- Unknown endpoint vocabulary, a proof contract in the wrong project, and a
-- witness outside its goal's project fail admission.
#eval show IO Unit from do
  let unknownRealization : Input := { fixture with translations := fixture.translations.map fun c =>
    { c with value := { c.value with source := #[{ realization := ⟨rocqKey.node, `absent, `lean, `statement⟩ }] } } }
  expect "endpoint vocabulary must be known" (rejectsWith unknownRealization DiagnosticCode.unknownVocabulary)
  let foreignGoal : Goal := ⟨rocqContext, "Independent foreign statement", #[]⟩
  let wrongContext : Input := { fixture with requirements := fixture.requirements.map fun c =>
    if c.value.key == proofKey then { c with value := { c.value with expected := .proof foreignGoal rocqObject } } else c }
  expect "proof expected in selected realization context" (rejectsWith wrongContext "wrong-project")
  let foreignWitness : ObjectKey := { leanObject with context := ⟨some `lean, `otherProject⟩ }
  let mismatchedWitness : Input := { fixture with requirements := fixture.requirements.map fun c =>
    if c.value.key == proofKey then { c with value := { c.value with expected := .proof goal foreignWitness } } else c }
  expect "proof witness in its goal's context" (rejectsWith mismatchedWitness "invalid-requirement")

end VersoBlueprintTests.BlueprintRealizations

#eval show IO Unit from do
  let encoded := Lean.toJson VersoBlueprintTests.BlueprintRealizations.goal
  unless (encoded.getObjVal? "fingerprint").isOk && !(encoded.getObjVal? "proposition").isOk do
    throw <| IO.userError "Opaque goal identity must be exported as fingerprint, not proposition"
