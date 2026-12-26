/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Realizations.Completion

public section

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

/-- A requirement's address in readers' terms: the subject it constrains and its
name. `node` is the label to look the subject up by: a realization's node, or a
node at the source of a link. -/
structure RequirementRef where
  /-- Exact registry identity for joins and explanations. -/
  key : Realizations.RequirementKey
  node : String
  /-- `realization`, `declaration`, `link` or `claim`. -/
  kind : String
  /-- The realization's slug, or the link's `address`. -/
  subject : String
  /-- The display name of the link of a `link` or `claim` requirement. -/
  link : String := ""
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
  /-- For a declaration of the wrong type, the requested proposition and the declared
  type. Neither says that anything was proved. -/
  expected : String := ""
  actual : String := ""
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

abbrev Evidence := Frontier.EvidenceRow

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
  documents : Array RealizationDocuments.Selection := #[]
  /-- The registry's standing for this realization. -/
  standing : Validation.Standing
  requirements : Array Requirement := #[]
  /-- Reasons on the realization itself, beyond its requirements' own. -/
  reasons : Array Reason := #[]
  /-- When nothing checks it, the addresses of the complete links that tie it to a
  complete realization of its node, such as a reviewed correspondence between a
  reader's statement and a checked Lean statement. The node's `links` hold each one,
  with its name, which two links can share. Empty otherwise. -/
  checkedThrough : Array String := #[]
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
  /-- Its stable address (`linkAddress`). `name` is for display and need not be unique. -/
  address : String
  coverageResult : Option Validation.Status := none
  correspondenceResult : Option Validation.Status := none
  name : String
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

def Link.fromJsonValue? (json : Json) : Except String Link := do
  discard <| json.getObjVal? "coverageResult"
  discard <| json.getObjVal? "correspondenceResult"
  return (← fromJson? (α := LinkJson) json).toLink

instance : FromJson Link where
  fromJson? := Link.fromJsonValue?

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
  /-- For a `linked` view, the addresses of the links that tie its realizations to
  checked content. -/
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
  /-- Checked proof requests without a witness. They do not create realizations. -/
  proofTargets : Array ProofTarget := #[]
  /-- Requirements elsewhere that the node's open requirements wait on, directly
  or through others: enough to follow every chain to where it ends. -/
  prerequisites : Array Requirement := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- Informal text: the block's prose, or TeX or Markdown it was imported from. The
block already shows it, so it is a view only when a link touches it. -/
def informalLanguage (language : String) : Bool :=
  language == "verso" || language == "tex" || language == "markdown"

/-- Derive language choices on demand. Only exact endpoints can make
informal text visible. Slugs and label spellings are presentation data. -/
def Node.views (node : Node) : Array View := Id.run do
  let realizations := node.realizations
  let links := node.links
  let mut linked : Std.HashSet Realizations.RealizationKey := {}
  for link in links do
    for address in link.source ++ link.target do
      linked := linked.insert address.key
  let linkedLanguages := realizations.foldl (init := ({} : Std.HashSet String)) fun seen row =>
    if linked.contains row.key then seen.insert row.language else seen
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
        for address in row.checkedThrough do
          if !seen.contains address then
            seen := seen.insert address
            through := through.push address
      return through
    { language, realizations := mine.map (·.slug), standing, role, through }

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

/-- One relation as named on this card, including policies visible only in open work. -/
private structure CardRelation where
  row : Frontier.RelationIncidence
  title : String
  address : Thunk String

/-- Ephemeral joins over a project snapshot. Construct once for a batch of node queries. -/
structure Index extends Frontier.Lookup where
  slugs : NameMap (Thunk (Std.HashMap Realizations.RealizationKey String))
  realizationsByNode : NameMap (Array Frontier.RealizationRow)
  linkedByNode : NameMap (Array Frontier.RelationIncidence)
  private cardRelations : Thunk (NameMap (Array CardRelation))
  proofTargets : NameMap (Array Frontier.ProofRequest)

