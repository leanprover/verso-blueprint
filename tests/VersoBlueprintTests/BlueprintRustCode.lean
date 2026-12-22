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

#test_blueprint "rust-inline-preview"
  rustCatalogDoc.toPart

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
#eval withCapturedModel fun model => do
  let out ← renderManualDocHtmlString manualImpls rustInlineDoc (model := model)
  pure <|
    hasSubstr out "Inline Rust attachment." &&
    hasSubstr out "Rust code for rust_inline" &&
    -- "Rust", then "code for Definition 1", which hides when the panel joins its block.
    hasSubstr out ">Rust<span class=\"bp_code_for\"> code for Definition" &&
    hasSubstr out "inline_add" &&
    hasSubstr out "bp_rust_kw"

/-- info: true -/
#guard_msgs in
#eval withCapturedModel fun model => do
  let out ← renderManualDocHtmlString manualImpls rustInvalidDoc (model := model)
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
#eval withCapturedModel fun model => do
  let out ← renderManualDocHtmlString manualImpls multiLanguageForeignDoc (model := model)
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
  let .ok snapshot ← Lean.Elab.Command.liftTermElabM Informal.Realizations.Assessment.run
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
    Informal.ForeignCode.defaultDisplayLanguage "rs" == "Rust" &&
    Informal.ForeignCode.defaultDisplayLanguage "cxx" == "C++" &&
    Informal.ForeignCode.defaultDisplayLanguage " c++ " == "C++" &&
    Informal.ForeignCode.defaultDisplayLanguage "coq" == "Rocq" &&
    Informal.ForeignCode.defaultDisplayLanguage "thy" == "Isabelle" &&
    Informal.ForeignCode.defaultDisplayLanguage " python " == "python"

#docs (Genre.Manual) foreignSourceDoc "Foreign Source Directives" :=
:::::::
:::definition "foreign_source_demo"
Blueprint node linked to external foreign declarations across Isabelle, Rust, and Rocq.
:::

:::foreign_source "foreign_source_demo" (language := "isabelle") (origin := "isabelle2025_2") (definition := "HOL.if_True") (extraLines := 1)
External Isabelle/HOL theorem excerpted from `HOL.thy`.
:::

:::foreign_source "foreign_source_demo" (language := "rust") (origin := "crate_v2") (role := "implementation") (symbol := "step") (container := "arith")
:::

:::foreign_source "foreign_source_demo" (language := "rocq") (origin := "rocq_ref") (role := "proof") (file := "theories/Arith.v") (startLine := 10) (endLine := 18)
Proof slice in the companion Rocq library.
:::
:::::::

/-- info: true -/
#guard_msgs in
#eval withCapturedModel fun model => do
  let out ← renderManualDocHtmlString manualImpls foreignSourceDoc (model := model)
  pure <|
    hasSubstr out ">Isabelle<span class=\"bp_code_for\"> code for Definition" &&
    hasSubstr out ">Rust<span class=\"bp_code_for\"> code for Definition" &&
    hasSubstr out ">Rocq<span class=\"bp_code_for\"> code for Definition" &&
    hasSubstr out "data-bp-owner=\"foreign_source_demo\"" &&
    hasSubstr out "bp_foreign_source_fallback" &&
    hasSubstr out "bp_foreign_source_body" &&
    hasSubstr out "HOL.if_True" &&
    hasSubstr out "arith.step" &&
    hasSubstr out "theories/Arith.v:10-18" &&
    hasSubstr out "External Isabelle/HOL theorem excerpted" &&
    hasSubstr out "Proof slice in the companion Rocq library."

run_cmd do
  let .ok snapshot ← Lean.Elab.Command.liftTermElabM Informal.Realizations.Assessment.run
    | throwError "Failed to capture foreign_source realizations"
  let captured := snapshot.registry.realizations.filter (·.key.node == `foreign_source_demo)
  let tuples := captured.map fun r => (r.key.origin, r.key.format, r.key.role)
  for expected in #[
      (`isabelle2025_2, `isabelle, `statement),
      (`crate_v2, `rust, `implementation),
      (`rocq_ref, `rocq, `proof)] do
    unless tuples.contains expected do
      throwError s!"Missing captured foreign_source realization {expected}; got {tuples}"

