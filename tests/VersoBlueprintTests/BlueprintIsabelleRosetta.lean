/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint
import VersoBlueprint.Site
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

#docs (Genre.Manual) foreignSourceIsabelleDoc "Foreign Source Isabelle Fixture" :=
:::::::
:::theorem "unit.isabelle.source"
External Isabelle/HOL theorem referenced via `:::foreign_source`.
:::

:::foreign_source "unit.isabelle.source" (language := "isabelle") (origin := "isabelle2025_2") (context := "isabelle") (definition := "HOL.if_True") (extraLines := 1) (key := "unit-foreign-source-hol")
Authored note on `HOL.if_True`.
:::
:::::::

#docs (Genre.Manual) foreignSourceEofDoc "Foreign Source EOF Line Range Fixture" :=
:::::::
:::definition "unit.eof.source"
Single-line external file without a trailing newline referenced via `:::foreign_source`.
:::

:::foreign_source "unit.eof.source" (language := "lean4") (context := "lean-eof") (file := "src/eof.lean") (startLine := 1) (endLine := 1) (key := "unit-eof-line1")
EOF slice note.
:::
:::::::

#docs (Genre.Manual) foreignSourceEofOutOfRangeDoc "Foreign Source EOF Out Of Range Fixture" :=
:::::::
:::definition "unit.eof.oob"
Out-of-range line selection.
:::

:::foreign_source "unit.eof.oob" (language := "lean4") (context := "lean-eof") (file := "src/eof.lean") (startLine := 1) (endLine := 2) (key := "unit-eof-oob")
:::
:::::::

#docs (Genre.Manual) mismatchedForeignSourceDoc "Rust Foreign Source in Isabelle Context" :=
:::::::
:::theorem "unit.source.mismatch"
A Rust foreign source panel mistakenly tagged for an Isabelle context.
:::

:::foreign_source "unit.source.mismatch" (language := "rust") (context := "isabelle") (definition := "HOL.if_True") (key := "unit-source-mismatch")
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

private def assertTrue (label : String) (cond : Bool) : IO Unit := do
  unless cond do
    throw <| IO.userError s!"assertion failed: {label}"