private def realizationLanguage (row : Frontier.RealizationRow) : Name :=
  (row.system <|> row.externalFormat? <|> row.documents[0]?.map RealizationDocuments.Selection.format).getD `prose

/-- Whether a relation says something of its own: an author wrote it, or its policy
requires or claims something. Any other policy relation only asks for code. -/
private def isStated (tr : Frontier.RelationIncidence) : Bool :=
  !tr.key.isPolicy || !tr.required.isEmpty || !tr.claims.isEmpty

/-- A policy with no selected contract or claim describes work to create a
target. A check about the same subject does not select that check. -/
def Index.hasLink (index : Index) (tr : Frontier.RelationIncidence) : Bool :=
  isStated tr ||
    tr.target.all fun ep => index.models[ep.realization]?.any (! ·.planned)

/-- Hex digits of a link address: short enough for a URL, and 48 bits, so two links of
one site share an address only by a collision `checkLinkAddresses` rejects. -/
def linkAddressLength : Nat := 12

/-- A link's address: the first `linkAddressLength` hex digits of the SHA-256 of its
typed key, so it does not change when other links are added, reordered or retired.
Card URLs, requirement references and queries all address a link by it. -/
def linkAddress (key : Realizations.TranslationKey) : String :=
  String.ofList ((SHA256.text (Validation.BindingEncoding.translationKey key).compress).toList.take linkAddressLength)

/-- Reject a site whose relations include two links with one address, naming both.
Generation checks this once. Readers of a saved site rely on it. -/
def checkLinkAddresses (relations : Array Frontier.RelationIncidence) : Except String Unit := do
  let mut seen : Std.HashMap String Realizations.TranslationKey := {}
  for row in relations do
    let address := linkAddress row.key
    if let some other := seen[address]? then
      if other != row.key then
        throw s!"links {(toJson other).compress} and {(toJson row.key).compress} share the address {address}; rename one"
    seen := seen.insert address row.key

private def displayLinkName (tr : Frontier.RelationIncidence) : String :=
  match tr.key with
  | .authored _ name => name.toString (escape := false)
  | .policy _ =>
    let roles := Realizations.canonical (tr.target.map (·.realization.role))
    if roles.isEmpty then tr.kind.wireName
    else s!"{tr.kind.wireName} ({String.intercalate ", " (roles.toList.map (·.toString (escape := false)))})"

/-- Slug collisions are local to a node. Allocate suffixes in key order
only when a reader first needs an address on this node. -/
private def nodeSlugs (rows : Array Frontier.RealizationRow) :
    Std.HashMap Realizations.RealizationKey String := Id.run do
  let mut slugs : Std.HashMap Realizations.RealizationKey String := {}
  let mut baseCounts : Std.HashMap String Nat := {}
  let mut assignedSlugs : Std.HashSet String := {}
  for realization in rows do
    let base := s!"{slugPart ((realizationLanguage realization).toString (escape := false))}.{slugPart (realization.key.role.toString (escape := false))}"
    let mut count := baseCounts.getD base 0 + 1
    let mut slug := if count == 1 then base else s!"{base}-{count}"
    while assignedSlugs.contains slug do
      count := count + 1
      slug := s!"{base}-{count}"
    baseCounts := baseCounts.insert base count
    assignedSlugs := assignedSlugs.insert slug
    slugs := slugs.insert realization.key slug

  return slugs

private def Index.slug (index : Index) (key : Realizations.RealizationKey) (fallback : String) : String :=
  match index.slugs.get? key.node with
  | some table => table.get.getD key fallback
  | none => fallback

private def Index.address (index : Index) (endpoint : Translations.Endpoint) : Address :=
  { key := endpoint.realization
    system := (index.models[endpoint.realization]?.map (·.system)).getD
      (Realizations.expectedSystem? endpoint.realization.format).join
    node := endpoint.realization.node.toString (escape := false)
    slug := index.slug endpoint.realization ""
    role := endpoint.role }

/-- Reviewers named by required reviews. -/
private def Index.reviewers (index : Index) (required : Array Realizations.RequirementKey) :
    Array String :=
  required.filterMap fun key => do
    let requirement ← index.requirements[key]?
    match requirement.contract with
    | .review _ reviewer => some reviewer
    | _ => none

private def Index.ref (index : Index) (key : Realizations.RequirementKey) : RequirementRef :=
  let name (n : Name) := n.toString (escape := false)
  -- The node to look a link up by, and its display name.
  let linkNode (link : Realizations.TranslationKey) :=
    match link with
    | .authored _ id =>
      let first := index.relations[link]? >>= fun tr => tr.source[0]?
      ((first.map fun ep => name ep.realization.node).getD "", name id)
    | .policy o =>
      -- A retired policy still identifies its source and kind without a live row.
      (name o.source.node, (index.relations[link]?.map displayLinkName).getD o.translationKind.wireName)
  let title := match key with
    | .named _ id => name id
    | .policyReview _ criterion reviewer => s!"{name criterion} ({name reviewer})"
  match key.subject with
  | .realization realization =>
    { key, node := name realization.node, kind := "realization", subject := index.slug realization realization.address,
      name := title }
  | .declaration realization object =>
    { key, node := name realization.node, kind := "declaration", subject := index.slug realization "",
      declaration := object.native, name := title }
  | .translation link =>
    let (node, display) := linkNode link
    { key, node, kind := "link", subject := linkAddress link, link := display, name := title }
  | .claim claim =>
    let (node, display) := linkNode claim.translation
    { key, node, kind := "claim", subject := linkAddress claim.translation, link := display,
      claim := name claim.name, name := title }

/-- A Lean check's verdict, as its `ProvedStatus.reportJson` explanation gives it,
in a sentence. -/
private def verdictSentence? (report : Json) : Option String := do
  let verdict ← (report.getObjValAs? String "verdict").toOption
  let sorries := (report.getObjValAs? (Array Json) "knownSorry").toOption.getD #[]
  let field (entry : Json) (name : String) := (entry.getObjValAs? String name).toOption.getD ""
  let place (entry : Json) := match field entry "location" with
    | "statement" => "its statement"
    | "proof" => if (report.getObjValAs? Bool "definition").toOption == some true then "its body" else "its proof"
    | _ => "an unknown place"
  let places (entries : Array Json) := " and ".intercalate (entries.map place).toList.eraseDups
  let sentence (found : List String) := s!"Lean found sorry {", and ".intercalate found}."
  match verdict with
  | "incomplete" =>
    let found := [("direct", "in "), ("dependency", "through a dependency in ")].filterMap fun (origin, how) =>
      let entries := sorries.filter (field · "origin" == origin)
      if entries.isEmpty then none else some (how ++ places entries)
    -- A `sorry` of unknown origin need not be another one than those found.
    some <| sentence <| if !found.isEmpty then found else
      [s!"in {if sorries.isEmpty then "an unknown place" else places sorries}, directly or through a dependency"]
  | "unverified" => some "Lean could not verify all of it."
  | "missing" => some "The declaration is missing."
  | "axiom-like" => some "It is axiom-like: it has no body to check."
  | _ => none

/-- What unsuitable evidence means, by its code. The evidence's own text, such as a
reviewer's note, stays on the evidence (`Evidence.note`). -/
private def unsuitableSentence (code : String) : String :=
  if code == Realizations.DiagnosticCode.staleContent then
    "The selected review was recorded for other content."
  else if code == Realizations.DiagnosticCode.reviewNotAccepted then "The selected review did not accept it."
  else if code == Realizations.DiagnosticCode.checkNotPassed then "The check did not pass."
  else "Its evidence does not meet it."

/-- A diagnostic as reasons. Checkers report details inside their explanation:
dependency selection the dependencies it could not select, as a JSON array of
diagnostics, and Lean checks their verdict, as a JSON object. Until observations
carry structured details, read them back here.

Only a checker's report is parsed (`checkerReport?`), and each form only under the code
that its checker's result has.

Temporary: delete this parsing when checkers record structured details
(Wave 1 A.1, after N1c PR 2), and build the reasons from that data. -/
private def diagnosticReasons (d : Frontier.Issue) : Array Reason := Id.run do
  let plain := #[{ code := d.code, message := d.message : Reason }]
  unless d.message.startsWith Validation.undischargedMessage do return plain
  let unsuitable := #[{ code := d.code, message := unsuitableSentence d.code : Reason }]
  let some report := Validation.checkerReport? d.code d.message | return unsuitable
  let .ok detail := Json.parse report | return unsuitable
  match detail with
  | .arr items =>
    unless d.code == Realizations.DiagnosticCode.validationUnavailable do return unsuitable
    let nested := items.filterMap fun item => do
      let code ← (item.getObjValAs? String "code").toOption
      let message ← (item.getObjValAs? String "message").toOption
      let node := (item.getObjValAs? Name "node").toOption.map (·.toString (escape := false)) |>.getD ""
      return { code, message, node : Reason }
    return if nested.isEmpty then unsuitable else nested
  | report =>
    let field (name : String) := (report.getObjValAs? String name).toOption.getD ""
    if field "verdict" == "wrong-proposition" then
      unless d.code == Realizations.DiagnosticCode.wrongProof do return unsuitable
      return #[{ code := d.code, message := "The attached declaration has a different type."
                 expected := field "expected", actual := field "actual" }]
    return match verdictSentence? report with
    | some message => #[{ code := d.code, message }]
    | none => unsuitable

private def reasons (diagnostics : Array Frontier.Issue) : Array Reason :=
  diagnostics.flatMap diagnosticReasons

private def selectedStaleReview? (row : Frontier.RequirementRow) : Option Frontier.EvidenceRow :=
  row.evidence.find? fun e => e.selected && e.mismatch == Realizations.DiagnosticCode.staleContent

private def reviewIsOutOfDate (row : Frontier.RequirementRow) : Bool :=
  (selectedStaleReview? row).isSome

private def Index.requirement (index : Index) (key : Realizations.RequirementKey) : Requirement :=
  let ref := index.ref key
  let declaration := ref.declaration
  match index.requirements[key]? with
  | none =>
    -- Retired prerequisites remain addressable without a live contract.
    { ref, name := ref.name, kind := "", declaration, status := .unassessed, localStatus := .unassessed }
  | some row =>
    let base : Requirement := {
      ref, name := ref.name, kind := "", declaration
      status := row.status, localStatus := row.localStatus, evidence := row.evidence
      reviewOutOfDate := reviewIsOutOfDate row
      reasons := reasons row.issues
      waitsOn := row.blockedBy.filter (· != key) |>.map index.ref
      inCycle := row.blockedBy.contains key }
    match row.contract with
    | .check validator => { base with kind := "check", validator }
    | .review criterion reviewer => { base with kind := "review", criterion, reviewer }
    | .proofTarget => { base with kind := "proof" }
    | .proof witness => { base with kind := "proof", witness }
    | .proves witness => { base with kind := "proves", witness }

private def Index.realization (index : Index) (row : Frontier.RealizationRow) : Realization := {
  key := row.key, system := row.system, planned := row.planned
  slug := index.slug row.key ""
  language := (realizationLanguage row).toString (escape := false)
  project := row.project, role := row.key.role.toString (escape := false)
  declarations := row.declarations, documents := row.documents, standing := row.standing
  requirements := row.required.map index.requirement, reasons := reasons row.issues
  checkedThrough := row.witnesses.map linkAddress }

def Index.link (index : Index) (row : Frontier.RelationIncidence) : Link := {
  key := row.key, address := linkAddress row.key
  coverageResult := row.coverageResult.map (·.status)
  correspondenceResult := row.correspondenceResult.map (·.status)
  name := displayLinkName row, kind := row.kind.wireName
  source := row.source.map index.address, target := row.target.map index.address
  standing := row.standing
  hasCorrespondenceContract := Translations.hasCorrespondenceContract row.key (!row.claims.isEmpty)
    row.required fun key => index.requirements[key]?.any (fun req => req.contract matches .review ..)
  reviewers := index.reviewers row.required
  claims := row.claims.map fun claim =>
    { name := claim.name.toString (escape := false), interpretation := claim.interpretation, assumptions := claim.assumptions
      standing := claim.standing, reviewers := index.reviewers claim.required
      requirements := claim.required.map index.requirement }
  requirements := row.required.map index.requirement
  reasons := reasons row.issues }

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
      let next := (index.requirements[key]?.map (·.blockedBy)).getD #[]
      for dependency in next do
        unless seen.contains dependency do
          seen := seen.insert dependency
          found := found.push dependency
          pending := dependency :: pending
  return found.map index.requirement

/-- Reconstruct the node from direct selections. Preserve registry order. -/
def Index.node (index : Index) (label : Name) : Node :=
  let own := index.realizationsByNode.getD label #[]
  let incident := index.linkedByNode.getD label #[]
  let targets := index.proofTargets.getD label #[]
  let ownKeys := targets.map (·.key) ++ own.flatMap (·.required) ++
    incident.flatMap (·.allRequirements)
  { realizations := own.map index.realization, links := incident.map index.link
    proofTargets := targets.map fun request =>
      { toRequirement := index.requirement request.key, specifications := request.specifications }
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
  /-- The realization's slug, a proof target's address, or the link's `address`. -/
  subject : String
  /-- The display name of a `link`, which another link can share. -/
  link : String := ""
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

private def explanation (node : Node) (kind subject : String) (standing : Validation.Standing)
    (reasons : Array Reason) (requirements : Array Requirement) (link : String := "") :
    Option Explanation := Id.run do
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
  return some { kind, subject, link, standing, reasons, blocking, causes, note, start := start.map (·.ref) }

/-- A realization checked through its links has nothing to explain: its
`checkedThrough` addresses the links that vouch for it. -/
def Node.explainRealization? (node : Node) (realization : Realization) : Option Explanation :=
  if realization.standing == .linked then none else
  explanation node "realization" realization.slug realization.standing
    realization.reasons realization.requirements

def Node.explainLink? (node : Node) (link : Link) : Option Explanation :=
  explanation node "link" link.address link.standing link.reasons
    (link.requirements ++ link.claims.flatMap (·.requirements)) (link := link.name)

/-- Why each of the node's realizations and links that is not complete is not. -/
def Node.explanations (node : Node) : Array Explanation :=
  node.realizations.filterMap node.explainRealization? ++ node.links.filterMap node.explainLink? ++
    node.proofTargets.filterMap fun request => do
      let .realization key := request.ref.key.subject | none
      explanation node "proof-target" key.address .missing #[] #[request.toRequirement]

/-! ## Open work

The rows a card lists for the unfinished requests that concern its node. Completion
owns which requests are open and which nodes they concern (`outstandingByNode`). This
only puts each one into words, from the same records as the explanations above.
-/

open Realizations.Assessment.Completion in
/-- One unfinished request, in readers' terms. -/
structure OpenItem where
  /-- The request itself, for joins with completion and the command line. -/
  request : Request
  title : String
  /-- The nodes it concerns, for lists that do not belong to one. -/
  nodes : Array String := #[]
  status : Validation.Status
  reasons : Array Reason := #[]
  /-- The other nodes where what it waits on is unfinished. -/
  waitsOn : Array String := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson

/-- The nodes as a list names them. Different nodes can read the same. -/
def OpenItem.nodeCaption (item : OpenItem) : String := ", ".intercalate item.nodes.toList

/-- What a relation asks for: a policy's kind and the facet it wants, such as
"Formalization (Lean proof)", or an authored link's kind, name and ends. The ends of a
link within one node, whose card shows the node already, are languages, with their roles
when the languages are the same. -/
private def relationTitle (row : Frontier.RelationIncidence) : String :=
  let text (n : Name) := n.toString (escape := false)
  let kind := row.kind.wireName.capitalize
  match row.key with
  | .policy obligation =>
    let facet := if obligation.slot == .statement then "statement" else "proof"
    s!"{kind} ({(text obligation.target.format).capitalize} {facet})"
  | .authored _ name =>
    let ends (endpoints : Array Translations.Endpoint) (label : Realizations.RealizationKey → String) :=
      ", ".intercalate ((Frontier.semanticKeys endpoints).map label).toList.eraseDups
    let node := text ∘ Realizations.RealizationKey.node
    let nodes := (Frontier.semanticKeys (row.source ++ row.target)).map node |>.toList.eraseDups
    match nodes with
    | [node] =>
      -- A link named after its node says nothing more. Any other name stays whole.
      let name := if text name == node then "" else text name
      let language (key : Realizations.RealizationKey) := (text key.format).capitalize
      let withRole (key : Realizations.RealizationKey) := s!"{language key} {text key.role}"
      let label := if ends row.source language == ends row.target language then withRole else language
      s!"{if name.isEmpty then kind else s!"{kind} {name}"} ({ends row.source label} → {ends row.target label})"
    | _ => s!"{kind} {text name}: {ends row.source node} → {ends row.target node}"

/-- Reserve every literal title before allocating suffixes. Only colliding rows need an
identity. A row already named by the card keeps its title (identity `none`). -/
private def distinctTitles (rows : Array α) (title : α → String)
    (identity? : α → Option (String × String)) (caption : α → String := fun _ => "") :
    Array String := Id.run do
  if rows.size < 2 then return rows.map title
  let mut groups : Std.TreeMap (String × String) (Array (Nat × α)) lexOrd.compare := {}
  for row in rows, i in [:rows.size] do
    groups := groups.alter (caption row, title row) fun group => some ((group.getD #[]).push (i, row))
  let mut titles := rows.map title
  let mut issued : Std.HashSet (String × String) := {}
  for ((owner, base), group) in groups do
    if group.size < 2 then continue
    let pending := group.filterMap fun (i, row) => (identity? row).map (i, ·)
    let projects := pending.map (·.2.1)
    let taken := fun (used : Std.HashSet _) s => groups.contains (owner, s) || used.contains (owner, s)
    let byProject := (Std.HashSet.ofArray projects).size == projects.size &&
      projects.all fun project => !taken issued s!"{base} [{project}]"
    for (i, project, address) in pending do
      let stem := s!"{base} [{if byProject then project else address}]"
      let mut candidate := stem
      let mut ordinal := 1
      while taken issued candidate do
        ordinal := ordinal + 1
        candidate := s!"{stem} {ordinal}"
      issued := issued.insert (owner, candidate)
      titles := titles.set! i candidate
  return titles

/-- Name each relation over all semantic ends before filtering for either surface.
The card and its open work share this lazy projection. Context ends supply evidence only. -/
private def nameCardRelations (relations : Array Frontier.RelationIncidence) :
    NameMap (Array CardRelation) := Id.run do
  let mut byNode : NameMap (Array CardRelation) := {}
  for row in relations do
    -- Most implicit code policies need neither a card link nor a disambiguator.
    let link : CardRelation := { row, title := relationTitle row, address := Thunk.mk fun _ => linkAddress row.key }
    for node in Realizations.canonical ((Frontier.semanticKeys (row.source ++ row.target)).map (·.node)) do
      byNode := byNode.insert node ((byNode.getD node #[]).push link)
  let mut named := {}
  for (node, links) in byNode do
    let titles := distinctTitles links (·.title) fun link =>
      some (link.row.key.project.toString (escape := false), link.address.get)
    named := NameMap.insert named node (links.zipWith (fun link title => { link with title }) titles)
  return named

def Index.ofLookup (lookup : Frontier.Lookup) : Index := Id.run do
  let data := lookup.records
  let mut byNode : NameMap (Array Frontier.RealizationRow) := {}
  for row in data.realizations do
    byNode := byNode.insert row.key.node ((byNode.getD row.key.node #[]).push row)
  let mut proofTargets : NameMap (Array Frontier.ProofRequest) := {}
  for row in data.proofTargets do
    if let .realization key := row.key.subject then
      proofTargets := proofTargets.insert key.node ((proofTargets.getD key.node #[]).push row)
  let mut slugs := {}
  for (label, rows) in byNode do
    slugs := NameMap.insert slugs label (Thunk.mk fun _ => nodeSlugs rows)
  let index : Index := {
    toLookup := lookup
    realizationsByNode := byNode, slugs, proofTargets, linkedByNode := {}
    cardRelations := Thunk.mk fun _ => nameCardRelations data.relations }
  let mut linkedByNode : NameMap (Array Frontier.RelationIncidence) := {}
  for link in data.relations do
    unless index.hasLink link do continue
    for node in Realizations.canonical ((link.source ++ link.target).map (·.realization.node)) do
      linkedByNode := linkedByNode.insert node ((linkedByNode.getD node #[]).push link)
  return { index with linkedByNode }

def Index.ofRecords (data : Frontier.Records) : Index := ofLookup data.lookup

/-- Live and offline consumers use the same projection. -/
def Index.build (registry : Translations.Registry)
    (specificationNames : Std.HashMap Realizations.RealizationKey (Array Name) := {}) : Index :=
  ofRecords (Frontier.records registry specificationNames {}).1

private def requirementTitle (requirement : Requirement) : String :=
  match requirement.kind with
  | "review" => s!"Review of {requirement.criterion} by {requirement.reviewer}"
  | "proof" | "proves" => "Requested proof"
  | _ => s!"Check {requirement.name}"

/-- Split reasons into what to say about the subject, each once, and the nodes it waits
on. Codes that only follow from another reason, such as the registry's umbrella codes,
stand in when nothing more precise is known. `validation-unavailable` is one of them
unless a checker reported what it could not verify. -/
private def readerReasons (reasons : Array Reason) (waits : Array String) :
    Array Reason × Array String := Id.run do
  let umbrella := #[Realizations.DiagnosticCode.objectUnavailable,
    Realizations.DiagnosticCode.unfinishedPrerequisite, Realizations.DiagnosticCode.validationUnavailable,
    Realizations.DiagnosticCode.semanticContextUnavailable]
  let mut kept := #[]
  let mut waitsOn := waits
  for reason in reasons do
    let reported := reason.code == Realizations.DiagnosticCode.validationUnavailable &&
      reason.message != unsuitableSentence reason.code
    if umbrella.contains reason.code && !reported then continue
    let missing := reason.code == Realizations.DiagnosticCode.missingRealization
    unless reason.node.isEmpty do
      unless waitsOn.contains reason.node do waitsOn := waitsOn.push reason.node
      if missing then continue
    let reason := if missing then { reason with message := "Not written yet." }
      else if reason.code == Realizations.DiagnosticCode.missingDeclaration then
        { reason with message := "Its declaration was not found." }
      else if reason.code == Realizations.DiagnosticCode.noCurrentReview then
        { reason with message := "It has no current approval." }
      else reason
    unless kept.any ({ · with code := reason.code } == reason) do kept := kept.push reason
  if kept.isEmpty && waitsOn.isEmpty then
    let precise := reasons.filter (·.code != Realizations.DiagnosticCode.unfinishedPrerequisite)
    return ((if precise.isEmpty then reasons else precise).toList.eraseDups.toArray, #[])
  return (kept, waitsOn)

/-- Describe one unfinished request: its subject's own reasons, then those where the
chains of its open requirements end. An end on another node is what it waits on.
`linkTitles` has the titles that the links already have on the same card. -/
def Index.openItem (index : Index) (item : Realizations.Assessment.Completion.Outstanding)
    (linkTitles : Std.HashMap Realizations.TranslationKey String := {}) : OpenItem :=
  let here := item.concerns.map (·.toString (escape := false))
  let make (title : String) (own : Array Reason) (required : Array Requirement) : OpenItem :=
    let unfinished := blocking (required ++ item.result.blockedBy.map index.requirement)
    let known := index.prerequisites (unfinished.map (·.ref.key))
    let ends := unfinished.filter endsChain ++ causes known unfinished
    let waits := ends.foldl (init := #[]) fun out requirement =>
      let node := requirement.ref.node
      if node.isEmpty || here.contains node || out.contains node then out else out.push node
    let local_ := ends.filter fun requirement => !waits.contains requirement.ref.node
    let (reasons, waitsOn) := readerReasons (own ++ local_.flatMap (·.reasons)) waits
    let reasons := if reasons.isEmpty && waitsOn.isEmpty then
      (Realizations.canonical item.result.codes).map fun code => { code, message := code } else reasons
    { request := item.request, title, nodes := here, status := item.result.status, reasons, waitsOn }
  let relation (key : Realizations.TranslationKey) (judgment : String) (required : Bool) : OpenItem :=
    match item.relation? <|> index.relations[key]? with
    | none => make judgment #[] #[]
    | some row =>
      let own := reasons (row.issues.filter fun issue => item.result.codes.contains issue.code)
      let keys := if required then row.allRequirements else #[]
      -- A relation can have two open judgments, so name the second one.
      let both := row.coverageResult.any (·.openReasons?.isSome) && row.correspondenceResult.any (·.openReasons?.isSome)
      let title := match linkTitles[key]? with | some t => t | none => relationTitle row
      make (if both then s!"{title}, {judgment}" else title) own (keys.map index.requirement)
  match item.request with
  | .subject (.realization key) =>
    match index.models[key]? with
    | none => make key.address #[] #[]
    | some row =>
      let realization := index.realization row
      make s!"{realization.language.capitalize} {realization.role}" realization.reasons realization.requirements
  | .subject (.declaration key object) => make s!"{key.address}: {object.native}" #[] #[]
  | .requirement key =>
    let requirement := index.requirement key
    make (requirementTitle requirement) #[] #[requirement]
  | .subject (.translation key) => relation key "proof" true
  | .subject (.claim key) => relation key.translation "claim" true
  | .coverage key => relation key "coverage" false
  | .correspondence key => relation key "correspondence" true

open Realizations.Assessment.Completion in
/-- What tells apart two requests that would read the same: the project, and a stable
address of the subject. -/
private def Index.identity (index : Index) (request : Request) : String × String :=
  let subject := match request with
    | .subject subject => subject
    | .requirement key => key.subject
    | .coverage key | .correspondence key => .translation key
  let (project, address) := match subject.translation?, subject.realization? with
    | some key, _ => (key.project, linkAddress key)
    | none, some key => (key.origin, key.address)
    | none, none => (.anonymous, "")
  (project.toString (escape := false), match request with
    | .requirement key => s!"{(index.ref key).name}, {address}"
    | _ => address)

open Realizations.Assessment.Completion in
/-- Keep the card's relation titles fixed. The summary has no card and names the
nodes, so only requests with the same node caption need distinct titles there. -/
def Index.openItems (index : Index) (items : Array Outstanding) (card? : Option Name) : Array OpenItem :=
  let links := card?.elim #[] fun label => index.cardRelations.get.getD label #[]
  let linkTitles := links.foldl (init := ({} : Std.HashMap Realizations.TranslationKey String))
    fun titles link => titles.insert link.row.key link.title
  let rows := items.map (index.openItem · linkTitles)
  let titles := distinctTitles rows (·.title) (fun row =>
    match row.request with
    | .correspondence key | .coverage key | .subject (.translation key) =>
      if linkTitles[key]? == some row.title then none else some (index.identity row.request)
    | _ => some (index.identity row.request))
    (fun row => if card?.isNone then row.nodeCaption else "")
  rows.zipWith (fun row title => { row with title }) titles

/-! ## Links on a card

A card names its links as its open work does, so that a reader can match the two. A link
says what it claims and how far it is. Why it is unfinished is in the open work.
-/

/-- What one claim of a link says. -/
structure LinkClaim where
  interpretation : String
  assumptions : Array String := #[]
  standing : Validation.Standing
  /-- Whose reviews the claim's standing is about. -/
  reviewers : Array String := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson

/-- One link, in readers' terms. -/
structure LinkItem where
  /-- `Link.address`. -/
  address : String
  title : String
  standing : Validation.Standing
  /-- Whose reviews the standing is about: those of a complete link, those that are out of
  date, or those still needed. -/
  reviewers : Array String := #[]
  claims : Array LinkClaim := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson

/-- Reviewers relevant to a link or claim standing. Read directly from `index.requirements`
without constructing full `Requirement` projections, matching `Registry.standingFor`'s
local review criteria. For stale reviews, attribute to the selected evidence's observed
reviewer rather than the contract's expected reviewer (leaving neutral if unrecorded). -/
private def Index.standingReviewers (index : Index) (standing : Validation.Standing)
    (required : Array Realizations.RequirementKey) : Array String :=
  let reviewers := required.filterMap fun key => do
    let row ← index.requirements[key]?
    let .review _ expectedReviewer := row.contract | none
    match standing with
    | .complete => some expectedReviewer
    | .reviewOutOfDate =>
      let stale ← selectedStaleReview? row
      if stale.reviewer.isEmpty then none else some stale.reviewer
    | .awaitingReview =>
      if row.localStatus != .complete then some expectedReviewer else none
    | _ => none
  reviewers.toList.eraseDups.toArray

private def linkOrderBucket : Validation.Standing → Nat
  | .complete | .linked => 2
  | .unassessed => 1
  | _ => 0

private def Index.linksForCard (index : Index) (rows : Array CardRelation) : Array LinkItem :=
  let items := rows.filterMap fun ⟨row, title, address⟩ =>
    if !isStated row then none else
      let claims := row.claims.filterMap fun claim =>
        if claim.interpretation.trimAscii.isEmpty && claim.assumptions.isEmpty then none else
          some {
            interpretation := claim.interpretation
            assumptions := claim.assumptions
            standing := claim.standing
            reviewers := index.standingReviewers claim.standing claim.required
          }
      some {
        address := address.get
        title
        standing := row.standing
        reviewers := index.standingReviewers row.standing row.allRequirements
        claims
      }
  #[0, 1, 2].flatMap fun bucket => items.filter (linkOrderBucket ·.standing == bucket)

/-- The links on a node's card: open ones first, then unassessed, then complete. A policy
relation that only asks for code is not one of them: the mark and the open work report it. -/
def Index.cardLinks (index : Index) (label : Name) : Array LinkItem :=
  index.linksForCard (index.cardRelations.get.getD label #[])

/-- Visit the nonempty card lists without exposing the internal naming table. -/
def Index.foldCardLinks (index : Index) (init : α) (visit : α → Name → Array LinkItem → α) : α :=
  index.cardRelations.get.foldl (init := init) fun acc label rows =>
    let links := index.linksForCard rows
    if links.isEmpty then acc else visit acc label links

end Informal.RealizationDisplay
