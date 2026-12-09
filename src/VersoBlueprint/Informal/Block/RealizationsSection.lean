/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoManual
import VersoBlueprint.Informal.RealizationDisplay
import VersoBlueprint.Lib.HoverRender

/-!
A node's realizations on its card. The heading's mark keeps meaning the Lean code's
status; claims elsewhere that are still open, such as a pending review or an
unfinished realization in another language, are a count beside it (`openClaims`),
and hovering the count lists them. `RealizationDisplay.Node.openClaimCount` is the
one definition of that count, so every surface that shows it agrees.

Wording comes from the registry results the display view copies; nothing is
evaluated here.

The Lean code popup says why the node's Lean realizations are not complete
(`explanationsFor`), with the records `vbp query why-not-complete` prints.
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

/-- A standing as a short phrase. `complete` is the phrase for a complete subject, and
`reviewers` are named while a review is awaited. -/
private def standingText (standing : Validation.Standing) (complete : String)
    (reviewers : List String := []) : StatusText :=
  match standing with
  | .complete => { text := s!"✓ {complete}", classSuffix := "complete" }
  | .linked => { text := "⇄ via its link", classSuffix := "linked" }
  | .waiting => { text := "◐ waiting on prerequisites", classSuffix := "open" }
  | .awaitingReview =>
    let by_ := if reviewers.isEmpty then "" else s!" by {", ".intercalate reviewers}"
    { text := s!"◐ awaiting review{by_}", classSuffix := "open" }
  | .reviewOutOfDate => { text := "↻ review out of date", classSuffix := "stale" }
  | .unfinished => { text := "⚠ unfinished", classSuffix := "unfinished" }
  | .stub => { text := "⚠ a stub", classSuffix := "unfinished" }
  | .missing => { text := "⚠ missing", classSuffix := "unfinished" }
  | .unassessed => { text := "not assessed", classSuffix := "unassessed" }

def realizationStatus (realization : Realization) : StatusText :=
  standingText realization.standing (if realization.role == "proof" then "complete" else "checked")

/-- A link's status: the registry's standing, which includes its claims', naming the
reviews still awaited. -/
def linkStatus (link : Link) : StatusText :=
  let requirements := link.allRequirements
  let reviewed := requirements.any (·.kind == "review")
  standingText link.standing (if reviewed then "reviewed" else "checked") (pendingReviewers requirements)

private def statusBadge (status : StatusText) : Html :=
  {{ <span class={{s!"bp_realization_status bp_realization_status_{status.classSuffix}"}}>{{.text status.text}}</span> }}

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
  else if requirement.status != .complete && requirement.localStatus == .complete then
    { text := "◐ waiting on prerequisites", classSuffix := "open" }
  else match requirement.status with
    | .complete => { text := "✓ met", classSuffix := "complete" }
    | .pending => { text := "◐ open", classSuffix := "open" }
    | .blocked => { text := "⚠ blocked", classSuffix := "unfinished" }
    | .unassessed => { text := "not assessed", classSuffix := "unassessed" }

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

/-- A slug such as `rocq.statement` read as "Rocq statement". -/
private def slugName (slug : String) : String :=
  match slug.splitOn "." with
  | [language, role] => realizationName language ((role.splitOn "-").headD role)
  | _ => slug

/-- A requirement's subject in readers' terms, from `owner`'s card. -/
private def refSubject (owner : String) (ref : RequirementRef) : Html :=
  let elsewhere := if ref.node == owner || ref.node.isEmpty then "" else s!" of {ref.node}"
  match ref.kind with
  | "realization" | "declaration" =>
    let name := slugName ref.subject ++ elsewhere
    if ref.declaration.isEmpty then .text name
    else {{ {{.text s!"{name}, "}}<code>{{.text ref.declaration}}</code> }}
  | kind =>
    .text (if kind == "claim" then s!"claim {ref.claim} of link {ref.subject}{elsewhere}"
      else s!"link {ref.subject}{elsewhere}")

private def refItem (owner : String) (ref : RequirementRef) : Html :=
  {{ <li>{{refSubject owner ref}}{{.text s!" · {ref.name}"}}</li> }}

/-- What a note code means for readers. -/
private def noteText : String → String
  | "no-requirements" => "Nothing checks this yet, so it is not assessed."
  | "unchecked-content" => "Some of its selected content has no check yet, so it is not assessed."
  | other => other

/-- The "Why not complete?" answer for one realization or link: the records
`vbp query why-not-complete` prints, in the order to act on them. -/
def explanationHtml (owner : String) (explanation : Explanation) : Html :=
  let note := if explanation.note.isEmpty then Html.empty else {{
    <p class="bp_explain_note"><code>{{.text explanation.note}}</code>" "{{.text (noteText explanation.note)}}</p>
  }}
  let lead := if explanation.standing == .waiting then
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
      <span class="bp_explain_where">{{refSubject owner requirement.ref}}{{.text s!" · {requirement.ref.name}"}}</span>
      {{reasonList requirement.reasons}}
      {{evidenceList requirement}}
    }}
  let steps := explanation.blocking.map fun requirement =>
    let first := isStart requirement
    let waits := if requirement.waitsOn.isEmpty then Html.empty else {{
      <div class="bp_explain_waits">
        <span>{{.text (if requirement.inCycle then "In a cycle with" else "Waits on")}}</span>
        <ul>{{Html.seq (requirement.waitsOn.map (refItem owner))}}</ul>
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
      <span class="bp_explain_where">{{refSubject owner requirement.ref}}{{.text s!" · {requirement.ref.name}"}}</span>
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
def explanationsFor (owner : String) (node : Node) (rows : Array Realization) : Html :=
  Html.seq <| rows.filterMap fun r => (node.explainRealization? r).map fun explanation => {{
    <div class="bp_explain_of">
      <span class="bp_explain_of_name">{{.text (realizationName r.language r.role)}}</span>
      {{explanationHtml owner explanation}}
    </div>
  }}

private def claimItem (name : String) (status : StatusText) (interpretations : Array String := #[]) : Html := {{
  <li class="bp_open_claim">
    <span class="bp_open_claim_name">{{.text name}}</span>
    {{statusBadge status}}
    {{Html.seq <| interpretations.map fun text => {{
      <span class="bp_realization_claim">{{.text text}}</span>
    }}}}
  </li>
}}

/-- The count of `owner`'s open claims, for the heading beside the Lean mark, with
a hover listing them; nothing when none is open. -/
def openClaims (owner : String) (node : Node) : Html := Id.run do
  let count := node.openClaimCount owner
  if count == 0 then return .empty
  let realizations := node.openRealizations.map fun r =>
    claimItem (realizationName r.language r.role) (realizationStatus r)
  let links := (node.openLinks owner).map fun link =>
    claimItem (linkEnds owner node link) (linkStatus link)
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

end Informal.RealizationsSection
