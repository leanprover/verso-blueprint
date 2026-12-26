/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Informal.OpenWork

public section

/-!
The links on a node's card: what relates its prose, its Lean code and its versions in
other systems, or relates it to another node.

Each link is one line with its state, and opens in place to show what it claims. Which
links a card has, and their titles, come from `RealizationDisplay.Index.cardLinks`. Why
a link is unfinished is in the card's open work (`OpenWork`), under the same title.
-/

namespace Informal.CardLinks

open Lean Verso.Genre Manual
open Verso.Output Html
open RealizationDisplay

/-- Store each node's links once, so that no card decodes the project's frontier. -/
def install (state : TraverseState) (index : RealizationDisplay.Index) : TraverseState :=
  index.semanticRelationsByNode.foldl (init := state) fun state label _ =>
    let links := index.cardLinks label
    if links.isEmpty then state else TraversalIndex.CardLinks.saveData state label links

/-- The links of one card, and the address each one's own starts with. -/
structure CardList where
  items : Array LinkItem := #[]
  card : String := ""

/-- The links for one rendered facet of a node, on the same card as its open work. -/
def CardList.of (state : TraverseState) (id : Verso.Multi.InternalId) (label : Name)
    (facet : PreviewCache.Facet) : CardList :=
  if OpenWork.cardFacet? state label != some facet then {} else
    let items := TraversalIndex.CardLinks.items state label
    if items.isEmpty then {} else { items, card := OpenWork.cardAddress state id }

private structure StandingView where
  symbol : String
  phrase : String
  tone : String

/-- A standing as decorative glyph, accessible wording, and CSS tone suffix. -/
private def standingView (standing : Validation.Standing) (reviewers : Array String := #[]) :
    StandingView :=
  let by_ := if reviewers.isEmpty then "" else s!" by {", ".intercalate reviewers.toList}"
  match standing with
  | .complete =>
    { symbol := "✓", phrase := if reviewers.isEmpty then "complete" else s!"reviewed{by_}", tone := "complete" }
  | .linked => { symbol := "✓", phrase := "complete through another link", tone := "complete" }
  | .waiting => { symbol := "◐", phrase := "waits on other work", tone := "open" }
  | .awaitingReview => { symbol := "◐", phrase := s!"awaits review{by_}", tone := "open" }
  | .reviewOutOfDate =>
    let phrase := if reviewers.size > 1 then s!"reviews{by_} are out of date"
      else s!"review{by_} is out of date"
    { symbol := "↻", phrase, tone := "open" }
  | .unfinished => { symbol := "⚠", phrase := "unfinished", tone := "open" }
  | .stub => { symbol := "⚠", phrase := "one end is a stub", tone := "open" }
  | .missing => { symbol := "⚠", phrase := "missing", tone := "open" }
  | .unassessed => { symbol := "?", phrase := "not assessed", tone := "unassessed" }

private def standingHtml (standing : Validation.Standing) (reviewers : Array String := #[]) : Html :=
  let view := standingView standing reviewers
  html%{
    <span class={s!"bp_card_link_standing bp_card_link_standing_{view.tone}"}>
      <span class="bp_card_link_symbol" aria-hidden="true">{.text view.symbol}</span>{.text s!" {view.phrase}"}
    </span>
  }

/-- A claim. Its own standing is shown when the link has multiple claims or the claim's
standing/reviewers differ from the link's summary line. -/
private def renderClaim (claim : LinkClaim) (showStanding : Bool) : Html :=
  let body : Html := if claim.interpretation.trimAscii.isEmpty then .empty else html%{
    <p>{.text claim.interpretation}</p>
  }
  let items := claim.assumptions.map fun assumption => html%{<li>{.text assumption}</li>}
  let assumptions : Html := if items.isEmpty then .empty else html%{
    <div class="bp_card_link_assumptions">{.text "Assumes:"}<ul>{items}</ul></div>
  }
  html%{
    <div class="bp_card_link_claim">
      {body}
      {assumptions}
      {if showStanding then standingHtml claim.standing claim.reviewers else .empty}
    </div>
  }

/-- One link. The address is on its line, which the browser focuses when it leads there.
The page's script opens the link then (`PageBehavior.jsInteractive`). A link that claims
nothing has nothing to open. -/
private def renderLink (card : String) (link : LinkItem) : Html :=
  let id := s!"{card}--link-{link.address}"
  let line := html%{
    <span class="bp_card_link_title">{.text link.title}</span>{.text " "}{standingHtml link.standing link.reviewers}
  }
  let showClaimStanding (claim : LinkClaim) :=
    link.claims.size > 1 || claim.standing != link.standing || claim.reviewers != link.reviewers
  if link.claims.isEmpty then
    html%{<div class="bp_card_link" id={id} tabindex="-1">{line}</div>}
  else html%{
    <details class="bp_card_link">
      <summary id={id}>{line}</summary>
      {link.claims.map fun claim => renderClaim claim (showClaimStanding claim)}
    </details>
  }

def CardList.render (list : CardList) : Html :=
  if list.items.isEmpty then .empty else html%{
    <div class="bp_card_links" role="group" aria-label="Links">{list.items.map (renderLink list.card)}</div>
  }

end Informal.CardLinks
