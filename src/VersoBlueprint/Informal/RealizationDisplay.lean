/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Translations

/-!
A node's realizations and the links between them, shaped for display: cards,
popups, the graph, and the comparison view.

The admitted registry supplies standing, requirement results, and the links
that witness a linked realization. Display adds readable slugs and metadata.
-/

namespace Informal.RealizationDisplay

open Lean

/-- A realization's address: its node's label and its slug within that node. -/
structure Address where
  key : Realizations.RealizationKey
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
  /-- Exact registry identity for joins and explanations. -/
  key : Realizations.RequirementKey
  node : String
  /-- `realization`, `declaration`, `link` or `claim`. -/
  kind : String
  /-- The realization's or the link's slug. -/
  subject : String
  /-- The declaration of a `declaration` requirement. -/
  declaration : String := ""
  /-- The name of the link of a `link` or `claim` requirement. -/
  link : String := ""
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
  status : Validation.Status
  /-- Its result on its own evidence, whatever its prerequisites' state. -/
  localStatus : Validation.Status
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
  key : Realizations.RealizationKey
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
  /-- The registry's standing for this realization. -/
  standing : Validation.Standing
  requirements : Array Requirement := #[]
  /-- Reasons on the realization itself, beyond its requirements' own. -/
  reasons : Array Reason := #[]
  /-- When nothing checks it, the complete links that tie it to a complete
  realization of its node, such as a reviewed correspondence between a reader's
  statement and a checked Lean statement. Empty otherwise. -/
  checkedThrough : Array String := #[]
  /-- Captured from the node's own Lean code, which the heading mark checks. An
  authored Lean alternative is not. -/
  ordinaryNative : Bool := false
  /-- Captured from the node's own Blueprint blocks, such as the prose its card
  renders, rather than authored. -/
  generated : Bool := false
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- A named claim of a link, such as "the prose statement corresponds to the Lean one". -/
structure Claim where
  name : String
  interpretation : String
  assumptions : Array String := #[]
  standing : Validation.Standing
  /-- Reviewers named by the claim's required reviews. -/
  reviewers : Array String := #[]
  requirements : Array Requirement := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- A directed relation between realizations, such as a proof proving a statement. -/
structure Link where
  key : Realizations.TranslationKey
  coverageResult : Option Validation.Status := none
  correspondenceResult : Option Validation.Status := none
  name : String
  /-- The link's address on the pages of its nodes, such as `formalization-statement`:
  a slug of its name, unique among links. -/
  slug : String
  /-- The translation kind, such as `proves` or `correspondence`. -/
  kind : String
  source : Array Address := #[]
  target : Array Address := #[]
  standing : Validation.Standing
  /-- The link has an attached claim or a required correspondence review. -/
  hasCorrespondenceContract : Bool := false
  /-- Reviewers named by the link's own required reviews. -/
  reviewers : Array String := #[]
  claims : Array Claim := #[]
  /-- The link's own requirements; its claims hold theirs. -/
  requirements : Array Requirement := #[]
  /-- Reasons on the link itself, beyond its requirements' own. -/
  reasons : Array Reason := #[]
deriving Inhabited, Repr, BEq, ToJson, Quote

private structure LinkJson extends Link
  deriving FromJson

instance : FromJson Link where
  fromJson? json := do
    discard <| json.getObjVal? "coverageResult"
    discard <| json.getObjVal? "correspondenceResult"
    return (← fromJson? (α := LinkJson) json).toLink

/-- One way to read a node: its realizations in one language. A reader switches a
card, or a whole page, between views; an agent asks for one by language. -/
structure View where
  language : String
  /-- Slugs of the node's realizations in this language, in key order. -/
  realizations : Array String := #[]
  /-- The minimum standing among the realizations in this view. -/
  standing : Validation.Standing
  /-- The role of the realization with the minimum standing, when they disagree. -/
  role : String := ""
  /-- For a `linked` view, the links that tie its realizations to checked content. -/
  through : Array String := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- A requested proof with no witness. The names point to the checked
