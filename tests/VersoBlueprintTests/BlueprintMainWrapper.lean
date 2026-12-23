/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.PreviewManifest
import VersoBlueprintTests.Blueprint.Support
import VersoBlueprintTests.BlueprintExternalDocstring.Owner
import VersoBlueprintTests.FrontierFixture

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
        (model? := some blueprint_render_model%)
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
        (model? := some blueprint_render_model%)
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

-- Each requested layout gets its own checked traversal. Post-render steps
-- see the staged pages and xrefs before either layout is published.
#eval show IO Unit from IO.FS.withTempDir fun root => do
  let output := root / "site"
  let cfg : RenderConfig := { features := {}, destination := output }
  let seen ← IO.mkRef #[]
  let step : PreviewManifest.BlueprintExtraStep := fun prepared => do
    let layout : String := match prepared.mode with | .single => "html-single" | .multi => "html-multi"
    let staged := prepared.config.destination / layout
    unless prepared.text.titleString == "PDF Smoke" && !(← output.pathExists) &&
        (← (staged / "index.html").pathExists) && (← (staged / "xref.json").pathExists) do
      throw <| IO.userError s!"Missing checked document or staged files for {layout}"
    seen.modify (·.push layout)
    IO.FS.writeFile (staged / "post-render.txt") "ready"
  let (messages, code) ← IO.FS.withIsolatedStreams <|
    PreviewManifest.blueprintMain pdfSmokeDoc.toPart (options := ["--with-html-single"])
      (config := cfg) (extraSteps := [step]) (model? := some blueprint_render_model%)
  unless code == 0 && (← seen.get) == #["html-single", "html-multi"] do
    throw <| IO.userError s!"Did not render both layouts in order: {messages}"
  for layout in ← seen.get do
    unless (← IO.FS.readFile (output / layout / "post-render.txt")) == "ready" do
      throw <| IO.userError s!"Missing published post-render output for {layout}"
  let destination := root / "incomplete"
  let (_, code) ← IO.FS.withIsolatedStreams <|
    PreviewManifest.blueprintMain pdfSmokeDoc.toPart (options := [])
      (config := { cfg with destination, maxTraversals := 0 }) (model? := some blueprint_render_model%)
  unless code != 0 && !(← destination.pathExists) do
    throw <| IO.userError "An incomplete traversal emitted files"

-- Verso also offers split HTML generation. Reject it before running any
-- requested output, including a valid first layout or an external word count.
#eval show IO Unit from IO.FS.withTempDir fun root => do
  let file := root / "traversal.json"
  let words := root / "words.txt"
  let cfg : RenderConfig := {
    destination := root / "site", emitHtmlSingle := .immediately, wordCount := some words }
  -- Only the final mode after parsing counts.
  let .ok applied := PreviewManifest.parseRenderConfigOptions { cfg with emitHtmlMulti := .delay file }
      ["--without-html-multi", "--with-html-multi"]
    | throw <| IO.userError "Generator ignored a command-line override"
  let .immediately := applied.emitHtmlMulti
    | throw <| IO.userError "Last HTML option did not win"
  let called ← IO.mkRef false
  let step : PreviewManifest.BlueprintExtraStep := fun _ => called.set true
  for how in #[EmitHtml.delay file, .resumeFrom file] do
    for (field, config) in #[("emitHtmlSingle", { cfg with emitHtmlSingle := how }),
        ("emitHtmlMulti", { cfg with emitHtmlMulti := how })] do
      let (messages, code) ← IO.FS.withIsolatedStreams <|
        PreviewManifest.blueprintMain pdfSmokeDoc.toPart (options := [])
          (config := config) (extraSteps := [step]) (model? := some blueprint_render_model%)
      unless code == 2 && hasSubstr messages field && hasSubstr messages ".immediately or .no" &&
          !(← called.get) &&
          !(← file.pathExists) && !(← words.pathExists) && !(← cfg.destination.pathExists) do
        throw <| IO.userError s!"Unsupported HTML output reached generation: {messages}"
  for flag in ["--delay-html-single", "--resume-html-single", "--delay-html-multi", "--resume-html-multi"] do
    let (messages, code) ← IO.FS.withIsolatedStreams <|
      PreviewManifest.blueprintMainWithPreviewData pdfSmokeDoc.toPart
        [flag, file.toString] extension_impls% (config := cfg) (model? := some blueprint_render_model%)
    unless code == 2 && hasSubstr messages s!"Unknown option {flag}" &&
        !hasSubstr PreviewManifest.helpText flag && !(← cfg.destination.pathExists) &&
        !(← file.pathExists) && !(← words.pathExists) do
      throw <| IO.userError s!"Unexpected handling of {flag}: {messages}"

