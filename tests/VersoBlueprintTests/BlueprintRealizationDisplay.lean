/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprintTests.BlueprintAssessmentSnapshot.Owner
import VersoBlueprint.Realizations.Authoring
import VersoBlueprint.Realizations.Capture
import VersoBlueprint.Informal.RealizationDisplay

/-! The display projection of the assessment snapshot fixture: one node with
Lean and Verso realizations, proves links, and a correspondence whose claim needs
a review. The review below is a MOCK judgment made for different content. -/

open Lean Elab Command Term Informal

namespace BlueprintRealizationDisplay

open BlueprintAssessmentSnapshot

private def ensure (condition : Bool) (message : String) : TermElabM Unit :=
  unless condition do throwError message

private def captureNode : TermElabM RealizationDisplay.Node := do
  let .ok snapshot ← Realizations.Capture.capture
    | throwError "Capture rejected the fixture"
  return (RealizationDisplay.Index.build snapshot.registry).node label

private def linkNamed (node : RealizationDisplay.Node) (name : String) :
    TermElabM RealizationDisplay.Link := do
  let some link := node.links.find? (·.name == name) | throwError "Missing link {name}"
  return link

private def sameAddress (address : RealizationDisplay.Address) (slug : String) : Bool :=
  address.node == "assessment.statementProof" && address.slug == slug

run_cmd liftTermElabM do
  let node ← captureNode
  ensure (node.realizations.map (·.slug) ==
      #["lean.proof", "lean.statement", "verso.proof", "verso.statement"])
    s!"Unexpected slugs: {node.realizations.map (·.slug)}"
  let some leanProof := node.realizations.find? (·.slug == "lean.proof") | throwError "Missing lean.proof"
  ensure (leanProof.language == "lean" && leanProof.role == "proof" &&
      leanProof.status == "complete" && leanProof.localComplete &&
      leanProof.declarations == #["BlueprintAssessmentSnapshot.witness"])
    s!"Unexpected Lean proof: {repr leanProof}"
  ensure (node.realizations.all fun r => r.language != "verso" || r.status == "unassessed")
    "Unreviewed prose must stay unassessed"
  let native ← linkNamed node "nativeProof"
  ensure (native.kind == "proves" && native.status == "complete" &&
      native.source.all (sameAddress · "lean.proof") &&
      native.target.all (sameAddress · "lean.statement"))
    s!"Unexpected native proves link: {repr native}"
  let correspondence ← linkNamed node "proseCorrespondence"
  ensure (correspondence.kind == "correspondence" && correspondence.status == "pending" &&
      correspondence.source.all (sameAddress · "verso.statement") &&
      correspondence.claims.size == 1 &&
      correspondence.claims.all fun claim => claim.status == "pending" && !claim.reviewOutOfDate)
    s!"Unexpected correspondence before review: {repr correspondence}"

run_cmd liftCoreM <| Realizations.Authoring.configureProject project

-- A MOCK approval recorded for other content: the selected review is out of date.
run_cmd liftTermElabM do
  liftM (m := TermElabM) (α := Unit) <| Realizations.Authoring.stage `staleMockReview {
    reviews := #[{
      id := `staleMockReview, requirement := aliceReview
      binding := "vbp-binding-sha256-v3:0000"
      observation := {
        criterion := `mathematicalCorrespondence, reviewer := `AliceMock, outcome := .passed
        explanation := "MOCK test judgment; not a human review" } }]
    reviewSelections := #[{ requirement := aliceReview, judgment := some `staleMockReview }] }

run_cmd liftTermElabM do
  let node ← captureNode
  let correspondence ← linkNamed node "proseCorrespondence"
  ensure (correspondence.status != "complete" &&
      correspondence.claims.all fun claim => claim.reviewOutOfDate && claim.status != "complete")
    s!"An approval for other content must show as out of date: {repr correspondence}"
  let native ← linkNamed node "nativeProof"
  ensure (!native.reviewOutOfDate) "A link without reviews is never out of date"

end BlueprintRealizationDisplay
