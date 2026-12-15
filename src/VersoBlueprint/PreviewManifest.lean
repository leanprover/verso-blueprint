/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import Vir.Compiler.Interface.Classify.Core
import VersoBlueprintVir.ExternalMarkup
import VersoBlueprint.Lib.HtmlId
import VersoBlueprintVir.Resources
import Lean.Elab.Command
import Std.Data.HashMap
import Std.Data.HashSet
import VersoManual
import VersoManual.HighlightedCode
import VersoBlueprint.Cite
import VersoBlueprint.Informal.Block
import VersoBlueprint.Informal.Uses
import VersoBlueprint.Informal.Block.Store
import VersoBlueprint.Informal.Group
import VersoBlueprint.Informal.LeanCodePreview
import VersoBlueprint.Lib.PreviewSource
import VersoBlueprint.PreviewCache
import VersoBlueprint.PreviewManifest.Cli
import VersoBlueprint.PreviewManifest.ExternalMarkupRender
import VersoBlueprint.PreviewRender
import VersoBlueprint.RenderModel
import VersoBlueprint.RenderingResolution
import VersoBlueprint.GraphApi
import VersoBlueprint.Commands.Graph
import VersoBlueprint.Git
import VersoBlueprint.Html
import VersoBlueprint.HtmlDocument
import VersoBlueprint.HtmlRoutes
import VersoBlueprint.Process
import VersoBlueprint.Resolve
import VersoBlueprint.Rosetta
import VersoBlueprint.Source.Data
import VersoBlueprint.TeX.Cleanup
import VersoBlueprint.TeX.Pdf
import VersoBlueprint.TraversalIndex
import VersoBlueprint.Stylesheet

namespace Informal.PreviewManifest

open _root_.Lean Elab Command Term Meta
open Verso Doc
open Verso.Genre Manual

private def readJsonFile (path : System.FilePath) (description : String) : IO Json := do
  let json ←
    match Json.parse (← IO.FS.readFile path) with
    | .ok json => pure json
    | .error err => throw <| IO.userError s!"could not parse {description} {path}: {err}"
  pure json

private def decodeJsonAs [FromJson α] (path : System.FilePath) (description : String)
    (json : Json) : IO α := do
  match fromJson? (α := α) json with
  | .ok value => pure value
  | .error err => throw <| IO.userError s!"could not decode {description} {path}: {err}"

private def readJsonFileAs [FromJson α] (path : System.FilePath) (description : String) :
    IO α := do
  decodeJsonAs path description (← readJsonFile path description)

