/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint
import VersoBlueprint.Realizations.Authoring
import VersoBlueprint.Realizations.Completion

open Lean Elab Command Term Informal Verso Genre Manual

namespace BlueprintCompletion

set_option doc.verso true
set_option verso.blueprint.project "Probe"
set_option verso.blueprint.policies "[]"

def Original : Prop := ∀ n : Nat, n + 1 = Nat.succ n
def Port : Prop := ∀ n : Nat, Nat.succ n = n + 1

#docs (Manual) book "Translations" :=
:::::::
:::definition "A" (lean := "Original")
The source proposition.
:::
:::definition "B" (lean := "Port")
The ported proposition.
:::
:::definition "C"
A note about equality.
:::
:::::::

open Informal.Realizations Informal.Translations Informal.Validation

private def stmt (label : Name) : RealizationKey := ⟨label, `Probe, `lean, `statement⟩
private def link : TranslationKey := ⟨`Probe, `port⟩
private def review : RequirementKey := ⟨.translation link, `faithful⟩

run_cmd liftCoreM do
  Authoring.configureProject `Probe
  Authoring.stage `translate {
    translations := #[{
      key := link, kind := .correspondence
      source := #[⟨stmt `A, .semantic⟩, ⟨⟨`C, `Probe, `verso, `statement⟩, .context⟩]
      target := #[⟨stmt `B, .semantic⟩]
      required := #[review] }]
    requirements := #[{ key := review, expected := .review `fidelity `Alice }] }

open Assessment.Completion

private def ensure (condition : Bool) (message : String) : TermElabM Unit :=
  unless condition do throwError message

-- One pending review, two checked statements and one contextual endpoint.
run_cmd liftTermElabM do
  let .ok snapshot ← Assessment.run | throwError "Could not assess the port"
  let registry := snapshot.registry
  let some binding := registry.bindingFor review | throwError "Unbound review"
  let report := snapshot.completion
  let index := snapshot.completionIndex
  ensure (index.progress.blueprint == ⟨2, 3⟩ && index.progress.nodes == ⟨2, 2⟩ &&
      index.progress.unassessedNodes == 1 &&
      registry.nodes.all (fun n => index.byNode[n.label]? == report.node? n.label))
    "A blueprint-only review must stay visible even when all assessed nodes are complete"
  let request := Request.correspondence link
  let (projected, frontier) := snapshot.completionWithFrontier
  let selected ← foldOutstandingM frontier (#[] : Array Outstanding) fun out row => pure (out.push row)
  ensure (projected.progress == index.progress && selected.size == 1 && selected.any (fun row =>
      row.request == request && row.node?.isNone && row.result.status == .pending &&
      row.result.codes.contains "no-current-review"))
    "A relation destination must not claim a project-wide review in the site projection"
  let some item := report.items.find? (·.request == request) | throwError "Lost the shared review"
  ensure (item.result.status == .pending && item.policy.isNone && !item.provenance.isEmpty &&
      report.blueprint == ⟨2, 3⟩ && report.nodes == ⟨2, 2⟩ && report.unassessedNodes == 1)
    "The blueprint must count a project-wide promise even when both assessed nodes pass"
  for labels in #[#[`B], #[`A], #[`A, `B], #[]] do
    let assignments := labels.map fun label => (request, label)
    let .ok view := report.countAt (assignments ++ assignments) | throwError "Unknown port"
    ensure (view.blueprint == report.blueprint && view.items == report.items &&
        view.nodes == ⟨2 - labels.size, 2⟩ && view.node? `C == some ⟨0, 0⟩ &&
        view.node? `missing == none && view.unassessedNodes == 1)
      "Attribution changed a result, counted the review twice or assigned work to context"
    for label in #[`A, `B] do
      let some counts := view.node? label | throwError "Missing registered endpoint"
      ensure (counts.total == (if labels.contains label then 2 else 1) &&
          counts.complete == !labels.contains label && counts.assessed)
        "The same judgment must block exactly the selected nodes"
  ensure (!(report.countAt #[(request, `missing)]).isOk &&
      !(report.countAt #[(.coverage link, `B)]).isOk &&
      registry.bindingFor review == some binding &&
      (snapshot.frontier.actions.filter (·.action == .reviewCorrespondence link review)).size == 1)
    "An invalid assignment must fail, and the original review must keep one action and binding"

  -- An explicitly MOCK approval completes the shared result. No human review
  -- is asserted. The registry admits the same binding under every attribution.
  let input := registry.contributions
  let site : Provenance := { id := `mockPortApproval, moduleName := ← getMainModule }
  let approved : Input := { input with
    evidence := input.evidence.push {
      provenance := site
      value := { id := site.id, requirement := review, binding
                 observation := .review { criterion := `fidelity, reviewer := `Alice, outcome := .passed } } }
    reviewSelections := #[{
      provenance := { site with id := `mockSelection }
      value := { requirement := review, judgment := some site.id } }] }
  let .ok current := admit approved | throwError "Could not admit the mock approval"
  let delivery := ({ registry := current, uses := #[] } : Assessment.Snapshot).completion
  let .ok both := delivery.countAt #[(request, `A), (request, `B)] | throwError "Missing approved review"
  ensure (both.blueprint == ⟨3, 3⟩ && both.nodes == ⟨2, 2⟩ && both.unassessedNodes == 1 &&
      current.bindingFor review == some binding && both.blueprint.complete)
    "One approval should discharge both promises and leave the context unassessed"

  -- No policy, contract or work follows from navigation alone.
  let .ok optional := admit { input with
      translations := input.translations.map fun c => { c with value.required := #[] }
      requirements := input.requirements.filter (·.value.key != review) }
    | throwError "Could not admit the optional relation"
  let navigation := ({ registry := optional, uses := #[] } : Assessment.Snapshot).completion
  ensure (navigation.blueprint == ⟨2, 2⟩ && navigation.blueprint.complete &&
      navigation.nodes.complete && navigation.unassessedNodes == 1)
    "Optional links and unassessed nodes must not veto requested work"

  -- A prerequisite on a detached contract must not promote the subject.
  let retired := { review with name := `retired }
  let .ok unused := admit { input with
      translations := optional.contributions.translations
      retiredBlockers := #[⟨review.subject, retired, DiagnosticCode.retiredObligation, some review.name⟩] }
    | throwError "Could not admit the detached review"
  let detached := ({ registry := unused, uses := #[] } : Assessment.Snapshot).completion
  ensure (detached.items == navigation.items)
    "Retiring a prerequisite of an unused check must not add work"

  let .ok empty := admit { nodes := input.nodes } | throwError "Could not admit bare nodes"
  let unassessed := ({ registry := empty, uses := #[] } : Assessment.Snapshot).completion
  ensure (!unassessed.blueprint.assessed && !unassessed.blueprint.complete &&
      unassessed.nodes.total == 0 && unassessed.unassessedNodes == 3)
    "An empty selection must stay unassessed"

-- A predicate is a delivered statement. Only A also promises a proof.
run_cmd liftCoreM <| Authoring.expectNative `portProof `A ``Original

run_cmd liftTermElabM do
  let .ok snapshot ← Assessment.run | throwError "Could not assess the requested proof"
  let report := snapshot.completion
  let proof := { stmt `A with role := `proof }
  ensure ((snapshot.assessmentFor `A).isComplete && (snapshot.registry.realization? proof).isNone &&
      report.node? `A == some ⟨1, 2⟩ && report.node? `B == some ⟨1, 1⟩ &&
      report.blueprint == ⟨2, 4⟩ && report.nodes == ⟨1, 2⟩ &&
      report.items.any (fun i => i.request == .requirement ⟨.realization proof, `expectedProof⟩ &&
        i.result.status == .pending))
    "A checked statement must neither erase an explicit proof request nor create one on another node"

-- An attached proof selects its own subject in addition to the exact
-- expectation. One wrong witness can therefore leave two judgments open.
@[blueprint "matching"]
theorem matching : Original := fun _ => rfl

@[blueprint "unrelated"]
theorem unrelated : True := True.intro

run_cmd liftCoreM do
  Authoring.expectNative `matchingProof `matching ``Original
  Authoring.expectNative `unrelatedProof `unrelated ``Original

run_cmd liftTermElabM do
  let .ok snapshot ← Assessment.run | throwError "Could not assess the witnesses"
  let report := snapshot.completion
  ensure (report.node? `A == some ⟨1, 2⟩ && report.node? `matching == some ⟨3, 3⟩ &&
      report.node? `unrelated == some ⟨1, 3⟩ && report.blueprint == ⟨6, 10⟩)
    "The statement, proof subject and independently requested result must count exactly once"
  let (index, frontier) := snapshot.completionWithFrontier
  let openRows ← foldOutstandingM frontier (#[] : Array Outstanding) fun out row => pure (out.push row)
  let expected := report.items.filter (!·.result.complete)
  ensure (index.progress.blueprint == report.blueprint && openRows.size == expected.size &&
      expected.all (fun item => openRows.any (·.request == item.request)))
    "The frontier must include every unfinished request exactly once"

-- Options select the policies for a build. Replaying under those same
-- policies must reproduce the selected work, including the project default.
run_cmd liftTermElabM <| withOptions (·.erase `verso.blueprint.policies) do
  let .ok state ← Environment.resolveInventory.run | throwError "Could not resolve the inventory"
  let .ok policies ← Environment.configuredPolicies state | throwError "Could not select the default"
  let plan := Capture.plan (Capture.Raw.ofState state)
  let .ok observations ← Capture.observe plan | throwError "Could not observe the plan"
  let .ok facts := Capture.replay plan observations | throwError "Could not replay observations"
  let .ok replay := Elaboration.assess facts policies | throwError "Could not assess replay"
  let .ok fresh ← Assessment.run | throwError "Could not assess the current inventory"
  ensure (!policies.isEmpty && !fresh.policyOwners.isEmpty && replay.completion.items == fresh.completion.items)
    "Configured replay and a fresh assessment selected different work"

end BlueprintCompletion