specifications without making their spelling part of the proof contract. -/
structure ProofTarget extends Requirement where
  specifications : Array String := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- Everything a node shows about its realizations. Empty when nothing was captured. -/
structure Node where
  realizations : Array Realization := #[]
  /-- Links with an endpoint among this node's realizations. -/
  links : Array Link := #[]
  /-- The views a reader can switch between, Lean first. Empty when the node has
  nothing beyond its Lean code and informal text, so it offers no switch. -/
  views : Array View := #[]
  /-- Checked proof requests without a witness. They do not create realizations. -/
  proofTargets : Array ProofTarget := #[]
  /-- Requirements elsewhere that the node's open requirements wait on, directly
  or through others: enough to follow every chain to where it ends. -/
  prerequisites : Array Requirement := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- Informal text: the block's prose, TeX or Markdown it was imported from, or prose
with no captured document, such as a stub proof (`prose`, `realizationLanguage`'s
fallback). The block already shows it, so it is a view only when a link touches it. -/
def informalLanguage (language : String) : Bool :=
  language == "verso" || language == "tex" || language == "markdown" || language == "prose"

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
    let standing := if mine.isEmpty then .unassessed else
      mine.foldl (fun worst row => worst.worst row.standing) Validation.Standing.complete
    let agree := mine.all fun r => r.standing == standing
    let role := if agree then "" else ((mine.find? (·.standing == standing)).map (·.role)).getD ""
    let through := if standing != .linked then #[] else Id.run do
      let mut seen : Std.HashSet String := {}
      let mut through := #[]
      for row in mine do
        for name in row.checkedThrough do
          if !seen.contains name then
            seen := seen.insert name
            through := through.push name
      return through
    { language, realizations := mine.map (·.slug), standing, role, through }

/-- A link's requirements, with its claims'. -/
def Link.allRequirements (link : Link) : Array Requirement :=
  link.requirements ++ link.claims.flatMap (·.requirements)

/-- The reviewers whose required review is not complete yet. -/
def pendingReviewers (requirements : Array Requirement) : List String :=
  (requirements.filter (fun r => r.kind == "review" && r.status != .complete)).toList.map (·.reviewer)
    |>.eraseDups

/-- An open standing for a subject with these requirements: it is not settled.
`complete` and `linked` are settled. `unassessed` is open only when something is
required: a subject with no requirements makes no claim, but one whose required
checks have no evidence yet is an obligation not met. -/
private def isOpen (standing : Validation.Standing) (requirements : Array Requirement) : Bool :=
  match standing with
  | .complete | .linked => false
  | .unassessed => !requirements.isEmpty
  | _ => true

/-- Whether a translation key is one the project's translation policy generated. -/
def isPolicyObligationKey (key : Realizations.TranslationKey) : Bool :=
  Realizations.policyObligationNamespace.isPrefixOf key.name

/-- A link the project's translation policy generated, with no claims or requirements
of its own. It only records that a formalization should exist, so its standing is its
target's, which the target's own mark or entry already says. -/
def Link.generated (link : Link) : Bool :=
  isPolicyObligationKey link.key && link.claims.isEmpty && link.requirements.isEmpty

/-- The node's open realizations, except the ordinary native ones that the node's
mark already covers. An authored Lean alternative is a claim beside the mark. -/
def Node.openRealizations (node : Node) : Array Realization :=
  node.realizations.filter fun r => !r.ordinaryNative && isOpen r.standing r.requirements

/-- The links touching `owner`'s realizations that its card shows, open or not, except
those the mark already covers: generated links, and links without reviews whose every
semantic end is one of `owner`'s ordinary native realizations, such as its Lean proof
proving its Lean statement. A review is never covered: the mark checks code, not
reviews. Context ends only feed a review, so they do not decide this. -/
def Node.cardLinks (node : Node) (owner : String) : Array Link :=
  let coveredByMark (address : Address) := address.node == owner &&
    node.realizations.any fun r => r.slug == address.slug && r.ordinaryNative
  node.links.filter fun link =>
    !link.generated &&
      (link.allRequirements.any (·.kind == "review") ||
        !((link.source ++ link.target).filter (·.role == .semantic)).all coveredByMark)

