/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoManual
import VersoBlueprint.Informal.RealizationDisplay
import VersoBlueprint.Lib.PreviewResources

/-!
The realizations part of a statement's card: one row per language with its
statement and proof status, then the links between realizations.

The part appears only when a node has more than its Lean code and prose: a
realization in another language, or a link. Prose then gets a row only when a
link touches one of its realizations, since the block's own text already shows it.
Wording comes from the registry results the display view copies; nothing is
evaluated here.

When the page can preview the node's content, the part opens popups
(`realization-popups.mjs`). Each status opens its realization: its content, its
requirements and the links touching it. Each link opens a comparison: its claims,
what they assume and their review state, above the realizations it relates, side
by side. Popups are rendered here into templates beside their buttons, so the page
only places them and fills in previews.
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

/-- A status as a short phrase and the class suffix that colours it. -/
structure StatusText where
  text : String
  classSuffix : String

def realizationStatus (realization : Realization) : StatusText :=
  match realization.status with
  | "complete" =>
    { text := if realization.role == "proof" then "✓ complete" else "✓ checked", classSuffix := "complete" }
  | "pending" | "blocked" =>
    if realization.localComplete then
      { text := "◐ waiting on prerequisites", classSuffix := "open" }
    else
      { text := "⚠ unfinished", classSuffix := "unfinished" }
  | _ =>
    if realization.checkedThrough.isEmpty then { text := "not assessed", classSuffix := "unassessed" }
    else { text := "⇄ via its link", classSuffix := "linked" }

/-- The review state of a link or claim, from its status and required reviewers. -/
private def reviewStatus (status : String) (outOfDate : Bool) (reviewers : List String) : StatusText :=
  if outOfDate then
    { text := "↻ review out of date", classSuffix := "stale" }
  else match status with
    | "complete" => { text := if reviewers.isEmpty then "✓ checked" else "✓ reviewed", classSuffix := "complete" }
    | "pending" | "blocked" =>
      if reviewers.isEmpty then { text := "◐ open", classSuffix := "open" }
      else { text := s!"◐ awaiting review by {", ".intercalate reviewers}", classSuffix := "open" }
    | _ => { text := "not assessed", classSuffix := "unassessed" }

def linkStatus (link : Link) : StatusText :=
  reviewStatus link.status (link.reviewOutOfDate || link.claims.any (·.reviewOutOfDate))
    (link.reviewers ++ link.claims.flatMap (·.reviewers)).toList.eraseDups

/-- A review state in a comparison: a short badge, then a sentence when it adds
something the badge does not say. -/
private def reviewDetail (status : String) (outOfDate : Bool) (reviewers : List String) :
    StatusText × Option String :=
  let names := ", ".intercalate reviewers
  if outOfDate then
    ({ text := "↻ review out of date", classSuffix := "stale" },
      some (if names.isEmpty then "The selected review was made for earlier content."
        else s!"The selected review by {names} was made for earlier content."))
  else match status with
    | "complete" =>
      if names.isEmpty then ({ text := "✓ checked", classSuffix := "complete" }, none)
      else ({ text := s!"✓ reviewed by {names}", classSuffix := "complete" }, none)
    | "pending" | "blocked" =>
      if names.isEmpty then ({ text := "◐ open", classSuffix := "open" }, some "Some requirements are not met yet.")
      else ({ text := "◐ awaiting review", classSuffix := "open" }, some s!"Needs a review by {names}.")
    | _ => ({ text := "not assessed", classSuffix := "unassessed" }, none)

/-- Whether the node shows the part: anything beyond its Lean code and informal
text, which is when it offers views to switch between. -/
def shows (node : Node) : Bool :=
  !node.views.isEmpty

private def statusBadge (status : StatusText) : Html :=
  {{ <span class={{s!"bp_realization_status bp_realization_status_{status.classSuffix}"}}>{{.text status.text}}</span> }}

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


/-- What some realizations select: the block's text, declarations, or documents. -/
private def sourceText (rows : Array Realization) : Html :=
  let declarations := (rows.flatMap (·.declarations)).toList.eraseDups
  let documents := (rows.flatMap (·.documents.map (·.name))).toList.eraseDups
  if rows.any (·.language == "verso") then .text "this block's text"
  else if !declarations.isEmpty then codeList declarations
  else .text (", ".intercalate documents)

