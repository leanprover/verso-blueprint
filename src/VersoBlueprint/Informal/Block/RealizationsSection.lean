/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoManual
import VersoBlueprint.Informal.RealizationDisplay
import VersoBlueprint.Informal.Block.Model
import VersoBlueprint.Lib.HoverRender
import VersoBlueprint.TraversalIndex

/-!
A node's realizations on its card. The heading's mark keeps meaning the Lean code's
status, and its "+N" counts the other languages the card can show. The card's links
are always on it, under the statement (`linkStrip`): each a pill with its state that
opens its claims and reviews in place, open ones first. A graft, which renders no
links, counts its open claims beside the mark instead (`openClaims`). Completion
decides what is open (`Completion.outstandingBesideMark`) and which links a card shows,
and `RealizationDisplay.cards` turns that into each card's slice, so every surface
agrees. Cards read their slice from traversal state
(`TraversalIndex.RealizationCards`), or from a saved manifest's index in grafts.

Wording comes from the registry results the display view copies; nothing is
evaluated here.

The Lean code popup says why the node's Lean realizations are not complete
(`explanationsFor`), with the records `vbp query why-not-complete` prints, then what
the "+N" is (`alsoOnCard`): each other language with buttons that show it on the
card, beside the Lean code, or open its link's review. The card shows one layer at a
time, Lean by default (`layers`); another layer says what it is and has a way back.

Each realization opens a popup: its content, its requirements and the links
touching it. Each link opens a comparison: its claims, what they assume and their
review state, above the realizations it relates, side by side. The popups are
rendered once per card into a visually hidden `.bp_realization_popups` in the code
slot (`popupAnchors`), each a template beside a button whose id is its address,
`bp-<kind>=<node>/<name>`. Anything that names a popup, in the hover previews or in
another popup, is a `[data-bp-popup-opens]` opener. The page module
`VersoBlueprintVir.PageUi.RealizationPopup` places a popup beside its opener and
fills in the content: previews from the preview cache and documents from the site's
document store, by digest (`data-bp-document`).
-/

namespace Informal.RealizationsSection

open Verso.Output Html

open Informal.RealizationDisplay

/-- Reader-facing name of a realization language. -/
def languageName : String → String
  | "lean" => "Lean"
  | "verso" => "Prose"
  | "rocq" => "Rocq"
  | "tex" => "TeX"
  | "markdown" => "Markdown"
  | other => other.capitalize

/-- Reader-facing name of a realization: its language and role. -/
def realizationName (language role : String) : String :=
  s!"{languageName language} {role}"

/-- A status as a short phrase and the class suffix that colours it. `glyph` is the
phrase's leading mark, for places too small for the phrase. -/
structure StatusText where
  text : String
  classSuffix : String
  glyph : String := ""

/-- A standing as a short phrase. `complete` is the phrase for a complete subject, and
`reviewers` are named while a review is awaited. -/
private def standingText (standing : Validation.Standing) (complete : String)
    (reviewers : List String := []) : StatusText :=
  let marked (glyph phrase classSuffix : String) : StatusText :=
    { text := s!"{glyph} {phrase}", classSuffix, glyph }
  match standing with
  | .complete => marked "✓" complete "complete"
  | .linked => marked "⇄" "via its link" "linked"
  | .waiting => marked "◐" "waiting on prerequisites" "open"
  | .awaitingReview =>
    let by_ := if reviewers.isEmpty then "" else s!" by {", ".intercalate reviewers}"
    marked "◐" s!"awaiting review{by_}" "open"
  | .reviewOutOfDate => marked "↻" "review out of date" "stale"
  | .unfinished => marked "⚠" "unfinished" "unfinished"
  | .stub => marked "⚠" "a stub" "unfinished"
  | .missing => marked "⚠" "missing" "unfinished"
  | .unassessed => { text := "not assessed", classSuffix := "unassessed" }

def realizationStatus (realization : Realization) : StatusText :=
  standingText realization.standing (if realization.role == "proof" then "complete" else "checked")

/-- The reviewers whose required review is not complete yet. -/
private def pendingReviewers (requirements : Array Requirement) : List String :=
  (requirements.filter (fun r => r.kind == "review" && r.status != .complete)).toList.map (·.reviewer)
    |>.eraseDups

/-- A link's status: the registry's standing, which includes its claims', naming the
reviews still awaited. -/
def linkStatus (link : Link) : StatusText :=
  let requirements := link.allRequirements
  let reviewed := requirements.any (·.kind == "review")
  standingText link.standing (if reviewed then "reviewed" else "checked") (pendingReviewers requirements)

private def statusBadge (status : StatusText) : Html :=
  {{ <span class={{s!"bp_realization_status bp_realization_status_{status.classSuffix}"}}>{{.text status.text}}</span> }}

/-- A review state in a comparison: a short badge, then a sentence when it adds
something the badge does not say. Reviewers come from `requirements`: who reviewed,
whose review is out of date, whose is still awaited. -/
private def reviewDetail (standing : Validation.Standing) (requirements : Array Requirement) :
    StatusText × Option String :=
  let reviews := requirements.filter (·.kind == "review")
  let names (rs : Array Requirement) := ", ".intercalate (rs.toList.map (·.reviewer)).eraseDups
  let badge := standingText standing "checked"
  match standing with
  | .complete =>
    if reviews.isEmpty then (badge, none)
    else ({ text := s!"✓ reviewed by {names reviews}", classSuffix := "complete" }, none)
  | .reviewOutOfDate =>
    let stale := names (reviews.filter (·.reviewOutOfDate))
    (badge, some (if stale.isEmpty then "The selected review was made for earlier content."
      else s!"The selected review by {stale} was made for earlier content."))
  | .awaitingReview =>
    let pending := ", ".intercalate (pendingReviewers requirements)
    (badge, if pending.isEmpty then none else some s!"Needs a review by {pending}.")
  | .unfinished => (badge, some "Some requirements are not met yet.")
  | .stub => (badge, some "One of its ends is a stub, still to be written.")
  | .missing => (badge, some "One of its ends is missing.")
  | _ => (badge, none)

