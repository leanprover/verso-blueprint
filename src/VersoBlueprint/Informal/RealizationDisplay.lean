/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Realizations.Records
import VersoBlueprint.Realizations.Completion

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
  /-- Ordinary capture generated it, rather than an author. -/
  generated : Bool := false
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
  /-- When nothing checks it, the complete links that tie it to a complete
  realization of its node, such as a reviewed correspondence between a reader's
  statement and a checked Lean statement. Empty otherwise. -/
  checkedThrough : Array String := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- See `Realizations.isOrdinaryNative`. -/
def Realization.isOrdinaryNative (r : Realization) : Bool :=
  Realizations.isOrdinaryNative r.generated r.key r.system !r.declarations.isEmpty

/-- See `Realizations.isOwnBlockProse`. -/
def Realization.isOwnBlockProse (r : Realization) : Bool :=
  Realizations.isOwnBlockProse r.generated r.key (r.key.producedBy r.project)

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

instance : FromJson Link where
  fromJson? json := do
    discard <| json.getObjVal? "coverageResult"
    discard <| json.getObjVal? "correspondenceResult"
    return (← fromJson? (α := LinkJson) json).toLink

/-- A link's requirements, with its claims'. -/
def Link.allRequirements (link : Link) : Array Requirement :=
  link.requirements ++ link.claims.flatMap (·.requirements)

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
        for name in row.checkedThrough do
          if !seen.contains name then
            seen := seen.insert name
            through := through.push name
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

/-- Ephemeral joins over a project snapshot. Construct once for a batch of node queries. -/
structure Index extends Frontier.Lookup where
  slugs : NameMap (Thunk (Std.HashMap Realizations.RealizationKey String))
  realizationsByNode : NameMap (Array Frontier.RealizationRow)
  linkedByNode : NameMap (Array Frontier.RelationIncidence)
  proofTargets : NameMap (Array Frontier.ProofRequest)

