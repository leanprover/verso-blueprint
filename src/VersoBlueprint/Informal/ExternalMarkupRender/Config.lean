/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Data

public section

namespace Informal.ExternalMarkupRender

/-- Generated HTML strategy for bodyless Blueprint nodes backed by external markup. -/
inductive Mode where
  /-- Export semantic manifest entries only, matching the original source-witness behavior. -/
  | none
  /-- Render the selected external source as escaped source text. -/
  | source
  /-- Render Markdown source with MD4Lean; render other sources as source text. -/
  | markdown
deriving Inhabited, Repr, DecidableEq

def Mode.parse? (raw : String) : Option Mode :=
  match raw.trimAscii.toString.toLower with
  | "none" | "off" | "hidden" => some .none
  | "source" | "raw" => some .source
  | "markdown" | "md" => some .markdown
  | _ => Option.none

def Mode.cliValues : String :=
  "markdown, source, none"

/-- Preferred language/slot when choosing one source attachment for generated HTML. -/
structure Preference where
  language : Informal.Data.ExternalMarkupLanguage
  slot : String
deriving Inhabited, Repr

def defaultPreferences : Array Preference :=
  #[
    { language := .markdown, slot := "statement" },
    { language := .markdown, slot := Informal.Data.defaultExternalMarkupSlot },
    { language := .tex, slot := "statement" },
    { language := .tex, slot := Informal.Data.defaultExternalMarkupSlot }
  ]

/--
Options for Lean-side HTML fragments generated from external markup sources.

The default gives bodyless Markdown-backed nodes a rendered preview while still
marking the body as source-backed. Set `mode := .none` to keep manifest-only
entries with no generated HTML cache fragment.
-/
structure Config where
  mode : Mode := .markdown
  /-- Include a visible note that generated HTML came from external source, not native Verso. -/
  showSourceNotice : Bool := true
  preferences : Array Preference := defaultPreferences
deriving Inhabited, Repr

end Informal.ExternalMarkupRender
