/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoBlueprint.Informal.RealizationDisplay
public import VersoBlueprintVir.ExternalMarkup
public import VersoBlueprint.Lib.HtmlId
public import VersoBlueprintRuntime.ManifestDefaults
public import VersoBlueprintVir.Resources
public import Lean.Elab.Command
public import Std.Data.HashMap
public import Std.Data.HashSet
public import VersoManual
public import VersoManual.HighlightedCode
public import VersoBlueprint.Cite.Data
public import VersoBlueprint.Informal.Block
public import VersoBlueprint.Informal.Uses
public import VersoBlueprint.Informal.Block.Store
public import VersoBlueprint.Informal.Group
public import VersoBlueprint.Informal.LeanCodePreview
public import VersoBlueprint.Lib.PreviewSource
public import VersoBlueprint.PreviewCache
public import VersoBlueprint.PreviewManifest.Cli
public import VersoBlueprint.PreviewManifest.Data
public import VersoBlueprint.PreviewManifest.Index
public import VersoBlueprint.PreviewManifest.ExternalMarkupRender
public import VersoBlueprint.PreviewRender
public import VersoBlueprint.RenderModel.Data
public import VersoBlueprint.RenderingResolution
public import VersoBlueprint.PreviewBody
public import VersoBlueprint.Informal.RealizationDocuments.Store
public import VersoBlueprint.GraphApi
public import VersoBlueprint.Commands.Graph.Data
import VersoBlueprint.Commands.GraphvizBundle
public import VersoBlueprint.Git
public import VersoBlueprint.Html
public import VersoBlueprint.HtmlDocument
public import VersoBlueprint.OutputTransaction
public import VersoBlueprint.OutputTransaction.Handoff
public import VersoBlueprint.Process
public import VersoBlueprint.Resolve
public import VersoBlueprint.Rosetta
public import VersoBlueprint.Source.Data
public import VersoBlueprint.TeX.Cleanup
public import VersoBlueprint.TeX.Pdf
public import VersoBlueprint.TraversalIndex
public import VersoBlueprint.Stylesheet
public import VersoBlueprint.Util.SHA256

public meta import Lean
public meta import Vir.Compiler.Interface.Classify.Core
public meta import VersoBlueprint.Data
public meta import VersoBlueprint.Informal.RealizationDisplay
public meta import VersoBlueprintVir.ExternalMarkup
public meta import VersoBlueprintRuntime.CodeGroup
public meta import VersoBlueprint.Graph
public meta import VersoBlueprint.Source.Data

-- Load `.olean.server` docstrings for imported structures that contribute
-- documented fields to the generated `--dump-schema` JSON Schema.
meta import all VersoBlueprint.ConceptMetadata
meta import all VersoBlueprint.Informal.Block.Model
meta import all VersoBlueprint.Informal.RealizationDocuments
meta import all VersoBlueprint.PreviewManifest.Data
meta import all VersoBlueprint.Realizations
meta import all VersoBlueprint.Realizations.Records
meta import all VersoBlueprint.Source.Data
meta import all VersoBlueprint.SourcePayload
meta import all VersoBlueprintRuntime.Chunk

public section

namespace Informal.PreviewManifest

open _root_.Lean Elab Command Term Meta
open Verso Doc
open Verso.Genre Manual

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

private def withBlueprintContentSecurityPolicy
    (csp : Verso.Output.Html.ContentSecurityPolicy.Config) :
    Verso.Output.Html.ContentSecurityPolicy.Config :=
  { csp with allowWebAssemblyCompilation := true }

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

private def previewRuntimeBaseModuleFilename : String := "preview-runtime-base.mjs"

private def previewRuntimeDataModuleFilename : String := "preview-runtime-data.mjs"

private def previewRuntimeHydrationModuleFilename : String := "preview-runtime-hydration.mjs"

private def previewRuntimeApiModuleFilename : String := "preview-runtime-api.mjs"

private def previewRuntimeBaseModuleMjs : String := include_str "Commands/preview-runtime-base.mjs"

private def previewRuntimeDataModuleMjs : String := include_str "Commands/preview-runtime-data.mjs"

private def previewRuntimeHydrationModuleMjs : String := include_str "Commands/preview-runtime-hydration.mjs"

private def previewRuntimeApiModuleMjs : String := include_str "Commands/preview-runtime-api.mjs"

private def virClientModuleMjs : String := include_str "Commands/blueprint-vir-client.mjs"

private def reactHostModuleMjs : String := include_str "Commands/blueprint-react-host.mjs"

private def previewRuntimeModules : Array (String × String) := #[
  (previewRuntimeBaseModuleFilename, previewRuntimeBaseModuleMjs),
  (previewRuntimeDataModuleFilename, previewRuntimeDataModuleMjs),
  (previewRuntimeHydrationModuleFilename, previewRuntimeHydrationModuleMjs),
  (previewRuntimeApiModuleFilename, previewRuntimeApiModuleMjs),
  ("page-ui-vir.mjs", pageUiVirModuleMjs),
  ("blueprint-vir-client.mjs", virClientModuleMjs),
  ("blueprint-react-host.mjs", reactHostModuleMjs)
]

