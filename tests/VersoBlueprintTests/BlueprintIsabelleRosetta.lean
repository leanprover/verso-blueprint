/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint
import VersoBlueprint.Rosetta.Analysis
import VersoRosetta

namespace VersoBlueprintTests.BlueprintIsabelleRosetta

open Lean Verso Verso.Doc Verso.Genre.Manual Informal VersoRosetta
open Informal.RosettaReplay Informal.RosettaAnalysis

set_option doc.verso true
set_option verso.blueprint.project "IsabelleRosettaUnit"

#docs (Genre.Manual) emptyDoc "No Rosetta Requests" :=
:::::::
:::definition "unit.plain"
A plain Blueprint node without Rosetta-tagged blocks.
:::
:::::::

#docs (Genre.Manual) rustOnlyDoc "Rust Context Document" :=
:::::::
:::definition "unit.rust"
A Blueprint node tagged for a non-Isabelle context.
:::

```rust "unit.rust" (context := "rust-values") (key := "unit-rust")
pub fn id(n: u64) -> u64 { n }
```
:::::::

#docs (Genre.Manual) mismatchedLangDoc "Rust Fence in Isabelle Context" :=
:::::::
:::definition "unit.mismatch"
A Rust code panel mistakenly tagged for an Isabelle context.
:::

```rust "unit.mismatch" (context := "isabelle") (key := "unit-mismatch")
pub fn wrong(n: u64) -> u64 { n }
```
:::::::

#docs (Genre.Manual) mismatchedDeclLangDoc "Rust Decl in Isabelle Context" :=
:::::::
:::definition "unit.decl.mismatch"
A Rust external declaration mistakenly tagged for an Isabelle context.
:::

:::rust_decl "unit.decl.mismatch" "core::option::Option" (context := "isabelle") (key := "unit-decl-mismatch")
:::
:::::::

#docs (Genre.Manual) externalDeclDoc "External Foreign Declaration Fixture" :=
:::::::
:::theorem "unit.isabelle.decl"
External Isabelle declarations paired with authored notes and Rosetta replay.
:::

```isabelle "unit.isabelle.decl" (context := "isabelle") (key := "local-target")
definition local_step :: "nat ⇒ nat" where "local_step n = Suc n"
```

:::isabelle_decl "unit.isabelle.decl" "HOL.if_True" (origin := "isabelle2025_2") (context := "isabelle") (key := "decl-hol")
Authored note for `HOL.if_True`.
:::

:::isabelle_decl "unit.isabelle.decl" "Suc" (origin := "isabelle2025_2") (role := "implementation") (context := "isabelle-terms") (key := "decl-suc")
:::

:::isabelle_decl "unit.isabelle.decl" "local_step" (origin := "local_orig") (context := "isabelle") (key := "decl-local")
:::
:::::::

#docs (Genre.Manual) localIsabelleDoc "Local Isabelle Fixture" :=
:::::::
:::definition "unit.isabelle.step"
A locally elaborated Isabelle fixture exercising inline blocks and inline refs together.
:::

```isabelle "unit.isabelle.step" (context := "isabelle") (key := "unit-step")
definition unit_step :: "nat ⇒ nat" where "unit_step n = Suc n"
lemma unit_id: "unit_step x = Suc x" by (simp add: unit_step_def)
```

:::theorem "unit.isabelle.id" (uses := "unit.isabelle.step")
Local fact {lspRef "unit-local" (context := "isabelle")}[`unit_id`]
and HOL fact {lspRef "unit-hol" (context := "isabelle")}[`HOL.if_True`]
with term {lspRef "unit-term" (context := "isabelle-terms")}[`Suc`].
:::

```isabelle "unit.isabelle.id" (role := "proof") (context := "isabelle") (key := "unit-cor")
lemma unit_cor: "unit_step (unit_step x) = Suc (Suc x)" by (simp add: unit_id)
```
:::::::

@[blueprint "unit.placed.probe"] def placedProbeWitness : Nat := 7

private def codeOnlyPlacedModel : Informal.RenderModel := blueprint_render_model%

#docs (Genre.Manual) placedOriginDoc "Placed Origin Fixture" :=
:::::::
::::definition "unit.placed.probe"
Visible Rosetta panel and reference from an attribute-backed statement:

```lspCode "placed-panel" (context := "isabelle")
definition placed_step :: "nat ⇒ nat" where "placed_step n = Suc n"
```

Reference to {lspRef "placed-ref" (context := "isabelle")}[`placed_step`].
::::
:::::::

#docs (Genre.Manual) placedOnlyDoc "Placement Only Fixture" :=
:::::::
{blueprint_node "unit.placed.probe"}
:::::::

#docs (Genre.Manual) placedLaterUseDoc "Following Reference Fixture" :=
:::::::
Following reference {lspRef "placed-later-use" (context := "isabelle")}[`placed_step`].
:::::::

private def localIsabelleModel : Informal.RenderModel := blueprint_render_model%

private def assertTrue (label : String) (cond : Bool) : IO Unit := do
  unless cond do
    throw <| IO.userError s!"assertion failed: {label}"