-- Verify that `:::foreign_source` stores its selector as the document location
-- rather than realization text: captured documents have empty text (`""`),
-- emit `source-selection-unavailable`, keep review requirements blocked with
-- `content-unavailable`, and give distinct `DocumentKey` locations for distinct
-- selectors, `extraLines`, and Rosetta contexts while staying deterministic.
run_cmd do
  let baseEnv ← Lean.getEnv
  let captureLocation (args : String) : Lean.Elab.Command.CommandElabM String := do
    let src := String.intercalate "\n" [
      "open Verso Verso.Genre.Manual Informal",
      "set_option doc.verso true",
      "#docs (Genre.Manual) doc \"Selector Location Control\" :=",
      ":::::::",
      ":::theorem \"foreign_source_binding\"",
      "Same realization key control.",
      ":::",
      s!":::foreign_source \"foreign_source_binding\" (language := \"isabelle\") (origin := \"same_origin\") {args}",
      ":::",
      ":::::::",
      ""
    ]
    let opts ← Lean.getOptions
    let inputCtx := Lean.Parser.mkInputContext src "<foreign-source-location-control>"
    let cmdState := Lean.Elab.Command.mkState baseEnv {} opts
    let finalState ← Lean.Elab.IO.processCommands inputCtx {} cmdState
    if finalState.commandState.messages.hasErrors then
      let msgs ← finalState.commandState.messages.toList.mapM (·.data.toString)
      throwError s!"Unexpected elaboration errors for '{args}': {msgs}"
    let coreCtx : Lean.Core.Context := {
      fileName := "<foreign-source-location-control>"
      fileMap := inputCtx.fileMap
      options := opts
    }
    let coreState : Lean.Core.State := { env := finalState.commandState.env }
    let ((res, _), _) ← (Informal.Realizations.Assessment.run.run {}).run'.toIO coreCtx coreState
    let snapshot ← match res with
      | .ok s => pure s
      | .error errs => throwError s!"Failed to capture foreign_source_binding snapshot for '{args}': {repr errs}"
    let rKey : Informal.Realizations.RealizationKey := ⟨`foreign_source_binding, `same_origin, `isabelle, `statement⟩
    let req : Informal.Validation.Requirement := {
      key := .named (.realization rKey) `review
      expected := .review `correspondence `human
    }
    let contrib {α : Type} (tag : String) (idx : Nat) (v : α) : Informal.Realizations.Contribution α :=
      { value := v, provenance := { id := Lean.Name.num (Lean.Name.mkSimple s!"test.fsBinding.{tag}") idx, moduleName := `BlueprintRustCode } }
    let bindingNodes := snapshot.registry.nodes.filter (·.label == `foreign_source_binding)
    let bindingReals := snapshot.registry.realizations.filter (·.key == rKey)
    let docKeys := bindingReals.flatMap (·.documents)
    let bindingDocs := snapshot.registry.documents.filter (fun d => docKeys.contains d.key)
    let #[doc] := bindingDocs
      | throwError s!"Expected one document for '{args}', got {bindingDocs.size}"
    unless doc.text.isEmpty do
      throwError s!"Expected uncaptured foreign_source text to be empty for '{args}', got {repr doc.text}"
    let nodeIssues := snapshot.sourceDiagnostics.nodes.filterMap fun (lbl, d) =>
      if lbl == `foreign_source_binding then some d else none
    unless nodeIssues.any (fun d => d.code == "source-selection-unavailable") do
      throwError s!"Expected source-selection-unavailable diagnostic for '{args}', got {repr nodeIssues}"
    let input : Informal.Translations.Input := {
      nodes := bindingNodes.mapIdx (contrib "node")
      documents := bindingDocs.mapIdx (contrib "doc")
      realizations := bindingReals.mapIdx (contrib "real")
      requirements := #[contrib "req" 0 req]
      vocab := snapshot.registry.vocab
    }
    let registry ← match Informal.Translations.admit input with
      | .ok r => pure r
      | .error errs => throwError s!"Failed to admit foreign_source_binding review requirement for '{args}': {repr errs}"
    let issues := (registry.requirementAvailabilityFor req.key).getD #[]
    unless issues.any (fun d => d.code == Informal.Realizations.DiagnosticCode.contentUnavailable) do
      throwError s!"Expected review requirement on uncaptured foreign_source '{args}' to stay blocked with content-unavailable, got {repr issues}"
    return doc.key.path

  let variants := #[
    "(context := \"facts\") (definition := \"HOL.if_True\") (extraLines := 1)",
    "(context := \"facts\") (symbol := \"if_True\") (container := \"HOL\")",
    "(context := \"facts\") (definition := \"HOL.if_True\") (extraLines := 7)",
    "(context := \"other\") (definition := \"HOL.if_True\") (extraLines := 1)",
    "(definition := \"HOL.if_True\") (extraLines := 1)"
  ]
  let mut locations : Array String := #[]
  for args in variants do
    let loc ← captureLocation args
    if locations.contains loc then
      throwError s!"Distinct foreign_source selector '{args}' collided on document location {loc}: {locations}"
    locations := locations.push loc
  let repeatFirst ← captureLocation variants[0]!
  unless repeatFirst == locations[0]! do
    throwError s!"Identical foreign_source selector produced non-deterministic location: {repeatFirst} vs {locations[0]!}"