-- Site generation and dumps must reject invalid requests before opening a bundle.
#eval show IO Unit from IO.FS.withTempDir fun root => do
  let file := root / "old.json"
  let cfg : RenderConfig := { destination := root / "site" }
  let replay := ["--rosetta-bundle", (root / "missing.bundle").toString]
  let obsolete := { cfg with emitHtmlMulti := EmitHtml.resumeFrom file }
  let run (config : RenderConfig) (args : List String) := IO.FS.withIsolatedStreams <|
    PreviewManifest.blueprintMainWithPreviewData pdfSmokeDoc.toPart args extension_impls%
      (config := config) (model? := some blueprint_render_model%)
  for (config, args, diagnostic) in #[
      (cfg, ["--depth", "abc"], "Expected a natural number"),
      (cfg, ["--external-markup-render", "markdwon"], "Unknown value"),
      (cfg, ["--external-markup-render"], "Missing value"),
      (cfg, replay ++ ["--resume-html-multi", file.toString], "Unknown option"),
      (obsolete, replay, "emitHtmlMulti"),
      (obsolete, ["--dump-manifest"], "emitHtmlMulti"),
      ({ cfg with emitHtmlSingle := .delay file }, ["--dump-html-cache"], "emitHtmlSingle")] do
    let (messages, code) ← run config args
    unless code == 2 && hasSubstr messages diagnostic && !(← cfg.destination.pathExists) &&
        !(← file.pathExists) do
      throw <| IO.userError s!"Expected a usage error for {args}, got {code}: {messages}"
  -- A valid override reaches replay. The absent bundle is a build error.
  let (messages, code) ← run obsolete (replay ++ ["--with-html-multi"])
  unless code == 1 && hasSubstr messages "missing.bundle" && !(← cfg.destination.pathExists) do
    throw <| IO.userError s!"Unexpected replay result after overriding the mode: {messages}"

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
      (extraSteps := [fail]) (model? := some blueprint_render_model%)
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

-- Give Git a visible work tree even when the test runs under an ignored .lake/.
private def checkRecoveryVisibility (backup : System.FilePath) (page : String) : IO Unit := do
  let some stage := backup.parent | throw <| IO.userError "Missing recovery stage"
  let some root := stage.parent | throw <| IO.userError "Missing stage parent"
  let some name := stage.fileName | throw <| IO.userError "Missing stage name"
  IO.FS.withTempDir fun repo => do
    let repo ← IO.FS.realPath repo
    let path ← IO.getEnv "PATH"
    let git (args : Array String) := IO.Process.run {
      cmd := "git", args, cwd := some root, inheritEnv := false
      env := #[("PATH", path), ("GIT_CONFIG_NOSYSTEM", some "1")] }
    discard <| git #["init", "-q", "--template=", repo.toString]
    let status ← git #[s!"--git-dir={repo / ".git"}", s!"--work-tree={root}",
      "status", "--porcelain", "-uall", "--", name]
    let rows := status.splitOn "\n" |>.filter (· != "")
    let backupPrefix := s!"?? {name}/old/"
    unless rows.contains (backupPrefix ++ page) && rows.all (·.startsWith backupPrefix) do
      throw <| IO.userError s!"Expected only recovery files in Git status, got {status}"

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
    if (← (site / ".gitignore").pathExists) || (← (site / "html-multi" / ".gitignore").pathExists) then
      throw <| IO.userError "Published the staging ignore file with the site"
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
      checkRecoveryVisibility (stage / "old") "html-single/value"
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
    if ← (deck / ".gitignore").pathExists then
      throw <| IO.userError "Published the staging ignore file with the deck"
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
    if failRecovery then checkRecoveryVisibility old "index.html"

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
        [flag] extension_impls% (config := { maxTraversals := 0 }) (model? := some blueprint_render_model%)
    unless code != 0 && hasSubstr messages "has not converged" &&
        !hasSubstr messages "\"previews\"" && !hasSubstr messages "\"entries\"" do
      throw <| IO.userError "CLI dump exported an incomplete traversal"

