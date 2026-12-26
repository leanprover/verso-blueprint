/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Data
public import VersoBlueprint.Html

public section

namespace Informal

open Lean

inductive ExternalMarkupDisplayMode where
  | hidden
  | summary
  | source
deriving Repr, Inhabited, BEq, ToJson, FromJson, Quote

def ExternalMarkupDisplayMode.parse? (raw : String) : Option ExternalMarkupDisplayMode :=
  match raw.trimAscii.toString.toLower with
  | "hidden" | "hide" | "none" => some .hidden
  | "summary" | "metadata" => some .summary
  | "source" | "raw" => some .source
  | _ => none

register_option verso.blueprint.externalMarkup.display : String := {
  defValue := "hidden"
  descr := "Default display mode for external markup blocks: `hidden` (default), `summary`, or `source`"
}

/-- The mode the project or file sets. The option's default is not a choice. -/
def ExternalMarkupDisplayMode.fromOptions? (opts : Lean.Options) : Option ExternalMarkupDisplayMode :=
  verso.blueprint.externalMarkup.display.get? opts >>= ExternalMarkupDisplayMode.parse?

/-- The block carries the address and presentation only. -/
structure ExternalMarkupBlockData where
  label : Data.Label
  key : Data.ExternalMarkupKey
  /-- `ExternalMarkupKey.supplies?` where the block was written. -/
  supplies? : Option Name := none
  /-- The mode the author chose, if any. An original without one is hidden in place, but
  can be the body of a card that has nothing else. -/
  display? : Option ExternalMarkupDisplayMode := none
deriving Repr, Inhabited, BEq, FromJson, ToJson, Quote

def ExternalMarkupBlockData.display (data : ExternalMarkupBlockData) : ExternalMarkupDisplayMode :=
  data.display?.getD .hidden

end Informal

namespace Informal.ExternalMarkupView

/-- Compact source-range text for external markup locations. -/
def locationText? (location? : Option Informal.Data.ExternalMarkupLocation) :
    Option String := do
  let location ← location?
  let start := location.range.start
  let stop := location.range.«end»
  some s!"{location.path}:{start.line}:{start.character}-{stop.line}:{stop.character}"

private def appendLocation (base : String) (location? : Option Informal.Data.ExternalMarkupLocation) :
    String :=
  match locationText? location? with
  | none => base
  | some location => s!"{base}: {location}"

/-- Human-facing summary for an external markup block rendered at its source location. -/
def displaySummary (markup : Informal.Data.ExternalMarkup) : String :=
  appendLocation
    s!"External {markup.language.displayName} markup ({markup.slot})"
    markup.location

/-- Human-facing summary for a selected source-backed preview fragment. -/
def sourceSummary (markup : Informal.Data.ExternalMarkup) : String :=
  appendLocation
    s!"external {markup.language.displayName} source ({markup.slot})"
    markup.location

/-- Summary-only rendered external-markup source witness. -/
def summaryHtml (summary : String) : Verso.Output.Html :=
  Lean.Html.element "p"
    #[("class", "bp_external_markup_summary")]
    (VersoBlueprint.Html.text summary)

/-- Escaped source block shared by source displays and source-backed preview fragments. -/
def sourcePreHtml (markup : Informal.Data.ExternalMarkup) : Verso.Output.Html :=
  let code := Lean.Html.element "code"
    #[("class", s!"language-{markup.language.key}")]
    (VersoBlueprint.Html.text markup.raw)
  Lean.Html.element "pre"
    #[("class", s!"bp_external_markup_source bp_external_markup_source_{markup.language.key}")]
    code

/-- Source-displaying external-markup witness at its original source position. -/
def sourceDetailsHtml (markup : Informal.Data.ExternalMarkup) : Verso.Output.Html :=
  let summaryHtml := Lean.Html.element "summary" #[]
    (VersoBlueprint.Html.text (displaySummary markup))
  Lean.Html.element "details" #[("class", "bp_external_markup")]
    (Verso.Output.Html.seq #[summaryHtml, sourcePreHtml markup])

end Informal.ExternalMarkupView
