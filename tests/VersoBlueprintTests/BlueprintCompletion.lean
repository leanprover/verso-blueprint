/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint
import VersoBlueprint.Realizations.Authoring
import VersoBlueprint.Realizations.Completion
import VersoBlueprint.Vbp
import VersoBlueprintTests.FrontierFixture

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

{blueprint_summary}
:::::::

open Informal.Realizations Informal.Translations Informal.Validation

private def contextKey : RealizationKey := ⟨`C, `Probe, `verso, `statement⟩
private def stmt (label : Name) : RealizationKey := ⟨label, `Probe, `lean, `statement⟩
private def link : TranslationKey := .authored `Probe `port
private def review : RequirementKey := .named (.translation link) `faithful

run_cmd liftCoreM do
  Authoring.configureProject `Probe
  Authoring.stage `translate {
    translations := #[{
      key := link, kind := .correspondence
      source := #[⟨stmt `A, .semantic⟩, ⟨contextKey, .context⟩]
      target := #[⟨stmt `B, .semantic⟩]
      required := #[review] }]
    requirements := #[{ key := review, expected := .review `fidelity `Alice }] }

open Assessment.Completion

private def outstanding (frontier : Frontier.Snapshot) : Array Outstanding :=
  Id.run <| foldOutstandingM frontier #[] fun rows row => pure (rows.push row)

-- Navigation and display data cannot answer a completion query.
#check_failure fun (work : Frontier.Work) => ({ toWork := work } : Frontier.Snapshot)
#check_failure fun (site : Frontier.Snapshot) => { site with relations := #[] }
#check_failure fun (s : Assessment.Snapshot) => outstanding s.frontier
#check_failure fun (s : Assessment.Snapshot) => outstanding (Frontier.records s.registry {} {}).1

-- An admitted registry cannot be paired with selections captured from a different one.
#check_failure fun (s : Assessment.Snapshot) (docs : RealizationDocuments.Capture) =>
  Frontier.records s.registry docs
#check_failure fun (s : Assessment.Snapshot) (docs : RealizationDocuments.Capture) =>
  s.frontier (documents := docs)

private def ensure (condition : Bool) (message : String) : TermElabM Unit :=
  unless condition do throwError message

/-- Unfinished items and saved outstanding rows, with their counting nodes,
sorted by request so duplicates remain visible. -/
private def openRequests (snapshot : Assessment.Snapshot) :
    TermElabM (Array (Request × Option Name) × Array (Request × Option Name)) := do
  let (_, frontier, _) := snapshot.completionWithFrontier
  let rows ← foldOutstandingM frontier #[] fun out (row : Outstanding) => pure (out.push (row.request, row.node?))
  let items := (snapshot.completionItems.filter (!·.result.complete)).map fun item => (item.request, item.node?)
  let sort (pairs : Array (Request × Option Name)) := pairs.qsort fun a b => compare a.1 b.1 == .lt
  return (sort items, sort rows)

/-- The cards' lists, by request, and what no card lists. Neither depends on a mark:
together they are every unfinished request, each counted once. -/
private def ensureReconciled (frontier : Frontier.Snapshot) (hasCard : Name → Bool) : TermElabM Unit := do
  let set (items : Array Outstanding) : Std.HashSet Request := .ofArray (items.map (·.request))
  let all := outstanding frontier
  let cards := (outstandingByNode frontier).toArray.filter (hasCard ·.1)
  for (label, items) in cards do
    ensure ((set items).size == items.size) s!"The card of {label} lists a request twice"
  let listed := set (cards.flatMap (·.2))
  let rest := set (outstandingWithoutCard frontier hasCard)
  ensure (listed.all (!rest.contains ·) && listed.size + rest.size == all.size &&
      all.all fun item => listed.contains item.request || rest.contains item.request)
    "The cards and the remainder must be exactly the unfinished requests"

-- One pending review, two checked statements and one contextual endpoint.
run_cmd liftTermElabM do
  let .ok snapshot ← Assessment.run | throwError "Could not assess the port"
  let registry := snapshot.registry
  let some binding := registry.bindingFor review | throwError "Unbound review"
  let index := snapshot.completionIndex
  ensure (index.progress.blueprint == ⟨2, 3⟩ && index.progress.nodes == ⟨2, 2⟩ &&
      index.progress.unassessedNodes == 1 && index.byNode[`C]? == some ⟨0, 0⟩)
    "A blueprint-only review must stay visible even when all assessed nodes are complete"
  let request := Request.correspondence link
  let (projected, frontier, _) := snapshot.completionWithFrontier
  let selected := outstanding frontier
  ensure (projected.progress == index.progress && selected.size == 1 && selected.any (fun row =>
      row.request == request && row.node?.isNone && row.result.status == .pending &&
      row.result.codes.contains "no-current-review"))
    "A relation destination must not claim a project-wide review in the site projection"
  let cards := outstandingByNode frontier
  let on (label : Name) := (cards.getD label #[]).map (·.request)
  ensure (on `A == #[request] && on `B == #[request] && on `C == #[])
    "The review concerns the nodes at both semantic ends, and not the contextual one"
  ensure ((outstandingWithoutCard frontier (· == `A)).isEmpty &&
      (outstandingWithoutCard frontier (· == `C)).map (·.request) == #[request])
    "A request stays on the remainder only while none of its nodes has a card"
  for hasCard in #[fun _ => true, fun _ => false, (· == `A), (· == `C)] do
    ensureReconciled frontier hasCard
  -- A link between two nodes names them. A link within a node names its languages, and
  -- its own name, unless that is just the node's label.
  let #[open_] := outstanding frontier | throwError "Expected one outstanding review"
  let some row := open_.relation? | throwError "Expected the review's relation"
  let .authored project _ kind source _ delivery := row.spec | throwError "Expected the authored port"
  let display := RealizationDisplay.Index.ofRecords frontier.toRecords
  let shown (name : Name) (target : RealizationKey) := display.openItem { open_ with
    relation? := some { row with spec := .authored project name kind source #[⟨target, .semantic⟩] delivery } }
  let rocq := { stmt `A with format := `rocq }
  ensure ((shown `port (stmt `B)).title == "Correspondence port: A → B" &&
      (shown `port rocq).title == "Correspondence port (Lean → Rocq)" &&
      (shown `A rocq).title == "Correspondence (Lean → Rocq)" &&
      (shown `A.interface rocq).title == "Correspondence A.interface (Lean → Rocq)")
    s!"Wrong link titles: {(shown `port rocq).title}, {(shown `A.interface rocq).title}"
  ensure ((shown `port (stmt `B)).reasons.map (·.message) == #["It has no current approval."])
    s!"Wrong reasons: {repr (shown `port (stmt `B)).reasons}"
  let progress := projected.progress
  ensure ((validateOutstanding frontier (some progress)).toOption.any (·.isEmpty))
    "A project-only request must not contribute to any node count"
  let repeated := Verso.VersoBlueprintTests.fixtureSnapshot
    { frontier.toWork with relations := frontier.relations ++ frontier.relations } frontier
  let twice := { progress with blueprint.total := 4 }
  ensure ((validateOutstanding repeated (some twice)).toOption.isNone &&
      (validateOutstanding frontier (some twice)).toOption.isNone &&
      (validateOutstanding frontier (some { progress with nodes.satisfied := 1 })).toOption.isNone)
    "Outstanding pages require unique requests and consistent blueprint and node counts"
  let (items, rows) ← openRequests snapshot
  ensure (items == rows && items.any (·.2.isNone))
    "Outstanding rows must match the unfinished items, including blueprint-only work"
  let some item := snapshot.completionItems.find? (·.request == request) | throwError "Lost the shared review"
  ensure (item.result.status == .pending && item.policy.isNone && item.node?.isNone &&
      registry.bindingFor review == some binding &&
      (snapshot.frontier.actions.filter (·.action == .reviewCorrespondence review)).size == 1)
    "The blueprint must count a project-wide promise once, with one action and binding"

  -- An explicitly MOCK approval completes the shared result. No human review
  -- is asserted. The registry admits the same binding.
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
  let approvedProgress := (Assessment.Snapshot.ofRegistry current).completionIndex.progress
  ensure (approvedProgress.blueprint == ⟨3, 3⟩ && approvedProgress.nodes == ⟨2, 2⟩ &&
      approvedProgress.unassessedNodes == 1 && current.bindingFor review == some binding)
    "One approval should discharge the shared review and leave the context unassessed"

  -- No policy, contract or work follows from navigation alone.
  let .ok optional := admit { input with
      translations := input.translations.map fun c => { c with value.required := #[] }
      requirements := input.requirements.filter (·.value.key != review) }
    | throwError "Could not admit the optional relation"
  let navigation : Assessment.Snapshot := Assessment.Snapshot.ofRegistry optional
  let navigationProgress := navigation.completionIndex.progress
  ensure (navigationProgress.blueprint == ⟨2, 2⟩ && navigationProgress.blueprint.complete &&
      navigationProgress.nodes.complete && navigationProgress.unassessedNodes == 1)
    "Optional links and unassessed nodes must not veto requested work"

  -- A prerequisite on a detached contract must not promote the subject.
  let retired := RequirementKey.named review.subject `retired
  let .ok unused := admit { input with
      translations := optional.contributions.translations
      retiredBlockers := #[⟨.requirement review, retired, DiagnosticCode.retiredObligation⟩] }
    | throwError "Could not admit the detached review"
  let detached : Assessment.Snapshot := Assessment.Snapshot.ofRegistry unused
  ensure (detached.completionItems == navigation.completionItems)
    "Retiring a prerequisite of an unused check must not add work"

  let .ok empty := admit { nodes := input.nodes } | throwError "Could not admit bare nodes"
  let unassessed := (Assessment.Snapshot.ofRegistry empty).completionIndex.progress
  ensure (!unassessed.blueprint.assessed && !unassessed.blueprint.complete &&
      unassessed.nodes.total == 0 && unassessed.unassessedNodes == 3)
    "An empty selection must stay unassessed"

-- A predicate is a delivered statement. Only A also promises a proof.
run_cmd liftCoreM <| Authoring.expectNative `portProof `A ``Original

-- All three cards show the same correspondence. Only the two semantic
-- endpoints can reach its review, and only A requests a proof.
#eval show Lean.Elab.Term.TermElabM Unit from do
  let model ← Informal.captureRenderModel
  liftM (m := IO) <| IO.FS.withTempDir fun output => do
  let config : RenderConfig := { destination := output, emitHtmlSingle := .no, features := {} }
  let (messages, code) ← IO.FS.withIsolatedStreams <|
    PreviewManifest.blueprintMainWithPreviewData book.toPart [] (by exact extension_impls%)
      (config := config) (model := model)
  unless code == 0 do throw <| IO.userError s!"Could not render the port: {messages}"
  let site ← VersoBlueprint.Vbp.readManifestForSite output
  let index := site.index
  let displays := site.realizationIndex
  let query := VersoBlueprint.Vbp.Navigation.prepare site
  for root in #[stmt `A, stmt `B, contextKey] do
    let some row := index.nodesByLabel[root.node]? | throw <| IO.userError "Missing port node"
    let #[shown] := (displays.node row.label).links | throw <| IO.userError "Expected one visible link"
    unless shown.key == link && shown.requirements.map (·.ref.key) == #[review] &&
        shown.source.map (fun ep => (ep.key, ep.role)) == #[(stmt `A, .semantic), (contextKey, .context)] &&
        shown.target.map (·.key) == #[stmt `B] do
      throw <| IO.userError "A port card lost its review or changed the ordered endpoints"
    let some routes := query.reachableActions? root | throw <| IO.userError "Missing port endpoint"
    let expected := if root == contextKey then #[] else #[Frontier.Action.reviewCorrespondence review]
    unless routes.map (·.action) == expected && routes.all (·.reviewAnchor? == some root) do
      throw <| IO.userError s!"Wrong actions from {root.node} after reading the site"
  let proof := { stmt `A with role := `proof }
  let some #[route] := query.reachableActions? proof | throw <| IO.userError "Missing proof request"
  unless route.action == .createTarget proof && route.path.isEmpty do
    throw <| IO.userError "The requested proof must be reachable at its own key before a witness exists"

  -- Both cards show the link and list its review under the same name, and the mark links
  -- to that list. The context shows neither, and nothing is left for the summary.
  let html ← IO.FS.readFile (output / "html-multi" / "index.html")
  let occurrences (text : String) := (html.splitOn text).length - 1
  let title := "Correspondence port: A → B"
  let linkLine := s!"<span class=\"bp_card_link_title\">{title}</span>"
  let workRow := s!"<span class=\"bp_open_work_name\">{title}: </span>"
  unless occurrences "class=\"bp_card_links\"" == 2 && occurrences linkLine == 2 &&
      occurrences "class=\"bp_open_work\"" == 2 && occurrences workRow == 2 && occurrences title == 4 &&
      occurrences "Review of fidelity by Alice" == 0 &&
      occurrences "--open-work\"" == 4 && occurrences "Requested proof:" == 1 do
    throw <| IO.userError s!"Wrong open work on the port's cards: {occurrences "class=\"bp_open_work\""} lists, {occurrences linkLine} links, {occurrences workRow} reviews, {occurrences "--open-work\""} addresses"

  let summaryPage (site : System.FilePath) := IO.FS.readFile (site / "html-multi" / "Blueprint-Summary" / "index.html")
  if (← summaryPage output).contains "Open work without a card" then
    throw <| IO.userError "The cards list all the port's work, so the summary must not"

  -- Without the pages of A and B, the summary lists their work and names them.
  let context := { book.toPart with content := book.toPart.content.extract 2 book.toPart.content.size }
  let cfg := { config with destination := output / "context" }
  let (messages, code) ← IO.FS.withIsolatedStreams <|
    PreviewManifest.blueprintMainWithPreviewData context [] (by exact extension_impls%)
      (config := cfg) (model := model)
  unless code == 0 do throw <| IO.userError s!"Could not render the context: {messages}"
  let html ← IO.FS.readFile (cfg.destination / "html-multi" / "index.html")
  let some rest := ((← summaryPage cfg.destination).splitOn "Open work without a card (2)")[1]?
    | throw <| IO.userError "The summary must list the two requests that no card shows"
  unless !html.contains "class=\"bp_open_work\"" && rest.contains "A, B</code>" &&
      rest.contains title && rest.contains "A</code>" && rest.contains "Requested proof:" do
    throw <| IO.userError "The summary must name the nodes of the work it lists"

  -- Publish the source page alone. Neither the context nor the target has
  -- a page, but both must retain their exact addresses and endpoint roles.
  let excerpt := { book.toPart with content := book.toPart.content.extract 0 1 }
  let cfg := { config with destination := output / "excerpt" }
  let (messages, code) ← IO.FS.withIsolatedStreams <|
    PreviewManifest.blueprintMainWithPreviewData excerpt [] (by exact extension_impls%)
      (config := cfg) (model := model)
  unless code == 0 do throw <| IO.userError s!"Could not render the excerpt: {messages}"
  let partialSite ← VersoBlueprint.Vbp.readManifestForSite cfg.destination
  unless partialSite.nodes.map (·.label) == #[`A] &&
      (partialSite.realizationIndex.node `A) == displays.node `A &&
      partialSite.frontier.realizations.any (fun r => r.key == stmt `B && !r.planned) &&
      partialSite.frontier.realizations.all (fun r => r.key.node == `A || r.documents.isEmpty) do
    throw <| IO.userError s!"Off-site endpoints changed the source card: {partialSite.nodes.map (·.label)}"
  let restricted := partialSite.frontier.restrictDocuments (({} : NameSet).insert `A)
  unless toJson restricted == toJson partialSite.frontier do
    throw <| IO.userError "Restricting the excerpt again changed off-site display metadata"
  -- C has no published page, semantic incidence, checks or work. Its record
  -- still identifies it. Context alone must not lead to the port review.
  let navigation := VersoBlueprint.Vbp.Navigation.prepare partialSite
  let unknown := { contextKey with role := `unwritten }
  unless (navigation.directUses? contextKey).any (·.isEmpty) &&
      (navigation.reachableActions? contextKey).any (·.isEmpty) &&
      (navigation.directUses? unknown).isNone && (navigation.reachableActions? unknown).isNone do
    throw <| IO.userError "Off-site context and unknown keys need distinct navigation results"

run_cmd liftTermElabM do
  let .ok snapshot ← Assessment.run | throwError "Could not assess the requested proof"
  let index := snapshot.completionIndex
  let proof := { stmt `A with role := `proof }
  ensure ((snapshot.assessmentFor `A).isComplete && (snapshot.registry.realization? proof).isNone &&
      index.byNode[`A]? == some ⟨1, 2⟩ && index.byNode[`B]? == some ⟨1, 1⟩ &&
      index.progress.blueprint == ⟨2, 4⟩ && index.progress.nodes == ⟨1, 2⟩ &&
      snapshot.completionItems.any (fun i => i.request == .requirement (.named (.realization proof) `expectedProof) &&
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
  let (index, frontier, _) := snapshot.completionWithFrontier
  ensure (index.byNode[`A]? == some ⟨1, 2⟩ && index.byNode[`matching]? == some ⟨3, 3⟩ &&
      index.byNode[`unrelated]? == some ⟨1, 3⟩ && index.progress.blueprint == ⟨6, 10⟩)
    "The statement, proof subject and independently requested result must count exactly once"
  let openRows ← foldOutstandingM frontier (#[] : Array Outstanding) fun out row => pure (out.push row)
  let expected := snapshot.completionItems.filter (!·.result.complete)
  let (items, rows) ← openRequests snapshot
  ensure (openRows.size == expected.size && items == rows)
    "The frontier must include every unfinished request exactly once"
  for hasCard in #[fun _ => true, (· == `unrelated), (· == `matching)] do ensureReconciled frontier hasCard
  -- The two judgments on one wrong witness are separate rows, and both propositions show.
  let display := RealizationDisplay.Index.ofRecords frontier.toRecords
  let shown := ((outstandingByNode frontier).getD `unrelated #[]).map display.openItem
  let key := { stmt `unrelated with role := `proof }
  ensure (shown.map (·.request) == #[.subject (.realization key), .requirement (.named (.realization key) `expectedProof)])
    s!"Expected both judgments on the wrong witness: {shown.map (·.title)}"
  ensure (shown.all fun item => item.reasons.any fun reason =>
      reason.expected.contains "n + 1" && reason.actual == "True")
    s!"A wrong witness must keep the requested proposition and the declared type: {repr (shown.map (·.reasons))}"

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
  ensure (!policies.isEmpty && fresh.completionItems.any (·.policy.isSome) &&
      replay.completionItems == fresh.completionItems)
    "Configured replay and a fresh assessment selected different work"

-- A dependency nobody has formalized is named by its whole label, even one that reads
-- like a path. The record of the failure carries the label, so no reader parses it.
#docs (Manual) dependency "Dependency" :=
:::::::
:::definition "area/topic/plan/step"
A definition in prose.
:::
:::::::

@[blueprint "waiting" (uses := ["area/topic/plan/step"])]
theorem waiting : True := True.intro

run_cmd liftTermElabM do
  let .ok snapshot ← Assessment.run | throwError "Could not assess the dependency"
  let (_, frontier, _) := snapshot.completionWithFrontier
  let display := RealizationDisplay.Index.ofRecords frontier.toRecords
  let shown := ((outstandingByNode frontier).getD `waiting #[]).map display.openItem
  ensure (!shown.isEmpty && shown.all (·.waitsOn == #["area/topic/plan/step"]))
    s!"Expected the theorem to wait on the definition: {repr shown}"

end BlueprintCompletion