private def sourceCell (rows : Array Realization) : Html :=
  {{ <td class="bp_realization_source">{{sourceText rows}}</td> }}

/-- Preview keys for the content a comparison shows, from the page's preview cache. -/
structure Previews where
  /-- The rendered inline Lean code that defines a declaration. -/
  leanCode : String → Option String
  /-- A node's prose for one role (`statement` or `proof`), given the node's label. -/
  prose : String → String → Option String
  /-- Chooses between a preview and its fallback once the page knows which keys it has. -/
  render : PreviewResources.Render := PreviewResources.immediate

/-- The realization at one end of a link, when it belongs to this card's node. -/
private def endpoint? (owner : String) (node : Node) (address : Address) : Option Realization :=
  if address.node == owner then node.realizations.find? (·.slug == address.slug) else none

/-- The address of one end of a link, named for readers of `owner`'s card. -/
private def endpointName (owner : String) (node : Node) (address : Address) : String :=
  match endpoint? owner node address with
  | some realization => realizationName realization.language realization.role
  | none => s!"{address.slug} of {address.node}"

private def linkEnds (owner : String) (node : Node) (link : Link) : String :=
  let names (addresses : Array Address) := ", ".intercalate (addresses.map (endpointName owner node)).toList
  let relation := if link.kind == "proves" then "proves" else "→"
  s!"{names link.source} {relation} {names link.target}"

private def previewSlots (previews : Previews) (keys : List String) : Html :=
  Html.seq <| keys.toArray.filterMap PreviewKey.ofString? |>.map fun key =>
    PreviewResources.select previews.render #[key]
      (fun key => .element "div" #[("class", "bp_comparison_preview"), ("data-bp-preview-slot", key.value)] .empty)
      (fun _ => {{ <p class="bp_comparison_note">"This content has no rendered preview."</p> }})

/-- A realization's documents. Their text stays in the manifest, which the page
reads when the popup opens, so pages do not carry every document. Each is captioned
with its name unless the surrounding header already names it (`captions := false`). -/
private def documentFigures (address : Address) (documents : Array Document) (captions := true) : Html :=
  Html.seq <| documents.mapIdx fun index document =>
    -- Prose wraps; code keeps its lines and scrolls.
    let prose := [".txt", ".md", ".markdown", ".tex"].any fun (suffix : String) => document.name.endsWith suffix
    if document.text.isEmpty then
      {{ <p class="bp_comparison_note">{{.text s!"{document.name}: its text was not captured."}}</p> }}
    else {{
      <figure class={{if prose then "bp_comparison_document bp_comparison_document_prose" else "bp_comparison_document"}}>
        {{if captions then {{ <figcaption>{{.text document.name}}</figcaption> }} else .empty}}
        {{.element "pre" #[("data-bp-document-node", address.node), ("data-bp-document-slug", address.slug),
          ("data-bp-document-index", toString index)] .empty}}
      </figure>
    }}

/-- What one side of a comparison shows, and a key naming that content.
Realizations with the same content, such as the statement and proof in one Rocq
file, share a side. -/
private def sideContent (previews : Previews) (owner : String) (node : Node) (address : Address)
    (captions := true) : String × Html :=
  let documents (realization : Realization) :=
    (s!"documents:{realization.documents.map (·.name)}", documentFigures address realization.documents captions)
  match endpoint? owner node address with
  | none =>
    (s!"node:{address.node}",
      {{ <p class="bp_comparison_note">{{.text s!"This realization belongs to {address.node}."}}</p> }})
  | some realization =>
    -- Informal text is what the block shows: its prose, or the Markdown or TeX it adopted.
    if informalLanguage realization.language then
      match previews.prose address.node realization.role with
      | some key => (s!"previews:{[key]}", previewSlots previews [key])
      | none => documents realization
    else if realization.language == "lean" then
      let keys := (realization.declarations.filterMap previews.leanCode).toList.eraseDups
      if keys.isEmpty then
        (s!"declarations:{realization.declarations}",
          {{ <p class="bp_comparison_note">{{codeList realization.declarations.toList}}</p> }})
      else (s!"previews:{keys}", previewSlots previews keys)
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
          <span class="bp_comparison_side_name">{{.text (" and ".intercalate (addresses.map (endpointName owner node)).toList)}}</span>
          {{(status.map statusBadge).getD .empty}}
        </div>
        <div class="bp_comparison_side_body">{{body}}</div>
      </section>
    }}

