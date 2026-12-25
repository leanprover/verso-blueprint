/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintSummaryLinks.Blockers

open Verso Informal
open Verso.VersoBlueprintTests.Blueprint.Support

/-- Exercise the two blockers before the triage examples add their own open work. -/
def checkBlockers (impls : Genre.Manual.ExtensionImpls) (doc : Doc.VersoDoc Genre.Manual)
    (model : RenderModel) : IO Unit := do
  let missing := Lean.Name.mkSimple "def:blocker.missing"
  unless (model.graph.nodes.find? (·.label == missing)).any (·.actionableStage.isNone) &&
      model.summary.missingLeanDecls.any (·.label == missing) &&
      model.summary.coverageSplit.readyToFormalize == 1 &&
      model.summary.coverageSplit.blockedOrIncomplete == 1 do
    throw <| IO.userError "A missing external declaration must be diagnosed and blocked in summary coverage"

  let out ← renderManualDocHtmlString impls doc (model := model)
  unless hasSubstr out "Current blockers (2)" &&
      hasSubstr out "Missing external Lean declaration:" &&
      hasSubstr out "Declaration with sorry:" &&
      !hasSubstr out "Incomplete details (" do
    throw <| IO.userError "Expected both missing declarations and sorry proofs in the blockers list"

  let renderProof (decl : Lean.Name) (status : Data.ProvedStatus) := do
    let summary := { model.summary with incompleteDetails := [{
      label := Lean.Name.mkSimple "def:blocker.sorry"
      kind := "theorem"
      decl
      isTheorem := true
      status
    }] }
    renderManualDocHtmlString impls doc (model := { model with summary })
  let hidden ← renderProof `Hidden.proof (.incomplete { knownSorry := #[{ location := .proof, origin := .unknown }] })
  unless hasSubstr hidden "Declaration with detected sorry:" &&
      hasSubstr hidden "sorry detected; in proof; refs: unknown" &&
      !hasSubstr hidden "Declaration depending on sorry:" do
    throw <| IO.userError "An unknown sorry origin was attributed to a dependency"

  let mixed ← renderProof `Mixed.proof (.incomplete { knownSorry := #[
    { location := .proof }, { location := .proof, origin := .dependency }] })
  unless hasSubstr mixed "Declaration with sorry:" &&
      hasSubstr mixed "contains sorry; in proof; refs: unknown" do
    throw <| IO.userError "A direct sorry was hidden by a dependency"

end Verso.VersoBlueprintTests.BlueprintSummaryLinks.Blockers
