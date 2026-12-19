/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import VersoBlueprint.Informal.RealizationDisplay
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
import VersoBlueprint.PreviewBody
import VersoBlueprint.GraphApi
import VersoBlueprint.Commands.Graph
import VersoBlueprint.Git
import VersoBlueprint.Html
import VersoBlueprint.HtmlDocument
import VersoBlueprint.OutputTransaction
import VersoBlueprint.OutputTransaction.Handoff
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

private def previewRuntimeChunksModuleMjs : String := include_str "Commands/preview-runtime-chunks.mjs"

private def manifestResolverModuleMjs : String := include_str "Commands/manifest-resolver.mjs"

private def previewRuntimeModules : Array (String × String) := #[
  (previewRuntimeBaseModuleFilename, previewRuntimeBaseModuleMjs),
  (previewRuntimeDataModuleFilename, previewRuntimeDataModuleMjs),
  (previewRuntimeRenderModuleFilename, previewRuntimeRenderModuleMjs),
  (previewRuntimeSourceMetadataModuleFilename, previewRuntimeSourceMetadataModuleMjs),
  (previewRuntimeHydrationModuleFilename, previewRuntimeHydrationModuleMjs),
  (previewRuntimeApiModuleFilename, previewRuntimeApiModuleMjs),
  ("preview-runtime-chunks.mjs", previewRuntimeChunksModuleMjs),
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

/-- A node's display information, independent of a rendered preview resource. A
manifest entry extends it; a node without a resource keeps it alone. -/
structure NodeOccurrenceMetadata extends Informal.BlockMetadata where
  /-- Authored/display label text, preserving string-authored punctuation without pretty-name quoting. -/
  authoredLabel : String := labelString label
  /-- Kind (definition, proposition, lemma, theorem, corollary). -/
  kind : Option Informal.Data.NodeKind := none
  /-- Resolved display title for this node. -/
  title : String
  /-- Canonical link target for the rendered informal node. -/
  href : Option String := none
  /-- Resolved display title for the parent/group, if any. -/
  parentTitle : Option String := none
  /-- Informal nodes used by this node, with facet-bound dependency facts and preview keys. -/
  uses : Array RelatedEntry := #[]
  /-- Informal statement nodes that depend on this node, with dependency axes and preview keys. -/
  usedBy : Array RelatedEntry := #[]
deriving Inhabited, Repr, ToJson, FromJson

/--
Semantic preview entry consumed by generated renderers and custom tools.