/-- A Lean name that may break after its underscores and dots, so a long name in
a narrow column does not leave its last letters on a line of their own. -/
private def breakableName (name : String) : Html := Id.run do
  let mut parts : Array Html := #[]
  let mut current := ""
  for c in name.toList do
    current := current.push c
    if c == '_' || c == '.' then
      parts := parts.push (.text current) |>.push (.element "wbr" #[] .empty)
      current := ""
  return Html.seq (parts.push (.text current))

private def codeList (names : List String) : Html :=
  Html.seq <| (names.map fun d => ({{ <code>{{breakableName d}}</code> }} : Html)).intersperse (.text ", ") |>.toArray

/-- Preview keys for the content a popup shows, from the page's preview cache.
The page says so when a key has no rendered preview. -/
structure Previews where
  /-- The rendered inline Lean code that defines a declaration. -/
  leanCode : String → Option String
  /-- A node's prose for one role (`statement` or `proof`), given the node's label. -/
  prose : String → String → Option String

/-- The preview keys `label`'s card can show: the code block defining a declaration,
else the declaration's own preview, and the node's statement and proof. -/
def Previews.ofState (state : Verso.Genre.Manual.TraverseState) (label : Data.Label) : Previews where
  leanCode decl :=
    match Informal.TraversalIndex.InlineCode.forDecl? state label decl.toName with
    | some block => some (Informal.LeanCodePreviewKey.inlineLookupKey block.blockId)
    | none =>
      let key := Informal.TraversalIndex.LeanCodePreviews.lookupKey decl.toName
      (Informal.TraversalIndex.LeanCodePreviews.object? state key).map fun _ => key
  prose node role :=
    -- `Data.Label.publicString` keeps a string label such as `"a.b"` whole; read it
    -- back as that label when such a node exists, else as the dotted name.
    let simple := Lean.Name.mkSimple node
    let label := if (Informal.TraversalIndex.Nodes.node? state simple).isSome then simple else node.toName
    match role with
    | "statement" => some (PreviewCache.statementKey label)
    | "proof" => some (PreviewCache.proofKey label)
    | _ => none

/-- The address of `owner`'s popup for one of its realizations. -/
private def realizationAddress (owner : String) (realization : Realization) : String :=
  s!"bp-realization={owner}/{realization.slug}"

/-- The address of `owner`'s comparison popup for one of its links. -/
private def compareAddress (owner : String) (link : Link) : String :=
  s!"bp-compare={owner}/{link.address}"

/-- A button opening the popup at `address` beside itself, when the page renders the
card's popups (`popups`); else the same contents, not interactive. -/
private def opener (popups : Bool) (address className : String) (contents : Html) : Html :=
  if popups then
    .element "button" #[("type", "button"), ("class", s!"bp_realization_opener {className}"),
      ("data-bp-popup-opens", address), ("aria-haspopup", "dialog"), ("aria-expanded", "false")] contents
  else .element "span" #[("class", className)] contents

/-- Whether `address` names `realization` of `owner`. -/
private def names (owner : String) (realization : Realization) (address : Address) : Bool :=
  address.node == owner && address.slug == realization.slug

/-- The realization at one end of a link, when it belongs to this card's node. -/
private def endpoint? (owner : String) (node : Node) (address : Address) : Option Realization :=
  node.realizations.find? (names owner · address)

/-- The address of one end of a link, named for readers of `owner`'s card. -/
private def endpointName (owner : String) (node : Node) (address : Address) : String :=
  match endpoint? owner node address with
  | some realization => realizationName realization.language realization.role
  | none => s!"{address.slug} of {address.node}"

/-- The name of one end of `link`. Ends that would read alike, such as two prose
statements, also name their origin, so readers and screen readers can tell them apart. -/
private def linkEndName (owner : String) (node : Node) (link : Link) (address : Address) : String :=
  let name := endpointName owner node address
  let alike := (link.source ++ link.target).filter fun other =>
    other != address && endpointName owner node other == name
  match endpoint? owner node address with
  | some realization =>
    if alike.isEmpty then name else s!"{name} ({realization.key.origin.toString (escape := false)})"
  | none => name

private def linkEnds (owner : String) (node : Node) (link : Link) : String :=
  let names (addresses : Array Address) := ", ".intercalate (addresses.map (linkEndName owner node link)).toList
  let relation := if link.kind == "proves" then "proves" else "↔"
  s!"{names link.source} {relation} {names link.target}"

/-- `mathematicalCorrespondence` as `mathematical correspondence`. -/
private def words (name : String) : String :=
  name.foldl (fun out c => if c.isUpper then out ++ " " ++ c.toLower.toString else out.push c) ""

private def requirementText (requirement : Requirement) : Html :=
  let code (name : String) : Html := {{ <code>{{.text name}}</code> }}
  let declaration := if requirement.declaration.isEmpty then Lean.Html.text "it" else code requirement.declaration
  match requirement.kind, requirement.validator with
  | "check", "lean.declarationCompleteness" => {{ "Lean checks that " {{declaration}} " is complete" }}
  | "check", "lean.declarationStatement" => {{ "Lean checks the statement of " {{declaration}} }}
  | "check", "lean.ownTypeProof" => {{ "Lean checks that " {{declaration}} " proves its stated type" }}
  | "check", validator => {{ {{code validator}} " checks " {{declaration}} }}
  | "review", _ =>
    .text s!"{(words requirement.criterion).capitalize} review by {requirement.reviewer}"
  | "proof", _ | "proves", _ => {{ {{code requirement.witness}} " proves it" }}
  | _, _ => .text requirement.name

