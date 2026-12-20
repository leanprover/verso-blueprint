/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.PreviewManifest
import VersoBlueprintTests.Blueprint.Support
import VersoBlueprintTests.BlueprintExternalDocstring.Owner

namespace Verso.VersoBlueprintTests.BlueprintMainWrapper

open Verso Genre Manual Informal
open Verso.VersoBlueprintTests.Blueprint.Support

#docs (Manual) pdfSmokeDoc "PDF Smoke" :=
:::::::
This tiny document exercises PDF engine invocation.

:::theorem "pdf.adopted" (lean := "ExternalDocstringFixture.selected") (leanDocstring := "ExternalDocstringFixture.selected")
:::
:::::::

#docs (Manual) highlightedStartupPatchDoc "Highlighted Startup Patch" :=
:::::::
This tiny document exercises highlighted-code startup asset normalization.
:::::::

/-- info: true -/
#guard_msgs in
#eval
  let cfg : RenderConfig := {}
  let cfg := Informal.PreviewManifest.withBlueprintAssets cfg
  let jsFiles := cfg.toHtmlConfig.toHtmlAssets.extraJsFiles.toArray.map (·.filename)
  let cssFiles := cfg.toHtmlConfig.toHtmlAssets.extraCssFiles.toArray.map (·.filename)
  jsFiles.contains "popper.min.js" &&
    jsFiles.contains "tippy-bundle.umd.min.js" &&
    cssFiles.contains "tippy-border.css"

/-- info: true -/
#guard_msgs in
#eval
  let customJs : JS := "console.log('custom');"
  let cfg : RenderConfig := {
    toHtmlConfig := {
      extraJs := [customJs]
    }
  }
  let cfg := Informal.PreviewManifest.withBlueprintAssets cfg
  cfg.toHtmlConfig.extraJs.toArray.any (·.js.contains "custom")

/-- info: true -/
#guard_msgs in
#eval
  let cfg : RenderConfig := {}
  let cfg := Informal.PreviewManifest.withBlueprintAssets cfg
  cfg.toHtmlConfig.extraHead.any fun html =>
    let source := html.render
    hasSubstr source "type=\"module\"" &&
      hasSubstr source "-verso-data/blueprint-page-runtime.mjs"

/-- info: true -/
#guard_msgs in
#eval
  let cfg : RenderConfig := {}
  let cfg := Informal.PreviewManifest.withBlueprintAssets cfg
  let cfg := Informal.PreviewManifest.withBlueprintAssets cfg
  (cfg.toHtmlConfig.extraHead.filter fun html =>
    hasSubstr html.render "-verso-data/blueprint-page-runtime.mjs").size == 1

/-- info: true -/
#guard_msgs in
#eval
  let cfg : RenderConfig := {}
  let cfg := Informal.PreviewManifest.withBlueprintAssets cfg
  cfg.toHtmlConfig.toHtmlAssets.extraCss.toArray.any fun css =>
    hasSubstr css.css ".bp_build_metadata"

/-- info: true -/
#guard_msgs in
#eval
  let cfg : RenderConfig := {}
  let cfg := Informal.PreviewManifest.withBlueprintAssets cfg
  cfg.toHtmlConfig.contentSecurityPolicy.allowWebAssemblyCompilation

/-- info: true -/
#guard_msgs in
#eval
  let metadata : Informal.PreviewManifest.BuildMetadata := {
    compiledAt := "2026-05-05T00:00:00Z"
    commit := "abc123"
    subject := "escape <tag> & message"
    projectRepositoryUrl := some "https://github.com/example/project"
    projectCommitUrl := some "https://github.com/example/project/commit/abc123full"
    leanToolchain := "leanprover/lean4:v4.30.0"
    blueprintVersion := "def456"
    blueprintRepositoryUrl := some "https://github.com/leanprover/verso-blueprint"
    blueprintCommitUrl := some "https://github.com/leanprover/verso-blueprint/commit/def456full"
    mathlibVersion := some "v4.30.0@789abc"
    mathlibRepositoryUrl := some "https://github.com/leanprover-community/mathlib4"
    mathlibCommitUrl := some "https://github.com/leanprover-community/mathlib4/commit/789abcfull"
    upstreamBlueprint := some {
      commit := "up987"
      subject := "upstream <msg> & more"
      repositoryUrl := some "https://github.com/example/upstream"
      commitUrl := some "https://github.com/example/upstream/commit/up987full"
    }
  }
  let input := "<html><body><div class=\"titlepage\"><h1>Example</h1><div class=\"authors\"></div></div></body></html>"
  let metadataHtml := Informal.PreviewManifest.buildMetadataHtmlString metadata
  match Informal.PreviewManifest.insertBuildMetadataHtml? input metadataHtml with
  | some out =>
      hasSubstr out "class=\"bp_build_metadata\"" &&
        hasSubstr out "2026-05-05T00:00:00Z" &&
        hasSubstr out "abc123" &&
        hasSubstr out "https://github.com/example/project" &&
        hasSubstr out "https://github.com/example/project/commit/abc123full" &&
        hasSubstr out "escape &lt;tag&gt; &amp; message" &&
        hasSubstr out "leanprover/lean4:v4.30.0" &&
        hasSubstr out "def456" &&
        hasSubstr out "https://github.com/leanprover/verso-blueprint/commit/def456full" &&
        hasSubstr out "up987" &&
        hasSubstr out "https://github.com/example/upstream" &&
        hasSubstr out "https://github.com/example/upstream/commit/up987full" &&
        hasSubstr out "upstream &lt;msg&gt; &amp; more" &&
        hasSubstr out "v4.30.0@789abc" &&
        hasSubstr out "https://github.com/leanprover-community/mathlib4/commit/789abcfull" &&
        appearsBefore out "<h1>Example</h1>" "class=\"bp_build_metadata\"" &&
        appearsBefore out "class=\"bp_build_metadata\"" "class=\"authors\""
  | none => false