/-- Whether a link is open: its standing is not complete. -/
def Link.stillOpen (link : Link) : Bool :=
  isOpen link.standing link.allRequirements

/-- The links `owner`'s card shows (`cardLinks`) that are open. -/
def Node.openLinks (node : Node) (owner : String) : Array Link :=
  (node.cardLinks owner).filter (·.stillOpen)

/-- How many claims are open beside the node's mark. -/
def Node.openClaimCount (node : Node) (owner : String) : Nat :=
  node.openRealizations.size + (node.openLinks owner).size

/-- ASCII letters, digits, `_` and `-`, lower-cased unless `keepCase`; every other
run becomes one `-`. -/
private def slugPart (text : String) (keepCase := false) : String := Id.run do
  let mut out := ""
  for c in text.toList do
    let c := if keepCase then c else c.toLower
    if c.isAlphanum && c.toNat < 128 || c == '_' then
      out := out.push c
    else if !out.isEmpty && !out.endsWith "-" then
      out := out.push '-'
  return if out.endsWith "-" then (out.dropEnd 1).toString else out

/-- The admitted registry with display-specific indexes built once per capture. -/
structure Index where
  registry : Translations.Registry
  slugs : Std.HashMap Realizations.RealizationKey String := {}
  /-- Realizations captured from the nodes' own blocks rather than authored. -/
  generated : Std.HashSet Realizations.RealizationKey := {}
  /-- Requirements whose selected review was made for different content. -/
  staleReviews : Std.HashSet Realizations.RequirementKey := {}
  /-- A node at the source of each link, to look the link up by. -/
  linkNodes : Std.HashMap Realizations.TranslationKey Name := {}
  evidence : Std.HashMap Realizations.RequirementKey (Array Evidence) := {}
  /-- Each link's slug: its name's, in its case, numbered when two links share one. -/
  linkSlugs : Std.HashMap Realizations.TranslationKey String := {}
  realizationsByNode : Std.HashMap Name (Array Realizations.Realization) := {}
  specificationNames : Std.HashMap Realizations.RealizationKey (Array Name) := {}
  proofTargets : Std.HashMap Name (Array Realizations.RequirementKey) := {}
  linksByNode : Std.HashMap Name (Array Translations.Translation) := {}

