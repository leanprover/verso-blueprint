/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoManual
import VersoBlueprint.Informal.RealizationDisplay

/-!
The realizations part of a statement's card: one row per language with its
statement and proof status, then the links between realizations.

The part appears only when a node has more than its Lean code and prose: a
realization in another language, or a link. Prose then gets a row only when a
link touches one of its realizations, since the block's own text already shows it. Wording comes from
the registry results the display view copies; nothing is evaluated here.
-/

namespace Informal.RealizationsSection

open Verso.Output Html
open Informal.RealizationDisplay

/-- Reader-facing name of a realization language. -/
def languageName : String → String
  | "lean" => "Lean"
  | "verso" => "Prose"
  | "rocq" => "Rocq"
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
  | _ => { text := "not assessed", classSuffix := "unassessed" }

def linkStatus (link : Link) : StatusText :=
  let reviewers := (link.reviewers ++ link.claims.flatMap (·.reviewers)).toList.eraseDups
  if link.reviewOutOfDate || link.claims.any (·.reviewOutOfDate) then
    { text := "↻ review out of date", classSuffix := "stale" }
  else match link.status with
    | "complete" => { text := if reviewers.isEmpty then "✓ checked" else "✓ reviewed", classSuffix := "complete" }
    | "pending" | "blocked" =>
      if reviewers.isEmpty then { text := "◐ open", classSuffix := "open" }
      else { text := s!"◐ awaiting review by {", ".intercalate reviewers}", classSuffix := "open" }
    | _ => { text := "not assessed", classSuffix := "unassessed" }

/-- Whether the node shows the part: anything beyond its Lean code and prose. -/
def shows (node : Node) : Bool :=
  !node.links.isEmpty || node.realizations.any fun r => r.language != "lean" && r.language != "verso"

private def statusCell (status? : Option StatusText) : Html :=
  match status? with
  | some status =>
    {{ <td><span class={{s!"bp_realization_status bp_realization_status_{status.classSuffix}"}}>{{.text status.text}}</span></td> }}
  | none => {{ <td><span class="bp_realization_status bp_realization_status_none">"—"</span></td> }}

private def sourceCell (rows : Array Realization) : Html :=
  let declarations := (rows.flatMap (·.declarations)).toList.eraseDups
  let documents := (rows.flatMap (·.documentNames)).toList.eraseDups
  if rows.any (·.language == "verso") then
    {{ <td class="bp_realization_source">"this block's text"</td> }}
  else if !declarations.isEmpty then
    {{ <td class="bp_realization_source">{{Html.seq <| (declarations.map fun d => ({{ <code>{{.text d}}</code> }} : Html)).intersperse (.text ", ") |>.toArray}}</td> }}
  else
    {{ <td class="bp_realization_source">{{.text (", ".intercalate documents)}}</td> }}

/-- The address of one end of a link, named for readers of `owner`'s card. -/
private def endpointName (owner : String) (node : Node) (address : Address) : String :=
  let local? := if address.node == owner then node.realizations.find? (·.slug == address.slug) else none
  match local? with
  | some realization => realizationName realization.language realization.role
  | none => s!"{address.slug} of {address.node}"

private def linkItem (owner : String) (node : Node) (link : Link) : Html :=
  let names (addresses : Array Address) := ", ".intercalate (addresses.map (endpointName owner node)).toList
  let relation := if link.kind == "proves" then "proves" else "→"
  let status := linkStatus link
  let claims := link.claims.filter (!·.interpretation.isEmpty)
  {{
    <li class="bp_realization_link">
      <span class="bp_realization_link_ends">{{.text s!"{names link.source} {relation} {names link.target}"}}</span>
      <span class={{s!"bp_realization_status bp_realization_status_{status.classSuffix}"}}>{{.text status.text}}</span>
      {{Html.seq <| claims.map fun claim => {{
        <span class="bp_realization_claim">{{.text claim.interpretation}}</span>
      }}}}
    </li>
  }}

/-- The part for `owner`'s card, or nothing when there is nothing beyond Lean and prose. -/
def render (owner : String) (node : Node) : Html := Id.run do
  unless shows node do return .empty
  let linkedSlugs := node.links.flatMap fun link =>
    (link.source ++ link.target).filterMap fun a => if a.node == owner then some a.slug else none
  let linkedLanguages := node.realizations.filterMap fun r =>
    if linkedSlugs.contains r.slug then some r.language else none
  let visible := node.realizations.filter fun r =>
    r.language != "verso" || linkedLanguages.contains r.language
  let languages := (visible.map (·.language)).toList.eraseDups.toArray
  let rows := languages.map fun language =>
    let mine := visible.filter (·.language == language)
    let statusFor (role : String) := (mine.find? (·.role == role)).map realizationStatus
    {{
      <tr>
        <th scope="row">{{.text (languageName language)}}</th>
        {{sourceCell mine}}
        {{statusCell (statusFor "statement")}}
        {{statusCell (statusFor "proof")}}
      </tr>
    }}
  let links := if node.links.isEmpty then Html.empty else {{
    <ul class="bp_realization_links" aria-label="Links between realizations">
      {{Html.seq <| node.links.map (linkItem owner node)}}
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

end Informal.RealizationsSection
