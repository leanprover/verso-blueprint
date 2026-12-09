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
    { name := "readerCorrespondence", kind := "correspondence", status, hasCorrespondenceContract := true
      correspondenceComplete := status == "complete"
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
    { link "complete" with
      kind := "formalization", hasCorrespondenceContract := contract, correspondenceComplete := contract }
  let vouches (l : RealizationDisplay.Link) :=
    !(RealizationDisplay.checkedThrough #[lean, reader] #[l] "n" reader).isEmpty
  ensure (!vouches (formalization false) && vouches (formalization true))
    "A coverage-only formalization does not vouch for the text it covers"
  let covered := { reader with
    checkedThrough := RealizationDisplay.checkedThrough #[lean, reader] #[formalization false] "n" reader }
  let coverage := RealizationDisplay.views #[lean, covered] #[formalization false] "n"
  ensure (coverage.all (·.status != "linked"))
    s!"Text covered only by a formalization is not linked: {repr coverage}"
  ensure (!vouches { link "complete" with kind := "proves", correspondenceComplete := false })
    "A proves link does not vouch for prose"
  let context : RealizationDisplay.Link :=
    { link "complete" with source := #[{ node := "n", slug := "reader.statement", role := .context }] }
  ensure (!vouches context)
    "A context endpoint is not vouched for"

  -- End-to-end registry check: a checked co-source vouches only for opposite-side
  -- semantic peers, never for an unchecked co-source on the same side (in either input order).
  let leanCtx : Realizations.Context := { project := `proj, system := some `lean }
  let versoCtx : Realizations.Context := { project := `proj, system := none }
  let rocqCtx : Realizations.Context := { project := `proj, system := some `rocq }
  let leanDoc : Realizations.DocumentKey := { context := leanCtx, path := "Co.lean" }
  let versoDoc : Realizations.DocumentKey := { context := versoCtx, path := "Co.md" }
  let rocqDoc : Realizations.DocumentKey := { context := rocqCtx, path := "Co.v" }
  let leanKey : Realizations.RealizationKey := ⟨`co_node, `proj, `lean, `statement⟩
  let versoKey : Realizations.RealizationKey := ⟨`co_node, `proj, `verso, `statement⟩
  let rocqKey : Realizations.RealizationKey := ⟨`co_node, `proj, `rocq, `statement⟩
  let leanReq : Realizations.RequirementKey := ⟨.realization leanKey, `check1⟩
  let relKey : Realizations.TranslationKey := ⟨`proj, `co_corr⟩
  let claimKey : Realizations.ClaimKey := ⟨relKey, `corr⟩
  let revReq : Realizations.RequirementKey := ⟨.claim claimKey, `rev1⟩
  let contrib {α : Type} (name : Name) (value : α) : Realizations.Contribution α :=
    { provenance := { id := name, moduleName := `BlueprintRealizationDisplay }, value }
  let baseCo : Translations.Input := {
    nodes := #[contrib `cn { label := `co_node, title := "Co-Source Node" }]
    documents := #[
      contrib `cd1 { key := leanDoc, format := `lean, text := "Lean stmt" },
      contrib `cd2 { key := versoDoc, format := `verso, text := "Verso stmt" },
      contrib `cd3 { key := rocqDoc, format := `rocq, text := "Rocq stmt" }]
    realizations := #[
      contrib `cr1 { key := leanKey, context := leanCtx, body := .materialized #[] #[leanDoc], required := #[leanReq] },
      contrib `cr2 { key := versoKey, context := versoCtx, body := .materialized #[] #[versoDoc] },
      contrib `cr3 { key := rocqKey, context := rocqCtx, body := .materialized #[] #[rocqDoc] }]
    translations := #[contrib `ct {
      key := relKey, kind := .correspondence
      source := #[⟨leanKey, .semantic⟩, ⟨versoKey, .semantic⟩]
      target := #[⟨rocqKey, .semantic⟩] }]
    claims := #[contrib `cc { key := claimKey, interpretation := "MOCK alignment", required := #[revReq] }]
    requirements := #[
      contrib `cq1 { key := leanReq, expected := .check `v1, coverage := .dependencyClosure },
      contrib `cq2 { key := revReq, expected := .review `corr `Alice, coverage := .dependencyClosure }]
    reviewSelections := #[contrib `cs { requirement := revReq, judgment := some `ceRev }] }
  let .ok baseReg := Translations.admit baseCo | throwError "Co-source base fixture rejected"
  let some bLean := baseReg.bindingFor leanReq | throwError "Missing lean binding"
  let some bRev := baseReg.bindingFor revReq | throwError "Missing review binding"
  let fullCo : Translations.Input := { baseCo with
    evidence := #[
      contrib `ceLean {
        id := `ceLean, requirement := leanReq, binding := bLean
        observation := .check { validator := `v1, outcome := .passed, coverage := .dependencyClosure } },
      contrib `ceRev {
        id := `ceRev, requirement := revReq, binding := bRev
        observation := .review { criterion := `corr, reviewer := `Alice, outcome := .passed, coverage := .dependencyClosure } }] }
  let revCo : Translations.Input := { fullCo with
    documents := fullCo.documents.reverse
    realizations := fullCo.realizations.reverse
    requirements := fullCo.requirements.reverse
    evidence := fullCo.evidence.reverse }
  for candidate in #[fullCo, revCo] do
    let .ok reg := Translations.admit candidate | throwError "Co-source fixture rejected"
    let dispNode := (RealizationDisplay.Index.build reg).node `co_node
    let some dispVerso := dispNode.realizations.find? (·.language == "verso") | throwError "Missing verso display row"
    let some dispRocq := dispNode.realizations.find? (·.language == "rocq") | throwError "Missing rocq display row"
    ensure (dispRocq.checkedThrough == #["co_corr"] && dispVerso.checkedThrough.isEmpty)
      s!"Only opposite-side target is checkedThrough: rocq={repr dispRocq.checkedThrough} verso={repr dispVerso.checkedThrough}"
    ensure ((dispNode.views.find? (·.language == "rocq")).any (·.status == "linked") &&
        (dispNode.views.find? (·.language == "verso")).all (·.status != "linked"))
      s!"Display views must match opposite-side linked rule: {repr dispNode.views}"
    ensure (dispNode.explanations.any (·.name == dispVerso.slug) &&
        !dispNode.explanations.any (·.name == dispRocq.slug))
      s!"Unchecked co-source must keep its explanation while linked opposite target is explained away: {repr dispNode.explanations}"
    ensure (reg.standingFor (.realization rocqKey) == .linked &&
        reg.standingFor (.realization versoKey) == .unassessed)
      "Registry standing must agree with display projection on co-source vs opposite target"

  let rocqReq : Realizations.RequirementKey := ⟨.realization rocqKey, `pendingTarget⟩
  let mixed : Translations.Input := { baseCo with
    realizations := baseCo.realizations.map fun record =>
      if record.value.key == rocqKey then { record with value.required := #[rocqReq] } else record
    translations := baseCo.translations.map fun record =>
      { record with value.kind := .formalization, value.source := #[versoKey], value.target := #[leanKey, rocqKey] }
    requirements := baseCo.requirements.push (contrib `pendingTarget {
      key := rocqReq, expected := .check `v1 }) }
  let .ok mixedBase := Translations.admit mixed | throwError "Mixed-target fixture rejected"
  let some mixedReview := mixedBase.bindingFor revReq | throwError "Missing mixed-target review binding"
  let .ok mixedReg := Translations.admit { mixed with evidence := fullCo.evidence.map fun record =>
    if record.value.requirement == revReq then { record with value.binding := mixedReview } else record }
    | throwError "Reviewed mixed-target fixture rejected"
  let mixedNode := (RealizationDisplay.Index.build mixedReg).node `co_node
  let mixedLink ← linkNamed mixedNode "co_corr"
  let some mixedVerso := mixedNode.realizations.find? (·.language == "verso") | throwError "Missing mixed-target prose"
  ensure (mixedLink.status == "pending" && mixedLink.correspondenceComplete &&
      mixedVerso.checkedThrough == #["co_corr"] &&
      RealizationDisplay.checkedThrough mixedNode.realizations mixedNode.links "co_node" mixedVerso ==
        mixedVerso.checkedThrough)
    "The public helper and indexed display must agree when only one target is checked and correspondence is complete"
  ensure ((fromJson? (α := RealizationDisplay.Link) (toJson mixedLink)).toOption == some mixedLink)
    "The link wire row must preserve correspondence completion independently of aggregate status"

  -- Slug collision regression: two `statement` editions plus an unrelated `statement'2`
  -- realization must get unique display slugs, and only the exact linked endpoint
  -- receives `checkedThrough` (the unrelated row keeps its explanation).
  let ed1Ctx : Realizations.Context := { project := `informal, system := none }
  let ed2Ctx : Realizations.Context := { project := `variant, system := none }
  let ed1Doc : Realizations.DocumentKey := { context := ed1Ctx, path := "Ed1.md" }
  let ed2Doc : Realizations.DocumentKey := { context := ed2Ctx, path := "Ed2.md" }
  let primeDoc : Realizations.DocumentKey := { context := ed1Ctx, path := "Prime.md" }
  let ed1Key : Realizations.RealizationKey := ⟨`slug_node, `informal, `verso, `statement⟩
  let ed2Key : Realizations.RealizationKey := ⟨`slug_node, `variant, `verso, `statement⟩
  let primeKey : Realizations.RealizationKey := ⟨`slug_node, `informal, `verso, `statement'2⟩
  let slugLeanKey : Realizations.RealizationKey := ⟨`slug_node, `proj, `lean, `proof⟩
  let slugLeanDoc : Realizations.DocumentKey := { context := leanCtx, path := "Slug.lean" }
  let slugLeanReq : Realizations.RequirementKey := ⟨.realization slugLeanKey, `check1⟩
  let slugRelKey : Realizations.TranslationKey := ⟨`proj, `slug_corr⟩
  let slugClaimKey : Realizations.ClaimKey := ⟨slugRelKey, `corr⟩
  let slugRevReq : Realizations.RequirementKey := ⟨.claim slugClaimKey, `rev1⟩
  let baseSlug : Translations.Input := {
    nodes := #[contrib `sn { label := `slug_node, title := "Slug Node" }]
    documents := #[
      contrib `sd1 { key := ed1Doc, format := `verso, text := "Edition 1" },
      contrib `sd2 { key := ed2Doc, format := `verso, text := "Edition 2" },
      contrib `sd3 { key := primeDoc, format := `verso, text := "Unrelated prime" },
      contrib `sd4 { key := slugLeanDoc, format := `lean, text := "Lean proof" }]
    realizations := #[
      contrib `sr1 { key := ed1Key, context := ed1Ctx, body := .materialized #[] #[ed1Doc] },
      contrib `sr2 { key := ed2Key, context := ed2Ctx, body := .materialized #[] #[ed2Doc] },
      contrib `sr3 { key := primeKey, context := ed1Ctx, body := .materialized #[] #[primeDoc] },
      contrib `sr4 { key := slugLeanKey, context := leanCtx, body := .materialized #[] #[slugLeanDoc], required := #[slugLeanReq] }]
    translations := #[contrib `st {
      key := slugRelKey, kind := .correspondence
      source := #[⟨ed2Key, .semantic⟩]
      target := #[⟨slugLeanKey, .semantic⟩] }]
    claims := #[contrib `sc { key := slugClaimKey, interpretation := "MOCK ed2 corr", required := #[slugRevReq] }]
    requirements := #[
      contrib `sq1 { key := slugLeanReq, expected := .check `v1, coverage := .dependencyClosure },
      contrib `sq2 { key := slugRevReq, expected := .review `corr `Alice, coverage := .dependencyClosure }]
    reviewSelections := #[contrib `ss { requirement := slugRevReq, judgment := some `seRev }] }
  let .ok baseSlugReg := Translations.admit baseSlug | throwError "Slug collision base fixture rejected"
  let some bSlugLean := baseSlugReg.bindingFor slugLeanReq | throwError "Missing slug lean binding"
  let some bSlugRev := baseSlugReg.bindingFor slugRevReq | throwError "Missing slug rev binding"
  let fullSlug : Translations.Input := { baseSlug with
    evidence := #[
      contrib `seLean {
        id := `seLean, requirement := slugLeanReq, binding := bSlugLean
        observation := .check { validator := `v1, outcome := .passed, coverage := .dependencyClosure } },
      contrib `seRev {
        id := `seRev, requirement := slugRevReq, binding := bSlugRev
        observation := .review { criterion := `corr, reviewer := `Alice, outcome := .passed, coverage := .dependencyClosure } }] }
  let revSlug : Translations.Input := { fullSlug with
    documents := fullSlug.documents.reverse
    realizations := fullSlug.realizations.reverse
    requirements := fullSlug.requirements.reverse
    evidence := fullSlug.evidence.reverse }
  for candidate in #[fullSlug, revSlug] do
    let .ok reg := Translations.admit candidate | throwError "Slug collision fixture rejected"
    let dispNode := (RealizationDisplay.Index.build reg).node `slug_node
    let allSlugs := dispNode.realizations.map (·.slug)
    ensure (allSlugs.toList.eraseDups.length == allSlugs.size)
      s!"All display slugs on a node must be unique: {repr allSlugs}"
    let some linkedRow := dispNode.realizations.find? (fun r => r.project == "variant" && r.role == "statement")
      | throwError "Missing variant statement row"
    let some primeRow := dispNode.realizations.find? (fun r => r.role == "statement'2")
      | throwError "Missing statement'2 row"
    ensure (linkedRow.checkedThrough == #["slug_corr"] && primeRow.checkedThrough.isEmpty)
      s!"Only exact linked key gets checkedThrough: linked={repr linkedRow} prime={repr primeRow}"
    ensure (dispNode.explanations.any (·.name == primeRow.slug) &&
        !dispNode.explanations.any (·.name == linkedRow.slug))
      s!"Unrelated statement'2 row must keep its explanation: {repr dispNode.explanations}"
    ensure (reg.standingFor (.realization ed2Key) == .linked &&
        reg.standingFor (.realization primeKey) == .unassessed)
      "Registry standing must agree on linked edition vs unrelated statement'2"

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

-- Unmet generated policy obligations do not leak as display links; met ones get readable names.
run_cmd liftTermElabM do
  let c {α : Type} (name : Name) (value : α) : Realizations.Contribution α :=
    { value, provenance := { id := name, moduleName := `policyDisplayTest } }
  let proseCtx : Realizations.Context := ⟨none, `P⟩
  let leanCtx : Realizations.Context := ⟨some `lean, `P⟩
  let versoKey : Realizations.RealizationKey := ⟨`pol_node, `P, `verso, `statement⟩
  let leanKey : Realizations.RealizationKey := ⟨`pol_node, `P, `lean, `statement⟩
  let versoDoc : Realizations.DocumentKey := ⟨proseCtx, "pol.verso"⟩
  let leanObj : Realizations.ObjectKey := ⟨leanCtx, "P.pol"⟩
  let polKey : Realizations.TranslationKey :=
    ⟨`P, Realizations.policyObligationNamespace ++ `kformalization_pol⟩
  let baseInput : Translations.Input := {
    nodes := #[c `n { label := `pol_node, title := "Policy display node" }]
    documents := #[c `d { key := versoDoc, format := `verso, text := "Prose" }]
    realizations := #[c `rv { key := versoKey, context := proseCtx, body := .materialized #[] #[versoDoc] }]
    translations := #[{
      value := {
        key := polKey, kind := .formalization
        source := #[⟨versoKey, .semantic⟩], target := #[⟨leanKey, .semantic⟩] }
      provenance := { id := `tr, moduleName := `policyDisplayTest, generated := true } }]
    vocab := ⟨#[⟨`P, `lean, #[`statement]⟩]⟩ }
  let .ok unmetReg := Translations.admit baseInput
    | throwError "Unmet policy fixture rejected: {repr (Translations.admit baseInput |>.map fun _ => ())}"
  let unmetDisplay := (RealizationDisplay.Index.build unmetReg).node `pol_node
  ensure unmetDisplay.links.isEmpty
    s!"Unmet generated policy obligation must not emit a display link: {repr unmetDisplay.links}"
  let metInput : Translations.Input := { baseInput with
    objects := #[c `o { key := leanObj, resolution := .resolved }]
    realizations := baseInput.realizations.push (c `rl {
      key := leanKey, context := leanCtx
      body := .materialized #[{ object := leanObj, projection := .statement }] #[] }) }
  let .ok metReg := Translations.admit metInput | throwError "Met policy fixture rejected"
  let metDisplay := (RealizationDisplay.Index.build metReg).node `pol_node
  ensure (metDisplay.links.size == 1 &&
      metDisplay.links[0]!.key == polKey &&
      metDisplay.links[0]!.name == "formalization (statement)")
    s!"Met generated policy obligation must emit a readable link preserving key: {repr metDisplay.links}"

end BlueprintRealizationDisplay