/-- Use the formal system, or the first selected document format for prose. -/
private def realizationLanguage (registry : Translations.Registry) (value : Realizations.Realization) : Name :=
  (value.context.system.orElse fun _ => value.documents.findSome? fun key =>
    (registry.document? key).map (·.format)).getD `prose

/-- An unmet generated policy obligation with no authored claims or requirements
represents planned work surfaced by frontier actions. -/
private def isUnmetPolicyObligation (registry : Translations.Registry) (tr : Translations.Translation) : Bool :=
  isPolicyObligationKey tr.key && tr.required.isEmpty && (registry.claimsForTranslation tr.key).isEmpty &&
    tr.target.any fun ep => !(registry.realization? ep.realization).any (! ·.isPlanned)

private def displayLinkName (tr : Translations.Translation) : String :=
  if isPolicyObligationKey tr.key then
    let roles := Realizations.canonical (tr.target.map (·.realization.role))
    if roles.isEmpty then tr.kind.wireName
    else s!"{tr.kind.wireName} ({String.intercalate ", " (roles.toList.map (·.toString (escape := false)))})"
  else
    tr.key.name.toString (escape := false)

private def outcomeText : Validation.Outcome → String
  | .passed => "passed"
  | .failed => "failed"
  | .unavailable => "unavailable"
  | .notApplicable => "notApplicable"

private def evidenceOf (registry : Translations.Registry) (value : Validation.Evidence)
    (selected : Bool) : Evidence :=
  let suitability : Option (Option String) := do
    let contract ← registry.requirement? value.requirement
    let binding ← registry.bindingFor value.requirement
    return value.mismatch? contract binding
  let mismatch := suitability.join.getD ""
  let current := suitability == some none
  match value.observation with
  | .check o =>
    { kind := "check", outcome := outcomeText o.outcome, current, mismatch, assumptions := o.assumptions }
  | .proof o =>
    { kind := "proof", outcome := outcomeText o.outcome, current, mismatch, assumptions := o.assumptions }
  | .review o =>
    { kind := "review", outcome := outcomeText o.outcome, current, mismatch, selected
      reviewer := o.reviewer.toString (escape := false), note := o.explanation }

def Index.build (registry : Translations.Registry)
    (specificationNames : Std.HashMap Realizations.RealizationKey (Array Name) := {}) : Index := Id.run do
  let sorted := registry.realizations.qsort (fun a b => compare a.key b.key == .lt)
  let mut slugs : Std.HashMap Realizations.RealizationKey String := {}
  let mut baseCounts : Std.HashMap (Name × String) Nat := {}
  let mut assignedSlugs : Std.HashSet (Name × String) := {}
  for realization in sorted do
    let base := s!"{slugPart ((realizationLanguage registry realization).toString (escape := false))}.{slugPart (realization.key.role.toString (escape := false))}"
    let mut count := baseCounts.getD (realization.key.node, base) 0 + 1
    let mut slug := if count == 1 then base else s!"{base}-{count}"
    while assignedSlugs.contains (realization.key.node, slug) do
      count := count + 1
      slug := s!"{base}-{count}"
    baseCounts := baseCounts.insert (realization.key.node, base) count
    assignedSlugs := assignedSlugs.insert (realization.key.node, slug)
    slugs := slugs.insert realization.key slug
  let mut staleReviews : Std.HashSet Realizations.RequirementKey := {}
  let mut evidence : Std.HashMap Realizations.RequirementKey (Array Evidence) := {}
  for value in registry.evidence do
    let selected := (registry.selectedReview value.requirement).toOption == some (some value.id)
    let shown := evidenceOf registry value selected
    if selected && shown.mismatch == Realizations.DiagnosticCode.staleContent then
      staleReviews := staleReviews.insert value.requirement
    evidence := evidence.alter value.requirement fun found => some ((found.getD #[]).push shown)
  let realizationsByNode := sorted.foldl (init := {}) fun map value =>
    map.alter value.key.node fun found => some ((found.getD #[]).push value)
  let mut linkSlugs : Std.HashMap Realizations.TranslationKey String := {}
  let mut assignedLinkSlugs : Std.HashSet String := {}
  for link in registry.translations.qsort (fun a b => compare a.key b.key == .lt) do
    let base := match slugPart (displayLinkName link) (keepCase := true) with | "" => "link" | base => base
    let mut count := 1
    let mut slug := base
    while assignedLinkSlugs.contains slug do
      count := count + 1
      slug := s!"{base}-{count}"
    assignedLinkSlugs := assignedLinkSlugs.insert slug
    linkSlugs := linkSlugs.insert link.key slug
  let mut linkNodes : Std.HashMap Realizations.TranslationKey Name := {}
  let mut linksByNode : Std.HashMap Name (Array Translations.Translation) := {}
  for link in registry.translations do
    let endpoints := link.source ++ link.target
    if let some endpoint := endpoints[0]? then
      linkNodes := linkNodes.insert link.key endpoint.realization.node
    unless isUnmetPolicyObligation registry link do
      for node in Realizations.canonical (endpoints.map (·.realization.node)) do
        linksByNode := linksByNode.alter node fun found => some ((found.getD #[]).push link)
  let generated := registry.contributions.realizations.foldl (init := {}) fun keys record =>
    if record.provenance.generated then keys.insert record.value.key else keys
  let proofTargets : Std.HashMap Name (Array Realizations.RequirementKey) :=
    registry.proofTargets.foldl (init := {}) fun out request =>
      match request.subject.realization? with
      | some key => out.alter key.node fun found => some ((found.getD #[]).push request)
      | none => out
  return { registry, slugs, generated, staleReviews, linkNodes, evidence, linkSlugs, realizationsByNode, linksByNode, proofTargets, specificationNames }

private def Index.address (index : Index) (endpoint : Translations.Endpoint) : Address :=
  { key := endpoint.realization
    system := ((index.registry.realization? endpoint.realization).map (·.context.system)).getD
      (Realizations.expectedSystem? endpoint.realization.format).join
    node := endpoint.realization.node.toString (escape := false)
    slug := index.slugs.getD endpoint.realization ""
    role := endpoint.role }

/-- Reviewers named by required reviews. -/
private def Index.reviewers (index : Index) (required : Array Realizations.RequirementKey) :
    Array String :=
  required.filterMap fun key => do
    let requirement ← index.registry.requirement? key
    match requirement.expected with
    | .review _ reviewer => some (reviewer.toString (escape := false))
    | _ => none

/-- The file name in a document path, before any `#` selection suffix. -/
private def documentName (path : String) : String :=
  let file := (path.splitOn "#").headD path
  (file.splitOn "/").getLastD file

