/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Realizations.Report

/-!
A node's realizations and the links between them, shaped for display: cards,
popups, the graph, and the comparison view.

This is a presentation projection of the registry's typed assessment report
(`Realizations.Report.ofRegistry`). It copies results the report already holds
and never evaluates anything itself. Each realization gets a provisional
readable slug (`lean.statement`), because realization keys from
`RealizationKey.forRole` are not readable; a slug from the realization model
will replace it.
-/

namespace Informal.RealizationDisplay

open Lean

/-- A realization's address: its node's label and its slug within that node. -/
structure Address where
  key : Realizations.RealizationKey := default
  system : Option Name := none
  node : String
  slug : String
  /-- A link endpoint's role: `target` for a semantic endpoint, `context` for one
  that only contributes content to the link's review. -/
  role : Translations.EndpointRole := .semantic
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- A document a realization selects. -/
structure Document where
  format : Name := .anonymous
  /-- The file name, such as `Insertion.v`. The full path is left out: it can hold
  build directories. -/
  name : String
  /-- The captured text, for languages Blueprint has no rendered preview of: not
  Lean, whose code renders from its code blocks, nor prose, which is the block. -/
  text : String := ""
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- A requirement's address in readers' terms: the subject it constrains and its
name. `node` is the label to look the subject up by: a realization's node, or a
node at the source of a link. -/
structure RequirementRef where
  node : String
  /-- `realization`, `declaration`, `link` or `claim`. -/
  kind : String
  /-- The realization's slug, or the link's name. -/
  subject : String
  /-- The declaration of a `declaration` requirement. -/
  declaration : String := ""
  /-- The claim of a `claim` requirement. -/
  claim : String := ""
  name : String
deriving Inhabited, Repr, BEq, Hashable, ToJson, FromJson, Quote

/-- Why something is not met, with the registry's stable diagnostic code. -/
structure Reason where
  code : String
  message : String
  /-- The node a reason concerns, when it is another than the requirement's own,
  such as a dependency without Lean code. -/
  node : String := ""
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- A result recorded for a requirement: a native check or proof, or a review. -/
structure Evidence where
  /-- `check`, `proof` or `review`. -/
  kind : String
  /-- `passed`, `failed`, `unavailable` or `notApplicable`. -/
  outcome : String
  /-- The reviewer of a review. -/
  reviewer : String := ""
  /-- It was recorded for the requirement's current content and contract. -/
  current : Bool
  /-- When not current, the registry's code for why, such as `stale-content`. -/
  mismatch : String := ""
  /-- The review the project selected for its requirement. -/
  selected : Bool := false
  /-- The reviewer's note on a review. -/
  note : String := ""
  /-- The axioms the checked declaration relies on, as Lean reports them. Listed,
  not judged: an axiom policy is a separate requirement. -/
  assumptions : Array String := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- Something that must hold for a realization to count, with its current result. -/
structure Requirement where
  ref : RequirementRef
  name : String
  /-- `check`, `review`, `proof` or `proves`. -/
  kind : String
  /-- The declaration a requirement on one declaration concerns. -/
  declaration : String := ""
  /-- The checker of a `check`. -/
  validator : String := ""
  /-- The criterion and reviewer of a `review`. -/
  criterion : String := ""
  reviewer : String := ""
  /-- The declaration proving a `proof` or `proves` requirement. -/
  witness : String := ""
  /-- Its result with its prerequisites: `complete`, `pending`, `blocked` or `unassessed`. -/
  status : String
  /-- Its result on its own evidence, whatever its prerequisites' state. -/
  localStatus : String
  /-- The selected review was made for different content. -/
  reviewOutOfDate : Bool := false
  /-- Why its own evidence does not meet it. -/
  reasons : Array Reason := #[]
  /-- Unfinished prerequisites it waits on, and the other members of its cycle. -/
  waitsOn : Array RequirementRef := #[]
  /-- It is a member of a cycle of requirements that require one another. -/
  inCycle : Bool := false
  /-- What was recorded for it: check and proof results, and every review, the
  selected one marked. -/
  evidence : Array Evidence := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- One realization of a node. -/