private def runChecks (codeOnlyPlacedModel localIsabelleModel : Informal.RenderModel) : IO Unit := do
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

  -- 3c. End-to-end native `Informal.buildSite --rosetta-bundle` replay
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
      Informal.buildSite
        (.standalone localIsabelleModel)
        localIsabelleDoc.toPart
        ["--output", outDir.toString, "--with-html-single", "--with-html-multi", "--with-tex",
         "--rosetta-bundle", synthBundlePath.toString, "--rosetta-source-dir", "tests",
         "--rosetta-package-src-dir", "VersoBlueprint=tests"]
        (extensionImpls := by exact extension_impls%)
    assertTrue s!"native Informal.buildSite replay succeeded: {streamOut}" (exitCode == 0)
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
    assertTrue "rendered TeX uses LeanVerbatim and escapes verbatim closing delimiter in diagnostics"
      (!tex.contains "\\end{verbatim}" &&
        (tex.splitOn "\\begin{LeanVerbatim}").length == 3 &&
        (tex.splitOn "\\end{LeanVerbatim}").length == 3 &&
        tex.contains "end\\{verbatim\\}")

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
      Informal.buildSite
        (.standalone localIsabelleModel)
        placedOnlyDoc.toPart
        ["--output", placedValidDir.toString, "--with-html-single", "--with-html-multi", "--without-tex",
         "--rosetta-bundle", placedBundlePath.toString, "--rosetta-source-dir", "tests",
         "--rosetta-package-src-dir", "VersoBlueprint=tests"]
        (extensionImpls := by exact extension_impls%)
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
      Informal.buildSite
        (.standalone localIsabelleModel)
        placedOnlyDoc.toPart
        ["--output", placedEmptyDir.toString, "--with-html-single", "--without-html-multi", "--without-tex",
         "--rosetta-bundle", emptyBundlePath.toString, "--rosetta-source-dir", "tests",
         "--rosetta-package-src-dir", "VersoBlueprint=tests"]
        (extensionImpls := by exact extension_impls%)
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
    (emptyBundle.requests.isEmpty && emptyBundle.contexts.isEmpty && emptyBundle.excerpts.isEmpty)
  let cancelToken ← Std.CancellationToken.new
  cancelToken.cancel
  assertTrue "pre-cancelled token fails before empty fast path"
    (!(← analyzeIsabelleBlueprint emptyDoc.toPart noSpawnCfg { cancel? := some cancelToken }
      (srcDirs? := some #["tests"]) (packageSrcDirs? := some #[("VersoBlueprint", "tests")])).isOk)

  -- 4b. `Block.lspSource` external source excerpts: collection, spliced-model
  -- collection/enrichment, un-enriched pending marker, sanitized `data-rosetta-location`
  -- replay into HTML/TeX without host paths, idempotency, and pre-spawn context rejection.
  let holExcerptReq : Rosetta.SourceExcerptRequest := {
    key := VersoRosetta.requestKey "isabelle" "unit-hol-excerpt"
    context := "isabelle"
    target := .definition "HOL.if_True" 1
  }
  let excerptPart : Part Verso.Genre.Manual := {
    emptyDoc.toPart with
    content := emptyDoc.toPart.content.push (.other (VersoRosetta.Block.lspSource holExcerptReq) #[])
  }
  let collectedExcerpts ← IO.ofExcept (collectRosettaExcerpts excerptPart)
  assertTrue "collectRosettaExcerpts returns compiled Block.lspSource request"
    (collectedExcerpts == #[holExcerptReq])
  let excerptBundle : Rosetta.Bundle := {
    requests := #[]
    contexts := #[{
      key := "isabelle", languageId := "isabelle", diagnosticCoverage := "excerpt-unit",
      completion := .null, generatedDiagnostics := #[] }]
    excerpts := #[{
      key := holExcerptReq.key
      context := holExcerptReq.context
      target := holExcerptReq.target
      snapshot := {
        uri := "file:///secret/host/src/HOL/HOL.thy"
        range := ⟨⟨1148, 0⟩, ⟨1150, 0⟩⟩
        text := "lemma if_True [simp]: \"(if True then x else y) = x\"\n  by simp\n"
        languageId := "isabelle"
        tokens := .unsupported
        diagnostics := #[{
          range := ⟨⟨0, 0⟩, ⟨0, 5⟩⟩
          severity? := some .warning
          message := "Excerpt note from /home/secret-excerpt/HOL.thy:1149:1" }]
        queries := #[] } }]
  }
  let emptyResolve : VersoRosetta.SourceResolver := fun mod => .error s!"unexpected lookup {mod}"
  let excerptOnce ← IO.ofExcept (enrichWithRosetta emptyResolve excerptBundle excerptPart)
  let excerptTwice ← IO.ofExcept (enrichWithRosetta emptyResolve excerptBundle excerptOnce)
  assertTrue "Block.lspSource replay is idempotent" (toJson excerptOnce == toJson excerptTwice)
  let excerptReqsAfter ← IO.ofExcept (collectRosettaExcerpts excerptOnce)
  assertTrue "collectRosettaExcerpts is idempotent after replay"
    (excerptReqsAfter == #[holExcerptReq])
  -- Spliced `{blueprint_node}` statement carrying a `Block.lspSource` excerpt
  -- is collected via `model?` and enriched idempotently via `enrichBlueprintWithRosetta`.
  let placedLabel := Informal.LabelNameParsing.parse "unit.placed.probe"
  let splicedExcerptModel : Informal.RenderModel := {
    localIsabelleModel with
    nodes := localIsabelleModel.nodes.map fun node =>
      if node.label == placedLabel then
        let prepared := Informal.Realizations.Capture.PreparedBlocks.ofBlocks
          #[.other (VersoRosetta.Block.lspSource holExcerptReq) #[]]
        { node with defaultStatement := .authored prepared }
      else node
  }
  let splicedExcerpts ← IO.ofExcept
    (collectRosettaExcerpts placedOnlyDoc.toPart (model? := some splicedExcerptModel))
  assertTrue "collectRosettaExcerpts finds Block.lspSource inside spliced {blueprint_node}"
    (splicedExcerpts == #[holExcerptReq])
  let (splicedPart1, splicedModel1) ← IO.ofExcept
    (enrichBlueprintWithRosetta emptyResolve excerptBundle placedOnlyDoc.toPart splicedExcerptModel)
  let (splicedPart2, splicedModel2) ← IO.ofExcept
    (enrichBlueprintWithRosetta emptyResolve excerptBundle splicedPart1 splicedModel1)
  assertTrue "enrichBlueprintWithRosetta is idempotent for spliced Block.lspSource"
    (toJson splicedPart1 == toJson splicedPart2 && toJson splicedModel1 == toJson splicedModel2)
  let excerptTmpDir : System.FilePath :=
    s!"/tmp/vbp-isabelle-excerpt-unit-{← IO.Process.getPID}-{← IO.monoNanosNow}"
  try
    IO.FS.createDirAll excerptTmpDir
    let exBundlePath := excerptTmpDir / "excerpt-bundle.json"
    IO.FS.writeFile exBundlePath (toJson excerptBundle).pretty
    let pendingDir := excerptTmpDir / "pending"
    let (pendingOut, pendingCode) ← IO.FS.withIsolatedStreams <|
      Informal.buildSite
        (.standalone localIsabelleModel)
        excerptPart
        ["--output", pendingDir.toString, "--with-html-single", "--without-html-multi", "--without-tex"]
        (extensionImpls := by exact extension_impls%)
    assertTrue s!"un-enriched excerpt render succeeded: {pendingOut}" (pendingCode == 0)
    let pendingHtml ← IO.FS.readFile (pendingDir / "html-single" / "index.html")
    assertTrue "un-enriched Block.lspSource emits data-rosetta-pending"
      (pendingHtml.contains "data-rosetta-pending=\"true\"")
    let replayedDir := excerptTmpDir / "replayed"
    let (replayedOut, replayedCode) ← IO.FS.withIsolatedStreams <|
      Informal.buildSite
        (.standalone localIsabelleModel)
        excerptPart
        ["--output", replayedDir.toString, "--with-html-single", "--with-html-multi", "--with-tex",
         "--rosetta-bundle", exBundlePath.toString, "--rosetta-source-dir", "tests"]
        (extensionImpls := by exact extension_impls%)
    assertTrue s!"replayed excerpt render succeeded: {replayedOut}" (replayedCode == 0)
    for (name, relPath) in #[("single", "html-single/index.html"), ("multi", "html-multi/index.html")] do
      let html ← IO.FS.readFile (replayedDir / relPath)
      assertTrue s!"{name} HTML renders sanitized excerpt location and body"
        (html.contains "data-rosetta-location=\"HOL.thy:1149\"" &&
          html.contains "if_True" &&
          html.contains "HOL.thy:1149:1" &&
          !html.contains "data-rosetta-pending=\"true\"")
      assertTrue s!"{name} HTML never leaks host paths from excerpt URI or diagnostic"
        (!html.contains "/secret/host" && !html.contains "/home/secret-excerpt")
    let exTex ← IO.FS.readFile (replayedDir / "tex" / "main.tex")
    assertTrue "excerpt TeX renders body and sanitized diagnostic without host paths"
      (exTex.contains "lemma if\\symbol{95}True" && exTex.contains "HOL.thy:1149:1" &&
        !exTex.contains "/secret/host" && !exTex.contains "/home/secret-excerpt")
  finally
    try IO.FS.removeDirAll excerptTmpDir catch _ => pure ()
  let badCtxExcerptPart : Part Verso.Genre.Manual := {
    emptyDoc.toPart with
    content := #[.other (VersoRosetta.Block.lspSource {
      key := VersoRosetta.requestKey "rust-values" "bad-ctx-excerpt"
      context := "rust-values"
      target := .definition "HOL.if_True" 0 }) #[]]
  }
  match ← analyzeIsabelleBlueprint badCtxExcerptPart noSpawnCfg
      (srcDirs? := some #["tests"]) (packageSrcDirs? := some #[("VersoBlueprint", "tests")]) with
  | .ok _ => throw <| IO.userError "expected non-Isabelle excerpt context to be rejected before spawning Isabelle"
  | .error err =>
    assertTrue "unexpected excerpt context rejected before server startup"
      (err.contains "unexpected Rosetta context 'rust-values'")

  -- 4c. Authored `:::foreign_source` directive: collection, spliced-model
  -- collection/enrichment, idempotency, baseline fallback vs enriched replay
  -- HTML/TeX rendering, and language mismatch rejection across all entry points.
  let authoredSourceExcerpts ← IO.ofExcept (collectRosettaExcerpts foreignSourceIsabelleDoc.toPart)
  let expectedSourceReq : Rosetta.SourceExcerptRequest := {
    key := VersoRosetta.requestKey "isabelle" "unit-foreign-source-hol"
    context := "isabelle"
    target := .definition "HOL.if_True" 1
  }
  assertTrue "collectRosettaExcerpts collects authored :::foreign_source request"
    (authoredSourceExcerpts == #[expectedSourceReq])
  let authoredSourceBundle : Rosetta.Bundle := {
    requests := #[]
    contexts := #[{
      key := "isabelle", languageId := "isabelle", diagnosticCoverage := "foreign-source-unit",
      completion := .null, generatedDiagnostics := #[] }]
    excerpts := #[{
      key := expectedSourceReq.key
      context := expectedSourceReq.context
      target := expectedSourceReq.target
      snapshot := {
        uri := "file:///secret/host/src/HOL/HOL.thy"
        range := ⟨⟨1148, 0⟩, ⟨1150, 0⟩⟩
        text := "lemma if_True [simp]: \"(if True then x else y) = x\"\n  by simp\n"
        languageId := "isabelle"
        tokens := .unsupported
        diagnostics := #[{
          range := ⟨⟨0, 0⟩, ⟨0, 5⟩⟩
          severity? := some .warning
          message := "Foreign source note from /home/secret-source/HOL.thy:1149:1" }]
        queries := #[] } }]
  }
  let fsOnce ← IO.ofExcept (enrichWithRosetta emptyResolve authoredSourceBundle foreignSourceIsabelleDoc.toPart)
  let fsTwice ← IO.ofExcept (enrichWithRosetta emptyResolve authoredSourceBundle fsOnce)
  assertTrue ":::foreign_source replay is idempotent" (toJson fsOnce == toJson fsTwice)
  let fsReqsAfter ← IO.ofExcept (collectRosettaExcerpts fsOnce)
  assertTrue "collectRosettaExcerpts is idempotent on :::foreign_source after replay"
    (fsReqsAfter == #[expectedSourceReq])
  let splicedForeignSourceModel : Informal.RenderModel := {
    localIsabelleModel with
    nodes := localIsabelleModel.nodes.map fun node =>
      if node.label == placedLabel then
        let prepared := Informal.Realizations.Capture.PreparedBlocks.ofBlocks
          foreignSourceIsabelleDoc.toPart.content
        { node with defaultStatement := .authored prepared }
      else node
  }
  let splicedFsExcerpts ← IO.ofExcept
    (collectRosettaExcerpts placedOnlyDoc.toPart (model? := some splicedForeignSourceModel))
  assertTrue "collectRosettaExcerpts finds :::foreign_source inside spliced {blueprint_node}"
    (splicedFsExcerpts == #[expectedSourceReq])
  let (splicedFsPart1, splicedFsModel1) ← IO.ofExcept
    (enrichBlueprintWithRosetta emptyResolve authoredSourceBundle placedOnlyDoc.toPart splicedForeignSourceModel)
  let (splicedFsPart2, splicedFsModel2) ← IO.ofExcept
    (enrichBlueprintWithRosetta emptyResolve authoredSourceBundle splicedFsPart1 splicedFsModel1)
  assertTrue "enrichBlueprintWithRosetta is idempotent for spliced :::foreign_source"
    (toJson splicedFsPart1 == toJson splicedFsPart2 && toJson splicedFsModel1 == toJson splicedFsModel2)
  let fsTmpDir : System.FilePath :=
    s!"/tmp/vbp-foreign-source-unit-{← IO.Process.getPID}-{← IO.monoNanosNow}"
  try
    IO.FS.createDirAll fsTmpDir
    let fsBundlePath := fsTmpDir / "foreign-source-bundle.json"
    IO.FS.writeFile fsBundlePath (toJson authoredSourceBundle).pretty
    let baselineDir := fsTmpDir / "baseline"
    let (baseOut, baseCode) ← IO.FS.withIsolatedStreams <|
      Informal.buildSite
        (.standalone localIsabelleModel)
        foreignSourceIsabelleDoc.toPart
        ["--output", baselineDir.toString, "--with-html-single", "--without-html-multi", "--without-tex"]
        (extensionImpls := by exact extension_impls%)
    assertTrue s!"baseline :::foreign_source render succeeded: {baseOut}" (baseCode == 0)
    let baseHtml ← IO.FS.readFile (baselineDir / "html-single" / "index.html")
    assertTrue "baseline :::foreign_source renders fallback, authored note, and card join"
      (baseHtml.contains "bp_foreign_source_fallback" &&
        baseHtml.contains "bp_foreign_source_body" &&
        baseHtml.contains "bp_part_joined" &&
        baseHtml.contains "HOL.if_True" &&
        baseHtml.contains "Authored note on" &&
        !baseHtml.contains "data-rosetta-location=\"")
    let replayedDir := fsTmpDir / "replayed"
    let (repOut, repCode) ← IO.FS.withIsolatedStreams <|
      Informal.buildSite
        (.standalone localIsabelleModel)
        foreignSourceIsabelleDoc.toPart
        ["--output", replayedDir.toString, "--with-html-single", "--with-html-multi", "--with-tex",
         "--rosetta-bundle", fsBundlePath.toString, "--rosetta-source-dir", "tests"]
        (extensionImpls := by exact extension_impls%)
    assertTrue s!"replayed :::foreign_source render succeeded: {repOut}" (repCode == 0)
    for (name, relPath) in #[("single", "html-single/index.html"), ("multi", "html-multi/index.html")] do
      let html ← IO.FS.readFile (replayedDir / relPath)
      assertTrue s!"replayed {name} HTML renders :::foreign_source excerpt, authored note, and card join"
        (html.contains "data-rosetta-location=\"HOL.thy:1149\"" &&
          html.contains "if_True" &&
          html.contains "HOL.thy:1149:1" &&
          html.contains "bp_foreign_source_body" &&
          html.contains "Authored note on" &&
          html.contains "bp_part_joined" &&
          !html.contains "bp_foreign_source_fallback" &&
          !html.contains "data-rosetta-pending=\"true\"")
      assertTrue s!"replayed {name} HTML leaks no host paths for :::foreign_source"
        (!html.contains "/secret/host" && !html.contains "/home/secret-source")
    let fsTex ← IO.FS.readFile (replayedDir / "tex" / "main.tex")
    assertTrue "replayed :::foreign_source TeX renders excerpt, note, and sanitized diagnostic"
      (fsTex.contains "lemma if\\symbol{95}True" &&
        fsTex.contains "Authored note on" &&
        fsTex.contains "HOL.thy:1149:1" &&
        !fsTex.contains "/secret/host" && !fsTex.contains "/home/secret-source")

    -- 4d. External excerpt text containing literal `\end{verbatim}` and
    -- `\end{LeanVerbatim}` is escaped inside `LeanVerbatim` and compiles cleanly
    -- with `lualatex` when `VBP_RUN_PDF_TESTS=1`.
    let verbatimBreakBundle : Rosetta.Bundle := {
      authoredSourceBundle with
      excerpts := authoredSourceBundle.excerpts.map fun ex =>
        { ex with
          snapshot := { ex.snapshot with
            text := "-- literal \\end{verbatim} and \\end{LeanVerbatim}\nlemma if_True_safe : True := trivial\n" } }
    }
    let texBundlePath := fsTmpDir / "foreign-source-verbatim-bundle.json"
    IO.FS.writeFile texBundlePath (toJson verbatimBreakBundle).pretty
    let texDir := fsTmpDir / "verbatim-tex"
    let runPdf := (← IO.getEnv "VBP_RUN_PDF_TESTS") == some "1"
    let texArgs : List String :=
      ["--output", texDir.toString, "--without-html-single", "--without-html-multi", "--with-tex",
       "--rosetta-bundle", texBundlePath.toString, "--rosetta-source-dir", "tests"] ++
      (if runPdf then ["--pdf"] else [])
    let (texOut, texCode) ← IO.FS.withIsolatedStreams <|
      Informal.buildSite
        (.standalone localIsabelleModel)
        foreignSourceIsabelleDoc.toPart texArgs
        (extensionImpls := by exact extension_impls%)
    assertTrue s!"verbatim-safe :::foreign_source TeX/PDF render succeeded: {texOut}" (texCode == 0)
    let safeTex ← IO.FS.readFile (texDir / "tex" / "main.tex")
    assertTrue "replayed :::foreign_source TeX uses LeanVerbatim and escapes literal end-verbatim tokens"
      (safeTex.contains "\\begin{LeanVerbatim}" &&
        safeTex.contains "if\\symbol{95}True\\symbol{95}safe" &&
        safeTex.contains "\\symbol{92}end\\symbol{123}verbatim\\symbol{125}" &&
        safeTex.contains "\\symbol{92}end\\symbol{123}LeanVerbatim\\symbol{125}" &&
        (safeTex.splitOn "\\begin{LeanVerbatim}").length ==
          (safeTex.splitOn "\\end{LeanVerbatim}").length)
    assertTrue "replayed :::foreign_source TeX contains no raw unescaped \\end{verbatim}"
      (!safeTex.contains "\\end{verbatim}")
    if runPdf then
      assertTrue "LuaLaTeX produced pdf/main.pdf for excerpt containing \\end{verbatim}"
        (← (texDir / "pdf" / "main.pdf").pathExists)

    -- 4e. Inclusive 1-based `(file := ...) (startLine := ...) (endLine := ...)`
    -- compiles to `SourceTarget.fileLines` and analyzes/replays a final line
    -- without a trailing newline while rejecting genuinely out-of-range lines.
    let eofExcerpts ← IO.ofExcept (collectRosettaExcerpts foreignSourceEofDoc.toPart)
    let expectedEofReq : Rosetta.SourceExcerptRequest := {
      key := VersoRosetta.requestKey "lean-eof" "unit-eof-line1"
      context := "lean-eof"
      target := .fileLines "src/eof.lean" 1 1
    }
    assertTrue "collectRosettaExcerpts emits SourceTarget.fileLines for :::foreign_source"
      (eofExcerpts == #[expectedEofReq])
    let eofWs := fsTmpDir / "eof-ws"
    IO.FS.createDirAll (eofWs / "src")
    IO.FS.writeFile (eofWs / "src" / "eof.lean") "def eofNoNewline : Nat := 1"
    let eofProfile ← IO.ofExcept ((← (Rosetta.ProverProfiles.leanProfile "lean-eof" {
      client := { command := "lean", args := #["--server"], root := eofWs.toString, timeoutMs := 60000, closeTimeoutMs := 5000 }
      document? := some "src/eof.lean"
    }).toBaseIO).mapError toString)
    match ← analyzeBlueprintWithRosetta #[eofProfile] foreignSourceEofDoc.toPart
        (srcDirs? := some #["tests"]) (packageSrcDirs? := some #[("VersoBlueprint", "tests")]) with
    | .error err => throw <| IO.userError s!"expected EOF fileLines analysis to succeed, got: {err}"
    | .ok eofBundle =>
      assertTrue s!"EOF fileLines bundle has 1 excerpt (got {eofBundle.excerpts.size})"
        (eofBundle.excerpts.size == 1)
      let some ex := eofBundle.excerpts[0]?
        | throw <| IO.userError "missing EOF fileLines excerpt"
      assertTrue s!"EOF fileLines snapshot preserved exact text without trailing newline (got {repr ex.snapshot.text})"
        (ex.target == .fileLines "src/eof.lean" 1 1 && ex.snapshot.text == "def eofNoNewline : Nat := 1")
      discard <| IO.ofExcept (enrichWithRosetta emptyResolve eofBundle foreignSourceEofDoc.toPart)
    match ← analyzeBlueprintWithRosetta #[eofProfile] foreignSourceEofOutOfRangeDoc.toPart
        (srcDirs? := some #["tests"]) (packageSrcDirs? := some #[("VersoBlueprint", "tests")]) with
    | .ok _ => throw <| IO.userError "expected out-of-range EOF fileLines (1..2 on 1-line file) to fail"
    | .error _ => pure ()
  finally
    try IO.FS.removeDirAll fsTmpDir catch _ => pure ()
  let mismatchSourceBundle : Rosetta.Bundle := {
    authoredSourceBundle with
    excerpts := authoredSourceBundle.excerpts.map fun ex =>
      { ex with key := VersoRosetta.requestKey "isabelle" "unit-source-mismatch" }
  }
  match enrichWithRosetta emptyResolve mismatchSourceBundle mismatchedForeignSourceDoc.toPart with
  | .ok _ => throw <| IO.userError "expected rust :::foreign_source in isabelle bundle to be rejected by enrichWithRosetta"
  | .error err =>
    assertTrue "enrichWithRosetta reports :::foreign_source language mismatch"
      (err.contains "does not match Rosetta analysis languageId 'isabelle'")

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
  match ← analyzeIsabelleBlueprint mismatchedForeignSourceDoc.toPart noSpawnCfg
      (srcDirs? := some #["tests"]) (packageSrcDirs? := some #[("VersoBlueprint", "tests")]) with
  | .ok _ => throw <| IO.userError "expected rust :::foreign_source in isabelle context to be rejected by analyzeIsabelleBlueprint"
  | .error err =>
    assertTrue "analyzeIsabelleBlueprint reports :::foreign_source language mismatch"
      (err.contains "does not match Rosetta profile languageId 'isabelle'")
  match ← analyzeBlueprintWithRosetta noSpawnProfiles mismatchedForeignSourceDoc.toPart
      (srcDirs? := some #["tests"]) (packageSrcDirs? := some #[("VersoBlueprint", "tests")]) with
  | .ok _ => throw <| IO.userError "expected rust :::foreign_source in isabelle context to be rejected by analyzeBlueprintWithRosetta"
  | .error err =>
    assertTrue "analyzeBlueprintWithRosetta reports :::foreign_source language mismatch"
      (err.contains "does not match Rosetta profile languageId 'isabelle'")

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

#eval show Lean.Elab.Term.TermElabM Unit from do
  let localIsabelleModel ← Informal.captureRenderModel none
  let probeLabel := Lean.Name.mkSimple "unit.placed.probe"
  -- Capture the code-only model at the end of the file with the prose source removed
  -- from `unit.placed.probe`; only the unused `initialCount` field differs (6 vs 0)
  -- relative to an earlier mid-file capture.
  let codeOnlyPlacedModel ← Lean.withoutModifyingEnv do
    Lean.modifyEnv fun env =>
      Informal.Environment.informalExt.modifyState env fun st =>
        match st.inventory.get? probeLabel with
        | some node =>
          let sources := node.sources.filter fun s =>
            match s.payload with
            | .prose _ => false
            | _ => true
          { st with inventory := st.inventory.insert probeLabel { node with sources } }
        | none => st
    Informal.captureRenderModel none
  runChecks codeOnlyPlacedModel localIsabelleModel

private partial def collectCustomHovers (infoState : Lean.Elab.InfoState) :
    Lean.Elab.InfoTree → Array (Nat × String) → Array (Nat × String)
  | .context _ t, acc => collectCustomHovers infoState t acc
  | .node info children, acc =>
    let acc := match info with
      | .ofCustomInfo ⟨stx, data⟩ =>
        match data.get? Verso.Hover.CustomHover with
        | some h => acc.push ((stx.getPos?.map (·.byteIdx)).getD 0, h.markedString)
        | none => acc
      | _ => acc
    children.foldl (init := acc) fun acc child => collectCustomHovers infoState child acc
  | .hole id, acc =>
    match infoState.assignment.find? id with
    | some t => collectCustomHovers infoState t acc
    | none =>
      match infoState.lazyAssignment.find? id with
      | some t => collectCustomHovers infoState t.get acc
      | none => acc

private def runLiveForeignCardChecks (baseEnv : Environment) : IO Unit := do
  let elabOpts (opts : Options) (src : String) :
      IO (List (MessageSeverity × Nat × String) × Array (Nat × String) × Environment) := do
    let inputCtx := Lean.Parser.mkInputContext src "<live-foreign-card-unit>"
    let cmdState := { Lean.Elab.Command.mkState baseEnv {} opts with infoState := { enabled := true } }
    let finalState ← Lean.Elab.IO.processCommands inputCtx {} cmdState
    let msgs ← finalState.commandState.messages.toList.mapM fun m =>
      return (m.severity, m.pos.line, ← m.data.toString)
    let infoState := finalState.commandState.infoState
    let hovers := infoState.trees.foldl (init := #[]) fun acc t => collectCustomHovers infoState t acc
    return (msgs, hovers, finalState.commandState.env)

  let serverOpts := Lean.Elab.inServer.set {} true
  let liveServerOpts := VersoRosetta.rosetta.live.set serverOpts true
  let liveBatchOpts := VersoRosetta.rosetta.live.set {} true

  let tmpDir : System.FilePath :=
    s!"/tmp/vbp-live-foreign-card-unit-{← IO.Process.getPID}-{← IO.monoNanosNow}"
  let stubExe := tmpDir / "stub-prover.sh"
  let markerFile := tmpDir / "launched"
  try
    IO.FS.createDirAll tmpDir
    let guardCmd : String :=
      if System.Platform.isWindows then "/nonexistent/rosetta-should-not-launch"
      else stubExe.toString
    unless System.Platform.isWindows do
      IO.FS.writeFile stubExe s!"#!/bin/sh\necho launched > \"{markerFile}\"\nexit 1\n"
      IO.setAccessRights stubExe { user := { read := true, write := true, execution := true } }

    -- 10a. Batch builds (`Elab.inServer = false`) and default `rosetta.live = false`
    -- stay completely inert on Blueprint foreign code cards.
    let inertSrc := String.intercalate "\n" [
      "open Verso Verso.Doc Verso.Genre.Manual Informal VersoRosetta",
      "set_option doc.verso true",
      "set_option verso.blueprint.project \"LiveCardInert\"",
      s!"run_cmd VersoRosetta.registerLiveProfile \"live-inert\" (Rosetta.ProverProfiles.leanProfile · \{ client := \{ command := \"{guardCmd}\", args := #[\"--server\"], root := \"{tmpDir}\" } })",
      "#docs (Genre.Manual) liveInertDoc \"Live Inert\" :=",
      ":::::::",
      ":::definition \"unit.live.inert\"",
      "Node.",
      ":::",
      "```foreign \"unit.live.inert\" (language := \"lean4\") (context := \"live-inert\")",
      "def x : Nat := 1",
      "```",
      ":::::::",
      ""
    ]
    for opts in #[serverOpts, liveBatchOpts] do
      let (msgs, _, envAfter) ← elabOpts opts inertSrc
      assertTrue s!"inert live mode emits no messages (got {repr msgs})" msgs.isEmpty
      assertTrue "inert live mode records no semantic tokens"
        (VersoRosetta.Internal.editorSemanticTokens envAfter).isEmpty
    assertTrue "inert live mode never launched stub executable" (!(← markerFile.pathExists))

    -- 10b. Mismatched declared language (`rust` card targeting a `lean4` profile)
    -- is rejected by `checkProfile?` BEFORE launching any prover.
    let mismatchSrc := String.intercalate "\n" [
      "open Verso Verso.Doc Verso.Genre.Manual Informal VersoRosetta",
      "set_option doc.verso true",
      "set_option verso.blueprint.project \"LiveCardMismatch\"",
      s!"run_cmd VersoRosetta.registerLiveProfile \"live-mismatch\" (Rosetta.ProverProfiles.leanProfile · \{ client := \{ command := \"{guardCmd}\", args := #[\"--server\"], root := \"{tmpDir}\" } })",
      "#docs (Genre.Manual) liveMismatchDoc \"Live Mismatch\" :=",
      ":::::::",
      ":::definition \"unit.live.mismatch\"",
      "Node.",
      ":::",
      "```rust \"unit.live.mismatch\" (context := \"live-mismatch\")",
      "pub fn wrong(n: u64) -> u64 { n }",
      "```",
      ":::::::",
      ""
    ]
    let (mismatchMsgs, _, mismatchEnv) ← elabOpts liveServerOpts mismatchSrc
    assertTrue s!"mismatched live card logs language mismatch warning (got {repr mismatchMsgs})"
      (mismatchMsgs.any fun (sev, _, t) =>
        sev == .warning &&
        t.contains "[rosetta:live-mismatch]" &&
        t.contains "does not match Rosetta profile languageId 'lean4'")
    assertTrue "mismatched live card never launched stub executable" (!(← markerFile.pathExists))
    assertTrue "mismatched live card recorded no semantic tokens"
      (VersoRosetta.Internal.editorSemanticTokens mismatchEnv).isEmpty

    -- 10c. A duplicate foreign code card rejected by `Environment.contribute`
    -- never triggers live projection or spawns a prover.
    let dupSrc := String.intercalate "\n" [
      "open Verso Verso.Doc Verso.Genre.Manual Informal VersoRosetta",
      "set_option doc.verso true",
      "set_option verso.blueprint.project \"LiveCardDup\"",
      s!"run_cmd VersoRosetta.registerLiveProfile \"live-dup\" (Rosetta.ProverProfiles.leanProfile · \{ client := \{ command := \"{guardCmd}\", args := #[\"--server\"], root := \"{tmpDir}\" } })",
      "#docs (Genre.Manual) liveDupDoc \"Live Dup\" :=",
      ":::::::",
      ":::definition \"unit.live.dup\"",
      "Node.",
      ":::",
      "```foreign \"unit.live.dup\" (language := \"lean4\")",
      "def first : Nat := 1",
      "```",
      "```foreign \"unit.live.dup\" (language := \"lean4\") (context := \"live-dup\")",
      "def second : Nat := 2",
      "```",
      ":::::::",
      ""
    ]
    let (dupMsgs, _, dupEnv) ← elabOpts liveServerOpts dupSrc
    assertTrue s!"duplicate rejected card reports duplicate-source error (got {repr dupMsgs})"
      (dupMsgs.any fun (sev, _, t) => sev == .error && t.contains "duplicate-source")
    assertTrue s!"duplicate rejected card emits no Rosetta live warning (got {repr dupMsgs})"
      (!dupMsgs.any fun (_, _, t) => t.contains "[rosetta:live-dup]")
    assertTrue "duplicate rejected card never launched stub executable" (!(← markerFile.pathExists))
    assertTrue "duplicate rejected card recorded no semantic tokens"
      (VersoRosetta.Internal.editorSemanticTokens dupEnv).isEmpty

    -- 10d. End-to-end live projection of diagnostics, hovers, and semantic tokens
    -- onto Blueprint foreign code cards via `lean --server` (`languageId = "lean4"`).
    let liveSrc := String.intercalate "\n" [
      "open Verso Verso.Doc Verso.Genre.Manual Informal VersoRosetta",
      "set_option doc.verso true",
      "set_option verso.blueprint.project \"LiveCardE2E\"",
      s!"run_cmd VersoRosetta.registerLiveProfile \"live-lean4-card\" (Rosetta.ProverProfiles.leanProfile · \{ client := \{ command := \"lean\", args := #[\"--server\"], root := \"{tmpDir}\", timeoutMs := 60000, closeTimeoutMs := 5000 }, document? := some \"_LiveForeignCard.lean\" })",
      "#docs (Genre.Manual) liveE2EDoc \"Live Foreign Card E2E\" :=",
      ":::::::",
      ":::definition \"unit.live.step\"",
      "Live Blueprint foreign card exercising diagnostics, hovers, and semantic tokens.",
      ":::",
      "```foreign \"unit.live.step\" (language := \"lean4\") (role := \"statement\") (context := \"live-lean4-card\") (key := \"card-def\")",
      "def liveStep (n : Nat) : Nat := n + 1",
      "```",
      "Reference to {lspRef \"card-ref\" (context := \"live-lean4-card\")}[`liveStep`].",
      "```foreign \"unit.live.step\" (language := \"lean4\") (role := \"proof\") (context := \"live-lean4-card\") (key := \"card-bad\")",
      "def liveBroken : Nat := \"oops\"",
      "```",
      ":::::::",
      ""
    ]
    try
      let (liveMsgs, liveHovers, liveEnv) ← elabOpts liveServerOpts liveSrc
      let fileMap := Lean.FileMap.ofString liveSrc
      assertTrue s!"live foreign card projects exact-line type error diagnostic (got {repr liveMsgs})"
        (liveMsgs.any fun (sev, line, t) =>
          sev == .error && line == 15 &&
          t.contains "[rosetta:live-lean4-card]" && t.contains "Type mismatch")
      assertTrue s!"lspRef projects CustomHover (got {repr (liveHovers.map (·.2))})"
        (liveHovers.any fun (_, md) => md.contains "liveStep (n : Nat) : Nat")
      let semToks := VersoRosetta.Internal.editorSemanticTokens liveEnv
      let cardLineToks := semToks.filter fun tok =>
        (fileMap.toPosition tok.range.start).line == 11
      assertTrue s!"foreign card itself projects semantic tokens on line 11 (got {cardLineToks.size} of {semToks.size})"
        (!cardLineToks.isEmpty)
      let merged := VersoRosetta.Internal.addRosettaSemanticTokens fileMap none liveEnv { data := #[] }
      assertTrue s!"addRosettaSemanticTokens encodes live foreign card tokens (data size {merged.data.size})"
        (merged.data.size ≥ 5)
    finally
      let closeRep? ← VersoRosetta.closeLiveSession "live-lean4-card"
      assertTrue s!"live foreign card session closed cleanly (got {repr closeRep?})"
        (closeRep?.any (·.complete))

    -- 10e. A nested foreign card with a live type error inside `::::theorem`
    -- must NOT roll back the enclosing theorem or card from Blueprint inventory,
    -- while still projecting its live error diagnostic at the exact authored line.
    let nestedErrSrc := String.intercalate "\n" [
      "open Verso Verso.Doc Verso.Genre.Manual Informal VersoRosetta",
      "set_option doc.verso true",
      "set_option verso.blueprint.project \"LiveCardNestedErr\"",
      s!"run_cmd VersoRosetta.registerLiveProfile \"live-nested-err\" (Rosetta.ProverProfiles.leanProfile · \{ client := \{ command := \"lean\", args := #[\"--server\"], root := \"{tmpDir}\", timeoutMs := 60000, closeTimeoutMs := 5000 }, document? := some \"_LiveNestedErr.lean\" })",
      "#docs (Genre.Manual) liveNestedErrDoc \"Live Nested Error\" :=",
      ":::::::",
      "::::theorem \"unit.live.nested.err\"",
      "Enclosing theorem whose nested foreign card has a live type error.",
      "```foreign \"unit.live.nested.err\" (language := \"lean4\") (context := \"live-nested-err\") (key := \"nested-bad\")",
      "def nestedBad : Nat := \"oops\"",
      "```",
      "::::",
      ":::::::",
      ""
    ]
    try
      let (nestedMsgs, _, nestedEnv) ← elabOpts liveServerOpts nestedErrSrc
      assertTrue s!"nested live error card projects exact-line diagnostic (got {repr nestedMsgs})"
        (nestedMsgs.any fun (sev, line, t) =>
          sev == .error && line == 10 &&
          t.contains "[rosetta:live-nested-err]" && t.contains "Type mismatch")
      let nestedLabel := Informal.LabelNameParsing.parse "unit.live.nested.err"
      let nestedInv := Informal.Environment.informalExt.getState nestedEnv |>.inventory
      let some nestedNode := nestedInv.get? nestedLabel
        | throw <| IO.userError "enclosing theorem was rolled back by nested foreign card live error"
      assertTrue "nested foreign card realization survived alongside enclosing theorem"
        (nestedNode.sources.any (·.destination.realization.format == `lean4))
    finally
      let closeRep? ← VersoRosetta.closeLiveSession "live-nested-err"
      assertTrue s!"nested live error session closed cleanly (got {repr closeRep?})"
        (closeRep?.any (·.complete))

    -- 10f. When an enclosing `::::theorem` rolls back (due to a subsequent
    -- duplicate card), Rosetta must NOT retain the earlier nested card's key,
    -- so a later valid card reusing that key with different text succeeds cleanly.
    let rollbackReuseSrc := String.intercalate "\n" [
      "open Verso Verso.Doc Verso.Genre.Manual Informal VersoRosetta",
      "set_option doc.verso true",
      "set_option verso.blueprint.project \"LiveCardRollbackReuse\"",
      s!"run_cmd VersoRosetta.registerLiveProfile \"live-rollback\" (Rosetta.ProverProfiles.leanProfile · \{ client := \{ command := \"lean\", args := #[\"--server\"], root := \"{tmpDir}\", timeoutMs := 60000, closeTimeoutMs := 5000 }, document? := some \"_LiveRollback.lean\" })",
      "#docs (Genre.Manual) liveRollbackDoc \"Live Rollback Reuse\" :=",
      ":::::::",
      "::::theorem \"unit.live.rollback\"",
      "Enclosing theorem that rolls back due to duplicate foreign card.",
      "```foreign \"unit.live.rollback\" (language := \"lean4\") (context := \"live-rollback\") (key := \"reusable-key\")",
      "def rolledBackFirst : Nat := 1",
      "```",
      "```foreign \"unit.live.rollback\" (language := \"lean4\") (context := \"live-rollback\") (key := \"dup-key\")",
      "def rolledBackDup : Nat := 2",
      "```",
      "::::",
      ":::theorem \"unit.live.replacement\"",
      "Valid replacement theorem reusing the rolled-back card's Rosetta key.",
      ":::",
      "```foreign \"unit.live.replacement\" (language := \"lean4\") (context := \"live-rollback\") (key := \"reusable-key\")",
      "def replacementCard (k : Nat) : Nat := k + 1",
      "```",
      ":::::::",
      ""
    ]
    try
      let (rbMsgs, _, rbEnv) ← elabOpts liveServerOpts rollbackReuseSrc
      assertTrue s!"rolled-back theorem reported duplicate-source error (got {repr rbMsgs})"
        (rbMsgs.any fun (sev, _, t) => sev == .error && t.contains "duplicate-source")
      assertTrue s!"reusing rolled-back key emitted no conflicting request identity warning (got {repr rbMsgs})"
        (!rbMsgs.any fun (_, _, t) => t.contains "conflicting request identity")
      let rbFileMap := Lean.FileMap.ofString rollbackReuseSrc
      let replacementToks := (VersoRosetta.Internal.editorSemanticTokens rbEnv).filter fun tok =>
        (rbFileMap.toPosition tok.range.start).line == 20
      assertTrue s!"replacement card projected semantic tokens on line 20 after rollback (got {replacementToks.size})"
        (!replacementToks.isEmpty)
    finally
      let closeRep? ← VersoRosetta.closeLiveSession "live-rollback"
      assertTrue s!"rollback reuse session closed cleanly (got {repr closeRep?})"
        (closeRep?.any (·.complete))

    -- 10g. Re-registering a live context with a different language profile
    -- isolates the accumulated prefix so earlier requests from the old language
    -- never leak into the new language's session or validator.
    let langSwitchSrc := String.intercalate "\n" [
      "open Verso Verso.Doc Verso.Genre.Manual Informal VersoRosetta",
      "set_option doc.verso true",
      "set_option verso.blueprint.project \"LiveCardLangSwitch\"",
      s!"run_cmd VersoRosetta.registerLiveProfile \"live-switch\" (fun key => pure \{ key, languageId := \"rust\", client := \{ command := \"{guardCmd}\", root := \"{tmpDir}\" }, overlay := Rosetta.AnalysisOverlay.static \"src/lib.rs\", collectDiagnostics := fun _ _ => pure \{ coverage := \"stub\", completion := .null, diagnostics := #[] } })",
      "#docs (Genre.Manual) liveSwitchFirst \"First Profile\" :=",
      ":::::::",
      ":::definition \"unit.live.switch.rust\"",
      "Rust card before profile re-registration (fails startup cleanly, records prefix if allowed).",
      ":::",
      "```rust \"unit.live.switch.rust\" (context := \"live-switch\") (key := \"switch-rust\")",
      "pub fn rust_only(n: u64) -> u64 { n + 1 }",
      "```",
      ":::::::",
      s!"run_cmd VersoRosetta.registerLiveProfile \"live-switch\" (Rosetta.ProverProfiles.leanProfile · \{ client := \{ command := \"lean\", args := #[\"--server\"], root := \"{tmpDir}\", timeoutMs := 60000, closeTimeoutMs := 5000 }, document? := some \"_LiveSwitch.lean\" })",
      "#docs (Genre.Manual) liveSwitchSecond \"Second Profile\" :=",
      ":::::::",
      ":::definition \"unit.live.switch.lean\"",
      "Lean card after switching context to lean4 must not receive the earlier Rust card.",
      ":::",
      "```foreign \"unit.live.switch.lean\" (language := \"lean4\") (context := \"live-switch\") (key := \"switch-lean\")",
      "def switchedOk (n : Nat) : Nat := n + 1",
      "```",
      ":::::::",
      ""
    ]
    try
      let (swMsgs, _, swEnv) ← elabOpts liveServerOpts langSwitchSrc
      assertTrue s!"switching profile to lean4 produced no Lean syntax errors from earlier Rust card (got {repr swMsgs})"
        (!swMsgs.any fun (sev, _, _) => sev == .error)
      let swFileMap := Lean.FileMap.ofString langSwitchSrc
      let swToks := (VersoRosetta.Internal.editorSemanticTokens swEnv).filter fun tok =>
        (swFileMap.toPosition tok.range.start).line == 21
      assertTrue s!"switched lean4 card projected semantic tokens on line 21 (got {swToks.size})"
        (!swToks.isEmpty)
    finally
      let closeRep? ← VersoRosetta.closeLiveSession "live-switch"
      assertTrue s!"lang-switch session closed cleanly (got {repr closeRep?})"
        (closeRep?.any (·.complete))

    -- 10h. Mixed live requests inside one `::::theorem` (Blueprint foreign card
    -- followed by `{lspRef}` and dependent `lspCode`) preserve exact authored
    -- document order through `VersoRosetta.withDeferredLiveProjections`.
    let mixedOrderSrc := String.intercalate "\n" [
      "open Verso Verso.Doc Verso.Genre.Manual Informal VersoRosetta",
      "set_option doc.verso true",
      "set_option verso.blueprint.project \"LiveCardMixedOrder\"",
      s!"run_cmd VersoRosetta.registerLiveProfile \"live-mixed\" (Rosetta.ProverProfiles.leanProfile · \{ client := \{ command := \"lean\", args := #[\"--server\"], root := \"{tmpDir}\", timeoutMs := 60000, closeTimeoutMs := 5000 }, document? := some \"_LiveMixed.lean\" })",
      "#docs (Genre.Manual) liveMixedDoc \"Live Mixed Directive\" :=",
      ":::::::",
      "::::theorem \"unit.live.mixed.top\"",
      "```foreign \"unit.live.mixed.inner\" (language := \"lean4\") (context := \"live-mixed\") (key := \"mixed-decl\")",
      "def nestedLiveStep (n : Nat) : Nat := n + 1",
      "```",
      "Reference {lspRef \"mixed-ref\" (context := \"live-mixed\")}[`nestedLiveStep`].",
      "```lspCode \"mixed-use\" (context := \"live-mixed\")",
      "theorem nestedLiveUse : nestedLiveStep 2 = 3 := rfl",
      "```",
      "::::",
      ":::::::",
      ""
    ]
    try
      let (mixMsgs, mixHovers, mixEnv) ← elabOpts liveServerOpts mixedOrderSrc
      assertTrue s!"mixed directive produced no errors or warnings (got {repr mixMsgs})"
        mixMsgs.isEmpty
      let mixInv := Informal.Environment.informalExt.getState mixEnv |>.inventory
      assertTrue "mixed directive preserved enclosing theorem in Blueprint inventory"
        (mixInv.get? (Informal.LabelNameParsing.parse "unit.live.mixed.top") |>.isSome)
      assertTrue "mixed directive preserved nested foreign card in Blueprint inventory"
        (mixInv.get? (Informal.LabelNameParsing.parse "unit.live.mixed.inner") |>.isSome)
      assertTrue s!"mixed directive projected lspRef hover for nestedLiveStep (got {repr (mixHovers.map (·.2))})"
        (mixHovers.any fun (_, md) => md.contains "nestedLiveStep (n : Nat) : Nat")
      let mixFileMap := Lean.FileMap.ofString mixedOrderSrc
      let mixToks := VersoRosetta.Internal.editorSemanticTokens mixEnv
      assertTrue "mixed directive projected semantic tokens on nested foreign card (line 9)"
        (mixToks.any fun tok => (mixFileMap.toPosition tok.range.start).line == 9)
      assertTrue "mixed directive projected semantic tokens on dependent lspCode (line 13)"
        (mixToks.any fun tok => (mixFileMap.toPosition tok.range.start).line == 13)
    finally
      let closeRep? ← VersoRosetta.closeLiveSession "live-mixed"
      assertTrue s!"mixed directive session closed cleanly (got {repr closeRep?})"
        (closeRep?.any (·.complete))

    -- 10i. Rolling back a mixed directive (foreign card + `{lspRef}` + duplicate
    -- card) discards ALL queued live keys (`decl` and `ref`) so a later valid
    -- replacement reusing both keys succeeds without conflicting request identity.
    let mixedRollbackSrc := String.intercalate "\n" [
      "open Verso Verso.Doc Verso.Genre.Manual Informal VersoRosetta",
      "set_option doc.verso true",
      "set_option verso.blueprint.project \"LiveCardMixedRollback\"",
      s!"run_cmd VersoRosetta.registerLiveProfile \"live-mixed-rb\" (Rosetta.ProverProfiles.leanProfile · \{ client := \{ command := \"lean\", args := #[\"--server\"], root := \"{tmpDir}\", timeoutMs := 60000, closeTimeoutMs := 5000 }, document? := some \"_LiveMixedRb.lean\" })",
      "#docs (Genre.Manual) liveMixedRollbackDoc \"Live Mixed Rollback\" :=",
      ":::::::",
      "::::theorem \"unit.live.mixed.rb\"",
      "```foreign \"unit.live.mixed.rb\" (language := \"lean4\") (context := \"live-mixed-rb\") (key := \"mixed-rb-decl\")",
      "def rolledBackMixed (n : Nat) : Nat := n + 1",
      "```",
      "Ref {lspRef \"mixed-rb-ref\" (context := \"live-mixed-rb\")}[`rolledBackMixed`].",
      "```foreign \"unit.live.mixed.rb\" (language := \"lean4\") (context := \"live-mixed-rb\") (key := \"mixed-rb-dup\")",
      "def rolledBackDup : Nat := 0",
      "```",
      "::::",
      "::::theorem \"unit.live.mixed.replacement\"",
      "```foreign \"unit.live.mixed.replacement\" (language := \"lean4\") (context := \"live-mixed-rb\") (key := \"mixed-rb-decl\")",
      "def freshMixed (m : Nat) : Nat := m + 2",
      "```",
      "Ref {lspRef \"mixed-rb-ref\" (context := \"live-mixed-rb\")}[`freshMixed`].",
      "::::",
      ":::::::",
      ""
    ]
    try
      let (mrbMsgs, mrbHovers, mrbEnv) ← elabOpts liveServerOpts mixedRollbackSrc
      assertTrue s!"mixed rollback reported duplicate-source error (got {repr mrbMsgs})"
        (mrbMsgs.any fun (sev, _, t) => sev == .error && t.contains "duplicate-source")
      assertTrue s!"mixed rollback emitted no conflicting request identity warning (got {repr mrbMsgs})"
        (!mrbMsgs.any fun (_, _, t) => t.contains "conflicting request identity")
      assertTrue s!"replacement lspRef projected hover for freshMixed (got {repr (mrbHovers.map (·.2))})"
        (mrbHovers.any fun (_, md) => md.contains "freshMixed (m : Nat) : Nat")
      let mrbFileMap := Lean.FileMap.ofString mixedRollbackSrc
      assertTrue "replacement foreign card projected semantic tokens on line 18"
        ((VersoRosetta.Internal.editorSemanticTokens mrbEnv).any fun tok =>
          (mrbFileMap.toPosition tok.range.start).line == 18)
    finally
      let closeRep? ← VersoRosetta.closeLiveSession "live-mixed-rb"
      assertTrue s!"mixed rollback session closed cleanly (got {repr closeRep?})"
        (closeRep?.any (·.complete))

    -- 10j. Rejected `:::foreign_source` directive bodies roll back BOTH outer
    -- and inner Blueprint registrations AND discard buffered live Rosetta keys
    -- so retrying the corrected directive and inner card succeeds cleanly;
    -- likewise, a duplicate outer `:::foreign_source` discards nested live
    -- projections without launching a prover.
    let fsRollbackSrc := String.intercalate "\n" [
      "open Verso Verso.Doc Verso.Genre.Manual Informal VersoRosetta",
      "set_option doc.verso true",
      "set_option verso.blueprint.project \"LiveForeignSourceRollback\"",
      s!"run_cmd VersoRosetta.registerLiveProfile \"live-fs-rb\" (Rosetta.ProverProfiles.leanProfile · \{ client := \{ command := \"lean\", args := #[\"--server\"], root := \"{tmpDir}\", timeoutMs := 60000, closeTimeoutMs := 5000 }, document? := some \"_LiveFsRb.lean\" })",
      "#docs (Genre.Manual) liveFsRollbackDoc \"Live Foreign Source Rollback\" :=",
      ":::::::",
      "::::foreign_source \"unit.live.fs.rb\" (language := \"isabelle\") (origin := \"isa_rb\") (definition := \"HOL.if_True\")",
      "```foreign \"unit.live.fs.rb.inner\" (language := \"lean4\") (context := \"live-fs-rb\") (key := \"fs-rb-key\")",
      "def rolledBackFsInner (n : Nat) : Nat := n + 1",
      "```",
      ":::foreign_source \"unit.live.fs.bad\" (language := \"isabelle\")",
      ":::",
      "::::",
      "::::foreign_source \"unit.live.fs.rb\" (language := \"isabelle\") (origin := \"isa_rb\") (definition := \"HOL.if_True\")",
      "```foreign \"unit.live.fs.rb.inner\" (language := \"lean4\") (context := \"live-fs-rb\") (key := \"fs-rb-key\")",
      "def retriedFsInner (k : Nat) : Nat := k + 2",
      "```",
      "::::",
      ":::::::",
      ""
    ]
    try
      let (fsRbMsgs, _, fsRbEnv) ← elabOpts liveServerOpts fsRollbackSrc
      assertTrue s!"rejected foreign_source body reported selector error (got {repr fsRbMsgs})"
        (fsRbMsgs.any fun (sev, _, t) =>
          sev == .error && t.contains "Foreign source directive requires one of")
      assertTrue s!"retrying foreign_source after rejected body emitted no duplicate-source error (got {repr fsRbMsgs})"
        (!fsRbMsgs.any fun (_, _, t) => t.contains "duplicate-source")
      assertTrue s!"retrying inner live key after rejected foreign_source emitted no conflicting request identity warning (got {repr fsRbMsgs})"
        (!fsRbMsgs.any fun (_, _, t) => t.contains "conflicting request identity")
      let fsRbInv := Informal.Environment.informalExt.getState fsRbEnv |>.inventory
      assertTrue "retried outer foreign_source registered in Blueprint inventory"
        (fsRbInv.get? (Informal.LabelNameParsing.parse "unit.live.fs.rb") |>.isSome)
      assertTrue "retried inner foreign card registered in Blueprint inventory"
        (fsRbInv.get? (Informal.LabelNameParsing.parse "unit.live.fs.rb.inner") |>.isSome)
      let fsRbFileMap := Lean.FileMap.ofString fsRollbackSrc
      assertTrue "retried inner foreign card projected semantic tokens on line 16"
        ((VersoRosetta.Internal.editorSemanticTokens fsRbEnv).any fun tok =>
          (fsRbFileMap.toPosition tok.range.start).line == 16)
    finally
      let closeRep? ← VersoRosetta.closeLiveSession "live-fs-rb"
      assertTrue s!"foreign_source rollback session closed cleanly (got {repr closeRep?})"
        (closeRep?.any (·.complete))

    if ← markerFile.pathExists then IO.FS.removeFile markerFile
    let fsDupGuardSrc := String.intercalate "\n" [
      "open Verso Verso.Doc Verso.Genre.Manual Informal VersoRosetta",
      "set_option doc.verso true",
      "set_option verso.blueprint.project \"LiveForeignSourceDupGuard\"",
      s!"run_cmd VersoRosetta.registerLiveProfile \"live-fs-guard\" (fun key => pure \{ key, languageId := \"rust\", client := \{ command := \"{guardCmd}\", root := \"{tmpDir}\" }, overlay := Rosetta.AnalysisOverlay.static \"src/lib.rs\", collectDiagnostics := fun _ _ => pure \{ coverage := \"stub\", completion := .null, diagnostics := #[] } })",
      "#docs (Genre.Manual) liveFsDupGuardDoc \"Duplicate Foreign Source Does Not Launch Nested Prover\" :=",
      ":::::::",
      ":::foreign_source \"unit.live.fs.dup\" (language := \"isabelle\") (origin := \"isa_dup\") (definition := \"HOL.if_True\")",
      ":::",
      "::::foreign_source \"unit.live.fs.dup\" (language := \"isabelle\") (origin := \"isa_dup\") (definition := \"HOL.if_True\")",
      "```rust \"unit.live.fs.dup.inner\" (context := \"live-fs-guard\") (key := \"never-launched\")",
      "pub fn never_launched(x: u64) -> u64 { x }",
      "```",
      "::::",
      ":::::::",
      ""
    ]
    let (dupFsMsgs, _, dupFsEnv) ← elabOpts liveServerOpts fsDupGuardSrc
    assertTrue s!"duplicate outer foreign_source reported duplicate-source (got {repr dupFsMsgs})"
      (dupFsMsgs.any fun (sev, _, t) => sev == .error && t.contains "duplicate-source")
    assertTrue "duplicate outer foreign_source rolled back inner Rust card registration"
      ((Informal.Environment.informalExt.getState dupFsEnv |>.inventory).get?
        (Informal.LabelNameParsing.parse "unit.live.fs.dup.inner") |>.isNone)
    assertTrue "duplicate outer foreign_source never launched nested live prover"
      (!(← markerFile.pathExists))
  finally
    try IO.FS.removeDirAll tmpDir catch _ => pure ()

run_cmd do
  runLiveForeignCardChecks (← getEnv)

end VersoBlueprintTests.BlueprintIsabelleRosetta
