/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintRustCode

open Verso
open Verso.Genre.Manual
open Informal
open Verso.VersoBlueprintTests.Blueprint.Support

private def manualImpls : ExtensionImpls := extension_impls%

set_option doc.verso true

#docs (Genre.Manual) rustInlineDoc "Rust Inline Doc" :=
:::::::
:::definition "rust_inline"
Inline Rust attachment.

```rust "rust_inline"
pub fn inline_add(x: i32, y: i32) -> i32 {
    x + y
}
```
:::
:::::::

#docs (Genre.Manual) rustCatalogDoc "Rust Attachment Showcase" :=
:::::::
:::definition "rust_showcase.clean"
Clean inline Rust attachment used for rendering review.
:::

```rust "rust_showcase.clean"
pub fn rust_example(x: i32) -> i32 {
    // increment once
    x + 1
}
```

:::definition "rust_showcase.decorated"
Rust block with strings, comments, and numbers for simple coloring coverage.
:::

```rust "rust_showcase.decorated"
pub fn log_label() -> &'static str {
    // starter string
    "hello"
}

pub const RETRIES: u32 = 3;
```
:::::::

/-- Captured in this fixture's environment before unrelated fixtures are imported. -/
def rustCatalogDocBlueprint : Informal.BlueprintDocument := .capture rustCatalogDoc.toPart

#docs (Genre.Manual) rustInvalidDoc "Rust Invalid Doc" :=
:::::::
:::definition "rust_invalid"
Broken Rust attachment.

```rust "rust_invalid"
pub fn broken( -> i32 { 1 }
```
:::
:::::::

/-- info: true -/
#guard_msgs in
#eval! do
  let out ← renderManualDocHtmlString manualImpls rustInlineDoc
  pure <|
    hasSubstr out "Inline Rust attachment." &&
    hasSubstr out "Rust code for rust_inline" &&
    -- "Rust", then "code for Definition 1", which hides when the panel joins its block.
    hasSubstr out ">Rust<span class=\"bp_code_for\"> code for Definition" &&
    hasSubstr out "inline_add" &&
    hasSubstr out "bp_rust_kw"

/-- info: true -/
#guard_msgs in
#eval! do
  let out ← renderManualDocHtmlString manualImpls rustInvalidDoc
  pure <|
    hasSubstr out "Broken Rust attachment." &&
    hasSubstr out "Rust code for rust_invalid" &&
    hasSubstr out "broken" &&
    hasSubstr out "bp_rust_kw"

#docs (Genre.Manual) multiLanguageForeignDoc "Multi-Language Foreign Realizations" :=
:::::::
:::definition "foreign_multi"
Multi-language realization node with Rust, Rocq, C, Isabelle, and Python blocks.
:::

```rust "foreign_multi"
pub fn step(n: u64) -> u64 { n + 1 }
```

```rust "foreign_multi" (origin := "crate_v2")
pub fn step_v2(n: u64) -> u64 { n.wrapping_add(1) }
```

```rocq "foreign_multi" (role := "statement")
Definition step (n : nat) : nat := S n.
```

```c "foreign_multi"
unsigned step(unsigned n) { return n + 1; }
```

```isabelle "foreign_multi" (role := "statement")
definition step :: "nat => nat" where "step n = Suc n"
```

```foreign "foreign_multi" (language := "python") (display := "Python") (origin := "python.ref")
def step(n: int) -> int:
    return n + 1
```
:::::::

def multiLanguageForeignDocBlueprint : Informal.BlueprintDocument := .capture multiLanguageForeignDoc.toPart

/--
error: Foreign code block '(key := ...)' requires '(context := ...)'
-/
#guard_msgs in
#docs (Genre.Manual) foreignKeyWithoutContextRejected "Key Without Context Rejected" :=
:::::::
```rust "foreign_multi" (key := "orphan")
pub fn bad() {}
```
:::::::