structure Realization where
  key : Realizations.RealizationKey := default
  system : Option Name := none
  planned : Bool := false
  /-- Unique within the node: `<language>.<role>`, then `-2`, `-3`… for repeats,
  in realization-key order. -/
  slug : String
  language : String
  project : String
  role : String
  /-- Native names of the selected declarations. -/
  declarations : Array String := #[]
  documents : Array Document := #[]
  /-- `complete`, `pending`, `blocked` or `unassessed`, as the registry evaluated it. -/
  status : String
  /-- Local evidence passed, whatever the prerequisites' state. -/
  localComplete : Bool := false
  requirements : Array Requirement := #[]
  /-- Reasons on the realization itself, beyond its requirements' own. -/
  reasons : Array Reason := #[]
  /-- When nothing checks it, the complete links that tie it to a complete
  realization of its node, such as a reviewed correspondence between a reader's
  statement and a checked Lean statement. Empty otherwise. -/
  checkedThrough : Array String := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- A named claim of a link, such as "the prose statement corresponds to the Lean one". -/
structure Claim where
  name : String
  interpretation : String
  assumptions : Array String := #[]
  status : String
  /-- A selected review no longer matches the current content. -/
  reviewOutOfDate : Bool := false
  /-- Reviewers named by the claim's required reviews. -/
  reviewers : Array String := #[]
  requirements : Array Requirement := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- The compact result of one independent relation projection. -/
structure ProjectionResult where
  status : Validation.Status
  localComplete : Bool
  blockedByCount : Nat
  deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

private def ProjectionResult.ofResult (r : Validation.Result) : ProjectionResult :=
  ⟨r.status, r.localComplete, r.blockedBy.size⟩

/-- A directed relation between realizations, such as a proof proving a statement. -/
structure Link where
  key : Realizations.TranslationKey := default
  coverageResult : Option ProjectionResult := none
  correspondenceResult : Option ProjectionResult := none
  blockedByCount : Nat := 0
  name : String
  /-- The translation kind, such as `proves` or `correspondence`. -/
  kind : String
  source : Array Address := #[]
  target : Array Address := #[]
  status : String
  /-- Local evidence passed; only prerequisites are open. -/
  localComplete : Bool := false
  /-- The link has an attached claim or a required correspondence review. -/
  hasCorrespondenceContract : Bool := false
  /-- The correspondence assessment passed, even if target coverage remains open. -/
  correspondenceComplete : Bool := false
  reviewOutOfDate : Bool := false
  /-- Reviewers named by the link's own required reviews. -/
  reviewers : Array String := #[]
  claims : Array Claim := #[]
  /-- The link's own requirements; its claims hold theirs. -/
  requirements : Array Requirement := #[]
  /-- Reasons on the link itself, beyond its requirements' own. -/
  reasons : Array Reason := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- One way to read a node: its realizations in one language. A reader switches a
card, or a whole page, between views; an agent asks for one by language. -/
structure View where
  language : String
  /-- Slugs of the node's realizations in this language, in key order. -/
  realizations : Array String := #[]
  /-- The least finished of these realizations: `complete` when all are; otherwise
  `unfinished`, then `waiting` (local evidence passed, prerequisites open), then
  `unassessed`, then `linked` (nothing checks it, but complete links tie it to
  checked content). Results stay per realization; this only picks which one to name. -/
  status : String
  /-- The role of the realization `status` names, when its realizations disagree. -/
  role : String := ""
  /-- For a `linked` view, the links that tie its realizations to checked content. -/
  through : Array String := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- Everything a node shows about its realizations. Empty when nothing was captured. -/
structure Node where
  realizations : Array Realization := #[]
  /-- Links with an endpoint among this node's realizations. -/
  links : Array Link := #[]
  /-- The views a reader can switch between, Lean first. Empty when the node has
  nothing beyond its Lean code and informal text, so it offers no switch. -/
  views : Array View := #[]
  /-- Requirements elsewhere that the node's open requirements wait on, directly
  or through others: enough to follow every chain to where it ends. -/
  prerequisites : Array Requirement := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- Informal text: the block's prose, or TeX or Markdown it was imported from. The
block already shows it, so it is a view only when a link touches it. -/
def informalLanguage (language : String) : Bool :=
  language == "verso" || language == "tex" || language == "markdown"

/-- How finished a realization is, in a view's terms: `complete`, `waiting`,
`unfinished` or `unassessed`. -/
def viewStatus (realization : Realization) : String :=
  match realization.status with
  | "complete" => "complete"
  | "pending" | "blocked" => if realization.localComplete then "waiting" else "unfinished"
  | _ => if realization.checkedThrough.isEmpty then "unassessed" else "linked"

private def viewRank : String → Nat
  | "unfinished" => 4
  | "waiting" => 3
  | "unassessed" => 2
  | "linked" => 1
  | _ => 0