private partial def freshBlueprintMainWrapperRoot (testName : String) : IO System.FilePath := do
  let suffix ← IO.rand 0 1000000000000
  let cwd ← IO.currentDir
  let root :=
    cwd / ".lake" / "build" / "tmp" /
      testName / toString suffix
  if ← root.pathExists then
    freshBlueprintMainWrapperRoot testName
  else
    pure root

private def freshPdfSmokeRoot : IO System.FilePath :=
  freshBlueprintMainWrapperRoot "verso-blueprint-pdf-smoke-test"

/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    let root ← freshBlueprintMainWrapperRoot "verso-blueprint-highlighted-startup-patch-test"
    let outDir := root / "site"
    -- Verify upstream Verso's `highlightingJs` keeps null-safe tactic-state guards
    -- without downstream asset patching (UPC-0009, fixed upstream in Verso v4.37.0-rc1).
    let upstreamHighlightingJs : JS := Verso.Code.highlightingJs
    let config : RenderConfig := Informal.PreviewManifest.withBlueprintAssets {
      toHtmlConfig := {
        extraJs := [upstreamHighlightingJs]
      }
    }
    let code ←
      Informal.PreviewManifest.blueprintMain
        highlightedStartupPatchDoc.toPart
        (extensionImpls := by exact extension_impls%)
        (options := [
          "--output", outDir.toString,
          "--without-html-single"
        ])
        (config := config)
    let html ← IO.FS.readFile (outDir / "html-multi" / "index.html")
    pure <|
      code == 0 &&
        hasSubstr html "if (toggle && toggle.checked)" &&
        hasSubstr html "tgt.querySelector(\":scope > .tactic-state\")?.cloneNode(true)" &&
        hasSubstr html "if (state instanceof HTMLElement)" &&
        !hasSubstr html "const state = tgt.querySelector(\":scope > .tactic-state\").cloneNode(true);"

private def fakePdfEngineScript : String := r#"#!/bin/sh
set -eu
outdir=""
for arg in "$@"; do
  case "$arg" in
    -output-directory=*) outdir="${arg#-output-directory=}" ;;
  esac
done
if [ -z "$outdir" ]; then
  echo "missing output directory" >&2
  exit 2
fi
printf '%s\n' "$@" > "$outdir/fake-engine-args.txt"
{
  printf '%s\n' "${TEXMFVAR:-}"
  printf '%s\n' "${TEXMFCACHE:-}"
  printf '%s\n' "${TEXMFCONFIG:-}"
} > "$outdir/fake-engine-env.txt"
if [ -e "$TEXMFCACHE/warmed" ]; then
  printf 'reused' > "$outdir/fake-cache.txt"
fi
touch "$TEXMFCACHE/warmed"
{
  for name in main.pdf main.aux main.toc main.out main.log; do
    if [ -e "$outdir/$name" ]; then
      printf '%s\n' "$name"
    fi
  done
} > "$outdir/fake-stale-before.txt"
printf 'fake pdf\n' > "$outdir/main.pdf"
"#