private def reviewLine (status : String) (outOfDate : Bool) (reviewers : List String) : Html :=
  let (badge, sentence?) := reviewDetail status outOfDate reviewers
  {{
    <p class="bp_comparison_review">
      {{statusBadge badge}}
      {{(sentence?.map fun sentence => Lean.Html.text s!" {sentence}").getD .empty}}
    </p>
  }}

private def claimSection (claim : Claim) (contract : Html) : Html :=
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
      {{reviewLine claim.status claim.reviewOutOfDate claim.reviewers.toList.eraseDups}}
      {{contract}}
    </section>
  }}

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
  else if requirement.status != "complete" && requirement.localStatus == "complete" then
    { text := "◐ waiting on prerequisites", classSuffix := "open" }
  else match requirement.status with
    | "complete" => { text := "✓ met", classSuffix := "complete" }
    | "pending" => { text := "◐ open", classSuffix := "open" }
    | "blocked" => { text := "⚠ blocked", classSuffix := "unfinished" }
    | _ => { text := "not assessed", classSuffix := "unassessed" }

private def reasonItem (reason : Reason) : Html :=
  let about := if reason.node.isEmpty then Html.empty else {{ " ("<code>{{.text reason.node}}</code>")" }}
  {{ <li class="bp_explain_reason"><code>{{.text reason.code}}</code>" "{{.text reason.message}}{{about}}</li> }}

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
currency, or the axioms a checked proof relies on. -/
private def evidenceItem (requirement : Requirement) (evidence : Evidence) : Option Html :=
  let code (text : String) : Html := {{ <code>{{.text text}}</code> }}
  if evidence.kind == "review" then
    let marks : Array Html :=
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
private def evidenceList (requirement : Requirement) : Html :=
  let items := requirement.evidence.filterMap (evidenceItem requirement)
  if items.isEmpty then .empty
  else {{ <ul class="bp_evidence_list">{{Html.seq items}}</ul> }}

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

/-- A slug such as `rocq.statement` read as "Rocq statement". -/
private def slugName (slug : String) : String :=
  match slug.splitOn "." with
  | [language, role] => realizationName language ((role.splitOn "-").headD role)
  | _ => slug

/-- A requirement's subject in readers' terms, from `owner`'s card. A realization
of the card's own node links to its popup. -/
private def refSubject (owner : String) (ref : RequirementRef) (linkRefs : Bool := true)
    (here : String := "") : Html :=
  let elsewhere := if ref.node == owner || ref.node.isEmpty then "" else s!" of {ref.node}"
  match ref.kind with
  | "realization" | "declaration" =>
    let name := slugName ref.subject ++ elsewhere
    let text : Html := if ref.declaration.isEmpty then .text name
      else {{ {{.text s!"{name}, "}}<code>{{.text ref.declaration}}</code> }}
    if linkRefs && ref.node == owner then
      .element "a" #[("href", s!"#bp-realization={ref.node}%2F{ref.subject}")] text
    else text
  | kind =>
    let text := if kind == "claim" then s!"claim {ref.claim} of link {ref.subject}{elsewhere}"
      else s!"link {ref.subject}{elsewhere}"
    if linkRefs && ref.node == owner && ref.subject != here then
      .element "a" #[("href", s!"#bp-compare={ref.node}%2F{ref.subject}")] (.text text)
    else .text text

private def refItem (owner : String) (linkRefs : Bool) (here : String) (ref : RequirementRef) : Html :=
  {{ <li>{{refSubject owner ref linkRefs here}}{{.text s!" · {ref.name}"}}</li> }}

/-- What a note code means for readers. -/
private def noteText : String → String
  | "no-requirements" => "Nothing checks this yet, so it is not assessed."
  | "unchecked-content" => "Some of its selected content has no check yet, so it is not assessed."
  | other => other

