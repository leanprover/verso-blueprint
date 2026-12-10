/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import Verso
import VersoManual
import VersoBlueprint.Informal.Block.Model
import VersoBlueprint.ProvedStatus

namespace Informal

open Verso Doc Elab
open Verso.Genre Manual
open Lean Elab

def renderErrorMessage? : Option ExternalDeclRenderError → Option String
  | none => none
  | some error => some error.message

structure ExternalRenderFailure where
  decl : Data.ExternalRef
  message : String
deriving Repr, Inhabited

def externalRenderFailure? (decl : Data.ExternalRef) : Option ExternalRenderFailure := do
  if !decl.present then
    none
  else
    let message ← renderErrorMessage? decl.renderError?
    some { decl, message }

def externalRenderFailures (decls : Array Data.ExternalRef) : Array ExternalRenderFailure :=
  decls.filterMap externalRenderFailure?

def externalRenderFailureCount (decls : Array Data.ExternalRef) : Nat :=
  (externalRenderFailures decls).size

def externalRenderFailureSummaryText (count : Nat) : String :=
  if count == 1 then
    "render failed for 1 declaration"
  else
    s!"render failed for {count} declarations"

def appendExternalRenderFailureSummary (title : String) (count : Nat) : String :=
  if count == 0 then
    title
  else
    s!"{title}; {externalRenderFailureSummaryText count}"

structure BlockStatusMark where
  classSuffix : String
  symbol : String
  /-- One plain sentence saying what the status means for this block. -/
  lead : String := ""
  /-- The lead followed by the validation details, for tooltips. -/
  title : String
deriving Repr, Inhabited

def codeHoverListItem (body : Output.Html) : Output.Html :=
  open Verso.Output.Html in
  {{<li>{{body}}</li>}}

def codeHoverEmptyItem (text : String) : Output.Html :=
  open Verso.Output.Html in
  {{<li class="bp_code_hover_none">{{.text text}}</li>}}

def codeHoverSection (title : String) (items : Array Output.Html) : Output.Html :=
  open Verso.Output.Html in
  {{
    <div class="bp_code_hover_section">
      <span class="bp_code_hover_label">{{.text title}}</span>
      <ul class="bp_code_hover_list">
        {{.seq items}}
      </ul>
    </div>
  }}

/--
The caption of a code panel: "Lean code for Theorem 1.1.4". A panel that directly
follows the block it belongs to is joined to it on the page, and then reads just
"Lean"; `ownerLabel?` is how the page tells which block that is.
-/
structure CodePanelHeader where
  language : String := "Lean"
  /-- The block the code belongs to, as readers see it, such as "Theorem 1.1.4". -/
  owner? : Option String := none
  /-- The owning block's label, matching its wrapper's `data-bp-owner`. -/
  ownerLabel? : Option String := none
  /-- A caption that replaces "<language> code for <owner>" entirely. -/
  caption? : Option String := none
deriving Repr, Inhabited

def codePanelHeaderFor (languageName : String) (display : NodeDisplay) : CodePanelHeader :=
  { language := languageName, owner? := some display.title, ownerLabel? := some s!"{display.label}" }

def fallbackCodePanelHeaderFor (languageName : String) : CodePanelHeader :=
  { language := languageName }

def codePanelHeader (display : NodeDisplay) : CodePanelHeader :=
  codePanelHeaderFor "Lean" display

/-- Preserve the proof facet of declarations that contribute to the node. -/
def proofReferencesPanelHeader (ownerLabel? : Option String := none) : CodePanelHeader := {
  caption? := some "Lean declarations attached to this proof"
  ownerLabel?
}

def fallbackCodePanelHeader : CodePanelHeader :=
  fallbackCodePanelHeaderFor "Lean"

register_option verso.blueprint.foldProofs : Bool := {
  defValue := true
  descr := "Enable proof folding in VersoBlueprint Lean code blocks (hide text after `by` behind a toggle)"
}

register_option verso.blueprint.relationPanels.openOnHover : Bool := {
  defValue := false
  descr := "Open each block's relation popups (uses, used by, group) when the pointer rests on their chip, rather than on click. A click still keeps a popup open."
}

register_option verso.blueprint.foldProofBlocks : Bool := {
  defValue := false
  descr := "Render VersoBlueprint proof blocks as collapsed details blocks"
}

register_option verso.blueprint.foldCodeBlocks : Bool := {
  defValue := false
  descr := "Render VersoBlueprint Lean, Rust, and external code panels as collapsed details blocks"
}

