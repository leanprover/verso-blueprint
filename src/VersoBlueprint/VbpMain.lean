/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.LakeWorkspace
public import VersoBlueprint.Vbp
public import VersoBlueprint.OutputTransaction
public import VersoBlueprint.OutputTransaction.Handoff
public import Lake.CLI.Actions
import Lake

public section

open Lean
open System

namespace VersoBlueprint.Vbp.Main

private def discoverUsageLine : String :=
  "lake exe vbp discover"

private def buildUsageLine : String :=
  "lake exe vbp build [--site <name>] [--output <dir>] [--pdf] [--verbose] [--serve] [--port <n>] [--rosetta-bundle <file>]"

private def serveUsageLine : String :=
  "lake exe vbp serve [--site <dir>] [--port <n>]"

private def queryUsageLine : String :=
  "lake exe vbp query [--site <dir>] <selector>"

private def mainCommandLines : List String := [
  discoverUsageLine,
  buildUsageLine,
  serveUsageLine,
  queryUsageLine
]

private def defaultHelpLines : List String := [
  "build discovers <Lib>.Site / <Lib>.site, or defaults to <Lib>.Blueprint, and writes _out/site",
  "--pdf builds _out/site/pdf/main.pdf from the generated TeX",
  "--verbose shows Blueprint generation phase progress during build",
  "serve serves _out/site/html-multi without rebuilding",
  "query reads _out/site",
  "--serve serves the generated html-multi directory after a successful build",
  "--serve --port <n> serves on a fixed port"
]

private def buildOptionLines : List String := [
  "--site <name>       Select a Blueprint site (`<Lib>` or `<Module>:<decl>`)",
  "--output <dir>      Write generated output under <dir> instead of _out/site",
  "--pdf               Build _out/site/pdf/main.pdf from the generated TeX",
  "--pdf-engine <cmd>  Use <cmd> for PDF compilation",
  "--pdf-runs <n>      Run the PDF engine <n> times",
  "--verbose           Show Blueprint generation phase progress",
  "--serve             Serve the generated html-multi directory after build",
  "--port <n>          Serve on a fixed TCP port; requires --serve",
  "--rosetta-bundle <file>  Replay a saved Rosetta analysis bundle into the built site"
]

private def serveOptionLines : List String := [
  "--site <dir>        Serve an already-built site from <dir> instead of _out/site",
  "--port <n>          Serve on a fixed TCP port instead of auto-selecting from 8000"
]

private def siteOptionLines : List String := [
  "--site <dir>        Read generated output from <dir> instead of _out/site"
]

private def indentHelpLine (line : String) : String :=
  "  " ++ line

def helpText : String := String.intercalate "\n" <|
  [
  "vbp - Verso Blueprint project helper",
  "",
  "Usage:"
  ] ++ mainCommandLines.map indentHelpLine ++ [
    "",
    "Query selectors:"
  ] ++ VersoBlueprint.Vbp.querySelectorLines.map indentHelpLine ++ [
    "",
    "Defaults:"
  ] ++ defaultHelpLines.map indentHelpLine

def discoverHelpText : String := String.intercalate "\n" [
  "vbp discover - inspect Blueprint project configuration",
  "",
  "Usage:",
  indentHelpLine discoverUsageLine,
  "",
  "Prints compact JSON describing the Lake package, discovered Blueprint site,",
  "default output paths, and chapter module candidates."
]

def buildHelpText : String := String.intercalate "\n" <|
  [
  "vbp build - build a Verso Blueprint site",
  "",
  "Usage:",
  indentHelpLine buildUsageLine,
  "",
  "Options:"
  ] ++ buildOptionLines.map indentHelpLine

def serveHelpText : String := String.intercalate "\n" <|
  [
  "vbp serve - serve an already-built Verso Blueprint site",
  "",
  "Usage:",
  indentHelpLine serveUsageLine,
  "",
  "Options:"
  ] ++ serveOptionLines.map indentHelpLine

def queryHelpText : String := String.intercalate "\n" <|
  [
  "vbp query - query generated Verso Blueprint manifest data",
  "",
  "Usage:",
  indentHelpLine queryUsageLine,
  "",
  "Options:"
  ] ++ siteOptionLines.map indentHelpLine ++ [
    "",
    "Query selectors:"
  ] ++ VersoBlueprint.Vbp.querySelectorLines.map indentHelpLine

def subcommandHelpText? : String → Option String
  | "discover" => some discoverHelpText
  | "build" => some buildHelpText
  | "serve" => some serveHelpText
  | "query" => some queryHelpText
  | _ => none