/-- The "Why not complete?" answer for one realization or link: the records
`vbp query why-not-complete` prints, in the order to act on them. With `linkRefs`,
the card's own realizations and links link to their popups, except the link
`here`, whose page this is. -/
def explanationHtml (owner : String) (explanation : Explanation) (linkRefs : Bool := true)
    (here : String := "") : Html :=
  let note := if explanation.note.isEmpty then Html.empty else {{
    <p class="bp_explain_note"><code>{{.text explanation.note}}</code>" "{{.text (noteText explanation.note)}}</p>
  }}
  let lead := if explanation.localComplete then
      {{ <p class="bp_explain_lead">"Its own evidence passes; it waits on prerequisites."</p> }}
    else Html.empty
  -- The explanation names where to act first; that step is marked.
  let isStart (requirement : Requirement) := explanation.start == some requirement.ref
  let causes := explanation.causes.map fun requirement =>
    let first := isStart requirement
    .element "li" #[("class", if first then "bp_explain_step bp_explain_first" else "bp_explain_step")] {{
      {{if first then {{ <span class="bp_explain_first_label">"Start here"</span> }} else Html.empty}}
      <div class="bp_explain_step_head">
        <span class="bp_realization_requirement_text">{{requirementText requirement}}</span>
        {{statusBadge (requirementStatus requirement)}}
      </div>
      <span class="bp_explain_where">{{refSubject owner requirement.ref linkRefs here}}{{.text s!" · {requirement.ref.name}"}}</span>
      {{reasonList requirement.reasons}}
      {{evidenceList requirement}}
    }}
  let steps := explanation.blocking.map fun requirement =>
    let first := isStart requirement
    let waits := if requirement.waitsOn.isEmpty then Html.empty else {{
      <div class="bp_explain_waits">
        <span>{{.text (if requirement.inCycle then "In a cycle with" else "Waits on")}}</span>
        <ul>{{Html.seq (requirement.waitsOn.map (refItem owner linkRefs here))}}</ul>
      </div>
    }}
    let cycle := if requirement.inCycle then {{
      <p class="bp_explain_cycle">"These requirements require one another, so none can complete, whatever their own evidence."</p>
    }} else Html.empty
    .element "li" #[("class", if first then "bp_explain_step bp_explain_first" else "bp_explain_step")] {{
      {{if first then {{ <span class="bp_explain_first_label">"Start here"</span> }} else Html.empty}}
      <div class="bp_explain_step_head">
        <span class="bp_realization_requirement_text">{{requirementText requirement}}</span>
        {{statusBadge (requirementStatus requirement)}}
      </div>
      <span class="bp_explain_where">{{refSubject owner requirement.ref linkRefs here}}{{.text s!" · {requirement.ref.name}"}}</span>
      {{reasonList requirement.reasons}}
      {{evidenceList requirement}}
      {{waits}}
      {{cycle}}
    }}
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
def explanationsFor (owner : String) (node : Node) (rows : Array Realization) (linkRefs : Bool := true) : Html :=
  Html.seq <| rows.filterMap fun r => (node.explainRealization? r).map fun explanation => {{
    <div class="bp_explain_of">
      <span class="bp_explain_of_name">{{.text (realizationName r.language r.role)}}</span>
      {{explanationHtml owner explanation linkRefs}}
    </div>
  }}

/-- What a realization nothing checks, but complete links tie to checked content, says. -/
private def checkedThroughNote : Html :=
  {{ <p class="bp_comparison_note bp_checked_through">"Nothing checks this text itself. Its links below tie it to checked content, and they are complete."</p> }}