private def requirementStatus (requirement : Requirement) : StatusText :=
  if requirement.reviewOutOfDate then { text := "↻ review out of date", classSuffix := "stale" }
  -- The registry counts a cycle as unfinished: no evidence can complete it.
  else if requirement.inCycle then { text := "⚠ in a cycle", classSuffix := "unfinished" }
  else if requirement.status != .complete && requirement.localStatus == .complete then
    { text := "◐ waiting on prerequisites", classSuffix := "open" }
  else match requirement.status with
    | .complete => { text := "✓ met", classSuffix := "complete" }
    | .pending => { text := "◐ open", classSuffix := "open" }
    | .blocked => { text := "⚠ blocked", classSuffix := "unfinished" }
    | .unassessed => { text := "not assessed", classSuffix := "unassessed" }

/-- A reason in words. Its registry code, which agents and `vbp query` use, is kept in
an attribute and the tooltip rather than shown. -/
private def reasonItem (reason : Reason) : Html :=
  let about := if reason.node.isEmpty then Html.empty else {{ " ("<code>{{.text reason.node}}</code>")" }}
  .element "li" #[("class", "bp_explain_reason"), ("data-bp-reason-code", reason.code), ("title", reason.code)]
    {{ {{.text reason.message}}{{about}} }}

private def reasonList (reasons : Array Reason) : Html :=
  if reasons.isEmpty then .empty
  else {{ <ul class="bp_explain_reasons">{{Html.seq (reasons.map reasonItem)}}</ul> }}

/-- Whether a requirement is about a proof, so the axioms its evidence relies on
are worth listing. A statement check reports them too, but they come from the proof. -/
private def concernsProof (requirement : Requirement) : Bool :=
  requirement.kind == "proof" || requirement.kind == "proves" ||
    requirement.validator == "lean.declarationCompleteness" || requirement.validator == "lean.ownTypeProof"

private def reviewOutcome : String → String
  | "passed" => "approves"
  | "failed" => "rejects"
  | "unavailable" => "could not judge"
  | "notApplicable" => "found it not applicable"
  | other => other

/-- One recorded result: a review with its reviewer, outcome, selection and
currency, or the axioms a checked proof relies on. Without `withMarks`, a review
leaves out its selection and currency, for where a sentence already says them. -/
private def evidenceItem (requirement : Requirement) (evidence : Evidence) (withMarks := true) : Option Html :=
  let code (text : String) : Html := {{ <code>{{.text text}}</code> }}
  if evidence.kind == "review" then
    let marks : Array Html := if !withMarks then #[] else
      (if evidence.selected then #[Lean.Html.text "selected"] else #[]) ++
      (if evidence.current then #[]
        else if evidence.mismatch == "stale-content" then #[Lean.Html.text "recorded for other content"]
        else #[{{ "does not fit " {{code (if evidence.mismatch.isEmpty then "mismatch" else evidence.mismatch)}} }}])
    let marksHtml : Html := if marks.isEmpty then .empty else
      {{ <span class="bp_evidence_marks">{{.text " · "}}{{Html.seq <| (marks.toList.intersperse (Lean.Html.text ", ")).toArray}}</span> }}
    let note : Html := if evidence.note.isEmpty then .empty else
      {{ <q class="bp_evidence_note">{{.text evidence.note}}</q> }}
    let selectedClass := if evidence.selected then " bp_evidence_selected" else ""
    some <| .element "li" #[("class", s!"bp_evidence bp_evidence_review{selectedClass}")] {{
      {{.text s!"{evidence.reviewer} {reviewOutcome evidence.outcome}"}}{{marksHtml}}{{note}}
    }}
  else if concernsProof requirement && (evidence.outcome == "passed" || !evidence.assumptions.isEmpty) then
    let axioms : Html := if evidence.assumptions.isEmpty then .text "no axioms"
      else Html.seq <| (evidence.assumptions.toList.map code |>.intersperse (Lean.Html.text ", ")).toArray
    some {{ <li class="bp_evidence bp_evidence_axioms">"Relies on " {{axioms}}</li> }}
  else none

/-- What was recorded for a requirement, when it says more than its status. -/
private def evidenceList (requirement : Requirement) (withMarks := true) : Html :=
  let items := requirement.evidence.filterMap (evidenceItem requirement · withMarks)
  if items.isEmpty then .empty
  else {{ <ul class="bp_evidence_list">{{Html.seq items}}</ul> }}

/-- A slug such as `rocq.statement` read as "Rocq statement". -/
private def slugName (slug : String) : String :=
  match slug.splitOn "." with
  | [language, role] => realizationName language ((role.splitOn "-").headD role)
  | _ => slug

/-- A requirement's subject in readers' terms, from `owner`'s card. A realization or
link of the card's own node opens its popup, except the link `here`, whose popup
this is. -/
private def refSubject (popups : Bool) (owner : String) (ref : RequirementRef) (here : String := "") : Html :=
  let elsewhere := if ref.node == owner || ref.node.isEmpty then "" else s!" of {ref.node}"
  match ref.kind with
  | "realization" | "declaration" =>
    let name := slugName ref.subject ++ elsewhere
    let text : Html := if ref.declaration.isEmpty then .text name
      else {{ {{.text s!"{name}, "}}<code>{{.text ref.declaration}}</code> }}
    if ref.node == owner then opener popups s!"bp-realization={ref.node}/{ref.subject}" "bp_realization_ref" text
    else text
  | kind =>
    let text := if kind == "claim" then s!"claim {ref.claim} of link {ref.link}{elsewhere}"
      else s!"link {ref.link}{elsewhere}"
    if ref.node == owner && ref.subject != here then
      opener popups s!"bp-compare={ref.node}/{ref.subject}" "bp_realization_ref" (.text text)
    else .text text

private def refItem (popups : Bool) (owner : String) (here : String) (ref : RequirementRef) : Html :=
  {{ <li>{{refSubject popups owner ref here}}{{.text s!" · {ref.name}"}}</li> }}

