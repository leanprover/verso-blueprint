/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint
import VersoBlueprint.Site
import VersoBlueprint.Realizations.Authoring
import VersoBlueprint.Realizations.Completion
import VersoBlueprint.Vbp

open Lean Elab Command Term Informal Verso Genre Manual
open Informal.Realizations Informal.Translations Informal.Validation

namespace BlueprintFrontierExcerpt

set_option doc.verso true
set_option verso.blueprint.project "Probe"
set_option verso.blueprint.standardPolicy false

#docs (Manual) book "Excerpt" :=
:::::::
:::definition "A"
A consumer of both accounts of B.
:::
:::definition "B"
A definition with an alternative account.
:::
:::::::

private def primary : RealizationKey := ⟨`B, `Probe, `verso, `statement⟩
private def alternative := { primary with role := `alternative }
private def audit (key : RealizationKey) := RequirementKey.named (.realization key) `audit

-- Both reviews pass. The primary review is optional, while the alternative
-- also requires a retired policy review. Neither account is complete.
run_cmd liftCoreM <| Authoring.configureProject `Probe
run_cmd liftTermElabM do
  let .ok initial ← Assessment.run | throwError "No initial assessment"
  let some base := initial.registry.realization? primary | throwError "Missing source"
  let prior := (Policies.Obligation.mk .formalization primary ⟨`B, `Probe, `lean⟩ .statement).key
  let retired := RequirementKey.policyReview prior `faithful `RetiredReviewer
  let keys := #[primary, alternative]
  liftM (m := TermElabM) (α := Unit) <| Authoring.stage `audit {
    realizations := #[{ base with key := alternative, required := #[audit alternative, retired] }]
    uses := keys.map fun key => { source := { primary with node := `A }, target := .exact key }
    requirements := keys.map fun key => { key := audit key, expected := .review `accuracy `Alice } }

run_cmd liftTermElabM do
  let .ok snapshot ← Assessment.run | throwError "No review subjects"
  let reviews ← #[primary, alternative].mapM fun key => do
    let some binding := snapshot.registry.bindingFor (audit key) | throwError "Missing review binding"
    return { id := key.role, requirement := audit key, binding
             observation := { criterion := `accuracy, reviewer := `Alice, outcome := .passed } : ReviewJudgment }
  liftM (m := TermElabM) (α := Unit) <| Authoring.stage `approvals {
    reviews, reviewSelections := reviews.map fun r => { requirement := r.requirement, judgment := some r.id } }

#eval show Lean.Elab.Term.TermElabM Unit from do
  let model ← Informal.captureRenderModel none
  liftM (m := IO) <| IO.FS.withTempDir fun output => do
  let excerpt := { book.toPart with content := book.toPart.content.extract 0 1 }
  for (part, rendered) in #[(book.toPart, true), (excerpt, false)] do
    let config : RenderConfig := {
      destination := output / (if rendered then "book" else "excerpt"), emitHtmlSingle := .no, features := {} }
    let (messages, code) ← IO.FS.withIsolatedStreams <|
      Informal.buildSite (.standalone model) part [] (by exact extension_impls%) (config := config)
    unless code == 0 do throw <| IO.userError s!"Could not render the book: {messages}"
    let site ← VersoBlueprint.Vbp.readManifestForSite config.destination
    unless site.frontier.sourceDiagnostics.isEmpty && site.frontier.requirements.size == 2 &&
        site.frontier.requirements.all (·.status == .complete) do
      throw <| IO.userError "Expected two successful reviews without source diagnostics"
    let index := site.index
    for full in #[false, true] do
      let args := ["frontier", "A"] ++ if full then ["--full"] else []
      let some plan ← IO.ofExcept <| VersoBlueprint.Vbp.parseQueryPlan args | throw <| IO.userError "Missing plan"
      let .ok result ← plan.run index | throw <| IO.userError "Missing consumer"
      let deps ← IO.ofExcept (result.getObjValAs? (Array Json) "dependencies")
      let counts ← IO.ofExcept (result.getObjVal? "counts")
      unless deps.size == 2 && (counts.getObjValAs? Nat "omittedCompletedAncestors").toOption == some 0 do
        throw <| IO.userError s!"Expected both accounts in {args} with rendered={rendered}, got {deps}"
      for (key, standing) in #[(primary, "unassessed"), (alternative, "waiting")] do
        unless deps.any (fun dep =>
            let account := if full then (dep.getObjVal? "realization").toOption.getD .null else dep
            let identity := if full then account.getObjVal? "key" else dep.getObjVal? "realization"
            let address := if full then toJson key else toJson #[key.origin, key.format, key.role]
            identity.toOption == some address && (account.getObjValAs? String "standing").toOption == some standing &&
              (dep.getObjValAs? Bool "rendered").toOption.getD true == rendered) do
          throw <| IO.userError s!"Wrong standing or page membership for {key.role} in {deps}"

end BlueprintFrontierExcerpt
