/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint
import VersoBlueprint.Realizations.Authoring
import VersoBlueprint.Realizations.Completion
import VersoBlueprint.Informal.CardLinks

/-! Which links a node's card has, and what each says. -/

open Lean Elab Command Term Informal Verso Genre Manual
open Informal.Realizations Informal.Translations Informal.Validation

namespace BlueprintCardLinks

set_option doc.verso true
set_option verso.blueprint.project "Probe"
-- Definitions only need Lean code. A theorem's statement also needs a review.
set_option verso.blueprint.policies "[{\"kind\":\"formalization\",\"sourceOrigin\":\"Probe\",\"sourceFormat\":\"verso\",\"targetOrigin\":\"Probe\",\"targetFormat\":\"lean\",\"nodeKinds\":[\"definition\"]},{\"kind\":\"formalization\",\"sourceOrigin\":\"Probe\",\"sourceFormat\":\"verso\",\"targetOrigin\":\"Probe\",\"targetFormat\":\"lean\",\"nodeKinds\":[\"theorem\"],\"requireReview\":[\"fidelity\",\"Carol\"]}]"

private def ensure (condition : Bool) (message : String) : TermElabM Unit := do
  unless condition do throwError message

def Value : Nat := 10
theorem holds : Value = 10 := rfl

#docs (Manual) book "Links" :=
:::::::
:::definition "Plain" (lean := "Value")
Its policy only asks for Lean code.
:::
:::theorem "Judged" (lean := "holds")
Its policy asks for a review too.
:::
:::definition "Linked" (lean := "Value")
A node with links of its own.
:::
:::definition "Other"
A node at the other end of one of them.
:::
:::definition "Twins" (lean := "Value")
Two of its links have names that read the same.
:::
:::definition "Context"
A node that only gives a review its content.
:::
:::::::

