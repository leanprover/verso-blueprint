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
  index.linkedByNode.foldl (init := state) fun state label _ =>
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
    { items := TraversalIndex.CardLinks.items state label, card := OpenWork.cardAddress state id }

/-- A standing in words, and the suffix of the class that colors it. -/
private def standingText (standing : Validation.Standing) (reviewers : Array String := #[]) :
    String × String :=
  let by_ := if reviewers.isEmpty then "" else s!" by {", ".intercalate reviewers.toList}"
  match standing with
  | .complete => (if reviewers.isEmpty then "✓ complete" else s!"✓ reviewed{by_}", "complete")
  | .linked => ("✓ complete through another link", "complete")
  | .waiting => ("◐ waits on other work", "open")
  | .awaitingReview => (s!"◐ awaits review{by_}", "open")
  | .reviewOutOfDate => (s!"↻ review{by_} is out of date", "open")
  | .unfinished => ("⚠ unfinished", "open")
  | .stub => ("⚠ one end is a stub", "open")
  | .missing => ("⚠ one end is missing", "open")
  | .unassessed => ("? not assessed", "unassessed")

private def standingHtml (standing : Validation.Standing) (reviewers : Array String := #[]) : Html :=
  let (phrase, suffix) := standingText standing reviewers
  html%{<span class={s!"bp_card_link_standing bp_card_link_standing_{suffix}"}>{.text phrase}</span>}

/-- A claim. Its own standing is worth a line only when the link has others. -/
private def renderClaim (claim : LinkClaim) (alone : Bool) : Html :=
  let items := claim.assumptions.map fun assumption => html%{ <li>{.text assumption}</li> }
  let assumptions : Html := if items.isEmpty then .empty else html%{
    <div class="bp_card_link_assumptions">{.text "Assumes:"}<ul>{items}</ul></div>
  }
  html%{
    <div class="bp_card_link_claim">
      <p>{.text claim.interpretation}</p>
      {assumptions}
      {if alone then .empty else standingHtml claim.standing}
    </div>
  }

/-- One link. The address is on its line, which the browser focuses when it leads there.
The page's script opens the link then (`PageBehavior.jsInteractive`). A link that claims
nothing has nothing to open. -/
private def renderLink (card : String) (link : LinkItem) : Html :=
  let id := s!"{card}--link-{link.address}"
  let line := html%{
    <span class="bp_card_link_title">{.text link.title}</span>
    {standingHtml link.standing link.reviewers}
  }
  if link.claims.isEmpty then html%{<div class="bp_card_link" id={id}>{line}</div>} else html%{
    <details class="bp_card_link">
      <summary id={id}>{line}</summary>
      {link.claims.map (renderClaim · (link.claims.size == 1))}
    </details>
  }

def CardList.render (list : CardList) : Html :=
  if list.items.isEmpty then .empty else html%{
    <div class="bp_card_links" role="group" aria-label="Links">{list.items.map (renderLink list.card)}</div>
  }

end Informal.CardLinks
