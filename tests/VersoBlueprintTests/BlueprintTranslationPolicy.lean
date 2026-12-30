/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Realizations.Completion
import VersoBlueprint.Informal.RealizationDisplay
import VersoBlueprintTests.BlueprintRealizations
import VersoBlueprint.Realizations.Assessment
import VersoBlueprint.Realizations.Authoring
import VersoBlueprintTests.BlueprintTranslationPolicy.DependencyOwner

namespace VersoBlueprintTests.BlueprintTranslationPolicy

open Lean Informal Informal.Data Informal.Realizations Informal.Translations Informal.Validation
open VersoBlueprintTests.BlueprintRealizations

-- These equalities cover every selector and preserve role order and multiplicity.
example (edge : Frontier.UseEdge) (key : RealizationKey) (target : RealizationBase)
    (h : key.base = target) :
    edge.citationDestination key = { target with node := edge.authoredSelector.node } := by
  cases h
  rfl

example (o : Policies.Obligation) (roles : Array Name) :
    (o.targets roles).map (·.realization.role) = roles := by
  simp [Policies.Obligation.targets, RealizationBase.keyFor, Array.map_map, Function.comp_def]

private def policy : TranslationPolicy := {
  kind := .formalization, sourceOrigin := `PolicyProject, sourceFormat := `verso
  targetOrigin := `PolicyProject, targetFormat := `lean
  requireReview := some (`statement_correspondence, `MockReviewer) }

private def otherReviewer : TranslationPolicy :=
  { policy with requireReview := some (`statement_correspondence, `OtherReviewer) }

private def prose (node role : Name) : RealizationKey := ⟨node, policy.sourceOrigin, `verso, role⟩
private def native (node role : Name) : RealizationKey := ⟨node, policy.targetOrigin, `lean, role⟩
private def main := `policyExample

private def key (node : Name) (slot : ObligationSlot) : TranslationKey :=
  let role := if slot == .proof then `proof else `statement
  (Policies.Obligation.mk .formalization (prose node role) (native node `statement).base slot).key

