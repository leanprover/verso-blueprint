/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprintTests.BlueprintAssessmentSnapshot.Owner
import VersoBlueprint.Realizations.Authoring
import VersoBlueprint.Realizations.Assessment
import VersoBlueprint.Informal.RealizationDisplay
import VersoBlueprint.Informal.RealizationDocuments.Store

/-! The display projection of the assessment snapshot fixture: one node with
Lean and Verso realizations, proves links, and a correspondence whose claim needs
a review. The review below is a MOCK judgment made for different content. -/

open Lean Elab Command Term Informal

namespace BlueprintRealizationDisplay

open BlueprintAssessmentSnapshot

private def ensure (condition : Bool) (message : String) : TermElabM Unit :=
  unless condition do throwError message

private def captureNode : TermElabM RealizationDisplay.Node := do
  let .ok snapshot ← Realizations.Assessment.run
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
      leanProof.standing == .complete &&
      leanProof.declarations == #["BlueprintAssessmentSnapshot.witness"])
    s!"Unexpected Lean proof: {repr leanProof}"
  ensure (node.realizations.all fun r => r.language != "verso" || r.standing == .unassessed)
    "Unreviewed prose must stay unassessed"
  let native ← linkNamed node "nativeProof"
  ensure (native.kind == "proves" && native.standing == .complete &&
      native.source.all (sameAddress · "lean.proof") &&
      native.target.all (sameAddress · "lean.statement"))
    s!"Unexpected native proves link: {repr native}"
  let correspondence ← linkNamed node "proseCorrespondence"
  ensure (correspondence.kind == "correspondence" && correspondence.standing == .awaitingReview &&
      correspondence.source.all (sameAddress · "verso.statement") &&
      correspondence.claims.size == 1 &&
      correspondence.claims.all fun claim => claim.standing == .awaitingReview)
    s!"Unexpected correspondence before review: {repr correspondence}"
  -- Lean first; prose is a view because a link touches it.
  ensure (node.views.map (·.language) == #["lean", "verso"])
    s!"Unexpected views: {repr node.views}"
  let some leanView := node.views[0]? | throwError "Missing Lean view"
  ensure (leanView.standing == .complete && leanView.role == "" &&
      leanView.realizations == #["lean.proof", "lean.statement"])
    s!"Unexpected Lean view: {repr leanView}"
  let some proseView := node.views[1]? | throwError "Missing prose view"
  ensure (proseView.standing == .unassessed && proseView.role == "")
    s!"Agreeing realizations name no role: {repr proseView}"
  -- Nothing checks prose, and the correspondence waits for Alice's review.
  let explanations := node.explanations
  ensure (explanations.all fun e => e.kind != "realization" || e.subject.startsWith "verso." && e.note == "no-requirements")
    s!"Only unchecked prose is unfinished among the realizations: {repr explanations}"
  let some why := explanations.find? (·.link == "proseCorrespondence") | throwError "Missing link explanation"
  ensure (why.standing == .awaitingReview && correspondence.address == why.subject && why.blocking.map (·.name) == #["aliceReview"] &&
      why.blocking.all (·.reasons.any (·.code == "no-current-review")) &&
      why.start == why.blocking[0]?.map (·.ref))
    s!"The correspondence starts at its missing review: {repr why}"
  let stored := toJson node
  ensure (stored.getObjVal? "views").toOption.isNone "Language views must not be stored"
  let .ok decoded := fromJson? (α := RealizationDisplay.Node) stored | throwError "Invalid node row"
  ensure (decoded == node && decoded.views == node.views)
    "The reader must recover the same views from the node's realizations and links"

/-- Views are offered only beyond Lean code and text, and name the least finished realization. -/
private def realization (slug language role : String) (standing : Validation.Standing) :
    RealizationDisplay.Realization :=
  { key := ⟨`n, `P, language.toName, role.toName⟩, slug, language, role, standing, project := "P" }

run_cmd liftTermElabM do
  let lean := #[realization "lean.statement" "lean" "statement" .complete,
    realization "lean.proof" "lean" "proof" .unfinished]
  let prose := #[realization "verso.statement" "verso" "statement" .unassessed]
  ensure ({ realizations := lean ++ prose } : RealizationDisplay.Node).views.isEmpty
    "Lean code and unlinked prose offer no views"
  let rocq := #[realization "rocq.statement" "rocq" "statement" .complete,
    realization "rocq.proof" "rocq" "proof" .waiting]
  let views := ({ realizations := prose ++ rocq ++ lean } : RealizationDisplay.Node).views
  ensure (views.map (·.language) == #["lean", "rocq"])
    s!"Lean comes first and unlinked prose is no view: {repr views}"
  ensure (views.map (fun v => (v.standing, v.role)) == #[(.unfinished, "proof"), (.waiting, "proof")])
    s!"A view names its least finished realization: {repr views}"

  let stale := realization "rocq.implementation" "rocq" "implementation" .reviewOutOfDate
  let worse := ({ realizations := rocq.push stale } : RealizationDisplay.Node).views
  ensure (worse.any fun v => v.standing == .reviewOutOfDate && v.role == "implementation")
    "View aggregation uses the registry's standing order"

-- A checked co-source vouches for opposite-side semantic peers on the same node.
run_cmd liftTermElabM do
  let leanCtx : Realizations.Context := { project := `proj, system := some `lean }
  let versoCtx : Realizations.Context := { project := `proj, system := none }
  let rocqCtx : Realizations.Context := { project := `proj, system := some `rocq }
  let leanDoc : Realizations.DocumentKey := { context := leanCtx, path := "Co.lean" }
  let versoDoc : Realizations.DocumentKey := { context := versoCtx, path := "Co.md" }
  let rocqDoc : Realizations.DocumentKey := { context := rocqCtx, path := "Co.v" }
  let leanKey : Realizations.RealizationKey := ⟨`co_node, `proj, `lean, `statement⟩
  let versoKey : Realizations.RealizationKey := ⟨`co_node, `proj, `verso, `statement⟩
  let rocqKey : Realizations.RealizationKey := ⟨`co_node, `proj, `rocq, `statement⟩
  let leanReq : Realizations.RequirementKey := .named (.realization leanKey) `check1
  let relKey : Realizations.TranslationKey := .authored `proj `co_corr
  let claimKey : Realizations.ClaimKey := ⟨relKey, `corr⟩
  let revReq : Realizations.RequirementKey := .named (.claim claimKey) `rev1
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
    ensure (dispRocq.checkedThrough == #[RealizationDisplay.linkAddress relKey] && dispRocq.standing == .linked &&
      dispVerso.checkedThrough.isEmpty && dispVerso.standing == .unassessed &&
      reg.linkedWitnessesFor rocqKey == #[relKey] && (reg.linkedWitnessesFor versoKey).isEmpty)
      s!"Only opposite-side target is checkedThrough: rocq={repr dispRocq.checkedThrough} verso={repr dispVerso.checkedThrough}"
    ensure ((dispNode.views.find? (·.language == "rocq")).any (fun view =>
        view.standing == .linked && view.through == #[RealizationDisplay.linkAddress relKey]) &&
        (dispNode.views.find? (·.language == "verso")).all (·.standing != .linked))
      s!"Display views must match opposite-side linked rule: {repr dispNode.views}"
    ensure (dispNode.explanations.any (·.subject == dispVerso.slug) &&
        !dispNode.explanations.any (·.subject == dispRocq.slug))
      s!"Unchecked co-source must keep its explanation while linked opposite target is explained away: {repr dispNode.explanations}"
    ensure (reg.standingFor (.realization rocqKey) == .linked &&
        reg.standingFor (.realization versoKey) == .unassessed)
      "Registry standing must agree with display projection on co-source vs opposite target"

  -- Another project can give its link the same name. Only the address tells them apart.
  let extraKey := Realizations.TranslationKey.authored `second `co_corr
  let extraReview : Realizations.RequirementKey := .named (.translation extraKey) `rev1
  let twoLinks : Translations.Input := { fullCo with
    translations := fullCo.translations.push (contrib `extraLink {
      key := extraKey, source := #[leanKey], target := #[rocqKey], required := #[extraReview] })
    requirements := fullCo.requirements.push (contrib `extraReview {
      key := extraReview, expected := .review `corr `Alice, coverage := .dependencyClosure })
    reviewSelections := fullCo.reviewSelections.push (contrib `extraSelection {
      requirement := extraReview, judgment := some `extraApproval }) }
  let .ok twoBase := Translations.admit twoLinks | throwError "Two-correspondence fixture rejected"
  let some extraBinding := twoBase.bindingFor extraReview | throwError "Missing second witness binding"
  let .ok two := Translations.admit { twoLinks with evidence := twoLinks.evidence.push (contrib `extraEvidence {
    id := `extraApproval, requirement := extraReview, binding := extraBinding
    observation := .review { criterion := `corr, reviewer := `Alice, outcome := .passed, coverage := .dependencyClosure } }) }
    | throwError "Second witness approval rejected"
  let addresses (keys : Array Realizations.TranslationKey) := keys.map RealizationDisplay.linkAddress
  for (reg, witnesses, waiting) in #[(baseReg, #[], #[relKey]), (twoBase, #[relKey], #[extraKey]),
      (two, #[relKey, extraKey], #[])] do
    let node := (RealizationDisplay.Index.build reg).node `co_node
    let some row := node.realizations.find? (·.key == rocqKey) | throwError "Missing linked row"
    let some view := node.views.find? (·.language == "rocq") | throwError "Missing linked view"
    ensure (reg.linkedWitnessesFor rocqKey == witnesses && row.checkedThrough == addresses witnesses &&
        view.through == addresses witnesses)
      s!"Expected the witnesses {repr witnesses}: {repr row.checkedThrough}, {repr view.through}"
    ensure (row.checkedThrough.all fun address => node.links.any fun link =>
        link.address == address && link.name == "co_corr" && witnesses.contains link.key)
      "Each witness must resolve to one of the node's links, which has its name"
    let open_ := node.explanations.filter (·.kind == "link")
    ensure (open_.map (·.subject) == addresses waiting && open_.all (·.link == "co_corr"))
      s!"An explanation must identify the link that is still open: {repr open_}"

  let rocqReq : Realizations.RequirementKey := .named (.realization rocqKey) `pendingTarget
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
  ensure (mixedLink.standing == .waiting && mixedLink.correspondenceResult == some .complete &&
      mixedVerso.standing == .linked && mixedVerso.checkedThrough == #[RealizationDisplay.linkAddress relKey] &&
      mixedReg.linkedWitnessesFor versoKey == #[relKey])
    "A complete correspondence with one checked target can witness prose while coverage waits"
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
  let slugLeanReq : Realizations.RequirementKey := .named (.realization slugLeanKey) `check1
  let slugRelKey : Realizations.TranslationKey := .authored `proj `slug_corr
  let slugClaimKey : Realizations.ClaimKey := ⟨slugRelKey, `corr⟩
  let slugRevReq : Realizations.RequirementKey := .named (.claim slugClaimKey) `rev1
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
    ensure (linkedRow.checkedThrough == #[RealizationDisplay.linkAddress slugRelKey] && primeRow.checkedThrough.isEmpty)
      s!"Only exact linked key gets checkedThrough: linked={repr linkedRow} prime={repr primeRow}"
    ensure (dispNode.explanations.any (·.subject == primeRow.slug) &&
        !dispNode.explanations.any (·.subject == linkedRow.slug))
      s!"Unrelated statement'2 row must keep its explanation: {repr dispNode.explanations}"
    ensure (reg.standingFor (.realization ed2Key) == .linked &&
        reg.standingFor (.realization primeKey) == .unassessed)
      "Registry standing must agree on linked edition vs unrelated statement'2"

-- A manifest names the chunk files. No store may read a name that leads elsewhere.
run_cmd liftTermElabM <| IO.FS.withTempDir fun dataDir => do
  for store in VersoBlueprint.chunkStores do
    IO.FS.createDirAll (dataDir / store.directory)
    let name := store.chunkName 0 "1f"
    IO.FS.writeFile (dataDir / store.directory / name) "{}"
    ensure ((← store.readFile dataDir name) == "{}") s!"The {store.directory} store must read its own chunk"
    IO.FS.writeFile (dataDir / "outside.json") "{}"
    for other in ["../outside.json", (dataDir / "outside.json").toString, "outside.json", ""] do
      let refused ← try discard <| store.readFile dataDir other; pure false
        catch ex => pure <| (← ex.toMessageData.toString).contains "invalid chunk name"
      ensure refused s!"The {store.directory} store read {other}"

/-- Own failing evidence comes first; a cycle is marked on each member; chains are
followed through prerequisites to where they end. -/
private def ref (subject name : String) (node := "n") : RealizationDisplay.RequirementRef :=
  { key := .named (.realization ⟨node.toName, `P, `lean, `proof⟩) name.toName,
    node, kind := "realization", subject, name }

private def requirement (r : RealizationDisplay.RequirementRef) (status localStatus : Validation.Status)
    (waitsOn : Array RealizationDisplay.RequirementRef := #[]) (inCycle := false) :
    RealizationDisplay.Requirement :=
  { ref := r, name := r.name, kind := "check", status, localStatus, waitsOn, inCycle }

run_cmd liftTermElabM do
  let waiting := requirement (ref "lean.proof" "waits") .blocked .complete #[ref "lean.proof" "dep" "m"]
  let cyclic := requirement (ref "lean.proof" "a") .blocked .complete #[ref "lean.proof" "b"] (inCycle := true)
  let failing := requirement (ref "lean.proof" "own") .pending .pending
  let elsewhere := requirement (ref "lean.proof" "dep" "m") .pending .pending
  let proof : RealizationDisplay.Realization :=
    { realization "lean.proof" "lean" "proof" .unfinished with requirements := #[waiting, cyclic, failing] }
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
  ensure (correspondence.standing == .reviewOutOfDate &&
      correspondence.claims.all fun claim => claim.standing == .reviewOutOfDate)
    s!"An approval for other content must show as out of date: {repr correspondence}"
  let native ← linkNamed node "nativeProof"
  ensure (native.standing == .complete) "A link without reviews is never out of date"
  -- The review stays inspectable: who, what they decided, their note, and why it
  -- no longer counts, with a reason in words rather than the note again.
  let review := correspondence.claims.flatMap (·.requirements) |>.filter (·.name == "aliceReview")
  ensure (review.size == 1 && review.all fun r =>
      r.reviewOutOfDate && r.evidence.size == 1 && r.evidence.all (fun e =>
        e.kind == "review" && e.reviewer == "AliceMock" && e.outcome == "passed" && e.selected &&
        !e.current && e.mismatch == "stale-content" && e.note == "MOCK test judgment; not a human review") &&
      r.reasons.all (fun reason => reason.code == "stale-content" && (reason.message.splitOn "MOCK").length == 1))
    s!"Unexpected stale review evidence: {repr review}"
  -- A claim's requirement names its link by the link's address, and by its name for display.
  ensure (review.all fun r => r.ref.kind == "claim" && r.ref.subject == correspondence.address &&
      r.ref.link == correspondence.name && correspondence.address == RealizationDisplay.linkAddress correspondence.key &&
      native.address != correspondence.address)
    s!"A claim's requirement must address its link by the link's key: {repr (review.map (·.ref))}"
  -- Two projects can name a link alike on one node; their addresses differ.
  ensure (RealizationDisplay.linkAddress (.authored `P `formalization) !=
      RealizationDisplay.linkAddress (.authored `Q `formalization))
    "Links named alike in two projects need distinct addresses"
  -- An address is a short hex prefix, fit for a URL, and the site's links pass the
  -- uniqueness check every manifest gets.
  ensure (correspondence.address.length == RealizationDisplay.linkAddressLength &&
      correspondence.address.all fun c => c.isDigit || ('a' ≤ c && c ≤ 'f'))
    s!"A link address must be {RealizationDisplay.linkAddressLength} lowercase hex digits: {correspondence.address}"
  -- Native evidence lists the axioms the checked proof relies on.
  let some leanProof := node.realizations.find? (·.slug == "lean.proof") | throwError "Missing lean.proof"
  ensure (leanProof.requirements.any fun r => r.evidence.any fun e => e.kind == "check" && e.outcome == "passed")
    s!"Native checks record their evidence: {repr leanProof.requirements}"

-- Missing or planned policy targets need a selected check or a claim to appear on a card.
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
    .policy ⟨.formalization, versoKey, leanKey.base, .statement⟩
  let policy : Realizations.TranslationPolicy := {
    kind := .formalization, sourceOrigin := `P, sourceFormat := `verso
    targetOrigin := `P, targetFormat := `lean }
  let expand (input : Translations.Input) (rule := policy) : TermElabM Translations.Registry := do
    let .ok expanded := Realizations.Policies.expand input #[rule] {}
      | throwError "Policy expansion failed"
    ensure expanded.diagnostics.isEmpty s!"Unexpected quarantine: {repr expanded.diagnostics}"
    let .ok registry := Translations.admit expanded.input | throwError "Policy fixture rejected"
    ensure (registry.translation? polKey).isSome "Expected a generated statement obligation"
    return registry
  let links (registry : Translations.Registry) :=
    ((RealizationDisplay.Index.build registry).node `pol_node).links
  let baseInput : Translations.Input := {
    nodes := #[c `n { label := `pol_node, title := "Policy display node", kind := .definition }]
    documents := #[c `d { key := versoDoc, format := `verso, text := "Prose" }]
    realizations := #[c `rv { key := versoKey, context := proseCtx, body := .materialized #[] #[versoDoc] }] }
  ensure (links (← expand baseInput)).isEmpty "A missing target alone must not create a card link"
  let planned ← expand { baseInput with
    realizations := baseInput.realizations.push (c `plan { key := leanKey, context := leanCtx, body := .planned }) }
  ensure (links planned).isEmpty "A planned target alone must not create a card link"
  -- A claim belongs to the relation even when it selects no checks.
  let claimed ← expand { baseInput with
    claims := #[c `claim { key := ⟨polKey, `faithful⟩, interpretation := "Same statement" }] }
  let #[link] := links claimed | throwError "A requirement-free claim must keep its link"
  ensure (link.key == polKey && link.claims.map (·.name) == #["faithful"] &&
      link.requirements.isEmpty && link.claims.all (·.requirements.isEmpty))
    "The claim must survive without adding a requirement"
  -- Mentioning a subject does not make a check part of its selected contract.
  let audit : Realizations.RequirementKey := .named (.translation polKey) `audit
  let audited ← expand { baseInput with
    requirements := #[c `audit { key := audit, expected := .review `faithful `Alice }] }
  ensure ((audited.requirement? audit).isSome && (links audited).isEmpty)
    "An optional check must remain available without creating a card link"
  let selected ← expand baseInput { policy with requireReview := some (`faithful, `Alice) }
  let #[review] := links selected | throwError "A selected review must keep its link"
  ensure (review.requirements.map (·.ref.key) == #[Realizations.Policies.reviewKey polKey `faithful `Alice])
    "The policy link must carry its selected review"
  let metInput : Translations.Input := { baseInput with
    objects := #[c `o { key := leanObj, resolution := .resolved }]
    realizations := baseInput.realizations.push (c `rl {
      key := leanKey, context := leanCtx
      body := .materialized #[{ object := leanObj, projection := .statement }] #[] }) }
  let #[met] := links (← expand metInput) | throwError "Missing materialized policy link"
  ensure (met.key == polKey && met.name == "formalization (statement)")
    "A materialized policy link must retain its key and readable name"

namespace DocumentSelections

open Realizations Translations Validation
private def add (id : Name) (value : α) : Contribution α := ⟨{ id, moduleName := `Probe }, value⟩
private def ctx := Context.prose `Library
private def key : RealizationKey := ⟨`X, `Edition, `markdown, `statement⟩
private def review : RequirementKey := .named (.realization key) `audit
private def first : DocumentKey := ⟨ctx, "private-root/left/notes.md#first"⟩
private def second : DocumentKey := ⟨ctx, "private-root/left/notes.md#second"⟩
private def third : DocumentKey := ⟨ctx, "private-root/right/notes.md#first"⟩

private def sharedText := "∀ A, α\n"

private def input (keys : Array DocumentKey) (other : String) : Input := {
  nodes := #[add `node { label := key.node, title := "X" }]
  documents := #[add `a { key := first, format := `markdown, text := sharedText },
    add `b { key := second, format := `markdown, text := sharedText },
    add `c { key := third, format := `markdown, text := other }]
  realizations := #[add `account { key, context := ctx, body := .materialized #[] keys, required := #[review] }]
  requirements := #[add `rule { key := review, expected := .review `faithful `Alice }] }

/-- The texts a packed store holds, read back through its chunk codec. -/
private def storedTexts (payloads : Array RealizationDocuments.Payload) :
    TermElabM (Std.HashMap String String) := do
  let .ok (chunks, locators) := RealizationDocuments.pack payloads | throwError "Document store rejected"
  ensure (locators.map (·.recordKey) == (payloads.map (·.digest)).qsort (· < ·)) "Locators must follow digest order"
  let mut texts := {}
  for chunk in chunks do
    let .ok json := Json.parse chunk.json | throwError "Unreadable document chunk"
    let .ok decoded := RealizationDocuments.readChunk json | throwError "Undecodable document chunk"
    for (digest, text) in decoded.records do
      ensure (locators.any fun loc => loc.recordKey == digest && loc.chunkName == chunk.chunkName)
        "A locator must name the chunk holding its text"
      texts := texts.insert digest text
  return texts

private def project (keys : Array DocumentKey) (text := "other\n") :
    TermElabM (Option ContentBinding × Array RealizationDocuments.Selection × Array RealizationDocuments.Payload) := do
  let .ok registry := admit (input keys text) | throwError "Document fixture rejected"
  let (records, payloads) := Frontier.records registry {} {}
  let node := (RealizationDisplay.Index.ofRecords records).node `X
  let #[row] := node.realizations | throwError "Missing realization"
  let used := records.documentDigests
  let .ok (_, locators) := RealizationDocuments.pack payloads | throwError "Document store rejected"
  ensure (RealizationDocuments.validate locators used).isOk "Invalid document locators"
  ensure (RealizationDocuments.validate #[] used).toOption.isNone "Accepted a missing document"
  ensure (RealizationDocuments.validate (locators ++ locators) used).toOption.isNone "Accepted a duplicate locator"
  ensure (RealizationDocuments.pack (payloads.modify 0 fun p => { p with text := "wrong" })).toOption.isNone
    "Accepted a mismatched digest"
  let bodies ← storedTexts payloads
  ensure (!((toJson node).compress.contains "private-root")) "Leaked a private document path"
  ensure (row.documents.map (fun d => d.digest.bind (bodies[·]?)) ==
    keys.map (fun k => (registry.document? k).map (·.text))) "Selection order or contents changed"
  ensure (row.documents.all (·.name == "notes.md")) "Expected only the basename"
  return (registry.bindingFor review, row.documents, payloads)

run_cmd liftTermElabM do
  let (a, ordered, payloads) ← project #[first, second, third]
  let (b, reversed, _) ← project #[second, first, third]
  let (c, empty, _) ← project #[first, second, third] ""
  ensure (a.isSome && a != b && a != c) "Order and changed content must affect the review"
  ensure (payloads.size == 2 && ordered.size == 3 && ordered[0]!.digest == ordered[1]!.digest &&
    ordered[0]!.selection != ordered[1]!.selection && ordered[1]!.digest != ordered[2]!.digest)
    "Equal bytes share storage, distinct selections retain their identity"
  ensure (reversed == ordered.swapIfInBounds 0 1 && empty.map (·.selection) == ordered.map (·.selection) &&
    empty[2]!.digest != ordered[2]!.digest) "Selection identity depends on position or content"

-- Lean code renders separately, so equal bytes do not give it a payload. Every
-- Verso text keeps its own, so an authored alternative is never lost; equal bytes
-- share one payload.
run_cmd liftTermElabM do
  let verso : DocumentKey := ⟨ctx, "notes.verso"⟩
  let alternative : DocumentKey := ⟨ctx, "alternative.verso"⟩
  let native : DocumentKey := ⟨Context.forSystem `lean `Library, "Notes.lean"⟩
  let account (format : Name) (doc : DocumentKey) (role := key.role) : Realization :=
    { key := { key with format, role }, context := doc.context, body := .materialized #[] #[doc] }
  let base := input #[first] "other"
  let .ok registry := admit { base with
    documents := base.documents ++ #[
      add `proseDoc { key := verso, format := `verso, text := sharedText },
      add `alternativeDoc { key := alternative, format := `verso, text := "alternative\n" },
      -- The context determines native rendering, even with a generic text format.
      add `nativeDoc { key := native, format := `text, text := sharedText }]
    realizations := base.realizations ++ #[
      add `prose (account `verso verso), add `alternative (account `verso alternative (role := `proof)),
      add `native (account `lean native)] }
    | throwError "Separately rendered document fixture rejected"
  let (records, payloads) := Frontier.records registry {} {}
  let index := RealizationDisplay.Index.ofRecords records
  let keys := registry.realizations.map (·.key)
  ensure (records.realizations.map (·.key) == keys && keys == canonical keys)
    "Display records must keep the canonical key order from admission"
  let docs := (index.node key.node).realizations.flatMap (·.documents)
  let digestOf (name : String) := (docs.find? (·.name == name)).bind (·.digest)
  let bodies ← storedTexts payloads
  ensure (payloads.size == 2 && digestOf "notes.md" == digestOf "notes.verso" &&
    (digestOf "notes.md" >>= (bodies[·]?)) == some sharedText &&
    (digestOf "alternative.verso" >>= (bodies[·]?)) == some "alternative\n")
    "Verso documents keep their text, sharing equal bytes"
  ensure ((docs.find? (·.name == "Notes.lean")).any (·.digest.isNone))
    "Lean must retain its selection without referring to identical external text"

end DocumentSelections

/-! An authored Verso alternative staged through `Authoring.stage`, as a project
registers one, keeps its text on the site. Before the document store it had no
digest, like the block's own prose, so its text was lost. -/
namespace AuthoredVersoAlternative

open Realizations

private def alternativeProof : RealizationKey := ⟨label, `authoredAlternativeProse, `verso, `proof⟩
private def alternativeDocument : DocumentKey :=
  ⟨Context.prose project, "tests/fixtures/realizations/verso/AlternativeProof.verso"⟩

run_cmd liftTermElabM do
  liftM (m := TermElabM) (α := Unit) <| Realizations.Authoring.stage `authoredVersoAlternative {
    sources := #[⟨alternativeDocument, `verso⟩]
    realizations := #[{
      key := alternativeProof, context := alternativeDocument.context
      body := .materialized #[] #[alternativeDocument] }] }

run_cmd liftTermElabM do
  let .ok snapshot ← Realizations.Assessment.run | throwError "Capture rejected the fixture"
  let (records, payloads) := Frontier.records snapshot.registry {} {}
  let texts ← DocumentSelections.storedTexts payloads
  let node := (RealizationDisplay.Index.ofRecords records).node label
  let textOf (key : RealizationKey) : Option String := do
    let row ← node.realizations.find? (·.key == key)
    let doc ← row.documents[0]?
    texts[← doc.digest]?
  let expected ← IO.FS.readFile alternativeDocument.path
  ensure (textOf alternativeProof == some expected)
    s!"The authored Verso alternative must keep its exact text: {repr (textOf alternativeProof)}"
  -- The block's own proof keeps its text too, until the site knows which body it
  -- shows (ROADMAP: realization document payload).
  ensure ((textOf versoProof).any (!·.isEmpty))
    "The block's own Verso proof keeps its text in the store"

end AuthoredVersoAlternative

end BlueprintRealizationDisplay