private def pageRuntimeModules : Array (String × String) := #[
  (pageRuntimeModuleFilename, pageRuntimeModuleMjs),
  ("Commands/graph-runtime-core.mjs", graphRuntimeCoreModuleMjs),
  ("Commands/graph.mjs", graphRuntimeModuleMjs),
  ("Commands/blueprint-graphviz-bundle.mjs", Informal.Commands.graphvizBundleMjs),
  ("Commands/blueprint-graphviz-bundle.LICENSES.txt", Informal.Commands.graphvizBundleLicensesTxt)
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
      -- Browser-only bindings must not enter the native generator's imports.
      ("manifestResolveLabel", toJson "VersoBlueprint.Manifest.resolveLabel")])]
  writeDataFile dataDir "Commands/blueprint-vir.mjs" ("export default " ++ config.compress ++ ";\n")

namespace HtmlCache

def initialHoverState : Verso.Code.Hover.State Output.Html :=
  { dedup := { ({} : Verso.Code.Hover.Dedup Output.Html) with nextId := hoverIdStart }
    idSupply := {}
    tokenHovers := {} }

def HoverDoc.toHtml (doc : HoverDoc) : Output.Html :=
  Lean.Html.raw doc.html

def File.hoverDedup (file : File) : Verso.Code.Hover.Dedup Output.Html :=
  let nextId :=
    file.hoverDocs.foldl (init := hoverIdStart) fun next doc =>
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
  /-- Prose and inline code use separate chunks under `-verso-data/bodies/`. -/
  bodyChunks : Array VersoBlueprint.PackedChunk := #[]
  /-- Realization document texts that `File.realizationDocuments` locates, written under
  `-verso-data/documents/`. -/
  documentChunks : Array VersoBlueprint.PackedChunk := #[]
deriving Repr

/--
Traversal state prepared for Blueprint HTML rendering and post-render steps.

Renderer preparation computes joins between adjacent block parts and builds
the relation indexes once per layout. Post-render steps receive this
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

/-- Index the retained output pair once for page-rendering consumers. -/
def PreviewArtifactIndex.ofFiles (files : Files) : PreviewArtifactIndex :=
  PreviewArtifactIndex.ofArtifacts files.manifest files.htmlCache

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

end Informal.PreviewManifest

end

public meta section

namespace Informal.PreviewManifest

open _root_.Lean Elab Command Term Meta

private structure SchemaState where
  fieldSources? : Option (Array (Name × String × Name)) := none
  seen : Std.HashMap Name Expr := {}
  defs : Array (String × Json) := #[]

/-- Every schema definition has one name. A second instantiation of a
polymorphic record needs its own definition before it can enter the file. -/
private def firstSchemaUse (name : Name) (ty : Expr) : StateT SchemaState MetaM Bool := do
  if let some previous := (← get).seen[name]? then
    unless ← Meta.isDefEq previous ty do
      throwError "Manifest schema name {name} has two types: {previous} and {ty}"
    return false
  modify fun st => { st with seen := st.seen.insert name ty }
  return true

private def jsonSchemaRef (name : Name) : Json :=
  Json.mkObj [("$ref", Json.str s!"#/$defs/{name}")]