/-- The comparison a link opens, as a template the page fills with previews. -/
private def comparison (previews : Previews) (owner : String) (node : Node) (link : Link) : Html :=
  let claims := link.claims.filter (!·.interpretation.isEmpty)
  let reviewers := link.reviewers.toList.eraseDups
  -- The contract, less what "Why not complete?" already explains.
  let explanation? := node.explainLink? link
  let explained := (explanation?.map (·.blocking.map (·.ref))).getD #[]
  let contract (label : String) (requirements : Array Requirement) :=
    contractList label (requirements.filter (!explained.contains ·.ref))
  -- The link's own review state, unless its claims already say everything.
  let linkReview :=
    if claims.isEmpty || link.reviewOutOfDate || !reviewers.isEmpty then
      reviewLine link.status link.reviewOutOfDate reviewers
    else .empty
  .element "template" #[("data-bp-popup-template", "")] {{
    <div class="bp_comparison">
      <div class="bp_comparison_claims">
        {{linkReview}}
        {{Html.seq <| claims.map fun claim => claimSection claim (contract "Requires" claim.requirements)}}
        {{contract "The link requires" link.requirements}}
      </div>
      {{(explanation?.map (explanationHtml owner (here := link.name))).getD .empty}}
      <div class="bp_comparison_sides">{{comparisonSides previews owner node link}}</div>
    </div>
  }}

/-- A button opening a popup of `kind` at `address`; its template follows it. -/
private def popupButton (kind address eyebrow title className tooltip : String) (contents : Html) : Html :=
  .element "button" #[("type", "button"), ("class", className),
    ("aria-haspopup", "dialog"), ("aria-expanded", "false"),
    ("data-bp-popup", kind), ("data-bp-popup-address", address),
    ("data-bp-popup-eyebrow", eyebrow), ("data-bp-popup-title", title), ("title", tooltip)] contents

private def kindName : String → String
  | "proves" => "Proof"
  | "correspondence" => "Correspondence"
  | other => other.capitalize

private def linkItem (previews? : Option Previews) (owner : String) (node : Node) (link : Link) : Html :=
  let ends := linkEnds owner node link
  let claims := link.claims.filter (!·.interpretation.isEmpty)
  let endsHtml : Html := match previews? with
    | none => {{ <span class="bp_realization_link_ends">{{.text ends}}</span> }}
    | some _ =>
      popupButton "compare" s!"{owner}/{link.name}" s!"Compare · {kindName link.kind}" ends
        "bp_realization_link_ends bp_realization_compare" "Compare these realizations" (.text ends)
  {{
    <li class="bp_realization_link">
      {{endsHtml}}
      {{(previews?.map fun previews => comparison previews owner node link).getD .empty}}
      {{statusBadge (linkStatus link)}}
      {{Html.seq <| claims.map fun claim => {{
        <span class="bp_realization_claim">{{.text claim.interpretation}}</span>
      }}}}
    </li>
  }}

/-- The popup for one realization, as a template the page fills with previews. -/
private def realizationPopup (previews : Previews) (owner : String) (node : Node) (realization : Realization) : Html :=
  let address : Address := { node := owner, slug := realization.slug }
  let (_, content) := sideContent previews owner node address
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
  let links := node.links.filter fun link => (link.source ++ link.target).contains address
  let linksHtml := if links.isEmpty then
      {{ <p class="bp_comparison_note">"No links touch this realization."</p> }}
    else {{
      <ul class="bp_realization_popup_links">
        {{Html.seq <| links.map fun link => {{
          <li>
            {{.element "button" #[("type", "button"), ("class", "bp_realization_compare"),
              ("data-bp-popup-opens", s!"compare {owner}/{link.name}")] (.text (linkEnds owner node link))}}
            {{statusBadge (linkStatus link)}}
          </li>
        }}}}
      </ul>
    }}
  .element "template" #[("data-bp-popup-template", "")] {{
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

/-- A row's status for one role; with previews, it opens the realization's popup. -/
private def statusCell (previews? : Option Previews) (owner : String) (node : Node)
    (realization? : Option Realization) : Html :=
  match realization?, previews? with
  | none, _ => {{ <td><span class="bp_realization_status bp_realization_status_none">"—"</span></td> }}
  | some realization, none => {{ <td>{{statusBadge (realizationStatus realization)}}</td> }}
  | some realization, some previews =>
    let name := realizationName realization.language realization.role
    {{
      <td>
        {{popupButton "realization" s!"{owner}/{realization.slug}" s!"Realization · {languageName realization.language}"
          name "bp_realization_open" s!"Open {name}" (statusBadge (realizationStatus realization))}}
        {{realizationPopup previews owner node realization}}
      </td>
    }}