/-- What a note code means for readers. -/
private def noteText : String → String
  | "no-requirements" => "Nothing checks this yet, so it is not assessed."
  | "unchecked-content" => "Some of its selected content has no check yet, so it is not assessed."
  | other => other

/-- The "Why not complete?" answer for one realization or link: the records
`vbp query why-not-complete` prints, in the order to act on them. `here` is the link
whose popup shows it, if any. -/
def explanationHtml (owner : String) (explanation : Explanation) (here : String := "")
    (popups : Bool := true) : Html :=
  let note := if explanation.note.isEmpty then Html.empty else {{
    {{.element "p" #[("class", "bp_explain_note"), ("data-bp-reason-code", explanation.note), ("title", explanation.note)]
      (.text (noteText explanation.note))}}
  }}
  let lead := if explanation.standing == .waiting then
      {{ <p class="bp_explain_lead">"Its own evidence passes; it waits on prerequisites."</p> }}
    else Html.empty
  -- The explanation names where to act first; that step is marked.
  let step (requirement : Requirement) (more : Html := .empty) : Html :=
    let first := explanation.start == some requirement.ref
    .element "li" #[("class", if first then "bp_explain_step bp_explain_first" else "bp_explain_step")] {{
      {{if first then {{ <span class="bp_explain_first_label">"Start here"</span> }} else Html.empty}}
      <div class="bp_explain_step_head">
        <span class="bp_realization_requirement_text">{{requirementText requirement}}</span>
        {{statusBadge (requirementStatus requirement)}}
      </div>
      -- The requirement's text above says what it is; its name is for agents.
      {{.element "span" #[("class", "bp_explain_where"), ("title", requirement.ref.name)] (refSubject popups owner requirement.ref here)}}
      {{reasonList requirement.reasons}}
      {{evidenceList requirement}}
      {{more}}
    }}
  let causes := explanation.causes.map (step ·)
  let steps := explanation.blocking.map fun requirement =>
    let waits := if requirement.waitsOn.isEmpty then Html.empty else {{
      <div class="bp_explain_waits">
        <span>{{.text (if requirement.inCycle then "In a cycle with" else "Waits on")}}</span>
        <ul>{{Html.seq (requirement.waitsOn.map (refItem popups owner here))}}</ul>
      </div>
    }}
    let cycle := if requirement.inCycle then {{
      <p class="bp_explain_cycle">"These requirements require one another, so none can complete, whatever their own evidence."</p>
    }} else Html.empty
    step requirement {{ {{waits}}{{cycle}} }}
  {{
    <section class="bp_explain" aria-label="Why not complete?">
      <span class="bp_comparison_label">"Why not complete?"</span>
      {{lead}}
      {{note}}
      {{reasonList explanation.reasons}}
      {{if steps.isEmpty then Html.empty else {{
        <div class="bp_explain_group">
          {{if causes.isEmpty then Html.empty else {{ <span class="bp_explain_group_label">"Open here"</span> }}}}
          <ol class="bp_explain_steps">{{Html.seq steps}}</ol>
        </div>
      }}}}
      {{if causes.isEmpty then Html.empty else {{
        <div class="bp_explain_group">
          <span class="bp_explain_group_label">"Where what they wait on ends"</span>
          <ol class="bp_explain_steps">{{Html.seq causes}}</ol>
        </div>
      }}}}
    </section>
  }}

/-- Why each of `rows` that is not complete is not, each under its name. -/
def explanationsFor (owner : String) (node : Node) (rows : Array Realization) (popups : Bool) : Html :=
  Html.seq <| rows.filterMap fun r => (node.explainRealization? r).map fun explanation => {{
    <div class="bp_explain_of">
      <span class="bp_explain_of_name">{{.text (realizationName r.language r.role)}}</span>
      {{explanationHtml owner explanation (popups := popups)}}
    </div>
  }}

private def previewSlots (keys : List String) : Html :=
  Html.seq <| keys.toArray.map fun key =>
    .element "div" #[("class", "bp_comparison_preview"), ("data-bp-preview-slot", key)] .empty