private def printJson (json : Json) : IO Unit :=
  IO.println json.compress

private def firstToken? (text : String) : Option String :=
  text.trimAscii.toString.splitOn " " |>.filter (!·.isEmpty) |>.head?

private def pathString (path : FilePath) : String :=
  path.toString

private structure SiteTarget where
  workspace : Lake.Workspace
  library : Lake.LeanLib
  mod : Lake.Module
  /-- `some decl` for a custom `<Lib>.Site` / `<Module>:<decl>` entry point;
  `none` for the default site built from `%doc <mod>`. -/
  siteDecl? : Option Name

private def targetDisplayName (target : SiteTarget) : String :=
  match target.siteDecl? with
  | some decl => decl.toString
  | none => target.mod.name.toString

private def docModule? (text : String) : Option String :=
  text.splitOn "\n" |>.findSome? fun line =>
    match line.splitOn "%doc " with
    | _ :: after :: _ =>
      firstToken? (after.replace ")" " ")
    | _ => none

def topLevelBlueprintModuleFromSource? (text : String) : IO (Option String) := do
  if let some mod := docModule? text then return some mod
  let .ok header ← (Lean.parseImports' text "<site>").toBaseIO | return none
  return header.imports.findSome? fun imp =>
    match imp.module with
    | .str _ "Blueprint" => some imp.module.toString
    | _ => none

private def topLevelBlueprintModule? (siteFile : FilePath) : IO (Option String) := do
  if !(← siteFile.pathExists) then
    pure none
  else
    let text ← IO.FS.readFile siteFile
    topLevelBlueprintModuleFromSource? text

private def legacyMainCandidates (cwd : FilePath) (workspace : Lake.Workspace) :
    IO (Array FilePath) := do
  let packageName := workspace.root.prettyName
  let canonCwd ← Informal.RosettaReplay.canonicalizePath cwd
  let preferred : Array FilePath := #[
    cwd / s!"{packageName}Main.lean",
    cwd / "Main.lean",
    cwd / "BlueprintMain.lean"
  ]
  let mut rootFiles : Array FilePath := #[]
  for entry in ← cwd.readDir do
    let name := entry.path.fileName.getD ""
    if name != "lakefile.lean" && name.endsWith ".lean" then
      let full := cwd / name
      if !preferred.contains full then
        rootFiles := rootFiles.push full
  let mut exeFiles : Array FilePath := #[]
  for exe in workspace.root.leanExes do
    exeFiles := exeFiles.push exe.root.leanFile
  let ordered :=
    preferred ++
    rootFiles.qsort (fun a b => pathString a < pathString b) ++
    exeFiles.qsort (fun a b => pathString a < pathString b)
  let mut seen : Array String := #[]
  let mut found : Array FilePath := #[]
  for full in ordered do
    if ← full.pathExists then
      let canon ← Informal.RosettaReplay.canonicalizePath full
      let key := canon.toString
      if !seen.contains key then
        seen := seen.push key
        try
          let text ← IO.FS.readFile full
          if text.contains "blueprintMain" || text.contains "blueprint_render_model%" ||
              text.contains "PreviewManifest" then
            let display := (Informal.SourcePath.relativeWithinRoot? canonCwd canonCwd canon).getD canon.toString
            found := found.push (FilePath.mk display)
        catch _ => pure ()
  return found

private def libRootPrefixes (lib : Lake.LeanLib) : Array Name := Id.run do
  let mut roots : Array Name := #[lib.name]
  for r in lib.config.roots do
    if !roots.contains r then
      roots := roots.push r
  return roots

private def findRootModule? (lib : Lake.LeanLib) (modName : Name) :
    IO (Option Lake.Module) := do
  let some mod := lib.findModule? modName | return none
  if ← mod.leanFile.pathExists then
    return some mod
  else
    return none

private def discoverRootTargets (workspace : Lake.Workspace) (suffix : Name)
    (mkDecl? : Name → Option Name) : IO (Array SiteTarget) := do
  let mut targets : Array SiteTarget := #[]
  for lib in workspace.root.leanLibs do
    for rootPrefix in libRootPrefixes lib do
      let modName := rootPrefix ++ suffix
      if let some mod ← findRootModule? lib modName then
        targets := targets.push {
          workspace
          library := lib
          mod
          siteDecl? := mkDecl? rootPrefix
        }
  return targets

private def discoverCustomSiteTargets (workspace : Lake.Workspace) :
    IO (Array SiteTarget) :=
  discoverRootTargets workspace `Site (fun rootPrefix => some (rootPrefix ++ `site))