/-- The part for `owner`'s card, or nothing when there is nothing beyond Lean and prose.
Links open comparisons only with `previews?`; a block rendered inside a preview has none. -/
def render (owner : String) (node : Node) (previews? : Option Previews := none) : Html := Id.run do
  unless shows node do return .empty
  let visible := node.realizations.filter fun r => node.views.any (·.realizations.contains r.slug)
  let languages := node.views.map (·.language)
  let rows := languages.map fun language =>
    let mine := visible.filter (·.language == language)
    let statusFor (role : String) := statusCell previews? owner node (mine.find? (·.role == role))
    {{
      <tr>
        <th scope="row">{{.text (languageName language)}}</th>
        {{sourceCell mine}}
        {{statusFor "statement"}}
        {{statusFor "proof"}}
      </tr>
    }}
  let links := if node.links.isEmpty then Html.empty else {{
    <ul class="bp_realization_links" aria-label="Links between realizations">
      {{Html.seq <| node.links.map (linkItem previews? owner node)}}
    </ul>
  }}
  return .element "div" #[("class", "bp_wrapper bp_realizations_wrapper"), ("data-bp-owner", owner)] {{
    <section class="bp_realizations" aria-label="Realizations">
      <span class="bp_realizations_eyebrow">"Realizations"</span>
      <table class="bp_realizations_table">
        <thead>
          <tr>
            <th scope="col"><span class="bp_visually_hidden">"Language"</span></th>
            <th scope="col"><span class="bp_visually_hidden">"Source"</span></th>
            <th scope="col">"Statement"</th>
            <th scope="col">"Proof"</th>
          </tr>
        </thead>
        <tbody>{{Html.seq rows}}</tbody>
      </table>
      {{links}}
    </section>
  }}

/-! ## Views

A card shows one view at a time: the realizations of one language. The default
view is today's card, with its Lean code. Another view keeps the block's prose,
the node's home, and replaces the Lean code with that language's content,
requirements and links. The heading's mark names the view's language and its
status, so a reader never takes one realization's result for another's.

Lean renders every view here; `realization-views.mjs` switches between them, per
card or for the whole page, and remembers the reader's page-wide choice.
-/

/-- The view a document shows until the reader chooses another. -/
def defaultView : String := "lean"

/-- A view's status as a symbol, a short phrase and the class suffix that colours it. -/
structure ViewMark where
  symbol : String
  text : String
  classSuffix : String

/-- The mark of a status in a view's terms, naming `role` when it is not empty. -/
def statusMark (status role : String) : ViewMark :=
  let (symbol, text, classSuffix) := match status with
    | "complete" => ("✓", "complete", "complete")
    | "waiting" => ("◐", "waiting on prerequisites", "open")
    | "unfinished" => ("⚠", "unfinished", "unfinished")
    -- Its own mark: a link ties it to checked content, but nothing checks it, so it
    -- must not read as ✓.
    | "linked" => ("⇄", "checked through its links", "linked")
    | _ => ("?", "not assessed", "unassessed")
  { symbol, classSuffix, text := if role.isEmpty then text else s!"{role} {text}" }

/-- How a `linked` view is checked, in readers' terms, such as "reviewed against Lean". -/
private def throughText (owner : String) (node : Node) (view : View) : Option String := do
  let links := node.links.filter (view.through.contains ·.name)
  if links.isEmpty then none
  let others := links.flatMap (fun link => (link.source ++ link.target).filterMap fun a =>
      if a.node != owner then none else
      (node.realizations.find? fun r => r.slug == a.slug && r.status == "complete" &&
        r.language != view.language).map (languageName ·.language))
    |>.toList.eraseDups
  if others.isEmpty then none
  let reviewed := links.all fun link => !(link.reviewers ++ link.claims.flatMap (·.reviewers)).isEmpty
  let against := " and ".intercalate others
  return if reviewed then s!"reviewed against {against}" else s!"linked to {against}"

def viewMark (owner : String) (node : Node) (view : View) : ViewMark :=
  let mark := statusMark view.status view.role
  if view.status == "linked" then
    { mark with text := (throughText owner node view).getD mark.text }
  else mark

