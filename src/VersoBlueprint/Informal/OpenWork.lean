/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Informal.CodeSummary
public import VersoBlueprint.Informal.RealizationDisplay
public import VersoBlueprint.TraversalIndex

public section

/-!
The list of unfinished requests on a node's card, and its address.

The heading mark reports the node's own Lean status. This list is every unfinished request
that concerns the node, so a complete node can have one, such as an open translation.
Which requests a card lists comes from `Completion.outstandingByNode`, and their wording
from `RealizationDisplay.Index.openItems`.
-/

namespace Informal

open Lean Verso.Genre Manual
open Verso.Output Html
open Realizations.Assessment.Completion

namespace OpenWork

/-- Store each node's rows once, so that no card decodes the project's frontier. -/
def install (state : TraverseState) (index : RealizationDisplay.Index)
    (frontier : Frontier.Snapshot) : TraverseState :=
  (outstandingByNode frontier).fold (init := state) fun state label items =>
    TraversalIndex.OpenWork.saveData state label (index.openItems items label)

/-- The facet whose cards list a node's open work: its statement, or its proof when the
document shows only that. A node without either has no card. -/
def cardFacet? (state : TraverseState) (label : Name) : Option PreviewCache.Facet :=
  #[PreviewCache.Facet.statement, .proof].find? fun facet =>
    (TraversalIndex.TraversalPreviews.object? state (PreviewCache.key label facet)).isSome

/-- The rows for one rendered facet of a node. -/
def forCard (state : TraverseState) (label : Name) (facet : PreviewCache.Facet) :
    Array RealizationDisplay.OpenItem :=
  if cardFacet? state label == some facet then TraversalIndex.OpenWork.items state label else #[]

/-- The rows of the requests that no card of this document lists. -/
def withoutCard (state : TraverseState) (frontier : Frontier.Snapshot) :
    Array RealizationDisplay.OpenItem :=
  let rest := outstandingWithoutCard frontier fun label => (cardFacet? state label).isSome
  if rest.isEmpty then #[] else
    (RealizationDisplay.Index.ofRecords frontier.toRecords).openItems rest none

/-- One card's list: its rows, and where it is on the site. -/
structure CardList where
  items : Array RealizationDisplay.OpenItem := #[]
  htmlId : String := ""
  /-- Relative to the site root, as pages have a `<base>`. -/
  href : String := ""

/-- The start of every address on a card, as stable as the card's own link. -/
def cardAddress (state : TraverseState) (id : Verso.Multi.InternalId) : String :=
  match state.externalTags[id]? with
  | some link => link.htmlId.toString
  | none => s!"bp-card-{(toJson id).compress}"

def CardList.of (state : TraverseState) (path : Verso.Multi.Path) (id : Verso.Multi.InternalId)
    (label : Name) (facet : PreviewCache.Facet) : CardList :=
  let items := forCard state label facet
  if items.isEmpty then {} else
    let htmlId := s!"{cardAddress state id}--open-work"
    { items, htmlId, href := path.relativeLink (htmlId := some htmlId) }

def CardList.link? (list : CardList) : Option CodeSummary.OpenWorkLink :=
  if list.items.isEmpty then none else some { href := list.href, count := list.items.size }

private def proposition (name text : String) : Html :=
  if text.isEmpty then .empty else html%{
    <span class="bp_open_work_proposition">{.text name}: <code>{.text text}</code></span>
  }

/-- One row: the requests that are open for the same reason, then that reason. -/
private def renderRow (item : RealizationDisplay.OpenItem) (titles : Array String) (named : Bool) : Html :=
  let node : Html := if named && !item.nodes.isEmpty then html%{
    <code class="bp_open_work_node">{.text item.nodeCaption}</code>
  } else .empty
  let reasons := item.reasons.map fun reason => html%{
    <span class="bp_open_work_reason">{.text (reason.message ++ " ")}
      {proposition "Requested" reason.expected}{proposition "Declared type" reason.actual}</span>
  }
  let waits : Html := if item.waitsOn.isEmpty then .empty else html%{
    <span class="bp_open_work_reason">{.text s!"Waits on {", ".intercalate item.waitsOn.toList}."}</span>
  }
  html%{
    <li class="bp_open_work_item" data-bp-open-requests={toString titles.size}>
      {node}
      <span class="bp_open_work_name">{.text s!"{", ".intercalate titles.toList}: "}</span>
      {reasons}
      {waits}
    </li>
  }

/-- The rows of a list. A `sorry` leaves both a realization and its policy open, so
requests that say the same thing about the same nodes share one line that still names
each. A list that spans nodes, unlike a card's, names them on each line. -/
def renderRows (items : Array RealizationDisplay.OpenItem) (named : Bool := false) : Html :=
  let groups := items.foldl (init := (#[] : Array (RealizationDisplay.OpenItem × Array String))) fun groups item =>
    match groups.findIdx? fun (other, _) =>
        other.reasons == item.reasons && other.waitsOn == item.waitsOn && other.nodes == item.nodes with
    | some shared => groups.modify shared fun (first, titles) => (first, titles.push item.title)
    | none => groups.push (item, #[item.title])
  html%{<ul class="bp_open_work_list">{groups.map fun (item, titles) => renderRow item titles named}</ul>}

/-- The end of a card: one line that expands to the rows, without JavaScript. The address
is on that line, which the browser focuses when the mark's link leads to it. The page's
script opens the list then (`PageBehavior.jsInteractive`). -/
def CardList.render (list : CardList) : Html :=
  if list.items.isEmpty then .empty else html%{
    <details class="bp_open_work">
      <summary class="bp_open_work_title" id={list.htmlId}>{.text s!"Open work ({list.items.size})"}</summary>
      {renderRows list.items}
    </details>
  }

end OpenWork
end Informal