/--
error: Foreign source directive requires one of '(definition := ...)', '(symbol := ...)', or '(file := ...)'
-/
#guard_msgs in
#docs (Genre.Manual) foreignSourceMissingTargetRejected "Missing Target Rejected" :=
:::::::
:::foreign_source "foreign_source_demo" (language := "isabelle")
:::
:::::::

/--
error: Foreign source directive accepts only one of '(definition := ...)', '(symbol := ...)', or '(file := ...)'
-/
#guard_msgs in
#docs (Genre.Manual) foreignSourceMultipleTargetsRejected "Multiple Targets Rejected" :=
:::::::
:::foreign_source "foreign_source_demo" (language := "isabelle") (definition := "HOL.if_True") (symbol := "if_True")
:::
:::::::

/--
error: Foreign source directive '(extraLines := ...)' requires '(definition := ...)'
-/
#guard_msgs in
#docs (Genre.Manual) foreignSourceExtraLinesRejected "ExtraLines Without Definition Rejected" :=
:::::::
:::foreign_source "foreign_source_demo" (language := "rust") (symbol := "step") (extraLines := 2)
:::
:::::::

/--
error: Foreign source directive '(container := ...)' requires '(symbol := ...)'
-/
#guard_msgs in
#docs (Genre.Manual) foreignSourceContainerRejected "Container Without Symbol Rejected" :=
:::::::
:::foreign_source "foreign_source_demo" (language := "isabelle") (definition := "HOL.if_True") (container := "HOL")
:::
:::::::

/--
error: Foreign source directive '(startLine := ...)' and '(endLine := ...)' require '(file := ...)'
-/
#guard_msgs in
#docs (Genre.Manual) foreignSourceStartLineWithoutFileRejected "StartLine Without File Rejected" :=
:::::::
:::foreign_source "foreign_source_demo" (language := "rust") (symbol := "step") (startLine := 1)
:::
:::::::

/--
error: Foreign source directive '(endLine := ...)' requires '(startLine := ...)'
-/
#guard_msgs in
#docs (Genre.Manual) foreignSourceEndLineWithoutStartRejected "EndLine Without StartLine Rejected" :=
:::::::
:::foreign_source "foreign_source_demo" (language := "rust") (file := "src/lib.rs") (endLine := 5)
:::
:::::::

/--
error: source excerpt startLine must be >= 1 (1-based)
-/
#guard_msgs in
#docs (Genre.Manual) foreignSourceZeroStartLineRejected "Zero StartLine Rejected" :=
:::::::
:::foreign_source "foreign_source_demo" (language := "rust") (file := "src/lib.rs") (startLine := 0)
:::
:::::::

/--
error: source excerpt line range is reversed: 10..5
-/
#guard_msgs in
#docs (Genre.Manual) foreignSourceReversedLinesRejected "Reversed Lines Rejected" :=
:::::::
:::foreign_source "foreign_source_demo" (language := "rust") (file := "src/lib.rs") (startLine := 10) (endLine := 5)
:::
:::::::

/--
error: source excerpt path must be workspace-relative: "/etc/passwd"
-/
#guard_msgs in
#docs (Genre.Manual) foreignSourceAbsFileRejected "Absolute File Rejected" :=
:::::::
:::foreign_source "foreign_source_demo" (language := "rust") (file := "/etc/passwd")
:::
:::::::

/--
error: Foreign source directive language 'lean' is reserved
-/
#guard_msgs in
#docs (Genre.Manual) foreignSourceReservedLeanRejected "Reserved Lean Rejected" :=
:::::::
:::foreign_source "foreign_source_demo" (language := "lean") (definition := "Nat.add_comm")
:::
:::::::

/--
error: Foreign source directive '(key := ...)' requires '(context := ...)'
-/
#guard_msgs in
#docs (Genre.Manual) foreignSourceKeyWithoutContextRejected "Key Without Context Rejected" :=
:::::::
:::foreign_source "foreign_source_demo" (language := "isabelle") (definition := "HOL.if_True") (key := "orphan")
:::
:::::::

end Verso.VersoBlueprintTests.BlueprintRustCode