private def markStatus (mark : ViewMark) : StatusText :=
  { text := s!"{mark.symbol} {mark.text}", classSuffix := mark.classSuffix }

private def roleRank : String → Nat
  | "statement" => 0
  | "proof" => 1
  | _ => 2

/-- A view's realizations, statement before proof. -/
private def viewRows (node : Node) (view : View) : Array Realization :=
  node.realizations.filter (view.realizations.contains ·.slug)
    |>.qsort (fun a b => roleRank a.role < roleRank b.role)

private def chevron : Html :=
  .element "svg" #[("width", "10"), ("height", "10"), ("viewBox", "0 0 12 12"), ("fill", "none"),
    ("stroke", "currentColor"), ("stroke-width", "1.6"), ("stroke-linecap", "round"),
    ("stroke-linejoin", "round"), ("aria-hidden", "true")]
    (.element "path" #[("d", "M3 4.5l3 3 3-3")] .empty)

/-- A menu choice, also read by the page-wide control: its view's name and mark. -/
private def viewChoice (owner : String) (node : Node) (view : View) : Html :=
  let mark := viewMark owner node view
  .element "button" (#[("type", "button"), ("role", "menuitemradio"), ("aria-checked", "false"),
      ("class", "bp_view_choice"), ("data-bp-view-choice", view.language),
      ("data-bp-view-name", languageName view.language), ("data-bp-view-symbol", mark.symbol),
      ("data-bp-view-status", mark.classSuffix), ("data-bp-view-status-text", mark.text)] ++
      (if informalLanguage view.language then #[("data-bp-view-informal", "")] else #[])) {{
    <span class="bp_view_choice_check" aria-hidden="true"></span>
    <span class="bp_view_choice_name">{{.text (languageName view.language)}}</span>
    <span class="bp_view_choice_source">{{sourceText (viewRows node view)}}</span>
    {{statusBadge (markStatus mark)}}
  }}

/-- The heading control that switches `owner`'s card between its views: the mark
of each other view, shown while it is chosen, and a button opening the menu.
Nothing when the node offers one view or less. -/
def switcher (owner : String) (node : Node) : Html := Id.run do
  if node.views.size < 2 then return .empty
  let others := node.views.size - 1
  let marks := node.views.filter (·.language != defaultView) |>.map fun view =>
    let mark := viewMark owner node view
    .element "span" #[("class", s!"bp_view_mark bp_realization_status_{mark.classSuffix}"),
        ("data-bp-view-mark", view.language), ("title", s!"Viewing the {languageName view.language} realization: {mark.text}"),
        ("hidden", "")] {{
      <span class="bp_view_mark_symbol" aria-hidden="true">{{.text mark.symbol}}</span>
      <span class="bp_view_mark_name">{{.text (languageName view.language)}}</span>
    }}
  let menu := .element "template" #[("data-bp-view-menu", "")] {{
    <div class="bp_view_menu">
      {{.element "div" #[("role", "menu"), ("aria-label", s!"View {owner} as")]
        (Html.seq (node.views.map (viewChoice owner node)))}}
      <div class="bp_view_menu_footer">
        <label class="bp_view_everywhere"><input type="checkbox" data-bp-view-everywhere=""/>" Use this view on every card"</label>
        <span class="bp_view_menu_note">{{.text s!"The document's default view is {languageName defaultView}."}}</span>
      </div>
    </div>
  }}
  return .element "span" #[("class", "bp_view_switcher"), ("data-bp-view-switcher", owner),
      ("data-bp-view-default", defaultView), ("data-bp-view-default-name", languageName defaultView)] {{
    {{Html.seq marks}}
    {{.element "button" #[("type", "button"), ("class", "bp_view_switcher_button"),
      ("aria-haspopup", "menu"), ("aria-expanded", "false"),
      ("title", s!"View this card as another realization ({others} more)"),
      ("aria-label", s!"Switch realization: {others} more")]
      {{ <span class="bp_view_switcher_count">{{.text s!"+{others}"}}</span>{{chevron}} }}}}
    {{menu}}
  }}