/-- info: true -/
#guard_msgs in
#eval! do
  let out ← renderManualDocHtmlString manualImpls multiLanguageForeignDoc
  pure <|
    hasSubstr out ">Rust<span class=\"bp_code_for\"> code for Definition" &&
    hasSubstr out ">Rocq<span class=\"bp_code_for\"> code for Definition" &&
    hasSubstr out ">C<span class=\"bp_code_for\"> code for Definition" &&
    hasSubstr out ">Isabelle<span class=\"bp_code_for\"> code for Definition" &&
    hasSubstr out ">Python<span class=\"bp_code_for\"> code for Definition" &&
    hasSubstr out "data-bp-owner=\"foreign_multi\"" &&
    hasSubstr out "bp_rust_kw" &&
    hasSubstr out "bp_foreign_code"

run_cmd do
  let .ok snapshot ← Lean.Elab.Command.liftTermElabM Informal.Realizations.Capture.capture
    | throwError "Failed to capture multi-language realizations"
  let defaultOrigin ← Lean.Elab.Command.liftTermElabM Informal.Environment.sourceProject
  let captured := snapshot.registry.realizations.filter (·.key.node == `foreign_multi)
  let tuples := captured.map fun r => (r.key.origin, r.key.format, r.key.role)
  for expected in #[
      (defaultOrigin, `rust, `implementation),
      (`crate_v2, `rust, `implementation),
      (defaultOrigin, `rocq, `statement),
      (defaultOrigin, `c, `implementation),
      (defaultOrigin, `isabelle, `statement),
      (`python.ref, `python, `implementation)] do
    unless tuples.contains expected do
      throwError s!"Missing captured realization {expected}; got {tuples}"

/--
error: Foreign code block language 'verso' is reserved
-/
#guard_msgs in
#docs (Genre.Manual) foreignReservedVersoRejected "Reserved Verso Rejected" :=
:::::::
```foreign "foreign_multi" (language := "verso")
some verso prose
```
:::::::

/--
error: Foreign code block language 'markdown' is reserved
-/
#guard_msgs in
#docs (Genre.Manual) foreignReservedMarkdownRejected "Reserved Markdown Rejected" :=
:::::::
```foreign "foreign_multi" (language := "markdown")
some markdown prose
```
:::::::

/--
error: Foreign code block language 'docstring' is reserved
-/
#guard_msgs in
#docs (Genre.Manual) foreignReservedDocstringRejected "Reserved Docstring Rejected" :=
:::::::
```foreign "foreign_multi" (language := "docstring")
some docstring
```
:::::::

/--
error: Foreign code block language 'versodocstring' is reserved
-/
#guard_msgs in
#docs (Genre.Manual) foreignReservedVersoDocstringRejected "Reserved Verso Docstring Rejected" :=
:::::::
```foreign "foreign_multi" (language := "versodocstring")
some verso docstring
```
:::::::

/--
error: Foreign code block language 'lean' is reserved
-/
#guard_msgs in
#docs (Genre.Manual) foreignReservedLeanLanguageRejected "Reserved Lean Language Rejected" :=
:::::::
```foreign "foreign_multi" (language := "lean")
def badLean : Nat := 0
```
:::::::

/-- info: true -/
#guard_msgs in
#eval! do
  let atomicDotted := Lean.Name.mkSimple "a.b"
  let hierarchical := Lean.Name.str (Lean.Name.mkSimple "a") "b"
  pure <|
    Informal.ForeignCode.indexKey atomicDotted `proj `rust `implementation !=
      Informal.ForeignCode.indexKey hierarchical `proj `rust `implementation &&
    Informal.ForeignCode.indexKey `foo `proj_a `rust `implementation !=
      Informal.ForeignCode.indexKey `foo `proj_b `rust `implementation &&
    Informal.ForeignCode.indexKey `foo `proj `isabelle `statement !=
      Informal.ForeignCode.indexKey `foo `proj `isabelle `statement (some "HOL.if_True") &&
    Informal.ForeignCode.indexKey `foo `proj `isabelle `statement (some "HOL.if_True") !=
      Informal.ForeignCode.indexKey `foo `proj `isabelle `statement (some "HOL.if_False") &&
    Informal.ForeignCode.defaultDisplayLanguage "rs" == "Rust" &&
    Informal.ForeignCode.defaultDisplayLanguage "cxx" == "C++" &&
    Informal.ForeignCode.defaultDisplayLanguage " c++ " == "C++" &&
    Informal.ForeignCode.defaultDisplayLanguage "coq" == "Rocq" &&
    Informal.ForeignCode.defaultDisplayLanguage "thy" == "Isabelle" &&
    Informal.ForeignCode.defaultDisplayLanguage " python " == "python"

#docs (Genre.Manual) multiLanguageForeignDeclDoc "Multi-Language External Declarations" :=
:::::::
:::theorem "foreign_decl_multi"
Multi-language external declaration directives across Isabelle, Rust, Rocq, C, and Python.
:::

:::isabelle_decl "foreign_decl_multi" "HOL.if_True" (origin := "isabelle2025_2")
External Isabelle/HOL conditional theorem.
:::

:::rust_decl "foreign_decl_multi" "core::option::Option" (role := "implementation")
:::

:::rocq_decl "foreign_decl_multi" "Nat.add_comm"
:::

:::c_decl "foreign_decl_multi" "printf" (role := "implementation")
:::

:::foreign_decl "foreign_decl_multi" "math.gcd" (language := "python") (display := "Python") (origin := "python.stdlib")
:::
:::::::

/-- info: true -/
#guard_msgs in
#eval! do
  let out ← renderManualDocHtmlString manualImpls multiLanguageForeignDeclDoc
  pure <|
    hasSubstr out "Isabelle declaration HOL.if_True for foreign_decl_multi" &&
    hasSubstr out "Rust declaration core::option::Option for foreign_decl_multi" &&
    hasSubstr out "Rocq declaration Nat.add_comm for foreign_decl_multi" &&
    hasSubstr out "C declaration printf for foreign_decl_multi" &&
    hasSubstr out "Python declaration math.gcd for foreign_decl_multi" &&
    hasSubstr out "External Isabelle/HOL conditional theorem." &&
    hasSubstr out "bp_foreign_decl_header" &&
    hasSubstr out "bp_foreign_decl_symbol"

run_cmd do
  let .ok snapshot ← Lean.Elab.Command.liftTermElabM Informal.Realizations.Capture.capture
    | throwError "Failed to capture multi-language external declaration realizations"
  let defaultOrigin ← Lean.Elab.Command.liftTermElabM Informal.Environment.sourceProject
  let captured := snapshot.registry.realizations.filter (·.key.node == `foreign_decl_multi)
  let tuples := captured.map fun r => (r.key.origin, r.key.format, r.key.role)
  for expected in #[
      (`isabelle2025_2, `isabelle, `statement),
      (defaultOrigin, `rust, `implementation),
      (defaultOrigin, `rocq, `statement),
      (defaultOrigin, `c, `implementation),
      (`python.stdlib, `python, `statement)] do
    unless tuples.contains expected do
      throwError s!"Missing captured external declaration realization {expected}; got {tuples}"

/--
error: Foreign declaration symbol must be non-empty
-/
#guard_msgs in
#docs (Genre.Manual) foreignDeclEmptySymbolRejected "Empty Decl Symbol Rejected" :=
:::::::
:::isabelle_decl "foreign_decl_multi" "   "
:::
:::::::

/--
error: Foreign declaration '(key := ...)' requires '(context := ...)'
-/
#guard_msgs in
#docs (Genre.Manual) foreignDeclKeyWithoutContextRejected "Decl Key Without Context Rejected" :=
:::::::
:::isabelle_decl "foreign_decl_multi" "HOL.if_True" (key := "orphan")
:::
:::::::

/--
error: Foreign declaration language 'lean' is reserved
-/
#guard_msgs in
#docs (Genre.Manual) foreignDeclReservedLeanRejected "Reserved Decl Language Rejected" :=
:::::::
:::foreign_decl "foreign_decl_multi" "Nat.add_comm" (language := "lean")
:::
:::::::

end Verso.VersoBlueprintTests.BlueprintRustCode
