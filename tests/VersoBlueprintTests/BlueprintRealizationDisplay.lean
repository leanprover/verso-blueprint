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
  -- Lean first; prose is a view because a link touches it.
  ensure (node.views.map (·.language) == #["lean", "verso"])
    s!"Unexpected views: {repr node.views}"
  let some leanView := node.views[0]? | throwError "Missing Lean view"
  ensure (leanView.status == "complete" && leanView.role == "" &&
      leanView.realizations == #["lean.proof", "lean.statement"])
    s!"Unexpected Lean view: {repr leanView}"
  let some proseView := node.views[1]? | throwError "Missing prose view"
  ensure (proseView.status == "unassessed" && proseView.role == "")
    s!"Agreeing realizations name no role: {repr proseView}"
  -- Nothing checks prose, and the correspondence waits for Alice's review.
  let explanations := node.explanations
  ensure (explanations.all fun e => e.kind != "realization" || e.name.startsWith "verso." && e.note == "no-requirements")
    s!"Only unchecked prose is unfinished among the realizations: {repr explanations}"
  let some why := explanations.find? (·.name == "proseCorrespondence") | throwError "Missing link explanation"
  ensure (why.blocking.map (·.name) == #["aliceReview"] &&
      why.blocking.all (·.reasons.any (·.code == "no-current-review")) &&
      why.start == why.blocking[0]?.map (·.ref))
    s!"The correspondence starts at its missing review: {repr why}"

/-- Views are offered only beyond Lean code and text, and name the least finished realization. -/
private def realization (slug language role status : String) (localComplete := false) :
    RealizationDisplay.Realization :=
  { slug, language, role, status, localComplete, project := "P" }

run_cmd liftTermElabM do
  let lean := #[realization "lean.statement" "lean" "statement" "complete" true,
    realization "lean.proof" "lean" "proof" "pending"]
  let prose := #[realization "verso.statement" "verso" "statement" "unassessed"]
  ensure (RealizationDisplay.views (lean ++ prose) #[] "n").isEmpty
    "Lean code and unlinked prose offer no views"
  let rocq := #[realization "rocq.statement" "rocq" "statement" "complete" true,
    realization "rocq.proof" "rocq" "proof" "blocked" true]
  let views := RealizationDisplay.views (prose ++ rocq ++ lean) #[] "n"
  ensure (views.map (·.language) == #["lean", "rocq"])
    s!"Lean comes first and unlinked prose is no view: {repr views}"
  ensure (views.map (fun v => (v.status, v.role)) == #[("unfinished", "proof"), ("waiting", "proof")])
    s!"A view names its least finished realization: {repr views}"

-- Text nothing checks is checked through a complete link to checked content:
-- its view says so instead of "not assessed", and it has nothing to explain.
run_cmd liftTermElabM do
  let lean := realization "lean.statement" "lean" "statement" "complete" true
  let reader := realization "reader.statement" "reader" "statement" "unassessed"
  let link (status : String) : RealizationDisplay.Link :=
    { name := "readerCorrespondence", kind := "correspondence", status
      source := #[{ node := "n", slug := "reader.statement" }]
      target := #[{ node := "n", slug := "lean.statement" }] }
  let through (status : String) :=
    RealizationDisplay.checkedThrough #[lean, reader] #[link status] "n" reader
  ensure (through "complete" == #["readerCorrespondence"] && (through "pending").isEmpty)
    "Only a complete link to checked content vouches for unchecked text"
  let checked := { reader with checkedThrough := through "complete" }
  let views := RealizationDisplay.views #[lean, checked] #[link "complete"] "n"
  ensure (views.map (fun v => (v.language, v.status, v.through)) ==
      #[("lean", "complete", #[]), ("reader", "linked", #["readerCorrespondence"])])
    s!"A reader view checked through its link is linked: {repr views}"
  let node : RealizationDisplay.Node := { realizations := #[lean, checked], links := #[link "complete"] }
  ensure (node.explainRealization? checked).isNone
    "Text checked through its links has nothing to explain"
  -- Checked text of its own is never "linked".
  let ref : RealizationDisplay.RequirementRef :=
    { node := "n", kind := "realization", subject := "reader.statement", name := "check" }
  let own : RealizationDisplay.Requirement :=
    { ref, name := "check", kind := "check", status := "pending", localStatus := "pending" }
  let selfChecked := { reader with requirements := #[own] }
  ensure (RealizationDisplay.checkedThrough #[lean, selfChecked] #[link "complete"] "n" selfChecked).isEmpty
    "A realization with its own requirements answers for itself"
  -- Only a link that attests correspondence vouches, and only for its target endpoints.
  let formalization (contract : Bool) : RealizationDisplay.Link :=
    { link "complete" with kind := "formalization", hasCorrespondenceContract := contract }
  let vouches (l : RealizationDisplay.Link) :=
    !(RealizationDisplay.checkedThrough #[lean, reader] #[l] "n" reader).isEmpty
  ensure (!vouches (formalization false) && vouches (formalization true))
    "A coverage-only formalization does not vouch for the text it covers"
  let covered := { reader with
    checkedThrough := RealizationDisplay.checkedThrough #[lean, reader] #[formalization false] "n" reader }
  let coverage := RealizationDisplay.views #[lean, covered] #[formalization false] "n"
  ensure (coverage.all (·.status != "linked"))
    s!"Text covered only by a formalization is not linked: {repr coverage}"
  ensure (!vouches { link "complete" with kind := "proves" })
    "A proves link does not vouch for prose"
  let context : RealizationDisplay.Link :=
    { link "complete" with source := #[{ node := "n", slug := "reader.statement", role := "context" }] }
  ensure (!vouches context)
    "A context endpoint is not vouched for"

/-- Own failing evidence comes first; a cycle is marked on each member; chains are
followed through prerequisites to where they end. -/
private def ref (subject name : String) (node := "n") : RealizationDisplay.RequirementRef :=
  { node, kind := "realization", subject, name }

private def requirement (r : RealizationDisplay.RequirementRef) (status localStatus : String)
    (waitsOn : Array RealizationDisplay.RequirementRef := #[]) (inCycle := false) :
    RealizationDisplay.Requirement :=
  { ref := r, name := r.name, kind := "check", status, localStatus, waitsOn, inCycle }

run_cmd liftTermElabM do
  let waiting := requirement (ref "lean.proof" "waits") "blocked" "complete" #[ref "lean.proof" "dep" "m"]
  let cyclic := requirement (ref "lean.proof" "a") "blocked" "complete" #[ref "lean.proof" "b"] (inCycle := true)
  let failing := requirement (ref "lean.proof" "own") "pending" "pending"
  let elsewhere := requirement (ref "lean.proof" "dep" "m") "pending" "pending"
  let proof : RealizationDisplay.Realization :=
    { slug := "lean.proof", language := "lean", project := "P", role := "proof", status := "blocked",
      requirements := #[waiting, cyclic, failing] }
  let node : RealizationDisplay.Node := { realizations := #[proof], prerequisites := #[elsewhere] }
  let some why := node.explanations[0]? | throwError "Missing explanation"
  ensure (why.blocking.map (·.name) == #["own", "a", "waits"])
    s!"Own evidence, then cycles, then prerequisites: {repr why.blocking}"
  ensure (why.causes.map (·.ref.node) == #["m"] && why.start == some (ref "lean.proof" "own"))
    s!"Chains end elsewhere, but own failing evidence comes first: {repr why}"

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
  -- The review stays inspectable: who, what they decided, their note, and why it
  -- no longer counts, with a reason in words rather than the note again.
  let review := correspondence.claims.flatMap (·.requirements) |>.filter (·.name == "aliceReview")
  ensure (review.all fun r =>
      r.evidence.size == 1 && r.evidence.all (fun e =>
        e.kind == "review" && e.reviewer == "AliceMock" && e.outcome == "passed" && e.selected &&
        !e.current && e.mismatch == "stale-content" && e.note == "MOCK test judgment; not a human review") &&
      r.reasons.all (fun reason => reason.code == "stale-content" && (reason.message.splitOn "MOCK").length == 1))
    s!"Unexpected stale review evidence: {repr review}"
  -- Native evidence lists the axioms the checked proof relies on.
  let some leanProof := node.realizations.find? (·.slug == "lean.proof") | throwError "Missing lean.proof"
  ensure (leanProof.requirements.any fun r => r.evidence.any fun e => e.kind == "check" && e.outcome == "passed")
    s!"Native checks record their evidence: {repr leanProof.requirements}"

end BlueprintRealizationDisplay