private def prose (node : Name) : RealizationKey := ⟨node, `Probe, `verso, `statement⟩
private def code (node : Name) : RealizationKey := ⟨node, `Probe, `lean, `statement⟩
private def link (name : Name) : TranslationKey := .authored `Probe name
private def claim (name : Name) : ClaimKey := ⟨link name, `same⟩
private def reviewOf (name : Name) : RequirementKey := .named (.claim (claim name)) `faithful
-- These names differ, but both read "twin.link".
private def finishedTwin : Name := `twin.link
private def openTwin : Name := .mkSimple "twin.link"
private def second : RequirementKey := .named (.claim (claim `across)) `second

run_cmd liftCoreM do
  Authoring.configureProject `Probe
  let ends (source target : RealizationKey) (context : Array Endpoint := #[]) :=
    (#[(⟨source, .semantic⟩ : Endpoint)] ++ context, #[(⟨target, .semantic⟩ : Endpoint)])
  let links := #[(`bare, ends (prose `Linked) (code `Linked)),
    (`approved, ends (prose `Linked) (code `Linked)),
    (`pending, ends (prose `Linked) (code `Linked) #[⟨prose `Context, .context⟩]),
    (`across, ends (prose `Linked) (prose `Other)),
    (finishedTwin, ends (prose `Twins) (code `Twins)),
    (openTwin, ends (prose `Twins) (code `Twins)),
    (`holds, ends ⟨`Judged, `Probe, `lean, `proof⟩ (code `Judged))]
  Authoring.stage `links {
    translations := links.map fun (name, source, target) =>
      { key := link name, kind := .correspondence, source, target }
    claims := #[
      { key := claim `approved, required := #[reviewOf `approved]
        interpretation := "The prose says what the code says." },
      { key := claim `pending, required := #[reviewOf `pending]
        interpretation := "They agree when x < 3 & y > 4."
        assumptions := #["Both use natural numbers."] },
      { key := claim `across, required := #[reviewOf `across, second]
        interpretation := "One generalizes the other." },
      { key := claim finishedTwin, required := #[reviewOf finishedTwin], interpretation := "They agree." },
      { key := claim openTwin, required := #[reviewOf openTwin], interpretation := "They agree." }]
    requirements := #[
      { key := reviewOf `approved, expected := .review `fidelity `Alice },
      { key := reviewOf `pending, expected := .review `fidelity `Bob },
      { key := reviewOf `across, expected := .review `fidelity `Dana },
      { key := reviewOf finishedTwin, expected := .review `fidelity `Alice },
      { key := reviewOf openTwin, expected := .review `fidelity `Alice },
      { key := second, expected := .review `fidelity `Erin }] }

run_cmd liftTermElabM do
  let .ok snapshot ← Assessment.run | throwError "No review subjects"
  let some binding := snapshot.registry.bindingFor (reviewOf `approved) | throwError "Missing binding"
  let some twinBinding := snapshot.registry.bindingFor (reviewOf finishedTwin) | throwError "Missing binding"
  liftM (m := TermElabM) (α := Unit) <| Authoring.stage `judgments {
    reviews := #[{ id := `approval, requirement := reviewOf `approved, binding
                   observation := { criterion := `fidelity, reviewer := `Alice, outcome := .passed } },
                 { id := `twin, requirement := reviewOf finishedTwin, binding := twinBinding
                   observation := { criterion := `fidelity, reviewer := `Alice, outcome := .passed } },
                 { id := `old, requirement := reviewOf `across, binding := "recorded for other content"
                   observation := { criterion := `fidelity, reviewer := `Dana, outcome := .passed } }]
    reviewSelections := #[{ requirement := reviewOf `approved, judgment := some `approval },
      { requirement := reviewOf finishedTwin, judgment := some `twin },
      { requirement := reviewOf `across, judgment := some `old }] }

run_cmd liftTermElabM do
  let .ok snapshot ← Assessment.run | throwError "Could not assess the document"
  let (_, frontier, _) := snapshot.completionWithFrontier
  let index := RealizationDisplay.Index.ofRecords frontier.toRecords
  let titles (label : Name) := (index.cardLinks label).map (·.title)
  let htmlOf (label : Name) :=
    ({ items := index.cardLinks label, card := "card" } : CardLinks.CardList).render.render

  -- A policy that only asks for code is not a link. One that asks for a review is.
  for label in [`Plain, `Context] do
    ensure (!(index.linkedByNode.getD label #[]).isEmpty) s!"The fixture needs a relation to leave out of {label}"
  ensure ((titles `Plain).isEmpty && (htmlOf `Plain).isEmpty) s!"Unexpected links: {titles `Plain}"
  let judged := index.cardLinks `Judged
  ensure (judged.map (fun l => (l.title, l.standing, l.reviewers)) ==
      #[("Correspondence holds (Lean proof → Lean statement)", .unassessed, #[]),
        ("Formalization (Lean statement)", .awaitingReview, #["Carol"])])
    s!"Expected the policy's review, and roles for ends in one language: {repr judged}"

  -- Unfinished links come first. A link shows on each node it is about, and on no other.
  let linked := index.cardLinks `Linked
  ensure (linked.size == 4 && linked.back?.map (·.title) == some "Correspondence approved (Verso → Lean)")
    s!"Expected four links, the finished one last: {repr linked}"
  ensure (titles `Other == #["Correspondence across: Linked → Other"]) s!"Wrong links: {titles `Other}"
  ensure ((titles `Context).isEmpty) s!"A context end is not about the link: {titles `Context}"

  -- An old review and a missing one are different: only the old one is out of date.
  let across := index.cardLinks `Other
  ensure (across.map (fun l => (l.standing, l.reviewers)) == #[(.reviewOutOfDate, #["Dana"])])
    s!"Only Dana's review is out of date: {repr across}"

  -- The list of open work names each of them the same way.
  let workOf (label : Name) :=
    (index.openItems ((Assessment.Completion.outstandingByNode frontier).getD label #[]) label).map (·.title)
  let work := workOf `Linked
  ensure (work.contains "Correspondence pending (Verso → Lean)" &&
      !work.contains "Correspondence approved (Verso → Lean)")
    s!"The two lists disagree: {work}"

  -- That holds too when only one of two links that read the same is still open.
  let twins := index.cardLinks `Twins
  let expected (name : Name) := s!"Correspondence twin.link (Verso → Lean) [{RealizationDisplay.linkAddress (link name)}]"
  ensure (twins.map (fun l => (l.title, l.standing)) ==
      #[(expected openTwin, .awaitingReview), (expected finishedTwin, .complete)])
    s!"Links that read the same must be told apart: {repr twins}"
  ensure (workOf `Twins == #[expected openTwin]) s!"The two lists disagree: {workOf `Twins}"

  -- Each link gives its state, and opens only when it claims something.
  let html := htmlOf `Linked
  for text in ["✓ reviewed by Alice", "◐ awaits review by Bob", "The prose says what the code says.",
      "They agree when x &lt; 3 &amp; y &gt; 4.", "Both use natural numbers."] do
    ensure (html.contains text) s!"Missing {text}: {html}"
  -- Quotation marks belong to attributes only.
  let visible := (html.splitOn "<").map fun piece => "".intercalate ((piece.splitOn ">").drop 1)
  ensure (visible.all (!·.contains "\"")) s!"Stray quotation marks: {visible}"
  ensure ((html.splitOn "<details").length == 4) s!"Only the three links with a claim open: {html}"
  for link in linked do
    ensure ((html.splitOn s!"id=\"card--link-{link.address}\"").length == 2) s!"Missing address: {html}"

end BlueprintCardLinks