/-- A realization's documents, each named by its digest. Pages load the text from the
site's document store when it first shows, so they do not carry every document. A
selection without a digest is content the page renders itself (`Selection.digest`). -/
private def documentFigures (documents : Array RealizationDocuments.Selection) : Html :=
  Html.seq <| documents.map fun document =>
    -- Prose wraps; code keeps its lines and scrolls.
    let prose := [".txt", ".md", ".markdown", ".tex"].any fun (suffix : String) => document.name.endsWith suffix
    -- A document written inline, such as a Markdown fence, has no file name.
    let named := !document.name.isEmpty
    match document.digest with
    | none =>
      {{ <p class="bp_comparison_note">{{.text (if named then s!"{document.name} is shown on its page." else "It is shown on its page.")}}</p> }}
    | some digest => {{
      <figure class={{if prose then "bp_comparison_document bp_comparison_document_prose" else "bp_comparison_document"}}>
        {{if named then {{ <figcaption>{{.text document.name}}</figcaption> }} else .empty}}
        {{.element "pre" #[("data-bp-document", digest)] .empty}}
      </figure>
    }}

/-- What one side of a comparison shows, and a key naming that content.
Realizations with the same content, such as the statement and proof in one Rocq
file, share a side. Documents are told apart by their project, name and text, since
same-named files can sit in different directories. -/
private def sideContent (previews : Previews) (owner : String) (node : Node) (address : Address) : String × Html :=
  let documents (realization : Realization) :=
    (s!"documents:{realization.project}:{(Lean.toJson realization.documents).compress}",
      documentFigures realization.documents)
  match endpoint? owner node address with
  | none =>
    (s!"node:{address.node}",
      {{ <p class="bp_comparison_note">{{.text s!"This realization belongs to {address.node}."}}</p> }})
  | some realization =>
    -- The block shows one informal text per role: its own block's prose
    -- (`Realization.isOwnBlockProse`), captured Verso over adopted Markdown; a planned
    -- text has none yet. Only a sole such choice uses the block's preview; any other
    -- text shows its captured document, or says it was not captured.
    let own := node.realizations.filter fun r => r.isOwnBlockProse && !r.planned && r.role == realization.role
    let verso := own.filter (·.language == "verso")
    let shown : Option Realization := match if verso.isEmpty then own else verso with
      | #[only] => some only
      | _ => none
    if informalLanguage realization.language then
      let blockText := shown.any (·.slug == realization.slug)
      match if blockText then previews.prose address.node realization.role else none with
      | some key => (s!"previews:{[key]}", previewSlots [key])
      | none => documents realization
    else if realization.language == "lean" then
      let keys := (realization.declarations.filterMap previews.leanCode).toList.eraseDups
      if keys.isEmpty then
        (s!"declarations:{realization.declarations}",
          {{ <p class="bp_comparison_note">{{codeList realization.declarations.toList}}</p> }})
      else (s!"previews:{keys}", previewSlots keys)
    else documents realization

private def comparisonSides (previews : Previews) (owner : String) (node : Node) (link : Link) : Html := Id.run do
  let mut sides : Array (String × Html × Array Address) := #[]
  for address in link.source ++ link.target do
    let (key, body) := sideContent previews owner node address
    match sides.findIdx? (·.1 == key) with
    | some i => sides := sides.modify i fun (key, body, addresses) => (key, body, addresses.push address)
    | none => sides := sides.push (key, body, #[address])
  return Html.seq <| sides.map fun (_, body, addresses) =>
    let statuses := addresses.filterMap (endpoint? owner node) |>.map realizationStatus
    -- A shared side shows a status only when its realizations agree on it.
    let status := statuses[0]?.filter fun first => statuses.all (·.text == first.text)
    {{
      <section class="bp_comparison_side">
        <div class="bp_comparison_side_header">
          <span class="bp_comparison_side_name">{{.text (" and ".intercalate (addresses.map (linkEndName owner node link)).toList)}}</span>
          {{(status.map statusBadge).getD .empty}}
        </div>
        <div class="bp_comparison_side_body">{{body}}</div>
      </section>
    }}

private def reviewLine (standing : Validation.Standing) (requirements : Array Requirement) : Html :=
  let (badge, sentence?) := reviewDetail standing requirements
  {{
    <p class="bp_comparison_review">
      {{statusBadge badge}}
      {{(sentence?.map fun sentence => Lean.Html.text s!" {sentence}").getD .empty}}
    </p>
  }}

/-- A review state said once, for a pill whose summary already shows the badge: the
sentence alone, and only when it says something the badge does not. -/
private def reviewSentence (standing : Validation.Standing) (requirements : Array Requirement) : Html :=
  match standing, (reviewDetail standing requirements).2 with
  | .awaitingReview, _ | _, none => .empty
  | _, some sentence => {{ <p class="bp_comparison_review">{{.text sentence}}</p> }}

private def claimSection (claim : Claim) (contract : Html) (compact := false) : Html :=
  let assumptions := if claim.assumptions.isEmpty then Html.empty else {{
    <div class="bp_comparison_assumptions">
      <span class="bp_comparison_label">"Assumes"</span>
      <ul>{{Html.seq <| claim.assumptions.map fun a => {{ <li>{{.text a}}</li> }}}}</ul>
    </div>
  }}
  {{
    <section class="bp_comparison_claim">
      <p class="bp_comparison_claim_text">{{.text claim.interpretation}}</p>
      {{assumptions}}
      {{if compact then reviewSentence claim.standing claim.requirements
        else reviewLine claim.standing claim.requirements}}
      {{contract}}
    </section>
  }}

private def requirementItem (requirement : Requirement) : Html :=
  {{
    <li class="bp_realization_requirement">
      <span class="bp_realization_requirement_text">{{requirementText requirement}}</span>
      {{statusBadge (requirementStatus requirement)}}
      {{reasonList requirement.reasons}}
      {{evidenceList requirement}}
    </li>
  }}

/-- A contract: every requirement with its result and evidence. -/
private def contractList (label : String) (requirements : Array Requirement) : Html :=
  if requirements.isEmpty then .empty else {{
    <div class="bp_contract">
      <span class="bp_explain_group_label">{{.text label}}</span>
      <ul class="bp_realization_requirements">{{Html.seq (requirements.map requirementItem)}}</ul>
    </div>
  }}

/-- What a realization nothing checks, but complete links tie to checked content, says. -/
private def checkedThroughNote : Html :=
  {{ <p class="bp_comparison_note bp_checked_through">"Nothing checks this text itself. Its links tie it to checked content, and they are complete."</p> }}

/-- A link's claims, what they assume and their review state, and its contract: each
requirement with its result and evidence, such as who reviewed and for which
content. `explained` are requirements said elsewhere, left out. `compact`, for a pill
whose summary shows the state, says the state once: a claim with one requirement
lists just its reviews. -/
private def linkClaims (link : Link) (explained : Array RequirementRef := #[]) (compact := false) : Html :=
  let claims := link.claims.filter (!·.interpretation.isEmpty)
  let contract (label : String) (requirements : Array Requirement) :=
    let requirements := requirements.filter (!explained.contains ·.ref)
    match compact, requirements with
    | true, #[requirement] => evidenceList requirement (withMarks := false)
    | _, _ => contractList label requirements
  -- The link's review state, when it has no claims to say it or reviews of its own.
  -- Its standing includes its claims', so its reviewers do too.
  let linkReview :=
    if claims.isEmpty || link.requirements.any (·.kind == "review") then
      if compact then reviewSentence link.standing link.allRequirements
      else reviewLine link.standing link.allRequirements
    else .empty
  {{
    <div class="bp_comparison_claims">
      {{linkReview}}
      {{Html.seq <| claims.map fun claim => claimSection claim (contract "Requires" claim.requirements) compact}}
      {{contract "The link requires" link.requirements}}
    </div>
  }}

/-- The comparison a link opens: its claims and contract, why it is not complete,
then the realizations it relates. -/
private def comparison (previews : Previews) (owner : String) (node : Node) (link : Link) : Html :=
  -- The contract, less what "Why not complete?" already explains.
  let explanation? := node.explainLink? link
  let explained := (explanation?.map (·.blocking.map (·.ref))).getD #[]
  {{
    <div class="bp_comparison">
      {{linkClaims link explained}}
      {{(explanation?.map (explanationHtml owner (here := link.address))).getD .empty}}
      <div class="bp_comparison_sides">{{comparisonSides previews owner node link}}</div>
    </div>
  }}

/-- The address of the pill for `link` on `owner`'s card: the id of its disclosure. -/
def reviewAddress (owner : String) (link : Link) : String :=
  s!"bp-review={owner}/{link.address}"

/-- A link on the card: a pill naming it (`label`) and its status that discloses its
claims and review state in place, with a button to compare its realizations side by
side in its popup. A native disclosure, so it works before the page script loads;
`#bp-review=<node>/<slug>` opens it. Pills sharing `group` open one at a time. -/
private def linkPill (owner : String) (link : Link) (label : String) (group : String) : Html :=
  let status := linkStatus link
  {{
    <details id={{reviewAddress owner link}} name={{group}} class={{s!"bp_link_review bp_link_review_{status.classSuffix}"}}>
      {{.element "summary" #[("class", s!"bp_link_pill bp_link_pill_{status.classSuffix}"),
          ("aria-label", s!"{label}: {status.text}")] {{
        <span class="bp_link_pill_ends">{{.text label}}</span>
        {{statusBadge status}}
      }}}}
      <div class="bp_link_review_body">
        {{linkClaims link (compact := true)}}
        {{.element "button" #[("type", "button"), ("class", "bp_realization_opener bp_link_review_compare"),
            ("data-bp-popup-opens", compareAddress owner link), ("aria-haspopup", "dialog"), ("aria-expanded", "false")]
          (.text "Compare side by side")}}
      </div>
    </details>
  }}

private def kindName : String → String
  | "proves" => "Proof"
  | "correspondence" => "Correspondence"
  | other => other.capitalize

/-- A link as a line: its ends, opening its comparison, then its status. -/
private def linkLine (popups : Bool) (owner : String) (node : Node) (link : Link) : Html :=
  {{
    {{opener popups (compareAddress owner link) "bp_realization_compare" (.text (linkEnds owner node link))}}
    {{statusBadge (linkStatus link)}}
  }}

/-- The popup for one realization: its content, its requirements, the links touching it. -/
private def realizationDetail (previews : Previews) (owner : String) (node : Node) (realization : Realization) : Html :=
  let (_, content) := sideContent previews owner node
    { key := realization.key, system := realization.system, node := owner, slug := realization.slug }
  let requirements := match node.explainRealization? realization with
    | some explanation => explanationHtml owner explanation
    | none => if !realization.checkedThrough.isEmpty then {{
      <section class="bp_realization_detail_part">
        <span class="bp_comparison_label">"Requirements"</span>
        {{checkedThroughNote}}
      </section>
    }} else {{
      <section class="bp_realization_detail_part">
        <span class="bp_comparison_label">"Requirements"</span>
        <ul class="bp_realization_requirements">{{Html.seq <| realization.requirements.map requirementItem}}</ul>
      </section>
    }}
  let links := node.links.filter fun link => (link.source ++ link.target).any (names owner realization)
  let linksHtml := if links.isEmpty then
      {{ <p class="bp_comparison_note">"No links touch this realization."</p> }}
    else {{
      <ul class="bp_realization_popup_links">
        {{Html.seq <| links.map fun link => {{ <li>{{linkLine true owner node link}}</li> }}}}
      </ul>
    }}
  {{
    <div class="bp_realization_detail">
      <section class="bp_realization_detail_part">
        <span class="bp_comparison_label">"Content"</span>
        <div class="bp_comparison_side">
          <div class="bp_comparison_side_body">{{content}}</div>
        </div>
      </section>
      {{requirements}}
      <section class="bp_realization_detail_part">
        <span class="bp_comparison_label">"Links"</span>
        {{linksHtml}}
      </section>
    </div>
  }}

/-- One popup: a button whose id is its address and which carries its titles, and
the template the page builds the popup from. -/
private def popupAnchor (kind address eyebrow title : String) (body : Html) : Html := {{
  <span>
    {{.element "button" #[("type", "button"), ("id", address), ("tabindex", "-1"), ("aria-hidden", "true"),
      ("data-bp-popup", kind), ("data-bp-preview-eyebrow", eyebrow), ("data-bp-popup-title", title)] .empty}}
    {{.element "template" #[("data-bp-popup-template", "")] body}}
  </span>
}}

/-- Whether a card has more to show than its Lean code and informal text: a
realization in another language, a link it shows (`Card.links`), or an open claim. -/
def shows (card : Card) : Bool :=
  !card.shown.isEmpty || card.openClaims.count > 0 ||
    card.node.realizations.any fun r => r.language != "lean" && !informalLanguage r.language

/-- The card's popups, one per realization and per link, visually hidden in its code
slot; nothing when the card has nothing beyond Lean code and informal text. -/
def popupAnchors (owner : String) (card : Card) (previews : Previews) : Html := Id.run do
  unless shows card do return .empty
  let node := card.node
  let realizations := node.realizations.map fun r =>
    let name := realizationName r.language r.role
    popupAnchor "realization" (realizationAddress owner r) s!"Realization · {languageName r.language}" name
      (realizationDetail previews owner node r)
  let links := node.links.map fun link =>
    popupAnchor "compare" (compareAddress owner link) s!"Compare · {kindName link.kind}"
      (linkEnds owner node link) (comparison previews owner node link)
  return {{ <span class="bp_realization_popups">{{Html.seq (realizations ++ links)}}</span> }}

/-- The node's realizations the card can show in place of its Lean code, one layer per
language, when it has Lean code to show them beside. Informal text is the block
itself, so it is no layer. -/
def otherLayers (node : Node) : Array View :=
  if node.views.any (·.language == "lean") then
    node.views.filter fun v => v.language != "lean" && !informalLanguage v.language
  else #[]

/-- The address of the layer of `owner`'s card in `language`: the id of its radio. -/
def layerAddress (owner language : String) : String :=
  s!"bp-view={owner}/{language}"

/-- A layer's status: its standing. -/
private def layerStatus (view : View) : StatusText :=
  standingText view.standing "complete"

/-- One layer: the node's realizations in one language. Realizations sharing content,
such as a Rocq statement and proof in one file, share one heading, named together
when their status agrees ("Rocq statement and proof"), then the content. Names open
the realizations' popups. The first heading ends with "Back to Lean". -/
private def layer (previews : Previews) (owner : String) (node : Node) (view : View) : Html := Id.run do
  let rows := view.realizations.filterMap fun slug => node.realizations.find? (·.slug == slug)
  let rows := rows.insertionSort fun a b => a.role == "statement" && b.role != "statement"
  let mut parts : Array (String × Array Realization × Html) := #[]
  for r in rows do
    let (key, content) := sideContent previews owner node
      { key := r.key, system := r.system, node := owner, slug := r.slug }
    match parts.findIdx? (·.1 == key) with
    | some i => parts := parts.modify i fun (key, shared, content) => (key, shared.push r, content)
    | none => parts := parts.push (key, #[r], content)
  let name (r : Realization) (text : String) : Html :=
    opener true (realizationAddress owner r) "bp_realization_name" (.text text)
  let head (shared : Array Realization) : Html :=
    let status := realizationStatus shared[0]!
    if shared.size > 1 && shared.all (fun r => (realizationStatus r).text == status.text) then
      let roles := " and ".intercalate (shared.map (·.role)).toList
      -- One opener for the shared heading: the first realization's popup links to the others.
      {{ <span class="bp_layer_part_name">{{name shared[0]! (s!"{languageName view.language} {roles}")}}{{statusBadge status}}</span> }}
    else Html.seq <| shared.map fun r => {{
      <span class="bp_layer_part_name">{{name r (realizationName r.language r.role)}}{{statusBadge (realizationStatus r)}}</span>
    }}
  let back : Html := .element "button" #[("type", "button"), ("class", "bp_layer_back"),
      ("data-bp-layer-show", layerAddress owner "lean")] (.text "Back to Lean")
  let partHtml := parts.mapIdx fun i (_, shared, content) => {{
    <div class="bp_layer_part">
      <div class="bp_layer_part_head">{{head shared}}{{if i == 0 then back else .empty}}</div>
      <div class="bp_comparison_side_body">{{content}}</div>
    </div>
  }}
  return .element "section" #[("class", "bp_layer"), ("data-bp-layer", view.language),
      ("tabindex", "-1"), ("aria-label", languageName view.language)]
    (Html.seq partHtml)

/-- The node's Lean realizations, for the Lean mark's preview: each opening its popup,
with its requirements and the axioms its proof relies on, and its status. Nothing when
the card renders no popups (`shows`). -/
def leanParts (owner : String) (card : Card) : Html := Id.run do
  unless shows card do return .empty
  let node := card.node
  let rows := node.realizations.filter (·.language == "lean")
  if rows.isEmpty then return .empty
  let rows := rows.insertionSort fun a b => a.role == "statement" && b.role != "statement"
  return {{
    <section class="bp_lean_parts" aria-label="Lean realizations">
      {{Html.seq <| rows.map fun r => {{
        <span class="bp_lean_part">
          {{opener true (realizationAddress owner r) "bp_realization_name" (.text (realizationName r.language r.role))}}
          {{statusBadge (realizationStatus r)}}
        </span>
      }}}}
    </section>
  }}

/-- The link to review for a layer: one relating a realization in `view` to the
node's Lean code, open ones first, else any the card shows touching `view`. -/
private def layerReview? (owner : String) (card : Card) (view : View) : Option Link :=
  let inView (address : Address) := address.node == owner && view.realizations.contains address.slug
  let isLean (address : Address) := address.node == owner && address.system == some `lean
  let touching := card.links.filter fun link => (link.source ++ link.target).any inView
  let toLean := touching.filter fun link => (link.source ++ link.target).any isLean
  let firstOpen (links : Array Link) := (links.find? card.isOpenLink).or links[0]?
  (firstOpen toLean).or (firstOpen touching)

/-- What the heading's "+N" is, for the Lean mark's preview: each other language the
card can show, with its status, and buttons that show it in place of the Lean code,
show it beside the Lean code, or open the review of its link to Lean on the card
(`[data-bp-layer-show]`, `[data-bp-link-review]`;
`VersoBlueprintVir.PageUi.RealizationPopup` acts on them). Nothing when the card has a
single layer. -/
def alsoOnCard (owner : String) (card : Card) : Html := Id.run do
  let others := otherLayers card.node
  if others.isEmpty then return .empty
  let action (label : String) (attrs : Array (String × String)) : Html :=
    .element "button" (#[("type", "button"), ("class", "bp_layer_show")] ++ attrs) (.text label)
  let row (view : View) : Html :=
    let address := layerAddress owner view.language
    let review := match layerReview? owner card view with
      | some link => action "Review" #[("data-bp-link-review", reviewAddress owner link)]
      | none => .empty
    {{
      <li class="bp_layer_show_row">
        <span class="bp_layer_show_name">{{.text (languageName view.language)}}</span>
        {{statusBadge (layerStatus view)}}
        <span class="bp_layer_show_actions">
          {{action "Show" #[("data-bp-layer-show", address)]}}
          {{action "Side by side" #[("data-bp-layer-show", address), ("data-bp-layer-side", "")]}}
          {{review}}
        </span>
      </li>
    }}
  return {{
    <section class="bp_layer_shows" aria-label="Also on this card">
      <span class="bp_comparison_label">{{.text s!"Also on this card · +{others.size}"}}</span>
      <ul class="bp_layer_show_rows">{{Html.seq (others.map row)}}</ul>
    </section>
  }}

/-- The card's Lean code with its other formal realizations as layers, Lean first: one
shown at a time, or Lean beside another when side by side is on and the card is wide
enough. The layer and side by side are hidden radios and a checkbox, chosen from the
Lean mark's popup (`alsoOnCard`) or by address (`#bp-view=<node>/<language>`); plain
CSS does the switching, and the page fills document text when a layer first shows.
`group` names the radio group, unique on the page. Just `lean` when the node has
nothing else to show (`otherLayers`). -/
def layers (owner : String) (card : Card) (previews : Previews) (group : String) (lean : Html) : Html := Id.run do
  let node := card.node
  let others := otherLayers node
  let some leanView := node.views.find? (·.language == "lean") | return lean
  if others.isEmpty then return lean
  let choice (view : View) (checked : Bool) : Html :=
    let attrs := #[("type", "radio"), ("name", group), ("value", view.language),
        ("id", layerAddress owner view.language)] ++
      (if checked then #[("checked", "checked")] else #[])
    .element "label" #[("class", "bp_layer_choice")] (.element "input" attrs .empty)
  -- Side by side keeps Lean in the first column; the layer chosen, or the first other
  -- one while Lean is chosen, takes the second. Lean's column says what it is, as the
  -- other layers' part headings do.
  return {{
    <div class="bp_layers" data-bp-owner={{owner}}>
      <div class="bp_layer_tools" hidden="hidden">
        <div class="bp_layer_bar">{{choice leanView true}}{{Html.seq <| others.map (choice · false)}}</div>
        <label class="bp_side_by_side">
          {{.element "input" #[("type", "checkbox"), ("name", s!"{group}-side-by-side")] .empty}}
        </label>
      </div>
      <div class="bp_layer_stage">
        <section class="bp_layer" data-bp-layer="lean" tabindex="-1" aria-label="Lean">
          <div class="bp_layer_caption">"Lean"{{statusBadge (layerStatus leanView)}}</div>
          {{lean}}
        </section>
        {{Html.seq <| others.map (layer previews owner node)}}
      </div>
    </div>
  }}

private def claimItem (popups : Bool) (address name : String) (status : StatusText) (interpretations : Array String := #[]) : Html := {{
  <li class="bp_open_claim">
    {{opener popups address "bp_open_claim_name" (.text name)}}
    {{statusBadge status}}
    {{Html.seq <| interpretations.map fun text => {{
      <span class="bp_realization_claim">{{.text text}}</span>
    }}}}
  </li>
}}

/-- The count of `owner`'s open claims, for the heading beside the Lean mark, with
a hover listing them; nothing when none is open. -/
def openClaims (owner : String) (card : Card) (popups : Bool) : Html := Id.run do
  let count := card.openClaims.count
  if count == 0 then return .empty
  let realizations := card.openRealizations.map fun r =>
    claimItem popups (realizationAddress owner r) (realizationName r.language r.role) (realizationStatus r)
  let links := card.openLinks.map fun link =>
    claimItem popups (compareAddress owner link) (linkEnds owner card.node link) (linkStatus link)
      (link.claims.filterMap fun claim =>
        if claim.interpretation.isEmpty then none else some claim.interpretation)
  let label := s!"{count} open"
  return Informal.HoverRender.templatePreviewRoot
    "bp_open_claims_root"
    "bp_open_claims_chip"
    "bp_open_claims_chip_active"
    "bp_open_claims_tpl"
    "data-bp-preview-id"
    s!"bp-open-claims-{owner}"
    s!"{count} open {if count == 1 then "claim" else "claims"}"
    "bp_open_claims_panel"
    (trigger := .text label)
    (body := {{ <ul class="bp_open_claims">{{Html.seq (realizations ++ links)}}</ul> }})
    (focusable := true)
    (ariaLabel? := some s!"{label}: claims beside the Lean code that are not complete")
    (eyebrow := "Open claims")
    (closeLabel := "Close open claims")

/-- How many links the strip shows before folding the settled rest. -/
private def stripShown : Nat := 3

/-- The card's links, always on it under the statement: one pill each (`linkPill`),
open ones first. Open links always show; past `stripShown`, the settled rest, reviewed
or not assessed, fold under "N more". Each names both ends as read on this card, such
as "Prose statement ↔ Lean statement". One pill is open at a time. Nothing when the
card renders no popups (`shows`) or shows no links (`Card.links`). Which links are open
is completion's (`Card.isOpenLink`), as for the count. -/
def linkStrip (owner : String) (card : Card) : Html := Id.run do
  unless shows card do return .empty
  let node := card.node
  let links := card.links
  if links.isEmpty then return .empty
  let open_ := links.filter card.isOpenLink
  let settled := links.filter (!card.isOpenLink ·)
  -- Folding one link saves nothing.
  let keep := if open_.size + settled.size > stripShown + 1 then stripShown - min stripShown open_.size else settled.size
  let group := s!"bp-links-{owner}"
  let pill (link : Link) := linkPill owner link (linkEnds owner node link) group
  let rest := settled.extract keep settled.size
  let more := if rest.isEmpty then Html.empty else {{
    <details class="bp_link_more">
      <summary class="bp_link_more_summary">{{.text s!"{rest.size} more"}}</summary>
      <div class="bp_link_pills">{{Html.seq (rest.map pill)}}</div>
    </details>
  }}
  return {{
    <div class="bp_link_pills bp_card_links" role="group" aria-label="Links">
      {{Html.seq ((open_ ++ settled.extract 0 keep).map pill)}}{{more}}
    </div>
  }}

end Informal.RealizationsSection