private def documentModel (key : RealizationKey) (text : String) : Contribution Document × Contribution Realization :=
  let context := if key.format == `lean then Context.forSystem `lean key.origin else Context.prose key.origin
  let document : DocumentKey := ⟨context, key.address⟩
  (contribution (.mkSimple ("document " ++ key.address)) { key := document, format := key.format, text },
    contribution (.mkSimple ("model " ++ key.address)) { key, context, body := .materialized #[] #[document] })

private def addModel (input : Input) (key : RealizationKey) (text : String := "content") : Input :=
  let (doc, model) := documentModel key text
  { input with documents := input.documents.push doc, realizations := input.realizations.push model }

private def node (label : Name) (kind : NodeKind := .theorem) : Contribution Realizations.Node :=
  contribution label { label, title := label.toString, kind }

private def base : Input :=
  let input : Input := { nodes := #[node main] }
  (((input |> (addModel · (prose main `statement))) |> (addModel · (native main `statement))) |>
    (addModel · (native main `proof)))

private def expand (input : Input) (policies : Array TranslationPolicy := #[policy])
    (observed : Std.HashMap RealizationBase (Array Name) := {}) : IO Policies.Expanded :=
  match Policies.expand input policies observed with
  | .ok result => pure result
  | .error issues => throw <| IO.userError s!"Policy expansion failed: {repr issues}"

-- The compact policy record keeps only the obligation and the ordered target roles.
-- A supplied generated translation must be recoverable from those two values.
#eval show IO Unit from do
  let other := `another
  let input := addModel { base with nodes := base.nodes.push (node other) } (native other `statement)
  let expanded ← expand input
  let r ← registry expanded.input
  let owner := key main .statement
  let some live := r.translation? owner | throw <| IO.userError "Missing statement relation"
  let (records, _) := Frontier.records r {} expanded.policyOverrides
  let some row := records.relations.find? (·.key == owner)
    | throw <| IO.userError "Missing policy record"
  expect "the generated record preserves the admitted relation"
    (row.kind == live.kind && row.source == live.source && row.target == live.target)
  let rejects (changed : Translation) :=
    let translations := expanded.input.translations.map fun c =>
      if c.value.key == owner then { c with value := changed } else c
    rejectsWith { expanded.input with translations } DiagnosticCode.invalidEndpoints
  expect "a generated target cannot move to another admitted node"
    (rejects { live with target := live.target.map fun e => { e with realization.node := other } })
  expect "the policy owns the direction" (rejects { live with kind := .correspondence })
  expect "a context source cannot disappear from a generated record"
    (rejects { live with source := live.source.push ⟨native other `statement, .context⟩ })

#eval show IO Unit from do
  let project := policy.sourceOrigin
  let standard := { policy with requireReview := none, nodeKinds := canonical policy.nodeKinds }
  let dep := { standard with sourceOrigin := `Dep, targetOrigin := `Dep }
  let narrow := { standard with nodeKinds := #[.definition] }
  expect "no selected project adds no rule" ((Policies.effective #[]).toOption == some #[])
  expect "one project selects exactly the standard rule"
    ((Policies.effective #[] #[project, project]).toOption == some #[standard])
  for rule in #[dep, narrow] do
    expect "imported and narrower rules cannot switch off the standard rule"
      ((Policies.effective #[rule] #[project]).toOption == some (canonical #[standard, rule]))
    expect "disabling the standard rule preserves authored rules"
      ((Policies.effective #[rule]).toOption == some #[rule])
  for imported in #[#[], #[dep]] do
    expect "multiple projects need explicit authority even with imported rules"
      (!(Policies.effective imported #[`a, `b]).isOk)
  for invalid in #[{ policy with targetFormat := `rocq }, { policy with targetFormat := `verso },
      { policy with sourceOrigin := .anonymous }, { policy with requireReview := some (`criterion, .anonymous) }] do
    expect "invalid authored rules fail with or without the standard rule"
      (!(Policies.effective #[invalid]).isOk && !(Policies.effective #[invalid] #[project]).isOk)
  let lhs := Policies.effective #[otherReviewer, policy] #[project]
  let rhs := Policies.effective #[policy, standard, otherReviewer, policy] #[project]
  expect "normalize before merging standard, reviewed and repeated rules"
    (lhs.toOption == rhs.toOption && lhs.toOption == some (canonical
      #[standard, { policy with nodeKinds := standard.nodeKinds }, { otherReviewer with nodeKinds := standard.nodeKinds }]))

private def parseOptOut (json : String) : Except String PolicyOptOut :=
  (Json.parse json).bind fromJson?

-- Baselines from 4310f313 unless noted. Site encoding alone must not invalidate a judgment.
private def expectV6 (r : Registry) (key : RequirementKey) (digest : String) : IO Unit :=
  expect s!"unchanged v6 binding for {(toJson key).compress}" (r.bindingFor key == some ("vbp-binding-sha256-v6:" ++ digest))

-- On 13426135 the v6 atoms for ab and a sort as ks6162_ < ks61_.
-- Model order is the reverse. Retirement must restore the set before ordering it.
#eval show IO Unit from do
  let reviewedBy (who : Name) := { policy with requireReview := some (`statement_correspondence, who) }
  let check (who : Name) := Policies.reviewKey (key main .statement) `statement_correspondence who
  let dependent : RequirementKey := .named (.realization (prose main `statement)) `twoReviews
  let input := { base with requirements := #[contribution `dependent {
    key := dependent, expected := .review `statement_correspondence `MockReviewer
    prerequisites := #[check `a, check `ab] }] }
  for reviewers in #[#[`a, `ab], #[`a]] do
    let expanded ← expand input (reviewers.map reviewedBy)
    let r ← registry expanded.input
    expect "only the active reviewers remain as live prerequisites"
      ((r.requirement? dependent).any fun req => canonical req.prerequisites == canonical (reviewers.map check))
    expectV6 r dependent "27580f8a90bcdc09d06ad3cb312333ef6430af9ca3836c37fe2cf75ca957f613"

private def savedFrontier (registry : Registry) (expanded : Policies.Expanded) : IO Frontier.Snapshot := do
  let (_, frontier, _) := (Assessment.Snapshot.ofAssessment {} registry #[] expanded {}).completionWithFrontier
  IO.ofExcept (fromJson? (toJson frontier))

#eval show IO Unit from do
  let .ok scopedOptOut := parseOptOut "{\"kind\":\"formalization\",\"targetOrigin\":\"PolicyProject\",\"targetFormat\":\"lean\"}"
    | throw <| IO.userError "Rejected valid scoped policy opt-out"
  expect "the opt-out decoder preserves explicit target scope"
    (scopedOptOut == ⟨.formalization, some policy.targetOrigin, some `lean⟩)
  let .ok kindWide := parseOptOut "{\"kind\":\"formalization\"}"
    | throw <| IO.userError "Rejected intentional kind-wide policy opt-out"
  expect "omitting both targets preserves an intentional kind-wide opt-out"
    (kindWide == ⟨.formalization, none, none⟩)
  let .error message := parseOptOut "{\"kind\":\"formalization\",\"targetOrign\":\"Other\"}"
    | throw <| IO.userError "A misspelled field widened the opt-out"
  expect "a misspelled target field is named in the error" (message.contains "targetOrign")

#eval show IO Unit from do
  let owner := key main .statement
  let exact := RequirementKey.policyReview owner `a `b
  -- Literal v6 spelling for the review of a by b. It is now an ordinary user name.
  let named := RequirementKey.named (.translation owner) `blueprint.policy.review.ks61_.ks62_
  expect "an authored name equal to a historical policy name cannot inherit its approval"
    (named != exact && named.subject == exact.subject &&
      BindingEncoding.requirementKey named != BindingEncoding.requirementKey exact)
  let oldName := `blueprint.policy.obligation.ks666f726d616c697a6174696f6e_.ks6e_.ks70_.ks76_.ks73_.ks6e_.ks70_.ks6c_.ks70726f6f66_
  let generated := TranslationKey.policy ⟨.formalization, ⟨`n, `p, `v, `s⟩, ⟨`n, `p, `l⟩, .proof⟩
  let authored := TranslationKey.authored `p oldName
  expect "a historical obligation spelling can be authored independently"
    (authored != generated && BindingEncoding.translationKey authored != BindingEncoding.translationKey generated)
  let large := Name.num (Name.mkSimple "n") 9007199254740993
  let numeral := RequirementKey.policyReview owner large (Name.mkSimple "a.b")
  let text := RequirementKey.policyReview owner (Name.str `n "9007199254740993") `a.b
  expect "numeric and string components are lossless across JSON text"
    (toJson numeral != toJson text && #[numeral, text].all fun k =>
      ((Json.parse (toJson k).compress).bind (fromJson? (α := RequirementKey))).toOption == some k)

#eval show IO Unit from do
  let left := Name.mkSimple "foo.bar»"
  let right := Name.str (Name.mkSimple "foo") "bar»"
  let leftKey := key left .statement
  let rightKey := key right .statement
  expect "generated identities distinguish structural names with the same displayed spelling"
    (leftKey != rightKey &&
      Policies.reviewKey (key main .statement) left right != Policies.reviewKey (key main .statement) right left)
  let facts : Capture.Facts := { nodes := base.nodes, documents := base.documents, realizations := base.realizations }
  -- The public endpoint wire cannot distinguish these names. A reviewer can use either.
  for origin in #[left, right] do
    let .error issues := Elaboration.evaluate facts #[{ policy with targetOrigin := origin }]
      | throw <| IO.userError "Accepted a lossy policy endpoint"
    expect "generated endpoints must round-trip before a snapshot can be published"
      (issues.any (·.code == DiagnosticCode.unsupportedPublicRealizationKey))
  let policies := #[left, right].map fun reviewer => { policy with requireReview := some (`criterion, reviewer) }
  let .ok assessed := Elaboration.evaluate facts policies | throw <| IO.userError "Rejected distinct reviewers"
  let owner := key main .statement
  let a := Policies.reviewKey owner `criterion left
  let b := Policies.reviewKey owner `criterion right
  let (_, frontier, _) := assessed.completionWithFrontier
  let saved : Frontier.Snapshot ← IO.ofExcept <| fromJson? (toJson frontier)
  expect "both reviews remain independently addressable after reload"
    (#[a, b].all fun k => saved.actions.any (·.action == .reviewCorrespondence k))
  let approved ← withMockEvidence assessed.registry.contributions `leftApproval a
    (.review { criterion := `criterion, reviewer := left, outcome := .passed })
  let r ← registry approved
  expect "one approval discharges only the matching reviewer"
    ((r.localResult a).complete && !(r.localResult b).complete && r.bindingFor a != r.bindingFor b)

#eval show IO Unit from do
  let second := `policySibling
  let input := addModel { base with nodes := base.nodes.push (node second .definition) } (prose second `statement)
  let first := key main .statement
  let q := Policies.reviewKey first `statement_correspondence `MockReviewer
  let q₂ := Policies.reviewKey first `statement_correspondence `OtherReviewer
  let expanded ← expand input #[otherReviewer, policy, otherReviewer]
  let r ← registry expanded.input
  expect "generated keys distinguish two nodes under one policy and only own review requirements"
    (first != key second .statement &&
      (r.translation? first).any (·.required == canonical #[q, q₂]) &&
      (r.translation? (key second .statement)).isSome &&
      (r.translation? (key second .proofCoverage)).isNone &&
      (r.translation? (key main .proofCoverage)).any (·.required.isEmpty))
  -- Authors may reference the generated keys in evidence, but cannot define them.
  let some relation := r.translation? first | throw <| IO.userError "Missing policy relation"
  let some review := r.requirement? q | throw <| IO.userError "Missing policy review"
  let ordinary := { input with
    translations := #[contribution `mine { relation with key := .authored first.project `blueprint.policy.obligation.mine }]
    requirements := #[contribution `check { review with key := .named q.subject `blueprint.policy.review.mine }] }
  expect "authored definitions under the former prefixes pass identity admission"
    ordinary.policyIdentityIssues.isEmpty
  let duplicate := { input with
    translations := #[contribution `myRelation relation]
    requirements := #[contribution `myReview review] }
  let .error issues := Policies.expand duplicate #[policy] {}
    | throw <| IO.userError "Accepted authored definitions of generated identities"
  for (site, subject) in #[(`myRelation, toJson first), (`myReview, toJson q)] do
    expect "the diagnostic identifies the authored definition and the reserved key"
      (issues.any fun d => d.code == DiagnosticCode.reservedPolicyIdentity &&
        d.subject == subject.compress && d.provenance.any (·.id == site))
  expectV6 r q "68137dadaa5f86bfd7be6242f479f10474f90c7a1e5cfff3eb9d73b7ce7c3451"
  let approved ← withMockEvidence expanded.input `approved q mockReview
  let wider := addModel { input with evidence := approved.evidence, reviewSelections := approved.reviewSelections }
    (native main `implementation)
  let observed := ({} : Std.HashMap RealizationBase (Array Name)).insert (native main `statement).base #[`implementation]
  let wider ← expand wider #[policy, otherReviewer] observed
  let wider ← registry wider.input
  expect "role expansion preserves the relation and review keys and stales the old review"
    ((wider.translation? first).any (fun rel => rel.target.map (·.realization.role) == #[`statement, `implementation]) &&
      (wider.bindingFor q).isSome && wider.bindingFor q != r.bindingFor q &&
      (wider.localResult q).diagnostics.any (·.code == DiagnosticCode.staleContent))
  let scopedOptOut ← IO.ofExcept <| parseOptOut
    "{\"kind\":\"formalization\",\"targetOrigin\":\"PolicyProject\",\"targetFormat\":\"lean\"}"
  let opted := { input with nodes := input.nodes.map fun record =>
    if record.value.label == main then { record with value.policyOptOuts := #[scopedOptOut] } else record }
  let otherProject := { policy with targetOrigin := `OtherPort }
  let opted ← expand opted #[policy, otherProject]
  let r ← registry opted.input
  expect "a target-specific opt-out leaves the other destination and other nodes active"
    ((r.translation? first).isNone && (r.translation? (key second .statement)).isSome &&
      r.translations.any (fun rel => rel.key.project == `OtherPort && rel.source.any (·.realization.node == main)))
  let dual : TranslationPolicy := {
    kind := .informalization, sourceOrigin := policy.targetOrigin, sourceFormat := `lean
    targetOrigin := policy.sourceOrigin, targetFormat := `verso }
  let input := addModel base (prose main `proof)
  for includeProof in #[false, true] do
    let out ← expand input #[{ dual with includeProof }]
    let r ← registry out.input
    expect "informalization emits the proof obligation only when requested"
      (r.translations.size == if includeProof then 2 else 1)

#eval show IO Unit from do
  let proof := prose main `proof
  let withProof (context : Context) (format : Name) : Input :=
    let document : DocumentKey := ⟨context, "ineligible-verso-proof"⟩
    { base with
      documents := base.documents.push (contribution `unavailableProofDoc {
        key := document, format, text := "Nonblank" })
      realizations := base.realizations.push (contribution `unavailableProofBody {
        key := proof, context, body := .materialized #[] #[document] }) }
  let wrongContext ← expand (withProof (Context.forSystem `lean policy.sourceOrigin) `verso)
  let .error issues := admit wrongContext.input | throw <| IO.userError "Admitted a formal-context Verso proof"
  expect "A Verso proof requires a prose context" (issues.any (·.code == DiagnosticCode.wrongFormatContext))
  let out ← expand (withProof (Context.prose policy.sourceOrigin) `lean)
  let r ← registry out.input
  expect "A non-prose document cannot suppress the coverage-only obligation"
    ((r.translation? (key main .proof)).isNone && (r.translation? (key main .proofCoverage)).isSome)

#eval show IO Unit from do
  let statement := native main `statement
  let implementation := native main `implementation
  let generated := key main .statement
  let owner : TranslationKey := .authored policy.targetOrigin `narrowOverride
  let review := Policies.reviewKey owner `statement_correspondence `MockReviewer
  -- The delivery stays the same when its owner changes. A saved review
  -- must identify the active relation even without any rendered node.
  let checkSavedReview (saved : Frontier.Snapshot) (active : TranslationKey) : IO Unit := do
    let expected := Policies.reviewKey active `statement_correspondence `MockReviewer
    let reviews := saved.actions.filterMap fun row => match row.action with
      | .reviewCorrespondence req => req.subject.translation?.map (·, req)
      | _ => none
    expect "the saved review joins the current delivery owner and its exact check"
      (reviews == #[(active, expected)] && saved.requirements.any (·.key == expected) &&
        saved.relations.any (fun row => row.key == active &&
          row.openRequests?.isSome && row.delivery?.any (fun delivery =>
            delivery.target == statement.base && delivery.slot == .statement)))
  let statementCheck : RequirementKey := .named (.realization statement) `check
  let implementationCheck : RequirementKey := .named (.realization implementation) `check
  let input := { base with
    realizations := base.realizations.map fun record =>
      if record.value.key == statement then { record with value.required := #[statementCheck] } else record
    translations := #[contribution `narrowOverride {
      key := owner, kind := .formalization, source := #[prose main `statement], target := #[statement] }]
    requirements := #[contribution `statementCheck { key := statementCheck, expected := .check `policyControl }] }
  let initial ← expand input
  let checked ← withMockEvidence initial.input `passedStatement statementCheck
    (.check { validator := `policyControl, outcome := .passed })
  let approved ← withMockEvidence checked `narrowApproval review mockReview
  let r ← registry approved
  expectV6 r review "95ff4c7a570f14ac1f657753357f4b608e788a7615e63a3f502c791ab2f6dfb9"
  expect "the statement-only override is initially approved and covers the statement"
    ((r.coverageResult owner).any (·.complete) && (r.correspondenceResult owner).any (·.complete))
  let (doc, impl) := documentModel implementation "Computational body"
  let wider := { input with
    evidence := approved.evidence
    reviewSelections := approved.reviewSelections
    documents := input.documents.push doc
    realizations := input.realizations.push { impl with value.required := #[implementationCheck] }
    requirements := input.requirements.push (contribution `implementationCheck {
      key := implementationCheck, expected := .check `policyControl }) }
  let observed := ({} : Std.HashMap RealizationBase (Array Name)).insert statement.base #[`implementation]
  let narrow ← expand wider #[policy] observed
  let r ← registry narrow.input
  let generatedAssessment := Assessment.Snapshot.ofAssessment {} r #[] narrow {}
  expect "an insufficient authored override does not own the policy"
    ((generatedAssessment.policyFor? generated).map (·.key) == some generated &&
      (generatedAssessment.policyFor? owner).isNone && narrow.policyOverrides.isEmpty)
  checkSavedReview (← savedFrontier r narrow) generated
  expect "a narrow override leaves the generated obligation and its pending implementation visible"
    ((r.translation? generated).any (fun relation => relation.target.map (·.realization) == #[statement, implementation]) &&
      (r.resultForRequirement implementationCheck).status == .pending &&
      (r.coverageResult generated).any (·.status == .pending) &&
      (r.requirement? review).isNone)
  let updated := { wider with translations := wider.translations.map fun record =>
    { record with value.target := #[statement, implementation] } }
  let updated ← expand updated #[policy] observed
  let r ← registry updated.input
  let overridden := Assessment.Snapshot.ofAssessment {} r #[] updated {}
  expect "a displaced generated key no longer owns its obligation"
    ((overridden.policyFor? owner).map (·.key) == some generated &&
      (overridden.policyFor? generated).isNone)
  checkSavedReview (← savedFrontier r updated) owner
  expect "an override that includes the implementation replaces the policy relation and stales its old approval"
    ((r.translation? generated).isNone &&
      (r.coverageResult owner).any (·.status == .pending) &&
      (r.localResult review).diagnostics.any (·.code == DiagnosticCode.staleContent))

#eval show IO Unit from do
  let proof := key main .proof
  let coverage := key main .proofCoverage
  let claim : ClaimKey := ⟨proof, `authoredClaim⟩
  let judgment : RequirementKey := .named (.claim claim) `review
  let dependency : RequirementKey := .named (.realization (prose main `statement)) `dependsOnReview
  let q := Policies.reviewKey proof `statement_correspondence `MockReviewer
  let input := addModel base (prose main `proof)
  let input := { input with
    realizations := input.realizations.map fun c =>
      if c.value.key == prose main `statement then { c with value.required := #[dependency] } else c
    claims := #[contribution `authoredClaim { key := claim, interpretation := "Proof translation", required := #[judgment] }]
    requirements := #[
      contribution `review { key := judgment, expected := .review `statement_correspondence `MockReviewer },
      contribution `dependent { key := dependency, expected := .check `dependent, prerequisites := #[judgment, q] }]
    bindingInputs := #[contribution `claimBinding {
      subject := .claim claim, requirement := some judgment, name := `claimInput, content := "independent review input" }] }
  let expanded ← expand input
  let approved ← withMockEvidence expanded.input `claimApproval judgment mockReview
  let approved ← withMockEvidence approved `policyApproval q mockReview
  let checked ← withMockEvidence approved `checkedDependency dependency (.check { validator := `dependent, outcome := .passed })
  let input := { input with evidence := checked.evidence, reviewSelections := checked.reviewSelections }
  let blank := { input with documents := input.documents.map fun row =>
    if row.value.key.path == (prose main `proof).address then { row with value.text := "" } else row }
  let quarantined ← expand blank
  let r ← registry quarantined.input
  expect "blank proof quarantines old claim, reviewer, evidence, selection and contract input"
    ((r.translation? proof).isNone && (r.translation? coverage).isSome &&
      (r.claim? claim).isNone && (r.requirement? judgment).isNone && r.reviewSelections.isEmpty &&
      !r.evidence.any (fun ev => ev.requirement == judgment || ev.requirement == q) &&
      !r.bindingInputs.any (fun bound => bound.subject == .claim claim) &&
      quarantined.diagnostics.any (·.code == DiagnosticCode.retiredObligation))
  expectV6 r dependency "3db231127c4029234fe64e745e0b32bc007f4a3b7666685201c42c61f14a3a22"
  expect "retirement blocks the surviving dependent while preserving its local binding"
    ((r.localResult dependency).complete && (r.resultForRequirement dependency).status == .blocked &&
      (r.resultForRequirement dependency).blockedBy == canonical #[q, judgment])
  let saved ← savedFrontier r quarantined
  let view := (RealizationDisplay.Index.ofRecords saved.toRecords).node main
  let live := (RealizationDisplay.Index.build r).node main
  let some check := saved.requirements.find? (·.key == dependency)
    | throw <| IO.userError "Lost dependent check"
  expect "retired keys explain the surviving check without restoring its original contract"
    (check.prerequisites.isEmpty && check.blockedBy == canonical #[q, judgment] &&
      view == live && view.prerequisites.map (·.ref.key) == canonical #[q, judgment] &&
      view.prerequisites.all fun cause => cause.status == .unassessed &&
        cause.ref.node == main.toString && cause.ref.link == "formalization" &&
        -- A retired link keeps the address its typed key gives it.
        cause.ref.subject == RealizationDisplay.linkAddress proof)
  expect "retired checks survive as causes without becoming live requirements again"
    (!saved.requirements.any (fun row => row.key == q || row.key == judgment) &&
      (saved.openRealizations?.getD #[]).any (fun row =>
        row.key == prose main `statement && row.status == .blocked &&
        row.blockedBy.contains q && row.blockedBy.contains judgment))
  let restored ← expand input
  let restored ← registry restored.input
  expectV6 restored judgment "c3af05cbed7bafbec0b243e74aad8bf59e57e4a48f92e6386a602cef9a0aabd5"
  expect "restoring the exact proof re-admits the saved approval"
    ((restored.localResult judgment).complete && (restored.localResult q).complete &&
      (restored.resultForRequirement dependency).complete)
  let kindWide ← IO.ofExcept <| parseOptOut "{\"kind\":\"formalization\"}"
  let off := { input with nodes := #[{ node main with value.policyOptOuts := #[kindWide] }] }
  let off ← expand off
  let off ← registry off.input
  expect "opting out retires the obligation even with a surviving dependent"
    ((off.translation? proof).isNone && (off.resultForRequirement dependency).blockedBy.contains q)

#eval show IO Unit from do
  let generated := key main .statement
  let owner : TranslationKey := .authored policy.targetOrigin `authoredOverride
  let q := Policies.reviewKey owner `statement_correspondence `MockReviewer
  let retired := Policies.reviewKey owner `statement_correspondence `OtherReviewer
  let old := Policies.reviewKey generated `statement_correspondence `MockReviewer
  let dependent : RequirementKey := .named (.realization (prose main `statement)) `live
  let input := { base with
    translations := #[contribution `override {
      key := owner, kind := .formalization, source := #[prose main `statement], target := #[native main `statement] }]
    requirements := #[contribution `live {
      key := dependent, expected := .check `dependent, prerequisites := #[old] }] }
  let full ← expand input #[policy, otherReviewer]
  let r ← registry full.input
  expect "the explicit override owns the policy reviews, and old generated references are retired"
    ((r.translation? generated).isNone && (r.translation? owner).any (·.required == canonical #[q, retired]) &&
      (r.resultForRequirement dependent).blockedBy.contains old)
  let approved ← withMockEvidence full.input `kept q mockReview
  let approved ← withMockEvidence approved `removed retired (.review {
    criterion := `statement_correspondence, reviewer := `OtherReviewer, outcome := .passed })
  let input := { input with evidence := approved.evidence, reviewSelections := approved.reviewSelections }
  let reduced ← expand input
  let r ← registry reduced.input
  expect "removing an implicit reviewer leaves the authored override assessable"
    ((r.correspondenceResult owner).any (·.complete) && (r.localResult q).complete &&
      (r.requirement? retired).isNone && r.reviewSelections.map (·.requirement) == #[q] &&
      r.contributions.retiredBlockers.all (·.holder == .requirement dependent) &&
      (r.resultForRequirement dependent).blockedBy == #[old])
  let explicit := { input with translations := input.translations.map fun row => { row with value.required := #[retired] } }
  let explicit ← expand explicit
  let r ← registry explicit.input
  expect "removing a reviewer explicitly listed by the author still blocks the override"
    ((r.correspondenceResult owner).any (fun result => result.status == .blocked && result.blockedBy == #[retired]) &&
      (r.localResult q).complete)

#eval show IO Unit from do
  let coverage := key main .proofCoverage
  let claim : ClaimKey := ⟨coverage, `forbidden⟩
  let claimReview : RequirementKey := .named (.claim claim) `review
  let direct : RequirementKey := .named (.translation coverage) `review
  let live : RequirementKey := .named (.realization (prose main `statement)) `live
  let unauthorized (req : RequirementKey) : Requirement :=
    { key := req, expected := .review `statement_correspondence `MockReviewer }
  let input := { base with
    claims := #[contribution `forbidden { key := claim, interpretation := "Forbidden", required := #[claimReview] }]
    requirements := #[
      contribution `direct (unauthorized direct), contribution `review (unauthorized claimReview),
      contribution `live { key := live, expected := .check `dependent, prerequisites := #[claimReview, direct] }]
    evidence := #[contribution `approval { id := `approval, requirement := claimReview, binding := "old", observation := mockReview }]
    reviewSelections := #[contribution `selection { requirement := claimReview, judgment := some `approval }]
    bindingInputs := #[contribution `bound {
      subject := .translation coverage, requirement := some direct, name := `manual, content := "discard me" }] }
  let out ← expand input
  let r ← registry out.input
  expect "policy proof coverage quarantines the authored review closure"
    ((r.translation? coverage).any (·.required.isEmpty) && r.claims.isEmpty &&
      (r.correspondenceResult coverage).isNone && r.evidence.isEmpty && r.reviewSelections.isEmpty &&
      r.bindingInputs.isEmpty && (r.resultForRequirement live).blockedBy == canonical #[claimReview, direct] &&
      out.diagnostics.all (·.code == DiagnosticCode.proofCoverageCorrespondenceDisallowed))
  let unresolved : RequirementKey := .named (.translation (.authored `PolicyProject `typo)) `review
  let bad ← expand { base with requirements := #[contribution `live {
    key := live, expected := .check `dependent, prerequisites := #[unresolved] }] }
  expect "the policy prepass leaves ordinary dangling references fatal"
    (rejectsWith bad.input DiagnosticCode.unknownRequirement)

open Lean Elab Command Term

set_option verso.blueprint.project "PolicyProject"

@[blueprint "policy-import-target" (docstring := false)]
theorem sibling : True := True.intro

@[blueprint "policy-real-theorem" (docstring := false)]
theorem realTheorem : True := True.intro

@[blueprint "policy-real-mixed" (docstring := false)]
theorem mixedProof : True := True.intro

@[blueprint "policy-real-mixed" (docstring := false)]
def mixedData : Nat := 1

axiom realAxiom : True

set_option linter.defProp false in
@[blueprint "policy-real-def-proof" (docstring := false)]
def realDefProof : True := True.intro

@[blueprint "policy-real-definition" (docstring := false)]
def realDefinition : Nat := 1

open Verso Genre Manual Informal in
#docs (Manual) policyDoc "Policy controls" :=
:::::::
:::theorem "policy-real-theorem"
The theorem statement.
:::
:::proof "policy-real-theorem"
:::
:::theorem "policy-real-mixed"
The mixed statement.
:::
:::theorem "policy-real-axiom" (lean := "realAxiom")
The axiom statement.
:::
:::theorem "policy-real-def-proof"
The proof-valued definition statement.
:::
:::definition "policy-real-definition"
The computational definition statement.
:::
:::::::

private def verify (condition : Bool) (message : MessageData) : TermElabM Unit :=
  unless condition do throwError message

-- The only durable consumer of this definition is a policy-generated
-- correspondence. Change its body in a second environment with the same
-- declaration identity, prose, review and source association.
run_cmd liftTermElabM do
  let node := `policyBodyChange
  let decl := `PolicyProject.bodyChange
  let review := Policies.reviewKey (key node .statement) `statement_correspondence `MockReviewer
  let evaluate (value : Nat) (prior : Option String) : TermElabM String := withoutModifyingEnv do
    addDecl <| .defnDecl {
      name := decl, levelParams := [], type := mkConst ``Nat, value := mkNatLit value
      hints := .abbrev, safety := .safe }
    addDeclarationRanges decl { range := default, selectionRange := default }
    let text ← Environment.sourceAt node policy.sourceOrigin (some `statement) none `verso
      (.text "A constant.") (← getRef)
    let code ← Environment.sourceAt node policy.targetOrigin none (some `lean) `lean
      (.leanInline { moduleName := ← getMainModule, definedDefs := #[{ kind := .defn, name := decl }] })
      (← getRef)
    let some _ ← Environment.contribute node {
        introduces := true, kind := some .definition, sources := #[text, code] }
      | throwError "Policy test registration failed"
    Authoring.configureProject policy.targetOrigin
    Authoring.stage `reviewRule { policies := #[policy] }
    if let some binding := prior then
      Authoring.stage `approval {
        reviews := #[{
          id := `approval, requirement := review, binding
          observation := { criterion := `statement_correspondence, reviewer := `MockReviewer, outcome := .passed } }]
        reviewSelections := #[{ requirement := review, judgment := some `approval }] }
    let .ok eager ← Assessment.run | throwError "Policy assessment failed"
    let some binding := eager.registry.bindingFor review | throwError "Missing policy review binding"
    verify (!eager.uses.any (·.source == node)) "The review must be the only reason to fingerprint"
    let evidence (snapshot : Assessment.Snapshot) := Id.run do
      let (_, frontier, _) := snapshot.completionWithFrontier
      return (frontier.requirements.find? (·.key == review)).map (·.evidence)
    let _ ← Assessment.elabRender fun projected => do
      verify (projected.registry.bindingFor review == some binding &&
          toJson (evidence projected) == toJson (evidence eager))
        "Rendering lost the policy-selected binding or changed published review evidence"
      if let some old := prior then
        let some #[row] := evidence projected | throwError "Missing selected review"
        verify (row.current == (old == binding) && (row.current || row.mismatch == DiagnosticCode.staleContent))
          "The published review did not follow the selected body"
      return ({} : Informal.RenderModel)
    return binding
  withOptions (·.setBool `verso.blueprint.standardPolicy true) do
    let original ← evaluate 1 none
    let same ← withOptions (·.setBool `verso.blueprint.standardPolicy false) <| evaluate 1 (some original)
    let changed ← evaluate 2 (some original)
    verify (original == same && original != changed) "Changing only the implementation must stale the review"

private def captureRaw (raw : Capture.Raw) (policies : Array TranslationPolicy := #[]) : TermElabM Assessment.Snapshot := do
  match (← Capture.collect raw).bind (Elaboration.evaluate · policies) with
  | .ok snapshot => pure snapshot
  | .error issues => throwError "Policy fixture rejected: {repr issues}"

-- One replayable inventory, three selections. No new provider calls or
-- source edits can explain the differences between these registries.
run_cmd liftTermElabM do
  withoutModifyingEnv do
    Authoring.configureProject policy.sourceOrigin
    Authoring.stage `invalid { policies := #[{ policy with targetFormat := `rocq }] }
    let .ok facts ← Capture.collect (.ofState (← Environment.resolvedState))
      | throwError "Capture validated a policy"
    let some record := facts.authored.back? | throwError "Missing policy author"
    let .error issues ← Assessment.run | throwError "Configured assessment ignored an invalid policy"
    let .error replay := Elaboration.evaluate facts | throwError "Replay ignored an invalid policy"
    verify (issues == replay && issues.any fun issue =>
      issue.code == DiagnosticCode.invalidTranslationPolicy && issue.provenance == #[record.provenance])
      "Assessment and replay must identify the author of the invalid rule"
  let raw := Capture.Raw.ofState (← Environment.resolvedState)
  let .ok facts ← Capture.collect raw | throwError "Could not capture observations"
  let evaluate (rules : Array TranslationPolicy) : TermElabM Assessment.Snapshot := do
    match Elaboration.evaluate facts rules with
    | .error issues => throwError "Elaboration failed: {repr issues}"
    | .ok snapshot => return snapshot
  let bare ← evaluate #[]
  let covered ← evaluate #[{ policy with requireReview := none }]
  let reviewed ← evaluate #[policy]
  let again ← evaluate #[]
  let target := Name.mkSimple "policy-real-theorem"
  let owner := key target .statement
  let review := Policies.reviewKey owner `statement_correspondence `MockReviewer
  let rows := reviewed.completionItems.filter (·.node? == some target)
  let some judgment := rows.find? (·.request == .correspondence owner)
    | throwError "Lost the required review"
  verify (bare.completionItems == again.completionItems &&
      (covered.completionIndex.byNode[target]?).any (·.complete) &&
      (reviewed.completionIndex.byNode[target]?).any (fun c => c.assessed && !c.complete) &&
      rows.any (fun item => item.request == .coverage owner && item.result.complete) &&
      judgment.policy.map (·.key) == some owner && reviewed.policyFor? owner == judgment.policy && judgment.result.status == .pending &&
      (reviewed.assessmentFor target).isComplete)
    "A policy review must block delivery independently of native validity and coverage"
  verify (!facts.declarations.isEmpty && facts.realizations.all fun record =>
      record.value.required.isEmpty && record.value.declarations.all (·.required.isEmpty))
    "Observation generated requirements before elaboration"
  verify (bare.registry.contributions == again.registry.contributions &&
      bare.registry.realizations == covered.registry.realizations &&
      covered.registry.realizations == reviewed.registry.realizations &&
      !bare.registry.requirements.isEmpty && (bare.registry.translation? owner).isNone &&
      (covered.registry.coverageResult owner).any (·.complete) &&
      (covered.registry.requirement? review).isNone &&
      (reviewed.registry.requirement? review).isSome &&
      (reviewed.registry.correspondenceResult owner).any (·.status == .pending))
    "Reusing source facts must preserve native checks and isolate each policy selection"

run_cmd liftTermElabM do
  let raw := Capture.Raw.ofState (← Environment.resolvedState)
  let snapshot ← captureRaw raw #[policy]
  let r := snapshot.registry
  for (label, roles, proofCoverage) in #[
      ("policy-real-theorem", #[`statement], true),
      ("policy-real-mixed", #[`statement, `implementation], true),
      ("policy-real-axiom", #[`statement], false),
      ("policy-real-def-proof", #[`statement], true),
      ("policy-real-definition", #[`statement, `implementation], false)] do
    let label := Name.mkSimple label
    verify ((r.translation? (key label .statement)).any (fun rel => rel.target.map (·.realization.role) == roles) &&
      (r.translation? (key label .proofCoverage)).isSome == proofCoverage)
      m!"Incorrect compiled-role expansion for {label}"
  let theoremLabel := Name.mkSimple "policy-real-theorem"
  verify ((r.realization? (prose theoremLabel `proof)).any (·.isPlanned) &&
    (r.translation? (key theoremLabel .proof)).isNone &&
    (r.translation? (key theoremLabel .proofCoverage)).any (·.required.isEmpty))
    "A bodyless authored proof supplies a distinct planning slot and coverage-only policy"
  let importPolicy (moduleName : Name) (p : TranslationPolicy) : Environment.Entry :=
    .authoring {
      provenance := { id := moduleName, moduleName, source := "policy import receipt" }
      project := policy.sourceOrigin
      authored.policies := #[p] }
  let shared := importPolicy `PolicyShared policy
  let left := importPolicy `PolicyLeft otherReviewer
  let right := importPolicy `PolicyRight policy
  let withImports (entries : Array Environment.Entry) := {
    raw with
    authored := (entries.foldl Environment.State.collectImportedEntry {}).authoringRecords }
  let forward ← captureRaw (withImports #[shared, left, shared, right]) #[policy]
  let reverse ← captureRaw (withImports #[shared, right, shared, left]) #[policy]
  let owner := key theoremLabel .statement
  let reviews := canonical #[Policies.reviewKey owner `statement_correspondence `MockReviewer,
    Policies.reviewKey owner `statement_correspondence `OtherReviewer]
  verify (forward.registry.translations == reverse.registry.translations &&
    (forward.registry.translation? owner).any (·.required == reviews))
    "Reversed import branches with a shared policy must produce the same two reviewers"
  for imported in #[forward, reverse] do
    let items := imported.completionItems
    let reviewActions := imported.frontier.actions.filter fun row => match row.action with
      | .reviewCorrespondence req => req.subject.translation? == some owner
      | _ => false
    verify (items.countP (·.request == .correspondence owner) == 1 &&
        items.countP (·.request == .coverage owner) == 1 &&
        reviewActions.size == 2 &&
        reviews.all (fun review => reviewActions.any (·.action == .reviewCorrespondence review)))
      "Repeated two-reviewer imports must select one correspondence, one coverage and two review actions"
  let target := Name.mkSimple "policy-import-target"
  let source := Name.mkSimple "policy-import-consumer"
  let .some edge := snapshot.uses.find? (·.source == source) | throwError "Missing imported use"
  verify (edge.use.target == .reachedBase (native target `statement).base .complete &&
    edge.requirements.size == 1 &&
    edge.requirements.all (fun req => (r.resultForRequirement req).complete &&
      match req.subject with
      | .declaration _ obj => obj.native == (``PolicyDependencyOwner.original).toString
      | _ => false))
    "The imported caller must select only the reached declaration despite a later sibling"
  let sourceKey := native source `proof
  let targetKey := native target `proof
  let withSelectors (targets : Array AuthoredTarget) := {
    raw with
    nodes := raw.nodes.map fun (label, inventory) =>
      (label, if label == source then
        { inventory with inferredUses := #[], authoredUses := targets.map fun target => { source := sourceKey, target } }
      else inventory) }
  let selectors : Array AuthoredTarget := #[.bare target .complete, .exact targetKey]
  let forward ← captureRaw (withSelectors selectors)
  let reverse ← captureRaw (withSelectors selectors.reverse)
  let edges (snapshot : Assessment.Snapshot) := snapshot.uses.filter (·.source == source)
  let #[selected] := edges forward | throwError "Equivalent selectors must deduplicate"
  let #[same] := edges reverse | throwError "Reversed selectors must deduplicate"
  let witness : ObjectKey := ⟨Context.forSystem `lean sourceKey.origin, (``PolicyDependencyOwner.consumer).toString⟩
  let gate : RequirementKey := .named (.declaration sourceKey witness) `proof.dependencySelection
  let some binding := forward.registry.bindingFor gate | throwError "Missing the dependency-selection binding"
  let (_, first, _) := forward.completionWithFrontier
  let (_, second, _) := reverse.completionWithFrontier
  verify (selected.use == same.use && selected.targets == same.targets &&
    selected.requirements == same.requirements && selected.requirements.size == 2 &&
    forward.assessmentFor source == reverse.assessmentFor source &&
    toJson first == toJson second &&
    reverse.registry.bindingFor gate == some binding)
    "Equivalent selectors must publish the same edge and exact binding in either order"

  let unconfigured := { targetKey with origin := `UnconfiguredPolicyOrigin }
  let reached ← captureRaw (withSelectors #[.reachedBase unconfigured.base .complete])
  let exact ← captureRaw (withSelectors #[.exact unconfigured])
  let #[reachedEdge] := edges reached | throwError "Missing the unknown reached-base edge"
  let #[exactEdge] := edges exact | throwError "Missing the unknown exact edge"
  verify (reachedEdge.targets == #[unconfigured] && reachedEdge.diagnostic == exactEdge.diagnostic &&
    reachedEdge.diagnostic.any (·.code == DiagnosticCode.unknownVocabulary))
    "Persisted reached bases must use the same scoped vocabulary as exact endpoints"

  -- Remove the target's compiled attachments and keep only an explicit planning slot.
  let stubSelectors : Array AuthoredTarget := #[.bare target .complete, .reachedBase targetKey.base .complete]
  for (plannedRole, expected) in #[(`proof, DiagnosticCode.plannedRealization),
      (`statement, DiagnosticCode.missingRealization)] do
    for targetSelector in stubSelectors do
      let selectedRaw := withSelectors #[targetSelector]
      let isolated := { selectedRaw with
        nodes := selectedRaw.nodes.filterMap fun (label, inventory) =>
          if label == target then some (label, { inventory with
            sources := #[]
            nativeAssociations := #[]
            planning := #[(native target plannedRole, Context.forSystem `lean policy.targetOrigin)] })
          else if label == source then some (label, inventory) else none
        facts := raw.facts.filter (·.label == source) }
      let pending ← captureRaw isolated
      verify (pending.uses.size == 1 && pending.uses.all (fun edge =>
        edge.diagnostic.any (·.code == expected) && edge.targets == #[targetKey]) &&
        pending.registry.contributions.baseClassifications.all (fun (base, _) => base.node != target))
        "Bare and reached dependencies must differentiate an exact stub from a missing sibling role"

run_cmd liftTermElabM do
  let label := Name.mkSimple "policy-import-target"
  let state ← Environment.resolvedState
  let some node := state.inventory.get? label | throwError "Missing fixture for capture planning"
  let sources : Array SourceData.SourceSelection := (Array.range 32).map fun idx =>
    let origin := Name.num `planEdition idx
    {
      destination := ⟨⟨label, origin, `verso⟩, some `statement⟩
      document := ⟨Context.prose origin, "chapter.lean"⟩
      source := .unavailable "Planning fixture"
      payload := .text s!"Edition {idx}" }
  let raw := { Capture.Raw.ofState state with nodes := #[(label, { node with sources })] }
  let #[step] := (Capture.plan raw).ordinary | throwError "Missing isolated planning step"
  let nativeBase := (native label `statement).base
  let baseOf (source : SourceData.SourceSelection) := source.destination.realization
  verify (step.realizations.map (·.key) == canonical ((sources.map baseOf).push nativeBase) &&
    step.realizations.all (fun step =>
      if step.key == nativeBase then step.sources.isEmpty && step.associations == node.nativeAssociations
      else step.associations.isEmpty && step.sources.size == 1 &&
        step.sources.all (fun source => baseOf source.source == step.key)))
    "Planning groups sources and native associations at their exact bases in canonical order"

run_cmd liftTermElabM do
  let root := `policyCitation
  let reference := `policyReferenced
  let author (key : RealizationKey) (context : Realizations.Context) (text : String) : SourceData.SourceSelection := {
    destination := ⟨key.base, some key.role⟩
    document := ⟨context, key.address⟩
    source := .unavailable "Synthetic source"
    payload := .text text }
  let rootKey := prose root `statement
  let foreignKey : RealizationKey := ⟨reference, `anotherEdition, `verso, `statement⟩
  let leanTarget := native reference `statement
  let referenceSources := #[
    author foreignKey (Context.prose foreignKey.origin) "Other edition",
    author leanTarget (Context.forSystem `lean leanTarget.origin) "Unchecked Lean selection"]
  let review : RequirementKey := .named (.realization rootKey) `review
  let record : Environment.AuthoringRecord := {
    provenance := { id := `citation, moduleName := ← getMainModule, source := "citation fixture" }
    project := policy.sourceOrigin
    authored := { requirements := #[{ key := review, expected := .review `statement_correspondence `MockReviewer }] } }
  let raw (target : AuthoredTarget) (sources : Array SourceData.SourceSelection)
      (record : Environment.AuthoringRecord) : Capture.Raw := {
    nodes := #[(root, {
      sources := #[author rootKey (Context.prose rootKey.origin) "Prose"]
      authoredUses := #[{ source := rootKey, target }] }),
      (reference, { sources })]
    registered := ({} : NameSet).insert root |>.insert reference
    facts := [], authored := #[record], initialIssues := #[] }
  let bare ← captureRaw (raw (.bare reference .complete) referenceSources record)
  let .some binding := bare.registry.bindingFor review | throwError "Missing prose binding"
  let approved := { record with
    authored.reviews := #[{
      id := `approved, requirement := review, binding
      observation := { criterion := `statement_correspondence, reviewer := `MockReviewer, outcome := .passed } }]
    authored.reviewSelections := #[{ requirement := review, judgment := some `approved }] }
  verify (bare.uses.any (fun edge => edge.targets == #[leanTarget] && edge.selected.toOption == some #[]))
    "Bare prose resolves the same-origin target without demanding native completion"
  let verso := prose reference `statement
  let more := referenceSources.push (author verso (Context.prose verso.origin) "New preferred same-origin prose")
  let preferred ← captureRaw (raw (.bare reference .complete) more approved)
  verify (preferred.uses.any (·.targets == #[verso]) && preferred.registry.bindingFor review == some binding &&
    (preferred.registry.resultForRequirement review).complete)
    "Adding a preferred prose edition changes resolution while preserving the saved approval"
  let initialExact ← captureRaw (raw (.exact verso) more record)
  let .some exactBinding := initialExact.registry.bindingFor review | throwError "Missing exact prose binding"
  let exactApproval := { approved with authored.reviews := approved.authored.reviews.map fun row =>
    { row with binding := exactBinding } }
  let same ← captureRaw (raw (.exact verso) more exactApproval)
  let exact ← captureRaw (raw (.exact foreignKey) more exactApproval)
  verify ((same.registry.resultForRequirement review).complete &&
    (exact.registry.localResult review).diagnostics.any (·.code == DiagnosticCode.staleContent))
    "Retargeting an exact source-owned selector stales the prior prose review"

def stagedImplWitness : Nat := 7

-- Production Capture + Authoring.stage regression: staging a materialized Lean
-- implementation at an already-classified base must enter positive policy targets
-- so a narrow statement-only override can no longer suppress the statement obligation.
run_cmd liftTermElabM do
  let label := Name.mkSimple "policy-import-target"
  let state ← Environment.resolvedState
  let some targetNode := state.inventory.get? label | throwError "Missing policy-import-target fixture"
  let proseStmt := prose label `statement
  let leanStmt := native label `statement
  let leanImpl := native label `implementation
  let overrideKey : TranslationKey := .authored policy.targetOrigin `narrowStageOverride
  let overrideReview := Policies.reviewKey overrideKey `statement_correspondence `MockReviewer
  let implObj : ObjectKey := ⟨Context.forSystem `lean policy.targetOrigin, ``stagedImplWitness |>.toString⟩
  let implCheck : RequirementKey := .named (.declaration leanImpl implObj) `stagedImplBody
  let proseSource : SourceData.SourceSelection := {
    destination := ⟨proseStmt.base, some `statement⟩
    document := ⟨Context.prose policy.sourceOrigin, "staged-override.md"⟩
    source := .unavailable "Synthetic staged-override prose"
    payload := .text "Prose statement for policy-import-target" }
  let withProse : Capture.Raw := {
    Capture.Raw.ofState state with
    nodes := (Capture.Raw.ofState state).nodes.map fun (l, inv) =>
      if l == label then (l, { inv with sources := inv.sources.push proseSource }) else (l, inv) }
  let overrideRecord : Environment.AuthoringRecord := {
    provenance := { id := `narrowOverrideStage, moduleName := ← getMainModule, source := "override stage" }
    project := policy.targetOrigin
    authored := {
      translations := #[{
        key := overrideKey, kind := .formalization
        source := #[⟨proseStmt, .semantic⟩]
        target := #[⟨leanStmt, .semantic⟩] }] } }
  let beforeImpl ← captureRaw { withProse with authored := withProse.authored.push overrideRecord } #[policy]
  let generatedStmt := key label .statement
  let some overrideBinding := beforeImpl.registry.bindingFor overrideReview
    | throwError "Missing review binding on narrow override before implementation staging"
  verify ((beforeImpl.registry.translation? generatedStmt).isNone &&
      (beforeImpl.registry.translation? overrideKey).isSome)
    "Before implementation joins, the statement-only override suppresses the generated statement obligation"
  let rows := beforeImpl.completionItems.filter (·.node? == some label)
  let slots := rows.filter fun item => item.policy.any (·.key == generatedStmt)
  verify (slots.size == 2 && slots.any (·.request == .coverage overrideKey) &&
      slots.any (·.request == .correspondence overrideKey))
    "The authored override must own both selected projections exactly once"
  let approvedOverride : Environment.AuthoringRecord := { overrideRecord with
    authored := { overrideRecord.authored with
      reviews := #[{
        id := `approvedNarrowOverride, requirement := overrideReview, binding := overrideBinding
        observation := { criterion := `statement_correspondence, reviewer := `MockReviewer, outcome := .passed } }]
      reviewSelections := #[{ requirement := overrideReview, judgment := some `approvedNarrowOverride }] } }
  let implRecord : Environment.AuthoringRecord := {
    provenance := { id := `stagedImplStage, moduleName := ← getMainModule, source := "implementation stage" }
    project := policy.targetOrigin
    authored := {
      realizations := #[{
        key := leanImpl, context := Context.forSystem `lean policy.targetOrigin
        body := .materialized #[{ object := implObj, projection := .implementation, required := #[implCheck] }] #[] }]
      requirements := #[{ key := implCheck, expected := .check `mock_body_validator }] } }
  let afterImpl ← captureRaw { withProse with authored := withProse.authored ++ #[approvedOverride, implRecord] } #[policy]
  verify ((afterImpl.registry.realization? leanImpl).isSome &&
      !(afterImpl.registry.resultFor (.realization leanImpl)).complete &&
      (afterImpl.registry.translation? generatedStmt).any (fun tr =>
        tr.target == #[⟨leanStmt, .semantic⟩, ⟨leanImpl, .semantic⟩]) &&
      (afterImpl.registry.coverageResult generatedStmt).any (fun res => !res.complete))
    "Staging a materialized Lean implementation re-emits the generated statement obligation covering both statement and implementation"
  let withoutOverride ← captureRaw { withProse with authored := withProse.authored.push implRecord } #[policy]
  verify ((withoutOverride.registry.translation? generatedStmt).any (fun tr =>
      tr.target == #[⟨leanStmt, .semantic⟩, ⟨leanImpl, .semantic⟩]))
    "Without an override, the generated statement obligation includes the staged materialized implementation"

  -- Axiom + prose-context model staged at a `lean/proof` key MUST NOT fabricate
  -- a positive Lean proof role or emit `.proofCoverage`.
  let axiomLabel := `policyAxiomProseProof
  let axiomProseKey := prose axiomLabel `statement
  let axiomLeanProofKey := native axiomLabel `proof
  let axiomDoc : DocumentKey := ⟨Context.prose policy.sourceOrigin, "axiom-prose.md"⟩
  let fakeProofReview : RequirementKey := .named (.realization axiomLeanProofKey) `proseProofReview
  let axiomInput : Input := {
    nodes := #[node axiomLabel .theorem]
    documents := #[contribution `axiomProseDoc { key := axiomDoc, format := `verso, text := "Prose statement for axiom" }]
    realizations := #[
      contribution `axiomProseModel {
        key := axiomProseKey, context := Context.prose policy.sourceOrigin
        body := .materialized #[] #[axiomDoc] },
      contribution `axiomFakeLeanProof {
        key := axiomLeanProofKey, context := Context.prose policy.sourceOrigin
        body := .materialized #[] #[axiomDoc], required := #[fakeProofReview] }]
    requirements := #[contribution `axiomFakeReq {
      key := fakeProofReview, expected := .review `statement_correspondence `MockReviewer }]
    baseClassifications := #[((native axiomLabel `statement).base, #[`statement])] }
  let expandedAxiom ← expand axiomInput #[policy]
  verify ((expandedAxiom.input.translations.find? (·.value.key == key axiomLabel .proofCoverage)).isNone &&
      (expandedAxiom.input.translations.find? (·.value.key == key axiomLabel .proof)).isNone)
    "A prose-context model staged at a lean/proof key must not establish a positive Lean proof role or emit proofCoverage"

  let rejectedFormat (input : Input) : IO Unit := do
    let .error issues := admit input | throw <| IO.userError "Admitted a realization with the wrong system"
    expect "Known formal formats require their exact system" (issues.any (·.code == DiagnosticCode.wrongFormatContext))
  rejectedFormat expandedAxiom.input

  -- Both generated obligations and explicit overrides reject the wrong context at admission.
  let openThm := `policyPredictedProseThm
  let openProseKey := prose openThm `statement
  let openLeanStmt := native openThm `statement
  let openLeanProof := native openThm `proof
  let openDoc : DocumentKey := ⟨Context.prose policy.sourceOrigin, "predicted-prose-thm.md"⟩
  let openProseSource : SourceData.SourceSelection := {
    destination := ⟨openProseKey.base, some `statement⟩
    document := openDoc
    source := .unavailable "Synthetic predicted-theorem prose"
    payload := .text "Informal theorem statement without Lean attachment" }
  let selectedOpenDoc := openProseSource.selectedDocumentKey
  let noReviewPolicy : TranslationPolicy := { policy with requireReview := none }
  let rawBase : Capture.Raw := {
    nodes := #[(openThm, { sources := #[openProseSource], kind := .theorem })]
    registered := ({} : NameSet).insert openThm
    facts := [], authored := #[], initialIssues := #[] }
  let stmtObl := key openThm .statement
  let proofCovObl := key openThm .proofCoverage
  -- State 1: Prose theorem alone → both obligations blocked.
  let state1 ← captureRaw rawBase #[noReviewPolicy]
  verify ((state1.registry.coverageResult stmtObl).any (·.status == .blocked) &&
      (state1.registry.coverageResult proofCovObl).any (·.status == .blocked))
    "Prose theorem alone keeps generated statement and proof-coverage obligations blocked"
  -- State 2: Prose-context models staged on predicted lean/statement and lean/proof keys → still blocked.
  let fakeStmtReq : RequirementKey := .named (.realization openLeanStmt) `proseStmtReview
  let fakeProofReq : RequirementKey := .named (.realization openLeanProof) `proseProofReview
  let stageFakeRecord : Environment.AuthoringRecord := {
    provenance := { id := `fakeProseLeanTargets, moduleName := ← getMainModule, source := "fake lean targets" }
    project := policy.sourceOrigin
    authored := {
      realizations := #[
        { key := openLeanStmt, context := Context.prose policy.sourceOrigin
          body := .materialized #[] #[selectedOpenDoc], required := #[fakeStmtReq] },
        { key := openLeanProof, context := Context.prose policy.sourceOrigin
          body := .materialized #[] #[selectedOpenDoc], required := #[fakeProofReq] }]
      requirements := #[
        { key := fakeStmtReq, expected := .review `statement_correspondence `MockReviewer },
        { key := fakeProofReq, expected := .review `statement_correspondence `MockReviewer }] } }
  let rejectRaw (raw : Capture.Raw) : Lean.Elab.Term.TermElabM Unit := do
    let plan := Capture.plan raw
    let .ok observations ← Capture.observe plan | throwError "Could not observe the wrong-context control"
    let .error issues := (Capture.replay plan observations).bind (Elaboration.evaluate · #[noReviewPolicy]) | throwError "Capture admitted a wrong-context target"
    verify (issues.any (·.code == DiagnosticCode.wrongFormatContext))
      "Capture rejects prose supplied under a Lean key"
  rejectRaw { rawBase with authored := #[stageFakeRecord] }
  let fakeOverrideKey : TranslationKey := .authored policy.targetOrigin `fakeProseOverride
  let fakeOverrideRecord : Environment.AuthoringRecord := {
    provenance := { id := `fakeOverrideStage, moduleName := ← getMainModule, source := "fake override" }
    project := policy.targetOrigin
    authored := {
      translations := #[{
        key := fakeOverrideKey, kind := .formalization
        source := #[⟨openProseKey, .semantic⟩]
        target := #[⟨openLeanStmt, .semantic⟩] }] } }
  rejectRaw { rawBase with authored := #[stageFakeRecord, fakeOverrideRecord] }
  let rocq := { axiomLeanProofKey with format := `rocq }
  let (doc, model) := documentModel axiomLeanProofKey "Lean material"
  rejectedFormat {
    nodes := axiomInput.nodes, documents := #[doc]
    realizations := #[{ model with value.key := rocq }]
    vocab := ⟨#[⟨rocq.origin, rocq.format, #[rocq.role]⟩]⟩ }

end VersoBlueprintTests.BlueprintTranslationPolicy
