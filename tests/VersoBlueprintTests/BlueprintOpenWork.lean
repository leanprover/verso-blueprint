/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint
import VersoBlueprint.Realizations.Authoring
import VersoBlueprint.Realizations.Completion
import VersoBlueprint.Informal.OpenWork

/-! What a card's list of open work says: where its words come from, and that no two
requests on it read the same. -/

open Lean Elab Command Term Informal Verso Genre Manual
open Informal.Realizations Informal.Translations Informal.Validation
open Assessment.Completion

namespace BlueprintOpenWork

set_option doc.verso true
set_option verso.blueprint.project "Probe"
set_option verso.blueprint.standardPolicy false

private def ensure (condition : Bool) (message : String) : TermElabM Unit := do
  unless condition do throwError message

def Value : Nat := 10

#docs (Manual) book "Open work" :=
:::::::
:::definition "A" (lean := "Value")
A node in prose and Lean.
:::
:::definition "Noted" (lean := "Value")
A node whose translation was reviewed.
:::
:::definition "Domain"
A node that corresponds to two others.
:::
:::definition "First"
One of them.
:::
:::definition "Second"
The other.
:::
:::definition "First, Second"
Both in one node.
:::
:::::::

def Requested : Prop := True
def NaturalZero : Prop := (0 : Nat) = 0

@[blueprint "admitted"]
theorem admitted : False := by sorry

@[blueprint "integer"]
theorem integer : (0 : Int) = 0 := rfl

@[blueprint "unfinished"]
def unfinished : Nat := sorry

@[blueprint "unproved"]
theorem unproved : True := sorry

theorem lemma₀ : True := sorry

@[blueprint "both"]
theorem both : Requested := (fun (_ : True) => (sorry : Requested)) lemma₀

private def ends (node : Name) : RealizationKey × RealizationKey :=
  (⟨node, `Probe, `verso, `statement⟩, ⟨node, `Probe, `lean, `statement⟩)
private def reviewOf (key : TranslationKey) := RequirementKey.named (.translation key) `faithful
private def stageLinks (id node : Name) (keys : Array TranslationKey) : CoreM Unit :=
  Authoring.stage id {
    translations := keys.map fun key => {
      key, kind := .correspondence
      source := #[⟨(ends node).1, .semantic⟩], target := #[⟨(ends node).2, .semantic⟩]
      required := #[reviewOf key] }
    requirements := keys.map fun key => { key := reviewOf key, expected := .review `fidelity `Alice } }

private def rejected : TranslationKey := .authored `Probe `rejected
private def outdated : TranslationKey := .authored `Probe `outdated

run_cmd liftCoreM do
  Authoring.configureProject `Probe
  Authoring.expectNative `admittedProof `admitted ``Requested
  Authoring.expectNative `integerProof `integer ``NaturalZero
  -- Three names that end in "B", and one name that two projects use.
  stageLinks `similar `A #[.authored `Probe `AB, .authored `Probe `B, .authored `Probe `A.B,
    .authored `Probe `port, .authored `Other `port, .authored `Probe `A]
  stageLinks `reviewed `Noted #[rejected, outdated]
  let point (node : Name) : Endpoint := ⟨(ends node).1, .semantic⟩
  let pairs := #[(TranslationKey.authored `Probe `pair, #[`First, `Second]),
    (.authored `Other `pair, #[.mkSimple "First, Second"])]
  Authoring.stage `pairs {
    translations := pairs.map fun (key, targets) => {
      key, kind := .correspondence, source := #[point `Domain], target := targets.map point
      required := #[reviewOf key] }
    requirements := pairs.map fun (key, _) => { key := reviewOf key, expected := .review `fidelity `Alice } }

-- A reviewer can write anything, also what a checker would report.
private def note : String :=
  (Json.mkObj [("verdict", "wrong-proposition"), ("expected", "True"), ("actual", "False")]).compress