/-- What one view shows in place of the Lean code: its content, its requirements,
the links that touch it, and the other views. -/
private def viewPanel (previews : Previews) (owner : String) (node : Node) (view : View) : Html :=
  let rows := viewRows node view
  let name := languageName view.language
  let statuses := Html.seq <| rows.map fun r =>
    let mark := statusMark (viewStatus r) ""
    .element "span" #[("class", s!"bp_realization_status bp_realization_status_{mark.classSuffix}"),
      ("title", s!"{realizationName r.language r.role}: {mark.text}")] (.text s!"{mark.symbol} {r.role}")
  -- Realizations sharing a document, such as a statement and proof in one file, show it once.
  -- The header names the documents when no declaration is named there instead.
  let captions := rows.any (!·.declarations.isEmpty)
  let content : Html :=
    if informalLanguage view.language then .empty else Id.run do
      let mut seen : Array (Array String) := #[]
      let mut parts : Array Html := #[]
      for r in rows do
        let names := r.documents.map (·.name)
        if !names.isEmpty && seen.contains names then continue
        seen := seen.push names
        parts := parts.push (sideContent previews owner node { node := owner, slug := r.slug } captions).2
      return {{ <div class="bp_realization_view_content">{{Html.seq parts}}</div> }}
  -- Each realization that is not complete says why; complete ones list their requirements.
  let requirementsHtml := Html.seq <| rows.map fun r =>
    if !r.checkedThrough.isEmpty then checkedThroughNote
    else if (node.explainRealization? r).isSome then explanationsFor owner node #[r]
    else {{ <ul class="bp_realization_requirements">{{Html.seq <| r.requirements.map requirementItem}}</ul> }}
  let addresses := rows.map fun r => ({ node := owner, slug := r.slug } : Address)
  let links := node.links.filter fun link => (link.source ++ link.target).any addresses.contains
  let linksHtml := if links.isEmpty then
      {{ <p class="bp_comparison_note">{{.text s!"No links touch the {name} realizations."}}</p> }}
    else {{
      <ul class="bp_realization_popup_links">
        {{Html.seq <| links.map fun link => {{
          <li>
            {{.element "button" #[("type", "button"), ("class", "bp_realization_compare"),
              ("data-bp-popup-opens", s!"compare {owner}/{link.name}")] (.text (linkEnds owner node link))}}
            {{statusBadge (linkStatus link)}}
          </li>
        }}}}
      </ul>
    }}
  let others := node.views.filter (·.language != view.language) |>.map fun other =>
    let mark := viewMark owner node other
    .element "button" #[("type", "button"), ("class", "bp_view_also"), ("data-bp-view-choice", other.language)] {{
      <span class={{s!"bp_realization_status_{mark.classSuffix}"}} aria-hidden="true">{{.text mark.symbol}}</span>
      {{.text s!" {languageName other.language}"}}
    }}
  .element "div" #[("class", "bp_wrapper bp_realization_view_wrapper"), ("data-bp-owner", owner),
      ("data-bp-view-panel", view.language), ("hidden", "")] {{
    <section class="bp_realization_view" aria-label={{s!"{name} realization"}}>
      <div class="bp_realization_view_head">
        <span class="bp_realizations_eyebrow">{{.text name}}</span>
        <span class="bp_realization_source">{{sourceText rows}}</span>
        <span class="bp_realization_view_statuses">{{statuses}}</span>
      </div>
      {{content}}
      <div class="bp_realization_detail_part">
        <span class="bp_comparison_label">"Requirements"</span>
        {{requirementsHtml}}
      </div>
      <div class="bp_realization_detail_part">
        <span class="bp_comparison_label">{{.text s!"Links from {name}"}}</span>
        {{linksHtml}}
      </div>
      <div class="bp_view_also_row">
        <span>"Also realized in"</span>
        {{Html.seq others}}
      </div>
    </section>
  }}

/-- The hidden parts a card shows in its other views. Only pages that can preview
content get them, like the popups. -/
def viewPanels (owner : String) (node : Node) (previews? : Option Previews) : Html :=
  match previews? with
  | none => .empty
  | some previews =>
    if node.views.size < 2 then .empty else
    Html.seq <| node.views.filter (·.language != defaultView) |>.map (viewPanel previews owner node)

end Informal.RealizationsSection