/-- One Lean status mark: its symbol, the status class suffix that colours it, and what it
means in a few words. -/
structure StatusKeyEntry where
  symbol : String
  classSuffix : String
  meaning : String
deriving Repr, Inhabited

/-- Every Lean status mark a page shows, in the order a legend lists them. Headings, rows,
popups, tooltips and the summary's legend all read their wording here. A heading shows
✓ ◐ ⚠ A ? ○; `!` and `…` mark single declarations. -/
def statusKey : Array StatusKeyEntry := #[
  { symbol := "✓", classSuffix := "proved",
    meaning := "complete: the Lean code checks, and so does everything it relies on" },
  { symbol := "◐", classSuffix := "requirements_open",
    meaning := "the Lean code checks, but something it relies on is unfinished" },
  { symbol := "⚠", classSuffix := "warning", meaning := "the Lean code is unfinished" },
  { symbol := "A", classSuffix := "axiom",
    meaning := "relies on an axiom-like declaration, so it is assumed rather than proved" },
  { symbol := "!", classSuffix := "missing", meaning := "a declaration named here was not found" },
  { symbol := "?", classSuffix := "warning", meaning := "the Lean code has not been assessed" },
  { symbol := "…", classSuffix := "awaiting", meaning := "a declaration that awaits capture" },
  { symbol := "○", classSuffix := "absent", meaning := "no Lean code yet" }
]

/-- What a status mark means, for its tooltip. -/
def statusMeaning (symbol : String) : String :=
  ((statusKey.find? (·.symbol == symbol)).map (·.meaning)).getD ""

/-- The legend of status marks: each symbol, coloured as on the page, and its meaning. -/
def statusKeyHtml : Output.Html :=
  open Verso.Output.Html in
  let items := statusKey.map fun entry => {{
    <li class="bp_status_key_item">
      <span class={{s!"bp_status_key_mark bp_code_link_status_{entry.classSuffix}"}} "aria-hidden"="true">
        <span class="bp_code_status_symbol">{{.text entry.symbol}}</span>
      </span>
      <span class="bp_status_key_meaning">{{.text entry.meaning}}</span>
    </li>
  }}
  {{<ul class="bp_status_key" "aria-label"="What the Lean status marks mean">{{items}}</ul>}}

/-- A registration can know the declaration is present before its Lean proof
status is available. Keep waiting distinct from an inspected coverage gap. -/
def declarationStatusPresentation (status : Option Data.ProvedStatus) (present : Bool) :
    Data.ProvedStatusPresentation :=
  if !present then
    Data.ProvedStatus.presentation .missing
  else if let some status := status then
    status.presentation
  else {
    summaryText := "awaiting capture"
    externalPanelText := "awaiting capture"
    externalHeaderText := "awaiting capture"
    codeDeclClass := "bp_code_decl_status_awaiting"
    externalDeclClass := "bp_external_decl_awaiting" }

/-- The mark a declaration row shows: its status class suffix and symbol, matching
the heading marks. -/
def declarationStatusMark (status : Option Data.ProvedStatus) (present : Bool) : String × String :=
  match present, status with
  | false, _ => ("missing", "!")
  | true, none => ("awaiting", "…")
  | true, some status =>
    if status.isMissing then ("missing", "!")
    else match status with
      | .proved => ("proved", "✓")
      | .axiomLike => ("axiom", "A")
      | _ => ("warning", "⚠")

def externalCodeEntryTitle (found total missing withGaps : Nat) : String :=
  if missing > 0 then
    s!"Lean declarations ({found}/{total} present)"
  else if withGaps > 0 then
    s!"Lean declarations (all present: {found}/{total}; incomplete: {withGaps})"
  else
    s!"Lean declarations (all present: {found}/{total})"

private def hasCssClass (classAttr token : String) : Bool :=
  (classAttr.splitToList Char.isWhitespace).any (· == token)

private def bpWrapperOwner? (attrs : Array (String × String)) : Option String := do
  let (_, cls) ← attrs.find? (·.1 == "class")
  guard (hasCssClass cls "bp_wrapper")
  let (_, owner) ← attrs.find? (·.1 == "data-bp-owner")
  pure owner