/-- Content Blueprint renders itself, so its text is not copied: Lean code, and the
Verso prose of the node's own block, which is the captured realization its own project
produced (`ownBlock`). An alternative from another origin has no block, so its text is
copied. -/
private def rendersOwnContent (system format : Option Name) (ownBlock : Bool) : Bool :=
  system == some `lean || (ownBlock && format == some `verso)

private def Index.document (index : Index) (ownBlock : Bool) (key : Realizations.DocumentKey) :
    Document :=
  let document? := index.registry.document? key
  let text := if rendersOwnContent key.context.system (document?.map (·.format)) ownBlock then "" else
    (document?.map (·.text)).getD ""
  { name := documentName key.path, format := (document?.map (·.format)).getD .anonymous, text }

private def Index.ref (index : Index) (key : Realizations.RequirementKey) : RequirementRef :=
  let name (n : Name) := n.toString (escape := false)
  let linkNode (link : Realizations.TranslationKey) := (index.linkNodes[link]?.map name).getD ""
  let linkSlug (link : Realizations.TranslationKey) := index.linkSlugs.getD link ""
  let linkName (link : Realizations.TranslationKey) :=
    ((index.registry.translation? link).map displayLinkName).getD (name link.name)
  match key.subject with
  | .realization realization =>
    { key, node := name realization.node, kind := "realization", subject := index.slugs.getD realization realization.address,
      name := name key.name }
  | .declaration realization object =>
    { key, node := name realization.node, kind := "declaration", subject := index.slugs.getD realization "",
      declaration := object.native, name := name key.name }
  | .translation link =>
    { key, node := linkNode link, kind := "link", subject := linkSlug link, link := linkName link,
      name := name key.name }
  | .claim claim =>
    { key, node := linkNode claim.translation, kind := "claim", subject := linkSlug claim.translation,
      link := linkName claim.translation, claim := name claim.name, name := name key.name }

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