private theorem pendingNativeProof : True := by sorry

#docs (Manual) pendingNativeDoc "Pending native proof" :=
:::::::
:::theorem "native.pending" (lean := "pendingNativeProof")
This statement has a pending native proof.
:::
:::::::

#eval show IO Unit from do
  let cfg : RenderConfig := { features := {}, emitHtmlSingle := .no }
  let text := pendingNativeDoc.toPart
  let model : RenderModel := blueprint_render_model%
  let label := Lean.Name.mkSimple "native.pending"
  let (some document, errors) ← runHtmlCheck (HtmlDocument.traverse .multi cfg text)
    (model.withExtensions extension_impls%)
    | throw <| IO.userError "Could not traverse the pending native proof fixture"
  let frontier ← IO.ofExcept <|
    TraversalIndex.RenderOverviews.required (α := Frontier.Snapshot) document.state `frontier
  let isPendingProof (row : Frontier.ActionRow) := match row.action with
    | .finishNative key => key.subject.realization?.any (·.node == label)
    | _ => false
  unless errors.isEmpty && frontier.actions.any isPendingProof do
    throw <| IO.userError s!"Traversal lost the pending native action: {errors}"

  -- A custom render model must pass native admission even before any site
  -- manifest is assembled.
  let actions := frontier.actions.filter fun row => !isPendingProof row
  let invalid := { model with frontier := fixtureSnapshot { frontier.toWork with actions } frontier }
  let (bad, diagnostics) ← runHtmlCheck (HtmlDocument.traverse .multi cfg text)
    (invalid.withExtensions extension_impls%)
  unless bad.isNone && diagnostics.any (hasSubstr · "missing finishNative action") do
    throw <| IO.userError s!"Accepted a pending native proof without its action: {diagnostics}"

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
        (config := { cfg with destination }) (model? := some inconsistent)
    unless code != 0 && hasSubstr messages "Invalid Blueprint manifest: finishNative proof action" &&
        !(← destination.pathExists) && !hasSubstr messages "\"previews\"" do
      throw <| IO.userError s!"An invalid prepared catalog produced output: {messages}"

-- Standalone generator invocations without an explicit `model?`, `--render-model`,
-- or `vbp build` handoff must fail loudly instead of silently using an empty model;
-- passing `--render-model <file>` must load the captured model and succeed.
#eval show IO Unit from IO.FS.withTempDir fun root => do
  let cfg : RenderConfig := { features := {}, destination := root / "missing-model", emitHtmlSingle := .no }
  let (plainOut, plainCode) ← IO.FS.withIsolatedStreams <|
    PreviewManifest.blueprintMain pdfSmokeDoc.toPart (options := []) (config := cfg)
  unless plainCode == 2 && hasSubstr plainOut "No Blueprint RenderModel provided" &&
      !(← cfg.destination.pathExists) do
    throw <| IO.userError s!"blueprintMain without model did not fail loudly: code={plainCode}, out={plainOut}"
  let (previewOut, previewCode) ← IO.FS.withIsolatedStreams <|
    PreviewManifest.blueprintMainWithPreviewData pdfSmokeDoc.toPart [] extension_impls% (config := cfg)
  unless previewCode == 2 && hasSubstr previewOut "No Blueprint RenderModel provided" &&
      !(← cfg.destination.pathExists) do
    throw <| IO.userError s!"blueprintMainWithPreviewData without model did not fail loudly: code={previewCode}, out={previewOut}"
  let modelFile := root / "captured-model.json"
  let captured : RenderModel := blueprint_render_model%
  IO.FS.writeFile modelFile (Lean.toJson captured).compress
  let okDest := root / "from-file"
  let (fileOut, fileCode) ← IO.FS.withIsolatedStreams <|
    PreviewManifest.blueprintMainWithPreviewData pdfSmokeDoc.toPart
      [PreviewManifest.renderModelFlag, modelFile.toString]
      extension_impls% (config := { cfg with destination := okDest })
  unless fileCode == 0 && (← (okDest / "html-multi" / "index.html").pathExists) do
    throw <| IO.userError s!"--render-model did not render cleanly: code={fileCode}, out={fileOut}"

end Verso.VersoBlueprintTests.BlueprintMainWrapper