private def discoverDefaultBlueprintTargets (workspace : Lake.Workspace) :
    IO (Array SiteTarget) :=
  discoverRootTargets workspace `Blueprint (fun _ => none)

private def defaultSiteHintPrefix (target : SiteTarget) : Name :=
  target.mod.name.getPrefix

private def formatSiteTarget (t : SiteTarget) : String :=
  match t.siteDecl? with
  | some decl => s!"{t.mod.name} ({decl}, library {t.library.name}, {t.mod.leanFile})"
  | none => s!"{t.mod.name} (default site, library {t.library.name}, {t.mod.leanFile})"

private def parseExplicitSiteSpec (spec : String) : Except String (Name × Option Name) := do
  let trimmed := spec.trimAscii.toString
  if trimmed.isEmpty then
    throw "empty value after --site"
  match trimmed.splitOn ":" with
  | [single] =>
      let libPrefix := single.toName
      if libPrefix.isAnonymous then
        throw s!"invalid --site value '{spec}'; expected `<Lib>` or `<Module>:<decl>`"
      return (libPrefix, none)
  | [modStr, declStr] =>
      let modName := modStr.trimAscii.toString.toName
      let declName := declStr.trimAscii.toString.toName
      if modName.isAnonymous || declName.isAnonymous then
        throw s!"invalid --site value '{spec}'; expected `<Lib>` or `<Module>:<decl>`"
      return (modName, some declName)
  | _ =>
      throw s!"invalid --site value '{spec}'; expected `<Lib>` or `<Module>:<decl>`"

private def resolveExplicitSiteTarget (workspace : Lake.Workspace) (spec : String) :
    IO (Except String SiteTarget) := do
  let (name, decl?) ← match parseExplicitSiteSpec spec with
    | .ok parsed => pure parsed
    | .error err => return .error err
  let lookupModule (modName : Name) (siteDecl? : Option Name) : IO (Array SiteTarget) := do
    let mut candidates : Array SiteTarget := #[]
    for lib in workspace.root.leanLibs do
      if let some mod ← findRootModule? lib modName then
        candidates := candidates.push { workspace, library := lib, mod, siteDecl? }
    return candidates
  let candidates ←
    match decl? with
    | some declName => lookupModule name (some declName)
    | none => do
        let custom ← lookupModule (name ++ `Site) (some (name ++ `site))
        if !custom.isEmpty then
          pure custom
        else
          lookupModule (name ++ `Blueprint) none
  match candidates.toList with
  | [target] => return .ok target
  | [] =>
      let customAvail ← discoverCustomSiteTargets workspace
      let defaultAvail ← discoverDefaultBlueprintTargets workspace
      let available := customAvail ++ defaultAvail
      let availNote :=
        if available.isEmpty then
          let libs := String.intercalate ", " (workspace.root.leanLibs.toList.map (·.name.toString))
          s!"no `<Lib>.Site` or `<Lib>.Blueprint` modules were found (root libraries: {if libs.isEmpty then "<none>" else libs})"
        else
          s!"discovered site(s): {String.intercalate ", " (available.toList.map formatSiteTarget)}"
      return .error s!"could not resolve Blueprint site '{spec}'; {availNote}"
  | many =>
      let listed := String.intercalate ", " (many.map formatSiteTarget)
      return .error s!"ambiguous Blueprint site '{spec}'; matched multiple root targets: {listed}"

private def resolveSiteTarget (siteSpec? : Option String := none) :
    IO (Except String SiteTarget) := do
  let cwd ← IO.currentDir
  match ← VersoBlueprint.LakeWorkspace.loadWorkspace with
  | .error err => return .error err
  | .ok workspace =>
      match siteSpec? with
      | some spec => resolveExplicitSiteTarget workspace spec
      | none =>
          let custom ← discoverCustomSiteTargets workspace
          match custom.toList with
          | [target] => return .ok target
          | _ :: _ :: _ =>
              let listed := String.intercalate ", " (custom.toList.map formatSiteTarget)
              return .error s!"found multiple Blueprint site modules ({listed}); select one with `--site <name>`"
          | [] =>
              let legacy ← legacyMainCandidates cwd workspace
              let defaults ← discoverDefaultBlueprintTargets workspace
              if !legacy.isEmpty then
                let listed := String.intercalate ", " (legacy.toList.map pathString)
                let exampleLib :=
                  (defaults[0]?.map fun d => (defaultSiteHintPrefix d).toString)
                  |>.orElse (fun _ => workspace.root.leanLibs[0]?.map (·.name.toString))
                  |>.getD workspace.root.prettyName
                let overrideHint :=
                  match defaults.toList with
                  | [d] =>
                      s!" If the listed file(s) are harmless scripts rather than an old Blueprint generator, pass `--site {defaultSiteHintPrefix d}` to build the default `{d.mod.name}` site."
                  | [] => ""
                  | _ =>
                      let opts := String.intercalate ", " (defaults.toList.map fun (d : SiteTarget) => s!"`--site {defaultSiteHintPrefix d}`")
                      s!" If the listed file(s) are harmless scripts rather than an old Blueprint generator, select a default blueprint explicitly ({opts})."
                return .error s!"found legacy Blueprint Main file(s) ({listed}) but no `<Lib>.Site` library module. Blueprint builds now use `{exampleLib}/Blueprint.lean` directly by default, or `{exampleLib}/Site.lean` exporting `def {exampleLib}.site : Informal.SiteBuild` for custom configuration; migrate and remove the old Main file (see `doc/MIGRATION_v437.md` and `doc/GETTING_STARTED.md`).{overrideHint}"
              else
                match defaults.toList with
                | [target] => return .ok target
                | [] =>
                    let libs := String.intercalate ", " (workspace.root.leanLibs.toList.map (·.name.toString))
                    return .error s!"could not find a Blueprint site module (`<Lib>.Site`) or default Blueprint document (`<Lib>.Blueprint`) in root package '{workspace.root.prettyName}' (checked libraries: {if libs.isEmpty then "<none>" else libs}); add `<Lib>/Blueprint.lean` (or `<Lib>/Site.lean` exporting `def <Lib>.site : Informal.SiteBuild`) or select one with `--site <name>`"
                | many =>
                    let listed := String.intercalate ", " (many.map formatSiteTarget)
                    return .error s!"found multiple default Blueprint documents ({listed}); select one with `--site <name>`"

private def competingModuleOwners (workspace : Lake.Workspace) (modName : Name) :
    Array String := Id.run do
  let mut owners : Array String := #[]
  for pkg in workspace.packages do
    for lib in pkg.leanLibs do
      if lib.isBuildableModule modName then
        let label := s!"{pkg.prettyName}/{lib.name}"
        if !owners.contains label then
          owners := owners.push label
  return owners

private def chapterCandidates (cwd : FilePath) (packageName? : Option String) : IO (Array String) := do
  match packageName? with
  | none => pure #[]
  | some packageName =>
      let dir := cwd / packageName / "Chapters"
      if !(← dir.pathExists) then
        pure #[]
      else
        try
          let mut chapters := #[]
          for entry in ← dir.readDir do
            let pathText := entry.path.toString
            if pathText.endsWith ".lean" then
              chapters := chapters.push (pathString (FilePath.mk packageName / "Chapters" / entry.path.fileName.getD ""))
          pure <| chapters.qsort (· < ·)
        catch _ =>
          pure #[]

def discover : IO UInt32 := do
  let cwd ← IO.currentDir
  let target? ← resolveSiteTarget none
  let (packageName?, siteModule?, siteDecl?, siteFile?, discoveryErrors) :=
    match target? with
    | .ok target =>
        (some target.workspace.root.prettyName,
         some target.mod.name.toString,
         target.siteDecl?.map Name.toString,
         some target.mod.leanFile,
         #[])
    | .error err => (none, none, none, none, #[err])
  let topLevel? ←
    match target? with
    | .ok target =>
        if target.siteDecl?.isNone then
          pure (some target.mod.name.toString)
        else
          topLevelBlueprintModule? target.mod.leanFile
    | .error _ => pure none
  let chapters ← chapterCandidates cwd packageName?
  let manifestPath ← VersoBlueprint.Vbp.manifestPathForSite VersoBlueprint.Vbp.defaultSite
  let cachePath ← VersoBlueprint.Vbp.htmlCachePathForSite VersoBlueprint.Vbp.defaultSite
  printJson <| VersoBlueprint.Vbp.responseJson [
    ("projectRoot", Json.str cwd.toString),
    ("packageName", packageName?.map Json.str |>.getD Json.null),
    ("siteModule", siteModule?.map Json.str |>.getD Json.null),
    ("siteDecl", siteDecl?.map Json.str |>.getD Json.null),
    ("siteFile", siteFile?.map (Json.str ∘ pathString) |>.getD Json.null),
    ("topLevelBlueprintModuleGuess", topLevel?.map Json.str |>.getD Json.null),
    ("defaultOutput", Json.str VersoBlueprint.Vbp.defaultOutput.toString),
    ("manifest", Json.str manifestPath.toString),
    ("htmlCache", Json.str cachePath.toString),
    ("chapterCandidateGuesses", Json.arr (chapters.map Json.str)),
    ("discoveryErrors", Json.arr (discoveryErrors.map Json.str))
  ]
  pure 0

structure BuildOptions where
  site? : Option String := none
  output : FilePath := VersoBlueprint.Vbp.defaultOutput
  pdf : Bool := false
  pdfEngine? : Option String := none
  pdfRuns? : Option Nat := none
  verbose : Bool := false
  serve : Bool := false
  port? : Option Nat := none
  rosettaBundle? : Option FilePath := none

private def maxTcpPort : Nat := 65535

private def parseTcpPort (raw : String) : Except String Nat :=
  match raw.toNat? with
  | some port =>
      if port <= maxTcpPort then
        .ok port
      else
        .error s!"invalid --port value '{raw}'; expected a TCP port between 0 and {maxTcpPort}"
  | none => .error s!"invalid --port value '{raw}'"

private def parsePositiveNatOption (option raw : String) : Except String Nat :=
  match raw.toNat? with
  | some n =>
      if n == 0 then
        .error s!"invalid {option} value '{raw}'; expected a positive integer"
      else
        .ok n
  | none => .error s!"invalid {option} value '{raw}'"

private def parsePathOption (option raw : String) : Except String FilePath :=
  if raw.trimAscii.isEmpty then
    .error s!"empty path after {option}"
  else if raw.startsWith "-" then
    .error s!"expected a path after {option}, got option '{raw}'; use './' for paths beginning with '-'"
  else
    .ok (FilePath.mk raw)

private def parseSiteNameOption (raw : String) : Except String String :=
  let trimmed := raw.trimAscii.toString
  if trimmed.isEmpty then
    .error "empty site name after --site"
  else if trimmed.startsWith "-" then
    .error s!"expected a site name after --site, got option '{raw}'"
  else
    .ok trimmed

private partial def parseBuildOptionsCore : List String → BuildOptions → Except String BuildOptions
  | [], opts => .ok opts
  | "--site" :: name :: args, opts => do
      let site ← parseSiteNameOption name
      parseBuildOptionsCore args { opts with site? := some site }
  | "--site" :: [], _ => .error "missing value after --site"
  | "--output" :: dir :: args, opts => do
      let output ← parsePathOption "--output" dir
      parseBuildOptionsCore args { opts with output }
  | "--output" :: [], _ => .error "missing value after --output"
  | arg :: args, opts =>
      if arg == Informal.PreviewManifest.pdfFlag then
        parseBuildOptionsCore args { opts with pdf := true }
      else if arg == Informal.PreviewManifest.pdfEngineFlag then
        match args with
        | engine :: more =>
            let engine := engine.trimAscii.toString
            if engine.isEmpty then
              .error s!"empty value after {Informal.PreviewManifest.pdfEngineFlag}"
            else
              parseBuildOptionsCore more { opts with pdf := true, pdfEngine? := some engine }
        | [] => .error s!"missing value after {Informal.PreviewManifest.pdfEngineFlag}"
      else if arg == Informal.PreviewManifest.pdfRunsFlag then
        match args with
        | raw :: more =>
            match parsePositiveNatOption Informal.PreviewManifest.pdfRunsFlag raw with
            | .ok runs => parseBuildOptionsCore more { opts with pdf := true, pdfRuns? := some runs }
            | .error err => .error err
        | [] => .error s!"missing value after {Informal.PreviewManifest.pdfRunsFlag}"
      else if arg == Informal.PreviewManifest.rosettaBundleFlag then
        if opts.rosettaBundle?.isSome then
          .error s!"{arg} may only be given once"
        else
          match Informal.PreviewManifest.parseRosettaBundleFilename args with
          | .ok (file, more) => parseBuildOptionsCore more { opts with rosettaBundle? := some file }
          | .error err => .error err
      else
        match arg, args with
        | "--verbose", args => parseBuildOptionsCore args { opts with verbose := true }
        | "--serve", args => parseBuildOptionsCore args { opts with serve := true }
        | "--port", raw :: args =>
            match parseTcpPort raw with
            | .ok port => parseBuildOptionsCore args { opts with port? := some port }
            | .error err => .error err
        | "--port", [] => .error "missing value after --port"
        | arg, _ => .error s!"unknown build option '{arg}'"

private def validateBuildOptions (opts : BuildOptions) : Except String BuildOptions :=
  if opts.port?.isSome && !opts.serve then
    .error "--port requires --serve"
  else
    .ok opts

def parseBuildOptions (args : List String) (opts : BuildOptions) : Except String BuildOptions :=
  match parseBuildOptionsCore args opts with
  | .ok opts => validateBuildOptions opts
  | .error err => .error err

structure ServeOptions where
  site : FilePath := VersoBlueprint.Vbp.defaultSite
  port? : Option Nat := none

partial def parseServeOptions : List String → ServeOptions → Except String ServeOptions
  | [], opts => .ok opts
  | "--site" :: dir :: args, opts => do
      let site ← parsePathOption "--site" dir
      parseServeOptions args { opts with site }
  | "--site" :: [], _ => .error "missing value after --site"
  | "--port" :: raw :: args, opts => do
      let port ← parseTcpPort raw
      parseServeOptions args { opts with port? := some port }
  | "--port" :: [], _ => .error "missing value after --port"
  | arg :: _, _ => .error s!"unknown serve option '{arg}'"

structure SiteOptions where
  site : FilePath := VersoBlueprint.Vbp.defaultSite
  rest : List String := []

partial def parseQuerySiteOptions (args : List String) (opts : SiteOptions := {})
    (valueOptions : List String := []) : Except String SiteOptions :=
  match args with
  | [] => .ok { opts with rest := opts.rest.reverse }
  | "--site" :: dir :: rest => do
      let site ← parsePathOption "--site" dir
      parseQuerySiteOptions rest { opts with site } valueOptions
  | "--site" :: [] => .error "missing value after --site"
  | flag :: value :: rest =>
      if valueOptions.contains flag then
        parseQuerySiteOptions rest { opts with rest := value :: flag :: opts.rest } valueOptions
      else
        let nextValueOptions :=
          if opts.rest.isEmpty then VersoBlueprint.Vbp.querySelectorValueOptions flag
          else valueOptions
        parseQuerySiteOptions (value :: rest) { opts with rest := flag :: opts.rest } nextValueOptions
  | [arg] =>
      .ok { opts with rest := (arg :: opts.rest).reverse }

private def runAttached (cmd : String) (args : Array String) : IO UInt32 := do
  let child ← IO.Process.spawn { cmd, args }
  child.wait

/-- CLI arguments forwarded to the project's `SiteBuild` function via `#blueprint_build`. -/
def siteBuildArgs (output : FilePath) (verbose : Bool) : Array String :=
  let args := #["--output", output.toString]
  if verbose then
    args ++ #["--verbose"]
  else
    args

private def pdfGeneratorArgs (opts : BuildOptions) : Array String :=
  let args := if opts.pdf then #[Informal.PreviewManifest.pdfFlag] else #[]
  let args :=
    match opts.pdfEngine? with
    | some engine => args ++ #[Informal.PreviewManifest.pdfEngineFlag, engine]
    | none => args
  match opts.pdfRuns? with
  | some runs => args ++ #[Informal.PreviewManifest.pdfRunsFlag, toString runs]
  | none => args

/-- Source of the disposable non-module wrapper file prepared by `vbp build`. -/
def siteWrapperSource (siteModule : Name) (siteDecl? : Option Name) (args : Array String) : String :=
  let escaped := args.map fun arg => (Json.str arg).compress
  let suffix := if escaped.isEmpty then "" else " " ++ String.intercalate " " escaped.toList
  match siteDecl? with
  | some siteDecl =>
      s!"import VersoBlueprint.SiteBuild\nimport {siteModule}\n#blueprint_build {siteDecl}{suffix}\n"
  | none =>
      s!"import VersoBlueprint.SiteBuild\nimport {siteModule}\n#blueprint_build default {siteModule}{suffix}\n"

private def setupFileArg? (args : Array String) : Option FilePath := do
  let idx ← args.idxOf? "--setup"
  let path ← args[idx + 1]?
  return FilePath.mk path

private def removeIfExists (path : FilePath) : IO Unit := do
  try
    if ← path.isDir then
      IO.FS.removeDirAll path
    else if ← path.pathExists then
      IO.FS.removeFile path
  catch _ =>
    pure ()

/--
Prepare a disposable non-module wrapper file through Lake's `prepareLeanCommand`,
then replace only `ModuleSetup.options` in Lake's temporary setup file with the
selected site module's `leanOptions` so library-level Blueprint options reach
capture while preserving all imports, dynamic libraries, and plugins.
-/
private def prepareSiteCommand
    (target : SiteTarget) (opts : BuildOptions) (wrapperFile : FilePath) :
    IO (IO.Process.SpawnArgs × Option FilePath) := do
  let args := siteBuildArgs opts.output opts.verbose ++ pdfGeneratorArgs opts
  let args ← match opts.rosettaBundle? with
    | some bundle => do
        let mut extra := #[Informal.PreviewManifest.rosettaBundleFlag, bundle.toString]
        for dir in ← VersoBlueprint.LakeWorkspace.sourceDirsOfWorkspace target.workspace do
          extra := extra ++ #[Informal.PreviewManifest.rosettaSourceDirFlag, dir.toString]
        for pkgTarget in ← VersoBlueprint.LakeWorkspace.packageTargetsOfWorkspace
            target.workspace (includeExes := false) (activeLibrary? := some target.library.name) do
          extra := extra ++ #[Informal.PreviewManifest.rosettaPackageTargetFlag, (toJson pkgTarget).compress]
        pure (args ++ extra)
    | none => pure args
  IO.FS.writeFile wrapperFile (siteWrapperSource target.mod.name target.siteDecl? args)
  let spawnArgs ←
    try
      target.workspace.runBuild do
        Lake.prepareLeanCommand wrapperFile #[]
    catch err =>
      let owners := competingModuleOwners target.workspace target.mod.name
      if owners.size > 1 then
        throw <| IO.userError
          s!"{err} (competing targets own module '{target.mod.name}': {String.intercalate ", " owners.toList})"
      else
        throw err
  let setupFile? := setupFileArg? spawnArgs.args
  match setupFile? with
  | none =>
      throw <| IO.userError s!"Lake did not supply a --setup file for {wrapperFile}"
  | some setupFile =>
      try
        let setup ← Lean.ModuleSetup.load setupFile
        let updated := { setup with options := target.mod.leanOptions }
        IO.FS.writeFile setupFile (toJson updated).compress
        return (spawnArgs, some setupFile)
      catch err =>
        removeIfExists setupFile
        throw err

private def runPreparedSite
    (target : SiteTarget) (spawnArgs : IO.Process.SpawnArgs)
    (extraEnv : Array (String × Option String) := #[]) : IO UInt32 := do
  try
    let child ← IO.Process.spawn { spawnArgs with env := spawnArgs.env ++ extraEnv }
    let code ← child.wait
    unless code == 0 do
      IO.eprintln s!"vbp build: site build failed with exit code {code}: {targetDisplayName target}"
    pure code
  catch err =>
    IO.eprintln s!"vbp build: site build failed: {err}"
    pure 1

private def serveScript : String := String.intercalate "\n" [
  "import functools, http.server, socketserver, sys",
  "class PreviewHandler(http.server.SimpleHTTPRequestHandler):",
  "    def send_head(self):",
  "        # Last-Modified cannot distinguish two publications in the same second.",
  "        del self.headers['If-Modified-Since']",
  "        return super().send_head()",
  "    def end_headers(self):",
  "        self.send_header('Cache-Control', 'no-cache')",
  "        super().end_headers()",
  "class ReusableTCPServer(socketserver.TCPServer):",
  "    allow_reuse_address = True",
  "mode = sys.argv[1]",
  "requested = int(sys.argv[2])",
  "directory = sys.argv[3]",
  "host = '127.0.0.1'",
  "ports = [requested] if mode == 'fixed' else [requested, 0]",
  "last_error = None",
  "for port in ports:",
  "    handler = functools.partial(PreviewHandler, directory=directory)",
  "    try:",
  "        with ReusableTCPServer((host, port), handler) as httpd:",
  "            actual = httpd.server_address[1]",
  "            print(f'Preview URL: http://{host}:{actual}/', flush=True)",
  "            httpd.serve_forever()",
  "    except OSError as exc:",
  "        last_error = exc",
  "        continue",
  "print(f'could not start preview server: {last_error}', file=sys.stderr)",
  "sys.exit(1)"
]

private def isHelpArgs : List String → Bool
  | ["--help"] | ["-h"] | ["help"] => true
  | _ => false

private def serveDirectory (htmlDir : FilePath) (port? : Option Nat)
    (missingHint : String) : IO UInt32 := do
  if !(← htmlDir.isDir) then
    let displayPath ← VersoBlueprint.Vbp.formatSiteArtifactPath htmlDir
    IO.eprintln s!"missing generated HTML directory {displayPath}; {missingHint}"
    pure 1
  else
    let mode := if port?.isSome then "fixed" else "auto"
    let port := port?.getD 8000
    runAttached "python3" #["-c", serveScript, mode, toString port, htmlDir.toString]

def build (args : List String) : IO UInt32 := do
  if isHelpArgs args then
    IO.println buildHelpText
    pure 0
  else
    match parseBuildOptions args {} with
    | .error err =>
        IO.eprintln err
        pure 2
    | .ok opts =>
        match ← resolveSiteTarget opts.site? with
        | .error err =>
            IO.eprintln err
            pure 1
        | .ok target =>
            let tmpDir ← IO.FS.createTempDir
            let setupRef ← IO.mkRef (none : Option FilePath)
            let (canonicalOutput, code) ←
              try
                let canonicalOutput ← VersoBlueprint.OutputTransaction.resolveCanonicalOutputPath opts.output
                let code ← VersoBlueprint.OutputTransaction.run canonicalOutput fun stage => do
                  -- Build site imports and prepare setup before acquiring the destination lock.
                  let wrapperFile := tmpDir / "VbpBuildWrapper.lean"
                  let spawnArgs ← try
                      let (spawnArgs, setupFile?) ← prepareSiteCommand target { opts with output := stage } wrapperFile
                      setupRef.set setupFile?
                      pure spawnArgs
                    catch error =>
                      IO.eprintln s!"vbp build: site build failed: {error}"
                      return pure 1
                  return do
                    let env ← VersoBlueprint.OutputTransaction.handoffEnv canonicalOutput stage target.workspace.root.dir
                    let siteSrcEnv := ("VBP_SITE_SOURCE_FILE", some target.mod.leanFile.toString)
                    runPreparedSite target spawnArgs #[env, siteSrcEnv]
                pure (canonicalOutput, code)
              catch err =>
                IO.eprintln s!"vbp build: {err.toString}"
                pure (opts.output, 1)
              finally
                if let some setupFile ← setupRef.get then
                  removeIfExists setupFile
                removeIfExists tmpDir
            if code != 0 then
              pure code
            else if opts.serve then
              serveDirectory (canonicalOutput / "html-multi") opts.port?
                "build did not produce html-multi output"
            else
              pure 0

def serveSite (args : List String) : IO UInt32 := do
  if isHelpArgs args then
    IO.println serveHelpText
    pure 0
  else
    match parseServeOptions args {} with
    | .error err =>
        IO.eprintln err
        pure 2
    | .ok opts =>
        let htmlDir ← VersoBlueprint.Vbp.htmlDirForSite opts.site
        serveDirectory htmlDir opts.port? "run `lake exe vbp build` first"

def query (args : List String) : IO UInt32 := do
  if isHelpArgs args then
    IO.println queryHelpText
    pure 0
  else
    match parseQuerySiteOptions args {} with
    | .error err =>
        IO.eprintln err
        pure 2
    | .ok opts =>
        match VersoBlueprint.Vbp.parseQueryPlan opts.rest with
        | .error err =>
            IO.eprintln err
            pure 2
        | .ok none =>
            printJson VersoBlueprint.Vbp.querySelectorsJson
            pure 0
        | .ok (some plan) =>
            try
              match ← plan.runOnSite opts.site with
              | .ok json =>
                  printJson json
                  pure 0
              | .error missing =>
                  printJson missing.toJson
                  pure 1
            catch err =>
              IO.eprintln err.toString
              pure 1

def main (args : List String) : IO UInt32 := do
  match args with
  | [] =>
      IO.println helpText
      pure 0
  | ["--help"] | ["-h"] =>
      IO.println helpText
      pure 0
  | "help" :: rest =>
      match rest with
      | [] =>
          IO.println helpText
          pure 0
      | [cmd] =>
          match subcommandHelpText? cmd with
          | some text =>
              IO.println text
              pure 0
          | none =>
              IO.eprintln s!"unknown command '{cmd}'"
              IO.eprintln helpText
              pure 2
      | cmd :: extra :: _ =>
          if (subcommandHelpText? cmd).isSome then
            IO.eprintln s!"unexpected help argument '{extra}'; expected 'lake exe vbp help {cmd}'"
          else
            IO.eprintln s!"unknown command '{cmd}'"
            IO.eprintln helpText
          pure 2
  | "discover" :: rest =>
      if isHelpArgs rest then
        IO.println discoverHelpText
        pure 0
      else if rest.isEmpty then
        discover
      else
        IO.eprintln "discover does not accept arguments"
        pure 2
  | "build" :: rest => build rest
  | "serve" :: rest => serveSite rest
  | "query" :: rest => query rest
  | cmd :: _ =>
      if VersoBlueprint.Vbp.hasQuerySelector cmd then
        IO.eprintln s!"unknown command '{cmd}' (did you mean 'lake exe vbp query {cmd}'?)"
      else
        IO.eprintln s!"unknown command '{cmd}'"
      IO.eprintln helpText
      pure 2

end VersoBlueprint.Vbp.Main

end

public def main (args : List String) : IO UInt32 :=
  VersoBlueprint.Vbp.Main.main args
