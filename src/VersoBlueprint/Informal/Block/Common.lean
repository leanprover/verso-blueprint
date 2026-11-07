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

def renderErrorMessage? : Data.ExternalDeclRender → Option String
  | .ok _ => none
  | .error error => some error.message

structure ExternalRenderFailure where
  decl : Data.ExternalRef
  message : String
deriving Repr, Inhabited

def externalRenderFailure? (decl : Data.ExternalRef) : Option ExternalRenderFailure := do
  if !decl.present then
    none
  else
    let message ← renderErrorMessage? decl.render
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

structure CodePanelHeader where
  caption : String
  number? : Option String := none
deriving Repr, Inhabited

def codePanelHeaderFor (languageName : String) (display : NodeDisplay) : CodePanelHeader :=
  match display.number? with
  | some number => { caption := s!"{languageName} code for {display.kind}", number? := some number }
  | none => { caption := s!"{languageName} code for {display.title}" }

def fallbackCodePanelHeaderFor (languageName : String) : CodePanelHeader := {
  caption := s!"{languageName} code"
}

def codePanelHeader (display : NodeDisplay) : CodePanelHeader :=
  codePanelHeaderFor "Lean" display

/-- Preserve the proof facet of declarations that contribute to the node. -/
def proofReferencesPanelHeader : CodePanelHeader := {
  caption := "Lean declarations attached to this proof"
}

def fallbackCodePanelHeader : CodePanelHeader :=
  fallbackCodePanelHeaderFor "Lean"

register_option verso.blueprint.foldProofs : Bool := {
  defValue := true
  descr := "Enable proof folding in VersoBlueprint Lean code blocks (hide text after `by` behind a toggle)"
}

register_option verso.blueprint.foldProofBlocks : Bool := {
  defValue := false
  descr := "Render VersoBlueprint proof blocks as collapsed details blocks"
}

register_option verso.blueprint.foldCodeBlocks : Bool := {
  defValue := false
  descr := "Render VersoBlueprint Lean, Rust, and external code panels as collapsed details blocks"
}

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

def mkCodePanel
    (header : CodePanelHeader) (summaryTitle : String)
    (progressBar body : Output.Html)
    (attrs : Array (String × String) := #[])
    (folded : Bool := false) : Output.Html :=
  open Verso.Output.Html in
  let attrs :=
    if folded then attrs else attrs.push ("open", "open")
  {{
    <div class="bp_wrapper bp_code_panel_wrapper">
      <details class="bp_code_block bp_code_panel" {{attrs}}>
        <summary class="bp_heading lemma_thmheading" title={{summaryTitle}}>
          <span class="bp_heading_title_row">
            <span class="bp_caption lemma_thmcaption bp_code_summary_text">{{.text header.caption}}</span>
            {{if let some number := header.number? then
                {{<span class="bp_label lemma_thmlabel bp_code_summary_label">{{.text number}}</span>}}
              else
                .empty}}
          </span>
          {{progressBar}}
        </summary>
        {{body}}
      </details>
    </div>
  }}

end Informal