private def writeFakePdfEngine (root : System.FilePath) : IO System.FilePath := do
  IO.FS.createDirAll root
  let engine := root / "fake-pdf-engine.sh"
  IO.FS.writeFile engine fakePdfEngineScript
  let chmod ← IO.Process.output { cmd := "chmod", args := #["+x", engine.toString] }
  unless chmod.exitCode == 0 do
    throw <| IO.userError s!"chmod failed: {chmod.stderr}"
  pure engine

/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    let root ← freshPdfSmokeRoot
    let engine ← writeFakePdfEngine root
    let outDir := root / "site"
    let runPdfBuild : IO UInt32 :=
      Informal.PreviewManifest.blueprintMain
        pdfSmokeDoc.toPart
        (extensionImpls := by exact extension_impls%)
        (options := [
          "--output", outDir.toString,
          "--without-html-single",
          "--without-html-multi"
        ])
        (pdfOptions := {
          enabled := true
          engine := engine.toString
          runs := 1
        })
    let code1 ← runPdfBuild
    let pdfDir := outDir / "pdf"
    IO.FS.writeFile (pdfDir / "main.aux") "stale aux"
    IO.FS.writeFile (pdfDir / "main.toc") "stale toc"
    IO.FS.writeFile (pdfDir / "main.out") "stale out"
    IO.FS.writeFile (pdfDir / "main.log") "stale log"
    IO.FS.writeFile (outDir / "tex" / "manual.sty") "hand-added"
    let (warnings, code2) ← IO.FS.withIsolatedStreams runPdfBuild
    let argsLog ← IO.FS.readFile (pdfDir / "fake-engine-args.txt")
    let envLog ← IO.FS.readFile (pdfDir / "fake-engine-env.txt")
    let key ← VersoBlueprint.OutputTransaction.canonicalOutputPathKey outDir
    let cache := (← IO.currentDir) / ".lake" / "build" / "verso-blueprint" / "tex-cache" / key
    let staleBeforeLog ← IO.FS.readFile (pdfDir / "fake-stale-before.txt")
    let tex ← IO.FS.readFile (outDir / "tex" / "main.tex")
    pure <|
      code1 == 0 &&
        code2 == 0 && warnings.contains "manual.sty" && warnings.contains "main.aux" &&
        !(← (outDir / "tex" / "manual.sty").pathExists) &&
        (← (outDir / "tex" / VersoBlueprint.OutputTransaction.markerName).pathExists) &&
        (← (pdfDir / VersoBlueprint.OutputTransaction.markerName).pathExists) &&
        (← (pdfDir / "main.pdf").pathExists) &&
        !(← (pdfDir / "main.aux").pathExists) &&
        !(← (pdfDir / "main.toc").pathExists) &&
        !(← (pdfDir / "main.out").pathExists) &&
        !(← (pdfDir / "main.log").pathExists) &&
        hasSubstr tex "upstream statement marker" &&
        hasSubstr argsLog "-shell-escape" &&
        hasSubstr argsLog "-halt-on-error" &&
        hasSubstr argsLog "-output-directory=" && !hasSubstr argsLog pdfDir.toString &&
        (← IO.FS.readFile (pdfDir / "fake-cache.txt")) == "reused" &&
        !(← (outDir / "tex-cache").pathExists) &&
        hasSubstr argsLog "main.tex" &&
        hasSubstr envLog (cache / "var").toString &&
        hasSubstr envLog (cache / "cache").toString &&
        hasSubstr envLog (cache / "config").toString &&
        staleBeforeLog.trimAscii.isEmpty

private def runHtmlCheck (action : EmitM (Option Informal.HtmlDocument))
    (impls : ExtensionImpls := ({} : Informal.RenderModel).withExtensions extension_impls%) :
    IO (Option Informal.HtmlDocument × Array String) := do
  let errors ← IO.mkRef (#[] : Array String)
  let logger : Verso.Logger IO := { (default : Verso.Logger IO) with
    log := fun severity message _ =>
      if severity == .error then errors.modify (·.push message) else pure () }
  let result ← action.run impls |>.run logger
  return (result, ← errors.get)

-- Completion means a stable document/state pair, not simply reaching the pass
-- limit. Logged errors also prevent admission even when the state is stable.
#eval show IO Unit from do
  let (missing, errors) ← runHtmlCheck
    (Informal.HtmlDocument.traverse .multi {} pdfSmokeDoc.toPart) extension_impls%
  unless missing.isNone && errors.any (hasSubstr · "Missing captured Blueprint") do
    throw <| IO.userError "HTML admission accepted a missing project capture"
  let (incomplete, errors) ← runHtmlCheck
    (Informal.HtmlDocument.traverse .multi { maxTraversals := 0 } pdfSmokeDoc.toPart)
  unless incomplete.isNone && errors.any (hasSubstr · "has not converged") do
    throw <| IO.userError "HTML admission accepted an incomplete traversal"
  let text := { pdfSmokeDoc.toPart with
    content := #[.other { name := `testUnstableHtml } #[]] }
  let impls := ({} : Informal.RenderModel).withExtensions extension_impls%
  let unstable := impls.insertBlock `testUnstableHtml {
    traverse := fun _ _ _ => do
      let _ ← freshId
      return none
    toHtml := none, toTeX := none }
  let (rejected, errors) ← runHtmlCheck
    (Informal.HtmlDocument.traverse .multi { maxTraversals := 3 } text) unstable
  unless rejected.isNone && errors.any (hasSubstr · "has not converged") do
    throw <| IO.userError "HTML admission accepted an unstable extension"
  let logging := impls.insertBlock `testUnstableHtml {
    traverse := fun _ _ _ => do
      Verso.reportError "synthetic traversal error"
      return none
    toHtml := none, toTeX := none }
  let (rejected, errors) ← runHtmlCheck (Informal.HtmlDocument.traverse .multi {} text) logging
  unless rejected.isNone && errors.any (· == "synthetic traversal error") do
    throw <| IO.userError "Stable traversal diagnostics did not prevent HTML admission"

-- The saved document and captured model remain authoritative. Resume can move
-- output and change logging, but cannot reinterpret an existing layout.
#eval show IO Unit from do
  let root ← freshBlueprintMainWrapperRoot "checked-html-checkpoint"
  IO.FS.createDirAll root
  let path := root / "checkpoint.json"
  let cfg : RenderConfig := { features := {}, htmlDepth := 2 }
  let model : Informal.RenderModel := {
    nodes := #[Informal.RenderNode.ofBlockData { label := `savedSnapshot, count := 0, owner := some `alice },
      Informal.RenderNode.ofBlockData { label := Lean.Name.mkSimple "pdf.adopted", count := 0 }] }
  let (some document, errors) ← runHtmlCheck
    (Informal.HtmlDocument.traverse .multi cfg pdfSmokeDoc.toPart)
    (model.withExtensions extension_impls%)
    | throw <| IO.userError "Could not create a completed HTML document"
  unless errors.isEmpty do throw <| IO.userError s!"Unexpected traversal errors: {errors}"
  document.save path
  let (some restored, errors) ← runHtmlCheck
    (Informal.HtmlDocument.load .multi { cfg with destination := root / "moved", verbose := true } path)
    extension_impls%
    | throw <| IO.userError "Could not resume with the saved project capture"
  unless errors.isEmpty && restored.text == document.text && restored.state == document.state do
    throw <| IO.userError "Checkpoint round trip changed the completed document/state"
  let overview := Informal.TraversalIndex.RenderOverviews.spec.name
  unless (restored.state.getDomainObject? overview "frontier").any (fun row =>
      row.data == Lean.toJson (default : Informal.Frontier.Snapshot)) do
    throw <| IO.userError "Round-tripped checkpoint did not preserve the explicit empty frontier"
  for maxTraversals in #[0, 1, cfg.maxTraversals + 1] do
    let (some resumed, errors) ← runHtmlCheck
      (Informal.HtmlDocument.load .multi { cfg with maxTraversals } path)
      extension_impls%
      | throw <| IO.userError "Resume rejected a changed traversal limit"
    unless errors.isEmpty && resumed.text == document.text && resumed.state == document.state do
      throw <| IO.userError "Changing the resume traversal limit changed the saved pair"
  for (mode, changed) in #[(Mode.single, cfg), (.multi, { cfg with htmlDepth := 1 }),
      (.multi, { cfg with draft := true }), (.multi, { cfg with features := {.KaTeX} }),
      (.multi, { cfg with extraJs := ["console.log('changed asset');"] }),
      (.multi, { cfg with extraHead := #[.raw "changed head"] })] do
    let (result, errors) ← runHtmlCheck (Informal.HtmlDocument.load mode changed path)
    unless result.isNone && errors.any (hasSubstr · "layout/configuration") do
      throw <| IO.userError "Resume accepted an incompatible layout/configuration"
  let checkpoint ← IO.FS.readFile path
  let .ok json := Lean.Json.parse checkpoint | throw <| IO.userError "Malformed test checkpoint"
  unless (json.getObjValAs? Nat "version").toOption == some 4 &&
      (json.getObjValAs? Nat "manifestSchemaVersion").toOption == some PreviewManifest.manifestInternalSchemaVersion &&
      (json.getObjValAs? Nat "graphSchemaVersion").toOption == some Graph.graphDataSchemaVersion do
    throw <| IO.userError "Current checkpoint did not bind version 4 to the current data schemas"
  for (contents, diagnostic) in #[
      ("{", "Invalid Blueprint HTML checkpoint"),
      ((json.setObjVal! "version" (Lean.toJson (2 : Nat))).compress,
        "Unsupported Blueprint HTML checkpoint version 2"),
      -- Version 3 graph blocks stored a custom `model`; reading one as a selection
      -- would show the whole project instead.
      ((json.setObjVal! "version" (Lean.toJson (3 : Nat))).compress,
        "Unsupported Blueprint HTML checkpoint version 3"),
      ((json.setObjVal! "manifestSchemaVersion" (Lean.toJson (30 : Nat))).compress, "data schemas do not match"),
      ((json.setObjVal! "manifestSchemaVersion" (Lean.toJson (PreviewManifest.manifestInternalSchemaVersion - 1))).compress,
        "data schemas do not match"),
      ((json.setObjVal! "graphSchemaVersion" (Lean.toJson (11 : Nat))).compress, "data schemas do not match")] do
    IO.FS.writeFile path contents
    let (result, errors) ← runHtmlCheck (Informal.HtmlDocument.load .multi cfg path)
    unless result.isNone && errors.any (hasSubstr · diagnostic) &&
        errors.any (hasSubstr · "regenerate") do
      throw <| IO.userError "Invalid checkpoint was accepted or lost its recovery diagnostic"
  let .ok saved := json.getObjVal? "saved" | throw <| IO.userError "Missing saved traversal"
  let missingFrontier ← IO.ofExcept do
    let state ← saved.getObjVal? "traverseState"
    let domains ← state.getObjVal? "domains"
    let overviews ← domains.getObjVal? overview.toString
    let objects ← (← overviews.getObjVal? "objects").getObj?
    let overviews := overviews.setObjVal! "objects" (.obj (objects.erase "frontier"))
    let domains := domains.setObjVal! overview.toString overviews
    return saved.setObjVal! "traverseState" (state.setObjVal! "domains" domains)
  IO.FS.writeFile path (json.setObjVal! "saved" missingFrontier).compress
  let (result, errors) ← runHtmlCheck (Informal.HtmlDocument.load .multi cfg path)
  unless result.isNone && errors.any (hasSubstr · "Missing captured Blueprint frontier") do
    throw <| IO.userError "Resume accepted a checkpoint missing its captured frontier"
  let corrupt := saved.setObjVal! "text" (Lean.toJson pdfSmokeDoc.toPart)
  IO.FS.writeFile path (json.setObjVal! "saved" corrupt).compress
  let (result, errors) ← runHtmlCheck (Informal.HtmlDocument.load .multi cfg path)
  unless result.isNone && errors.any (hasSubstr · "has not converged") do
    throw <| IO.userError "Resume accepted untraversed text paired with a completed state"
  (SavedState.mk document.text document.state).save path
  let (result, errors) ← runHtmlCheck (Informal.HtmlDocument.load .multi cfg path)
  unless result.isNone && errors.any (hasSubstr · "regenerate") do
    throw <| IO.userError "Resume accepted a legacy unbound checkpoint"

-- Resume must reject diagnostics even when the saved text/state remain a fixed
-- point under the current extension implementations.
#eval show IO Unit from do
  let text := { pdfSmokeDoc.toPart with content := #[.other { name := `resumeLogging } #[]] }
  let impls := (({} : Informal.RenderModel).withExtensions extension_impls%).insertBlock `resumeLogging {
    traverse := fun _ _ _ => pure none
    toHtml := none, toTeX := none }
  let (some document, errors) ← runHtmlCheck (Informal.HtmlDocument.traverse .multi {} text) impls
    | throw <| IO.userError "Could not prepare the resume diagnostic fixture"
  unless errors.isEmpty do throw <| IO.userError s!"Unexpected fixture errors: {errors}"
  IO.FS.withTempFile fun _ path => do
    document.save path
    let logging := impls.insertBlock `resumeLogging {
      traverse := fun _ _ _ => do
        Verso.reportError "synthetic resume error"
        return none
      toHtml := none, toTeX := none }
    let (result, errors) ← runHtmlCheck (Informal.HtmlDocument.load .multi {} path) logging
    unless result.isNone && errors == #["synthetic resume error"] do
      throw <| IO.userError "Stable resumed traversal errors did not prevent admission"

-- Exercise the public dispatcher: failed checks write no HTML/xrefs, and delayed
-- generation writes only a checkpoint. Resume uses the saved text and output
-- destination while post-render steps receive that same checked pair.
#eval show IO Unit from do
  let root ← freshBlueprintMainWrapperRoot "checked-html-dispatch"
  IO.FS.createDirAll root
  let path := root / "checkpoint.json"
  let cfg : RenderConfig := {
    features := {}
    destination := root / "delayed"
    emitHtmlSingle := .no
    emitHtmlMulti := .delay path }
  let (_, code) ← IO.FS.withIsolatedStreams <|
    Informal.PreviewManifest.blueprintMain pdfSmokeDoc.toPart (options := []) (config := cfg)
  unless code == 0 && (← path.pathExists) && !(← cfg.destination.pathExists) do
    throw <| IO.userError "Delayed HTML emitted output or failed to save a checkpoint"
  let output := root / "resumed"
  let seen ← IO.mkRef false
  let step : Informal.PreviewManifest.BlueprintExtraStep := fun prepared => do
    let staged := prepared.config.destination
    seen.set (prepared.text.titleString == "PDF Smoke" && staged != output &&
      (← (staged / "html-multi" / "index.html").pathExists) && !(← output.pathExists))
    IO.FS.writeFile (staged / "html-multi" / "post-render.txt") "ready"
  let (_, code) ← IO.FS.withIsolatedStreams <|
    Informal.PreviewManifest.blueprintMain highlightedStartupPatchDoc.toPart (options := [])
      (config := { cfg with destination := output, emitHtmlMulti := .resumeFrom path })
      (extraSteps := [step])
  unless code == 0 && (← seen.get) && (← IO.FS.readFile (output / "html-multi" / "post-render.txt")) == "ready" &&
      (← (output / "html-multi" / "index.html").pathExists) &&
      (← (output / "html-multi" / "xref.json").pathExists) do
    throw <| IO.userError "Resume did not emit the checked document and xrefs"
  for (name, config) in #[
      ("incomplete", { cfg with emitHtmlMulti := .immediately, maxTraversals := 0 }),
      ("wrong-layout", { cfg with emitHtmlMulti := .resumeFrom path, htmlDepth := cfg.htmlDepth + 1 })] do
    let destination := root / name
    let (_, code) ← IO.FS.withIsolatedStreams <|
      Informal.PreviewManifest.blueprintMain pdfSmokeDoc.toPart (options := [])
        (config := { config with destination })
    unless code != 0 && !(← destination.pathExists) do
      throw <| IO.userError "Rejected HTML inputs still emitted files"

-- Errors after the renderer has written its output still abort the build.
#eval show IO Unit from do
  let root ← freshBlueprintMainWrapperRoot "transaction"
  let destination := root / "site"
  let html := destination / "html-multi"
  let build (modes : List String) (value : String) :=
    VersoBlueprint.OutputTransaction.run destination fun stage => pure do
      for mode in modes do
        IO.FS.createDir (stage / mode)
        IO.FS.writeFile (stage / mode / "index.html") value
      return 0
  discard <| build ["html-multi"] "old"
  let cfg : RenderConfig := { features := {}, destination, emitHtmlSingle := .no }
  let fail : Informal.PreviewManifest.BlueprintExtraStep := fun prepared => do
    IO.FS.writeFile (prepared.config.destination / "extra") "unfinished"
    Verso.reportError "failed after rendering"
  let (messages, code) ← IO.FS.withIsolatedStreams <|
    Informal.PreviewManifest.blueprintMain pdfSmokeDoc.toPart (options := []) (config := cfg)
      (extraSteps := [fail])
  unless code != 0 && hasSubstr messages "failed after rendering" &&
      (← IO.FS.readFile (html / "index.html")) == "old" && !(← (destination / "extra").pathExists) do
    throw <| IO.userError "failed post-render step published a partial site"
  -- A conflict in a later format must not publish an earlier one.
  IO.FS.writeFile (html / "notes") "user"
  IO.FS.writeFile (destination / "html-single") "conflict"
  let failed ← try
      discard <| build ["html-multi", "html-single"] "new"
      pure false
    catch error => pure (hasSubstr error.toString "incompatible existing output")
  unless failed && (← IO.FS.readFile (html / "index.html")) == "old" &&
      (← IO.FS.readFile (html / "notes")) == "user" &&
      (← IO.FS.readFile (destination / "html-single")) == "conflict" &&
      (← root.readDir).size == 1 do
    throw <| IO.userError "Failed publication changed the previous output"
  -- Site-root files have no ownership marker, even when a post-render
  -- step writes a file with the same name. Check before installing HTML.
  let notes := destination / "notes"
  IO.FS.writeFile notes "user"
  let rejected ← try
      discard <| VersoBlueprint.OutputTransaction.run destination fun stage => pure do
        IO.FS.createDir (stage / "html-multi")
        IO.FS.writeFile (stage / "notes") "generated"
        return 0
      pure false
    catch error => pure (error.toString.contains "format directory")
  unless rejected && (← IO.FS.readFile notes) == "user" &&
      (← IO.FS.readFile (html / "index.html")) == "old" do
    throw <| IO.userError "A loose file bypassed output ownership checks"
  let invalidRoot ← try
      discard <| VersoBlueprint.OutputTransaction.run notes fun _ => pure do
        throw <| IO.userError "Ran generator on a regular file"
      pure false
    catch error => pure (error.toString.contains "Expected an output directory")
  unless invalidRoot do throw <| IO.userError "Accepted a non-directory destination"
  let marker := html / VersoBlueprint.OutputTransaction.markerName
  let refused := do
    try
      discard <| build ["html-multi"] "new"
      pure false
    catch error => pure (error.toString.contains html.toString)
  for invalid in ["broken", "[]"] do
    IO.FS.writeFile marker invalid
    unless ← refused do throw <| IO.userError "Accepted malformed ownership marker"
  let outside := root / "outside"
  IO.FS.rename marker outside
  discard <| IO.Process.run { cmd := "ln", args := #["-s", outside.toString, marker.toString] }
  unless (← refused) && (← IO.FS.readFile outside) == "[]" &&
      (← IO.FS.readFile (html / "notes")) == "user" do
    throw <| IO.userError "Linked marker allowed replacement"

-- Fail the last installation after two replacements. With a second fault
-- during recovery, preserve that backup and still restore the first format.
#eval show IO Unit from do
  for failRecovery in [false, true] do
    let root ← freshBlueprintMainWrapperRoot "publication-rollback"
    let site := root / "site"
    let write (value : String) (stage : System.FilePath) : IO (IO UInt32) := pure do
      for name in ["html-multi", "html-single", "pdf"] do
        IO.FS.createDir (stage / name)
        IO.FS.writeFile (stage / name / "value") value
      return 0
    discard <| VersoBlueprint.OutputTransaction.run site (write "old")
    let value (dir : System.FilePath) := IO.FS.readFile (dir / "value")
    let recovery ← IO.mkRef (none : Option System.FilePath)
    let rename (source target : System.FilePath) := do
      if target == site / "pdf" && (← value source) == "new" then
        unless (← value (site / "html-multi")) == "new" &&
            (← value (site / "html-single")) == "new" && !(← target.pathExists) do
          throw <| IO.userError "Expected two completed installs and a vacant PDF destination"
        let some stage := source.parent.bind (·.parent) | throw <| IO.userError "Missing stage"
        recovery.set (some stage)
        -- Force the real filesystem rename below to fail.
        IO.FS.rename source (stage / "withdrawn")
      if failRecovery && source == site / "html-single" && (← recovery.get).isSome then
        throw <| IO.userError "injected recovery failure"
      IO.FS.rename source target
    let message ← try
        discard <| VersoBlueprint.OutputTransaction.Internal.runWithRename rename site (write "new")
        pure ""
      catch error => pure error.toString
    let some stage ← recovery.get | throw <| IO.userError s!"Did not reach final installation: {message}"
    unless message.contains "pdf" && (← value (site / "html-multi")) == "old" &&
        (← value (site / "pdf")) == "old" do
      throw <| IO.userError s!"Independent formats were not restored: {message}"
    if failRecovery then
      unless message.contains "injected recovery failure" && message.contains stage.toString &&
          message.contains "occupied" && (← value (site / "html-single")) == "new" &&
          (← value (stage / "old" / "html-single")) == "old" do
        throw <| IO.userError s!"Failed recovery lost diagnostics or the backup: {message}"
    else
      unless (← value (site / "html-single")) == "old" && !(← stage.pathExists) do
        throw <| IO.userError s!"Incomplete rollback: {message}"

-- A deck moves the destination itself to old. A failed install must
-- restore the whole deck or leave that backup available for recovery.
#eval show IO Unit from do
  for failRecovery in [false, true] do
    let root ← freshBlueprintMainWrapperRoot "deck-rollback"
    let deck := root / "deck"
    let write (stage : System.FilePath) : IO (IO UInt32) := pure do
      IO.FS.writeFile (stage / "index.html") "original"
      return 0
    discard <| VersoBlueprint.OutputTransaction.run deck write (deck := true)
    let backup ← IO.mkRef (none : Option System.FilePath)
    let rename (source target : System.FilePath) := do
      if source == deck then backup.set (some target)
      if target == deck && ((← backup.get) != some source || failRecovery) then
        throw <| IO.userError "injected deck failure"
      IO.FS.rename source target
    let message ← try
        discard <| VersoBlueprint.OutputTransaction.Internal.runWithRename rename deck write (deck := true)
        pure ""
      catch error => pure error.toString
    let some old ← backup.get | throw <| IO.userError s!"Deck backup missing: {message}"
    let restored := if failRecovery then old else deck
    unless message.contains "injected deck failure" && (← old.pathExists) == failRecovery &&
        (← deck.pathExists) != failRecovery && (!failRecovery || message.contains old.toString) &&
        (← IO.FS.readFile (restored / "index.html")) == "original" do
      throw <| IO.userError s!"Lost deck after failed install: {message}"

-- Reclaim interrupted renders only for the locked destination. Keep any backup.
#eval show IO Unit from do
  let root ← freshBlueprintMainWrapperRoot "abandoned"
  let destination := root / "site"
  let tag := s!".vbp-build-{← VersoBlueprint.OutputTransaction.canonicalOutputPathKey destination}-"
  let stage (name owner : String) := do
    let dir := root / (tag ++ name)
    IO.FS.createDirAll (dir / "new")
    IO.FS.writeFile (dir / ".vbp-stage") owner
    return dir
  let abandoned ← stage "abandoned" destination.toString
  let recovery ← stage "recovery" destination.toString
  IO.FS.createDir (recovery / "old")
  let unrelated ← stage "other" "another destination"
  let lookalike := root / (tag ++ "unknown")
  IO.FS.createDir lookalike
  discard <| VersoBlueprint.OutputTransaction.run destination fun _ => pure (pure 0)
  unless !(← abandoned.pathExists) && (← (recovery / "old").pathExists) &&
      (← unrelated.pathExists) && (← lookalike.pathExists) && !(← destination.pathExists) do
    throw <| IO.userError "Abandoned stage cleanup crossed the ownership boundary"

-- CLI dumps must cross the same completion boundary, rather than exporting a
-- plausible partial manifest after traversal exhaustion.
#eval show IO Unit from do
  for flag in ["--dump-manifest", "--dump-html-cache"] do
    let (messages, code) ← IO.FS.withIsolatedStreams <|
      Informal.PreviewManifest.blueprintMainWithPreviewData pdfSmokeDoc.toPart
        [flag] extension_impls% (config := { maxTraversals := 0 })
    unless code != 0 && hasSubstr messages "has not converged" &&
        !hasSubstr messages "\"previews\"" && !hasSubstr messages "\"entries\"" do
      throw <| IO.userError "CLI dump exported an incomplete traversal"

private theorem checkpointPendingProof : True := by sorry

#docs (Manual) checkpointPendingDoc "Pending checkpoint" :=
:::::::
:::theorem "checkpoint.pending" (lean := "checkpointPendingProof")
This statement has a pending native proof.
:::
:::::::

#eval show IO Unit from do
  let cfg : RenderConfig := { features := {}, emitHtmlSingle := .no }
  let text := checkpointPendingDoc.toPart
  let model : RenderModel := blueprint_render_model%
  let label := Lean.Name.mkSimple "checkpoint.pending"
  let some key := model.frontier.actions.findSome? (fun row =>
    match row.action with
    | .finishNative key =>
      if key.subject.realization?.any (·.node == label) then some key else none
    | _ => none)
    | throw <| IO.userError "Checkpoint fixture must have a pending native action"
  let (some document, errors) ← runHtmlCheck (HtmlDocument.traverse .multi cfg text)
    (model.withExtensions extension_impls%)
    | throw <| IO.userError "Could not traverse the pending checkpoint fixture"
  unless errors.isEmpty do throw <| IO.userError s!"Unexpected traversal errors: {errors}"
  IO.FS.withTempFile fun _ path => do
    document.save path
    let (result, errors) ← runHtmlCheck (HtmlDocument.load .multi cfg path) extension_impls%
    unless result.isSome && errors.isEmpty do
      throw <| IO.userError s!"A valid pending checkpoint could not resume: {errors}"
    let json ← IO.ofExcept (Lean.Json.parse (← IO.FS.readFile path))
    let rewriteFrontier (change : Lean.Json → Except String Lean.Json) := IO.ofExcept do
      let saved ← json.getObjVal? "saved"
      let state ← saved.getObjVal? "traverseState"
      let domains ← state.getObjVal? "domains"
      let overview := TraversalIndex.RenderOverviews.spec.name.toString
      let overviews ← domains.getObjVal? overview
      let objects ← overviews.getObjVal? "objects"
      let object ← objects.getObjVal? "frontier"
      let frontier ← object.getObjVal? "data"
      let frontier ← change frontier
      let objects := objects.setObjVal! "frontier" (object.setObjVal! "data" frontier)
      let domains := domains.setObjVal! overview (overviews.setObjVal! "objects" objects)
      let saved := saved.setObjVal! "traverseState" (state.setObjVal! "domains" domains)
      return json.setObjVal! "saved" saved
    let completed ← rewriteFrontier fun frontier => do
      let requirements ← frontier.getObjValAs? (Array Lean.Json) "requirements"
      let some i := requirements.findIdx? (fun req => (req.getObjVal? "key").toOption == some (Lean.toJson key))
        | throw "Saved checkpoint is missing the exact action requirement"
      unless (requirements[i]!.getObjValAs? String "status").toOption == some "pending" do
        throw "Expected a pending saved requirement"
      let requirements := requirements.modify i (·.setObjVal! "status" (.str "complete"))
      return frontier.setObjVal! "requirements" (.arr requirements)
    let missing ← rewriteFrontier fun frontier => do
      let actions ← frontier.getObjValAs? (Array Lean.Json) "actions"
      let action := Lean.toJson (Frontier.Action.finishNative key)
      let retained := actions.filter (fun row => (row.getObjVal? "action").toOption != some action)
      unless retained.size + 1 == actions.size do
        throw "Expected to remove exactly one saved action"
      return frontier.setObjVal! "actions" (.arr retained)
    for (corrupted, diagnostic) in #[
        (completed, "requires an existing pending requirement"),
        (missing, "missing finishNative action for pending ordinary requirement")] do
      IO.FS.writeFile path corrupted.compress
      let (result, errors) ← runHtmlCheck (HtmlDocument.load .multi cfg path) extension_impls%
      unless result.isNone && errors.any (hasSubstr · diagnostic) do
        throw <| IO.userError s!"Load did not reject invalid saved native work with '{diagnostic}': {errors}"

  -- The frontier alone is valid. The prepared catalog must reject the action
  -- once it sees the inconsistent node assessment, before either output path.
  let inconsistent := { model with nodes := model.nodes.map fun node =>
    if node.label == label then
      { node with assessment := node.assessment.map (fun a => { a with proof := some .waiting }) }
    else node }
  let destination ← freshBlueprintMainWrapperRoot "invalid-prepared-manifest"
  for options in #[[], ["--dump-manifest"]] do
    let (messages, code) ← IO.FS.withIsolatedStreams <|
      PreviewManifest.blueprintMainWithPreviewData text options extension_impls%
        (config := { cfg with destination }) (model := inconsistent)
    unless code != 0 && hasSubstr messages "Invalid Blueprint manifest: finishNative proof action" &&
        !(← destination.pathExists) && !hasSubstr messages "\"previews\"" do
      throw <| IO.userError s!"An invalid prepared catalog produced output: {messages}"

end Verso.VersoBlueprintTests.BlueprintMainWrapper