/-- Project from the actual record so inherited and polymorphic fields
use the arguments selected by the stored representation. -/
private def fieldType (record : Expr) (field : Name) : MetaM Expr :=
  withLocalDeclD `row record fun row => do
    inferType (← mkProjection row field)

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
  | .simpleEnum name constructors =>
    let tags := constructors.map fun ctor => Json.str (Vir.Interface.constructorLabel name ctor)
    return Json.mkObj [("type", Json.str "string"), ("enum", Json.arr tags)]
  | .structure name _ descriptor =>
    let fields ← descriptor.fields.mapM fun field => do
      return (field.name, ← popupWireSchema field.type)
    let schema := requiredObjectSchema fields
    if name == ``VersoBlueprint.ChunkLocator then
      if ← firstSchemaUse name (mkConst name) then
        modify fun st => { st with defs := st.defs.push (name.toString, schema) }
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
      if ← firstSchemaUse name ty then
        let model ← match ← Vir.Interface.interfaceType ty with
          | .ok model => pure model
          | .error err => throwError err.toMessageData
        let schema ← popupWireSchema model
        modify fun st => { st with defs := st.defs.push (name.toString, schema) }
      return jsonSchemaRef name
  | .const name _ =>
      unless ← firstSchemaUse name ty do return jsonSchemaRef name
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
          let ty ← Meta.whnf (← fieldType ty field)
          let ty := if isOptional && ty.isAppOf ``Option then ty.appArg! else ty
          let schema ← schemaForType ty
          let docs? ← findDocString? env projection
          let schema :=
            match docs? with
            | some docs => schemaWithDescription schema docs
            | none => schema
          properties := properties.concat (key, schema)
          if (← get).fieldSources?.isSome then
            modify fun state => { state with fieldSources? := state.fieldSources?.map (·.push (name, key, projection)) }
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

/-- Report ordinary structure fields reached by the manifest schema generator.
Each row names the wire structure, JSON key and originating Lean projection.
Custom codecs and constructor payloads are outside this inventory. -/
def schemaFieldSources : MetaM (Array (Name × String × Name)) := do
  let (_, st) ← (schemaForType (mkConst ``StoredFile)).run { fieldSources? := some #[] }
  return st.fieldSources?.getD #[]

end Informal.PreviewManifest

end

public section

namespace Informal.PreviewManifest

open _root_.Lean Elab Command Term Meta
open Verso Doc
open Verso.Genre Manual

syntax (name := previewManifestSchema) "previewManifestSchema%" : term

end Informal.PreviewManifest

end

public meta section

namespace Informal.PreviewManifest

open _root_.Lean Elab Command Term Meta

@[term_elab previewManifestSchema]
def elabPreviewManifestSchema : TermElab := fun _ _ => withoutExporting do
  let rootTy := Lean.mkConst ``Informal.PreviewManifest.StoredFile
  let (rootRef, st) ← Meta.liftMetaM <| (schemaForType rootTy).run {}
  let defs := st.defs.qsort (fun a b => a.1 < b.1)
  let schema := rootRef.mergeObj <| Json.mkObj [
    ("$schema", Json.str "https://json-schema.org/draft/2020-12/schema"),
    ("$defs", Json.mkObj defs.toList)
  ]
  let schemaText := schema.render.pretty 80
  return mkStrLit schemaText

end Informal.PreviewManifest

end

public section

namespace Informal.PreviewManifest

open _root_.Lean Elab Command Term Meta
open Verso Doc
open Verso.Genre Manual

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

/-- The find page fetches this file. Restrict the export to public domains
without modifying Verso's page or its content security policy. -/
def emitPublicXref (outDir : System.FilePath) (state : TraverseState) : IO Unit :=
  IO.FS.writeFile (outDir / "xref.json") (buildPublicXrefJson state).compress

private def externalMarkupArray (state : TraverseState) (label : Name) :
    Array Informal.Data.ExternalMarkup :=
  (Informal.TraversalIndex.ExternalMarkup.data? state label).map (·.markup.toArray) |>.getD #[]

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

/-- Manual grafts can use live traversal without first serializing a site. -/
def traversalPanels (state : TraverseState) (entry : Entry) : Panels :=
  { uses := (Informal.RelatedPanel.usesEntries state entry.blockData none).map RelatedEntry.ofPanel
    usedBy := (Informal.RelatedPanel.usedByEntries state entry.blockData).map RelatedEntry.ofPanel
    group? := groupRelationForEntry? state entry }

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
  }

/-- Project a resolved facet into the manifest shell without repeating semantic lookup. -/
def blockEntryOfFacet (state : TraverseState) (resolved : RenderingResolution.Facet) : Entry :=
  blockSemanticManifestEntry state resolved (externalMarkup := externalMarkupArray state resolved.preview.label)
    (codeKeys := RenderingResolution.codePreviewKeys state resolved)

/-- A nonblank excerpt is either Manual blocks awaiting link selection or
structured native output awaiting deferred presentation decisions. -/
private abbrev Excerpt := Array PreviewSource.ManualBlock ⊕ Output.Html

/-- Only the entry owns a key. Code panels supply their own content and a
metadata-only entry has no excerpt. -/
private abbrev SiteEntry := Entry × Option Excerpt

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
      kind := some data.kind, title := reference.title, href := reference.href }
  return {
    label := data.label, assessment := data.assessment, completion := data.completion
    primaryKey := primary.map (·.1.key), bodyless
    reference? := primary.bind fun (entry, _) =>
      let ref := RenderingResolution.referenceOfData state data
      if entry.title == ref.title && entry.href == ref.href then none
      -- A statement, including an external witness, is always primary when
      -- present. Only the proof can supply a different facet's link.
      else if entry.title == ref.title && node.proof?.any (fun (proof, _) => proof.href == ref.href) then
        some (.facet .proof)
      else some (.anchor ref.title ref.href) }

/-- Among available facets prefer prose, then code alone, then a source witness.
Statement comes first on ties, independently of how the body is delivered. -/
private def SiteNode.defaultKey? (node : SiteNode) : Option PreviewKey := do
  let available := node.entries.filterMap fun (entry, excerpt?) =>
    if excerpt?.isSome || entry.codeOnlyPreview then some entry else none
  let selected ← available.find? (fun e => !e.codeOnlyPreview && !e.sourceBackedPreview) <|>
    available.find? (·.codeOnlyPreview) <|> available[0]?
  PreviewKey.ofString? selected.key

private def siteGroups (state : TraverseState) (nodes : Array SiteNode) :
    Array Relation.GroupMetadata := Id.run do
  let mut groups := #[]
  let mut seen : NameSet := {}
  for node in nodes do
    let some label := node.canonical.parent | continue
    if seen.contains label then continue
    seen := seen.insert label
    let (title, declared) := Informal.TraversalIndex.Groups.header state label
    groups := groups.push { label, title, declared }
  return groups

/-- Only the traversal knows where an unpublished target belongs relative
to the catalog. Without a rendered occurrence its ordinary reference is
label-only. The canonical uses already select the visible graph axes. -/
private def offsiteOrder (state : TraverseState) (nodes : Array SiteNode) (included : NameSet) :
    Array (Name × Nat) := Id.run do
  let mut outside : NameSet := {}
  for node in nodes do
    for ref in node.canonical.statementUses ++ node.canonical.proofUses do
      unless included.contains ref.label do outside := outside.insert ref.label
  let targets := outside.toArray.filterMap (TraversalIndex.Nodes.capturedData? state)
  if targets.isEmpty then return #[]
  let mut order := #[]
  let mut cursor := 0
  for target in targets.qsort BlockData.traversalOrderLess do
    while nodes[cursor]?.any (BlockData.traversalOrderLess ·.canonical target) do
      cursor := cursor + 1
    order := order.push (target.label, cursor)
  return order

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

private def panelOverrides? (snippets : DeclSnippet.Lookup) (entry : Entry)
    (panels : Array Entry) : Option (Array (String × VersoBlueprint.DeclSnippet.DeclPopupItem)) := do
  guard entry.codeOnlyPreview
  let changes := panels.filterMap fun panel => do
    guard (panel.targetKind == .leanDecl)
    let decl ← entry.declarationFor? panel
    let row := ExternalCode.resolveDeclRow snippets.locator? decl (Inline := VersoBlueprint.ChunkLocator)
    guard (panel.declPopupItems != #[row])
    return (panel.key, row)
  guard (!changes.isEmpty)
  return changes

/-- Use the same typed-body eligibility, blank test and native rendering for all
Manual excerpts. Nested links are selected once all available entries are known. -/
private def prepareExcerpt (impls : ExtensionImpls) (logError : String → IO Unit)
    (state : TraverseState) (blocks : Array PreviewSource.ManualBlock)
    (hovers : Verso.Code.Hover.State Output.Html) :
    IO (Option Excerpt × Verso.Code.Hover.State Output.Html) := do
  if PreviewBody.isBlank blocks then return (none, hovers)
  if PreviewBody.isTyped state blocks then return (some (.inl blocks), hovers)
  let rendered ← Informal.renderManualBlocksHtmlWithStateAndHovers blocks impls state
    (logError := logError) (hoverState := hovers)
  let excerpt? : Option Excerpt := if PreviewResources.htmlIsBlank rendered.html then none else some (.inr rendered.html)
  return (excerpt?, rendered.hoverState)

private def renderSiteFacet (impls : ExtensionImpls) (logError : String → IO Unit)
    (workspaceRoot : System.FilePath)
    (state : TraverseState) (snippets : DeclSnippet.Lookup)
    (markupConfig : ExternalMarkupRender.Config) (markup : Array Data.ExternalMarkup)
    (codeEntries : Std.HashMap String Entry) (kind : EntryKind) (facet : RenderingResolution.Facet)
    (hovers : Verso.Code.Hover.State Output.Html) : IO (Option SiteEntry × Verso.Code.Hover.State Output.Html) := do
  let preview := facet.preview
  -- `buildLeanCodeEntries` owns every stored panel: it reports invalid ones and
  -- omits blank ones by design. Only inline code panels can be blank: a
  -- declaration panel always renders a row. A required key with no stored panel
  -- at all would otherwise vanish here, so report it through the same resolver.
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
    let (prose?, next) ← if preview.hasRenderedBody then
        prepareExcerpt impls logError state preview.blocks hovers
      else pure (none, hovers)
    hovers := next
    let body? := prose? <|> do
      guard (preview.facet == .statement)
      let witness ← ExternalMarkupRender.previewBody? markupConfig markup
      guard (!PreviewResources.htmlIsBlank witness)
      return .inr witness
    if body?.isSome || !code.isEmpty then
      let entry := { entry with
        sourceBackedPreview := prose?.isNone && body?.isSome
        codeOnlyPreview := body?.isNone }
      return (some ({ entry with panelOverrides? := panelOverrides? snippets entry panels }, body?), hovers)
  if preview.facet == .proof || markup.isEmpty then return (none, hovers)
  let entry := { entry with
    key := externalMarkupEntryKey preview.label, targetKind := .externalMarkup,
    sourceBackedPreview := true }
  let resource : Option Excerpt := do
    let selected ← ExternalMarkupRender.selected? markupConfig markup
    let html ← renderExternalMarkupEntryHtml markupConfig entry.blockData entry.heading selected markup entry.sources
      (TraversalIndex.SourceDocuments.forRefs state entry.sources)
    guard (!PreviewResources.htmlIsBlank html)
    return .inr html
  return (some (entry, resource), hovers)

private def buildSiteNodes (impls : ExtensionImpls) (logError : String → IO Unit)
    (workspaceRoot : System.FilePath)
    (state : TraverseState) (snippets : DeclSnippet.Lookup)
    (inputs : Array SiteInput) (codeEntries : Std.HashMap String Entry)
    (config : ExternalMarkupRender.Config) (hovers : Verso.Code.Hover.State Output.Html) :
    IO (Array SiteNode × Verso.Code.Hover.State Output.Html) := do
  let mut nodes := #[]
  let mut hovers := hovers
  for input in inputs do
    let render := renderSiteFacet impls logError workspaceRoot state snippets config input.markup codeEntries
    let (statement?, next) ← match input.statement? with
      | some (kind, facet) => render kind facet hovers
      | none => pure (none, hovers)
    let (proof?, next) ← match input.proof? with
      | some facet => render .block facet next
      | none => pure (none, next)
    nodes := nodes.push { canonical := input.canonical, statement?, proof? }
    hovers := next
  return (nodes, hovers)

private def externalDeclSourceLocation (decl : Informal.Data.ExternalRef) :
    Informal.Data.SourceLocationResult :=
  match decl.provenance.sourcePath?, decl.range? with
  | some path, some range =>
      Informal.Data.SourceLocationResult.found {
        path
        range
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
    (state : TraverseState) (snippets : DeclSnippet.Lookup)
    (sourceRefs : Std.HashMap String (Array Informal.Source.Ref))
    (key : String)
    (panel : RenderingResolution.CodePanel) : Entry :=
  let entry := panel.preview
  let sourceLocation := leanCodePreviewSourceLocation entry
  -- On a declaration page the source location already identifies the full
  -- declaration. Keep the name selection and any distinct occurrence span.
  let facts := match entry.source, sourceLocation.location with
    | .externalDecl decl, some loc =>
      { panel.facts with externalDecls := panel.facts.externalDecls.map fun (ref : Informal.Data.ExternalRef) =>
          if ref.canonical == decl.canonical && ref.provenance.sourcePath? == some loc.path &&
              ref.range? == some loc.range then { ref with range? := none }
          else ref }
    | _, _ => panel.facts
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
    sourceLocation
    codeData := facts.nonempty?
    declPopupItems :=
      match entry.source with
      | .inlineBlocks .. => #[]
      | .externalDecl decl =>
        let effectiveDecl :=
          (panel.facts.displayExternalDecls.find? (·.canonical == decl.canonical)).getD decl
        #[ExternalCode.resolveDeclRow snippets.locator? effectiveDecl (Inline := VersoBlueprint.ChunkLocator)]
  }

private def buildLeanCodeEntries
    (impls : ExtensionImpls)
    (logError : String → IO Unit)
    (workspaceRoot : System.FilePath)
    (state : TraverseState) (snippets : DeclSnippet.Lookup)
    (inputs : Array SiteInput)
    (hoverState : Verso.Code.Hover.State Output.Html)
    (verbose : Bool := false) :
    IO (Array SiteEntry × Array VersoBlueprint.PackedChunk × Verso.Code.Hover.State Output.Html) := do
  let mut inlineBodies := #[]
  let mut entries : Array SiteEntry := #[]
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
      -- Only rich inline extensions outside Cast's subset need a fragment.
      let fragment? ← match panel.preview.source with
        | .externalDecl .. => pure none
        | .inlineBlocks _ blocks _ =>
          if LeanCodePreview.supportsCast blocks then
            inlineBodies := inlineBodies.push (key, blocks)
            pure none
          else
            some <$> renderManualBlocksHtmlWithStateAndHovers blocks impls state
              (logError := logError) (hoverState := hoverState)
      let renderFinish ← if verbose then IO.monoMsNow else pure 0
      if let some rendered := fragment? then hoverState := rendered.hoverState
      let htmlIsEmpty := fragment?.any (fun rendered => PreviewResources.htmlIsBlank rendered.html)
      let blankCheckFinish ← if verbose then IO.monoMsNow else pure 0
      let manifestEntry? ←
        if htmlIsEmpty then
          pure none
        else
          let baseEntry := leanCodePreviewManifestEntry state snippets sourceRefs key panel
          match panel.preview.source with
          | .inlineBlocks .. =>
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
        entries := entries.push (manifestEntry, fragment?.map fun r => .inr r.html)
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
  -- Inline rows only come from the locators emitted here. Facets reuse the
  -- canonical row. Unlike snippets, there is no traversal locator to reconcile.
  let (chunks, locators) := PreviewBody.pack inlineBodies (perChunk := 8)
  let panels := entries.map fun (entry, excerpt?) =>
    match locators[entry.key]? with
    | some loc => ({ entry with declPopupItems := #[.inlineCode loc] }, excerpt?)
    | none => (entry, excerpt?)
  pure (panels, chunks, hoverState)

private def buildCitationEntries
    (impls : ExtensionImpls)
    (logError : String → IO Unit)
    (state : TraverseState)
    (hoverState : Verso.Code.Hover.State Output.Html) :
    IO (Array SiteEntry × Verso.Code.Hover.State Output.Html) := do
  let mut entries : Array SiteEntry := #[]
  let mut hoverState := hoverState
  for decoded in Informal.TraversalIndex.CitationUsages.entries state do
    match decoded with
    | .error err =>
      logError s!"Blueprint manifest: malformed citation preview entry {err.canonicalName}: {err.message}"
    | .ok stored =>
      let item : Informal.Cite.CiteItem := { label := stored.canonicalName, citation := stored.data.citation }
      let rendered ← Informal.renderManualHtmlWithStateAndHovers
        (item.citation.bibHtml (Verso.Doc.Html.ToHtml.toHtml (genre := Verso.Genre.Manual)))
        impls state (logError := logError) (hoverState := hoverState)
      hoverState := rendered.hoverState
      let html := rendered.html
      if PreviewResources.htmlIsBlank html then
        continue
      let manifestEntry : Entry := {
        key := item.previewKey
        targetKind := .citation
        label := item.label.toName
        facet := .statement
        title := item.previewTitle
        href := item.bibliographyHref? state
      }
      entries := entries.push (manifestEntry, some (.inr html))
  pure (entries, hoverState)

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
    |> PreviewBody.withExcerptRendering
    |> (Block.withPreviewRendering · PreviewResources.deferred)
    |> (Informal.Commands.withSummaryPreviewRendering · PreviewResources.deferred)
    |> Informal.Commands.withDeferredGraphs
  let inputs ← withTimedBuildProgress verbose "preparing facet export inputs" <|
    prepareSiteInputs state logError
  let state := materializeExternalCodePreviews state inputs
  let loadedChunks := TraversalIndex.ExternalDeclSnippets.loadChunks state
  -- Reuse the chunks needed for emission. Looking them up in the traversal
  -- state for every panel would decode the same shared JSON repeatedly.
  let snippets := DeclSnippet.Lookup.ofChunks
    (TraversalIndex.ExternalDeclSnippets.lookupLocator? state) loadedChunks
  let hoverState := HtmlCache.initialHoverState
  let workspaceRoot ← IO.currentDir
  let (leanCodePreviews, inlineChunks, hoverState) ←
    withTimedBuildProgress verbose "building Lean code preview entries" <|
      buildLeanCodeEntries impls logError workspaceRoot state snippets inputs hoverState (verbose := verbose)
  let (citationPreviews, hoverState) ←
    withTimedBuildProgress verbose "building citation preview entries" <|
      buildCitationEntries impls logError state hoverState
  let sourceDocuments ←
    withTimedBuildProgress verbose "building source document catalog" <|
      buildSourceDocuments logError state
  withTimedBuildProgress verbose "validating source references" <|
    validateSourceRefs logError sourceDocuments inputs
  let codeEntries := leanCodePreviews.foldl (init := ({} : Std.HashMap String Entry)) fun index (entry, _) =>
    index.insert entry.key entry
  let (siteNodes, hoverState) ← withTimedBuildProgress verbose "building node previews" <|
    buildSiteNodes impls logError workspaceRoot state snippets inputs codeEntries externalMarkupConfig hoverState
  let siteEntries := (siteNodes.flatMap SiteNode.entries ++ leanCodePreviews ++ citationPreviews).qsort
    (fun a b => a.1.key < b.1.key)
  let previews := siteEntries.map Prod.fst
  let overview {α : Type} [FromJson α] (name : Name) (fallback : α) : IO α := do
    if (state.getDomainObject? TraversalIndex.RenderOverviews.spec.name name.toString).isNone then
      return fallback
    IO.ofExcept (TraversalIndex.RenderOverviews.required state name)
  let nodes := siteNodes.map (SiteNode.row state)
  let included := nodes.foldl (init := ({} : NameSet)) fun seen row => seen.insert row.label
  let frontier := (← overview `frontier (default : Frontier.Snapshot)).restrictDocuments included
  IO.ofExcept <| (RealizationDisplay.checkLinkAddresses frontier.relations).mapError (s!"Blueprint manifest: {·}")
  let used := frontier.documentDigests
  let payloads : Array RealizationDocuments.Payload ← overview `realizationDocuments #[]
  -- Only the documents the included rows select are published.
  let payloads := payloads.filter (used.contains ·.digest)
  unless payloads.size == used.size do
    throw (IO.userError "Blueprint render model is missing selected realization documents")
  let (documentChunks, realizationDocuments) ← IO.ofExcept <|
    (RealizationDocuments.pack payloads).mapError (s!"Blueprint manifest: {·}")
  let manifest : File := {
    completion := ← overview `completion none
    frontier
    nodes, previews, sourceDocuments, realizationDocuments
    texPrelude := (Informal.Math.projectPrelude? state).getD ""
    groups := siteGroups state siteNodes
    offsiteOrder := offsiteOrder state siteNodes included }
  let defaultKeys := siteNodes.foldl (init := ({} : Lean.NameMap PreviewKey)) fun keys node =>
    match node.defaultKey? with
    | some key => keys.insert node.canonical.label key
    | none => keys
  let bodyKeys := siteEntries.filterMap fun (entry, excerpt?) => excerpt?.map fun _ => entry.key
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
  let resolvedEntries ← siteEntries.filterMapM fun (entry, excerpt?) => do
    let some (.inr body) := excerpt? | return none
    match resolve body with
    | .ok html => return some ({ key := entry.key, html := html.render } : HtmlCache.Entry)
    | .error error => throw (IO.userError s!"Blueprint resource {entry.key}: {error}")
  -- Typed bodies select their nested previews with the same default availability as the HTML.
  let bodies ← siteEntries.filterMapM fun (entry, excerpt?) => do
    let some (.inl blocks) := excerpt? | return none
    match PreviewBody.resolveBlocks state defaultAvailable blocks with
    | .ok blocks => return some (entry.key, blocks)
    | .error error => throw (IO.userError s!"Blueprint preview {entry.key}: {error}")
  let (bodyChunks, bodyLocators) := PreviewBody.pack bodies (previous := inlineChunks)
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
      n + entry.html.utf8ByteSize
    let hoverBytes := hoverDocs.foldl (fun n doc => n + doc.html.utf8ByteSize) 0
    logBuildProgress true s!"Finalized and serialized {resolvedEntries.size} preview bodies and {hoverDocs.size} hover payloads in {elapsedMsText (serializeFinish - serializeStart)}; {bytes} body bytes, {hoverBytes} hover bytes"
  let htmlCache : HtmlCache.File := {
    entries := resolvedEntries
    hoverDocs := hoverDocs.qsort (fun a b => a.id < b.id)
  }
  let mut referencedChunks : Std.HashSet String := {}
  for entry in previews do
    for item in entry.declPopupItems ++ ((entry.panelOverrides?.getD #[]).map (·.2)) do
      let .snippet loc _ _ := item | continue
      unless (snippets.resolve? loc).isSome do
        throw <| IO.userError
          s!"Blueprint manifest: preview {entry.key} has a declaration popup for record {loc.recordKey} of snippet chunk {loc.chunkName} ({loc.revision}), which was not produced"
      referencedChunks := referencedChunks.insert loc.chunkName
  let declSnippetChunks := loadedChunks.filter fun c => referencedChunks.contains c.chunkName
  let manifest ← IO.ofExcept <| (manifest.finalizePreviewReferences index).mapError
    fun error => IO.userError s!"Blueprint manifest: {error}"
  pure { manifest, graphs, htmlCache, declSnippetChunks, bodyChunks, documentChunks }

private def dumpPreviewDataJson
    (select : Files → Except String Json)
    (text : Part Manual)
    (extensionImpls : ExtensionImpls)
    (cfg : RenderConfig)
    (externalMarkupConfig : Informal.ExternalMarkupRender.Config) : IO UInt32 := do
  let errorCount : IO.Ref Nat ← IO.mkRef 0
  let logError msg := do
    errorCount.modify (· + 1)
    IO.eprintln msg
  let traverseCfg := { cfg with verbose := false }
  let some document ←
    ReaderT.run (HtmlDocument.traverse .multi traverseCfg text) extensionImpls
      |>.run (callbackLogger logError)
    | return 1
  let preparedState := PreparedPreviewState.prepare document.state
  let files ← buildPreviewDataFiles extensionImpls logError preparedState externalMarkupConfig
    (verbose := cfg.verbose)
  if let .error err := files.manifest.validateNodes then
    logError s!"Invalid Blueprint manifest: {err}"
    return 1
  IO.println <| jsonPretty (← IO.ofExcept (select files))
  if (← errorCount.get) == 0 then pure 0 else pure 1

/-- Write the preview data files into a fresh site data directory: the manifest, the HTML
cache, and the chunks of each store they refer to. -/
def Files.writeTo (files : Files) (dataDir : System.FilePath) : IO Unit := do
  let manifest ← IO.ofExcept files.manifest.encode
  IO.FS.createDirAll dataDir
  IO.FS.writeFile (dataDir / manifestFilename) manifest.compress
  IO.FS.writeFile (dataDir / htmlCacheFilename) (toJson files.htmlCache).compress
  VersoBlueprint.declSnippetStore.write dataDir VersoBlueprint.DeclSnippet.encodeDeclChunk files.declSnippetChunks
  VersoBlueprint.previewBodyStore.write dataDir id files.bodyChunks
  VersoBlueprint.realizationDocumentStore.write dataDir id files.documentChunks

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
slides. Emission also writes the generated ESM APIs under `-verso-data/`,
merges hover payloads into the Verso docs side table and exports public xrefs.
-/
def emitBlueprintPreviewData : BlueprintExtraStep := fun preparedState => do
  let mode := preparedState.mode
  let cfg := preparedState.config.toConfig
  let modeDescription := htmlModeDescription mode
  let state := preparedState.state
  let some files := preparedState.previewFiles?
    | Verso.reportError "Blueprint preview export requires prepared resources"; return
  let countSummary :=
    s!"{files.manifest.previews.size} previews, " ++
    s!"{files.htmlCache.entries.size} HTML cache entries, " ++
    s!"{files.declSnippetChunks.size} declaration snippet chunks, " ++
    s!"{files.bodyChunks.size} typed body chunks, " ++
    s!"{files.documentChunks.size} realization document chunks, " ++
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
    emitPublicXref outDir state

/-- Move Blueprint's self-contained rules out of Verso's unordered inline styles
into one file per layout. Verso writes `extraCssFiles` before inline rules, so
use a data file and place its link after those rules, ahead of project head
overrides. The page's `base` resolves the link on nested pages too. Only the
emission copy changes. See UPC-0027. -/
def withBlueprintCascade (state : TraverseState) (extraHead : Array Html) :
    TraverseState × Array Html := Id.run do
  let mut inlineCss := state.extraCss
  let mut ranked := #[]
  for sheet in state.extraCss do
    if let some rank := Informal.Stylesheet.rank? sheet.css then
      inlineCss := inlineCss.erase sheet
      ranked := ranked.push (rank, sheet.css)
  if ranked.isEmpty then return (state, extraHead)
  let ordered := ranked.qsort fun (rank, css) (rank', css') =>
    rank < rank' || (rank == rank' && css < css')
  let contents := ("\n\n".intercalate (ordered.map (·.2)).toList).toUTF8
  let filename := s!"blueprint-{Informal.SHA256.digest contents}.css"
  let state := state.modifyHtmlAssets fun assets =>
    { assets with
      extraCss := inlineCss
      extraDataFiles := assets.extraDataFiles.insert { filename, contents } }
  let link := Lean.Html.element "link" #[("rel", "stylesheet"), ("href", s!"-verso-data/{filename}")] .empty
  return (state, #[link] ++ extraHead)

/-- Emit only the document/layout pair admitted by the checked boundary. -/
private def PreparedRendererState.emit (prepared : PreparedRendererState) : EmitM Unit := do
  let (state, extraHead) := withBlueprintCascade prepared.state prepared.config.extraHead
  let config := { prepared.config with extraHead }
  match prepared.mode with
  | .single => emitHtmlSingle config prepared.text state
  | .multi => emitHtmlMulti config prepared.text state

private def emitBlueprintHtml
    (extraSteps : List BlueprintExtraStep)
    (previewConfig? : Option Informal.ExternalMarkupRender.Config)
    (mode : Mode)
    (cfg : RenderConfig)
    (text : Part Manual) : EmitM Unit := do
  let modeDescription := htmlModeDescription mode
  let some document ← withTimedBuildProgress cfg.verbose s!"{modeDescription} HTML traversal" <|
      HtmlDocument.traverse mode cfg text
    | return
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
    (extensionImpls : ExtensionImpls)
    (cfg : RenderConfig)
    (extraSteps : List BlueprintExtraStep)
    (pdfOptions : PdfOptions)
    (previewConfig? : Option Informal.ExternalMarkupRender.Config)
    (projectPreludeChunks : Array String) : IO UInt32 := do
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

      if let .immediately := cfg.emitHtmlSingle then
        emitBlueprintHtml extraSteps previewConfig? .single cfg text
      if let .immediately := cfg.emitHtmlMulti then
        emitBlueprintHtml extraSteps previewConfig? .multi cfg text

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

private def runWithOptions (parsed : Except String α) (run : α → IO UInt32) : IO UInt32 := do
  match parsed with
  | .ok options => run options
  | .error message =>
    IO.eprintln message
    return 2

/-- Generate a document using a typed `BlueprintCapture` provided by `#blueprint_build`. -/
def blueprintMain (capture : BlueprintCapture)
    (text : Part Manual)
    (options : List String)
    (extensionImpls : ExtensionImpls := by exact extension_impls%)
    (config : RenderConfig := {})
    (extraSteps : List BlueprintExtraStep := [])
    (pdfOptions : PdfOptions := {}) : IO UInt32 :=
  runWithOptions (parseRenderConfigOptions config options) fun cfg =>
    blueprintMainCore text (capture.model.withExtensions extensionImpls) (withBuildMetadataAssets cfg)
      extraSteps pdfOptions none capture.model.projectTexPreludeChunks

private structure PreviewOptions where
  config : RenderConfig
  rosetta : RosettaReplayOptions
  externalMarkup : Informal.ExternalMarkupRender.Config
  pdf : PdfOptions
  dump? : Option (Files → Except String Json)

/-- Resolve the entire requested output before reading a replay bundle. A dump
selects one of the same two files prepared for a site. -/
private def parsePreviewOptions (config : RenderConfig) (args : List String) :
    Except String PreviewOptions := do
  let (rosetta, args) ← parseRosettaReplayOptions args
  let (externalMarkup, args) ← parseExternalMarkupRenderOptions {} args
  let (dump?, args) : Option (Files → Except String Json) × List String :=
    if args.contains dumpManifestFlag then
      (some (·.manifest.encode), args.filter (· != dumpManifestFlag))
    else if args.contains dumpHtmlCacheFlag then
      (some (fun files => .ok (toJson files.htmlCache)), args.filter (· != dumpHtmlCacheFlag))
    else (none, args)
  let (pdf, args) ← parsePdfOptions args
  let config ← parseRenderConfigOptions config args
  return { config, rosetta, externalMarkup, pdf, dump? }

/-- Build a Blueprint site (HTML, TeX/PDF, preview manifest, and HTML cache)
from a typed `BlueprintCapture` provided by `#blueprint_build`. -/
def _root_.Informal.buildSite
    (capture : BlueprintCapture)
    (text : Part Manual)
    (options : List String)
    (extensionImpls : ExtensionImpls := by exact extension_impls%)
    (config : RenderConfig := {})
    (extraSteps : List BlueprintExtraStep := [])
    (rosettaSourceDirs : Array System.FilePath := #[])
    (rosettaPackageSrcDirs : Array (String × System.FilePath) := #[]) : IO UInt32 := do
  if options.contains helpFlag then
    IO.println helpText
    return 0
  if options.contains dumpSchemaFlag then
    IO.println schemaString
    return 0
  runWithOptions (parsePreviewOptions config options) fun parsed => do
    let rosettaOptions := parsed.rosetta
    let (text, model) ← match rosettaOptions.bundle? with
      | none => pure (text, capture.model)
      | some path => do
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
            (packageSrcDirs := packageSrcDirs) (packageTargets := packageTargets) (model? := some capture.model)).run)
          IO.ofExcept (Informal.RosettaReplay.enrichBlueprintWithRosetta resolveSource bundle text capture.model)
        catch error =>
          IO.eprintln s!"Rosetta bundle {path}: {error}"
          return 1
    let extensionImpls := model.withExtensions extensionImpls
    let cfg := withBlueprintAssets parsed.config
    if let some select := parsed.dump? then
      return ← dumpPreviewDataJson select text extensionImpls cfg parsed.externalMarkup
    blueprintMainCore text extensionImpls cfg extraSteps parsed.pdf
      (some parsed.externalMarkup) model.projectTexPreludeChunks

end Informal.PreviewManifest
