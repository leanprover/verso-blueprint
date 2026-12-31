/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Verso.Output.Html
public import VersoBlueprint.ForeignCode
public import VersoBlueprint.Rust

public section

namespace Informal.ForeignCode

open Lean
open Verso.Output.Html

def css : String :=
  Informal.Rust.css ++ r##"

.bp_foreign_code {
  color: var(--bp-color-text-strong);
  background: var(--bp-color-surface-muted);
}

.bp_code_panel .lsp-panel {
  margin-block: 0;
}

.bp_code_panel .lsp-panel pre {
  margin: 0;
  background: var(--bp-color-surface-muted);
}
"##

/-- Fallback syntax presentation when no Rosetta analysis bundle is replayed. -/
def renderFallbackHtml (data : InlineCodeData) : Verso.Output.Html :=
  if data.language == `rust then
    Informal.Rust.highlightHtml data.raw
  else
    Lean.Html.element "pre"
      #[("class", s!"bp_external_decl_stmt hl {data.language} block bp_foreign_code")]
      (Lean.Html.element "code" #[] (Lean.Html.text data.raw))

end Informal.ForeignCode