private def Index.requirement (index : Index) (key : Realizations.RequirementKey) : Requirement :=
  let name (n : Name) := n.toString (escape := false)
  let ref := index.ref key
  let declaration := ref.declaration
  match index.registry.requirement? key with
  | none =>
    { ref, name := name key.name, kind := "", declaration, status := .unassessed, localStatus := .unassessed }
  | some requirement =>
    let result := index.registry.resultForRequirement key
    let localResult := index.registry.localResult key
    let base : Requirement := {
      ref, name := name key.name, kind := "", declaration
      status := result.status
      localStatus := localResult.status
      reviewOutOfDate := index.staleReviews.contains key
      reasons := if localResult.complete then #[] else reasons localResult.diagnostics
      waitsOn := result.blockedBy.filter (· != key) |>.map index.ref
      inCycle := result.blockedBy.contains key
      evidence := index.evidence.getD key #[]
    }
    match requirement.expected with
    | .check validator => { base with kind := "check", validator := name validator }
    | .review criterion reviewer =>
      { base with kind := "review", criterion := name criterion, reviewer := name reviewer }
    | .proofTarget _ => { base with kind := "proof" }
    | .proof _ witness => { base with kind := "proof", witness := witness.native }
    | .proves witness => { base with kind := "proves", witness := witness.native }

/-- A subject's own reasons: its result's diagnostics that none of its requirements explains. -/
private def Index.subjectReasons (index : Index) (result : Validation.Result)
    (required : Array Realizations.RequirementKey) : Array Reason :=
  let explained := required.flatMap fun key =>
    (index.registry.resultForRequirement key).diagnostics
  if result.complete then #[] else reasons (result.diagnostics.filter (!explained.contains ·))

private def Index.realization (index : Index) (value : Realizations.Realization) : Realization :=
  let subject := Realizations.Subject.realization value.key
  let standing := index.registry.standingFor subject
  {
    key := value.key, system := value.context.system, planned := value.isPlanned
    slug := index.slugs.getD value.key ""
    language := (realizationLanguage index.registry value).toString (escape := false)
    project := value.context.project.toString (escape := false)
    role := value.key.role.toString (escape := false)
    declarations := value.declarations.map (·.object.native)
    documents := value.documents.map <| index.document <|
      index.generated.contains value.key && value.key.origin == value.context.project
    standing
    requirements := value.requirements.map index.requirement
    reasons := index.subjectReasons (index.registry.resultFor subject) value.requirements
    checkedThrough := if standing != .linked then #[] else
      (index.registry.linkedWitnessesFor value.key).filterMap fun key =>
        (index.registry.translation? key).map displayLinkName
    ordinaryNative := index.registry.isOrdinaryNativeRealization value.key
    generated := index.generated.contains value.key
  }