private def addHtmlClasses (node : Output.Html) (extra : Array String) : Output.Html :=
  if extra.isEmpty then
    node
  else
    match node with
    | .element tag attrs contents => Id.run do
      let mut foundClass := false
      let mut updated := Array.mkEmpty (attrs.size + 1)
      for (k, v) in attrs do
        if k == "class" then
          foundClass := true
          let mut cls := v
          for tok in extra do
            if !hasCssClass cls tok then
              cls := if cls.isEmpty then tok else s!"{cls} {tok}"
          updated := updated.push (k, cls)
        else
          updated := updated.push (k, v)
      if !foundClass then
        updated := updated.push ("class", " ".intercalate extra.toList)
      .element tag updated contents
    | other => other

private partial def flattenHtmlSeq (html : Output.Html) (acc : Array Output.Html := #[]) :
    Array Output.Html :=
  match html with
  | .seq children => children.foldl (fun a child => flattenHtmlSeq child a) acc
  | other => acc.push other

/--
Mark directly adjacent `.bp_wrapper[data-bp-owner]` elements sharing the same owner with
`bp_part_continues` (on the earlier part) and `bp_part_joined` (on the later part), and
apply outer cross-block join flags to the first/last wrapper in the sequence.
-/
def joinAdjacentHtmlParts (html : Output.Html) (outer : BlockPartJoin := {}) : Output.Html :=
  let nodes := flattenHtmlSeq html
  if nodes.isEmpty then
    .empty
  else Id.run do
    let mut addContinues := Array.replicate nodes.size false
    let mut addJoined := Array.replicate nodes.size false
    let mut firstElemIdx? : Option Nat := none
    let mut lastElemIdx? : Option Nat := none
    let mut lastOwner? : Option (Nat × String) := none
    for h : i in [0:nodes.size] do
      match nodes[i] with
      | .element _ attrs _ =>
        if firstElemIdx?.isNone then
          firstElemIdx? := some i
        lastElemIdx? := some i
        match bpWrapperOwner? attrs with
        | some owner =>
          if let some (prevIdx, prevOwner) := lastOwner? then
            if prevOwner == owner then
              addContinues := addContinues.set! prevIdx true
              addJoined := addJoined.set! i true
          lastOwner? := some (i, owner)
        | none =>
          lastOwner? := none
      | .raw s =>
        if !s.trimAscii.isEmpty then
          lastOwner? := none
      | _ => pure ()
    if outer.joined then
      if let some idx := firstElemIdx? then
        if let .element _ attrs _ := nodes[idx]! then
          if (bpWrapperOwner? attrs).isSome then
            addJoined := addJoined.set! idx true
    if outer.continues then
      if let some idx := lastElemIdx? then
        if let .element _ attrs _ := nodes[idx]! then
          if (bpWrapperOwner? attrs).isSome then
            addContinues := addContinues.set! idx true
    let mut out := Array.mkEmpty nodes.size
    for h : i in [0:nodes.size] do
      let mut extra : Array String := #[]
      if addContinues[i]! then extra := extra.push "bp_part_continues"
      if addJoined[i]! then extra := extra.push "bp_part_joined"
      out := out.push (addHtmlClasses nodes[i] extra)
    if out.size == 1 then out[0]! else .seq out

def mkCodePanel
    (header : CodePanelHeader) (summaryTitle : String)
    (indicator body : Output.Html)
    (attrs : Array (String × String) := #[])
    (folded : Bool := false)
    (partJoin : BlockPartJoin := {}) : Output.Html :=
  open Verso.Output.Html in
  let attrs :=
    if folded then attrs else attrs.push ("open", "open")
  let wrapperAttrs := #[("class", "bp_wrapper bp_code_panel_wrapper")] ++
    (header.ownerLabel?.map (("data-bp-owner", ·))).toArray
  let caption : Output.Html := match header.caption?, header.owner? with
    | some caption, _ => .text caption
    | none, some owner =>
      {{ {{.text header.language}}<span class="bp_code_for">{{.text s!" code for {owner}"}}</span> }}
    | none, none => .text s!"{header.language} code"
  let panel : Output.Html := .element "div" wrapperAttrs {{
    <details class="bp_code_block bp_code_panel" {{attrs}}>
      <summary class="bp_heading lemma_thmheading" title={{summaryTitle}}>
        <span class="bp_heading_title_row">
          <span class="bp_caption lemma_thmcaption bp_code_summary_text">{{caption}}</span>
        </span>
        {{indicator}}
      </summary>
      {{body}}
    </details>
  }}
  joinAdjacentHtmlParts panel (outer := partJoin)

end Informal