private def runChecks : IO Unit := do
  -- 1. Collect requests from the locally elaborated Isabelle fixture using verified package srcDir.
  -- (Upstream `sanitizeDiagnosticText` and `IsabelleSessionConfig` unit matrices live in `rosetta`.)
  let srcDirs ← defaultReplaySourceDirs #["tests"]
  let resolveSource ← IO.ofExcept (← (resolveBlueprintModuleSources srcDirs localIsabelleDoc.toPart
    (packageSrcDirs := #[("VersoBlueprint", "tests")])).run)
  let reqs ← IO.ofExcept (collectRosettaRequests resolveSource localIsabelleDoc.toPart)
  assertTrue "fixture collects 5 requests (2 panels + 2 fact refs + 1 term ref)"
    (reqs.size == 5)
  assertTrue "fixture has 4 fact-context requests"
    ((reqs.filter (·.context == "isabelle")).size == 4)
  assertTrue "fixture has 1 term-context request"
    ((reqs.filter (·.context == "isabelle-terms")).size == 1)

  -- 3b. Synthetic bundle replay onto Isabelle panels/refs is idempotent and
  -- sanitizes host paths (Unix, backtick-quoted, Windows UNC), feature failures,
  -- and escapes verbatim-breaking diagnostic text in TeX.
  let synthSnapshots : Array Rosetta.RequestSnapshot := reqs.map fun r =>
    let isHolRef := r.key == VersoRosetta.requestKey "isabelle" "unit-hol"
    let isStepCode := r.key == VersoRosetta.requestKey "isabelle" "unit-step"
    let defs : Array Rosetta.DefinitionTarget :=
      if isHolRef then
        #[{ uri := "file:///secret/host/path/src/HOL/HOL.thy"
            range := ⟨⟨1148, 6⟩, ⟨1148, 13⟩⟩
            selectionRange := ⟨⟨1148, 6⟩, ⟨1148, 13⟩⟩ }]
      else if r.key == VersoRosetta.requestKey "isabelle-terms" "unit-term" then
        #[{ uri := "file:///secret/host/path/src/HOL/Nat.thy"
            range := ⟨⟨53, 11⟩, ⟨53, 14⟩⟩
            selectionRange := ⟨⟨53, 11⟩, ⟨53, 14⟩⟩ }]
      else #[]
    let query? : Array Rosetta.QuerySnapshot :=
      if r.key == VersoRosetta.requestKey "isabelle" "unit-cor" then
        #[{ range := ⟨⟨0, 0⟩, ⟨0, 5⟩⟩
            hover := .failed "hover failed in /workspace/example/Hov.thy"
            definitions := .failed "def failed in /workspace/example/Def.thy" }]
      else if r.kind == .reference then
        #[{ range := ⟨⟨0, 0⟩, ⟨0, r.text.length⟩⟩
            hover := .ok (some { format := "plaintext", text := s!"fact \"{r.text}\"" })
            definitions := .ok defs }]
      else #[]
    let tokensOutcome : Rosetta.Outcome (Array Rosetta.SemanticSpan) :=
      if isStepCode then .failed "tokenization failed in /workspace/example/Tok.thy" else .ok #[]
    let diags : Array Lsp.Diagnostic :=
      if isStepCode then
        #[{ range := ⟨⟨0, 0⟩, ⟨0, 10⟩⟩
            severity? := some .error
            message := "Unknown fact in /home/synthetic-review/demo/HOL.thy:1149:3, `/workspace/example/Session.thy`, \\\\buildserver\\teamshare\\private\\Unc.thy, and //buildserver/teamshare/private/FwdUnc.thy\n\\end{verbatim}" }]
      else #[]
    { key := r.key, context := r.context, kind := r.kind, text := r.text,
      languageId := "isabelle", tokens := tokensOutcome, diagnostics := diags, queries := query? }
  let synthBundle : Rosetta.Bundle := {
    requests := synthSnapshots
    contexts := #[
      { key := "isabelle", languageId := "isabelle",
        diagnosticCoverage := "unit /home/coverage-secret/proj/Cov.thy",
        completion := .null, generatedDiagnostics := #[] },
      { key := "isabelle-terms", languageId := "isabelle", diagnosticCoverage := "unit",
        completion := .null, generatedDiagnostics := #[] }
    ]
  }
  let enrichedOnce ← IO.ofExcept (enrichWithRosetta resolveSource synthBundle localIsabelleDoc.toPart)
  let enrichedTwice ← IO.ofExcept (enrichWithRosetta resolveSource synthBundle enrichedOnce)
  assertTrue "foreign panel replay is idempotent" (toJson enrichedOnce == toJson enrichedTwice)
  let reqsAfter ← IO.ofExcept (collectRosettaRequests resolveSource enrichedOnce)
  assertTrue "collectRosettaRequests is idempotent after replay" (reqsAfter == reqs)
  let sanitizedBundleJson := (toJson (VersoRosetta.sanitizeBundle synthBundle)).compress
  assertTrue "sanitizeBundle strips host paths from diagnostics, failures, UNC paths, and coverage"
    (!sanitizedBundleJson.contains "/home/synthetic-review" &&
      !sanitizedBundleJson.contains "/workspace/example" &&
      !sanitizedBundleJson.contains "/home/coverage-secret" &&
      !sanitizedBundleJson.contains "buildserver" &&
      !sanitizedBundleJson.contains "teamshare")
  assertTrue "sanitizeBundle preserves basenames and line:col suffixes"
    (sanitizedBundleJson.contains "HOL.thy:1149:3" && sanitizedBundleJson.contains "Session.thy" &&
      sanitizedBundleJson.contains "Unc.thy" && sanitizedBundleJson.contains "FwdUnc.thy" &&
      sanitizedBundleJson.contains "Tok.thy" && sanitizedBundleJson.contains "Cov.thy")

  -- 3c. End-to-end native `blueprintMainWithPreviewData --rosetta-bundle` replay
  -- renders single-page HTML, multi-page HTML, and TeX without leaking host
  -- paths or allowing raw verbatim breakout in TeX.
  let renderTmpDir : System.FilePath :=
    s!"/tmp/vbp-isabelle-render-unit-{← IO.Process.getPID}-{← IO.monoNanosNow}"
  try
    IO.FS.createDirAll renderTmpDir
    let synthBundlePath := renderTmpDir / "synth.json"
    IO.FS.writeFile synthBundlePath (toJson synthBundle).pretty
    let outDir := renderTmpDir / "site"
    let (streamOut, exitCode) ← IO.FS.withIsolatedStreams <|
      Informal.PreviewManifest.blueprintMainWithPreviewData
        localIsabelleDoc.toPart
        ["--output", outDir.toString, "--with-html-single", "--with-html-multi", "--with-tex",
         "--rosetta-bundle", synthBundlePath.toString, "--rosetta-source-dir", "tests",
         "--rosetta-package-src-dir", "VersoBlueprint=tests"]
        (extensionImpls := by exact extension_impls%)
        (model := localIsabelleModel)
    assertTrue s!"native blueprintMainWithPreviewData replay succeeded: {streamOut}" (exitCode == 0)
    let htmlSingle ← IO.FS.readFile (outDir / "html-single" / "index.html")
    let htmlMulti ← IO.FS.readFile (outDir / "html-multi" / "index.html")
    let tex ← IO.FS.readFile (outDir / "tex" / "main.tex")
    for (name, html) in #[("single", htmlSingle), ("multi", htmlMulti)] do
      assertTrue s!"rendered {name} HTML includes sanitized diagnostic, coverage, and feature basenames"
        (html.contains "HOL.thy:1149:3" && html.contains "Session.thy" &&
          html.contains "Unc.thy" && html.contains "FwdUnc.thy" &&
          html.contains "Tok.thy" && html.contains "Cov.thy")
      assertTrue s!"rendered {name} HTML does not leak host path from diagnostic" (!html.contains "/home/synthetic-review")
      assertTrue s!"rendered {name} HTML does not leak backtick/feature host paths" (!html.contains "/workspace/example")
      assertTrue s!"rendered {name} HTML does not leak coverage host paths" (!html.contains "/home/coverage-secret")
      assertTrue s!"rendered {name} HTML does not leak Windows/forward-slash UNC host paths"
        (!html.contains "buildserver" && !html.contains "teamshare")
      assertTrue s!"rendered {name} HTML does not leak host path from definition URI" (!html.contains "/secret/host/path")
    assertTrue "rendered TeX includes sanitized diagnostic and coverage basenames"
      (tex.contains "HOL.thy:1149:3" && tex.contains "Session.thy" &&
        tex.contains "Unc.thy" && tex.contains "FwdUnc.thy" && tex.contains "Cov.thy")
    assertTrue "rendered TeX does not leak host path from diagnostic or coverage"
      (!tex.contains "/home/synthetic-review" && !tex.contains "/workspace/example" &&
        !tex.contains "/home/coverage-secret" && !tex.contains "buildserver" && !tex.contains "teamshare")
    assertTrue "rendered TeX escapes verbatim closing delimiter in diagnostics"
      ((tex.splitOn "\\end{verbatim}").length == 3 && tex.contains "end\\{verbatim\\}")

    -- 3c-ii. Stale source, wrong-package rejection, nested-package rejection,
    -- and standalone package-scoping + same-package ambiguity checks:
    -- 1. Omitting `packageSrcDirs` rejects a byte-identical foreign-panel chapter under `DifferentPackage`.
    let wrongPkgWs := renderTmpDir / "wrong-pkg-ws"
    IO.FS.createDirAll (wrongPkgWs / "tests" / "VersoBlueprintTests")
    IO.FS.writeFile (wrongPkgWs / "lakefile.toml") "name = \"DifferentPackage\"\n"
    let realText ← IO.FS.readFile "tests/VersoBlueprintTests/BlueprintIsabelleRosetta.lean"
    IO.FS.writeFile (wrongPkgWs / "tests" / "VersoBlueprintTests" / "BlueprintIsabelleRosetta.lean") realText
    match ← (resolveBlueprintModuleSources #[wrongPkgWs / "tests"] localIsabelleDoc.toPart).run with
    | .ok _ => throw <| IO.userError "expected omitted package source dir to reject foreign panel replay"
    | .error err =>
      assertTrue s!"missing verified package source dir reported (got: {err})"
        (err.contains "missing verified source directory for compiler package 'VersoBlueprint'")
    -- 2. A byte-identical chapter inside a nested Lake package under a mapped source dir is rejected.
    let nestedPkgWs := renderTmpDir / "nested-pkg-ws"
    IO.FS.createDirAll (nestedPkgWs / "VersoBlueprintTests")
    IO.FS.writeFile (nestedPkgWs / "lakefile.toml") "name = \"VersoBlueprint\"\n"
    IO.FS.writeFile (nestedPkgWs / "VersoBlueprintTests" / "lakefile.toml") "name = \"NestedPackage\"\n"
    IO.FS.writeFile (nestedPkgWs / "VersoBlueprintTests" / "BlueprintIsabelleRosetta.lean") realText
    match ← (resolveBlueprintModuleSources #[nestedPkgWs] localIsabelleDoc.toPart
        (packageSrcDirs := #[("VersoBlueprint", nestedPkgWs)])).run with
    | .ok _ => throw <| IO.userError "expected nested Lake package chapter to fail source resolution"
    | .error err =>
      assertTrue s!"nested package rejection reported (got: {err})"
        (err.contains "belongs to Lake package")
    -- 3. Replacing the compiled chapter with a 1-line file is rejected.
    let staleWs := renderTmpDir / "stale-ws"
    IO.FS.createDirAll (staleWs / "tests" / "VersoBlueprintTests")
    IO.FS.writeFile (staleWs / "lakefile.toml") "name = \"VersoBlueprint\"\n"
    IO.FS.writeFile (staleWs / "tests" / "VersoBlueprintTests" / "BlueprintIsabelleRosetta.lean") "-- truncated\n"
    match ← (resolveBlueprintModuleSources #[staleWs / "tests"] localIsabelleDoc.toPart
        (packageSrcDirs := #[("VersoBlueprint", staleWs / "tests")])).run with
    | .ok _ => throw <| IO.userError "expected stale 1-line chapter to fail source resolution"
    | .error err =>
      assertTrue s!"stale source rejection reported (got: {err})"
        (err.contains "does not match compiled module")
    -- 4. Standalone Rosetta chapters (`placedOriginDoc`, containing only `lspCode`/`lspRef`)
    -- respect `packageId?` whenever `packageSrcDirs` is supplied, while preserving
    -- same-package ambiguity detection.
    IO.FS.writeFile (staleWs / "tests" / "VersoBlueprintTests" / "BlueprintIsabelleRosetta.lean") realText
    IO.FS.createDirAll (staleWs / "other" / "VersoBlueprintTests")
    IO.FS.writeFile (staleWs / "other" / "VersoBlueprintTests" / "BlueprintIsabelleRosetta.lean") realText
    let crossPkgResolve ← IO.ofExcept (← (resolveBlueprintModuleSources #[staleWs / "tests", staleWs / "other"]
      placedOriginDoc.toPart
      (packageSrcDirs := #[("VersoBlueprint", staleWs / "tests"), ("DifferentPackage", staleWs / "other")])).run)
    let resolvedUri ← IO.ofExcept (crossPkgResolve `VersoBlueprintTests.BlueprintIsabelleRosetta)
    assertTrue s!"standalone chapter scoped strictly to VersoBlueprint (got: {resolvedUri})"
      (resolvedUri.endsWith "/tests/VersoBlueprintTests/BlueprintIsabelleRosetta.lean")
    match ← (resolveBlueprintModuleSources #[staleWs / "other"] placedOriginDoc.toPart
        (packageSrcDirs := #[("DifferentPackage", staleWs / "other")])).run with
    | .ok _ => throw <| IO.userError "expected standalone chapter to reject wrong-package mapping"
    | .error err =>
      assertTrue s!"standalone wrong-package rejection reported (got: {err})"
        (err.contains "missing verified source directory for compiler package 'VersoBlueprint'")
    match ← (resolveBlueprintModuleSources #[staleWs / "tests", staleWs / "other"] placedOriginDoc.toPart
        (packageSrcDirs := #[("VersoBlueprint", staleWs / "tests"), ("VersoBlueprint", staleWs / "other")])).run with
    | .ok _ => throw <| IO.userError "expected same-package duplicate standalone chapter to remain ambiguous"
    | .error err =>
      assertTrue s!"same-package standalone ambiguity reported (got: {err})"
        (err.contains "ambiguous authored source")
    -- 5. Target-scoped ownership: an unrelated `lean_lib Aux` whose only buildable
    -- root is `Aux` does not make `VersoBlueprintTests.BlueprintIsabelleRosetta`
    -- ambiguous even with a byte-identical copy in `other/`, while an executable
    -- root target resolves when no conflicting copy exists and reports ambiguity
    -- if both library and executable targets contain the module.
    let libTargets : Array PackageSourceTarget := #[
      { packageId := "VersoBlueprint", dir := (staleWs / "tests").toString,
        modulePrefixes := #[`VersoBlueprintTests] },
      { packageId := "VersoBlueprint", dir := (staleWs / "other").toString,
        modulePrefixes := #[`Aux] }
    ]
    let targetResolve ← IO.ofExcept (← (resolveBlueprintModuleSources #[] localIsabelleDoc.toPart
      (packageTargets := libTargets)).run)
    let targetUri ← IO.ofExcept (targetResolve `VersoBlueprintTests.BlueprintIsabelleRosetta)
    assertTrue s!"unrelated Aux library ignored by target ownership (got: {targetUri})"
      (targetUri.endsWith "/tests/VersoBlueprintTests/BlueprintIsabelleRosetta.lean")
    let exeTargets : Array PackageSourceTarget := #[
      { packageId := "VersoBlueprint", dir := (staleWs / "other").toString,
        modulePrefixes := #[`Aux] },
      { packageId := "VersoBlueprint", dir := (staleWs / "tests").toString,
        exactModules := #[`VersoBlueprintTests.BlueprintIsabelleRosetta] }
    ]
    let exeResolve ← IO.ofExcept (← (resolveBlueprintModuleSources #[] localIsabelleDoc.toPart
      (packageTargets := exeTargets)).run)
    let exeUri ← IO.ofExcept (exeResolve `VersoBlueprintTests.BlueprintIsabelleRosetta)
    assertTrue s!"executable root target resolved when no conflicting copy exists (got: {exeUri})"
      (exeUri.endsWith "/tests/VersoBlueprintTests/BlueprintIsabelleRosetta.lean")
    let collidingTargets : Array PackageSourceTarget := #[
      { packageId := "VersoBlueprint", dir := (staleWs / "other").toString,
        modulePrefixes := #[`VersoBlueprintTests] },
      { packageId := "VersoBlueprint", dir := (staleWs / "tests").toString,
        exactModules := #[`VersoBlueprintTests.BlueprintIsabelleRosetta] }
    ]
    match ← (resolveBlueprintModuleSources #[] localIsabelleDoc.toPart
        (packageTargets := collidingTargets)).run with
    | .ok _ => throw <| IO.userError "expected colliding library and executable targets to report ambiguity"
    | .error err =>
      assertTrue s!"colliding library/executable ambiguity reported (got: {err})"
        (err.contains "ambiguous authored source")
    let activeOverrideTargets : Array PackageSourceTarget := #[
      { packageId := "VersoBlueprint", dir := (staleWs / "other").toString,
        modulePrefixes := #[`VersoBlueprintTests] },
      { packageId := "VersoBlueprint", dir := (staleWs / "tests").toString,
        exactModules := #[`VersoBlueprintTests.BlueprintIsabelleRosetta],
        isActiveTarget := true }
    ]
    let activeResolve ← IO.ofExcept (← (resolveBlueprintModuleSources #[] localIsabelleDoc.toPart
      (packageTargets := activeOverrideTargets)).run)
    let activeUri ← IO.ofExcept (activeResolve `VersoBlueprintTests.BlueprintIsabelleRosetta)
    assertTrue s!"active generator target disambiguates over colliding library (got: {activeUri})"
      (activeUri.endsWith "/tests/VersoBlueprintTests/BlueprintIsabelleRosetta.lean")

    -- 3c-iii. Placement-only `{blueprint_node}` rendering of an attribute-backed
    -- statement (whose body lives in `RenderModel`, not directly in `placedOnlyDoc.toPart`):
    -- collection, idempotent enrichment, valid-bundle display, and missing-snapshot rejection.
    let origPlacedResolve ← IO.ofExcept (← (resolveBlueprintModuleSources srcDirs placedOriginDoc.toPart
      (packageSrcDirs := #[("VersoBlueprint", "tests")])).run)
    let origPlacedReqs ← IO.ofExcept (collectRosettaRequests origPlacedResolve placedOriginDoc.toPart)
    let placedResolve ← IO.ofExcept (← (resolveBlueprintModuleSources srcDirs placedOnlyDoc.toPart
      (packageSrcDirs := #[("VersoBlueprint", "tests")]) (model? := some localIsabelleModel)).run)
    let placedReqs ← IO.ofExcept (collectRosettaRequests placedResolve placedOnlyDoc.toPart
      (model? := some localIsabelleModel))
    assertTrue s!"placement-only collection matches origin requests (origin={origPlacedReqs.size}, placed={placedReqs.size})"
      (placedReqs.size == 2 && placedReqs == origPlacedReqs)
    let placedBundle : Rosetta.Bundle := {
      contexts := #[{
        key := "isabelle", languageId := "isabelle", diagnosticCoverage := "placed-unit",
        completion := .null, generatedDiagnostics := #[] }]
      requests := placedReqs.map fun r => {
        key := r.key, context := r.context, kind := r.kind, text := r.text,
        languageId := "isabelle", tokens := .ok #[],
        diagnostics := if r.kind == .code then
            #[{ range := ⟨⟨0, 0⟩, ⟨0, 1⟩⟩, severity? := some .warning, message := "PLACED-SAVED-OBSERVATION" }]
          else #[],
        queries := #[] }
    }
    let (placedPart1, placedModel1) ← IO.ofExcept
      (enrichBlueprintWithRosetta placedResolve placedBundle placedOnlyDoc.toPart localIsabelleModel)
    let (placedPart2, placedModel2) ← IO.ofExcept
      (enrichBlueprintWithRosetta placedResolve placedBundle placedPart1 placedModel1)
    assertTrue "enrichBlueprintWithRosetta is idempotent for placement-only pages"
      (toJson placedPart1 == toJson placedPart2 && toJson placedModel1 == toJson placedModel2)
    let placedBundlePath := renderTmpDir / "placed-valid.json"
    let emptyBundlePath := renderTmpDir / "placed-empty.json"
    IO.FS.writeFile placedBundlePath (toJson placedBundle).pretty
    IO.FS.writeFile emptyBundlePath (toJson ({ contexts := #[], requests := #[] } : Rosetta.Bundle)).pretty
    let placedValidDir := renderTmpDir / "placed-valid-site"
    let (placedValidOut, placedValidCode) ← IO.FS.withIsolatedStreams <|
      Informal.PreviewManifest.blueprintMainWithPreviewData
        placedOnlyDoc.toPart
        ["--output", placedValidDir.toString, "--with-html-single", "--with-html-multi", "--without-tex",
         "--rosetta-bundle", placedBundlePath.toString, "--rosetta-source-dir", "tests",
         "--rosetta-package-src-dir", "VersoBlueprint=tests"]
        (extensionImpls := by exact extension_impls%)
        (model := localIsabelleModel)
    assertTrue s!"placement-only replay with valid bundle succeeded: {placedValidOut}" (placedValidCode == 0)
    for (name, relPath) in #[("single", "html-single/index.html"), ("multi", "html-multi/index.html")] do
      let html ← IO.FS.readFile (placedValidDir / relPath)
      assertTrue s!"placement-only {name} HTML renders saved diagnostic"
        (html.contains "PLACED-SAVED-OBSERVATION")
      assertTrue s!"placement-only {name} HTML is not left unanalyzed"
        (!html.contains "Not analyzed")
      assertTrue s!"placement-only {name} HTML renders Rosetta context summary"
        (html.contains "Analysis context: isabelle")
    let placedEmptyDir := renderTmpDir / "placed-empty-site"
    let (placedEmptyOut, placedEmptyCode) ← IO.FS.withIsolatedStreams <|
      Informal.PreviewManifest.blueprintMainWithPreviewData
        placedOnlyDoc.toPart
        ["--output", placedEmptyDir.toString, "--with-html-single", "--without-html-multi", "--without-tex",
         "--rosetta-bundle", emptyBundlePath.toString, "--rosetta-source-dir", "tests",
         "--rosetta-package-src-dir", "VersoBlueprint=tests"]
        (extensionImpls := by exact extension_impls%)
        (model := localIsabelleModel)
    assertTrue s!"placement-only replay with empty bundle failed with exit 1 (got {placedEmptyCode}: {placedEmptyOut})"
      (placedEmptyCode == 1 && placedEmptyOut.contains "missing analysis")
    assertTrue "rejected placement-only replay wrote no output directory" (!(← placedEmptyDir.pathExists))

    -- 3c-iv. Placement order and retained pre-traversed children regressions:
    -- 1. A `{blueprint_node}` introducing a declaration followed by an `{lspRef}`
    --    must preserve exact document order (`[decl, ref, later-use]`), matching
    --    the direct statement order so sequential provers like Isabelle resolve it.
    let directWithUse : Part Verso.Genre.Manual := {
      placedOriginDoc.toPart with
      content := placedOriginDoc.toPart.content ++ placedLaterUseDoc.toPart.content
    }
    let placedWithUse : Part Verso.Genre.Manual := {
      placedOnlyDoc.toPart with
      content := placedOnlyDoc.toPart.content ++ placedLaterUseDoc.toPart.content
    }
    let directUseResolve ← IO.ofExcept (← (resolveBlueprintModuleSources srcDirs directWithUse
      (packageSrcDirs := #[("VersoBlueprint", "tests")])).run)
    let directUseReqs ← IO.ofExcept (collectRosettaRequests directUseResolve directWithUse)
    let placedUseResolve ← IO.ofExcept (← (resolveBlueprintModuleSources srcDirs placedWithUse
      (packageSrcDirs := #[("VersoBlueprint", "tests")]) (model? := some localIsabelleModel)).run)
    let placedUseReqs ← IO.ofExcept (collectRosettaRequests placedUseResolve placedWithUse
      (model? := some localIsabelleModel))
    assertTrue s!"placed-then-use preserves exact document order (direct={directUseReqs.map (·.key)}, placed={placedUseReqs.map (·.key)})"
      (placedUseReqs.size == 3 && placedUseReqs.map (·.key) == directUseReqs.map (·.key))
    -- 2. A previously traversed placement whose current `RenderModel` is code-only
    --    must replace stale children with `#[]` so resolution, collection, and
    --    empty-bundle replay all succeed with 0 requests.
    let logger ← Logger.new
    let impls : ExtensionImpls := by exact extension_impls%
    let some prevTraversed ← (HtmlDocument.traverse .multi {} placedOnlyDoc.toPart)
        |>.run (localIsabelleModel.withExtensions impls) |>.run logger
      | throw <| IO.userError "failed to traverse placedOnlyDoc for retained-children regression"
    let codeOnlyResolve ← IO.ofExcept (← (resolveBlueprintModuleSources srcDirs prevTraversed.text
      (packageSrcDirs := #[("VersoBlueprint", "tests")]) (model? := some codeOnlyPlacedModel)).run)
    let codeOnlyReqs ← IO.ofExcept (collectRosettaRequests codeOnlyResolve prevTraversed.text
      (model? := some codeOnlyPlacedModel))
    assertTrue s!"retained placement under code-only model collects 0 requests (got {codeOnlyReqs.size})"
      codeOnlyReqs.isEmpty
    let emptyRosettaBundle : Rosetta.Bundle := { contexts := #[], requests := #[] }
    let _ ← IO.ofExcept (enrichBlueprintWithRosetta codeOnlyResolve emptyRosettaBundle
      prevTraversed.text codeOnlyPlacedModel)
    -- 3. Reordering Isabelle requests within a context (keeping identical keys,
    --    contexts, kinds, and text) must reject the original saved bundle, while
    --    repeating an existing request after its first occurrence still succeeds.
    let reorderedPart : Part Verso.Genre.Manual := {
      localIsabelleDoc.toPart with
      content := localIsabelleDoc.toPart.content.reverse
    }
    match enrichWithRosetta resolveSource synthBundle reorderedPart with
    | .ok _ => throw <| IO.userError "expected reordered Isabelle document to reject original bundle"
    | .error err =>
      assertTrue s!"reordered context error reported (got: {err})"
        (err.contains "analysis request order or membership changed for context 'isabelle'")
    let repeatedPart : Part Verso.Genre.Manual := {
      localIsabelleDoc.toPart with
      content := localIsabelleDoc.toPart.content ++ localIsabelleDoc.toPart.content
    }
    let _ ← IO.ofExcept (enrichWithRosetta resolveSource synthBundle repeatedPart)
  finally
    try IO.FS.removeDirAll renderTmpDir catch _ => pure ()

  -- 4. Empty-request fast path does not spawn Isabelle, but respects cancellation.
  let noSpawnCfg : Rosetta.ProverProfiles.IsabelleSessionConfig :=
    { executable? := some "/nonexistent/isabelle-should-not-run" }
  let emptyBundle ← IO.ofExcept (← analyzeIsabelleBlueprint emptyDoc.toPart noSpawnCfg
    (srcDirs? := some #["tests"]) (packageSrcDirs? := some #[("VersoBlueprint", "tests")]))
  assertTrue "empty document returns empty bundle"
    (emptyBundle.requests.isEmpty && emptyBundle.contexts.isEmpty)
  let cancelToken ← Std.CancellationToken.new
  cancelToken.cancel
  assertTrue "pre-cancelled token fails before empty fast path"
    (!(← analyzeIsabelleBlueprint emptyDoc.toPart noSpawnCfg { cancel? := some cancelToken }
      (srcDirs? := some #["tests"]) (packageSrcDirs? := some #[("VersoBlueprint", "tests")])).isOk)

  -- 5. Unexpected non-Isabelle context is rejected explicitly before server startup.
  match ← analyzeIsabelleBlueprint rustOnlyDoc.toPart noSpawnCfg
      (srcDirs? := some #["tests"]) (packageSrcDirs? := some #[("VersoBlueprint", "tests")]) with
  | .ok _ => throw <| IO.userError "expected rust-only document to be rejected by analyzeIsabelleBlueprint"
  | .error err =>
    assertTrue "error mentions unexpected context" (err.contains "unexpected Rosetta context 'rust-values'")

  -- 6. Mismatched declared language (`rust` panel tagged for `isabelle`) is rejected
  -- before server startup by both `analyzeIsabelleBlueprint` and `analyzeBlueprintWithRosetta`.
  match ← analyzeIsabelleBlueprint mismatchedLangDoc.toPart noSpawnCfg
      (srcDirs? := some #["tests"]) (packageSrcDirs? := some #[("VersoBlueprint", "tests")]) with
  | .ok _ => throw <| IO.userError "expected rust-in-isabelle panel to be rejected by analyzeIsabelleBlueprint"
  | .error err =>
    assertTrue "analyzeIsabelleBlueprint reports language mismatch"
      (err.contains "does not match Rosetta profile languageId 'isabelle'")
  let noSpawnProfiles ← IO.ofExcept ((← noSpawnCfg.toProfiles.toBaseIO).mapError toString)
  match ← analyzeBlueprintWithRosetta noSpawnProfiles mismatchedLangDoc.toPart
      (srcDirs? := some #["tests"]) (packageSrcDirs? := some #[("VersoBlueprint", "tests")]) with
  | .ok _ => throw <| IO.userError "expected rust-in-isabelle panel to be rejected by analyzeBlueprintWithRosetta"
  | .error err =>
    assertTrue "analyzeBlueprintWithRosetta reports language mismatch"
      (err.contains "does not match Rosetta profile languageId 'isabelle'")
  match ← analyzeIsabelleBlueprint mismatchedDeclLangDoc.toPart noSpawnCfg
      (srcDirs? := some #["tests"]) (packageSrcDirs? := some #[("VersoBlueprint", "tests")]) with
  | .ok _ => throw <| IO.userError "expected rust_decl-in-isabelle to be rejected by analyzeIsabelleBlueprint"
  | .error err =>
    assertTrue "analyzeIsabelleBlueprint reports external decl language mismatch"
      (err.contains "does not match Rosetta profile languageId 'isabelle'")
  match ← analyzeBlueprintWithRosetta noSpawnProfiles mismatchedDeclLangDoc.toPart
      (srcDirs? := some #["tests"]) (packageSrcDirs? := some #[("VersoBlueprint", "tests")]) with
  | .ok _ => throw <| IO.userError "expected rust_decl-in-isabelle to be rejected by analyzeBlueprintWithRosetta"
  | .error err =>
    assertTrue "analyzeBlueprintWithRosetta reports external decl language mismatch"
      (err.contains "does not match Rosetta profile languageId 'isabelle'")

  -- 6b. External foreign declaration directives (`:::isabelle_decl`):
  -- collection, idempotent replay, Windows/Unix URI basename sanitization,
  -- local-target location suppression, and TeX verbatim-safe diagnostic escaping.
  let declResolve ← IO.ofExcept (← (resolveBlueprintModuleSources srcDirs externalDeclDoc.toPart
    (packageSrcDirs := #[("VersoBlueprint", "tests")])).run)
  let declReqs ← IO.ofExcept (collectRosettaRequests declResolve externalDeclDoc.toPart)
  assertTrue s!"externalDeclDoc collects 1 code + 3 reference requests (got {declReqs.size})"
    (declReqs.size == 4 && (declReqs.filter (·.kind == .reference)).size == 3)
  let declSnaps : Array Rosetta.RequestSnapshot := declReqs.map fun r =>
    if r.kind == .code then
      { key := r.key, context := r.context, kind := r.kind, text := r.text,
        languageId := "isabelle", tokens := .ok #[], diagnostics := #[], queries := #[] }
    else
      let (defs, localTargets, diags) :=
        if r.key == VersoRosetta.requestKey "isabelle" "decl-hol" then
          (#[{ uri := "file:///secret/host/src/HOL/HOL.thy"
               range := ⟨⟨1148, 6⟩, ⟨1148, 13⟩⟩
               selectionRange := ⟨⟨1148, 6⟩, ⟨1148, 13⟩⟩ }],
           #[],
           #[{ range := ⟨⟨0, 0⟩, ⟨0, 5⟩⟩, severity? := some .warning,
               message := "Warning from /home/secret-decl/HOL.thy:1149:1\n\\end{verbatim}" }])
        else if r.key == VersoRosetta.requestKey "isabelle-terms" "decl-suc" then
          (#[{ uri := "file:///C:%5CUsers%5Csecret%5CNat.thy"
               range := ⟨⟨53, 11⟩, ⟨53, 14⟩⟩
               selectionRange := ⟨⟨53, 11⟩, ⟨53, 14⟩⟩ },
             { uri := "file://buildserver/share/Extra.thy"
               range := ⟨⟨9, 0⟩, ⟨9, 3⟩⟩
               selectionRange := ⟨⟨9, 0⟩, ⟨9, 3⟩⟩ }],
           #[], #[])
        else
          (#[{ uri := "file:///tmp/scratch-overlay/Overlay.thy"
               range := ⟨⟨2, 0⟩, ⟨2, 5⟩⟩
               selectionRange := ⟨⟨2, 0⟩, ⟨2, 5⟩⟩ }],
           #[VersoRosetta.requestKey "isabelle" "local-target"], #[])
      { key := r.key, context := r.context, kind := r.kind, text := r.text,
        languageId := "isabelle", tokens := .ok #[], diagnostics := diags,
        queries := #[{
          range := ⟨⟨0, 0⟩, ⟨0, r.text.length⟩⟩
          hover := .ok (some { format := "plaintext", text := s!"decl \"{r.text}\"" })
          definitions := .ok defs
          localTargets }] }
  let declBundle : Rosetta.Bundle := {
    requests := declSnaps
    contexts := #[
      { key := "isabelle", languageId := "isabelle", diagnosticCoverage := "decl-unit",
        completion := .null, generatedDiagnostics := #[] },
      { key := "isabelle-terms", languageId := "isabelle", diagnosticCoverage := "decl-unit",
        completion := .null, generatedDiagnostics := #[] }
    ]
  }
  let declOnce ← IO.ofExcept (enrichWithRosetta declResolve declBundle externalDeclDoc.toPart)
  let declTwice ← IO.ofExcept (enrichWithRosetta declResolve declBundle declOnce)
  assertTrue "external decl replay is idempotent" (toJson declOnce == toJson declTwice)
  let declReqsAfter ← IO.ofExcept (collectRosettaRequests declResolve declOnce)
  assertTrue "collectRosettaRequests is idempotent after external decl replay" (declReqsAfter == declReqs)
  let declTmpDir : System.FilePath :=
    s!"/tmp/vbp-isabelle-decl-unit-{← IO.Process.getPID}-{← IO.monoNanosNow}"
  try
    IO.FS.createDirAll declTmpDir
    let declBundlePath := declTmpDir / "decl-bundle.json"
    IO.FS.writeFile declBundlePath (toJson declBundle).pretty
    let declOutDir := declTmpDir / "site"
    let (declOut, declCode) ← IO.FS.withIsolatedStreams <|
      Informal.PreviewManifest.blueprintMainWithPreviewData
        externalDeclDoc.toPart
        ["--output", declOutDir.toString, "--with-html-single", "--with-html-multi", "--with-tex",
         "--rosetta-bundle", declBundlePath.toString, "--rosetta-source-dir", "tests",
         "--rosetta-package-src-dir", "VersoBlueprint=tests"]
        (extensionImpls := by exact extension_impls%)
        (model := localIsabelleModel)
    assertTrue s!"external decl native replay succeeded: {declOut}" (declCode == 0)
    for (name, relPath) in #[("single", "html-single/index.html"), ("multi", "html-multi/index.html")] do
      let html ← IO.FS.readFile (declOutDir / relPath)
      assertTrue s!"{name} HTML renders sanitized Unix and Windows decl provenance"
        (html.contains "HOL.thy:1149" && html.contains "Nat.thy:54 (+1 more)")
      assertTrue s!"{name} HTML suppresses scratch overlay filename for local targets"
        (!html.contains "Overlay.thy")
      assertTrue s!"{name} HTML never leaks host paths from decl URIs or diagnostics"
        (!html.contains "/secret/host" && !html.contains "Users" && !html.contains "buildserver" &&
          !html.contains "/home/secret-decl")
      assertTrue s!"{name} HTML joins external decl panels with owning card"
        (html.contains "bp_part_joined" && html.contains "Authored note for")
    let declTex ← IO.FS.readFile (declOutDir / "tex" / "main.tex")
    assertTrue "decl TeX includes sanitized provenance and escaped diagnostics without host paths or verbatim breakout"
      (declTex.contains "HOL.thy:1149" && declTex.contains "Nat.thy:54 (+1 more)" &&
        declTex.contains "HOL.thy:1149:1" &&
        !declTex.contains "/home/secret-decl" && !declTex.contains "/secret/host" &&
        !declTex.contains "Overlay.thy" &&
        (declTex.splitOn "\\end{verbatim}").length == 2)
  finally
    try IO.FS.removeDirAll declTmpDir catch _ => pure ()

  -- 7. Global request key collision across fact and term contexts is rejected
  -- before server startup.
  let dupFactReq : VersoRosetta.PendingRequest := {
    key := "shared-key"
    context := "isabelle"
    kind := .code
    text := "typedecl a\n"
    source? := none
    lineStarts := "0:0;1:0"
  }
  let dupTermReq : VersoRosetta.PendingRequest := {
    key := "shared-key"
    context := "isabelle-terms"
    kind := .reference
    text := "Suc"
    source? := none
    lineStarts := "0:0"
  }
  let collidingPart : Part Verso.Genre.Manual := {
    emptyDoc.toPart with
    content := #[
      .other (VersoRosetta.Block.lspCode dupFactReq) #[],
      .other (VersoRosetta.Block.lspCode dupTermReq) #[]
    ]
  }
  match ← analyzeIsabelleBlueprint collidingPart noSpawnCfg
      (srcDirs? := some #["tests"]) (packageSrcDirs? := some #[("VersoBlueprint", "tests")]) with
  | .ok _ => throw <| IO.userError "expected cross-context duplicate request key to fail before server startup"
  | .error err =>
    assertTrue "cross-context key collision reported" (err.contains "conflicting request identity: shared-key")

  -- 8. Empty reference query offset is rejected before launching Isabelle (0 launches).
  let stubDir : System.FilePath :=
    s!"/tmp/vbp-isabelle-stub-{← IO.Process.getPID}-{← IO.monoNanosNow}"
  let stubExe := stubDir / "stub-isabelle.sh"
  let markerFile := stubDir / "launched"
  try
    IO.FS.createDirAll stubDir
    IO.FS.writeFile stubExe s!"#!/bin/sh\necho launched > \"{markerFile}\"\nexit 1\n"
    unless System.Platform.isWindows do
      IO.setAccessRights stubExe { user := { read := true, write := true, execution := true } }
    let emptyRefReq : VersoRosetta.PendingRequest := {
      key := "empty-term-ref"
      context := "isabelle-terms"
      kind := .reference
      text := ""
      source? := none
      lineStarts := "0:0"
    }
    let emptyRefPart : Part Verso.Genre.Manual := {
      emptyDoc.toPart with
      content := #[.other (VersoRosetta.Block.lspCode emptyRefReq) #[]]
    }
    match ← analyzeIsabelleBlueprint emptyRefPart { executable? := some stubExe }
        (srcDirs? := some #["tests"]) (packageSrcDirs? := some #[("VersoBlueprint", "tests")]) with
    | .ok _ => throw <| IO.userError "expected empty term reference to fail before launching Isabelle"
    | .error err =>
      assertTrue "empty reference query offset error reported"
        (err.contains "reference query offset is outside its text")
    assertTrue "stub Isabelle executable was not launched" (!(← markerFile.pathExists))
  finally
    try IO.FS.removeDirAll stubDir catch _ => pure ()

  -- 9. saveRosettaBundle / loadRosettaBundle roundtrip, atomic write, and permission preservation.
  let tmpDir : System.FilePath :=
    s!"/tmp/vbp-isabelle-bundle-unit-{← IO.Process.getPID}-{← IO.monoNanosNow}"
  let tmpPath := tmpDir / "analysis.json"
  try
    if System.Platform.isWindows then
      match ← saveRosettaBundle tmpPath emptyBundle with
      | .ok _ => throw <| IO.userError "expected saveRosettaBundle to report unsupported on Windows"
      | .error err =>
        assertTrue "Windows unsupported message reported" (err.contains "unsupported on Windows")
      assertTrue "destination directory not created on Windows" (!(← tmpDir.pathExists))
    else
      IO.ofExcept (← saveRosettaBundle tmpPath emptyBundle)
      let loaded ← IO.ofExcept (← loadRosettaBundle tmpPath)
      assertTrue "loaded bundle matches saved bundle" (toJson loaded == toJson emptyBundle)
      let entries ← tmpDir.readDir
      assertTrue "only destination bundle remains in output dir"
        (entries.map (·.fileName) == #["analysis.json"])
      IO.setAccessRights tmpPath { user := { read := true, write := true } }
      IO.ofExcept (← saveRosettaBundle tmpPath emptyBundle)
      let flag := if System.Platform.isOSX then "-f" else "-c"
      let fmt := if System.Platform.isOSX then "%Lp" else "%a"
      let statOut ← IO.Process.output { cmd := "stat", args := #[flag, fmt, tmpPath.toString] }
      assertTrue "stat succeeded on replaced bundle" (statOut.exitCode == 0)
      assertTrue s!"replaced 0600 bundle kept mode 600 (got {statOut.stdout.trimAscii.toString})"
        (statOut.stdout.trimAscii.toString == "600")
      let linkPath := tmpDir / "link.json"
      let lnOut ← IO.Process.output { cmd := "ln", args := #["-s", tmpPath.toString, linkPath.toString] }
      assertTrue "symlink created" (lnOut.exitCode == 0)
      match ← saveRosettaBundle linkPath emptyBundle with
      | .ok _ => throw <| IO.userError "expected saving through symlink destination to fail"
      | .error err =>
        assertTrue "symlink rejection reported" (err.contains "non-regular Rosetta bundle destination")
      let linkMeta ← linkPath.symlinkMetadata
      assertTrue "symlink was not replaced" (linkMeta.type == .symlink)
      IO.FS.removeFile linkPath
      let dirTarget := tmpDir / "dest-dir"
      IO.FS.createDirAll dirTarget
      assertTrue "save onto directory fails cleanly" (!(← saveRosettaBundle dirTarget emptyBundle).isOk)
      let entriesAfter ← tmpDir.readDir
      assertTrue "failed save leaves no temporary staging file behind" (entriesAfter.size == 2)
  finally
    try IO.FS.removeDirAll tmpDir catch _ => pure ()

#eval runChecks

end VersoBlueprintTests.BlueprintIsabelleRosetta