private def buildMetadataCss : String := Informal.Stylesheet.mark Informal.Stylesheet.featureRank r##"
.bp_build_metadata {
  display: flex;
  flex-wrap: wrap;
  justify-content: center;
  gap: 0.3rem 0.75rem;
  margin: 0.45rem 0 1.1rem;
  color: var(--bp-color-text-muted, #475569);
  font-size: 0.82rem;
  line-height: 1.4;
}

.bp_build_metadata_item {
  display: inline-flex;
  align-items: baseline;
  gap: 0.28rem;
  min-width: 0;
  flex-wrap: wrap;
}

.bp_build_metadata_label {
  color: var(--bp-color-text-subtle, #475569);
  font-weight: 600;
}

.bp_build_metadata_link {
  color: inherit;
  text-decoration: underline;
  text-decoration-style: dotted;
  text-underline-offset: 0.12em;
}

.bp_build_metadata_link:hover {
  text-decoration-style: solid;
}

.bp_build_metadata_commit {
  padding: 0.02rem 0.22rem;
  border: 1px solid var(--bp-color-border-soft, #e2e8f0);
  border-radius: 0.25rem;
  background: var(--bp-color-surface-muted, #f8fafc);
  color: var(--bp-color-text-strong, #0f172a);
  font-size: 0.86em;
}

.bp_build_metadata_commit_link {
  text-decoration: none;
}

.bp_build_metadata_commit_link:hover .bp_build_metadata_commit {
  border-color: var(--bp-color-link, #2563eb);
}

.bp_build_metadata_subject {
  overflow-wrap: anywhere;
}

@media (max-width: 640px) {
  .bp_build_metadata {
    justify-content: flex-start;
  }
}
"##

def buildMetadataHtmlAssets : HtmlAssets :=
  { extraCss := [buildMetadataCss] }

def blueprintBlockHtmlAssets : HtmlAssets :=
  { extraCss := Informal.Block.Assets.blockCssAssets }

def blueprintHtmlAssets : HtmlAssets :=
  Verso.Genre.Manual.highlightAssets
    |>.combine blueprintBlockHtmlAssets
    |>.combine buildMetadataHtmlAssets
    |>.combine Informal.ExternalMarkupRender.htmlAssets

def pageRuntimeModuleFilename : String := "blueprint-page-runtime.mjs"

private def blueprintPageRuntimeHead : Verso.Output.Html :=
  html%{<script type="module" src={"-verso-data/" ++ pageRuntimeModuleFilename}></script>}

private def blueprintCspExtraScriptSources :
    Array Verso.Output.Html.ContentSecurityPolicy.Source :=
  match Verso.Output.Html.ContentSecurityPolicy.Host.ofString "cdn.jsdelivr.net" with
  | .ok host => #[{ scheme := some .https, host }]
  | .error _ => #[]

private def withBlueprintContentSecurityPolicy
    (csp : Verso.Output.Html.ContentSecurityPolicy.Config) :
    Verso.Output.Html.ContentSecurityPolicy.Config :=
  let extra := blueprintCspExtraScriptSources.foldl (init := csp.extraScriptSources) fun acc src =>
    if acc.contains src then acc else acc.push src
  { csp with
    allowWebAssemblyCompilation := true
    extraScriptSources := extra }

def withBuildMetadataAssets (config : RenderConfig := {}) : RenderConfig :=
  let htmlConfig := config.toHtmlConfig
  let htmlAssets := htmlConfig.toHtmlAssets.combine buildMetadataHtmlAssets
  { config with
    toHtmlConfig := {
      htmlConfig with
      toHtmlAssets := htmlAssets
      contentSecurityPolicy := withBlueprintContentSecurityPolicy htmlConfig.contentSecurityPolicy
    }
  }

def withBlueprintAssets (config : RenderConfig := {}) : RenderConfig :=
  let htmlConfig := config.toHtmlConfig
  let htmlAssets := htmlConfig.toHtmlAssets.combine blueprintHtmlAssets
  { config with
    toHtmlConfig := {
      htmlConfig with
      toHtmlAssets := htmlAssets
      contentSecurityPolicy := withBlueprintContentSecurityPolicy htmlConfig.contentSecurityPolicy
      extraHead := VersoBlueprint.Html.pushIfRenderedMissing htmlConfig.extraHead
        blueprintPageRuntimeHead
    }
  }

structure GitCommitMetadata where
  commit : String
  subject : String
  repositoryUrl : Option String := none
  commitUrl : Option String := none
deriving Inhabited, Repr

structure PackageMetadata where
  version : String
  repositoryUrl : Option String := none
  commitUrl : Option String := none
deriving Inhabited, Repr

structure BuildMetadata where
  compiledAt : String
  commit : String
  subject : String
  projectRepositoryUrl : Option String := none
  projectCommitUrl : Option String := none
  leanToolchain : String
  blueprintVersion : String
  blueprintRepositoryUrl : Option String := none
  blueprintCommitUrl : Option String := none
  mathlibVersion : Option String := none
  mathlibRepositoryUrl : Option String := none
  mathlibCommitUrl : Option String := none
  upstreamBlueprint : Option GitCommitMetadata := none
deriving Inhabited, Repr

private def unknownMetadataValue : String := "unknown"

private def outputDirNameForMode : Mode → String
  | .single => "html-single"
  | .multi => "html-multi"

private def outDirForMode (cfg : Verso.Genre.Manual.Config) (mode : Mode) : System.FilePath :=
  cfg.destination / outputDirNameForMode mode

private def htmlModeDescription : Mode → String
  | .single => "single-page"
  | .multi => "multi-page"

private def elapsedMsText (ms : Nat) : String :=
  s!"{ms}ms"

private def writeBuildProgress (message : String) : IO Unit := do
  IO.println s!"Blueprint: {message}"
  (← IO.getStdout).flush

private def logBuildProgress (verbose : Bool) (message : String) : IO Unit := do
  if verbose then
    writeBuildProgress message

private def storedEntryCountText (count : Nat) : String :=
  if count == 1 then
    "1 stored entry"
  else
    s!"{count} stored entries"

private def withTimedBuildProgress
    {m : Type → Type} [Monad m] [MonadLiftT BaseIO m] [MonadLiftT IO m] {α : Type}
    (verbose : Bool) (label : String) (action : m α) : m α := do
  if !verbose then
    action
  else
    liftM (m := m) <| writeBuildProgress s!"starting {label}"
    let start ← liftM (m := m) IO.monoMsNow
    let result ← action
    let finish ← liftM (m := m) IO.monoMsNow
    liftM (m := m) <|
      writeBuildProgress s!"finished {label} in {elapsedMsText (finish - start)}"
    pure result

private structure LeanCodePreviewTiming where
  key : String
  kind : String
  totalMs : Nat
  renderMs : Nat
  blankCheckMs : Nat
  metadataMs : Nat
  storeMs : Nat

private structure LeanCodePreviewTimingTotals where
  count : Nat := 0
  totalMs : Nat := 0
  renderMs : Nat := 0
  blankCheckMs : Nat := 0
  metadataMs : Nat := 0
  storeMs : Nat := 0

private def LeanCodePreviewTimingTotals.push
    (totals : LeanCodePreviewTimingTotals) (timing : LeanCodePreviewTiming) :
    LeanCodePreviewTimingTotals :=
  { count := totals.count + 1
    totalMs := totals.totalMs + timing.totalMs
    renderMs := totals.renderMs + timing.renderMs
    blankCheckMs := totals.blankCheckMs + timing.blankCheckMs
    metadataMs := totals.metadataMs + timing.metadataMs
    storeMs := totals.storeMs + timing.storeMs }

private def leanCodePreviewTimingKind (entry : Informal.LeanCodePreview.Entry) : String :=
  match entry.source with
  | .inlineBlocks .. => "inline"
  | .externalDecl .. => "external"

private def describeLeanCodePreviewTiming
    (label : String) (totals : LeanCodePreviewTimingTotals) : String :=
  s!"{label}: {totals.count} entries, total {elapsedMsText totals.totalMs} " ++
    s!"(render {elapsedMsText totals.renderMs}, blank {elapsedMsText totals.blankCheckMs}, " ++
    s!"metadata {elapsedMsText totals.metadataMs}, store {elapsedMsText totals.storeMs})"

private def logLeanCodePreviewTimings
    (verbose : Bool) (timings : Array LeanCodePreviewTiming) : IO Unit := do
  if !verbose then
    return
  let (inlineTotals, externalTotals) :=
    timings.foldl
      (init := (({} : LeanCodePreviewTimingTotals), ({} : LeanCodePreviewTimingTotals)))
      fun (inlineTotals, externalTotals) timing =>
        if timing.kind == "inline" then
          (inlineTotals.push timing, externalTotals)
        else
          (inlineTotals, externalTotals.push timing)
  logBuildProgress true <|
    "Lean code preview preparation: " ++
      describeLeanCodePreviewTiming "inline" inlineTotals ++ "; " ++
      describeLeanCodePreviewTiming "external" externalTotals
  let slowest := timings.qsort (fun a b => a.totalMs > b.totalMs)
  for timing in slowest.extract 0 (Nat.min 5 slowest.size) do
    logBuildProgress true <|
      s!"slow Lean code preview: {timing.totalMs}ms " ++
      s!"(render {timing.renderMs}ms, blank {timing.blankCheckMs}ms, " ++
      s!"metadata {timing.metadataMs}ms, store {timing.storeMs}ms), " ++
      s!"{timing.kind}, {timing.key}"

/--
Non-visual cache body for a semantic block whose only visible payload is an
associated Lean-code panel. Browser cache readers reject empty HTML strings, so
code-only nodes use an explicit inert fragment as their block body.
-/
private def codeOnlyBlockPreviewHtml : Output.Html :=
  .element "span" #[("class", "bp_code_only_preview_body"), ("aria-hidden", "true")] .empty

private def callbackLogger (logError : String → IO Unit) : Verso.Logger IO where
  log severity text loc := do
    let msg := Verso.LogMessage.format { severity, text, loc }
    match severity with
    | .error => logError msg
    | .warning => IO.eprintln msg
  errors := pure #[]
  warnings := pure #[]

private def readTrimmedFile? (path : System.FilePath) : IO (Option String) := do
  try
    unless ← path.pathExists do
      return none
    let text := (← IO.FS.readFile path).trimAscii.toString
    if text.isEmpty then
      pure none
    else
      pure (some text)
  catch _ =>
    pure none

private def gitCommitMetadataAt? (dir : System.FilePath) : IO (Option GitCommitMetadata) := do
  let some commit ← Git.shortCommitAt? dir
    | return none
  let subject ← Git.subjectAt? dir
  let repositoryUrl ← Git.repositoryUrlAt? dir
  let commitUrl := Git.commitUrl? repositoryUrl (← Git.fullCommitAt? dir)
  pure <| some {
    commit
    subject := subject.getD unknownMetadataValue
    repositoryUrl
    commitUrl
  }

private def readLeanToolchain : IO String := do
  let cwd ← IO.currentDir
  match ← readTrimmedFile? (cwd / "lean-toolchain") with
  | some toolchain => pure toolchain
  | none =>
      pure <| (← Process.runTrimmedCommand? "lean" #["--version"]).getD unknownMetadataValue

private def readLakeManifestJson? : IO (Option Json) := do
  let cwd ← IO.currentDir
  try
    unless ← (cwd / "lake-manifest.json").pathExists do
      return none
    match Json.parse (← IO.FS.readFile (cwd / "lake-manifest.json")) with
    | .ok json => pure (some json)
    | .error _ => pure none
  catch _ =>
    pure none

private def jsonStringField? (json : Json) (field : String) : Option String :=
  match json.getObjValAs? String field with
  | .ok value => some value
  | .error _ => none

private def manifestPackages? (json : Json) : Option (Array Json) :=
  match json.getObjVal? "packages" with
  | .ok (.arr packages) => some packages
  | _ => none

private def manifestPackageByName? (manifest : Json) (names : Array String) : Option Json := do
  let packages ← manifestPackages? manifest
  packages.find? fun pkg =>
    match jsonStringField? pkg "name" with
    | some name => names.any (· == name)
    | none => false

private def shortRev (rev : String) : String :=
  if rev.length <= 12 then rev else (rev.take 12).copy

private def versionFromManifestPackage? (pkg : Json) : Option String :=
  match jsonStringField? pkg "rev" with
  | some rev =>
      let rev := shortRev rev
      match jsonStringField? pkg "inputRev" with
      | some inputRev =>
          if inputRev == rev then
            some rev
          else
            some s!"{inputRev}@{rev}"
      | none => some rev
  | none => none

private def packageMetadataFromPathPackage? (pkg : Json) : IO (Option PackageMetadata) := do
  let some dir := jsonStringField? pkg "dir"
    | return none
  let cwd ← IO.currentDir
  let packageDir := (cwd / dir).normalize
  let some version ← Git.shortCommitAt? packageDir
    | return none
  let repositoryUrl ← Git.repositoryUrlAt? packageDir
  let commitUrl := Git.commitUrl? repositoryUrl (← Git.fullCommitAt? packageDir)
  pure <| some { version, repositoryUrl, commitUrl }

private def packageMetadataFromGitPackage? (pkg : Json) : Option PackageMetadata := do
  let version ← versionFromManifestPackage? pkg
  let repositoryUrl :=
    match jsonStringField? pkg "url" with
    | some url => Git.githubRepositoryUrl? url
    | none => none
  let commitUrl := Git.commitUrl? repositoryUrl (jsonStringField? pkg "rev")
  some { version, repositoryUrl, commitUrl }

private def packageMetadata? (manifest : Json) (names : Array String) : IO (Option PackageMetadata) := do
  let some pkg := manifestPackageByName? manifest names
    | return none
  match packageMetadataFromGitPackage? pkg with
  | some metadata => pure (some metadata)
  | none => packageMetadataFromPathPackage? pkg

private def gitPackageMetadataAt (dir : System.FilePath) : IO PackageMetadata := do
  let version ← Git.shortCommitAt? dir
  let repositoryUrl ← Git.repositoryUrlAt? dir
  let commitUrl := Git.commitUrl? repositoryUrl (← Git.fullCommitAt? dir)
  pure {
    version := version.getD unknownMetadataValue
    repositoryUrl
    commitUrl
  }

private def readBlueprintPackage (manifest? : Option Json) : IO PackageMetadata := do
  match manifest? with
  | some manifest =>
      match ← packageMetadata? manifest #["VersoBlueprint", "verso-blueprint"] with
      | some metadata => pure metadata
      | none => gitPackageMetadataAt (← IO.currentDir)
  | none => gitPackageMetadataAt (← IO.currentDir)

private def readMathlibPackage? (manifest? : Option Json) : IO (Option PackageMetadata) := do
  match manifest? with
  | some manifest => packageMetadata? manifest #["mathlib", "Mathlib"]
  | none => pure none

private def tomlQuotedValue? (line key : String) : Option String :=
  let line := line.trimAscii.toString
  match line.splitOn "=" with
  | lhs :: rhsParts =>
      if lhs.trimAscii.toString != key then
        none
      else
        let rhs := (String.intercalate "=" rhsParts).trimAscii.toString
        match rhs.splitOn "\"" with
        | "" :: value :: _ => some value
        | _ => none
  | _ => none

private def firstTomlQuotedValue? (lines : List String) (key : String) : Option String :=
  match lines with
  | [] => none
  | line :: lines =>
      match tomlQuotedValue? line key with
      | some value => some value
      | none => firstTomlQuotedValue? lines key

private def readHarnessFormalizationPath? : IO (Option String) := do
  let cwd ← IO.currentDir
  match ← readTrimmedFile? (cwd / "verso-harness.toml") with
  | some text => pure <| firstTomlQuotedValue? (text.splitOn "\n") "formalization_path"
  | none => pure none

private def readUpstreamBlueprint? : IO (Option GitCommitMetadata) := do
  let cwd ← IO.currentDir
  let some upstreamPath ← readHarnessFormalizationPath?
    | return none
  let upstreamDir := (cwd / upstreamPath).normalize
  unless ← upstreamDir.pathExists do
    return none
  match (← Git.toplevelAt? cwd), (← Git.toplevelAt? upstreamDir) with
  | some projectRoot, some upstreamRoot =>
      if projectRoot == upstreamRoot then
        return none
  | _, _ => pure ()
  gitCommitMetadataAt? upstreamDir

def readBuildMetadata : IO BuildMetadata := do
  let cwd ← IO.currentDir
  let manifest? ← readLakeManifestJson?
  let compiledAt ← Process.runTrimmedCommand? "date" #["-u", "+%Y-%m-%dT%H:%M:%SZ"]
  let commit ← Git.shortCommitAt? cwd
  let subject ← Git.subjectAt? cwd
  let projectRepositoryUrl ← Git.repositoryUrlAt? cwd
  let projectCommitUrl := Git.commitUrl? projectRepositoryUrl (← Git.fullCommitAt? cwd)
  let leanToolchain ← readLeanToolchain
  let blueprintPackage ← readBlueprintPackage manifest?
  let mathlibPackage? ← readMathlibPackage? manifest?
  let upstreamBlueprint ← readUpstreamBlueprint?
  pure {
    compiledAt := compiledAt.getD unknownMetadataValue
    commit := commit.getD unknownMetadataValue
    subject := subject.getD unknownMetadataValue
    projectRepositoryUrl
    projectCommitUrl
    leanToolchain
    blueprintVersion := blueprintPackage.version
    blueprintRepositoryUrl := blueprintPackage.repositoryUrl
    blueprintCommitUrl := blueprintPackage.commitUrl
    mathlibVersion := mathlibPackage?.map (·.version)
    mathlibRepositoryUrl := mathlibPackage?.bind (·.repositoryUrl)
    mathlibCommitUrl := mathlibPackage?.bind (·.commitUrl)
    upstreamBlueprint
  }

private def buildMetadataLabelHtml (label : String) (href? : Option String) : Output.Html :=
  match href? with
  | some href =>
      Lean.Html.element "a"
        #[("class", "bp_build_metadata_label bp_build_metadata_link"), ("href", href)]
        (VersoBlueprint.Html.text label)
  | none =>
      Lean.Html.element "span" #[("class", "bp_build_metadata_label")] (VersoBlueprint.Html.text label)

private def buildMetadataCodeHtml (value : String) (href? : Option String) : Output.Html :=
  let code := Lean.Html.element "code" #[("class", "bp_build_metadata_commit")] (VersoBlueprint.Html.text value)
  match href? with
  | some href =>
      Lean.Html.element "a" #[("class", "bp_build_metadata_commit_link"), ("href", href)] code
  | none => code

def buildMetadataHtml (metadata : BuildMetadata) : Output.Html :=
  html%{
    <div class="bp_build_metadata" aria-label="Build metadata">
      <span class="bp_build_metadata_item">
        <span class="bp_build_metadata_label">Compiled</span>
        <span class="bp_build_metadata_value">{VersoBlueprint.Html.text metadata.compiledAt}</span>
      </span>
      <span class="bp_build_metadata_item">
        {buildMetadataLabelHtml "Project" metadata.projectRepositoryUrl}
        {buildMetadataCodeHtml metadata.commit metadata.projectCommitUrl}
        <span class="bp_build_metadata_subject">{VersoBlueprint.Html.text metadata.subject}</span>
      </span>
      <span class="bp_build_metadata_item">
        <span class="bp_build_metadata_label">Lean</span>
        <span class="bp_build_metadata_value">{VersoBlueprint.Html.text metadata.leanToolchain}</span>
      </span>
      <span class="bp_build_metadata_item">
        {buildMetadataLabelHtml "VersoBlueprint" metadata.blueprintRepositoryUrl}
        {buildMetadataCodeHtml metadata.blueprintVersion metadata.blueprintCommitUrl}
      </span>
      {if let some upstream := metadata.upstreamBlueprint then
        html%{<span class="bp_build_metadata_item">
            {buildMetadataLabelHtml "Upstream" upstream.repositoryUrl}
            {buildMetadataCodeHtml upstream.commit upstream.commitUrl}
            <span class="bp_build_metadata_subject">{VersoBlueprint.Html.text upstream.subject}</span>
          </span>}
        else .empty}
      {if let some mathlibVersion := metadata.mathlibVersion then
        html%{<span class="bp_build_metadata_item">
            {buildMetadataLabelHtml "Mathlib" metadata.mathlibRepositoryUrl}
            {buildMetadataCodeHtml mathlibVersion metadata.mathlibCommitUrl}
          </span>}
        else .empty}
    </div>
  }

def buildMetadataHtmlString (metadata : BuildMetadata) : String :=
  Lean.Html.render <| buildMetadataHtml metadata

def insertBuildMetadataHtml? (html metadataHtml : String) : Option String :=
  if html.contains "class=\"bp_build_metadata\"" then
    some html
  else
    let titlePageMarker := "<div class=\"titlepage\">"
    let h1CloseMarker := "</h1>"
    match html.splitOn titlePageMarker with
    | before :: titlePagePart :: titlePageRest =>
        let afterTitlePage := String.intercalate titlePageMarker (titlePagePart :: titlePageRest)
        match afterTitlePage.splitOn h1CloseMarker with
        | titleHtml :: afterTitle :: afterTitleRest =>
            some <|
              before ++ titlePageMarker ++ titleHtml ++ h1CloseMarker ++ "\n" ++ metadataHtml ++
                String.intercalate h1CloseMarker (afterTitle :: afterTitleRest)
        | _ => none
    | _ => none

private def writeBuildMetadataHtml
    (metadata : BuildMetadata)
    (path : System.FilePath) : BuildLogT IO Unit := do
  unless ← path.pathExists do
    Verso.reportError s!"Blueprint build metadata: missing root page {path}"
    return
  let html ← IO.FS.readFile path
  match insertBuildMetadataHtml? html (buildMetadataHtmlString metadata) with
  | some html => IO.FS.writeFile path html
  | none => Verso.reportError s!"Blueprint build metadata: could not find title page heading in {path}"

def manifestFilename : String := "blueprint-manifest.json"

def htmlCacheFilename : String := "blueprint-html-cache.json"

def declSnippetSubdir : String := "snippets"

def manifestInternalSchemaVersionField : String := "vbpInternalSchemaVersion"

def manifestRegenerationHint : String :=
  "run `lake exe vbp build` to regenerate generated data with this VBP version"

def graphCoreModuleFilename : String := "blueprint-graph-core.mjs"

def previewCoreModuleFilename : String := "blueprint-preview-core.mjs"

def previewRuntimeModuleDirname : String := "Commands"

-- Keep this module rebuilt when the bundled browser modules change.
private def graphCoreModuleMjs : String := include_str "blueprint-graph-core.mjs"

private def previewCoreModuleMjs : String := include_str "blueprint-preview-core.mjs"

private def pageRuntimeModuleMjs : String := include_str "blueprint-page-runtime.mjs"

private def pageUiVirModuleMjs : String := include_str "Commands/page-ui-vir.mjs"

private def graphRuntimeCoreModuleMjs : String := include_str "Commands/graph-runtime-core.mjs"

private def graphRuntimeModuleMjs : String := include_str "Commands/graph.mjs"

private def graphRuntimeIdModuleMjs : String := include_str "Commands/graph-runtime-id.mjs"

private def previewRuntimeBaseModuleFilename : String := "preview-runtime-base.mjs"

private def previewRuntimeDataModuleFilename : String := "preview-runtime-data.mjs"

private def previewRuntimeRenderModuleFilename : String := "preview-runtime-render.mjs"

private def previewRuntimeSourceMetadataModuleFilename : String := "preview-runtime-source-metadata.mjs"

private def previewRuntimeHydrationModuleFilename : String := "preview-runtime-hydration.mjs"

private def previewRuntimeApiModuleFilename : String := "preview-runtime-api.mjs"

private def previewRuntimeBaseModuleMjs : String := include_str "Commands/preview-runtime-base.mjs"

private def previewRuntimeDataModuleMjs : String := include_str "Commands/preview-runtime-data.mjs"

private def previewRuntimeRenderModuleMjs : String := include_str "Commands/preview-runtime-render.mjs"

private def previewRuntimeSourceMetadataModuleMjs : String := include_str "Commands/preview-runtime-source-metadata.mjs"

private def previewRuntimeHydrationModuleMjs : String := include_str "Commands/preview-runtime-hydration.mjs"

private def previewRuntimeApiModuleMjs : String := include_str "Commands/preview-runtime-api.mjs"

private def virClientModuleMjs : String := include_str "Commands/blueprint-vir-client.mjs"

private def reactHostModuleMjs : String := include_str "Commands/blueprint-react-host.mjs"

private def previewRuntimeSnippetsModuleMjs : String := include_str "Commands/preview-runtime-snippets.mjs"

private def manifestResolverModuleMjs : String := include_str "Commands/manifest-resolver.mjs"

private def previewRuntimeModules : Array (String × String) := #[
  (previewRuntimeBaseModuleFilename, previewRuntimeBaseModuleMjs),
  (previewRuntimeDataModuleFilename, previewRuntimeDataModuleMjs),
  (previewRuntimeRenderModuleFilename, previewRuntimeRenderModuleMjs),
  (previewRuntimeSourceMetadataModuleFilename, previewRuntimeSourceMetadataModuleMjs),
  (previewRuntimeHydrationModuleFilename, previewRuntimeHydrationModuleMjs),
  (previewRuntimeApiModuleFilename, previewRuntimeApiModuleMjs),
  ("preview-runtime-snippets.mjs", previewRuntimeSnippetsModuleMjs),
  ("page-ui-vir.mjs", pageUiVirModuleMjs),
  ("blueprint-vir-client.mjs", virClientModuleMjs),
  ("blueprint-react-host.mjs", reactHostModuleMjs),
  ("manifest-resolver.mjs", manifestResolverModuleMjs)
]

private def pageRuntimeModules : Array (String × String) := #[
  (pageRuntimeModuleFilename, pageRuntimeModuleMjs),
  ("Commands/graph-runtime-core.mjs", graphRuntimeCoreModuleMjs),
  ("Commands/graph.mjs", graphRuntimeModuleMjs),
  ("Commands/graph-runtime-id.mjs", graphRuntimeIdModuleMjs)
]

private def writeDataFile (dataDir : System.FilePath) (relativePath contents : String) : IO Unit := do
  let path := dataDir / relativePath
  IO.FS.createDirAll (path.parent.getD ".")
  IO.FS.writeFile path contents

private def writePageRuntimeModules (dataDir : System.FilePath) : IO Unit := do
  for module in pageRuntimeModules do
    writeDataFile dataDir module.fst module.snd

private def writePreviewRuntimeModules (dataDir : System.FilePath) : IO Unit := do
  let runtimeDir := dataDir / previewRuntimeModuleDirname
  IO.FS.createDirAll runtimeDir
  for module in previewRuntimeModules do
    IO.FS.writeFile (runtimeDir / module.fst) module.snd

/-- Write the private browser runtime under `-verso-data/`. -/
public def writeBlueprintRuntimeModules (dataDir : System.FilePath) : IO Unit := do
  IO.FS.createDirAll dataDir
  IO.FS.writeFile (dataDir / graphCoreModuleFilename) graphCoreModuleMjs
  IO.FS.writeFile (dataDir / previewCoreModuleFilename) previewCoreModuleMjs
  writePageRuntimeModules dataDir
  writePreviewRuntimeModules dataDir
  let site ← IO.ofExcept <|
    (VersoBlueprintVir.resources.forSite "vir").mapError reprStr
  unless site.programPacks.size == 1 do
    throw <| IO.userError "Blueprint clients require exactly one VIR program"
  for file in site.files do
    let path := dataDir / file.path
    IO.FS.createDirAll (path.parent.getD dataDir)
    IO.FS.writeBinFile path file.bytes
  let config := Json.mkObj [
    ("runtimeModule", toJson ("../" ++ site.runtimeModule)),
    ("runtimeManifest", toJson ("../" ++ site.runtimeManifest)),
    ("programPack", toJson ("../" ++ site.programPacks[0]!)),
    ("entries", Json.mkObj [
      ("externalMarkup", toJson (`VersoBlueprint.ExternalMarkup.selectMarkup).toString),
      ("htmlId", toJson (`VersoBlueprint.HtmlId.encode).toString),
      -- Browser-only bindings must not enter the native generator's imports.
      ("manifestCodeGroup", toJson "VersoBlueprint.Manifest.codeGroup"),
      ("manifestResolveLabel", toJson "VersoBlueprint.Manifest.resolveLabel"),
      ("manifestResolveDeclaration", toJson "VersoBlueprint.Manifest.resolveDeclaration"),
      ("manifestInspectSource", toJson "VersoBlueprint.Manifest.inspectSource")])]
  writeDataFile dataDir "Commands/blueprint-vir.mjs" ("export default " ++ config.compress ++ ";\n")

inductive EntryKind where
  | block
  | leanDecl
  | inlineLeanCode
  | citation
  | externalMarkup
deriving Inhabited, Repr, BEq, ToJson, FromJson

/--
Stable human-facing string form for Blueprint labels.

String-authored labels are stored as simple Lean names so that semantic APIs can
still use `Name`, but Lean's pretty printer quotes punctuation-heavy components.
This projection keeps those authored labels usable by generated clients without
requiring them to parse Lean pretty-name syntax.
-/
def labelString : Name → String := Data.Label.publicString

/-- Manifest-owned related informal node metadata for slide and tooling consumers. -/
structure RelatedEntry where
  /-- Informal label for the related node. -/
  label : Name
  /-- Resolved display title for the related node. -/
  title : String
  /-- Canonical link target for the related informal node, if available. -/
  href : Option String := none
  /-- Manifest/cache-backed preview key for this related node, if available. -/
  previewKey : Option Informal.PreviewKey := none
  /-- Facet-bound origin and intent of each dependency connecting these nodes. -/
  dependencies : Array Relation.Dependency := #[]
deriving Inhabited, Repr, ToJson

private def jsonObjValAsD [FromJson α] (json : Json) (field : String) (fallback : α) :
    Except String α :=
  match json.getObjVal? field with
  | .ok value => fromJson? value
  | .error _ => pure fallback

instance : FromJson RelatedEntry where
  fromJson? json := do
    let label ← json.getObjValAs? Name "label"
    let title ← json.getObjValAs? String "title"
    let href ← jsonObjValAsD json "href" (none : Option String)
    let previewKey ← jsonObjValAsD json "previewKey" (none : Option Informal.PreviewKey)
    let dependencies ← json.getObjValAs? (Array Relation.Dependency) "dependencies"
    pure { label, title, href, previewKey, dependencies }

/-- Manifest-owned group metadata shared by all informal nodes in the group. -/
structure GroupRelation where
  /-- Parent/group label. -/
  label : Name
  /-- Resolved group title, or the parent label when no group declaration exists. -/
  title : String
  /-- Whether a matching `:::group` declaration was present. -/
  declared : Bool := false
  /-- Traversal-ordered statement members in this group. -/
  entries : Array RelatedEntry := #[]
deriving Inhabited, Repr, ToJson, FromJson

/--
Semantic preview entry consumed by generated renderers and custom tools.

This is the authoritative home for portable Blueprint facts: labels, facets,
titles, hrefs, relations, code associations, ownership, tags, and other
metadata. Do not add rendered HTML bodies here; put reusable presentation in
`HtmlCache.Entry` and join it to this semantic entry by `key` at render time.
-/
structure Entry extends Informal.BlockMetadata where
  /-- Composite manifest lookup key for this target family. -/
  key : String
  /-- Manifest target family. -/
  targetKind : EntryKind
  /-- Authored/display label text, preserving string-authored punctuation without pretty-name quoting. -/
  authoredLabel : String := labelString label
  /-- Which preview variant this entry contains; non-block entries use `statement`. -/
  facet : PreviewCache.Facet
  /-- Kind (definition, proposition, lemma, theorem, corollary). -/
  kind : Option Informal.Data.NodeKind := none
  /-- Resolved display title for this manifest entry. -/
  title : String
  /--
  Structured heading caption for renderers that need to lay out the title. A
  proof's caption and label name its statement, as in "Proof of Theorem 1".
  -/
  displayCaption : Option String := none
  /-- Structured heading label or number for renderers that need to lay out the title. -/
  displayLabel : Option String := none
  /-- Canonical link target for the rendered informal node. -/
  href : Option String := none
  /-- Source location lookup result for this manifest entry. -/
  sourceLocation : Informal.Data.SourceLocationResult :=
    Informal.Data.SourceLocationResult.unavailable "source location unavailable for this manifest entry"
  /-- Resolved display title for the parent/group, if any. -/
  parentTitle : Option String := none
  /-- Manifest/cache-backed preview keys for Lean code previews associated with this entry. -/
  leanCodePreviewKeys : Array String := #[]
  /-- This facet has no prose/witness body; hover readers compose its associated
  Lean cache fragments instead of displaying the inert block-body fragment. -/
  codeOnlyPreview : Bool := false
  /-- This preview body was rendered from external source markup rather than native Verso prose. -/
  sourceBackedPreview : Bool := false
  /-- The default standalone preview selected after all resource bodies are rendered. -/
  defaultPreview : Bool := false
  /-- Canonical Lean code data associated with this informal node, if any. -/
  codeData : Option Informal.BlockCodeData := none
  /-- Ordered declaration occurrences. External declaration entries have one row.
  Code-only groups use these rows only when every member is external. An empty
  array selects the normal HTML path for other previews, including mixed groups. -/
  declPopupItems : Array VersoBlueprint.DeclSnippet.DeclPopupItem := #[]
  /--
  Issue number derived from `issueUrl` when its trailing path segment is numeric.
  The manifest builder populates it; `issueUrl` stays authoritative, and an entry
  built any other way may leave it `none` even when the URL carries a number.
  -/
  issueNumber : Option Nat := none
  /-- Whether the canonical proof shell is collapsed when this is a proof entry. -/
  foldProofBlock : Bool := false
  /-- Whether the associated Lean code panel is collapsed for this canonical traversal entry. -/
  foldCodeBlock : Bool := false
  /-- Whether this entry's relation popups open on hover rather than on click. -/
  relationPanelsOpenOnHover : Bool := false
  /-- Raw external markup attachments keyed by language and slot. -/
  externalMarkup : Array Informal.Data.ExternalMarkup := #[]
  /-- Original-source provenance attached to this entry. Lean entries may aggregate several nodes. -/
  sources : Array Informal.Source.Ref := #[]
  /-- Informal nodes used by this entry, with facet-bound dependency facts and preview keys. -/
  uses : Array RelatedEntry := #[]
  /-- Informal statement nodes that depend on this entry, with dependency axes and preview keys. -/
  usedBy : Array RelatedEntry := #[]
deriving Inhabited, Repr, ToJson, FromJson

/-- Related dependencies that belong to this manifest entry's selected facet. -/
def Entry.usesForFacet (entry : Entry) : Array RelatedEntry :=
  entry.uses.filterMap fun related =>
    let dependencies := related.dependencies.filter (·.facet == entry.facet)
    if dependencies.isEmpty then none else some { related with dependencies }

/-- Primary source ref for internal block-rendering paths that still accept one source attachment. -/
def Entry.primarySource? (entry : Entry) : Option Informal.Source.Ref :=
  entry.sources[0]?

/-- Convert manifest entry metadata to the shared informal block model. -/
def Entry.blockData (entry : Entry) (assessment : Option Validation.NodeAssessment := none)
    (realizations : Informal.RealizationDisplay.Node := {})
    (completion : Option Realizations.Assessment.Completion.Counts := none) : Informal.BlockData := {
  completion
  assessment
  realizations
  toBlockMetadata := entry.toBlockMetadata
  kind := entry.kind.getD .theorem
  role := if entry.facet == .proof then .proof else .authoredStatement
  codeData := entry.codeData
  sourceRef := entry.primarySource?
  sourceLocation := entry.sourceLocation
  foldProofBlock := entry.foldProofBlock
  foldCodeBlock := entry.foldCodeBlock
  relationPanelsOpenOnHover := entry.relationPanelsOpenOnHover
  count := 0
}

/--
Heading text for manifest-backed block rendering.

The optional override is used by embedding surfaces such as slides that want a
local display label without mutating the manifest entry.
-/
def Entry.heading (entry : Entry) (displayLabelOverride? : Option String := none) :
    BlockHeading :=
  let kindText :=
    match entry.kind with
    | some kind => toString kind
    | none => "Blueprint"
  let caption := (entry.displayCaption.getD kindText).trimAscii.toString
  let fallbackLabel := entry.label.toString
  let displayLabel := ((displayLabelOverride? <|> entry.displayLabel).getD fallbackLabel).trimAscii.toString
  { caption, displayLabel }

/-- Display information independent of a rendered preview resource. -/
structure NodeOccurrenceMetadata extends Informal.BlockMetadata where
  authoredLabel : String := labelString label
  kind : Option Informal.Data.NodeKind := none
  title : String
  href : Option String := none
  parentTitle : Option String := none
  uses : Array RelatedEntry := #[]
  usedBy : Array RelatedEntry := #[]
  deriving Inhabited, Repr, ToJson, FromJson

def Entry.nodeMetadata (entry : Entry) : NodeOccurrenceMetadata := {
  toBlockMetadata := entry.toBlockMetadata
  authoredLabel := entry.authoredLabel
  kind := entry.kind
  title := entry.title
  href := entry.href
  parentTitle := entry.parentTitle
  uses := entry.uses
  usedBy := entry.usedBy
}

/-- One included label and its independently captured assessment. A resource
supplies its display metadata when present; an occurrence without a resource
retains its own metadata and has no preview key. -/
structure NodeRow where
  label : Name
  primaryKey : Option String := none
  bodyless : Option NodeOccurrenceMetadata := none
  assessment : Option Validation.NodeAssessment
  completion : Option Realizations.Assessment.Completion.Counts := none
  /-- The node's realizations and their links, shaped for display. -/
  realizations : Informal.RealizationDisplay.Node := {}
  deriving Inhabited, Repr, ToJson, FromJson

structure File where
  /-- Included Blueprint labels, independent of graph blocks and preview multiplicity. -/
  nodes : Array NodeRow := #[]
  /-- Progress across the entire blueprint, including off-site requests. -/
  completion : Option Realizations.Assessment.Completion.Progress := none
  /-- Exact captured frontier, including helpers without a rendered row. -/
  frontier : Informal.Frontier.Snapshot := {}
  /--
  Internal generated-data schema marker for VBP tooling; not part of the public
  interface.
  -/
  vbpInternalSchemaVersion : Nat := manifestInternalSchemaVersion
  /--
  Semantic manifest entries keyed by `PreviewCache`, `externalMarkupEntryKey`,
  Lean preview key, or citation key.
  -/
  previews : Array Entry := #[]
  /--
  Group metadata keyed by `GroupRelation.label`. Entries refer to this catalog
  through `Entry.parent`; each group stores its statement members once.
  -/
  groups : Array GroupRelation := #[]
  /--
  Public graph data captured from rendered `{blueprint_graph}` blocks.

  These entries share the same schema as the page-embedded graph data used by
  the browser runtime.
  -/
  graphs : Array Informal.Graph.GraphData := #[]
  /-- Original source documents referenced by source provenance entries. -/
  sourceDocuments : Array Informal.Source.Document := #[]
  /-- Project-wide TeX macro prelude shared by math formulas in this site. -/
  texPrelude : String := ""
deriving Inhabited, Repr, ToJson, FromJson

/-
Rendered-fragment cache paired with the semantic preview manifest.

This namespace owns presentation artifacts only: opaque rendered fragments
and the Verso hover payloads referenced by those fragments. Semantic facts that
custom consumers may need to query belong in `PreviewManifest.Entry`, not in
HTML attributes or text that consumers would need to scrape from cached markup.
-/
namespace HtmlCache

/--
First hover id reserved for cache-rendered fragments.

Verso writes page-local hover tables after rendering the main document. Cache
fragments are rendered separately and then merged into that table, so their ids
must live outside the normal small page-local range unless the HTML fragments are
structurally remapped. Keeping a reserved range preserves normal
`data-verso-hover` markup without duplicating hover payloads into each fragment.
-/
def hoverIdStart : Nat := 1000000

structure HoverDoc where
  /-- Numeric `data-verso-hover` id reserved for a cached rendered fragment. -/
  id : Nat
  /-- Rendered hover payload HTML for this id. -/
  html : String
deriving Inhabited, Repr, ToJson, FromJson

structure Entry where
  /-- Composite preview lookup key for this rendered fragment. -/
  key : String
  /--
  Opaque already-rendered HTML fragment for this preview/cache entry.

  Consumers may insert and hydrate this fragment, but should not parse it to
  recover labels, relationships, code metadata, or status facts. Those belong
  to the semantic manifest entry with the same key.
  -/
  html : String
  /-- Only panels whose presentation differs from the shared declaration.
  The facet owns these fragments, each paired with its canonical code key. -/
  codeOverrides? : Option (Array (String × String)) := none
deriving Inhabited, Repr, ToJson

/-- An omitted override list shares every canonical fragment. When present it
must be an array of unique, nonblank key/HTML pairs, as in the browser. -/
instance : FromJson Entry where
  fromJson? json := do
    let key ← json.getObjValAs? String "key"
    let html ← json.getObjValAs? String "html"
    let .ok raw := json.getObjVal? "codeOverrides" | return { key, html }
    let overrides ← (fromJson? (α := Array (String × String)) raw).mapError fun _ =>
      s!"HTML cache entry '{key}': expected codeOverrides to be an array of string pairs"
    let mut seen : Std.HashSet String := {}
    for (codeKey, body) in overrides, i in [:overrides.size] do
      if PreviewResources.textIsBlank codeKey || PreviewResources.textIsBlank body then
        throw s!"HTML cache entry '{key}': blank key or body in codeOverrides[{i}]"
      if seen.contains codeKey then
        throw s!"HTML cache entry '{key}': duplicate key '{codeKey}' in codeOverrides[{i}]"
      seen := seen.insert codeKey
    return { key, html, codeOverrides? := some overrides }

/-- Whether the browser cache decoder accepts this body's content as nonblank. -/
def Entry.hasBody (entry : Entry) : Bool :=
  !PreviewResources.textIsBlank entry.html

structure File where
  /-- Opaque rendered fragments keyed by preview/cache entry key. -/
  entries : Array Entry := #[]
  /-- Verso hover payloads referenced by the rendered fragments. -/
  hoverDocs : Array HoverDoc := #[]
  /-- Project-wide TeX macro prelude used by detached consumers hydrating math fragments. -/
  texPrelude : String := ""
deriving Inhabited, Repr, ToJson, FromJson

structure Index where
  entriesByKey : Std.HashMap String Entry := {}
deriving Inhabited

def Index.ofFile (file : File) : Index := {
  entriesByKey := file.entries.foldl (fun entries entry => entries.insert entry.key entry) {}
}

def File.index (file : File) : Index :=
  Index.ofFile file

def Index.findEntry? (index : Index) (key : String) : Option Entry :=
  index.entriesByKey.get? key

def Index.findHtml? (index : Index) (key : String) : Option String :=
  (index.findEntry? key).map (·.html)

def File.findHtml? (file : File) (key : String) : Option String :=
  file.index.findHtml? key

def initialHoverState : Verso.Code.Hover.State Output.Html :=
  { dedup := { ({} : Verso.Code.Hover.Dedup Output.Html) with nextId := hoverIdStart }
    idSupply := {}
    tokenHovers := {} }

def HoverDoc.toHtml (doc : HoverDoc) : Output.Html :=
  Lean.Html.raw doc.html

def File.hoverDocsJson (file : File) : Json :=
  file.hoverDocs.foldl (init := Json.mkObj []) fun out doc =>
    out.setObjVal! (toString doc.id) (Json.str doc.html)

def File.hoverDedup (file : File) : Verso.Code.Hover.Dedup Output.Html :=
  let nextId :=
    file.hoverDocs.foldl (init := 0) fun next doc =>
      Nat.max next (doc.id + 1)
  let contentId :=
    file.hoverDocs.foldl (init := {}) fun content doc =>
      content.insert doc.id doc.toHtml
  let idContent :=
    file.hoverDocs.foldl (init := {}) fun ids doc =>
      ids.insert doc.toHtml doc.id
  { nextId, contentId, idContent }

def File.hoverState (file : File) : Verso.Code.Hover.State Output.Html :=
  { dedup := file.hoverDedup
    idSupply := {}
    tokenHovers := {} }

/--
Rendered Lean-code preview keys and bodies, deduplicated by preview identity.
Keep the key with the body so a composite renderer can join its declaration facts.
-/
def Index.codeHtmlEntries (index : Index) (entry : _root_.Informal.PreviewManifest.Entry) :
    Array (String × String) :=
  let overrides := ((index.findEntry? entry.key).bind (·.codeOverrides?)).getD #[]
  entry.leanCodePreviewKeys.foldl (init := #[]) fun bodies key =>
    if bodies.any (·.1 == key) then bodies else
      match index.findHtml? key with
      | some html =>
        if PreviewResources.textIsBlank html then bodies else
        match overrides.find? (·.1 == key) with
        | some (_, body) => if PreviewResources.textIsBlank body then bodies else bodies.push (key, body)
        | none => bodies.push (key, html)
      | none => bodies

def Index.codeHtmlBodies (index : Index) (entry : _root_.Informal.PreviewManifest.Entry) :
    Array String :=
  (index.codeHtmlEntries entry).map (·.2)

def File.codeHtmlBodies (file : File) (entry : _root_.Informal.PreviewManifest.Entry) :
    Array String :=
  file.index.codeHtmlBodies entry

def readFile (path : System.FilePath) : IO File := do
  readJsonFileAs path "Blueprint HTML cache"

end HtmlCache

/--
Traversal state whose relation indexes have been prepared for preview-data
construction.

The standard HTML pipeline installs these indexes before rendering. Direct
callers cross this boundary explicitly through `prepare` so manifest assembly
never falls back to repeatedly scanning the full stored-block collection.
-/
structure PreparedPreviewState where private mk ::
  state : TraverseState

/-- Install the relation indexes required by preview-data construction. -/
def PreparedPreviewState.prepare (state : TraverseState) : PreparedPreviewState :=
  PreparedPreviewState.mk (Informal.RelatedPanel.patchRelationCaches state)

/-- Paired, emission-ready preview-data outputs for a generated Blueprint site. -/
structure Files where private mk ::
  /--
  Semantic preview data. This is the public source of truth for labels, hrefs,
  relationship topology, Lean-code associations, external-markup metadata, and
  other facts that generated consumers need.
  -/
  manifest : File := {}
  /--
  Opaque rendered fragments and their hover payload side table. Consumers join
  this cache with `manifest` by preview key when they need presentation data.
  -/
  htmlCache : HtmlCache.File := {}
  /--
  Revisioned, VIR `json-safe-v1`-encoded declaration snippet chunks referenced
  by snippet rows in `Entry.declPopupItems`, written under `-verso-data/snippets/`.
  -/
  declSnippetChunks : Array Informal.DeclSnippet.EmittedDeclChunk := #[]
deriving Repr

/--
Traversal state prepared for Blueprint HTML rendering and post-render steps.

Renderer preparation installs the Blueprint HTML asset patches and crosses the
preview-data preparation boundary exactly once. Post-render steps receive this
type so they cannot assume that a raw traversal state was prepared elsewhere.
Preview-enabled generation additionally retains the paired resources before page
emission; plain generation leaves them absent.
-/
structure PreparedRendererState where private mk ::
  /-- Preview-data view of the same prepared traversal state. -/
  previewState : PreparedPreviewState
  text : Part Manual
  config : RenderConfig
  mode : Mode
  /-- Prepared once before HTML emission, then reused for export. -/
  previewFiles? : Option Files := none

private def blockPartOwner? (state : TraverseState) (container : Manual.Block) :
    Option (Option (Verso.Multi.InternalId × String)) :=
  if container.name == ``Informal.Block.groupMetadata then
    some none
  else if container.name == `Informal.Block.externalMarkup then
    match container.data.getObjValAs? String "display" with
    | .ok "hidden" => some none
    | .ok _ => none
    | .error _ => some none
  else if container.name == ``Informal.Block.informal then
    match container.id, container.data.getObjValAs? Data.Label "label" with
    | some id, .ok label => some (some (id, s!"{label}"))
    | _, _ => none
  else if container.name == `Informal.Block.informalCode ||
      container.name == `Informal.Block.informalForeignCode then
    match container.id, container.data.getObjValAs? Data.Label "label" with
    | some id, .ok label =>
      if (Informal.TraversalIndex.Nodes.display? state label).isSome then
        some (some (id, s!"{label}"))
      else
        none
    | _, _ => none
  else
    none

private partial def flattenBlockSeq (blocks : Array (Doc.Block Manual))
    (acc : Array (Doc.Block Manual) := #[]) : Array (Doc.Block Manual) :=
  blocks.foldl (fun a block =>
    match block with
    | .concat children => flattenBlockSeq children a
    | other => a.push other) acc

private partial def collectBlockPartJoinsInSeq (state : TraverseState)
    (blocks : Array (Doc.Block Manual))
    (joins : Std.HashMap Verso.Multi.InternalId Informal.BlockPartJoin) :
    Std.HashMap Verso.Multi.InternalId Informal.BlockPartJoin := Id.run do
  let flat := flattenBlockSeq blocks
  let mut joins := joins
  let mut prev? : Option (Verso.Multi.InternalId × String) := none
  for block in flat do
    match block with
    | .other container children =>
      match blockPartOwner? state container with
      | some none => pure ()
      | some (some (id, owner)) =>
        if let some (prevId, prevOwner) := prev? then
          if prevOwner == owner then
            let prevJoin := (joins.getD prevId {}).merge { continues := true }
            let currJoin := (joins.getD id {}).merge { joined := true }
            joins := joins.insert prevId prevJoin
            joins := joins.insert id currJoin
        prev? := some (id, owner)
      | none =>
        prev? := none
      if !children.isEmpty then
        joins := collectBlockPartJoinsInSeq state children joins
    | .blockquote children =>
      prev? := none
      joins := collectBlockPartJoinsInSeq state children joins
    | .ul items | .ol _ items =>
      prev? := none
      for item in items do
        joins := collectBlockPartJoinsInSeq state item.contents joins
    | .dl items =>
      prev? := none
      for item in items do
        joins := collectBlockPartJoinsInSeq state item.desc joins
    | _ =>
      prev? := none
  joins

private partial def collectPartBlockPartJoins (state : TraverseState) (part : Part Manual)
    (joins : Std.HashMap Verso.Multi.InternalId Informal.BlockPartJoin := {}) :
    Std.HashMap Verso.Multi.InternalId Informal.BlockPartJoin :=
  let joins := collectBlockPartJoinsInSeq state part.content joins
  part.subParts.foldl (fun acc sub => collectPartBlockPartJoins state sub acc) joins

/-- Precompute build-time `bp_part_continues` / `bp_part_joined` flags for adjacent
same-owner Blueprint blocks across the document tree. -/
def computeBlockPartJoins (state : TraverseState) (text : Part Manual) : TraverseState :=
  let joins := collectPartBlockPartJoins state text
  joins.fold (fun st id join => Informal.TraversalIndex.BlockPartJoins.saveData st id join) state

/-- Prepare preview state for a checked document. Retain its text and output
configuration so emission and post-render steps cannot receive a different pair. -/
def PreparedRendererState.prepare (document : HtmlDocument) : PreparedRendererState :=
  let state := computeBlockPartJoins document.state document.text
  PreparedRendererState.mk
    (PreparedPreviewState.prepare state)
    document.text document.config document.mode none

/-- The underlying traversal state used by Verso's HTML emitters. -/
def PreparedRendererState.state (preparedState : PreparedRendererState) : TraverseState :=
  preparedState.previewState.state

/--
Blueprint-specific post-render step whose traversal state has crossed the
renderer-preparation boundary.
-/
abbrev BlueprintExtraStep :=
  PreparedRendererState → BuildLogT IO Unit

def emitBuildMetadata (metadata : BuildMetadata) : BlueprintExtraStep := fun prepared => do
  writeBuildMetadataHtml metadata (outDirForMode prepared.config.toConfig prepared.mode / "index.html")

/--
Manifest/cache files decoded from persisted or externally supplied output.

Parsing establishes each file's local schema but does not establish the
cross-artifact invariants enforced during production construction. Consumers
such as `vbp check` audit this value rather than treating it as emission-ready
`Files`.
-/
structure PersistedFiles where
  manifest : File := {}
  htmlCache : HtmlCache.File := {}
deriving Inhabited, Repr

structure Index where
  entriesByKey : Std.HashMap String Entry := {}
  nodesByLabel : Std.HashMap Name NodeRow := {}
  nodesBySpelling : Std.HashMap String NodeRow := {}
  groupsByLabel : Std.HashMap Name GroupRelation := {}
  sourceDocuments : Array Informal.Source.Document := #[]
deriving Inhabited

def Index.ofFile (file : File) : Index := {
  sourceDocuments := file.sourceDocuments
  entriesByKey := file.previews.foldl (fun entries entry => entries.insert entry.key entry) {}
  nodesByLabel := file.nodes.foldl (fun nodes row => nodes.insert row.label row) {}
  nodesBySpelling := file.nodes.foldl (fun nodes row =>
    let spelling := labelString row.label
    if nodes.contains spelling then nodes else nodes.insert spelling row) {}
  groupsByLabel := file.groups.foldl (fun groups group => groups.insert group.label group) {}
}

def File.index (file : File) : Index :=
  Index.ofFile file

def Index.findEntry? (index : Index) (key : String) : Option Entry :=
  index.entriesByKey.get? key

def Index.findNodeRow? (index : Index) (label : String) : Option NodeRow :=
  index.nodesBySpelling.get? label

def File.findEntry? (file : File) (key : String) : Option Entry :=
  file.index.findEntry? key

def Index.findGroup? (index : Index) (label : Name) : Option GroupRelation :=
  index.groupsByLabel.get? label

def Index.primaryEntry? (index : Index) (row : NodeRow) : Option Entry :=
  (row.primaryKey.bind index.findEntry?).filter (·.label == row.label)

def Index.nodeMetadata? (index : Index) (row : NodeRow) : Option NodeOccurrenceMetadata :=
  (index.primaryEntry? row).map Entry.nodeMetadata <|> row.bodyless

private def GroupRelation.withoutMember (group : GroupRelation) (label : Name) : GroupRelation :=
  { group with entries := group.entries.filter (fun member => member.label != label) }

/-- The group an entry belongs to, with every member including the entry itself, as
its group popup lists them. -/
def Index.groupOfEntry? (index : Index) (entry : Entry) : Option GroupRelation := do
  index.findGroup? (← entry.parent)

def Index.groupForNode? (index : Index) (node : NodeOccurrenceMetadata) : Option GroupRelation := do
  let parent ← node.parent
  let group ← index.findGroup? parent
  pure (group.withoutMember node.label)

/-- Group metadata for an entry, with the current node removed from the member list. -/
def File.groupForEntry? (file : File) (entry : Entry) : Option GroupRelation := do
  let parent ← entry.parent
  let group ← file.groups.find? (fun group => group.label == parent)
  pure (group.withoutMember entry.label)

/--
Derive the project-wide semantic `GraphModel` directly from manifest nodes,
groups, and default-visible `frontier.uses` edges.

This projection is independent of rendered `{blueprint_graph}` blocks, so
consumers such as the editor Infoview widget and CLI tooling can reconstruct
the full project graph even when a Blueprint has zero or multiple graph blocks.
-/
def File.toGraphModel (file : File) : Informal.Graph.GraphModel := Id.run do
  let index := file.index
  let stageMap := file.frontier.actionableStageMap
  let mut stmtUses : Std.HashMap Name (List Informal.Data.UseRef) := {}
  let mut proofUses : Std.HashMap Name (List Informal.Data.UseRef) := {}
  let mut unknownTargets : Array Name := #[]
  let mut unknownSeen : NameSet := {}
  for edge in file.frontier.uses do
    if !edge.defaultVisible || !index.nodesByLabel.contains edge.source.node then
      continue
    if edge.source.role != `statement && edge.source.role != `proof then
      continue
    let target := edge.authoredSelector.node
    let useRef : Informal.Data.UseRef :=
      { label := target, origin := edge.origin, intent := edge.intent }
    if !index.nodesByLabel.contains target && !unknownSeen.contains target then
      unknownTargets := unknownTargets.push target
      unknownSeen := unknownSeen.insert target
    if edge.source.role == `statement then
      stmtUses := stmtUses.alter edge.source.node (fun uses => some (useRef :: uses.getD []))
    else
      proofUses := proofUses.alter edge.source.node (fun uses => some (useRef :: uses.getD []))
  let nodes := file.nodes.map fun row =>
    let entry? := index.primaryEntry? row
    let nodeMeta? := index.nodeMetadata? row
    let rawTitle := ((nodeMeta?.map (·.title)).getD "").trimAscii.toString
    let title := if rawTitle.isEmpty then labelString row.label else rawTitle
    let rawDisplay := ((entry?.bind (·.displayLabel)).getD title).trimAscii.toString
    let displayLabel := if rawDisplay.isEmpty then title else rawDisplay
    Informal.Graph.NodeData.ofMetadata row.label title
      (displayLabel := displayLabel)
      (kind := nodeMeta?.bind (·.kind))
      (parent := nodeMeta?.bind (·.parent))
      (href := nodeMeta?.bind (·.href))
      (previewKey := row.primaryKey.bind Informal.PreviewKey.ofString?)
      (statementUses := (stmtUses[row.label]?.getD []).reverse.toArray)
      (proofUses := (proofUses[row.label]?.getD []).reverse.toArray)
      (assessment := row.assessment)
      (actionableStage := if row.assessment.isSome then stageMap.get? row.label else none)
  let unknownNodes := unknownTargets.map fun label =>
    Informal.Graph.NodeData.ofMetadata label (labelString label) (warnings := { unknownRef := true })
  let groupMetadata := file.groups.map fun group =>
    ({ label := group.label, title := group.title, declared := group.declared } : Informal.Graph.GroupMetadata)
  return ({ nodes := nodes ++ unknownNodes, groupMetadata } : Informal.Graph.GraphModel).canonicalize

/--
Indexes over the generated manifest/cache pair used to decide whether a
serialized preview reference can render.
-/
structure PreviewArtifactIndex where
  manifestKeys : Std.HashSet String := {}
  htmlCacheKeys : Std.HashSet String := {}
  previewKeys : Std.HashSet String := {}
  defaultKeys : Lean.NameMap PreviewKey := {}

private def PreviewArtifactIndex.ofKeys
    (manifest : File) (htmlKeys : Array String) :
    PreviewArtifactIndex := Id.run do
  let manifestKeys := manifest.previews.foldl
    (fun (keys : Std.HashSet String) entry => keys.insert entry.key) {}
  let codePreviewKeys := manifest.previews.foldl
    (fun (keys : Std.HashSet String) entry =>
      if entry.targetKind == .leanDecl || entry.targetKind == .inlineLeanCode then
        keys.insert entry.key
      else keys) {}
  let htmlCacheKeys := htmlKeys.foldl (fun (keys : Std.HashSet String) key => keys.insert key) {}
  let hasPair (key : String) := manifestKeys.contains key && htmlCacheKeys.contains key
  let hasCodePair (key : String) := codePreviewKeys.contains key && htmlCacheKeys.contains key
  let mut previewKeys : Std.HashSet String := {}
  let mut defaultKeys : Lean.NameMap PreviewKey := {}
  for entry in manifest.previews do
    unless hasPair entry.key do continue
    if entry.codeOnlyPreview then
      if entry.leanCodePreviewKeys.isEmpty ||
          !entry.leanCodePreviewKeys.all (fun k => k != entry.key && hasCodePair k) then continue
    previewKeys := previewKeys.insert entry.key
    if entry.defaultPreview then
      if let some key := PreviewKey.ofString? entry.key then
        defaultKeys := defaultKeys.insert entry.label key
  return { manifestKeys, htmlCacheKeys, previewKeys, defaultKeys }

private def PreviewArtifactIndex.ofArtifacts
    (manifest : File) (htmlCache : HtmlCache.File) : PreviewArtifactIndex :=
  PreviewArtifactIndex.ofKeys manifest (htmlCache.entries.filter (·.hasBody) |>.map (·.key))

/-- Index the retained output pair once for page-rendering consumers. -/
def PreviewArtifactIndex.ofFiles (files : Files) : PreviewArtifactIndex :=
  PreviewArtifactIndex.ofArtifacts files.manifest files.htmlCache

def PreviewArtifactIndex.ofPersistedFiles (files : PersistedFiles) : PreviewArtifactIndex :=
  PreviewArtifactIndex.ofArtifacts files.manifest files.htmlCache

def PreviewArtifactIndex.hasManifestKey
    (index : PreviewArtifactIndex) (key : String) : Bool :=
  index.manifestKeys.contains key

def PreviewArtifactIndex.hasCacheKey
    (index : PreviewArtifactIndex) (key : String) : Bool :=
  index.htmlCacheKeys.contains key

def PreviewArtifactIndex.resolves (index : PreviewArtifactIndex) (key : String) :
    Bool :=
  index.previewKeys.contains key

def PreviewArtifactIndex.defaultKey? (index : PreviewArtifactIndex) (label : Name) :
    Option PreviewKey :=
  index.defaultKeys.get? label

/-- Exact facet lookup. Only the statement can fall back to external markup. -/
def PreviewArtifactIndex.facetKey? (index : PreviewArtifactIndex)
    (label : Name) (facet : PreviewCache.Facet) : Option PreviewKey :=
  let key := PreviewCache.key label facet
  if index.resolves key then PreviewKey.ofString? key else
  if facet == .statement then
    let markupKey := PreviewSource.externalMarkupKey label
    if index.resolves markupKey then PreviewKey.ofString? markupKey else none
  else none

private def PreviewArtifactIndex.defaultMembership (index : PreviewArtifactIndex) : PreviewKey → Bool :=
  let keys := index.defaultKeys.foldl
    (fun (keys : Std.HashSet String) _ key => keys.insert key.value) {}
  fun key => keys.contains key.value

/-- Install the standard page consumers of this output's prepared resources.
The same availability index feeds relations and authored references; graph pages
reuse the already-finalized graph objects. Resource-body construction defers
these same presentation decisions until the completed resource set is available. -/
def Files.withPageExtensions (files : Files) (impls : ExtensionImpls) : ExtensionImpls :=
  let index := PreviewArtifactIndex.ofFiles files
  let available := fun key : PreviewKey => index.resolves key.value
  let renderPreview := PreviewResources.immediate available index.defaultMembership
  Informal.Commands.withPreparedGraphs impls files.manifest.graphs
    |> (Informal.Commands.withSummaryPreviewRendering · renderPreview (some index.defaultKey?))
    |> (Inline.withPreviewRendering · renderPreview)
    |> (Block.withPreviewRendering · renderPreview)

private def PreviewArtifactIndex.previewKey?
    (index : PreviewArtifactIndex) (key? : Option Informal.PreviewKey) :
    Option Informal.PreviewKey :=
  key?.filter fun key => index.resolves key.value

private def RelatedEntry.finalizePreviewReferences
    (index : PreviewArtifactIndex) (entry : RelatedEntry) : RelatedEntry :=
  { entry with previewKey := index.defaultKey? entry.label <|> index.previewKey? entry.previewKey }

private def GroupRelation.finalizePreviewReferences
    (index : PreviewArtifactIndex) (group : GroupRelation) : GroupRelation :=
  { group with entries := group.entries.map (RelatedEntry.finalizePreviewReferences index) }

private def Entry.finalizePreviewReferences
    (index : PreviewArtifactIndex) (entry : Entry) : Entry :=
  {
    entry with
      defaultPreview := (index.defaultKey? entry.label).any (·.value == entry.key)
      leanCodePreviewKeys := entry.leanCodePreviewKeys.filter index.resolves
      uses := entry.uses.map (RelatedEntry.finalizePreviewReferences index)
      usedBy := entry.usedBy.map (RelatedEntry.finalizePreviewReferences index)
  }

private def graphFinalizePreviewReferences
    (index : PreviewArtifactIndex) (graph : Informal.Graph.GraphData) :
    Informal.Graph.GraphData :=
  graph.filterPreviewReferences fun key => index.resolves key.value

/-- Filter preview references without changing semantic facts. This projection
alone does not validate serialized artifacts or promote them to emission-ready files. -/
def File.finalizePreviewReferences
    (file : File) (index : PreviewArtifactIndex) : File :=
  {
    file with
      nodes := file.nodes.map fun row => { row with bodyless := row.bodyless.map fun node => {
        node with
        uses := node.uses.map (RelatedEntry.finalizePreviewReferences index)
        usedBy := node.usedBy.map (RelatedEntry.finalizePreviewReferences index) } }
      previews := file.previews.map (Entry.finalizePreviewReferences index)
      groups := file.groups.map (GroupRelation.finalizePreviewReferences index)
      graphs := file.graphs.map (graphFinalizePreviewReferences index)
  }

/-- Manifest metadata that was present during traversal but is absent from export. -/
structure PreviewMetadataLoss where
  /-- Traversal-preview cache key whose metadata was not fully represented. -/
  traversalPreviewKey : Informal.PreviewKey
  /-- Blueprint label recorded by traversal. -/
  label : Name
  /-- Preview facet recorded by traversal. -/
  facet : PreviewCache.Facet
  /-- Matching manifest entry key, if the manifest contains one. -/
  manifestEntryKey? : Option String := none
  /-- Lean code preview keys present during traversal but missing from the manifest entry. -/
  missingLeanCodePreviewKeys : Array String := #[]
deriving Repr, ToJson, FromJson

/-- Whether this manifest entry represents an informal Blueprint block. -/
def Entry.isBlock (entry : Entry) : Bool :=
  match entry.targetKind with
  | .block => true
  | _ => false

/-- Whether this manifest entry represents a source-backed external-markup node. -/
def Entry.isExternalMarkup (entry : Entry) : Bool :=
  match entry.targetKind with
  | .externalMarkup => true
  | _ => false

/-- Whether this manifest entry represents an informal Blueprint node target. -/
def Entry.isBlueprintNodeTarget (entry : Entry) : Bool :=
  entry.isBlock || entry.isExternalMarkup

/-- Whether this manifest entry represents the statement facet. -/
def Entry.isStatement (entry : Entry) : Bool :=
  match entry.facet with
  | .statement => true
  | _ => false

/-- Whether this manifest entry is a statement-facet Blueprint node query row. -/
def Entry.isQueryableStatement (entry : Entry) : Bool :=
  entry.isStatement && entry.isBlueprintNodeTarget

/-- Whether this manifest entry's authored public label matches `label`. -/
def Entry.matchesAuthoredLabel (entry : Entry) (label : String) : Bool :=
  entry.authoredLabel == label

/--
Whether generated-data consistency checks require a rendered-fragment cache body
for this manifest entry.

External-markup entries can be intentionally semantic-only when source-backed
nodes are generated without cache fragments.
-/
def Entry.requiresRenderedBody (entry : Entry) : Bool :=
  !entry.isExternalMarkup

/--
Find the manifest entry that should carry metadata for a traversal preview.

Bodyless source-backed nodes may export as `targetKind: "externalMarkup"` rather
than as ordinary block entries, but the label/facet provenance is still the same.
-/
def File.findPreviewMetadataEntry? (file : File) (metadata : PreviewCache.Metadata) :
    Option Entry :=
  file.previews.find? fun entry =>
    entry.isBlueprintNodeTarget &&
      entry.label == metadata.label && entry.facet == metadata.facet

private def missingPreviewLeanCodeKeys (entry? : Option Entry)
    (metadata : PreviewCache.Metadata) : Array String :=
  metadata.leanCodePreviewKeys.filter fun key =>
    match entry? with
    | some entry => !entry.leanCodePreviewKeys.contains key
    | none => true

/--
Return traversal-preview metadata that was lost while constructing the manifest.

This is intentionally a queryable invariant rather than an unconditional build
error so tests and downstream tooling can opt into stricter checks without
changing existing generation behavior.
-/
def previewMetadataLosses (state : TraverseState) (file : File) : Array PreviewMetadataLoss :=
  Id.run do
    let mut losses := #[]
    for decoded in Informal.TraversalIndex.TraversalPreviews.entries state do
      match decoded with
      | .error _ => pure ()
      | .ok stored =>
          let metadata := stored.data.metadata
          if !metadata.leanCodePreviewKeys.isEmpty then
            if let some traversalPreviewKey := Informal.PreviewKey.ofString? stored.canonicalName then
              let manifestEntry? := file.findPreviewMetadataEntry? metadata
              let missing := missingPreviewLeanCodeKeys manifestEntry? metadata
              if !missing.isEmpty then
                losses := losses.push {
                  traversalPreviewKey
                  label := metadata.label
                  facet := metadata.facet
                  manifestEntryKey? := manifestEntry?.map (·.key)
                  missingLeanCodePreviewKeys := missing
                }
    losses

/-- Human-facing warning text for one manifest metadata-loss audit result. -/
def PreviewMetadataLoss.warningMessage (loss : PreviewMetadataLoss) : String :=
  let manifestEntry :=
    match loss.manifestEntryKey? with
    | some key => s!"manifest entry {key}"
    | none => "no matching manifest entry"
  let missing := String.intercalate ", " loss.missingLeanCodePreviewKeys.toList
  s!"Blueprint manifest: traversal preview {loss.traversalPreviewKey} for {loss.label} ({loss.facet.suffix}) lost Lean preview keys [{missing}] while exporting {manifestEntry}"

/-- Report non-fatal generator warnings for traversal metadata lost during manifest export. -/
def reportPreviewMetadataLossWarnings
    (logger : Verso.Logger IO) (state : TraverseState) (file : File) : IO Unit := do
  for loss in previewMetadataLosses state file do
    logger.reportWarning loss.warningMessage

/-- Declared source document with the given id, if present. -/
def File.sourceDocument? (file : File) (id : String) : Option Informal.Source.Document :=
  file.sourceDocuments.find? fun document => document.id == id

/-- Whether this manifest entry carries original-source provenance for the document id. -/
def Entry.hasSourceDocument (entry : Entry) (id : String) : Bool :=
  entry.sources.any fun sourceRef => sourceRef.document == id

/-- Manifest entries carrying original-source provenance. -/
def File.entriesWithSource (file : File) : Array Entry :=
  file.previews.filter fun entry => !entry.sources.isEmpty

/-- Manifest entries whose original-source provenance points at the given document id. -/
def File.entriesForSourceDocument (file : File) (id : String) : Array Entry :=
  file.previews.filter fun entry => entry.hasSourceDocument id

/-- Statement-facet block entries, the primary row set for client label queries. -/
def File.blockStatementEntries (file : File) : Array Entry :=
  file.previews.filter (fun entry => entry.isBlock && entry.isStatement)

/-- Give each included label one row. A block statement supplies its primary metadata
ahead of an external markup statement or a proof-only resource. -/
def collectNodeRows (entries : Array Entry) (assessmentFor : Name → Option Validation.NodeAssessment) :
    Array NodeRow := Id.run do
  let mut order := #[]
  let mut primary : Std.HashMap Name (Nat × String) := {}
  for entry in entries do
    unless entry.isBlock || entry.isExternalMarkup do continue
    let rank := if entry.isBlock && entry.isStatement then 0 else if entry.isExternalMarkup then 1 else 2
    match primary.get? entry.label with
    | none => order := order.push entry.label
    | some (oldRank, _) => if oldRank ≤ rank then continue
    primary := primary.insert entry.label (rank, entry.key)
  return order.map fun label => {
    label, primaryKey := (primary.get? label).map (·.2), assessment := assessmentFor label }

/-- One primary metadata resource per included semantic label. -/
def File.nodeEntries (file : File) : Array Entry :=
  let index := file.index
  file.nodes.filterMap index.primaryEntry?

def File.findNodeRow? (file : File) (label : String) : Option NodeRow :=
  file.nodes.find? fun row => labelString row.label == label

private def File.nodeMetadata (file : File) : Array NodeOccurrenceMetadata :=
  let index := file.index
  file.nodes.filterMap index.nodeMetadata?

/-- All block entries matching the authored public label string, including non-statement facets. -/
def File.findBlockEntriesByLabel (file : File) (label : String) : Array Entry :=
  file.previews.filter fun entry =>
    entry.isBlock && entry.matchesAuthoredLabel label

/--
All queryable Blueprint entries matching the authored public label string,
including non-statement facets for normal blocks.
-/
def File.findQueryableEntriesByLabel (file : File) (label : String) : Array Entry :=
  file.previews.filter fun entry =>
    if entry.isBlock then
      entry.matchesAuthoredLabel label
    else
      entry.isExternalMarkup && entry.isStatement && entry.matchesAuthoredLabel label

/--
Best public block entry for a label.

Statement entries are primary because most clients ask for node metadata rather
than a proof-only rendered facet. If a label only has another facet, return it.
-/
def File.findPrimaryBlockEntry? (file : File) (label : String) : Option Entry :=
  let entries := file.findBlockEntriesByLabel label
  entries.find? (·.isStatement) <|> entries[0]?

/--
Best public query entry for a label.

Statement entries are primary because most clients ask for node metadata rather
than a proof-only rendered facet. Bodyless source-backed nodes are represented
by statement-facet external-markup entries and participate in the same lookup.
-/
def File.findPrimaryQueryableEntry? (file : File) (label : String) : Option Entry := do
  let row ← file.findNodeRow? label
  file.index.primaryEntry? row

/-- Sorted owner names present on queryable statement entries. -/
def File.ownerValues (file : File) : Array String :=
  let owners := file.nodeMetadata.foldl (init := #[]) fun owners entry =>
      match entry.ownerDisplayName with
      | none => owners
      | some owner => pushUnique owners owner
  owners.qsort (· < ·)

/-- Sorted tag values present on queryable statement entries. -/
def File.tagValues (file : File) : Array String :=
  let tags := file.nodeMetadata.foldl (init := #[]) fun tags entry =>
      entry.tags.foldl pushUnique tags
  tags.qsort (· < ·)

/-- Queryable statement entries carrying owner, tag, priority, or effort metadata. -/
def NodeOccurrenceMetadata.hasTriageMetadata (node : NodeOccurrenceMetadata) : Bool :=
  node.ownerDisplayName.isSome || node.priority.isSome ||
    node.effort.isSome || !node.tags.isEmpty

private def containsSearchText (text value : String) : Bool :=
  value.toLower.contains text

/-- Case-insensitive text search over user-facing block manifest fields. -/
def NodeOccurrenceMetadata.matchesText (entry : NodeOccurrenceMetadata) (query : String) : Bool :=
  let text := query.toLower
  containsSearchText text entry.authoredLabel ||
    containsSearchText text entry.title ||
    entry.parentTitle.any (containsSearchText text) ||
    entry.tags.any (containsSearchText text) ||
    entry.ownerDisplayName.any (containsSearchText text)

/-- Search whether the entry references Lean code whose key or declaration text contains `decl`. -/
def Entry.matchesCode (entry : Entry) (decl : String) : Bool :=
  entry.leanCodePreviewKeys.any (fun key => key.contains decl) ||
    entry.codeData.any fun code =>
      code.literateDeclarations.declarations.any (fun candidate => candidate.name.toString.contains decl) ||
      code.externalDecls.any fun externalRef =>
        externalRef.canonical.toString.contains decl || externalRef.written.toString.contains decl

def externalMarkupEntryKey (label : Name) : String :=
  Informal.PreviewSource.externalMarkupKey label

/-- Count available Lean-code preview entries before display-level deduplication. -/
def Index.codeEntryCount (index : Index) (entry : Entry) : Nat :=
  (entry.leanCodePreviewKeys.filterMap index.findEntry?).size

/-- Return associated Lean-code preview entries in key order. -/
def Index.codeEntries (index : Index) (entry : Entry) : Array Entry :=
  entry.leanCodePreviewKeys.filterMap index.findEntry?

private def unsupportedManifestSchemaMessage (detail : String) : String :=
  s!"unsupported internal Blueprint manifest schema: {detail}; {manifestRegenerationHint}"

private def checkManifestInternalSchema (json : Json) : Except String Unit := do
  let versionJson ←
    match json.getObjVal? manifestInternalSchemaVersionField with
    | .ok value => pure value
    | .error _ =>
        .error <| unsupportedManifestSchemaMessage
          s!"missing `{manifestInternalSchemaVersionField}`"
  let version ←
    match fromJson? (α := Nat) versionJson with
    | .ok version => pure version
    | .error _ =>
        .error <| unsupportedManifestSchemaMessage
          s!"invalid `{manifestInternalSchemaVersionField}`; expected natural-number marker {manifestInternalSchemaVersion}"
  if version == manifestInternalSchemaVersion then
    pure ()
  else
    .error <| unsupportedManifestSchemaMessage
      s!"found `{manifestInternalSchemaVersionField}` {version}, expected {manifestInternalSchemaVersion}"

private abbrev GraphStatus := Graph.StatementStatus × Graph.ProofStatus × Option String

private def unassessedGraphStatus : GraphStatus := (.unassessed, .unassessed, none)

private def graphNodeStatus (node : Graph.NodeData) : GraphStatus :=
  (node.statementStatus, node.proofStatus, node.actionableStage)

private def assessmentGraphStatus (assessment : Validation.NodeAssessment)
    (stage : Option String) : GraphStatus :=
  let (statement, proof) := Graph.statusesForAssessment assessment stage
  (statement, proof, stage)

open Realizations.Assessment.Completion in
private def File.validateOutstanding (file : File) : Except String Unit := do
  let mut relations : Std.HashSet Realizations.TranslationKey := {}
  for row in file.frontier.relations do
    if relations.contains row.key then throw "Duplicate frontier relation"
    relations := relations.insert row.key
    let some detail := row.openRequests? | continue
    let proves := row.kind == .proves
    if proves != detail.translation?.isSome ||
        proves == (detail.coverage?.isSome || detail.correspondence?.isSome) then
      throw "Invalid outstanding judgments for frontier relation"
    if let some delivery := detail.delivery? then
      let owner := Realizations.Policies.matchingObligation? row.kind row.source row.target
      unless owner.any (fun o => o.target == delivery.target && o.slot == delivery.slot) do
        throw "Policy delivery disagrees with frontier relation"
  let initial : Std.HashSet Request × Std.HashMap Name Nat := ({}, {})
  let (seen, byNode) ← foldOutstandingM file.frontier initial fun (seen, counts) item => do
    if item.result.status == .complete || seen.contains item.request then
      throw "Completed or duplicate outstanding request"
    if let .requirement key := item.request then
      unless key.subject matches .realization _ do
        throw "Expected a realization requirement for outstanding proof request"
    let counts := match item.node? with
      | none => counts
      | some label => counts.alter label fun n => some (n.getD 0 + 1)
    return (seen.insert item.request, counts)
  let some progress := file.completion
    | unless seen.isEmpty do throw "Outstanding requests without blueprint completion"
  unless seen.size == progress.blueprint.total - progress.blueprint.satisfied &&
      byNode.size == progress.nodes.total - progress.nodes.satisfied do
    throw "Outstanding requests disagree with blueprint completion"
  for row in file.nodes do
    -- Hidden nodes can own requests. An explicitly uncaptured row cannot.
    let expected := row.completion.elim 0 fun counts => counts.total - counts.satisfied
    unless byNode.getD row.label 0 == expected do
      throw s!"Outstanding requests disagree with completion for {row.label}"
    for target in row.realizations.proofTargets do
      let .realization key := target.ref.key.subject
        | throw s!"Invalid proof target for {row.label}"
      unless key.node == row.label && key.role == `proof && key.format == `lean &&
          target.status != .complete && seen.contains (.requirement target.ref.key) do
        throw s!"Invalid proof target for {row.label}"

/-- A persisted catalog has exactly one row per included label. Its primary key
must name that label's preferred resource. Graph occurrences must agree with
one another and with the validated native actions and assessment used by queries
when present. -/
private def File.validateNodes (file : File) : Except String Unit := do
  let expected := collectNodeRows file.previews (fun _ => none)
  let index := file.index
  unless index.nodesByLabel.size == file.nodes.size do
    throw "missing or duplicate Blueprint node rows"
  let primary := expected.foldl (init := ({} : Std.HashMap Name String)) fun rows row =>
    row.primaryKey.elim rows (fun key => rows.insert row.label key)
  for row in expected do
    unless (index.nodesByLabel.get? row.label).any (·.primaryKey == row.primaryKey) do
      throw s!"incorrect primary resource for Blueprint node {row.label}"
  file.frontier.validateNativeActions
  -- Check every action role before the stage projection chooses the highest priority.
  for row in file.frontier.actions do
    let .finishNative key := row.action | continue
    let .declaration realization _ := key.subject | continue
    let some catalogRow := index.nodesByLabel[realization.node]? | continue
    let some assessment := catalogRow.assessment.filter (fun assessment =>
        assessment.hasNative && !assessment.isComplete)
      | throw s!"finishNative action requires an unfinished native assessment for {realization.node}"
    let consistent : Bool := match realization.role with
      | `statement => assessment.statement.any (!·.isLocallyComplete)
      | `implementation => assessment.implementation.any (!·.isLocallyComplete)
      | `proof => assessment.proof.any (!·.isLocallyComplete)
      | _ => false
    unless consistent do
      throw s!"finishNative {realization.role} action disagrees with the native assessment for {realization.node}"
  let stageMap := file.frontier.actionableStageMap
  let mut complete := 0
  let mut incomplete := 0
  let mut unassessed := 0
  let mut satisfied := 0
  let mut outstanding := 0
  for row in file.nodes do
    match row.primaryKey, row.bodyless with
    | some key, none =>
      unless primary.get? row.label == some key do
        throw s!"incorrect primary resource for Blueprint node {row.label}"
    | none, some data =>
      unless data.label == row.label && data.authoredLabel == labelString row.label &&
          !(primary.contains row.label) do
        throw s!"incorrect bodyless metadata for Blueprint node {row.label}"
    | _, _ => throw s!"expected either a primary resource or bodyless metadata for Blueprint node {row.label}"
    if let some assessment := row.assessment then
      let some counts := row.completion | throw s!"Missing completion for {row.label}"
      unless file.completion.isSome do throw "Missing blueprint completion"
      -- Each ordinary native role selects at least one result. Open proof
      -- targets are separate requests. Passing a role alone proves no more.
      let roles := assessment.presentStandings
      let targets := row.realizations.proofTargets.size
      let openRoles := roles.countP (· != .complete)
      if counts.satisfied > counts.total || counts.total < roles.size + targets ||
          counts.total - counts.satisfied < openRoles + targets then
        throw s!"Completion contradicts native checks or proof requests for {row.label}"
      if !counts.assessed then unassessed := unassessed + 1
      else if counts.complete then complete := complete + 1
      else incomplete := incomplete + 1
      satisfied := satisfied + counts.satisfied
      outstanding := outstanding + (counts.total - counts.satisfied)
      if assessment.axiomLike && !assessment.hasNative then
        throw s!"prose-only node {row.label} cannot set axiomLike"
      let stage := stageMap.get? row.label
      let (statement, proof) := Graph.statusesForAssessment assessment stage
      if let some error := Graph.statusCoherenceError? statement proof stage then
        throw s!"incoherent status for Blueprint node {row.label}: {error}"
    else if row.completion.isSome then
      throw s!"Unexpected completion for uncaptured node {row.label}"
  -- A site may include only a subset of the admitted nodes.
  if let some progress := file.completion then
    if complete > progress.nodes.satisfied || incomplete > progress.nodes.total - progress.nodes.satisfied ||
        unassessed > progress.unassessedNodes then
      throw "Visible node counts exceed blueprint progress"
    -- Default attribution counts a request at most once. Each hidden
    -- assessed node needs at least one result of the corresponding kind.
    -- Other results can be blueprint-only, so these are lower bounds.
    let hiddenComplete := progress.nodes.satisfied - complete
    let hiddenIncomplete := progress.nodes.total - progress.nodes.satisfied - incomplete
    if satisfied + hiddenComplete > progress.blueprint.satisfied ||
        outstanding + hiddenIncomplete > progress.blueprint.total - progress.blueprint.satisfied then
      throw "Blueprint completion cannot account for assessed nodes"
  let mut seenGraphStatuses : Std.HashMap Name GraphStatus := {}
  for graph in file.graphs do
    for node in graph.nodes do
      let status := graphNodeStatus node
      if let some previous := seenGraphStatuses[node.label]? then
        unless previous == status do
          throw s!"conflicting graph status for {node.label} in graph '{graph.key}'"
      else
        seenGraphStatuses := seenGraphStatuses.insert node.label status
      match index.nodesByLabel.get? node.label with
      | some row =>
        if let some assessment := row.assessment then
          unless status == assessmentGraphStatus assessment (stageMap.get? node.label) do
            throw s!"graph occurrence disagrees with the node assessment or frontier for {node.label}"
        else if row.primaryKey.isSome && status != unassessedGraphStatus then
          throw s!"graph occurrence has assessed status for uncaptured site node {node.label}"
      | none =>
        unless status == unassessedGraphStatus do
          throw s!"assessed graph node {node.label} is missing from the manifest node catalog"

  file.validateOutstanding

private def readManifest (path : System.FilePath) (includeGraphs : Bool) : IO File := do
  let json ← readJsonFile path "Blueprint manifest"
  let result : Except String File := do
    checkManifestInternalSchema json
    discard <| json.getObjVal? "nodes"
    let file : File ← fromJson? (if includeGraphs then json else json.setObjVal! "graphs" (Json.arr #[]))
    file.validateNodes
    return file
  match result with
  | .ok file => return file
  | .error err => throw <| IO.userError s!"could not decode Blueprint manifest {path}: {err}"

def readFile (path : System.FilePath) : IO File := readManifest path true

/-- Read semantic node rows and preview metadata without reconstructing graph layouts. -/
def readFileWithoutGraphs (path : System.FilePath) : IO File := readManifest path false

private structure SchemaState where
  seen : Std.HashSet Name := {}
  defs : Array (String × Json) := #[]

private def jsonSchemaRef (name : Name) : Json :=
  Json.mkObj [("$ref", Json.str s!"#/$defs/{name}")]

private def fieldType (fieldName : Name) : MetaM Expr := do
  let info ← getConstInfo fieldName
  Meta.forallTelescopeReducing info.type fun _ body => pure body

private def docSummary (docs : String) : String :=
  match docs.trimAscii.toString.splitOn "\n\n" with
  | [] => ""
  | first :: _ => first.trimAscii.toString

private def schemaWithDescription (schema : Json) (docs : String) : Json :=
  let docs := docSummary docs
  if docs.isEmpty then
    schema
  else
    let combined :=
      match schema.getObjValAs? String "description" with
      | .ok existing =>
          let existing := existing.trimAscii.toString
          if existing.isEmpty then docs else s!"{docs} {existing}"
      | .error _ => docs
    schema.setObjVal! "description" (Json.str combined)

private def requiredObjectSchema (fields : Array (String × Json)) : Json :=
  Json.mkObj [
    ("type", Json.str "object"), ("properties", Json.mkObj fields.toList),
    ("required", toJson (fields.map (·.1))), ("additionalProperties", Json.bool false)]

/-- Use the writer's logical fields and constructor shapes. In particular, VIR
encodes options as tagged objects and preserves the question mark in `href?`.
Reject new unsupported fields during elaboration instead of weakening the schema. -/
private partial def popupWireSchema (model : Vir.Interface.InterfaceType) :
    StateT SchemaState MetaM Json := do
  match model with
  | .string => return Json.mkObj [("type", Json.str "string")]
  | .structure name _ descriptor =>
    let fields ← descriptor.fields.mapM fun field => do
      return (field.name, ← popupWireSchema field.type)
    let schema := requiredObjectSchema fields
    if name == ``VersoBlueprint.DeclSnippet.DeclSnippetLocator then
      unless (← get).seen.contains name do
        modify fun st => { st with seen := st.seen.insert name, defs := st.defs.push (name.toString, schema) }
      return jsonSchemaRef name
    return schema
  | .customInductive name _ constructors =>
    let variants ← constructors.mapM fun ctor => do
      let tag := Vir.Interface.constructorLabel name ctor.constructorName
      let kind := ("kind", Json.mkObj [("const", Json.str tag)])
      match Vir.Interface.constructorPayload ctor.fields with
      | .none => return requiredObjectSchema #[kind]
      | .value field =>
        return requiredObjectSchema #[kind, ("value", ← popupWireSchema field.type)]
      | .fields fields =>
        let props ← fields.mapM fun field => do
          return (field.name, ← popupWireSchema field.type)
        return requiredObjectSchema #[kind, ("fields", requiredObjectSchema props)]
    return Json.mkObj [("oneOf", Json.arr variants)]
  | _ => throwError "Unsupported declaration popup wire type: {model.label}"

private partial def schemaForType (ty : Expr) : StateT SchemaState MetaM Json := do
  let ty ← Meta.whnf ty
  let args := Expr.getAppArgs ty
  match Expr.getAppFn ty with
  | .const ``String _ =>
      pure <| Json.mkObj [("type", Json.str "string")]
  | .const ``Name _ =>
      pure <| Json.mkObj [("type", Json.str "string")]
  | .const ``Informal.PreviewKey _ =>
      pure <| Json.mkObj [("type", Json.str "string"), ("minLength", Json.num 1)]
  | .const ``Bool _ =>
      pure <| Json.mkObj [("type", Json.str "boolean")]
  | .const ``Nat _ =>
      pure <| Json.mkObj [("type", Json.str "integer"), ("minimum", Json.num 0)]
  | .const ``Int _ =>
      pure <| Json.mkObj [("type", Json.str "integer")]
  | .const ``Float _ =>
      pure <| Json.mkObj [("type", Json.str "number")]
  | .const ``Lean.Json _ =>
      pure <| Json.mkObj []
  | .const ``Array _ =>
      let itemSchema ← schemaForType args[0]!
      pure <| Json.mkObj [("type", Json.str "array"), ("items", itemSchema)]
  | .const ``List _ =>
      let itemSchema ← schemaForType args[0]!
      pure <| Json.mkObj [("type", Json.str "array"), ("items", itemSchema)]
  | .const ``Option _ =>
      let itemSchema ← schemaForType args[0]!
      pure <| Json.mkObj [
        ("anyOf", Json.arr #[
          itemSchema,
          Json.mkObj [("type", Json.str "null")]
        ])
      ]
  | .const ``Prod _ =>
      let fstSchema ← schemaForType args[0]!
      let sndSchema ← schemaForType args[1]!
      pure <| Json.mkObj [
        ("type", Json.str "array"),
        ("prefixItems", Json.arr #[fstSchema, sndSchema]),
        ("minItems", Json.num 2),
        ("maxItems", Json.num 2)
      ]
  -- Declaration kinds serialize as the names readers use ("theorem"), not as their
  -- constructors, so their enum comes from the same list `ToJson` reads.
  | .const ``Informal.Data.DeclarationKind _ =>
      pure <| Json.mkObj [
        ("type", Json.str "string"),
        ("enum", Json.arr (Informal.Data.DeclarationKind.all.map (Json.str ·.text)).toArray)
      ]
  | .const ``Translations.EndpointRole _ =>
      pure <| Json.mkObj [("type", Json.str "string"),
        ("enum", toJson (#[Translations.EndpointRole.semantic, .context]))]
  | .const ``Validation.Standing _ =>
      pure <| Json.mkObj [("type", Json.str "string"), ("enum", toJson Validation.Standing.all)]
  | .const ``VersoBlueprint.DeclSnippet.DeclRow _ =>
      let name := ``VersoBlueprint.DeclSnippet.DeclPopupItem
      unless ← Meta.isDefEq ty (mkConst name) do
        throwError "Only declaration rows with snippet locators can appear in the manifest"
      unless (← get).seen.contains name do
        let model ← match ← Vir.Interface.interfaceType ty with
          | .ok model => pure model
          | .error err => throwError err.toMessageData
        let schema ← popupWireSchema model
        modify fun st => { st with seen := st.seen.insert name, defs := st.defs.push (name.toString, schema) }
      return jsonSchemaRef name
  | .const name _ =>
      let st ← get
      if st.seen.contains name then
        return jsonSchemaRef name
      modify fun st => { st with seen := st.seen.insert name }
      let env ← getEnv
      if isStructure env name then
        let mut properties : List (String × Json) := []
        let mut required : Array Json := #[]
        -- Match derived ToJson: inherited fields are flattened, not parent-object properties.
        for field in getStructureFieldsFlattened env name (includeSubobjectFields := false) do
          let some owner := findField? env name field
            | throwError "Missing owner for schema field {name}.{field}"
          let some projection := getProjFnForField? env owner field
            | throwError "Missing projection for schema field {name}.{field}"
          -- Use Lean's JSON naming rule: a trailing '?' omits a `none` field
          -- and is stripped from its key, unlike an ordinary nullable Option.
          let (isOptional, keyTerm) ← Lean.Elab.Deriving.FromToJson.mkJsonField field
          let some key := keyTerm.raw.isStrLit?
            | throwError "Invalid JSON key for schema field {name}.{field}"
          let ty ← Meta.whnf (← fieldType projection)
          let ty := if isOptional && ty.isAppOf ``Option then ty.appArg! else ty
          let schema ← schemaForType ty
          let docs? ← findDocString? env projection
          let schema :=
            match docs? with
            | some docs => schemaWithDescription schema docs
            | none => schema
          properties := properties.concat (key, schema)
          unless isOptional do
            required := required.push (Json.str key)
        let schema := Json.mkObj [
          ("type", Json.str "object"),
          ("properties", Json.mkObj properties),
          ("required", Json.arr required),
          ("additionalProperties", Json.bool false)
        ]
        modify fun st => { st with defs := st.defs.push (name.toString, schema) }
        pure <| jsonSchemaRef name
      else
        match env.find? name with
        | some (.inductInfo info) =>
            let mut enumVals : Array Json := #[]
            let mut hasPayload := false
            for ctorName in info.ctors do
              let ctorInfo ← getConstInfoCtor ctorName
              if ctorInfo.numFields == 0 then
                enumVals := enumVals.push (Json.str ctorName.getString!)
              else
                hasPayload := true
            let enumSchema := Json.mkObj [
              ("type", Json.str "string"),
              ("enum", Json.arr enumVals)
            ]
            let payloadSchema ← if #[``Informal.Frontier.Action, ``Realizations.AuthoredTarget, ``Realizations.Subject].contains name then do
              let variants ← info.ctors.toArray.mapM fun ctorName => do
                let ctor ← getConstInfoCtor ctorName
                let fields ← Meta.forallTelescopeReducing ctor.type fun binders _ =>
                  binders.mapM fun binder => do
                    let decl ← binder.fvarId!.getDecl
                    pure (decl.userName.getString!, decl.type)
                let properties ← fields.mapM fun (key, ty) => return (key, ← schemaForType ty)
                return requiredObjectSchema #[(ctorName.getString!, requiredObjectSchema properties)]
              pure <| Json.mkObj [("oneOf", Json.arr variants)]
            else if name == ``Data.ProvedStatus then do
              -- Match the actual one-field constructor serializer and recursively
              -- validate both observed evidence and verification-gap enums.
              let infoSchema ← schemaForType (mkConst ``Data.IncompletenessInfo)
              pure <| Json.mkObj [
                ("type", Json.str "object"),
                ("properties", Json.mkObj [("incomplete", infoSchema)]),
                ("required", toJson (#["incomplete"] : Array String)),
                ("additionalProperties", Json.bool false)]
            else pure <| Json.mkObj [
              ("type", Json.str "object"),
              ("description", Json.str s!"Derived JSON representation for '{name}'.")
            ]
            -- Mixed inductives (e.g. ProvedStatus) have string constructors too.
            let schema := if !hasPayload then enumSchema
              else if enumVals.isEmpty then payloadSchema
              else Json.mkObj [("anyOf", Json.arr #[enumSchema, payloadSchema])]
            modify fun st => { st with defs := st.defs.push (name.toString, schema) }
            pure <| jsonSchemaRef name
        | _ =>
            throwError "Unsupported schema type: {ty}"
  | _ =>
      throwError "Unsupported schema type: {ty}"

syntax (name := previewManifestSchema) "previewManifestSchema%" : term

@[term_elab previewManifestSchema]
def elabPreviewManifestSchema : TermElab := fun _ _ => do
  let rootTy := Lean.mkConst ``Informal.PreviewManifest.File
  let (_rootRef, st) ← Meta.liftMetaM <| (schemaForType rootTy).run {}
  let defs := st.defs.qsort (fun a b => a.1 < b.1)
  let schema : Json := Json.mkObj [
    ("$schema", Json.str "https://json-schema.org/draft/2020-12/schema"),
    ("$ref", Json.str s!"#/$defs/{``Informal.PreviewManifest.File}"),
    ("$defs", Json.mkObj defs.toList)
  ]
  let schemaText := schema.render.pretty 80
  return mkStrLit schemaText

def schemaString : String :=
  previewManifestSchema%

def schemaJson : Json :=
  match Json.parse schemaString with
  | .ok json => json
  | .error err => panic! s!"Invalid generated Blueprint manifest schema: {err}"

private def jsonPretty (json : Json) : String :=
  json.render.pretty 80

private def xrefExcludedDomainNames : Array Name :=
  Informal.TraversalIndex.allSpecs.filterMap fun spec =>
    match spec.kind with
    | .semanticDomain => none
    | .internalIndex | .runtimeCache | .accumulator => some spec.name

private def isPublicXrefDomain (name : Name) : Bool :=
  !xrefExcludedDomainNames.any (· == name)

private def publicXrefDomains (state : TraverseState) :
    Verso.NameMap Verso.Multi.Domain := Id.run do
  let mut publicDomains : Verso.NameMap Verso.Multi.Domain := {}
  for (name, domain) in state.domains do
    if isPublicXrefDomain name then
      let domain := if name == Informal.TraversalIndex.Nodes.domainName then
        { domain with objects := domain.objects.filterMap fun _ obj => do
            if obj.ids.isEmpty then none else do
              let node ← (fromJson? (α := Informal.RenderNode) obj.data).toOption
              -- Public links need resolved node metadata, not code rendering payloads.
              let canonical := Informal.TraversalIndex.Nodes.resolveCanonical state node
              let selected := Informal.TraversalIndex.TraversalPreviews.canonicalTarget? state node.label
              let (target, facet) ← (selected.bind fun (facet, occurrence) =>
                occurrence.target.map (·, facet)) <|> (do
                  let target ← Informal.TraversalIndex.Nodes.target? state node.label
                  return (target, if canonical.isProof then .proof else .statement))
              let data : Informal.PublicXrefData := { canonical.toPublicXrefData with
                facet := facet.suffix }
              some { obj with data := toJson data, ids := { target } } }
        else domain
      publicDomains := publicDomains.insert! name domain
  publicDomains

def buildPublicXrefJson (state : TraverseState) : Json :=
  Verso.Multi.xrefJson (publicXrefDomains state) state.externalTags

private def replaceFindPageXref (html xrefJson : String) : Option String :=
  let marker := "window.xref = "
  match html.splitOn marker with
  | before :: afterMarkerPart :: afterMarkerParts =>
      let afterMarker := String.intercalate marker (afterMarkerPart :: afterMarkerParts)
      match afterMarker.splitOn Verso.Genre.Manual.find.js with
      | _oldJson :: afterFindJsPart :: afterFindJsParts =>
          some <|
            before ++ marker ++ xrefJson ++ ";\n" ++
            Verso.Genre.Manual.find.js ++
            String.intercalate Verso.Genre.Manual.find.js (afterFindJsPart :: afterFindJsParts)
      | _ => none
  | _ => none

def emitPublicXref (mode : Mode) (logError : String → IO Unit) (cfg : Verso.Genre.Manual.Config)
    (state : TraverseState) : IO Unit := do
  let outDir := outDirForMode cfg mode
  let json := (buildPublicXrefJson state).compress
  IO.FS.writeFile (outDir / "xref.json") json
  let findIndex := outDir / "find" / "index.html"
  if ← findIndex.pathExists then
    let html ← IO.FS.readFile findIndex
    match replaceFindPageXref html json with
    | some html => IO.FS.writeFile findIndex html
    | none => logError s!"Blueprint xref filter: could not find embedded xref payload in {findIndex}"

private def externalMarkupArray (state : TraverseState) (label : Name) :
    Array Informal.Data.ExternalMarkup :=
  (Informal.TraversalIndex.ExternalMarkup.data? state label).map (·.markup.toArray) |>.getD #[]

private def groupTitle? (state : TraverseState) (parent : Name) : Option String :=
  match Informal.TraversalIndex.Groups.data? state parent with
  | some groupData =>
      let header := groupData.header.trimAscii.toString
      if header.isEmpty then none else some header
  | none => none

private def blockParentTitle? (state : TraverseState) (blockData : Informal.BlockData) : Option String :=
  blockData.parent.map fun parent =>
    (groupTitle? state parent).getD (labelString parent)

private def externalDeclsFromLeanPreviewKeys
    (state : TraverseState)
    (keys : Array String) : Array Informal.Data.ExternalRef :=
  keys.filterMap fun key =>
    match Informal.TraversalIndex.LeanCodePreviews.entry? state key with
    | some { source := .externalDecl decl, .. } => some decl
    | _ => none

/-- Resolve missing canonical external-declaration snippet payloads into explicit
render-error diagnostics before emitting manifest `codeData`. -/
private def resolveManifestCodeRenderErrors (state : TraverseState)
    (code : Informal.BlockCodeData) : Informal.BlockCodeData :=
  let hasSnippet := Informal.TraversalIndex.ExternalDeclSnippets.hasSnippet state
  { code with
    externalDecls := code.externalDecls.map (Informal.ExternalCode.withResolvedRenderError hasSnippet) }

private def blockCodeData?
    (state : TraverseState)
    (entry : PreviewCache.Entry)
    (blockData : Informal.BlockData) : Option Informal.BlockCodeData :=
  let code := blockData.codeData.getD {}
  let code :=
    if !code.externalDecls.isEmpty then code else
      { code with externalDecls := externalDeclsFromLeanPreviewKeys state entry.leanCodePreviewKeys }
  (resolveManifestCodeRenderErrors state code).nonempty?

/-- Resolved inputs for one included node. A statement synthesized solely for
external markup keeps its distinct resource key. -/
private structure SiteInput where
  canonical : BlockData
  markup : Array Data.ExternalMarkup
  statement? : Option (EntryKind × RenderingResolution.Facet)
  proof? : Option RenderingResolution.Facet

private def SiteInput.facets (input : SiteInput) : Array RenderingResolution.Facet :=
  (input.statement?.map (·.2)).toArray ++ input.proof?.toArray

/-- Materialize canonical `LeanCodePreview` entries for any external declarations
referenced by site facets (including external-Markdown-only facets that bypass
ordinary Manual block traversal). -/
private def materializeExternalCodePreviews
    (state : TraverseState) (inputs : Array SiteInput) : TraverseState :=
  inputs.foldl (init := state) fun state input =>
    input.facets.foldl (init := state) fun state facet =>
      let decls := facet.data.codeData.toArray.flatMap (·.externalDecls)
      decls.foldl (init := state) fun state decl =>
        let key := Informal.TraversalIndex.LeanCodePreviews.lookupKey decl.canonical
        let canonicalDecl := Informal.LeanCodePreview.canonicalExternalDeclRef state decl
        let existingDecl? :=
          match Informal.TraversalIndex.LeanCodePreviews.entry? state key with
          | some { source := .externalDecl existingDecl, .. } => some existingDecl
          | _ => none
        let shouldWrite :=
          (Informal.TraversalIndex.LeanCodePreviews.object? state key).isNone ||
            (existingDecl?.isSome &&
              Informal.LeanCodePreview.shouldUpgradeExternalDecl existingDecl? canonicalDecl)
        if !shouldWrite then
          state
        else
          let entry := Informal.LeanCodePreview.Entry.ofExternalDecl decl.canonical canonicalDecl
          state.saveDomainObjectData Informal.LeanCodePreview.domainName key (toJson entry)

private def prepareSiteInputs (state : TraverseState) (logError : String → IO Unit) :
    IO (Array SiteInput) := do
  let mut facets : Std.HashMap String (Option PreviewCache.Entry) := {}
  let mut requested : NameSet := {}
  for decoded in TraversalIndex.TraversalPreviews.entries state do
    match decoded with
    | .error error =>
      logError s!"Blueprint manifest: malformed preview entry {error.canonicalName}: {error.message}"
      facets := facets.insert error.canonicalName none
    | .ok stored =>
      match RenderingResolution.checkFacetKey stored.canonicalName stored.data with
      | .error error =>
        logError s!"Blueprint manifest: {error}"
        facets := facets.insert stored.canonicalName none
      | .ok () =>
        facets := facets.insert stored.canonicalName (some stored.data)
        requested := requested.insert stored.data.label
  let mut markupByLabel : Lean.NameMap (Array Data.ExternalMarkup) := {}
  for decoded in TraversalIndex.ExternalMarkup.entries state do
    match decoded with
    | .error error =>
      logError s!"Blueprint manifest: malformed external-markup entry {error.canonicalName}: {error.message}"
    | .ok stored =>
      if stored.canonicalName != stored.data.label.toString then
        logError s!"Blueprint manifest: external-markup key {stored.canonicalName} disagrees with its label {stored.data.label}"
      else unless stored.data.markup.isEmpty do
        requested := requested.insert stored.data.label
        markupByLabel := markupByLabel.insert stored.data.label stored.data.markup.toArray
  let mut inputs := #[]
  for decoded in TraversalIndex.Nodes.allEntries state do
    match decoded with
    | .error error => logError s!"Blueprint manifest: malformed node {error.canonicalName}: {error.message}"
    | .ok stored =>
      let node := stored.data
      let label := node.label
      if stored.canonicalName != label.toString then
        logError s!"Blueprint manifest: node key {stored.canonicalName} disagrees with its label {label}"
        continue
      unless requested.contains label || TraversalIndex.Nodes.hasRenderedOccurrence state label do continue
      requested := requested.erase label
      let canonical := (TraversalIndex.Nodes.resolveCanonical state node).withResolvedNumbering state
      let resolve := RenderingResolution.Facet.ofNode node canonical
      let markup := (markupByLabel.get? label).getD #[]
      let statement? := match facets[PreviewCache.statementKey label]? with
        | some stored => stored.map fun preview => (EntryKind.block, resolve preview)
        | none => if markup.isEmpty then none else
            some (.externalMarkup, resolve (PreviewCache.Entry.ofBlocks label .statement #[]))
      let proof? := (facets[PreviewCache.proofKey label]?).join.map resolve
      inputs := inputs.push { canonical, markup, statement?, proof? }
  for label in requested do
    logError s!"Blueprint manifest: missing rendering node for '{label}'"
  return inputs.qsort fun a b => a.canonical.traversalOrderLess b.canonical

private def leanCodePreviewSourceRefs (state : TraverseState) (inputs : Array SiteInput) :
    Std.HashMap String (Array Informal.Source.Ref) := Id.run do
  let mut sources : Std.HashMap String (Array Informal.Source.Ref) := {}
  for input in inputs do
    for facet in input.facets do
      if let some sourceRef := facet.preview.sourceRef then
        if sourceRef.validationErrors.isEmpty then
          for key in RenderingResolution.codePreviewKeys state facet do
            sources := sources.insert key (pushUnique (sources[key]?.getD #[]) sourceRef)
  return sources

private def relatedEntryForBlock
    (state : TraverseState)
    (blockData : Informal.BlockData)
    (dependencies : Array Relation.Dependency := #[]) : RelatedEntry :=
  let reference := RenderingResolution.referenceOfData state blockData
  {
    label := blockData.label
    title := reference.title
    href := reference.href
    previewKey := reference.previewKey
    dependencies
  }

private def RelatedEntry.ofPanel (entry : Informal.RelatedPanel.PanelEntry) : RelatedEntry := {
  label := entry.label
  title := entry.previewTitle
  href := entry.href
  previewKey := entry.previewKeys[0]?
  dependencies := entry.dependencies
}

private def buildUsesRelations (state : TraverseState) (data : Informal.BlockData) : Array RelatedEntry :=
  (Informal.RelatedPanel.usesEntries state data none).map RelatedEntry.ofPanel

private def buildUsedByRelations (state : TraverseState) (data : Informal.BlockData) : Array RelatedEntry :=
  (Informal.RelatedPanel.usedByEntries state data).map RelatedEntry.ofPanel

private def groupRelationHeader
    (state : TraverseState)
    (parent : Name) : String × Bool :=
  match Informal.TraversalIndex.Groups.data? state parent with
  | some groupData =>
      let header := groupData.header.trimAscii.toString
      (if header.isEmpty then labelString parent else header, true)
  | none => (labelString parent, false)

/--
Resolve traversal-backed group metadata from the member index installed by the
standard Blueprint traversal pipeline. Every member is listed, including the entry
itself, as its group popup shows them.
-/
def groupRelationForEntry? (state : TraverseState) (entry : Entry) : Option GroupRelation := do
  let parent ← entry.parent
  let labels ← Informal.TraversalIndex.RelatedPanelGroupMembersCache.data? state parent
  let entries := labels.filterMap fun label =>
    (RenderingResolution.canonical state label).toOption.map (relatedEntryForBlock state)
  let (title, declared) := groupRelationHeader state parent
  pure { label := parent, title, declared, entries }

private def blockSemanticManifestEntry
    (state : TraverseState)
    (resolved : RenderingResolution.Facet)
    (externalMarkup : Array Informal.Data.ExternalMarkup) (codeKeys : Array String) : Entry :=
  let preview := resolved.preview
  let blockData := resolved.data
  let reference := RenderingResolution.referenceOfData state resolved.data (some preview.facet)
  let heading? := (blockData.display state).numberedHeading?
  let codeData := blockCodeData? state preview blockData
  {
    key := PreviewCache.key preview.label preview.facet
    targetKind := .block
    toBlockMetadata := blockData.toBlockMetadata
    facet := preview.facet
    kind := some blockData.kind
    title := reference.title
    displayCaption := heading?.map (·.caption)
    displayLabel := heading?.map (·.displayLabel)
    href := reference.href
    sourceLocation := preview.sourceLocation
    parentTitle := blockParentTitle? state blockData
    leanCodePreviewKeys := codeKeys
    codeData
    issueNumber := blockData.issueUrl.bind fun url => (Informal.issueNumberSegment? url).bind String.toNat?
    foldProofBlock := preview.foldProofBlock
    foldCodeBlock := preview.foldCodeBlock
    relationPanelsOpenOnHover := preview.relationPanelsOpenOnHover
    externalMarkup
    sources := match preview.sourceRef with
      | some sourceRef => if sourceRef.validationErrors.isEmpty then #[sourceRef] else #[]
      | none => #[]
    uses := buildUsesRelations state blockData
    usedBy := buildUsedByRelations state blockData
  }

/-- Project a resolved facet into the manifest shell without repeating semantic lookup. -/
def blockEntryOfFacet (state : TraverseState) (resolved : RenderingResolution.Facet) : Entry :=
  blockSemanticManifestEntry state resolved (externalMarkup := externalMarkupArray state resolved.preview.label)
    (codeKeys := RenderingResolution.codePreviewKeys state resolved)

/-- Rendered resources stay structured until their nested presentation decisions
can be resolved. Only the final HTML cache contains opaque serialized bodies. -/
private structure RenderedResource where
  key : String
  html : Output.Html
  hasProse : Bool := false
  codeOverrides : Array (String × Output.Html) := #[]

/-- A metadata-only external statement has no rendered resource. Each label
produces at most one entry for each facet. -/
private abbrev SiteEntry := Entry × Option RenderedResource

private structure SiteNode where
  canonical : BlockData
  statement? : Option SiteEntry
  proof? : Option SiteEntry

private def SiteNode.entries (node : SiteNode) := node.statement?.toArray ++ node.proof?.toArray

private def SiteNode.row (state : TraverseState) (node : SiteNode) : NodeRow := Id.run do
  let data := node.canonical
  let primary := node.statement? <|> node.proof?
  let bodyless := if primary.isSome then none else
    let reference := RenderingResolution.referenceOfData state data
    some {
      toBlockMetadata := data.toBlockMetadata
      kind := some data.kind, title := reference.title, href := reference.href
      parentTitle := blockParentTitle? state data
      uses := buildUsesRelations state data, usedBy := buildUsedByRelations state data }
  return {
    label := data.label, assessment := data.assessment, completion := data.completion, realizations := data.realizations
    primaryKey := primary.map (·.1.key), bodyless }

/-- Prefer real prose on either facet, then a code-only facet, then a witness/markup body. -/
private def SiteNode.defaultKey? (node : SiteNode) : Option PreviewKey := do
  let entries := node.entries
  let selected ← entries.find? (fun (_, body) => body.any (·.hasProse)) <|>
    entries.find? (fun (entry, body) => entry.codeOnlyPreview && body.isSome) <|>
    entries.find? (fun (_, body) => body.isSome)
  PreviewKey.ofString? selected.1.key

private def buildGroupRelations (state : TraverseState) (nodes : Array SiteNode) : Array GroupRelation := Id.run do
  let mut groups : Array GroupRelation := #[]
  let mut indexes : Lean.NameMap Nat := {}
  for node in nodes do
    let data := node.canonical
    let some parent := data.parent | continue
    let member := relatedEntryForBlock state data
    match indexes.get? parent with
    | some index => groups := groups.modify index fun group => { group with entries := group.entries.push member }
    | none =>
      let (title, declared) := groupRelationHeader state parent
      indexes := indexes.insert parent groups.size
      groups := groups.push { label := parent, title, declared, entries := #[member] }
  return groups

private def reconcileCodeDeclSourceLocations (workspaceRoot : System.FilePath)
    (sourceModule? : Option Name) (codeData? : Option Informal.BlockCodeData) :
    IO (Option Informal.BlockCodeData) := do
  let some codeData := codeData? | return none
  let definedDefs ← codeData.literateDeclarations.definedDefs.mapM fun decl => do
    let sourceLocation ←
      Informal.Data.SourceLocationResult.reconcileForModule workspaceRoot sourceModule? decl.sourceLocation
    pure { decl with sourceLocation }
  let definedTheorems ← codeData.literateDeclarations.definedTheorems.mapM fun decl => do
    let sourceLocation ←
      Informal.Data.SourceLocationResult.reconcileForModule workspaceRoot sourceModule? decl.sourceLocation
    pure { decl with sourceLocation }
  return some {
    codeData with
    literateDeclarations := { definedDefs, definedTheorems }
  }

private def declPopupItemOfRef (state : TraverseState) (decl : Informal.Data.ExternalRef) :
    VersoBlueprint.DeclSnippet.DeclPopupItem :=
  Informal.ExternalCode.resolveDeclRow
    (Informal.TraversalIndex.ExternalDeclSnippets.lookupLocator? state) decl

/-- Resolve the ordered code panels once for both the popup and cached HTML.
Inline panels rule out a Cast popup for the group, but other panels in the
same group still need their own status, source links and diagnostics. -/
private def renderFacetCode (state : TraverseState) (entry : Entry)
    (panels : Array Entry) (hasProse : Bool) (hovers : Verso.Code.Hover.State Output.Html) :
    Array VersoBlueprint.DeclSnippet.DeclPopupItem × Array (String × Output.Html) ×
      Verso.Code.Hover.State Output.Html := Id.run do
  let decls := (entry.codeData.map (·.displayExternalDecls)).getD #[]
  let adopted := if hasProse then entry.codeData.bind (·.adoptedDocstring) else none
  let mut items := #[]
  let mut overrides := #[]
  let mut hovers := hovers
  for panel in panels do
    let #[canonical] := panel.declPopupItems | continue
    let some decl := decls.find? (·.canonical == panel.label) | do
      items := items.push canonical
      continue
    let row := declPopupItemOfRef state decl
    items := items.push row
    if row != canonical || adopted == some panel.label then
      let (html, next) := ExternalCode.renderPreviewHtmlWithCacheHovers #[decl] hovers
        (TraversalIndex.ExternalDeclSnippets.lookupSnippet? state) (adoptedDocstring? := adopted)
      overrides := overrides.push (panel.key, html)
      hovers := next
  return (if entry.codeOnlyPreview && items.size == panels.size then items else #[], overrides, hovers)

private def renderSiteFacet (impls : ExtensionImpls) (logError : String → IO Unit)
    (workspaceRoot : System.FilePath)
    (state : TraverseState) (markupConfig : ExternalMarkupRender.Config) (markup : Array Data.ExternalMarkup)
    (codeEntries : Std.HashMap String Entry) (kind : EntryKind) (facet : RenderingResolution.Facet)
    (hovers : Verso.Code.Hover.State Output.Html) : IO (Option SiteEntry × Verso.Code.Hover.State Output.Html) := do
  let preview := facet.preview
  let panels := (RenderingResolution.codePreviewKeys state facet).filterMap codeEntries.get?
  let code := panels.map (·.key)
  let sourceLocation ←
    Informal.Data.SourceLocationResult.reconcileForModule workspaceRoot preview.sourceModule?
      preview.sourceLocation
  let entry := {
    blockSemanticManifestEntry state facet (externalMarkup := markup) (codeKeys := code) with
    sourceLocation
  }
  let mut hovers := hovers
  if kind == .block then
    let mut prose? := none
    if preview.hasRenderedBody then
      let rendered ← Informal.renderManualBlocksHtmlWithStateAndHovers preview.blocks impls state
        (logError := logError) (hoverState := hovers)
      hovers := rendered.hoverState
      unless PreviewResources.htmlIsBlank rendered.html do prose? := some rendered.html
    let body? := prose? <|> (do
      guard (preview.facet == .statement)
      (ExternalMarkupRender.previewBody? markupConfig markup).filter (!PreviewResources.htmlIsBlank ·))
    if body?.isSome || !code.isEmpty then
      let entry := { entry with
        sourceBackedPreview := body?.isSome && prose?.isNone
        codeOnlyPreview := body?.isNone }
      let (declPopupItems, codeOverrides, next) := renderFacetCode state entry panels prose?.isSome hovers
      return (some ({ entry with declPopupItems }, some {
        key := entry.key, html := body?.getD codeOnlyBlockPreviewHtml, hasProse := prose?.isSome,
        codeOverrides }), next)
  if preview.facet == .proof || markup.isEmpty then return (none, hovers)
  let entry := { entry with
    key := externalMarkupEntryKey preview.label, targetKind := .externalMarkup,
    sourceBackedPreview := true }
  let resource := do
    let selected ← ExternalMarkupRender.selected? markupConfig markup
    let html ← renderExternalMarkupEntryHtml markupConfig entry.blockData entry.heading selected markup entry.sources
      (TraversalIndex.SourceDocuments.forRefs state entry.sources)
    guard (!PreviewResources.textIsBlank html)
    return { key := entry.key, html := .raw html : RenderedResource }
  return (some (entry, resource), hovers)

private def buildSiteNodes (impls : ExtensionImpls) (logError : String → IO Unit)
    (workspaceRoot : System.FilePath)
    (state : TraverseState) (inputs : Array SiteInput) (codeEntries : Std.HashMap String Entry)
    (config : ExternalMarkupRender.Config) (hovers : Verso.Code.Hover.State Output.Html) :
    IO (Array SiteNode × Verso.Code.Hover.State Output.Html) := do
  let mut nodes := #[]
  let mut hovers := hovers
  for input in inputs do
    let render := renderSiteFacet impls logError workspaceRoot state config input.markup codeEntries
    let (statement?, next) ← match input.statement? with
      | some (kind, facet) => render kind facet hovers
      | none => pure (none, hovers)
    let (proof?, next) ← match input.proof? with
      | some facet => render .block facet next
      | none => pure (none, next)
    nodes := nodes.push { canonical := input.canonical, statement?, proof? }
    hovers := next
  return (nodes, hovers)

private def declarationRangeToLspRange (range : Lean.DeclarationRange) : Lean.Lsp.Range := {
  start := {
    line := range.pos.line - 1
    character := range.charUtf16
  }
  «end» := {
    line := range.endPos.line - 1
    character := range.endCharUtf16
  }
}

private def externalDeclSourceLocation (decl : Informal.Data.ExternalRef) :
    Informal.Data.SourceLocationResult :=
  match decl.provenance.sourcePath?, decl.range? with
  | some path, some range =>
      Informal.Data.SourceLocationResult.found {
        path
        range := declarationRangeToLspRange range
        href := decl.sourceHref?
      }
  | none, none =>
      Informal.Data.SourceLocationResult.unavailable
        s!"Lean declaration source path and range unavailable for {decl.canonical}"
  | none, some _ =>
      Informal.Data.SourceLocationResult.unavailable
        s!"Lean declaration source path unavailable for {decl.canonical}"
  | some _, none =>
      Informal.Data.SourceLocationResult.unavailable
        s!"Lean declaration source range unavailable for {decl.canonical}"

private def leanCodePreviewSourceLocation (entry : Informal.LeanCodePreview.Entry) :
    Informal.Data.SourceLocationResult :=
  match entry.source with
  | .externalDecl decl => externalDeclSourceLocation decl
  | .inlineBlocks _ _ sourceLocation => sourceLocation

private def leanCodePreviewManifestEntry
    (state : TraverseState)
    (sourceRefs : Std.HashMap String (Array Informal.Source.Ref))
    (key : String)
    (panel : RenderingResolution.CodePanel) : Entry :=
  let entry := panel.preview
  {
    key
    targetKind :=
      match entry.source with
      | .inlineBlocks .. => .inlineLeanCode
      | .externalDecl _ => .leanDecl
    label := entry.target
    facet := .statement
    title :=
      match entry.source with
      | .inlineBlocks label .. => s!"Lean code for {label}"
      | .externalDecl _ => Informal.LeanCodePreview.title entry.target
    sources := (sourceRefs.get? key).getD #[]
    href := Informal.TraversalIndex.LeanCodePreviews.href? state key
    sourceLocation := leanCodePreviewSourceLocation entry
    codeData := panel.facts.nonempty?
    declPopupItems :=
      match entry.source with
      | .inlineBlocks .. => #[]
      | .externalDecl decl =>
        let effectiveDecl :=
          (panel.facts.displayExternalDecls.find? (·.canonical == decl.canonical)).getD decl
        #[declPopupItemOfRef state effectiveDecl]
  }

private def buildLeanCodeEntries
    (impls : ExtensionImpls)
    (logError : String → IO Unit)
    (workspaceRoot : System.FilePath)
    (state : TraverseState)
    (inputs : Array SiteInput)
    (hoverState : Verso.Code.Hover.State Output.Html)
    (verbose : Bool := false) :
    IO (Array Entry × Array RenderedResource × Verso.Code.Hover.State Output.Html) := do
  let mut entries := #[]
  let mut htmlEntries := #[]
  let mut hoverState := hoverState
  let mut timings := #[]
  let sourceRefs ←
    if verbose then
      let sourceRefsStart ← IO.monoMsNow
      let sourceRefs := leanCodePreviewSourceRefs state inputs
      let sourceRefsFinish ← IO.monoMsNow
      logBuildProgress true
        s!"Lean code preview source refs built in {elapsedMsText (sourceRefsFinish - sourceRefsStart)}"
      pure sourceRefs
    else
      pure <| leanCodePreviewSourceRefs state inputs
  let decodedEntries ←
    if verbose then
      let decodeStart ← IO.monoMsNow
      let decodedEntries := Informal.TraversalIndex.LeanCodePreviews.entries state
      let decodeFinish ← IO.monoMsNow
      logBuildProgress true <|
        s!"Lean code preview entries: {storedEntryCountText decodedEntries.size}; " ++
        s!"decoded in {elapsedMsText (decodeFinish - decodeStart)}"
      pure decodedEntries
    else
      pure <| Informal.TraversalIndex.LeanCodePreviews.entries state
  for decoded in decodedEntries do
    match decoded with
    | .error err =>
      logError s!"Blueprint manifest: malformed Lean-code preview entry {err.canonicalName}: {err.message}"
    | .ok stored =>
      let entry := stored.data
      let key := stored.canonicalName
      let panel ← match RenderingResolution.codePanel state key entry with
        | .ok panel => pure panel
        | .error error =>
          logError s!"Blueprint manifest: {error}"
          continue
      let start ← if verbose then IO.monoMsNow else pure 0
      let rendered ← Informal.LeanCodePreview.renderWithState panel.preview impls state
        (logError := logError) (hoverState := hoverState)
      let renderFinish ← if verbose then IO.monoMsNow else pure 0
      hoverState := rendered.hoverState
      let htmlIsEmpty := PreviewResources.htmlIsBlank rendered.html
      let blankCheckFinish ← if verbose then IO.monoMsNow else pure 0
      let manifestEntry? ←
        if htmlIsEmpty then
          pure none
        else
          let baseEntry := leanCodePreviewManifestEntry state sourceRefs key panel
          match panel.preview.source with
          | .inlineBlocks _ _ _ =>
              let sourceLocation ←
                Informal.Data.SourceLocationResult.reconcileForModule workspaceRoot
                  panel.preview.sourceModule? baseEntry.sourceLocation
              let codeData ←
                reconcileCodeDeclSourceLocations workspaceRoot panel.preview.sourceModule?
                  baseEntry.codeData
              pure (some { baseEntry with sourceLocation, codeData })
          | .externalDecl _ =>
              pure (some baseEntry)
      let metadataFinish ← if verbose then IO.monoMsNow else pure 0
      if let some manifestEntry := manifestEntry? then
        entries := entries.push manifestEntry
        htmlEntries := htmlEntries.push { key := manifestEntry.key, html := rendered.html }
      if verbose then
        let storeFinish ← IO.monoMsNow
        timings := timings.push {
          key
          kind := leanCodePreviewTimingKind entry
          totalMs := storeFinish - start
          renderMs := renderFinish - start
          blankCheckMs := blankCheckFinish - renderFinish
          metadataMs := if htmlIsEmpty then 0 else metadataFinish - blankCheckFinish
          storeMs := if htmlIsEmpty then 0 else storeFinish - metadataFinish
        }
  if verbose then
    logBuildProgress true <|
      s!"Lean code preview emitted {entries.size} manifest entries"
  logLeanCodePreviewTimings verbose timings
  pure (entries, htmlEntries, hoverState)

private def renderCitationEntryHtml
    (impls : ExtensionImpls)
    (logError : String → IO Unit)
    (state : TraverseState)
    (entry : Informal.Cite.CitationPreviewData)
    (hoverState : Verso.Code.Hover.State Output.Html) :
    IO (Output.Html × Verso.Code.Hover.State Output.Html) := do
  let rendered ← Informal.renderManualHtmlWithStateAndHovers
    (entry.item.citation.bibHtml (Verso.Doc.Html.ToHtml.toHtml (genre := Verso.Genre.Manual)))
    impls state (logError := logError) (hoverState := hoverState)
  let body := Informal.Cite.citationPreviewBody rendered.html entry.kind entry.index
  pure (body, rendered.hoverState)

private def buildCitationEntries
    (impls : ExtensionImpls)
    (logError : String → IO Unit)
    (state : TraverseState)
    (hoverState : Verso.Code.Hover.State Output.Html) :
    IO (Array Entry × Array RenderedResource × Verso.Code.Hover.State Output.Html) := do
  let mut entries := #[]
  let mut htmlEntries := #[]
  let mut hoverState := hoverState
  for decoded in Informal.TraversalIndex.CitationPreviews.entries state do
    match decoded with
    | .error err =>
      logError s!"Blueprint manifest: malformed citation preview entry {err.canonicalName}: {err.message}"
    | .ok stored =>
      let citation := stored.data
      let (html, hoverState') ← renderCitationEntryHtml impls logError state citation hoverState
      hoverState := hoverState'
      if PreviewResources.htmlIsBlank html then
        continue
      let manifestEntry : Entry := {
        key := citation.key
        targetKind := .citation
        label := citation.item.label.toName
        facet := .statement
        title := Informal.Cite.citationPreviewTitle citation.item
        href := Informal.TraversalIndex.Bibliography.href? state citation.item.label
      }
      entries := entries.push manifestEntry
      htmlEntries := htmlEntries.push { key := manifestEntry.key, html }
  pure (entries, htmlEntries, hoverState)

private def buildSourceDocuments
    (logError : String → IO Unit)
    (state : TraverseState) : IO (Array Informal.Source.Document) := do
  let mut documents := #[]
  for decoded in Informal.TraversalIndex.SourceDocuments.entries state do
    match decoded with
    | .error err =>
      logError s!"Blueprint manifest: malformed source-document entry {err.canonicalName}: {err.message}"
    | .ok stored =>
      let errs := stored.data.validationErrors
      if errs.isEmpty then
        documents := documents.push stored.data
      else
        for err in errs do
          logError s!"Blueprint manifest: invalid source-document '{stored.data.id}': {err.message}"
  pure <| documents.qsort (fun a b => a.id < b.id)

/-- Check a text span against its document's files: the document declares `textRoot`,
the file exists under it, and the line range lies within the file. -/
private def validateTextSpan
    (logError : String → IO Unit) (projectRoot : System.FilePath) (key : String)
    (document : Informal.Source.Document) (range : Informal.Source.TextRange) : IO Unit := do
  let some root := document.textRoot
    | logError s!"Blueprint manifest: source ref for facet {key} gives text range '{range.path}', but source document '{document.id}' declares no textRoot"
  let file := projectRoot / root / range.path
  unless ← file.pathExists do
    logError s!"Blueprint manifest: source ref for facet {key} names text file '{range.path}', which does not exist under textRoot '{root}' of source document '{document.id}'"
    return
  let lines := (← IO.FS.lines file).size
  if range.endLine > lines then
    logError s!"Blueprint manifest: source ref for facet {key} gives lines {range.startLine}-{range.endLine} of '{range.path}', which has {lines} lines"

private def validateSourceRefs
    (logError : String → IO Unit)
    (documents : Array Informal.Source.Document)
    (inputs : Array SiteInput) : IO Unit := do
  let projectRoot ← IO.currentDir
  for input in inputs do
    for facet in input.facets do
      if let some sourceRef := facet.preview.sourceRef then
        let key := PreviewCache.key facet.preview.label facet.preview.facet
        let refErrs := sourceRef.validationErrors
        for err in refErrs do
          logError s!"Blueprint manifest: invalid source ref for facet {key}: {err.message}"
        match documents.find? (·.id == sourceRef.document) with
        | none =>
          logError s!"Blueprint manifest: source ref for facet {key} references unknown source document '{sourceRef.document}'"
        | some document =>
          for span in sourceRef.spans do
            if let some range := span.text then
              if range.validationErrors.isEmpty then
                validateTextSpan logError projectRoot key document range

/-- Merge graph-only nodes with capture or finalized statuses into the
manifest node and group catalogs, and report any finalized status conflicts
across site rows and custom graphs regardless of graph order. -/
private def mergeCustomGraphCatalog
    (state : TraverseState)
    (logError : String → IO Unit)
    (siteNodes : Array NodeRow)
    (siteGroups : Array GroupRelation)
    (stageMap : Lean.NameMap String)
    (graphs : Array Informal.Graph.GraphData) : IO (Array NodeRow × Array GroupRelation) := do
  let customGroups : Lean.NameMap (String × Bool) :=
    graphs.foldl (init := {}) fun acc graph =>
      graph.groups.foldl (init := acc) fun acc group =>
        let title := group.title.trimAscii.toString
        let title := if title.isEmpty then labelString group.label else title
        match acc.get? group.label with
        | none => acc.insert group.label (title, group.declared)
        | some (_, existingDeclared) =>
          if !existingDeclared && group.declared then
            acc.insert group.label (title, true)
          else
            acc
  let mut nodes := siteNodes
  let mut groups := siteGroups
  let mut groupIndexes : Lean.NameMap Nat := {}
  for idx in [:groups.size] do
    groupIndexes := groupIndexes.insert groups[idx]!.label idx
  let mut recorded : Lean.NameMap (String × GraphStatus) :=
    siteNodes.foldl (init := {}) fun acc row =>
      let status := row.assessment.map (assessmentGraphStatus · (stageMap.get? row.label))
      acc.insert row.label ("site node catalog", status.getD unassessedGraphStatus)
  let checkStatus (label : Name) (firstOwner graphKey : String) (expected actual : GraphStatus) : IO Unit := do
    unless expected == actual do
      logError s!"Blueprint manifest: conflicting graph status for {label} between {firstOwner} and graph '{graphKey}'"
  for graph in graphs do
    for node in graph.nodes do
      let status := graphNodeStatus node
      match recorded.get? node.label with
      | some (firstOwner, existingStatus) =>
        checkStatus node.label firstOwner graph.key existingStatus status
      | none =>
        let captured? := TraversalIndex.Nodes.capturedData? state node.label
        let assessment := captured?.bind (·.assessment)
        let (owner, expectedStatus) := match assessment with
          | some value =>
            (s!"captured assessment for {node.label}", assessmentGraphStatus value (stageMap.get? node.label))
          | none => (s!"graph '{graph.key}'", status)
        checkStatus node.label owner graph.key expectedStatus status
        recorded := recorded.insert node.label (owner, expectedStatus)
        if assessment.isSome || status != unassessedGraphStatus then
          let baseMeta : NodeOccurrenceMetadata :=
            match captured? with
            | some data =>
              let reference := RenderingResolution.referenceOfData state data
              { toBlockMetadata := data.toBlockMetadata
                kind := some data.kind
                title := reference.title
                href := reference.href <|> node.href
                uses := buildUsesRelations state data
                usedBy := buildUsedByRelations state data }
            | none =>
              { label := node.label
                parent := node.parent
                authoredLabel := labelString node.label
                kind := node.kind
                title := node.title
                href := node.href }
          let (parentTitle, nextGroups, nextGroupIndexes) :=
            match baseMeta.parent with
            | none => (none, groups, groupIndexes)
            | some parent =>
              let member : RelatedEntry := {
                label := node.label
                title := baseMeta.title
                href := baseMeta.href
                previewKey := none
              }
              match groupIndexes.get? parent with
              | some idx =>
                let title := groups[idx]!.title
                let groups := groups.modify idx fun group =>
                  { group with entries := group.entries.push member }
                (some title, groups, groupIndexes)
              | none =>
                let (title, declared) :=
                  match Informal.TraversalIndex.Groups.data? state parent with
                  | some groupData =>
                    let header := groupData.header.trimAscii.toString
                    (if header.isEmpty then labelString parent else header, true)
                  | none =>
                    customGroups.getD parent (labelString parent, false)
                let idx := groups.size
                let groups := groups.push { label := parent, title, declared, entries := #[member] }
                let groupIndexes := groupIndexes.insert parent idx
                (some title, groups, groupIndexes)
          groups := nextGroups
          groupIndexes := nextGroupIndexes
          nodes := nodes.push {
            label := node.label
            assessment
            completion := captured?.bind (·.completion)
            realizations := (captured?.map (·.realizations)).getD {}
            primaryKey := none
            bodyless := some { baseMeta with parentTitle }
          }
  return (nodes, groups)

/--
Build the semantic Blueprint manifest and rendered-fragment cache from a
completed Manual traversal state.

This is the traversal-to-public-data boundary: traversal domains may contain
semantic payloads that are not visible as rendered page bodies, such as bodyless
external-markup directives carrying Lean preview keys. Preserve those facts in
the manifest, and keep rendered fragments in the HTML cache.
-/
def buildPreviewDataFiles
    (impls : ExtensionImpls)
    (logError : String → IO Unit)
    (preparedState : PreparedPreviewState)
    (externalMarkupConfig : Informal.ExternalMarkupRender.Config := {})
    (verbose : Bool := false) : IO Files := do
  let state := preparedState.state
  let impls := Inline.withPreviewRendering impls PreviewResources.deferred
    |> (Block.withPreviewRendering · PreviewResources.deferred)
    |> (Informal.Commands.withSummaryPreviewRendering · PreviewResources.deferred)
    |> Informal.Commands.withDeferredGraphs
  let inputs ← withTimedBuildProgress verbose "preparing facet export inputs" <|
    prepareSiteInputs state logError
  let state := materializeExternalCodePreviews state inputs
  let hoverState := HtmlCache.initialHoverState
  let workspaceRoot ← IO.currentDir
  let (leanCodePreviews, leanCodeHtml, hoverState) ←
    withTimedBuildProgress verbose "building Lean code preview entries" <|
      buildLeanCodeEntries impls logError workspaceRoot state inputs hoverState (verbose := verbose)
  let (citationPreviews, citationHtml, hoverState) ←
    withTimedBuildProgress verbose "building citation preview entries" <|
      buildCitationEntries impls logError state hoverState
  let sourceDocuments ←
    withTimedBuildProgress verbose "building source document catalog" <|
      buildSourceDocuments logError state
  withTimedBuildProgress verbose "validating source references" <|
    validateSourceRefs logError sourceDocuments inputs
  let codeEntries := leanCodePreviews.foldl (init := ({} : Std.HashMap String Entry)) fun index entry =>
    index.insert entry.key entry
  let (siteNodes, hoverState) ← withTimedBuildProgress verbose "building node previews" <|
    buildSiteNodes impls logError workspaceRoot state inputs codeEntries externalMarkupConfig hoverState
  let siteEntries := siteNodes.flatMap SiteNode.entries
  let previews := (siteEntries.map (·.1) ++ leanCodePreviews ++ citationPreviews).qsort (fun a b => a.key < b.key)
  let htmlEntries := (siteEntries.filterMap (·.2) ++ leanCodeHtml ++ citationHtml).qsort (fun a b => a.key < b.key)
  let frontier : Informal.Frontier.Snapshot ←
    if (state.getDomainObject? TraversalIndex.RenderOverviews.spec.name "frontier").isNone then pure {}
    else match TraversalIndex.RenderOverviews.required state `frontier with
      | .ok frontier => pure frontier
      | .error message => throw (IO.userError message)
  let texPrelude := (Informal.Math.projectPrelude? state).getD ""
  let completion : Option Realizations.Assessment.Completion.Progress ←
    if (state.getDomainObject? TraversalIndex.RenderOverviews.spec.name "completion").isNone then pure none
    else match TraversalIndex.RenderOverviews.required state `completion with
      | .ok value => pure value
      | .error message => throw (IO.userError message)
  let manifest : File := {
    completion
    nodes := siteNodes.map (SiteNode.row state), previews, sourceDocuments, frontier, texPrelude
    groups := buildGroupRelations state siteNodes }
  let defaultKeys := siteNodes.foldl (init := ({} : Lean.NameMap PreviewKey)) fun keys node =>
    match node.defaultKey? with
    | some key => keys.insert node.canonical.label key
    | none => keys
  let index := { PreviewArtifactIndex.ofKeys manifest (htmlEntries.map (·.key)) with defaultKeys }
  let mut graphEntries := #[]
  for decoded in Informal.GraphApi.cachedEntries state (some index.defaultKey?) do
    match decoded with
    | .error err => logError s!"Blueprint manifest: malformed graph entry {err.canonicalName}: {err.message}"
    | .ok stored => graphEntries := graphEntries.push stored.data
  let graphs := graphEntries.qsort (fun a b => a.key < b.key)
  let (nodes, groups) ← mergeCustomGraphCatalog state logError manifest.nodes manifest.groups
    manifest.frontier.actionableStageMap graphs
  let manifest := { manifest with nodes, groups, graphs }
  let defaultAvailable := index.defaultMembership
  let resolveGraph := Informal.Commands.resolveDeferredGraphs state graphs
  let resolve := fun html => PreviewResources.finish (fun key => index.resolves key.value) html defaultAvailable resolveGraph
  let serializeStart ← if verbose then IO.monoMsNow else pure 0
  let resolvedEntries ← htmlEntries.mapM fun entry => do
    let serialize (key : String) (html : Output.Html) : IO String := do
      match resolve html with
      | .ok html => return html.render
      | .error error => throw (IO.userError s!"Blueprint resource {key}: {error}")
    let html ← serialize entry.key entry.html
    let codeOverrides? ← if entry.codeOverrides.isEmpty then pure none else
      some <$> entry.codeOverrides.mapM fun (key, body) => do
        return (key, ← serialize s!"{entry.key}/{key}" body)
    pure ({ key := entry.key, html, codeOverrides? } : HtmlCache.Entry)
  let hoverDocs ← hoverState.dedup.contentId.toArray.mapM fun (id, html) => do
    let html ← match resolve html with
      | .ok html => pure html
      | .error error => throw (IO.userError s!"Blueprint hover {id}: {error}")
    pure ({ id, html := html.render } : HtmlCache.HoverDoc)
  if verbose then
    let serializeFinish ← IO.monoMsNow
    let bytes := resolvedEntries.foldl (init := 0) fun n entry =>
      (entry.codeOverrides?.getD #[]).foldl (init := n + entry.html.utf8ByteSize) fun size (_, html) =>
        size + html.utf8ByteSize
    let hoverBytes := hoverDocs.foldl (fun n doc => n + doc.html.utf8ByteSize) 0
    logBuildProgress true s!"Finalized and serialized {resolvedEntries.size} preview bodies and {hoverDocs.size} hover payloads in {elapsedMsText (serializeFinish - serializeStart)}; {bytes} body bytes, {hoverBytes} hover bytes"
  let htmlCache : HtmlCache.File := {
    entries := resolvedEntries
    hoverDocs := hoverDocs.qsort (fun a b => a.id < b.id)
    texPrelude
  }
  let referencedChunks := previews.foldl (init := ({} : Std.HashSet String)) fun acc entry =>
    entry.declPopupItems.foldl (init := acc) fun acc item =>
      match item with
      | .snippet loc _ _ => acc.insert loc.chunkName
      | .missing _ | .renderError .. => acc
  let declSnippetChunks := (Informal.TraversalIndex.ExternalDeclSnippets.loadChunks state).filter fun c =>
    referencedChunks.contains c.chunkName
  pure <| Files.mk (manifest.finalizePreviewReferences index) htmlCache declSnippetChunks

private def dumpPreviewDataJson
    (select : Files → Json)
    (text : Part Manual)
    (options : List String)
    (extensionImpls : ExtensionImpls)
    (config : RenderConfig := {})
    (externalMarkupConfig : Informal.ExternalMarkupRender.Config := {}) : IO UInt32 := do
  let options ←
    match parsePdfOptions options with
    | .ok (_, options) => pure options
    | .error err =>
        IO.eprintln err
        return 2
  let errorCount : IO.Ref Nat ← IO.mkRef 0
  let logError msg := do
    errorCount.modify (· + 1)
    IO.eprintln msg
  let cfg ← ReaderT.run (parseRenderConfigOptions config options) extensionImpls
  let traverseCfg := { cfg with verbose := false }
  let some document ←
    ReaderT.run (HtmlDocument.traverse .multi traverseCfg text) extensionImpls
      |>.run (callbackLogger logError)
    | return 1
  let preparedState := PreparedPreviewState.prepare document.state
  let traverseState := preparedState.state
  let files ← buildPreviewDataFiles extensionImpls logError preparedState externalMarkupConfig
    (verbose := cfg.verbose)
  if let .error err := files.manifest.validateNodes then
    logError s!"Invalid Blueprint manifest: {err}"
    return 1
  let logger := callbackLogger logError
  reportPreviewMetadataLossWarnings logger traverseState files.manifest
  IO.println <| jsonPretty <| select files
  if (← errorCount.get) == 0 then pure 0 else pure 1

private def dumpManifest
    (text : Part Manual)
    (options : List String)
    (extensionImpls : ExtensionImpls)
    (config : RenderConfig := {})
    (externalMarkupConfig : Informal.ExternalMarkupRender.Config := {}) : IO UInt32 :=
  dumpPreviewDataJson (fun files => toJson files.manifest)
    text options extensionImpls config externalMarkupConfig

private def dumpHtmlCache
    (text : Part Manual)
    (options : List String)
    (extensionImpls : ExtensionImpls)
    (config : RenderConfig := {})
    (externalMarkupConfig : Informal.ExternalMarkupRender.Config := {}) : IO UInt32 :=
  dumpPreviewDataJson (fun files => toJson files.htmlCache)
    text options extensionImpls config externalMarkupConfig

private def readJsonFileOrEmptyObject (path : System.FilePath) : IO Json := do
  if !(← path.pathExists) then
    pure <| Json.mkObj []
  else
    match Json.parse (← IO.FS.readFile path) with
    | .ok json => pure json
    | .error err => throw <| IO.userError s!"could not parse JSON file {path}: {err}"

private def mergeHtmlCacheHoverDocsIntoVersoDocs
    (docsPath : System.FilePath) (htmlCache : HtmlCache.File) : IO Unit := do
  if htmlCache.hoverDocs.isEmpty then
    return
  let docs ← readJsonFileOrEmptyObject docsPath
  IO.FS.writeFile docsPath (toString <| docs.mergeObj htmlCache.hoverDocsJson)

/--
Export the canonical Blueprint manifest and rendered-fragment cache files
already retained by preview-enabled renderer preparation. This step performs no
fragment rendering and must run after page emission for hover-table merging.

The manifest contains semantic data keyed by `PreviewCache`, Lean preview key,
or citation key. The rendered-fragment cache contains the corresponding opaque
rendered fragments for browser hover previews and file-mode consumers such as
slides. Emission also writes the generated ESM APIs under `-verso-data/`, merges
hover payloads into the Verso docs side table, and reports non-fatal warnings
when traversal-preview metadata was lost before export.
-/
def emitBlueprintPreviewData : BlueprintExtraStep := fun preparedState => do
  let mode := preparedState.mode
  let cfg := preparedState.config.toConfig
  let logger : Verso.Logger IO ← read
  let logError := fun msg => logger.reportError msg
  let modeDescription := htmlModeDescription mode
  let state := preparedState.state
  let some files := preparedState.previewFiles?
    | Verso.reportError "Blueprint preview export requires prepared resources"; return
  reportPreviewMetadataLossWarnings logger state files.manifest
  let countSummary :=
    s!"{files.manifest.previews.size} previews, " ++
    s!"{files.htmlCache.entries.size} HTML cache entries, " ++
    s!"{files.declSnippetChunks.size} declaration snippet chunks, " ++
    s!"{files.manifest.sourceDocuments.size} source documents, " ++
    s!"{files.manifest.graphs.size} graphs"
  logBuildProgress cfg.verbose s!"{modeDescription} preview data contains {countSummary}"
  let outDir := outDirForMode cfg mode
  let dataDir := outDir / "-verso-data"
  withTimedBuildProgress cfg.verbose s!"writing {modeDescription} Blueprint manifest/cache files" <| do
    IO.FS.createDirAll dataDir
    IO.FS.writeFile (dataDir / manifestFilename) (toJson files.manifest).compress
    IO.FS.writeFile (dataDir / htmlCacheFilename) (toJson files.htmlCache).compress
    if !files.declSnippetChunks.isEmpty then
      let snippetDir := dataDir / declSnippetSubdir
      IO.FS.createDirAll snippetDir
      for chunk in files.declSnippetChunks do
        IO.FS.writeFile (snippetDir / chunk.chunkName) chunk.json
  withTimedBuildProgress cfg.verbose s!"writing {modeDescription} Blueprint runtime modules" <|
    writeBlueprintRuntimeModules dataDir
  withTimedBuildProgress cfg.verbose s!"merging {modeDescription} hover docs" <|
    mergeHtmlCacheHoverDocsIntoVersoDocs (outDir / "-verso-docs.json") files.htmlCache
  withTimedBuildProgress cfg.verbose s!"writing {modeDescription} public xref" <|
    emitPublicXref mode logError cfg state

def handleDumpSchemaFlag (args : List String) : IO (Option UInt32 × List String) := do
  if args.contains dumpSchemaFlag then
    IO.println schemaString
    pure (some 0, stripFlag dumpSchemaFlag args)
  else
    pure (none, args)

def handleCliFlags
    (text : Part Manual)
    (options : List String)
    (extensionImpls : ExtensionImpls)
    (config : RenderConfig := {})
    (externalMarkupConfig : Informal.ExternalMarkupRender.Config := {}) :
    IO (Option UInt32 × List String × Informal.ExternalMarkupRender.Config) := do
  if options.contains helpFlag then
    IO.println helpText
    pure (some 0, stripFlag helpFlag options, externalMarkupConfig)
  else if options.contains dumpSchemaFlag then
    let (dumped?, options) ← handleDumpSchemaFlag options
    pure (dumped?, options, externalMarkupConfig)
  else
    let (externalMarkupConfig, options) ←
      parseExternalMarkupRenderOptionsIO externalMarkupConfig options
    if options.contains dumpManifestFlag then
      let options := stripFlag dumpManifestFlag options
      let code ← dumpManifest text options extensionImpls config externalMarkupConfig
      pure (some code, options, externalMarkupConfig)
    else if options.contains dumpHtmlCacheFlag then
      let options := stripFlag dumpHtmlCacheFlag options
      let code ← dumpHtmlCache text options extensionImpls config externalMarkupConfig
      pure (some code, options, externalMarkupConfig)
    else
      pure (none, options, externalMarkupConfig)

/--
Blueprint's own stylesheets, the ones marked by `Informal.Stylesheet.mark`, in a fixed
order: by rank, then by content. Emitted last, these win specificity ties against
Verso's rules. Stylesheets from Verso or the project are left where they are, even
when they style Blueprint classes.

Verso keeps `extraCss` in a `HashSet` and emits it in hash order, so without this the
content of one stylesheet decides the cascade order of all the others. `extraCss` cannot
be rewritten here, so each page carries these rules twice until Verso orders it
(roadmap card UPC-0027).
-/
def blueprintCascadeCss (blocks : Array String) : String :=
  let ranked := blocks.filterMap fun css => (Informal.Stylesheet.rank? css).map (·, css)
  let ordered := ranked.qsort fun (rank, css) (rank', css') => rank < rank' || (rank == rank' && css < css')
  "\n\n".intercalate (ordered.map (·.2)).toList

/-- Head entries with Blueprint's ordered stylesheet first. Verso emits `extraHead` after
its own styles, so Blueprint rules follow Verso's, and a project's own head entries
still follow Blueprint's and win ties against them. -/
def withBlueprintCascade (extraHead : Array Html) (extraCss : Array String) : Array Html :=
  #[Lean.Html.element "style" #[] (.raw (blueprintCascadeCss extraCss))] ++ extraHead

/-- Emit only the document/layout pair admitted by the checked boundary. -/
private def PreparedRendererState.emit (prepared : PreparedRendererState) : EmitM Unit := do
  let extraHead := withBlueprintCascade prepared.config.extraHead
    (prepared.state.extraCss.toArray.map (·.css))
  let config := { prepared.config with extraHead }
  match prepared.mode with
  | .single => emitHtmlSingle config prepared.text prepared.state
  | .multi => emitHtmlMulti config prepared.text prepared.state

private def emitBlueprintHtml
    (extraSteps : List BlueprintExtraStep)
    (previewConfig? : Option Informal.ExternalMarkupRender.Config)
    (how : EmitHtml)
    (mode : Mode)
    (cfg : RenderConfig)
    (text : Part Manual)
    (multiEmittedRef? : Option (IO.Ref Bool) := none) : EmitM Unit := do
  if let .no := how then return
  let modeDescription := htmlModeDescription mode
  let document? ← match how with
    | .resumeFrom path =>
      withTimedBuildProgress cfg.verbose s!"loading {modeDescription} traversal state from {path}" <|
        HtmlDocument.load mode cfg path
    | _ =>
      withTimedBuildProgress cfg.verbose s!"{modeDescription} HTML traversal" <|
        HtmlDocument.traverse mode cfg text
  let some document := document? | return
  if let .delay path := how then
    withTimedBuildProgress cfg.verbose s!"saving {modeDescription} traversal state to {path}" <|
      document.save path
    return
  let prepared := PreparedRendererState.prepare document
  let prepared ← match previewConfig? with
    | none => pure prepared
    | some previewConfig => do
      let logger ← readThe (Verso.Logger IO)
      let files ← buildPreviewDataFiles (← read) logger.reportError
        prepared.previewState previewConfig (verbose := cfg.verbose)
      pure { prepared with previewFiles? := some files }
  if let some files := prepared.previewFiles? then
    if let .error err := files.manifest.validateNodes then
      let logger ← readThe (Verso.Logger IO)
      logger.reportError s!"Invalid Blueprint manifest: {err}"
      return
  let htmlRoot := outDirForMode prepared.config.toConfig prepared.mode
  withTimedBuildProgress cfg.verbose s!"writing {modeDescription} xrefs" <|
    emitXrefsJson htmlRoot prepared.state
  let impls ← read
  let pageImpls := match prepared.previewFiles? with
    | none => impls
    | some files => files.withPageExtensions impls
  withReader (fun _ => pageImpls) <|
    withTimedBuildProgress cfg.verbose s!"emitting {modeDescription} HTML" prepared.emit
  if prepared.previewFiles?.isSome then
    emitBlueprintPreviewData prepared
  for step in extraSteps do
    step prepared
  if let .multi := mode then
    if let some ref := multiEmittedRef? then
      ref.set true

private def blueprintMainCore (text : Part Manual)
    (extensionImpls : ExtensionImpls := by exact extension_impls%)
    (options : List String)
    (config : RenderConfig := {})
    (extraSteps : List BlueprintExtraStep := [])
    (pdfOptions : PdfOptions := {})
    (previewConfig? : Option Informal.ExternalMarkupRender.Config := none)
    (projectPreludeChunks : Array String := #[]) : IO UInt32 :=
  ReaderT.run go extensionImpls
where
  go : ReaderT ExtensionImpls IO UInt32 := do
    let extensionImpls ← read
    let cfg ← parseRenderConfigOptions (withBuildMetadataAssets config) options
    let cfg := if pdfOptions.enabled then { cfg with emitTeX := true } else cfg
    let buildMetadata ← readBuildMetadata
    let extraSteps := emitBuildMetadata buildMetadata :: extraSteps
    let canonicalDest ← VersoBlueprint.HtmlRoutes.resolveCanonicalOutputPath cfg.destination
    let cfg := { cfg with destination := canonicalDest }
    let mayEmitMulti := match cfg.emitHtmlMulti with
      | .no | .delay _ => false
      | _ => true
    let runEmission : IO (UInt32 × Bool) := do
      let multiEmittedRef ← IO.mkRef false
      let action : ReaderT ExtensionImpls (BuildLogT IO) Unit := do
        if cfg.emitTeX then
          withTimedBuildProgress cfg.verbose "TeX emission" <| do
            emitTeX cfg.toConfig text
            Informal.TeX.Cleanup.patchFile cfg.toConfig projectPreludeChunks

        emitBlueprintHtml extraSteps previewConfig? cfg.emitHtmlSingle .single cfg text
        emitBlueprintHtml extraSteps previewConfig? cfg.emitHtmlMulti .multi cfg text
          (multiEmittedRef? := some multiEmittedRef)

        if let some wcFile := cfg.wordCount then
          withTimedBuildProgress cfg.verbose s!"word count emission to {wcFile}" <|
            wordCount wcFile cfg.toConfig text
        if pdfOptions.enabled then
          Informal.TeX.Pdf.compile pdfOptions cfg.toConfig
      let code ← Verso.runWithLogger (action.run extensionImpls)
      return (code, ← multiEmittedRef.get)
    match ← IO.getEnv VersoBlueprint.HtmlRoutes.routeHandoffEnvVar with
    | some raw =>
        -- When `VBP_ROUTE_HANDOFF_FILE` is advertised by a parent `vbp build` that
        -- already holds the output lock, an empty, unreadable, malformed, or
        -- destination-mismatched handoff must fail promptly instead of falling back
        -- to standalone locking (which could deadlock against the parent) or writing
        -- HTML into a different directory than the parent's receipt destination.
        let trimmed := raw.trimAscii.toString
        if trimmed.isEmpty then
          throw <| IO.userError s!"{VersoBlueprint.HtmlRoutes.routeHandoffEnvVar} is set but empty"
        let handoffPath := System.FilePath.mk trimmed
        let handoff ← VersoBlueprint.HtmlRoutes.readRouteHandoff handoffPath
        if handoff.lockedDestination != canonicalDest.toString then
          throw <| IO.userError
            s!"{VersoBlueprint.HtmlRoutes.routeHandoffEnvVar} locks '{handoff.lockedDestination}', not '{canonicalDest}'"
        if mayEmitMulti && handoff.emittedMultiHtml then
          VersoBlueprint.HtmlRoutes.writeRouteHandoff handoffPath { handoff with emittedMultiHtml := false }
        let (code, multiEmitted) ← runEmission
        if code == 0 && multiEmitted then
          VersoBlueprint.HtmlRoutes.writeRouteHandoff handoffPath
            { handoff with emittedMultiHtml := true }
        pure code
    | none =>
        let lockDir ← VersoBlueprint.HtmlRoutes.defaultBuildLockDir
        VersoBlueprint.HtmlRoutes.withBuildOutputLock lockDir canonicalDest do
          let (code, multiEmitted) ← runEmission
          if code == 0 && multiEmitted then
            let previousRoutes ← VersoBlueprint.HtmlRoutes.loadCommittedOwnedHtmlRoutes canonicalDest
            let pruned ← VersoBlueprint.HtmlRoutes.commitRetiredAndOwnedHtmlRoutes
              canonicalDest (canonicalDest / "html-multi") previousRoutes
            if cfg.verbose && !pruned.isEmpty then
              IO.eprintln s!"Pruned {pruned.size} retired generated HTML route(s): {String.intercalate ", " pruned.toList}"
          pure code

/-- Generate a document using semantic data captured after all generator imports. -/
def blueprintMain (text : Part Manual)
    (extensionImpls : ExtensionImpls := by exact extension_impls%)
    (options : List String)
    (config : RenderConfig := {})
    (extraSteps : List BlueprintExtraStep := [])
    (pdfOptions : PdfOptions := {})
    (model : RenderModel := by exact blueprint_render_model%) : IO UInt32 :=
  blueprintMainCore text (model.withExtensions extensionImpls) options config extraSteps pdfOptions
    (projectPreludeChunks := model.projectTexPreludeChunks)

def blueprintMainWithPreviewData
    (text : Part Manual)
    (options : List String)
    (extensionImpls : ExtensionImpls)
    (config : RenderConfig := {})
    (extraSteps : List BlueprintExtraStep := [])
    (model : RenderModel := by exact blueprint_render_model%)
    (rosettaSourceDirs : Array System.FilePath := #[])
    (rosettaPackageSrcDirs : Array (String × System.FilePath) := #[]) : IO UInt32 := do
  let config := withBlueprintAssets config
  if options.contains helpFlag then
    IO.println helpText
    return 0
  if options.contains dumpSchemaFlag then
    let (dumped?, _) ← handleDumpSchemaFlag options
    return dumped?.getD 0
  let (rosettaOptions, options) ←
    match parseRosettaReplayOptions options with
    | .ok parsed => pure parsed
    | .error err =>
        IO.eprintln err
        return 2
  let (text, model) ← match rosettaOptions.bundle? with
    | none => pure (text, model)
    | some path => do
      -- A resumed traversal already contains the document selected at save time.
      let resumes : EmitHtml → Bool
        | .resumeFrom _ => true
        | _ => false
      if resumes config.emitHtmlSingle || resumes config.emitHtmlMulti ||
          options.contains "--resume-html-single" || options.contains "--resume-html-multi" then
        IO.eprintln s!"{rosettaBundleFlag} requires a fresh HTML traversal"
        return 2
      try
        let explicitDirs :=
          if !rosettaOptions.sourceDirs.isEmpty then rosettaOptions.sourceDirs else rosettaSourceDirs
        let hasCliPkgScope := !rosettaOptions.packageSrcDirs.isEmpty || !rosettaOptions.packageTargets.isEmpty
        let packageSrcDirs :=
          if hasCliPkgScope then rosettaOptions.packageSrcDirs else rosettaPackageSrcDirs
        let packageTargets := rosettaOptions.packageTargets
        let srcDirs ← Informal.RosettaReplay.defaultReplaySourceDirs explicitDirs
        let bundle ← IO.ofExcept (← Informal.RosettaReplay.loadRosettaBundle path)
        let resolveSource ← IO.ofExcept (← (Informal.RosettaReplay.resolveBlueprintModuleSources srcDirs text
          (packageSrcDirs := packageSrcDirs) (packageTargets := packageTargets) (model? := some model)).run)
        IO.ofExcept (Informal.RosettaReplay.enrichBlueprintWithRosetta resolveSource bundle text model)
      catch error =>
        IO.eprintln s!"Rosetta bundle {path}: {error}"
        return 1
  let extensionImpls := model.withExtensions extensionImpls
  let (dumped?, options, externalMarkupConfig) ← handleCliFlags text options extensionImpls config
  if let some code := dumped? then
    return code
  let (pdfOptions, options) ←
    match parsePdfOptions options with
    | .ok parsed => pure parsed
    | .error err =>
        IO.eprintln err
        return 2
  blueprintMainCore text (extensionImpls := extensionImpls) (options := options) (config := config)
    (extraSteps := extraSteps) (pdfOptions := pdfOptions)
    (previewConfig? := some externalMarkupConfig) (projectPreludeChunks := model.projectTexPreludeChunks)

end Informal.PreviewManifest