private def Index.link (index : Index) (value : Translations.Translation) : Link :=
  let subject := Realizations.Subject.translation value.key
  let attached := index.registry.claimsForTranslation value.key
  let claims := attached.map fun claim =>
    {
      name := claim.key.name.toString (escape := false)
      interpretation := claim.interpretation
      assumptions := claim.assumptions
      standing := index.registry.standingFor (.claim claim.key)
      reviewers := index.reviewers claim.required
      requirements := claim.required.map index.requirement
    }
  {
    key := value.key
    coverageResult := (index.registry.coverageResult value.key).map (·.status)
    correspondenceResult := (index.registry.correspondenceResult value.key).map (·.status)
    name := displayLinkName value
    slug := index.linkSlugs.getD value.key ""
    kind := value.kind.wireName
    source := value.source.map index.address
    target := value.target.map index.address
    standing := index.registry.standingFor subject
    hasCorrespondenceContract := index.registry.hasCorrespondenceContract value
    reviewers := index.reviewers value.required
    claims
    requirements := value.required.map index.requirement
    reasons := index.subjectReasons (index.registry.resultFor subject) (value.required ++ attached.flatMap (·.required))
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
      let next := (index.registry.resultForRequirement key).blockedBy
      for dependency in next do
        unless seen.contains dependency do
          seen := seen.insert dependency
          found := found.push dependency
          pending := dependency :: pending
  return found.map index.requirement

/-- The display projection for one node label. -/
def Index.node (index : Index) (label : Name) : Node :=
  let own := index.realizationsByNode.getD label #[]
  let incident := index.linksByNode.getD label #[]
  let targets := index.proofTargets.getD label #[]
  let ownKeys := targets ++ own.flatMap (·.requirements) ++ incident.flatMap (·.required) ++
    incident.flatMap fun link => (index.registry.claimsForTranslation link.key).flatMap (·.required)
  let realizations := own.map index.realization
  let links := incident.map index.link
  { realizations, links, views := views realizations links (label.toString (escape := false))
    proofTargets := targets.filterMap fun request => do
      let .realization key := request.subject | none
      let names := Realizations.canonical (index.specificationNames.getD key #[])
      return { toRequirement := index.requirement request, specifications := names.map Name.toString }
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
  /-- `realization`, `proof-target` or `link`. A link explains its claims' requirements too. -/
  kind : String
  /-- The realization's or the link's slug. -/
  name : String
  standing : Validation.Standing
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
  else if requirement.localStatus != .complete then 0
  else 2

def blocking (requirements : Array Requirement) : Array Requirement :=
  let open_ := requirements.filter (·.status != .complete)
  (List.range 3).toArray.flatMap fun rank => open_.filter (actionRank · == rank)

/-- Where a requirement's own evidence fails, or it sits in a cycle: a chain ends there. -/
private def endsChain (requirement : Requirement) : Bool :=
  requirement.inCycle || requirement.localStatus != .complete

/-- Follow what `blocking` waits on through `known` requirements to where each chain
ends, in the order reached. -/
private def causes (known : Array Requirement) (blocking : Array Requirement) : Array Requirement := Id.run do
  let byKey := known.foldl (init := ({} : Std.HashMap Realizations.RequirementKey Requirement)) fun map r =>
    if map.contains r.ref.key then map else map.insert r.ref.key r
  let mut seen : Std.HashSet Realizations.RequirementKey := blocking.foldl (·.insert ·.ref.key) {}
  let mut queue := blocking.flatMap (·.waitsOn)
  let mut next := 0
  let mut found : Array Requirement := #[]
  while h : next < queue.size do
    let key := queue[next].key
    next := next + 1
    if seen.contains key then continue
    seen := seen.insert key
    let some requirement := byKey[key]? | continue
    if requirement.status == .complete then continue
    if endsChain requirement then found := found.push requirement
    queue := queue ++ requirement.waitsOn
  return found

private def explanation (node : Node) (kind name : String) (standing : Validation.Standing)
    (reasons : Array Reason) (requirements : Array Requirement) : Option Explanation := Id.run do
  if standing == .complete then return none
  let blocking := blocking requirements
  let known := node.proofTargets.map (·.toRequirement) ++ node.realizations.flatMap (·.requirements) ++ node.links.flatMap (fun link =>
    link.requirements ++ link.claims.flatMap (·.requirements)) ++ node.prerequisites
  let note :=
    if !blocking.isEmpty || !reasons.isEmpty then ""
    else if requirements.isEmpty then "no-requirements"
    else "unchecked-content"
  let causes := causes known blocking
  let start := (blocking.find? (actionRank · == 0)).orElse (fun _ => causes[0]?) |>.orElse (fun _ => blocking[0]?)
  return some { kind, name, standing, reasons, blocking, causes, note, start := start.map (·.ref) }

/-- A realization checked through its links has nothing to explain: its
`checkedThrough` names the links that vouch for it. -/
def Node.explainRealization? (node : Node) (realization : Realization) : Option Explanation :=
  if realization.standing == .linked then none else
  explanation node "realization" realization.slug realization.standing
    realization.reasons realization.requirements

def Node.explainLink? (node : Node) (link : Link) : Option Explanation :=
  explanation node "link" link.slug link.standing link.reasons
    (link.requirements ++ link.claims.flatMap (·.requirements))

/-- Why each of the node's realizations and links that is not complete is not. -/
def Node.explanations (node : Node) : Array Explanation :=
  node.realizations.filterMap node.explainRealization? ++ node.links.filterMap node.explainLink? ++
    node.proofTargets.filterMap fun request => do
      let .realization key := request.ref.key.subject | none
      explanation node "proof-target" key.address .missing #[] #[request.toRequirement]

end Informal.RealizationDisplay