run_cmd liftTermElabM do
  let .ok snapshot ← Assessment.run | throwError "No review subjects"
  let some binding := snapshot.registry.bindingFor (reviewOf rejected) | throwError "Missing binding"
  let judgments : Array ReviewJudgment := #[(rejected, binding), (outdated, "recorded for other content")].map
    fun (key, binding) => {
      id := if key == rejected then `rejection else `oldRejection
      requirement := reviewOf key, binding
      observation := { criterion := `fidelity, reviewer := `Alice, outcome := .failed, explanation := note } }
  liftM (m := TermElabM) (α := Unit) <| Authoring.stage `judgments {
    reviews := judgments
    reviewSelections := judgments.map fun r => { requirement := r.requirement, judgment := some r.id } }

private def rowsOf (snapshot : Assessment.Snapshot) (label : Name) :
    Array RealizationDisplay.OpenItem × String :=
  let (_, frontier, _) := snapshot.completionWithFrontier
  let rows := (RealizationDisplay.Index.ofRecords frontier.toRecords).openItems
    ((outstandingByNode frontier).getD label #[]) label
  (rows, (OpenWork.renderRows rows).render)

-- The reasons on a card once `edit` has changed what its requirements report.
private def reasonsAfter (snapshot : Assessment.Snapshot) (label : Name)
    (edit : Array Frontier.Issue → Array Frontier.Issue) : Array String :=
  let (_, frontier, _) := snapshot.completionWithFrontier
  let records := frontier.toRecords
  let records := { records with
    requirements := records.requirements.map fun row => { row with issues := edit row.issues } }
  let rows := (RealizationDisplay.Index.ofRecords records).openItems
    ((outstandingByNode frontier).getD label #[]) label
  rows.flatMap fun row => row.reasons.map (·.message)

run_cmd liftTermElabM do
  let .ok snapshot ← Assessment.run | throwError "Could not assess the document"
  -- A review never reads as a Lean result, whatever its note says. The note is on the evidence.
  let (reviews, html) := rowsOf snapshot `Noted
  ensure (reviews.size == 2 && reviews.all fun row => !row.reasons.isEmpty &&
      row.reasons.all fun reason => reason.expected.isEmpty && reason.actual.isEmpty)
    s!"A reviewer's note was read as a checker's report: {repr reviews}"
  ensure (html.contains "The selected review did not accept it." &&
      html.contains "The selected review was recorded for other content.")
    s!"The card must say what became of each review: {html}"
  ensure (!html.contains "Requested" && !html.contains "Declared" && !html.contains "verdict")
    s!"The card repeats a reviewer's note: {html}"
  for (key, code) in #[(rejected, DiagnosticCode.reviewNotAccepted), (outdated, DiagnosticCode.staleContent)] do
    let result := snapshot.registry.resultForRequirement (reviewOf key)
    ensure (result.diagnostics.map (·.code) == #[code] && result.diagnostics.all (!·.message.contains "verdict"))
      s!"A diagnostic must not repeat the note: {repr result}"
  let (_, frontier, _) := snapshot.completionWithFrontier
  let evidence := (frontier.requirements.filter (·.key.subject == .translation rejected)).flatMap (·.evidence)
  ensure (evidence.map (·.note) == #[note]) s!"The evidence must keep the note: {repr evidence}"

  -- The card says what is declared, not that it is proved.
  let (admitted, html) := rowsOf snapshot `admitted
  let mismatch := admitted.flatMap (·.reasons) |>.filter (!·.actual.isEmpty)
  ensure (!mismatch.isEmpty && mismatch.all fun reason => reason.expected == "True" && reason.actual == "False")
    s!"Expected both types: {repr admitted}"
  ensure (html.contains "Declared type: <code>False</code>" && !html.contains "Proved")
    s!"An admitted theorem must not read as proved: {html}"

  -- Two types that print alike are printed in more detail.
  let (integer, _) := rowsOf snapshot `integer
  let mismatch := integer.flatMap (·.reasons) |>.filter (!·.actual.isEmpty)
  ensure (!mismatch.isEmpty && mismatch.all fun reason => reason.expected != reason.actual)
    s!"Different types must look different: {repr integer}"

  -- Only a theorem's body is a proof.
  for (label, place) in #[(`unfinished, "its body"), (`unproved, "its proof"),
      (`both, "its proof, and through a dependency in its proof")] do
    let (rows, _) := rowsOf snapshot label
    ensure (rows.any (·.reasons.any (·.message == s!"Lean found sorry in {place}.")))
      s!"Expected sorry in {place}: {repr rows}"

  -- A checker can know of a hole without knowing where it is, or whose.
  let sorryOf (entries : String) := reasonsAfter snapshot `unproved (·.map fun issue =>
    match issue.message.splitOn "\"knownSorry\":[" with
    | [before, after] =>
      let rest := "]".intercalate ((after.splitOn "]").drop 1)
      { issue with message := s!"{before}\"knownSorry\":[{entries}]{rest}" }
    | _ => issue)
  for (entries, expected) in [
      ("{\"location\":\"proof\",\"origin\":\"direct\"}", "Lean found sorry in its proof."),
      ("{\"location\":\"proof\",\"origin\":\"unknown\"}",
        "Lean found sorry in its proof, directly or through a dependency."),
      ("{\"location\":\"unknown\",\"origin\":\"unknown\"}",
        "Lean found sorry in an unknown place, directly or through a dependency."),
      ("", "Lean found sorry in an unknown place, directly or through a dependency.")] do
    let found := sorryOf entries
    ensure (!found.isEmpty && found.all (· == expected)) s!"Expected {expected} for [{entries}]: {found}"

  -- What a checker could not verify is a reason of its own, next to any other.
  let found := reasonsAfter snapshot `unproved fun issues => if issues.isEmpty then issues else
    issues.push { code := DiagnosticCode.validationUnavailable
                  message := s!"{undischargedMessage} \{\"verdict\":\"unverified\"}" }
  ensure (found.contains "Lean found sorry in its proof." && found.contains "Lean could not verify all of it.")
    s!"The card lost a checker's report: {found}"
  let found := reasonsAfter snapshot `unproved fun issues => if issues.isEmpty then issues else
    issues ++ #[{ code := DiagnosticCode.validationUnavailable, message := undischargedMessage },
      { code := DiagnosticCode.unfinishedPrerequisite, message := "An umbrella" },
      { code := DiagnosticCode.objectUnavailable, message := "An umbrella" }]
  ensure (!found.isEmpty && found.all (· == "Lean found sorry in its proof."))
    s!"What only follows from another reason must not be listed: {found}"

  -- Requests share a line, on which each has its own name.
  let (links, html) := rowsOf snapshot `A
  let titles := links.map (·.title)
  ensure (titles.toList.eraseDups.length == links.size && links.size == 6)
    s!"Requests on one card read the same: {titles}"
  for title in ["Correspondence AB (Verso → Lean)", "Correspondence B (Verso → Lean)",
      "Correspondence A.B (Verso → Lean)", "Correspondence (Verso → Lean)",
      "Correspondence port (Verso → Lean) [Probe]", "Correspondence port (Verso → Lean) [Other]"] do
    ensure (titles.contains title) s!"Missing {title}: {titles}"
  ensure ((html.splitOn "<li").length == 2) s!"One reason needs one line: {html}"

  -- Two links with the same visible ends read the same on a card and in the summary's
  -- list, though they concern different nodes. Both lists tell them apart.
  let (_, frontier, _) := snapshot.completionWithFrontier
  let (onCard, _) := rowsOf snapshot `Domain
  let onSummary := (OpenWork.withoutCard (.initialize {}) frontier).filter (·.title.contains "pair")
  for rows in [onCard, onSummary] do
    ensure ((rows.map (·.nodeCaption)).all (· == "Domain, First, Second") && rows.size == 2)
      s!"Expected two links that read the same: {repr rows}"
    ensure ((rows.map (·.title)).qsort (· < ·) ==
        #["Correspondence pair: Domain → First, Second [Other]", "Correspondence pair: Domain → First, Second [Probe]"])
      s!"The two links read the same: {rows.map (·.title)}"

end BlueprintOpenWork