This is the authoritative home for portable Blueprint facts: labels, facets,
titles, hrefs, relations, code associations, ownership, tags, and other
metadata. Do not add rendered HTML bodies here; put reusable presentation in
`HtmlCache.Entry` and join it to this semantic entry by `key` at render time.
-/
structure Entry extends NodeOccurrenceMetadata where
  /-- Composite manifest lookup key for this target family. -/
  key : String
  /-- Manifest target family. -/
  targetKind : EntryKind
  /-- Which preview variant this entry contains; non-block entries use `statement`. -/
  facet : PreviewCache.Facet
  /--
  Structured heading caption for renderers that need to lay out the title. A
  proof's caption and label name its statement, as in "Proof of Theorem 1".
  -/
  displayCaption : Option String := none
  /-- Structured heading label or number for renderers that need to lay out the title. -/
  displayLabel : Option String := none
  /-- Source location lookup result for this manifest entry. -/
  sourceLocation : Informal.Data.SourceLocationResult :=
    Informal.Data.SourceLocationResult.unavailable "source location unavailable for this manifest entry"
  /-- Manifest/cache-backed preview keys for Lean code previews associated with this entry. -/
  leanCodePreviewKeys : Array String := #[]
  /-- This facet has no body of its own. Its ordered Lean panels supply the preview. -/
  codeOnlyPreview : Bool := false
  /-- This preview body was rendered from external source markup rather than native Verso prose. -/
  sourceBackedPreview : Bool := false
  /-- The default standalone preview selected after all resource bodies are rendered. -/
  defaultPreview : Bool := false
  /-- Canonical Lean code data associated with this informal node, if any. -/
  codeData : Option Informal.BlockCodeData := none
  /-- Ordered declaration occurrences. External declaration entries have one row.
  Code-only groups use these rows only when every member is external. Other
  previews, including mixed groups, have no rows. -/
  declPopupItems : Array VersoBlueprint.DeclSnippet.DeclPopupItem := #[]
  /-- Locator of this entry's typed prose body under `-verso-data/bodies/`, when it has
  prose that the browser renders faithfully (`PreviewBody.resolveBlocks`). Inline main and
  child popups prefer declaration rows, then this body, then the rendered fragment. -/
  typedBody : Option VersoBlueprint.ChunkLocator := none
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
    (completion : Option Realizations.Assessment.Completion.Counts := none) : Informal.BlockData := {
  completion
  assessment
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

/-- One included label and its independently captured assessment. A resource
supplies its display metadata when present; an occurrence without a resource
retains its own metadata and has no preview key. -/
structure NodeRow where
  label : Name
  primaryKey : Option String := none
  bodyless : Option NodeOccurrenceMetadata := none
  assessment : Option Validation.NodeAssessment
  completion : Option Realizations.Assessment.Completion.Counts := none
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
  /-- Unique document bodies for selections on the included realization rows. -/
  realizationDocuments : Array RealizationDocuments.Payload := #[]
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

  Typed prose and code-only groups have a cache record only for `codeOverrides?`.
  -/
  html? : Option String := none
  /-- Only panels whose presentation differs from the shared declaration.
  The facet owns these fragments, each paired with its canonical code key. -/
  codeOverrides? : Option (Array (String × String)) := none
deriving Inhabited, Repr, ToJson

/-- An omitted override list shares every canonical fragment. When present it
must be an array of unique, nonblank key/HTML pairs, as in the browser. -/
instance : FromJson Entry where
  fromJson? json := do
    let key ← json.getObjValAs? String "key"
    let html? ← match json.getObjVal? "html" with
      | .ok html => some <$> fromJson? html
      | .error _ => pure none
    let .ok raw := json.getObjVal? "codeOverrides" | return { key, html? }
    let overrides ← (fromJson? (α := Array (String × String)) raw).mapError fun _ =>
      s!"HTML cache entry '{key}': expected codeOverrides to be an array of string pairs"
    let mut seen : Std.HashSet String := {}
    for (codeKey, body) in overrides, i in [:overrides.size] do
      if PreviewResources.textIsBlank codeKey || PreviewResources.textIsBlank body then
        throw s!"HTML cache entry '{key}': blank key or body in codeOverrides[{i}]"
      if seen.contains codeKey then
        throw s!"HTML cache entry '{key}': duplicate key '{codeKey}' in codeOverrides[{i}]"
      seen := seen.insert codeKey
    return { key, html?, codeOverrides? := some overrides }

/-- Whether this record has a nonblank rendered body, as the browser decoder requires of
every present `html`. -/
def Entry.hasBody (entry : Entry) : Bool :=
  entry.html?.any (!PreviewResources.textIsBlank ·)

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
  (index.findEntry? key).bind (·.html?)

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
  /-- Prepared for HTML emission only. Graph blocks own their rendered payloads. -/
  graphs : Array Informal.Graph.GraphData := #[]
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
  /-- Typed prose bodies referenced by `Entry.typedBody`, written under `-verso-data/bodies/`. -/
  bodyChunks : Array PreviewBody.PackedChunk := #[]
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

structure Index where
  entriesByKey : Std.HashMap String Entry := {}
  nodesByLabel : Std.HashMap Name NodeRow := {}
  groupsByLabel : Std.HashMap Name GroupRelation := {}
  sourceDocuments : Array Informal.Source.Document := #[]
deriving Inhabited

def Index.ofFile (file : File) : Index := {
  sourceDocuments := file.sourceDocuments
  entriesByKey := file.previews.foldl (fun entries entry => entries.insert entry.key entry) {}
  nodesByLabel := file.nodes.foldl (fun nodes row => nodes.insert row.label row) {}
  groupsByLabel := file.groups.foldl (fun groups group => groups.insert group.label group) {}
}

def File.index (file : File) : Index :=
  Index.ofFile file

def Index.findEntry? (index : Index) (key : String) : Option Entry :=
  index.entriesByKey.get? key

/-- Resolve a node by canonical serialized Lean `Name` (rejecting non-canonical
over-quoting) or by the literal simple-name public spelling (`Label.publicString`). -/
private def lookupNode? {α : Type} (find? : Name → Option α) (label : String) : Option α :=
  let parsed := label.toName
  let literal := Name.mkSimple label
  if parsed == literal || parsed.isAnonymous || parsed.toString != label then
    find? literal
  else
    find? parsed <|> find? literal

def Index.findNodeRow? (index : Index) (label : String) : Option NodeRow :=
  lookupNode? index.nodesByLabel.get? label

def File.findEntry? (file : File) (key : String) : Option Entry :=
  file.index.findEntry? key

def Index.findGroup? (index : Index) (label : Name) : Option GroupRelation :=
  index.groupsByLabel.get? label

private def primaryEntryWith?
    (findEntry? : String → Option Entry) (row : NodeRow) : Option Entry :=
  (row.primaryKey.bind findEntry?).filter (·.label == row.label)

def Index.primaryEntry? (index : Index) (row : NodeRow) : Option Entry :=
  primaryEntryWith? index.findEntry? row

def Index.nodeMetadata? (index : Index) (row : NodeRow) : Option NodeOccurrenceMetadata :=
  (index.primaryEntry? row).map Entry.toNodeOccurrenceMetadata <|> row.bodyless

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
groups, and default-visible `frontier.uses` edges. Edges follow the live
`AuthoredUse.graphRef?` rule over the authored target.

This projection is independent of rendered `{blueprint_graph}` blocks, so
consumers such as the editor Infoview widget and CLI tooling can reconstruct
the full project graph even when a Blueprint has zero or multiple graph blocks.
-/
def File.toGraphModel (file : File) : Informal.Graph.GraphModel := Id.run do
  let index := file.index
  let stageMap := file.frontier.actionableStageMap
  let defaultEntries : Std.HashMap Name Entry := file.previews.foldl (init := {}) fun acc entry =>
    if entry.defaultPreview && !acc.contains entry.label then acc.insert entry.label entry else acc
  let mut stmtUses : Std.HashMap Name (List Informal.Data.UseRef) := {}
  let mut proofUses : Std.HashMap Name (List Informal.Data.UseRef) := {}
  let mut unknownTargets : Array Name := #[]
  let mut unknownSeen : NameSet := {}
  for edge in file.frontier.uses do
    if !edge.defaultVisible || !index.nodesByLabel.contains edge.source.node then
      continue
    let use : Realizations.AuthoredUse :=
      { source := edge.source, target := edge.authoredSelector, origin := edge.origin, intent := edge.intent }
    let some (axis, useRef) := use.graphRef? | continue
    -- A target absent from the catalog is unknown only when the registry lacks it too;
    -- a captured but unrendered node keeps its reference without a placeholder.
    let target := useRef.label
    if !index.nodesByLabel.contains target && !unknownSeen.contains target &&
        edge.resolutionOutcome.diagnostic.any (·.code == Realizations.DiagnosticCode.missingNode) then
      unknownTargets := unknownTargets.push target
      unknownSeen := unknownSeen.insert target
    if axis == `statement then
      stmtUses := stmtUses.alter edge.source.node (fun uses => some (useRef :: uses.getD []))
    else if axis == `proof then
      proofUses := proofUses.alter edge.source.node (fun uses => some (useRef :: uses.getD []))
  let nodes := file.nodes.map fun row =>
    let default? := defaultEntries[row.label]?
    let nodeMeta? := index.nodeMetadata? row
    let rawTitle := ((nodeMeta?.map (·.title)).getD "").trimAscii.toString
    let title := if rawTitle.isEmpty then labelString row.label else rawTitle
    Informal.Graph.NodeData.ofMetadata row.label title
      (displayLabel := labelString row.label)
      (kind := nodeMeta?.bind (·.kind))
      (parent := nodeMeta?.bind (·.parent))
      (href := (default?.bind (·.href)) <|> nodeMeta?.bind (·.href))
      (previewKey := default?.bind (PreviewKey.ofString? ·.key))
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
Indexes over the generated preview data used to decide whether a serialized
preview reference can render.
-/
structure PreviewArtifactIndex where
  private mk ::
  /-- Keys that resolve: a typed or nonblank rendered body, or a code-only
  preview whose Lean code panels all have one. -/
  previewKeys : Std.HashSet String := {}
  defaultKeys : Lean.NameMap PreviewKey := {}
  defaultKeyValues : Std.HashSet String := {}

private def defaultKeyValueSet (defaultKeys : Lean.NameMap PreviewKey) : Std.HashSet String :=
  defaultKeys.foldl (fun (keys : Std.HashSet String) _ key => keys.insert key.value) {}

/-- Whether this manifest entry represents a source-backed external-markup node. -/
def Entry.isExternalMarkup (entry : Entry) : Bool :=
  match entry.targetKind with
  | .externalMarkup => true
  | _ => false

/-- Whether this manifest entry is a Lean code preview, the only valid target of
`Entry.leanCodePreviewKeys`. -/
def Entry.isLeanCodePreview (entry : Entry) : Bool :=
  entry.targetKind == .leanDecl || entry.targetKind == .inlineLeanCode

/-- Index `manifest` given the keys that have a body. Generation passes its own default
selection as `defaultKeysOverride?`, which `File.finalizePreviewReferences` then requires to
resolve. Without it, the index serves the defaults the manifest advertises that resolve. -/
def PreviewArtifactIndex.ofKeys
    (manifest : File) (bodyKeys : Array String)
    (defaultKeysOverride? : Option (Lean.NameMap PreviewKey) := none) :
    PreviewArtifactIndex := Id.run do
  let codePreviewKeys := manifest.previews.foldl
    (fun (keys : Std.HashSet String) entry =>
      if entry.isLeanCodePreview then keys.insert entry.key
      else keys) {}
  let bodyKeys := bodyKeys.foldl (fun (keys : Std.HashSet String) key => keys.insert key) {}
  let hasCodePair (key : String) := codePreviewKeys.contains key && bodyKeys.contains key
  let mut previewKeys : Std.HashSet String := {}
  let mut defaultKeys : Lean.NameMap PreviewKey := {}
  for entry in manifest.previews do
    if entry.codeOnlyPreview then
      if entry.leanCodePreviewKeys.isEmpty ||
          !entry.leanCodePreviewKeys.all (fun k => k != entry.key && hasCodePair k) then continue
    else unless bodyKeys.contains entry.key do continue
    previewKeys := previewKeys.insert entry.key
    if defaultKeysOverride?.isNone && entry.defaultPreview then
      if let some key := PreviewKey.ofString? entry.key then
        defaultKeys := defaultKeys.insert entry.label key
  let finalDefaultKeys := defaultKeysOverride?.getD defaultKeys
  return { previewKeys, defaultKeys := finalDefaultKeys, defaultKeyValues := defaultKeyValueSet finalDefaultKeys }

/-- A preview's body is its typed prose or its rendered fragment. -/
def PreviewArtifactIndex.ofArtifacts
    (manifest : File) (htmlCache : HtmlCache.File) : PreviewArtifactIndex :=
  PreviewArtifactIndex.ofKeys manifest <|
    (htmlCache.entries.filter (·.hasBody) |>.map (·.key)) ++
      (manifest.previews.filter (·.typedBody.isSome) |>.map (·.key))

/-- Index the retained output pair once for page-rendering consumers. -/
def PreviewArtifactIndex.ofFiles (files : Files) : PreviewArtifactIndex :=
  PreviewArtifactIndex.ofArtifacts files.manifest files.htmlCache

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

def PreviewArtifactIndex.isDefaultKey
    (index : PreviewArtifactIndex) (key : PreviewKey) : Bool :=
  index.defaultKeyValues.contains key.value

/-- Install the standard page consumers of this output's prepared resources.
The same availability index feeds relations and authored references; graph pages
reuse the already-finalized graph objects. Resource-body construction defers
these same presentation decisions until the completed resource set is available. -/
def Files.withPageExtensions (files : Files) (impls : ExtensionImpls)
    (groupTables? : Option Informal.RelatedPanel.GroupTableSession := none) : ExtensionImpls :=
  let index := PreviewArtifactIndex.ofFiles files
  let available := fun key : PreviewKey => index.resolves key.value
  let renderPreview := PreviewResources.immediate available index.isDefaultKey
  Informal.Commands.withPreparedGraphs impls files.graphs
    |> (Informal.Commands.withSummaryPreviewRendering · renderPreview (some index.defaultKey?))
    |> (Inline.withPreviewRendering · renderPreview)
    |> (Block.withPreviewRendering · renderPreview groupTables?)

/-- Why `key` does not resolve, for a generation error. -/
private def Index.unavailableReason (manifest : Index) (key : String) : String :=
  match manifest.findEntry? key with
  | none => s!"{key} has no manifest entry"
  | some entry =>
    if entry.codeOnlyPreview then s!"{key} is a code-only preview without its Lean code"
    else s!"{key} has no body"

/-- The preview that a reference to another node opens. It is the node's default
preview when that resolves, or the key the reference carries when that resolves.
Three targets have none by design: a label outside the site, a node recorded
without a body (`NodeRow.bodyless`), and a node whose primary entry is
semantic-only external markup (generated with `ExternalMarkupRender.Mode.none`).
Any other target must resolve, so a lost preview fails generation here instead
of silently becoming a reference without a popup. -/
private def RelatedEntry.finalizePreviewReferences
    (index : PreviewArtifactIndex) (manifest : Index) (context : String)
    (entry : RelatedEntry) : Except String RelatedEntry := do
  if let some key := index.defaultKey? entry.label then
    return { entry with previewKey := some key }
  if let some key := entry.previewKey.filter (index.resolves ·.value) then
    return { entry with previewKey := some key }
  let some row := manifest.nodesByLabel[entry.label]? | return { entry with previewKey := none }
  if row.bodyless.isSome then return { entry with previewKey := none }
  if let some primary := (manifest.primaryEntry? row).filter (·.isExternalMarkup) then
    return { entry with previewKey := if index.resolves primary.key then PreviewKey.ofString? primary.key else none }
  let reason := match entry.previewKey with
    | some key => manifest.unavailableReason key.value
    | none => "it has no default preview"
  throw s!"{context} refers to {entry.label}, but {reason}"

private def RelatedEntry.finalizeAll
    (index : PreviewArtifactIndex) (manifest : Index) (context : String)
    (entries : Array RelatedEntry) : Except String (Array RelatedEntry) :=
  entries.mapM (RelatedEntry.finalizePreviewReferences index manifest context)

private def Entry.finalizePreviewReferences
    (index : PreviewArtifactIndex) (manifest : Index) (entry : Entry) :
    Except String Entry := do
  for key in entry.leanCodePreviewKeys do
    unless index.resolves key do
      throw s!"preview {entry.key} refers to Lean code preview {key}, but {manifest.unavailableReason key}"
    unless (manifest.findEntry? key).any (·.isLeanCodePreview) do
      throw s!"preview {entry.key} lists {key} as Lean code, but it is not a Lean code preview"
  return {
    entry with
      defaultPreview := (index.defaultKey? entry.label).any (·.value == entry.key)
      uses := ← RelatedEntry.finalizeAll index manifest s!"preview {entry.key}" entry.uses
      usedBy := ← RelatedEntry.finalizeAll index manifest s!"preview {entry.key}" entry.usedBy
  }

/-- Resolve every preview reference against the artifacts that will be written.
A node's default preview, which its graph node, links and relations open, must
resolve, and so must every reference whose target should have a preview. -/
def File.finalizePreviewReferences
    (file : File) (index : PreviewArtifactIndex) : Except String File := do
  let manifest := file.index
  for (label, key) in index.defaultKeys do
    unless index.resolves key.value do
      throw s!"the default preview of {label} does not resolve: {manifest.unavailableReason key.value}"
  let rows ← file.nodes.mapM fun row => do
    let some node := row.bodyless | return row
    let context := s!"node {row.label}"
    return { row with bodyless := some { node with
      uses := ← RelatedEntry.finalizeAll index manifest context node.uses
      usedBy := ← RelatedEntry.finalizeAll index manifest context node.usedBy } }
  let groups ← file.groups.mapM fun group => do
    return { group with entries :=
      ← RelatedEntry.finalizeAll index manifest s!"group {group.label}" group.entries }
  return {
    file with
      nodes := rows
      previews := ← file.previews.mapM (Entry.finalizePreviewReferences index manifest)
      groups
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

/-- One primary metadata resource per included semantic label. -/
def File.nodeEntries (file : File) : Array Entry :=
  let index := file.index
  file.nodes.filterMap index.primaryEntry?

def File.findNodeRow? (file : File) (label : String) : Option NodeRow :=
  lookupNode? (fun target => file.nodes.find? (·.label == target)) label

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
def File.findPrimaryQueryableEntry? (file : File) (label : String) : Option Entry :=
  (file.findNodeRow? label).bind (primaryEntryWith? fun key => file.previews.find? (·.key == key))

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

/-- Build a reusable projection once when querying multiple nodes. -/
def File.realizationIndex (file : File) : RealizationDisplay.Index :=
  RealizationDisplay.Index.ofRecords file.frontier.toRecords

/-- Off-site endpoints still participate in relations and slug allocation.
Their document selections and bodies are outside this site's publication. -/
private def restrictDocuments (data : Frontier.Snapshot) (nodes : Array NodeRow) : Frontier.Snapshot :=
  let included := nodes.foldl (init := ({} : NameSet)) fun seen row => seen.insert row.label
  { data with realizations := data.realizations.map fun row =>
      if included.contains row.key.node then row else
        { row with documents := #[], externalFormat? := row.documents[0]?.map (·.format) } }

/-- Resolve selected bytes locally on a loaded site, including a relocated copy. -/
def File.realizationDocumentIndex (file : File) : RealizationDocuments.Index :=
  RealizationDocuments.index file.realizationDocuments

/-- Check catalog identity, preview selection, native actions and completion counts. -/
private def File.validateNodes (file : File) : Except String Unit := do
  let index := file.index
  unless index.nodesByLabel.size == file.nodes.size do
    throw "missing or duplicate Blueprint node rows"
  -- SiteNode.row chooses the primary resource. Check the persisted links in
  -- both directions without ranking the available facets again.
  for entry in file.previews do
    if entry.isBlueprintNodeTarget && !((index.nodesByLabel.get? entry.label).any (·.primaryKey.isSome)) then
      throw s!"missing primary resource for Blueprint node {entry.label}"
  let unfinished ← Realizations.Assessment.Completion.validateOutstanding file.frontier file.completion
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
  for row in file.nodes do
    if let some counts := row.completion then
      unless counts.accountsFor (unfinished.getD row.label 0) do
        throw s!"node completion disagrees with outstanding requests for {row.label}"
    match row.primaryKey, row.bodyless with
    | some _, none =>
      unless (index.primaryEntry? row).any (·.isBlueprintNodeTarget) do
        throw s!"incorrect primary resource for Blueprint node {row.label}"
    | none, some data =>
      unless data.label == row.label && data.authoredLabel == labelString row.label do
        throw s!"incorrect bodyless metadata for Blueprint node {row.label}"
    | _, _ => throw s!"expected either a primary resource or bodyless metadata for Blueprint node {row.label}"
    if let some assessment := row.assessment then
      if assessment.axiomLike && !assessment.hasNative then
        throw s!"prose-only node {row.label} cannot set axiomLike"
      let stage := stageMap.get? row.label
      let (statement, proof) := Graph.statusesForAssessment assessment stage
      if let some error := Graph.statusCoherenceError? statement proof stage then
        throw s!"incoherent status for Blueprint node {row.label}: {error}"

def readFile (path : System.FilePath) : IO File := do
  let json ← readJsonFile path "Blueprint manifest"
  let result : Except String File := do
    checkManifestInternalSchema json
    discard <| json.getObjVal? "nodes"
    let file : File ← fromJson? json
    file.validateNodes
    RealizationDocuments.validate file.realizationDocuments file.frontier.documentDigests
    return file
  match result with
  | .ok file => return file
  | .error err => throw <| IO.userError s!"could not decode Blueprint manifest {path}: {err}"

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
    if name == ``VersoBlueprint.ChunkLocator then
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

/-- The component array used by policy review names in `RequirementKey`. -/
private def reviewNameSchema : Json :=
  let numeral := requiredObjectSchema #[("num", Json.mkObj
    [("type", Json.str "string"), ("pattern", Json.str "^(0|[1-9][0-9]*)$")])]
  let component := Json.mkObj [("oneOf", Json.arr #[Json.mkObj [("type", Json.str "string")], numeral])]
  Json.mkObj [("type", Json.str "array"), ("items", component)]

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
            let payloadSchema ← if #[``Informal.Frontier.Action, ``Informal.Frontier.RelationSpec,
                ``Realizations.AuthoredTarget,
                ``Realizations.Subject, ``Realizations.TranslationKey, ``Realizations.RequirementKey].contains name then do
              let variants ← info.ctors.toArray.mapM fun ctorName => do
                let ctor ← getConstInfoCtor ctorName
                let fields ← Meta.forallTelescopeReducing ctor.type fun binders _ =>
                  binders.mapM fun binder => do
                    let decl ← binder.fvarId!.getDecl
                    pure (decl.userName.getString!, decl.type)
                let properties ← fields.mapM fun (key, ty) => do
                  if ctorName == ``Realizations.RequirementKey.policyReview && ty.isConstOf ``Name then
                    return (key, reviewNameSchema)
                  return (key, ← schemaForType ty)
                let payload := requiredObjectSchema properties
                if ctorName == ``Realizations.RequirementKey.named then return payload
                return requiredObjectSchema #[(ctorName.getString!, payload)]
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

/-- The text before and after the first occurrence of `sep`. -/
private def splitAtFirst? (text sep : String) : Option (String × String) := do
  let pos ← text.find? sep
  return ((text.sliceTo pos).copy, ((text.sliceFrom pos).dropPrefix sep).copy)

/-- Replace one inline script hash in a rendered content security policy, keeping the hashes
sorted as `ContentSecurityPolicy.Policy.render` emits them. A page without a policy is
returned unchanged. -/
private def replacePolicyScriptHash (html oldScript newScript : String) : Except String String := do
  let openPolicy := "<meta http-equiv=\"Content-Security-Policy\" content=\""
  let some (beforePolicy, policyAndRest) := splitAtFirst? html openPolicy | return html
  let some (policy, afterPolicy) := splitAtFirst? policyAndRest "\"" |
    throw "unterminated content security policy"
  let some (scriptSources, otherDirectives) := splitAtFirst? policy ";" |
    throw "content security policy without a script-src directive"
  let oldHash := Verso.Output.Html.ContentSecurityPolicy.scriptHash oldScript
  let newHash := Verso.Output.Html.ContentSecurityPolicy.scriptHash newScript
  let sources := scriptSources.splitOn " "
  unless sources.contains oldHash do
    throw "the content security policy does not authorize the find script"
  let isHash (source : String) := source.startsWith "'sha256-"
  let hashes := ((sources.filter isHash).erase oldHash |>.insert newHash).toArray.qsort (· < ·)
  let policy := " ".intercalate (sources.filter (!isHash ·) ++ hashes.toList) ++ ";" ++ otherDirectives
  return beforePolicy ++ openPolicy ++ policy ++ "\"" ++ afterPolicy

/-- Replace the xref payload of Verso's find script, `window.xref = <json>;` followed by
`find.js`, and that script's hash in the page's content security policy. -/
private def replaceFindPageXref (html xrefJson : String) : Except String String := do
  let marker := "window.xref = "
  let findJs := Verso.Genre.Manual.find.js
  let some (before, afterMarker) := splitAtFirst? html marker |
    throw "could not find the embedded xref payload"
  let some (oldPayload, after) := splitAtFirst? afterMarker findJs |
    throw "could not find the find script after the xref payload"
  let oldScript := marker ++ oldPayload ++ findJs
  let newScript := marker ++ xrefJson ++ ";\n" ++ findJs
  replacePolicyScriptHash (before ++ newScript ++ after) oldScript newScript

def emitPublicXref (mode : Mode) (logError : String → IO Unit) (cfg : Verso.Genre.Manual.Config)
    (state : TraverseState) : IO Unit := do
  let outDir := outDirForMode cfg mode
  let json := (buildPublicXrefJson state).compress
  IO.FS.writeFile (outDir / "xref.json") json
  let findIndex := outDir / "find" / "index.html"
  if ← findIndex.pathExists then
    match replaceFindPageXref (← IO.FS.readFile findIndex) json with
    | .ok html => IO.FS.writeFile findIndex html
    | .error err => logError s!"Blueprint xref filter: {err} in {findIndex}"

private def externalMarkupArray (state : TraverseState) (label : Name) :
    Array Informal.Data.ExternalMarkup :=
  (Informal.TraversalIndex.ExternalMarkup.data? state label).map (·.markup.toArray) |>.getD #[]

private def blockParentTitle? (state : TraverseState) (blockData : Informal.BlockData) : Option String :=
  blockData.parent.map fun parent => (Informal.TraversalIndex.Groups.header state parent).1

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
  let (title, declared) := Informal.TraversalIndex.Groups.header state parent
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
  /-- The rendered body. Prose with a typed body has none. -/
  html : Option Output.Html
  /-- Prose blocks with a typed body, resolved after availability is known. -/
  proseBlocks : Array PreviewSource.ManualBlock := #[]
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
    label := data.label, assessment := data.assessment, completion := data.completion
    primaryKey := primary.map (·.1.key), bodyless }

/-- Among available facets prefer prose, then code alone, then a source witness.
Statement comes first on ties, independently of how the body is delivered. -/
private def SiteNode.defaultKey? (node : SiteNode) : Option PreviewKey := do
  let available := node.entries.filterMap fun (entry, resource) => resource.map fun _ => entry
  let selected ← available.find? (fun e => !e.codeOnlyPreview && !e.sourceBackedPreview) <|>
    available.find? (·.codeOnlyPreview) <|> available[0]?
  PreviewKey.ofString? selected.key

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
      let (title, declared) := Informal.TraversalIndex.Groups.header state parent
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
  -- `buildLeanCodeEntries` owns every stored panel: it reports invalid ones and
  -- omits blank ones by design. A required key with no stored panel at all would
  -- otherwise vanish here, so report it through the same resolver.
  let mut panels := #[]
  for key in RenderingResolution.codePreviewKeys state facet do
    if let some panel := codeEntries.get? key then
      panels := panels.push panel
    else if (TraversalIndex.LeanCodePreviews.object? state key).isNone then
      if let .error error := RenderingResolution.codePanelByKey state key then
        logError s!"Blueprint manifest: preview {PreviewCache.key preview.label preview.facet}: {error}"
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
    -- Prose the browser renders from a typed body is never rendered to HTML.
    let mut typed := false
    let mut prose? := none
    if preview.hasRenderedBody then
      if PreviewBody.isTyped state preview.blocks then
        typed := !PreviewBody.isBlank preview.blocks
      else
        let rendered ← Informal.renderManualBlocksHtmlWithStateAndHovers preview.blocks impls state
          (logError := logError) (hoverState := hovers)
        hovers := rendered.hoverState
        unless PreviewResources.htmlIsBlank rendered.html do prose? := some rendered.html
    let hasProse := typed || prose?.isSome
    let witness? := do
      guard (!hasProse && preview.facet == .statement)
      (ExternalMarkupRender.previewBody? markupConfig markup).filter (!PreviewResources.htmlIsBlank ·)
    if hasProse || witness?.isSome || !code.isEmpty then
      let entry := { entry with
        sourceBackedPreview := witness?.isSome
        codeOnlyPreview := !hasProse && witness?.isNone }
      let (declPopupItems, codeOverrides, next) := renderFacetCode state entry panels hasProse hovers
      return (some ({ entry with declPopupItems }, some {
        key := entry.key, html := prose? <|> witness?,
        proseBlocks := if typed then preview.blocks else #[], codeOverrides }), next)
  if preview.facet == .proof || markup.isEmpty then return (none, hovers)
  let entry := { entry with
    key := externalMarkupEntryKey preview.label, targetKind := .externalMarkup,
    sourceBackedPreview := true }
  let resource := do
    let selected ← ExternalMarkupRender.selected? markupConfig markup
    let html ← renderExternalMarkupEntryHtml markupConfig entry.blockData entry.heading selected markup entry.sources
      (TraversalIndex.SourceDocuments.forRefs state entry.sources)
    guard (!PreviewResources.textIsBlank html)
    return { key := entry.key, html := some (.raw html) : RenderedResource }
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
        htmlEntries := htmlEntries.push { key := manifestEntry.key, html := some rendered.html }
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
      if stored.canonicalName != citation.key then
        logError s!"Blueprint manifest: citation preview key {stored.canonicalName} disagrees with its citation {citation.key}"
        continue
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
      htmlEntries := htmlEntries.push { key := manifestEntry.key, html := some html }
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
  let overview {α : Type} [FromJson α] (name : Name) (fallback : α) : IO α := do
    if (state.getDomainObject? TraversalIndex.RenderOverviews.spec.name name.toString).isNone then
      return fallback
    IO.ofExcept (TraversalIndex.RenderOverviews.required state name)
  let nodes := siteNodes.map (SiteNode.row state)
  let frontier := restrictDocuments (← overview `frontier {}) nodes
  let used := frontier.documentDigests
  let payloads : Array RealizationDocuments.Payload ← overview `realizationDocuments #[]
  let realizationDocuments := payloads.filter (used.contains ·.digest)
  unless realizationDocuments.size == used.size do
    throw (IO.userError "Blueprint render model is missing selected realization documents")
  let manifest : File := {
    completion := ← overview `completion none
    frontier
    nodes, previews, sourceDocuments, realizationDocuments
    texPrelude := (Informal.Math.projectPrelude? state).getD ""
    groups := buildGroupRelations state siteNodes }
  let defaultKeys := siteNodes.foldl (init := ({} : Lean.NameMap PreviewKey)) fun keys node =>
    match node.defaultKey? with
    | some key => keys.insert node.canonical.label key
    | none => keys
  let bodyKeys := htmlEntries.filterMap fun resource => do
    guard (resource.html.isSome || !resource.proseBlocks.isEmpty)
    return resource.key
  let index := PreviewArtifactIndex.ofKeys manifest bodyKeys (defaultKeysOverride? := some defaultKeys)
  let graphKey? := index.defaultKey?
  let mut graphEntries := #[]
  for decoded in Informal.GraphApi.cachedEntries state (some graphKey?) do
    match decoded with
    | .error err => logError s!"Blueprint manifest: malformed graph entry {err.canonicalName}: {err.message}"
    | .ok stored => graphEntries := graphEntries.push stored.data
  let graphs := graphEntries.qsort (fun a b => a.key < b.key)
  let defaultAvailable := index.isDefaultKey
  let resolveGraph := Informal.Commands.resolveDeferredGraphs state graphs
  let resolve := fun html => PreviewResources.finish (fun key => index.resolves key.value) html defaultAvailable resolveGraph
  let serializeStart ← if verbose then IO.monoMsNow else pure 0
  -- Typed prose and code-only groups keep only their panel overrides.
  let resolvedEntries ← htmlEntries.filterMapM fun entry => do
    let serialize (key : String) (html : Output.Html) : IO String := do
      match resolve html with
      | .ok html => return html.render
      | .error error => throw (IO.userError s!"Blueprint resource {key}: {error}")
    if entry.html.isNone && entry.codeOverrides.isEmpty then return none
    let html ← entry.html.mapM (serialize entry.key)
    let codeOverrides? ← if entry.codeOverrides.isEmpty then pure none else
      some <$> entry.codeOverrides.mapM fun (key, body) => do
        return (key, ← serialize s!"{entry.key}/{key}" body)
    pure (some ({ key := entry.key, html? := html, codeOverrides? } : HtmlCache.Entry))
  -- Typed bodies select their nested previews with the same default availability as the HTML.
  let bodies ← htmlEntries.filterMapM fun entry => do
    if entry.proseBlocks.isEmpty then return none
    match PreviewBody.resolveBlocks state defaultAvailable entry.proseBlocks with
    | .ok blocks => return some (entry.key, blocks)
    | .error error => throw (IO.userError s!"Blueprint preview {entry.key}: {error}")
  let (bodyChunks, bodyLocators) := PreviewBody.pack bodies
  let manifest := { manifest with
    previews := manifest.previews.map fun (entry : Entry) => { entry with typedBody := bodyLocators[entry.key]? } }
  let hoverDocs ← hoverState.dedup.contentId.toArray.mapM fun (id, html) => do
    let html ← match resolve html with
      | .ok html => pure html
      | .error error => throw (IO.userError s!"Blueprint hover {id}: {error}")
    pure ({ id, html := html.render } : HtmlCache.HoverDoc)
  if verbose then
    let serializeFinish ← IO.monoMsNow
    let bytes := resolvedEntries.foldl (init := 0) fun n entry =>
      (entry.codeOverrides?.getD #[]).foldl (init := n + (entry.html?.map (·.utf8ByteSize)).getD 0) fun size (_, html) =>
        size + html.utf8ByteSize
    let hoverBytes := hoverDocs.foldl (fun n doc => n + doc.html.utf8ByteSize) 0
    logBuildProgress true s!"Finalized and serialized {resolvedEntries.size} preview bodies and {hoverDocs.size} hover payloads in {elapsedMsText (serializeFinish - serializeStart)}; {bytes} body bytes, {hoverBytes} hover bytes"
  let htmlCache : HtmlCache.File := {
    entries := resolvedEntries
    hoverDocs := hoverDocs.qsort (fun a b => a.id < b.id)
    texPrelude := manifest.texPrelude
  }
  let loadedChunks := Informal.TraversalIndex.ExternalDeclSnippets.loadChunks state
  let chunks := loadedChunks.foldl
    (init := ({} : Std.HashMap String Informal.DeclSnippet.EmittedDeclChunk)) fun acc c =>
      acc.insert c.chunkName c
  let mut referencedChunks : Std.HashSet String := {}
  for entry in previews do
    for item in entry.declPopupItems do
      let .snippet loc _ _ := item | continue
      unless ((chunks.get? loc.chunkName).bind (·.locate? loc)).isSome do
        throw <| IO.userError
          s!"Blueprint manifest: preview {entry.key} has a declaration popup for record {loc.recordKey} of snippet chunk {loc.chunkName} ({loc.revision}), which was not produced"
      referencedChunks := referencedChunks.insert loc.chunkName
  let declSnippetChunks := loadedChunks.filter fun c => referencedChunks.contains c.chunkName
  let manifest ← IO.ofExcept <| (manifest.finalizePreviewReferences index).mapError
    fun error => IO.userError s!"Blueprint manifest: {error}"
  pure <| Files.mk manifest graphs htmlCache declSnippetChunks bodyChunks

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

/-- Write the preview data files into a fresh site data directory: the manifest, the HTML
cache, and the declaration snippet and typed body chunks they refer to. -/
def Files.writeTo (files : Files) (dataDir : System.FilePath) : IO Unit := do
  IO.FS.createDirAll dataDir
  IO.FS.writeFile (dataDir / manifestFilename) (toJson files.manifest).compress
  IO.FS.writeFile (dataDir / htmlCacheFilename) (toJson files.htmlCache).compress
  let snippets := files.declSnippetChunks.map fun chunk => (chunk.chunkName, chunk.json)
  let bodies := files.bodyChunks.map fun chunk => (chunk.chunkName, chunk.json)
  for (store, chunks) in [(VersoBlueprint.declSnippetStore, snippets),
      (VersoBlueprint.previewBodyStore, bodies)] do
    let directory := dataDir / store.directory
    unless chunks.isEmpty do
      IO.FS.createDirAll directory
      for (name, json) in chunks do
        IO.FS.writeFile (directory / name) json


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
    s!"{files.bodyChunks.size} typed body chunks, " ++
    s!"{files.manifest.sourceDocuments.size} source documents, " ++
    s!"{files.graphs.size} graphs"
  logBuildProgress cfg.verbose s!"{modeDescription} preview data contains {countSummary}"
  let outDir := outDirForMode cfg mode
  let dataDir := outDir / "-verso-data"
  withTimedBuildProgress cfg.verbose s!"writing {modeDescription} Blueprint manifest/cache files" <|
    files.writeTo dataDir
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
    (text : Part Manual) : EmitM Unit := do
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
  let pageImpls ← match prepared.previewFiles? with
    | none => pure impls
    | some files => do
      let groupTables ← Informal.RelatedPanel.newGroupTableSession
      pure (files.withPageExtensions impls (some groupTables))
  withReader (fun _ => pageImpls) <|
    withTimedBuildProgress cfg.verbose s!"emitting {modeDescription} HTML" prepared.emit
  if prepared.previewFiles?.isSome then
    emitBlueprintPreviewData prepared
  for step in extraSteps do
    step prepared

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
    let canonicalDest ← VersoBlueprint.OutputTransaction.resolveCanonicalOutputPath cfg.destination
    let runEmission (destination publishTo : System.FilePath)
        (workspaceRoot? : Option System.FilePath := none) : IO UInt32 := do
      let cfg := { cfg with destination }
      let action : ReaderT ExtensionImpls (BuildLogT IO) Unit := do
        if cfg.emitTeX then
          withTimedBuildProgress cfg.verbose "TeX emission" <| do
            emitTeX cfg.toConfig text
            Informal.TeX.Cleanup.patchFile cfg.toConfig projectPreludeChunks

        emitBlueprintHtml extraSteps previewConfig? cfg.emitHtmlSingle .single cfg text
        emitBlueprintHtml extraSteps previewConfig? cfg.emitHtmlMulti .multi cfg text

        if let some wcFile := cfg.wordCount then
          withTimedBuildProgress cfg.verbose s!"word count emission to {wcFile}" <|
            wordCount wcFile cfg.toConfig text
        if pdfOptions.enabled then
          Informal.TeX.Pdf.compile pdfOptions cfg.toConfig publishTo workspaceRoot?
      Verso.runWithLogger (action.run extensionImpls)
    match ← VersoBlueprint.OutputTransaction.generatorHandoff? canonicalDest with
    | some handoff =>
        runEmission canonicalDest handoff.lockedDestination (some handoff.workspaceRoot)
    | none =>
        VersoBlueprint.OutputTransaction.run canonicalDest fun stage => pure (runEmission stage canonicalDest)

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
