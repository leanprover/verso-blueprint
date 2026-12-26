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
:::definition "WrongStale" (lean := "Value")
A node whose selected stale review was submitted by someone other than the expected reviewer.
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
    (`holds, ends ⟨`Judged, `Probe, `lean, `proof⟩ (code `Judged)),
    (`wrongStale, ends (prose `WrongStale) (code `WrongStale))]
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
      { key := claim openTwin, required := #[reviewOf openTwin], interpretation := "They agree." },
      { key := claim `wrongStale, required := #[reviewOf `wrongStale], interpretation := "Stale by another reviewer." }]
    requirements := #[
      { key := reviewOf `approved, expected := .review `fidelity `Alice },
      { key := reviewOf `pending, expected := .review `fidelity `Bob },
      { key := reviewOf `across, expected := .review `fidelity `Dana },
      { key := reviewOf finishedTwin, expected := .review `fidelity `Alice },
      { key := reviewOf openTwin, expected := .review `fidelity `Alice },
      { key := second, expected := .review `fidelity `Erin },
      { key := reviewOf `wrongStale, expected := .review `fidelity `Dana }] }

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
                   observation := { criterion := `fidelity, reviewer := `Dana, outcome := .passed } },
                 { id := `oldWrong, requirement := reviewOf `wrongStale, binding := "recorded for other content"
                   observation := { criterion := `fidelity, reviewer := `Zoe, outcome := .passed } }]
    reviewSelections := #[{ requirement := reviewOf `approved, judgment := some `approval },
      { requirement := reviewOf finishedTwin, judgment := some `twin },
      { requirement := reviewOf `across, judgment := some `old },
      { requirement := reviewOf `wrongStale, judgment := some `oldWrong }] }

run_cmd liftTermElabM do
  let .ok snapshot ← Assessment.run | throwError "Could not assess the document"
  let (_, frontier, _) := snapshot.completionWithFrontier
  let index := RealizationDisplay.Index.ofRecords frontier.toRecords
  let titles (label : Name) := (index.cardLinks label).map (·.title)
  let htmlOf (label : Name) :=
    ({ items := index.cardLinks label, card := "card" } : CardLinks.CardList).render.render

  -- A policy that only asks for code is not a link. One that asks for a review is.
  -- Open links sort before unassessed links.
  for label in [`Plain, `Context] do
    ensure (!(index.linkedByNode.getD label #[]).isEmpty) s!"The fixture needs a relation to leave out of {label}"
  ensure ((titles `Plain).isEmpty && (htmlOf `Plain).isEmpty) s!"Unexpected links: {titles `Plain}"
  let judged := index.cardLinks `Judged
  ensure (judged.map (fun l => (l.title, l.standing, l.reviewers)) ==
      #[("Formalization (Lean statement)", .awaitingReview, #["Carol"]),
        ("Correspondence holds (Lean proof → Lean statement)", .unassessed, #[])])
    s!"Expected the policy's review first, and roles for ends in one language: {repr judged}"

  -- Ordering is open -> unassessed -> complete. A link shows on each node it is about, and on no other.
  let linked := index.cardLinks `Linked
  ensure (linked.map (·.title) ==
      #["Correspondence across: Linked → Other",
        "Correspondence pending (Verso → Lean)",
        "Correspondence bare (Verso → Lean)",
        "Correspondence approved (Verso → Lean)"])
    s!"Expected open -> unassessed -> complete order: {repr linked}"
  ensure (titles `Other == #["Correspondence across: Linked → Other"]) s!"Wrong links: {titles `Other}"
  ensure ((titles `Context).isEmpty) s!"A context end is not about the link: {titles `Context}"

  -- An old review and a missing one are different: only the old one is out of date.
  let across := index.cardLinks `Other
  ensure (across.map (fun l => (l.standing, l.reviewers)) == #[(.reviewOutOfDate, #["Dana"])])
    s!"Only Dana's review is out of date: {repr across}"

  -- A stale review recorded by Zoe on a contract expecting Dana must attribute to Zoe, not Dana.
  let wrongStale := index.cardLinks `WrongStale
  ensure (wrongStale.map (fun l => (l.standing, l.reviewers, l.claims.map (·.reviewers))) ==
      #[(.reviewOutOfDate, #["Zoe"], #[#["Zoe"]])])
    s!"Stale review must be attributed to observed reviewer Zoe: {repr wrongStale}"
  ensure ((htmlOf `WrongStale).contains "review by Zoe is out of date" &&
      !(htmlOf `WrongStale).contains "Dana")
    s!"Wrong reviewer in stale HTML: {htmlOf `WrongStale}"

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

  -- Each link gives its state with accessible glyphs, space-separated from its title,
  -- and opens only when it claims something.
  let html := htmlOf `Linked
  for text in [
      "class=\"bp_card_link_symbol\" aria-hidden=\"true\">✓</span> reviewed by Alice",
      "class=\"bp_card_link_symbol\" aria-hidden=\"true\">◐</span> awaits review by Bob",
      "</span> <span class=\"bp_card_link_standing",
      "tabindex=\"-1\"",
      "The prose says what the code says.",
      "They agree when x &lt; 3 &amp; y &gt; 4.", "Both use natural numbers."] do
    ensure (html.contains text) s!"Missing {text}: {html}"
  -- A single-claim link whose claim matches its link standing/reviewers must not duplicate standing.
  ensure ((html.splitOn "reviewed by Alice").length == 2)
    s!"Single matching claim must not repeat standing: {html}"
  -- Quotation marks belong to attributes only.
  let visible := (html.splitOn "<").map fun piece => "".intercalate ((piece.splitOn ">").drop 1)
  ensure (visible.all (!·.contains "\"")) s!"Stray quotation marks: {visible}"
  ensure ((html.splitOn "<details").length == 4) s!"Only the three links with a claim open: {html}"
  for link in linked do
    ensure ((html.splitOn s!"id=\"card--link-{link.address}\"").length == 2) s!"Missing address: {html}"

-- Focused regressions for edge cases in `Index.cardLinks`, `Index.openItems`, and `CardLinks.render`:
-- 1. Stated vs. unstated policy title collision stays identical between cardLinks and openItems.
-- 2. Blocked-but-locally-complete review is not blamed in `awaitingReview`; non-review standings omit reviewers.
-- 3. Multi-claim links retain per-claim reviewers; a 1-claim link whose claim standing differs from
--    the link standing renders the claim standing; plural stale reviews use plural wording.
run_cmd liftTermElabM do
  let n : Name := `EdgeNode
  let srcA : RealizationKey := ⟨n, `ProjA, `verso, `statement⟩
  let tgtA : RealizationKey := ⟨n, `ProjA, `lean, `statement⟩
  let srcB : RealizationKey := ⟨n, `ProjB, `verso, `statement⟩
  let tgtB : RealizationKey := ⟨n, `ProjB, `lean, `statement⟩
  let obA : Policies.Obligation := { kind := .formalization, source := srcA, target := tgtA.base, slot := .statement }
  let obB : Policies.Obligation := { kind := .formalization, source := srcB, target := tgtB.base, slot := .statement }
  let reqA : RequirementKey := .policyReview obA.key `fidelity `Carol
  let blockerReq : RequirementKey := .named (.realization tgtA) `proof
  let multiKey : TranslationKey := .authored `ProjA `multi
  let c1 : ClaimKey := ⟨multiKey, `first⟩
  let c2 : ClaimKey := ⟨multiKey, `second⟩
  let rAlice : RequirementKey := .named (.claim c1) `rAlice
  let rBob : RequirementKey := .named (.claim c2) `rBob
  let mismatchKey : TranslationKey := .authored `ProjA `mismatch
  let cm : ClaimKey := ⟨mismatchKey, `only⟩
  let rClaimOk : RequirementKey := .named (.claim cm) `ok
  let rLinkOpen : RequirementKey := .named (.translation mismatchKey) `extra
  let staleKey : TranslationKey := .authored `ProjA `stalePair
  let rStale1 : RequirementKey := .named (.translation staleKey) `s1
  let rStale2 : RequirementKey := .named (.translation staleKey) `s2
  let staleEvidence (reviewer : String) : Frontier.EvidenceRow := {
    kind := "review", outcome := "passed", reviewer, current := false,
    selected := true, mismatch := Realizations.DiagnosticCode.staleContent }
  -- Three relations whose `[ProjA]` disambiguation would collide with a literal base title `Other [ProjA]`.
  let colDst : RealizationKey := ⟨`Other, `ProjA, `verso, `statement⟩
  let colLitDst : RealizationKey := ⟨Name.mkSimple "Other [ProjA]", `ProjC, `verso, `statement⟩
  let colKeyA : TranslationKey := .authored `ProjA `col
  let colKeyB : TranslationKey := .authored `ProjB `col
  let colKeyC : TranslationKey := .authored `ProjC `col
  let records : Frontier.Records := {
    realizations := #[
      { key := srcA, project := "ProjA", standing := .unassessed },
      { key := tgtA, project := "ProjA", standing := .unfinished, required := #[blockerReq] },
      { key := srcB, project := "ProjB", standing := .unassessed },
      { key := tgtB, project := "ProjB", planned := true, standing := .missing },
      { key := colDst, project := "ProjA", standing := .unassessed },
      { key := colLitDst, project := "ProjC", standing := .unassessed }]
    requirements := #[
      { key := blockerReq, prerequisites := #[], status := .pending, localStatus := .pending, contract := .proofTarget },
      { key := reqA, prerequisites := #[], status := .pending, localStatus := .pending,
        contract := .review "fidelity" "Carol" },
      -- Alice approved locally (`localStatus := .complete`), blocked only on `blockerReq`.
      { key := rAlice, prerequisites := #[blockerReq], status := .blocked, localStatus := .complete,
        blockedBy := #[blockerReq], contract := .review "fidelity" "Alice" },
      { key := rBob, prerequisites := #[], status := .pending, localStatus := .pending,
        contract := .review "fidelity" "Bob" },
      { key := rClaimOk, prerequisites := #[], status := .complete, localStatus := .complete,
        contract := .review "fidelity" "Alice" },
      { key := rLinkOpen, prerequisites := #[], status := .pending, localStatus := .pending,
        contract := .review "fidelity" "Erin" },
      { key := rStale1, prerequisites := #[], status := .pending, localStatus := .pending,
        contract := .review "fidelity" "Fay", evidence := #[staleEvidence "Fay"] },
      { key := rStale2, prerequisites := #[], status := .pending, localStatus := .pending,
        contract := .review "fidelity" "Gus", evidence := #[staleEvidence "Gus"] }]
    relations := #[
      { spec := .policy obA #[`statement],
        standing := .awaitingReview, required := #[reqA],
        correspondenceResult := some { status := .pending } },
      -- Unstated planned formalization policy with the same base title in ProjB.
      { spec := .policy obB #[`statement],
        standing := .missing,
        coverageResult := some { status := .blocked } },
      -- Multi-claim link: claim 1 is locally complete (blocked on prereq), claim 2 awaits Bob.
      { spec := .authored `ProjA `multi .correspondence #[⟨srcA, .semantic⟩] #[⟨tgtA, .semantic⟩] none,
        standing := .awaitingReview,
        claims := #[
          { name := `first, interpretation := "First claim.", standing := .waiting, required := #[rAlice] },
          { name := `second, interpretation := "Second claim.", standing := .awaitingReview, required := #[rBob] }] },
      -- Single-claim link whose claim is complete (Alice), while a link-level review awaits Erin.
      { spec := .authored `ProjA `mismatch .correspondence #[⟨srcA, .semantic⟩] #[⟨tgtA, .semantic⟩] none,
        standing := .awaitingReview, required := #[rLinkOpen],
        claims := #[{ name := `only, interpretation := "Claim already reviewed.", standing := .complete, required := #[rClaimOk] }] },
      -- Two stale reviews -> plural wording; assumptions-only claim preserved without `<p></p>`.
      { spec := .authored `ProjA `stalePair .correspondence #[⟨srcA, .semantic⟩] #[⟨tgtA, .semantic⟩] none,
        standing := .reviewOutOfDate, required := #[rStale1, rStale2],
        claims := #[{ name := `assumpOnly, interpretation := "", assumptions := #["Only an assumption."],
                      standing := .reviewOutOfDate, required := #[rStale1, rStale2] }] },
      -- Suffix-collision test: `colKeyA` & `colKeyB` share base title while `colKeyC`'s base title is literally `... [ProjA]`.
      { spec := .authored `ProjA `col .correspondence #[⟨srcA, .semantic⟩] #[⟨colDst, .semantic⟩] none,
        standing := .awaitingReview, required := #[rBob] },
      { spec := .authored `ProjB `col .correspondence #[⟨srcB, .semantic⟩] #[⟨colDst, .semantic⟩] none,
        standing := .awaitingReview, required := #[rBob] },
      { spec := .authored `ProjC `col .correspondence #[⟨srcA, .semantic⟩] #[⟨colLitDst, .semantic⟩] none,
        standing := .awaitingReview, required := #[rBob] }]
  }
  let index := RealizationDisplay.Index.ofRecords records
  let cards := index.cardLinks n
  let openItems := index.openItems #[
    { request := .correspondence obA.key, result := { status := .pending }, relation? := records.relations[0]? },
    { request := .coverage obB.key, result := { status := .blocked }, relation? := records.relations[1]? },
    { request := .correspondence colKeyA, result := { status := .pending }, relation? := records.relations[5]? },
    { request := .correspondence colKeyB, result := { status := .pending }, relation? := records.relations[6]? },
    { request := .correspondence colKeyC, result := { status := .pending }, relation? := records.relations[7]? }] n
  -- 1. Stated + unstated policy title disambiguation agrees between cardLinks and openItems.
  let statedCard? := cards.find? (·.address == RealizationDisplay.linkAddress obA.key)
  let statedWork? := openItems.find? (·.request == .correspondence obA.key)
  let unstatedWork? := openItems.find? (·.request == .coverage obB.key)
  ensure (statedCard?.map (·.title) == some "Formalization (Lean statement) [ProjA]" &&
      statedWork?.map (·.title) == some "Formalization (Lean statement) [ProjA]" &&
      unstatedWork?.map (·.title) == some "Formalization (Lean statement) [ProjB]")
    s!"Stated/unstated policy titles must match open work: card={repr statedCard?}, work={repr statedWork?}"
  -- 2. Suffixed titles cannot collide with another row's base title; cards and open work stay unique and identical.
  let colCardTitles := #[colKeyA, colKeyB, colKeyC].filterMap fun k =>
    (cards.find? (·.address == RealizationDisplay.linkAddress k)).map (·.title)
  let colWorkTitles := #[colKeyA, colKeyB, colKeyC].filterMap fun k =>
    (openItems.find? (·.request == .correspondence k)).map (·.title)
  ensure (colCardTitles.size == 3 && colCardTitles.toList.eraseDups.length == 3 && colCardTitles == colWorkTitles)
    s!"Colliding suffixed titles must stay unique and agree with open work: cards={repr colCardTitles}, work={repr colWorkTitles}"
  -- 3. Blocked-but-locally-complete Alice is NOT blamed in awaitingReview; waiting claim stores no reviewers.
  let some multi := cards.find? (·.address == RealizationDisplay.linkAddress multiKey)
    | throwError "Missing multi-claim link"
  ensure (multi.reviewers == #["Bob"]) s!"Alice already approved locally; expected only Bob: {repr multi}"
  ensure (multi.claims.map (fun c => (c.standing, c.reviewers)) ==
      #[(.waiting, #[]), (.awaitingReview, #["Bob"])])
    s!"Per-claim reviewers must match claim standings: {repr multi.claims}"
  -- 4. Single-claim mismatch renders its own standing; assumptions-only claim emits no `<p></p>`; plural stale wording.
  let html := ({ items := cards, card := "edge" } : CardLinks.CardList).render.render
  ensure (!html.contains "<p></p>") s!"Assumptions-only claim must not emit empty paragraph: {html}"
  for text in [
      "Claim already reviewed.",
      "reviewed by Alice",
      "awaits review by Erin",
      "Only an assumption.",
      "reviews by Fay, Gus are out of date"] do
    ensure (html.contains text) s!"Missing expected HTML fragment '{text}': {html}"

end BlueprintCardLinks