private def realizationLanguage (row : Frontier.RealizationRow) : Name :=
  (row.system <|> row.externalFormat? <|> row.documents[0]?.map RealizationDocuments.Selection.format).getD `prose

/-- A policy with no selected contract or claim describes work to create a
target. A check about the same subject does not select that check. -/
def Index.hasLink (index : Index) (tr : Frontier.RelationIncidence) : Bool :=
  !tr.key.isPolicy || !tr.required.isEmpty || !tr.claims.isEmpty ||
    tr.target.all fun ep => index.models[ep.realization]?.any (! ·.planned)

/-- Hex digits of a link address: short enough for a URL, and 48 bits, so two links of
one site share an address only by a collision `checkLinkAddresses` rejects. -/
def linkAddressLength : Nat := 12

/-- A link's address: the first `linkAddressLength` hex digits of the SHA-256 of its
typed key, so it does not change when other links are added, reordered or retired.
Card URLs, requirement references and queries all address a link by it. -/
def linkAddress (key : Realizations.TranslationKey) : String :=
  String.ofList ((SHA256.text (Validation.BindingEncoding.translationKey key).compress).toList.take linkAddressLength)

/-- Reject a site whose relations include two links with one address, naming both. -/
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
    realizationsByNode := byNode, slugs, proofTargets, linkedByNode := {} }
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
private def diagnosticReasons (d : Frontier.Issue) : Array Reason := Id.run do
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

private def reasons (diagnostics : Array Frontier.Issue) : Array Reason :=
  diagnostics.flatMap diagnosticReasons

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
      reviewOutOfDate := row.evidence.any fun e => e.selected && e.mismatch == Realizations.DiagnosticCode.staleContent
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
  key := row.key, system := row.system, planned := row.planned, generated := row.generated
  slug := index.slug row.key ""
  language := (realizationLanguage row).toString (escape := false)
  project := row.project, role := row.key.role.toString (escape := false)
  declarations := row.declarations, documents := row.documents, standing := row.standing
  requirements := row.required.map index.requirement, reasons := reasons row.issues
  checkedThrough := row.witnesses.filterMap fun key => index.relations[key]?.map displayLinkName }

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
  let ownKeys := targets.map (·.key) ++ own.flatMap (·.required) ++ incident.flatMap (·.required) ++
    incident.flatMap fun link => link.claims.flatMap (·.required)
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
  /-- The realization's slug, or the link's name. -/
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
  let known := node.proofTargets.map (·.toRequirement) ++ node.realizations.flatMap (·.requirements) ++
    node.links.flatMap (·.allRequirements) ++ node.prerequisites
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
  explanation node "link" link.name link.standing link.reasons link.allRequirements

/-- Why each of the node's realizations and links that is not complete is not. -/
def Node.explanations (node : Node) : Array Explanation :=
  node.realizations.filterMap node.explainRealization? ++ node.links.filterMap node.explainLink? ++
    node.proofTargets.filterMap fun request => do
      let .realization key := request.ref.key.subject | none
      explanation node "proof-target" key.address .missing #[] #[request.toRequirement]

/-! ## A card's slice -/

/-- What a card lists beside its Lean mark: the realizations and links of its node
that an unfinished request concerns (`Completion.outstandingBesideMark`), each once, in
the node's order. The count beside the mark is their number (`OpenClaims.count`). -/
structure OpenClaims where
  realizations : Array Realizations.RealizationKey := #[]
  links : Array Realizations.TranslationKey := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson

def OpenClaims.count (claims : OpenClaims) : Nat :=
  claims.realizations.size + claims.links.size

/-- The realizations and links of `node` that `requests` concern. A request about a
link the node does not show, such as a bare policy obligation, has nothing to list. -/
def Node.openClaims (node : Node) (requests : Array Realizations.Assessment.Completion.Request) :
    OpenClaims :=
  let subjects := requests.map (·.about)
  let realizations : Std.HashSet Realizations.RealizationKey := .ofArray (subjects.filterMap (·.realization?))
  let links : Std.HashSet Realizations.TranslationKey := .ofArray (subjects.filterMap (·.translation?))
  { realizations := (node.realizations.filter (realizations.contains ·.key)).map (·.key)
    links := (node.links.filter (links.contains ·.key)).map (·.key) }

/-- One card's slice of the realization records: its node's display view and what it
lists beside the Lean mark. Cards read it from traversal state
(`TraversalIndex.RealizationCards`), so none decodes the whole frontier. -/
structure Card where
  node : Node := {}
  openClaims : OpenClaims := {}
  /-- The node's links the card shows, open or not (`Completion.cardShowsRelation`). -/
  shown : Array Realizations.TranslationKey := #[]
deriving Inhabited, Repr, ToJson, FromJson

/-- Whether a card has nothing to show. -/
def Card.isEmpty (card : Card) : Bool :=
  card.node == {} && card.openClaims.count == 0

/-- The cards of `labels`, from one frontier snapshot. This is the only derivation of
cards: traversal state (`TraversalIndex.RealizationCards`) and readers of a saved site
both use it. -/
def cards (frontier : Frontier.Snapshot) (labels : Array Name) : Array (Name × Card) :=
  let index := Index.ofRecords frontier.toRecords
  let outstanding := Realizations.Assessment.Completion.outstandingBesideMark frontier
  let ordinary := Realizations.Assessment.Completion.ordinaryNativeKeys frontier
  let shown : Std.HashSet Realizations.TranslationKey := frontier.relations.foldl (init := {}) fun keys row =>
    if Realizations.Assessment.Completion.cardShowsRelation ordinary row then keys.insert row.key else keys
  labels.map fun label =>
    let node := index.node label
    (label, { node, openClaims := node.openClaims ((outstanding.getD label #[]).map (·.request))
              shown := (node.links.filter (shown.contains ·.key)).map (·.key) })

/-- The open realizations of a card, as its node shows them. -/
def Card.openRealizations (card : Card) : Array Realization :=
  card.node.realizations.filter (card.openClaims.realizations.contains ·.key)

/-- The open links of a card, as its node shows them. -/
def Card.openLinks (card : Card) : Array Link :=
  card.node.links.filter (card.openClaims.links.contains ·.key)

/-- The links a card shows, open or not, as its node shows them. -/
def Card.links (card : Card) : Array Link :=
  card.node.links.filter (card.shown.contains ·.key)

/-- Whether one of a card's links is open: completion lists unfinished work on it. -/
def Card.isOpenLink (card : Card) (link : Link) : Bool :=
  card.openClaims.links.contains link.key

end Informal.RealizationDisplay