-- Both sides contain the semantic endpoints on the selected node.
private def witnessedEndpoints [BEq α] (complete : α → Bool) (source target : Array α) : Array α :=
  let witnessedBy (side opposite : Array α) : Array α :=
    match opposite.find? complete with
    | none => #[]
    | some peer =>
      if opposite.any (fun key => key != peer && complete key) then side
      else side.filter (· != peer)
  witnessedBy source target ++ witnessedBy target source

/-- Completed correspondence links tying an unchecked realization to an
independently complete peer on the opposite side at the same node. -/
def checkedThrough (realizations : Array Realization) (links : Array Link) (owner : String)
    (realization : Realization) : Array String :=
  if realization.status != "unassessed" || !realization.requirements.isEmpty then #[] else
  let complete := realizations.foldl (init := ({} : Std.HashSet String)) fun keys row =>
    if row.status == "complete" then keys.insert row.slug else keys
  let keysOnNode (ends : Array Address) := ends.filterMap fun a =>
    if a.node == owner && a.role == .semantic then some a.slug else none
  links.filterMap fun link =>
    if link.correspondenceComplete &&
        (witnessedEndpoints complete.contains (keysOnNode link.source) (keysOnNode link.target)).contains
          realization.slug then
      some link.name
    else none

/-- The views of a node with these realizations and links, Lean first, then in
realization order. -/
def views (realizations : Array Realization) (links : Array Link) (owner : String) : Array View := Id.run do
  let mut linkedSlugs : Std.HashSet String := {}
  for link in links do
    for address in link.source ++ link.target do
      if address.node == owner then linkedSlugs := linkedSlugs.insert address.slug
  let linkedLanguages := realizations.foldl (init := ({} : Std.HashSet String)) fun seen row =>
    if linkedSlugs.contains row.slug then seen.insert row.language else seen
  let visible := realizations.filter fun r => !informalLanguage r.language || linkedLanguages.contains r.language
  let offersSwitch := !links.isEmpty || visible.any fun r => r.language != "lean" && !informalLanguage r.language
  unless offersSwitch do return #[]
  let mut byLanguage : Std.HashMap String (Array Realization) := {}
  let mut languages := #[]
  for row in visible do
    let language := row.language
    if !byLanguage.contains language then languages := languages.push language
    byLanguage := byLanguage.alter language fun rows => some ((rows.getD #[]).push row)
  let ordered := if byLanguage.contains "lean" then #["lean"] ++ languages.filter (· != "lean") else languages
  return ordered.map fun language =>
    let mine := byLanguage[language]?.getD #[]
    let worst := mine.foldl (init := none) fun worst? r =>
      match worst? with
      | some w => if viewRank (viewStatus r) > viewRank (viewStatus w) then some r else some w
      | none => some r
    let status := (worst.map viewStatus).getD "unassessed"
    let agree := mine.all fun r => viewStatus r == status
    let role := if agree then "" else (worst.map (·.role)).getD ""
    let through := if status != "linked" then #[] else Id.run do
      let mut seen : Std.HashSet String := {}
      let mut through := #[]
      for row in mine do
        for name in row.checkedThrough do
          if !seen.contains name then
            seen := seen.insert name
            through := through.push name
      return through
    { language, realizations := mine.map (·.slug), status, role, through }

private def statusText : Validation.Status → String
  | .unassessed => "unassessed"
  | .pending => "pending"
  | .blocked => "blocked"
  | .complete => "complete"

/-- Lower-case ASCII letters, digits, `_` and `-`; every other run becomes one `-`. -/
private def slugPart (text : String) : String := Id.run do
  let mut out := ""
  for c in text.toList do
    let c := c.toLower
    if c.isAlphanum && c.toNat < 128 || c == '_' then
      out := out.push c
    else if !out.isEmpty && !out.endsWith "-" then
      out := out.push '-'
  return if out.endsWith "-" then (out.dropEnd 1).toString else out

/-- The registry's assessment report, indexed for display, built once per capture. -/
structure Index where
  /-- Document text only: the report exports document keys, not their contents. -/
  registry : Translations.Registry
  report : Realizations.Report.SnapshotReport
  slugs : Std.HashMap Realizations.RealizationKey String := {}
  requirements : Std.HashMap Realizations.RequirementKey Realizations.Report.RequirementReport := {}
  /-- Requirements whose selected review was made for different content. -/
  staleReviews : Std.HashSet Realizations.RequirementKey := {}
  /-- A node at the source of each link, to look the link up by. -/
  linkNodes : Std.HashMap Realizations.TranslationKey Name := {}
  /-- Evidence recorded for each requirement. -/
  evidence : Std.HashMap Realizations.RequirementKey (Array Realizations.Report.EvidenceReport) := {}
  /-- Each node's realizations, in key order. -/
  realizationsByNode : Std.HashMap Name (Array Realizations.Report.RealizationReport) := {}
  /-- The links with an endpoint on each node, in report order. -/
  linksByNode : Std.HashMap Name (Array Realizations.Report.TranslationReport) := {}
  /-- Each link's claims, in report order. -/
  claimsByLink : Std.HashMap Realizations.TranslationKey
    (Array (Realizations.Report.Assessed Translations.Claim)) := {}

/-- The language the display names a realization by: its formal system, or for prose
the format of its documents. -/
private def realizationLanguage (report : Realizations.Report.RealizationReport) : Name :=
  report.value.context.system.getD ((report.documents[0]?.map (·.format)).getD `prose)

private def isPolicyObligationKey (key : Realizations.TranslationKey) : Bool :=
  Realizations.policyObligationNamespace.isPrefixOf key.name

/-- An unmet generated policy obligation with no authored claims or requirements
represents planned work (surfaced via frontier actions), not an active display link. -/
private def isUnmetPolicyObligation (registry : Translations.Registry)
    (claimsByLink : Std.HashMap Realizations.TranslationKey
      (Array (Realizations.Report.Assessed Translations.Claim)))
    (tr : Translations.Translation) : Bool :=
  isPolicyObligationKey tr.key &&
    tr.required.isEmpty && (claimsByLink.getD tr.key #[]).isEmpty &&
    tr.target.any fun ep => !(registry.realization? ep.realization).any (! ·.isPlanned)

private def displayLinkName (tr : Translations.Translation) : String :=
  if isPolicyObligationKey tr.key then
    let roles := Realizations.canonical (tr.target.map (·.realization.role))
    if roles.isEmpty then tr.kind.wireName
    else s!"{tr.kind.wireName} ({String.intercalate ", " (roles.toList.map (·.toString (escape := false)))})"
  else
    tr.key.name.toString (escape := false)

def Index.build (registry : Translations.Registry) : Index := Id.run do
  let report := Realizations.Report.ofRegistry registry
  let sorted := report.realizations.qsort (fun a b => compare a.value.key b.value.key == .lt)
  let mut slugs : Std.HashMap Realizations.RealizationKey String := {}
  let mut baseCounts : Std.HashMap (Name × String) Nat := {}
  let mut assignedSlugs : Std.HashSet (Name × String) := {}
  for report in sorted do
    let realization := report.value
    let base := s!"{slugPart ((realizationLanguage report).toString (escape := false))}.{slugPart (realization.key.role.toString (escape := false))}"
    let mut count := baseCounts.getD (realization.key.node, base) 0 + 1
    let mut slug := if count == 1 then base else s!"{base}-{count}"
    while assignedSlugs.contains (realization.key.node, slug) do
      count := count + 1
      slug := s!"{base}-{count}"
    baseCounts := baseCounts.insert (realization.key.node, base) count
    assignedSlugs := assignedSlugs.insert (realization.key.node, slug)
    slugs := slugs.insert realization.key slug
  let requirements := report.requirements.foldl (fun map value => map.insert value.value.key value) {}
  let staleReviews := report.evidence.foldl (init := {}) fun stale evidence =>
    let mismatch := evidence.suitability.bind (·.mismatch)
    if evidence.selectedCurrentReview && mismatch == some Realizations.DiagnosticCode.staleContent then
      stale.insert evidence.requirement
    else stale
  let linkNodes := report.translations.foldl (init := {}) fun nodes translation =>
    match (translation.value.source ++ translation.value.target)[0]? with
    | some endpoint => nodes.insert translation.value.key endpoint.realization.node
    | none => nodes
  let evidence := report.evidence.foldl (init := {}) fun map evidence =>
    map.alter evidence.requirement fun found => some ((found.getD #[]).push evidence)
  let realizationsByNode := sorted.foldl (init := {}) fun map report =>
    map.alter report.value.key.node fun found => some ((found.getD #[]).push report)
  let claimsByLink := report.claims.foldl (init := {}) fun map claim =>
    map.alter claim.value.key.translation fun found => some ((found.getD #[]).push claim)
  let linksByNode := report.translations.foldl (init := {}) fun map translation =>
    if isUnmetPolicyObligation registry claimsByLink translation.value then map
    else
      let nodes := Realizations.canonical ((translation.value.source ++ translation.value.target).map (·.realization.node))
      nodes.foldl (init := map) fun map node =>
        map.alter node fun found => some ((found.getD #[]).push translation)
  return { registry, report, slugs, requirements, staleReviews, linkNodes, evidence
           realizationsByNode, linksByNode, claimsByLink }

private def Index.address (index : Index) (endpoint : Translations.Endpoint) : Address :=
  { key := endpoint.realization
    system := ((index.registry.realization? endpoint.realization).map (·.context.system)).getD
      (Realizations.expectedSystem? endpoint.realization.format).join
    node := endpoint.realization.node.toString (escape := false)
    slug := index.slugs.getD endpoint.realization ""
    role := endpoint.role }

private def Index.reviewOutOfDate (index : Index) (required : Array Realizations.RequirementKey) : Bool :=
  required.any index.staleReviews.contains

/-- Reviewers named by required reviews. -/
private def Index.reviewers (index : Index) (required : Array Realizations.RequirementKey) :
    Array String :=
  required.filterMap fun key => do
    let report ← index.requirements[key]?
    match report.value.expected with
    | .review _ reviewer => some (reviewer.toString (escape := false))
    | _ => none

/-- The file name in a document path, before any `#` selection suffix. -/
private def documentName (path : String) : String :=
  let file := (path.splitOn "#").headD path
  (file.splitOn "/").getLastD file

/-- Content Blueprint renders itself, so its text is not copied: Lean code and Verso
prose. -/
private def rendersOwnContent (system format : Option Name) : Bool :=
  system == some `lean || format == some `verso

private def Index.document (index : Index) (key : Realizations.DocumentKey) : Document :=
  let document? := index.registry.document? key
  let text := if rendersOwnContent key.context.system (document?.map (·.format)) then "" else
    (document?.map (·.text)).getD ""
  { name := documentName key.path, format := (document?.map (·.format)).getD .anonymous, text }

private def Index.ref (index : Index) (key : Realizations.RequirementKey) : RequirementRef :=
  let name (n : Name) := n.toString (escape := false)
  let linkNode (link : Realizations.TranslationKey) := (index.linkNodes[link]?.map name).getD ""
  match key.subject with
  | .realization realization =>
    { node := name realization.node, kind := "realization", subject := index.slugs.getD realization "",
      name := name key.name }
  | .declaration realization object =>
    { node := name realization.node, kind := "declaration", subject := index.slugs.getD realization "",
      declaration := object.native, name := name key.name }
  | .translation link =>
    { node := linkNode link, kind := "link", subject := name link.name, name := name key.name }
  | .claim claim =>
    { node := linkNode claim.translation, kind := "claim", subject := name claim.translation.name,
      claim := name claim.name, name := name key.name }

/-- The registry's prefix for evidence that does not discharge its requirement. -/
private def undischargedPrefix : String := "Evidence does not discharge requirement. "

/-- A Lean check's verdict, as its `ProvedStatus.reportJson` explanation gives it,
in a sentence. -/
private def verdictSentence? (report : Json) : Option String := do
  let verdict ← (report.getObjValAs? String "verdict").toOption
  let sorries := (report.getObjValAs? (Array Json) "knownSorry").toOption.getD #[]
  let field (entry : Json) (name : String) := (entry.getObjValAs? String name).toOption.getD ""
  let places := sorries.map fun entry =>
    let place := match field entry "location" with
      | "statement" => "its statement"
      | "proof" => "its proof"
      | _ => "an unknown place"
    if field entry "origin" == "dependency" then s!"{place}, through a dependency" else place
  match verdict with
  | "incomplete" =>
    some s!"Lean found sorry in {" and ".intercalate places.toList.eraseDups}."
  | "unverified" => some "Lean could not verify all of it."
  | "missing" => some "The declaration is missing."
  | "axiom-like" => some "It is axiom-like: it has no body to check."
  | _ => none

/-- What unsuitable evidence means, by its code. The evidence's own text, such as a
reviewer's note, stays on the evidence (`Evidence.note`). -/
private def unsuitableSentence (code : String) : String :=
  if code == Realizations.DiagnosticCode.staleContent then
    "The selected review was recorded for other content."
  else if code == Realizations.DiagnosticCode.checkNotPassed then "The check did not pass."
  else "Its evidence does not meet it."

/-- A diagnostic as reasons. Checkers report details inside their explanation:
dependency selection the dependencies it could not select, as a JSON array of
diagnostics, and Lean checks their verdict, as a JSON object. Until observations
carry structured details, read them back here.

Temporary: delete this parsing when checkers record structured details
(Wave 1 A.1, after N1c PR 2), and build the reasons from that data. -/
private def diagnosticReasons (d : Realizations.Diagnostic) : Array Reason := Id.run do
  let plain := #[{ code := d.code, message := d.message : Reason }]
  unless d.message.startsWith undischargedPrefix do return plain
  let unsuitable := #[{ code := d.code, message := unsuitableSentence d.code : Reason }]
  let .ok detail := Json.parse (d.message.drop undischargedPrefix.length).toString | return unsuitable
  match detail with
  | .arr items =>
    let nested := items.filterMap fun item => do
      let code ← (item.getObjValAs? String "code").toOption
      let message ← (item.getObjValAs? String "message").toOption
      let node := (item.getObjValAs? String "subject").toOption.getD ""
      return { code, message, node : Reason }
    return if nested.isEmpty then plain else nested
  | report => return match verdictSentence? report with
    | some message => #[{ code := d.code, message }]
    | none => unsuitable

private def reasons (diagnostics : Array Realizations.Diagnostic) : Array Reason :=
  diagnostics.flatMap diagnosticReasons

private def outcomeText : Validation.Outcome → String
  | .passed => "passed"
  | .failed => "failed"
  | .unavailable => "unavailable"
  | .notApplicable => "notApplicable"

private def evidenceOf (report : Realizations.Report.EvidenceReport) : Evidence :=
  let mismatch := (report.suitability.bind (·.mismatch)).getD ""
  let current := report.suitability.any (·.matchesCurrentRequirement)
  match report.observation with
  | .check o =>
    { kind := "check", outcome := outcomeText o.outcome, current, mismatch, assumptions := o.assumptions }
  | .proof o =>
    { kind := "proof", outcome := outcomeText o.outcome, current, mismatch, assumptions := o.assumptions }
  | .review o =>
    { kind := "review", outcome := outcomeText o.outcome, current, mismatch
      reviewer := o.reviewer.toString (escape := false), selected := report.selectedCurrentReview
      note := o.explanation }

private def Index.requirement (index : Index) (key : Realizations.RequirementKey) : Requirement :=
  let name (n : Name) := n.toString (escape := false)
  let ref := index.ref key
  let declaration := ref.declaration
  match index.requirements[key]? with
  | none =>
    { ref, name := name key.name, kind := "", declaration, status := statusText .unassessed,
      localStatus := statusText .unassessed }
  | some report =>
    let result := report.result
    let base : Requirement := {
      ref, name := name key.name, kind := "", declaration
      status := statusText result.status
      localStatus := statusText report.localResult.status
      reviewOutOfDate := index.staleReviews.contains key
      reasons := if report.localResult.complete then #[] else reasons report.localResult.diagnostics
      waitsOn := result.blockedBy.filter (· != key) |>.map index.ref
      inCycle := result.blockedBy.contains key
      evidence := (index.evidence.getD key #[]).map evidenceOf
    }
    match report.value.expected with
    | .check validator => { base with kind := "check", validator := name validator }
    | .review criterion reviewer =>
      { base with kind := "review", criterion := name criterion, reviewer := name reviewer }
    | .proof _ witness => { base with kind := "proof", witness := witness.native }
    | .proves witness => { base with kind := "proves", witness := witness.native }

/-- A subject's own reasons: its result's diagnostics that none of its requirements explains. -/
private def Index.subjectReasons (index : Index) (result : Validation.Result)
    (required : Array Realizations.RequirementKey) : Array Reason :=
  let explained := required.flatMap fun key =>
    (index.requirements[key]?.map (·.result.diagnostics)).getD #[]
  if result.complete then #[] else reasons (result.diagnostics.filter (!explained.contains ·))

private def Index.realization (index : Index) (report : Realizations.Report.RealizationReport) :
    Realization :=
  let value := report.value
  {
    key := value.key, system := value.context.system, planned := value.isPlanned
    slug := index.slugs.getD value.key ""
    language := ((realizationLanguage report).toString (escape := false))
    project := (value.context.project.toString (escape := false))
    role := (value.key.role.toString (escape := false))
    declarations := value.declarations.map (·.object.native)
    documents := value.documents.map index.document
    status := statusText report.result.status
    localComplete := report.result.localComplete
    requirements := value.requirements.map index.requirement
    reasons := index.subjectReasons report.result value.requirements
  }

private def Index.link (index : Index) (assessed : Realizations.Report.TranslationReport) :
    Link :=
  let value := assessed.value
  let assessedClaims := index.claimsByLink.getD value.key #[]
  let claims := assessedClaims.map fun claim =>
    {
      name := (claim.value.key.name.toString (escape := false))
      interpretation := claim.value.interpretation
      assumptions := claim.value.assumptions
      status := statusText claim.result.status
      reviewOutOfDate := index.reviewOutOfDate claim.value.required
      reviewers := index.reviewers claim.value.required
      requirements := claim.value.required.map index.requirement
    }
  {
    key := value.key
    coverageResult := assessed.coverageResult.map ProjectionResult.ofResult
    correspondenceResult := assessed.correspondenceResult.map ProjectionResult.ofResult
    blockedByCount := assessed.result.blockedBy.size
    name := displayLinkName value
    kind := value.kind.wireName
    source := value.source.map index.address
    target := value.target.map index.address
    status := statusText assessed.result.status
    localComplete := assessed.result.localComplete
    hasCorrespondenceContract := assessed.hasCorrespondenceContract
    correspondenceComplete := assessed.correspondenceResult.any (·.complete)
    reviewOutOfDate := index.reviewOutOfDate value.required
    reviewers := index.reviewers value.required
    claims
    requirements := value.required.map index.requirement
    reasons := index.subjectReasons assessed.result
      (value.required ++ assessedClaims.flatMap (·.value.required))
  }

/-- Requirements outside `own` reached from them through unfinished prerequisites. -/
private def Index.prerequisites (index : Index) (own : Array Realizations.RequirementKey) :
    Array Requirement := Id.run do
  let ownSet := own.foldl (fun set key => set.insert key) ({} : Std.HashSet Realizations.RequirementKey)
  let mut seen := ownSet
  let mut pending := own.toList
  let mut found : Array Realizations.RequirementKey := #[]
  while true do
    match pending with
    | [] => break
    | key :: rest =>
      pending := rest
      let next := (index.requirements[key]?.map (·.result.blockedBy)).getD #[]
      for dependency in next do
        unless seen.contains dependency do
          seen := seen.insert dependency
          found := found.push dependency
          pending := dependency :: pending
  return found.map index.requirement

/-- Index witnesses in report order using exact realization keys, before projecting to slugs. -/
private def checkedThroughIndex (completeKeys : Std.HashSet Realizations.RealizationKey)
    (links : Array Realizations.Report.TranslationReport) (owner : Name) :
    Std.HashMap Realizations.RealizationKey (Array String) := Id.run do
  let keysOnNode (ends : Array Translations.Endpoint) := ends.filterMap fun ep =>
    if ep.role == .semantic && ep.realization.node == owner then some ep.realization else none
  let mut witnesses := {}
  for link in links do
    if !(link.correspondenceResult.any (·.complete)) then continue
    let tr := link.value
    let name := displayLinkName tr
    for key in witnessedEndpoints completeKeys.contains (keysOnNode tr.source) (keysOnNode tr.target) do
      witnesses := witnesses.alter key fun names => some ((names.getD #[]).push name)
  return witnesses

/-- The display projection for one node label. -/
def Index.node (index : Index) (label : Name) : Node :=
  let own := index.realizationsByNode.getD label #[]
  let linkReports := index.linksByNode.getD label #[]
  let ownKeys := own.flatMap (·.value.requirements) ++ linkReports.flatMap (·.value.required) ++
    linkReports.flatMap fun link => (index.claimsByLink.getD link.value.key #[]).flatMap (·.value.required)
  let realizations := if linkReports.isEmpty then own.map index.realization else
    let completeKeys := own.foldl (init := ({} : Std.HashSet Realizations.RealizationKey)) fun set row =>
      if row.result.complete then set.insert row.value.key else set
    let witnesses := checkedThroughIndex completeKeys linkReports label
    own.map fun report =>
      let checkedThrough := if report.result.status == .unassessed && report.value.requirements.isEmpty then
        witnesses[report.value.key]?.getD #[] else #[]
      { index.realization report with checkedThrough }
  let links := linkReports.map index.link
  { realizations, links, views := views realizations links (label.toString (escape := false))
    prerequisites := index.prerequisites ownKeys }

/-! ## Why not complete?

The answer to "why is this realization or link not complete?", for a reader and an
agent alike: `vbp query why-not-complete <label>` prints these records, and the
page renders the same records. Each explanation lists the requirements that are not
complete, the one to act on first at the top: a requirement whose own evidence is
missing, then the members of a cycle, then requirements waiting only on
prerequisites elsewhere. Each says why in the registry's stable codes and names
what it waits on, by an address the agent can look up next.
-/

/-- Why one realization or link of a node is not complete. -/
structure Explanation where
  /-- `realization` or `link`. A link explains its claims' requirements too. -/
  kind : String
  /-- The realization's slug, or the link's name. -/
  name : String
  status : String
  /-- Local evidence passed; only prerequisites are open. -/
  localComplete : Bool := false
  /-- Reasons on the subject itself, beyond its requirements. -/
  reasons : Array Reason := #[]
  /-- Its requirements that are not complete, the one to act on first at the top. -/
  blocking : Array Requirement := #[]
  /-- Where their chains end: requirements, here or on other nodes, whose own
  evidence fails or that sit in a cycle, reached through what `blocking` waits on.
  The first is where to start. Empty when `blocking` already ends every chain. -/
  causes : Array Requirement := #[]
  /-- Where to act first: an open requirement here whose own evidence fails, else
  where the first chain ends, else the first open requirement. -/
  start : Option RequirementRef := none
  /-- When nothing above explains the status: `no-requirements` (nothing checks it)
  or `unchecked-content` (some selected content has no check). -/
  note : String := ""
deriving Inhabited, Repr, BEq, ToJson, FromJson

/-- The order to act in: own evidence first, then cycles, then prerequisites elsewhere. -/
private def actionRank (requirement : Requirement) : Nat :=
  if requirement.inCycle then 1
  else if requirement.localStatus != "complete" then 0
  else 2

def blocking (requirements : Array Requirement) : Array Requirement :=
  let open_ := requirements.filter (·.status != "complete")
  (List.range 3).toArray.flatMap fun rank => open_.filter (actionRank · == rank)

/-- Where a requirement's own evidence fails, or it sits in a cycle: a chain ends there. -/
private def endsChain (requirement : Requirement) : Bool :=
  requirement.inCycle || requirement.localStatus != "complete"

/-- Follow what `blocking` waits on through `known` requirements to where each chain
ends, in the order reached. -/
private def causes (known : Array Requirement) (blocking : Array Requirement) : Array Requirement := Id.run do
  let byRef := known.foldl (init := ({} : Std.HashMap RequirementRef Requirement)) fun map r =>
    if map.contains r.ref then map else map.insert r.ref r
  let mut seen : Std.HashSet RequirementRef := blocking.foldl (·.insert ·.ref) {}
  let mut queue := blocking.flatMap (·.waitsOn)
  let mut next := 0
  let mut found : Array Requirement := #[]
  while h : next < queue.size do
    let ref := queue[next]
    next := next + 1
    if seen.contains ref then continue
    seen := seen.insert ref
    let some requirement := byRef[ref]? | continue
    if requirement.status == "complete" then continue
    if endsChain requirement then found := found.push requirement
    queue := queue ++ requirement.waitsOn
  return found

private def explanation (node : Node) (kind name status : String) (localComplete : Bool)
    (reasons : Array Reason) (requirements : Array Requirement) : Option Explanation := Id.run do
  if status == "complete" then return none
  let blocking := blocking requirements
  let known := node.realizations.flatMap (·.requirements) ++ node.links.flatMap (fun link =>
    link.requirements ++ link.claims.flatMap (·.requirements)) ++ node.prerequisites
  let note :=
    if !blocking.isEmpty || !reasons.isEmpty then ""
    else if requirements.isEmpty then "no-requirements"
    else "unchecked-content"
  let causes := causes known blocking
  let start := (blocking.find? (actionRank · == 0)).orElse (fun _ => causes[0]?) |>.orElse (fun _ => blocking[0]?)
  return some { kind, name, status, localComplete, reasons, blocking, causes, note, start := start.map (·.ref) }

/-- A realization checked through its links has nothing to explain: its
`checkedThrough` names the links that vouch for it. -/
def Node.explainRealization? (node : Node) (realization : Realization) : Option Explanation :=
  if !realization.checkedThrough.isEmpty then none else
  explanation node "realization" realization.slug realization.status realization.localComplete
    realization.reasons realization.requirements

def Node.explainLink? (node : Node) (link : Link) : Option Explanation :=
  explanation node "link" link.name link.status link.localComplete link.reasons
    (link.requirements ++ link.claims.flatMap (·.requirements))

/-- Why each of the node's realizations and links that is not complete is not. -/
def Node.explanations (node : Node) : Array Explanation :=
  node.realizations.filterMap node.explainRealization? ++ node.links.filterMap node.explainLink?

end Informal.RealizationDisplay
