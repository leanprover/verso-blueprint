/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.LakeWorkspace
import VersoBlueprint.Vbp
import Lake.CLI.Actions

open Lean
open System

namespace VersoBlueprint.Vbp.Main

private def discoverUsageLine : String :=
  "lake exe vbp discover"

private def buildUsageLine : String :=
  "lake exe vbp build [--output <dir>] [--pdf] [--verbose] [--serve] [--port <n>] [--rosetta-bundle <file>]"

private def serveUsageLine : String :=
  "lake exe vbp serve [--site <dir>] [--port <n>]"

private def queryUsageLine : String :=
  "lake exe vbp query [--site <dir>] <selector>"

private def checkUsageLine : String :=
  "lake exe vbp check [--site <dir>]"

private def mainCommandLines : List String := [
  discoverUsageLine,
  buildUsageLine,
  serveUsageLine,
  queryUsageLine,
  checkUsageLine
]

private def defaultHelpLines : List String := [
  "build writes _out/site",
  "--pdf builds _out/site/pdf/main.pdf from the generated TeX",
  "--verbose shows Blueprint generation phase progress during build",
  "serve serves _out/site/html-multi without rebuilding",
  "query and check read _out/site",
  "--serve serves the generated html-multi directory after a successful build",
  "--serve --port <n> serves on a fixed port"
]

private def buildOptionLines : List String := [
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
  "Prints compact JSON describing the Lake package, generator entry point,",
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

def checkHelpText : String := String.intercalate "\n" <|
  [
  "vbp check - audit persisted Verso Blueprint generated output",
  "",
  "Usage:",
  indentHelpLine checkUsageLine,
  "",
  "Options:"
  ] ++ siteOptionLines.map indentHelpLine

def subcommandHelpText? : String → Option String
  | "discover" => some discoverHelpText
  | "build" => some buildHelpText
  | "serve" => some serveHelpText
  | "query" => some queryHelpText
  | "check" => some checkHelpText
  | _ => none

private def printJson (json : Json) : IO Unit :=
  IO.println json.compress

private def firstToken? (text : String) : Option String :=
  text.trimAscii.toString.splitOn " " |>.filter (!·.isEmpty) |>.head?

def conventionalGeneratorFiles (packageName : String) : Array FilePath :=
  #[FilePath.mk s!"{packageName}Main.lean", FilePath.mk "Main.lean", FilePath.mk "BlueprintMain.lean"]

def generatorModuleFromFile (path : FilePath) : String :=
  let text := path.toString
  let text :=
    if text.endsWith ".lean" then
      (text.dropEnd ".lean".length).toString
    else
      text
  text.replace "/" "."

private structure GeneratorContext where
  workspace : Lake.Workspace
  generatorFile : FilePath

private def lineImportModule? (line : String) : Option String :=
  let line := line.trimAscii.toString
  if line.startsWith "import " then
    firstToken? ((line.drop "import ".length).toString)
  else
    none

private def docModule? (text : String) : Option String :=
  text.splitOn "\n" |>.findSome? fun line =>
    match line.splitOn "%doc " with
    | _ :: after :: _ =>
      firstToken? (after.replace ")" " ")
    | _ => none

private def isBlueprintModuleImport (mod : String) : Bool :=
  mod == "Blueprint" || mod.endsWith ".Blueprint"

def topLevelBlueprintModuleFromSource? (text : String) : Option String :=
  docModule? text <|>
    (text.splitOn "\n" |>.filterMap lineImportModule? |>.find? isBlueprintModuleImport)

private def topLevelBlueprintModule? (cwd generator : FilePath) : IO (Option String) := do
  if !(← (cwd / generator).pathExists) then
    pure none
  else
    let text ← IO.FS.readFile (cwd / generator)
    pure (topLevelBlueprintModuleFromSource? text)

private def pathString (path : FilePath) : String :=
  path.toString

private def rootLeanFiles (cwd : FilePath) : IO (Array FilePath) := do
  let mut files := #[]
  for entry in ← cwd.readDir do
    let name := entry.path.fileName.getD ""
    if name != "lakefile.lean" && name.endsWith ".lean" then
      files := files.push (FilePath.mk name)
  pure <| files.qsort (fun left right => pathString left < pathString right)

private def looksLikeBlueprintGenerator (cwd file : FilePath) : IO Bool := do
  try
    let text ← IO.FS.readFile (cwd / file)
    pure <|
      text.contains "def main" &&
        (text.contains "blueprintMain" || text.contains "PreviewManifest")
  catch _ =>
    pure false

private partial def firstGeneratorLikeFile? (cwd : FilePath) : List FilePath → IO (Option FilePath)
  | [] => pure none
  | file :: rest => do
      if ← looksLikeBlueprintGenerator cwd file then
        pure (some file)
      else
        firstGeneratorLikeFile? cwd rest

private def findGeneratorFile? (cwd : FilePath) (packageName : String) : IO (Option FilePath) := do
  match ← firstGeneratorLikeFile? cwd (conventionalGeneratorFiles packageName).toList with
  | some file => pure (some file)
  | none =>
      let rootFiles ← rootLeanFiles cwd
      firstGeneratorLikeFile? cwd rootFiles.toList

private def generatorContext : IO (Except String GeneratorContext) := do
  let cwd ← IO.currentDir
  match ← VersoBlueprint.LakeWorkspace.loadWorkspace with
  | .error err => pure (.error err)
  | .ok workspace =>
      let packageName := workspace.root.prettyName
      match ← findGeneratorFile? cwd packageName with
      | none =>
          let candidates :=
            String.intercalate ", " ((conventionalGeneratorFiles packageName).toList.map pathString)
          pure (.error s!"could not find a Blueprint generator entry point; expected one of {candidates} or a root-level Lean file with `def main` using VersoBlueprint.PreviewManifest")
      | some generatorFile =>
          pure (.ok {
            workspace,
            generatorFile
          })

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
  let context? ← generatorContext
  let (packageName?, generator?, discoveryErrors) :=
    match context? with
    | .ok context =>
        (some context.workspace.root.prettyName, some context.generatorFile, #[])
    | .error err => (none, none, #[err])
  let generatorModule? := generator?.map generatorModuleFromFile
  let topLevel? ←
    match generator? with
    | none => pure none
    | some generator => topLevelBlueprintModule? cwd generator
  let chapters ← chapterCandidates cwd packageName?
  let manifestPath ← VersoBlueprint.Vbp.manifestPathForSite VersoBlueprint.Vbp.defaultSite
  let cachePath ← VersoBlueprint.Vbp.htmlCachePathForSite VersoBlueprint.Vbp.defaultSite
  printJson <| VersoBlueprint.Vbp.responseJson [
    ("projectRoot", Json.str cwd.toString),
    ("packageName", packageName?.map Json.str |>.getD Json.null),
    ("generatorModule", generatorModule?.map Json.str |>.getD Json.null),
    ("generator", generator?.map (Json.str ∘ pathString) |>.getD Json.null),
    ("topLevelBlueprintModuleGuess", topLevel?.map Json.str |>.getD Json.null),
    ("defaultOutput", Json.str VersoBlueprint.Vbp.defaultOutput.toString),
    ("manifest", Json.str manifestPath.toString),
    ("htmlCache", Json.str cachePath.toString),
    ("chapterCandidateGuesses", Json.arr (chapters.map Json.str)),
    ("discoveryErrors", Json.arr (discoveryErrors.map Json.str))
  ]
  pure 0

structure BuildOptions where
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

private partial def parseBuildOptionsCore : List String → BuildOptions → Except String BuildOptions
  | [], opts => .ok opts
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

partial def parseSiteOptions : List String → SiteOptions → Except String SiteOptions
  | [], opts => .ok { opts with rest := opts.rest.reverse }
  | "--site" :: dir :: args, opts => do
      let site ← parsePathOption "--site" dir
      parseSiteOptions args { opts with site }
  | "--site" :: [], _ => .error "missing value after --site"
  | arg :: args, opts => parseSiteOptions args { opts with rest := arg :: opts.rest }

partial def parseQuerySiteOptions (args : List String) (opts : SiteOptions := {})
    (valueOptions : List String := []) : Except String SiteOptions :=
  match args with
  | [] => .ok { opts with rest := opts.rest.reverse }
  | "--" :: label :: rest =>
      if opts.rest.getLast? == some "frontier" then
        parseQuerySiteOptions rest { opts with rest := label :: "--" :: opts.rest } valueOptions
      else
        parseQuerySiteOptions (label :: rest) { opts with rest := "--" :: opts.rest } valueOptions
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

/--
Run a generator through Lake's Lean setup.

The raw environment-wrapped Lean interpreter form does not load package native
libraries such as MD4Lean. `Lake.prepareLeanCommand` is the preparation step
behind `lake lean`; it builds the generator's imports, constructs the required
module setup, and loads package native libraries while reusing the workspace
that VBP already loaded for project discovery.
-/
def generatorLeanArgs (generatorFile output : FilePath) (verbose : Bool) : Array String :=
  let args := #["--run", generatorFile.toString, "--output", output.toString]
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

private def prepareGeneratorCommand
    (context : GeneratorContext) (opts : BuildOptions) : IO IO.Process.SpawnArgs := do
  let args := generatorLeanArgs context.generatorFile opts.output opts.verbose ++ pdfGeneratorArgs opts
  let args ← match opts.rosettaBundle? with
    | some bundle => do
        let mut extra := #[Informal.PreviewManifest.rosettaBundleFlag, bundle.toString]
        for dir in ← VersoBlueprint.LakeWorkspace.sourceDirsOfWorkspace context.workspace do
          extra := extra ++ #[Informal.PreviewManifest.rosettaSourceDirFlag, dir.toString]
        for target in ← VersoBlueprint.LakeWorkspace.packageTargetsOfWorkspace
            context.workspace (activeExeFile? := some context.generatorFile) do
          extra := extra ++ #[Informal.PreviewManifest.rosettaPackageTargetFlag, (toJson target).compress]
        pure (args ++ extra)
    | none => pure args
  context.workspace.runBuild do
    Lake.prepareLeanCommand context.generatorFile args

private def runPreparedGenerator
    (generatorFile : FilePath) (spawnArgs : IO.Process.SpawnArgs)
    (extraEnv : Array (String × Option String) := #[]) : IO UInt32 := do
  try
    let child ← IO.Process.spawn { spawnArgs with env := spawnArgs.env ++ extraEnv }
    let code ← child.wait
    unless code == 0 do
      IO.eprintln s!"vbp build: generator run failed with exit code {code}: {generatorFile}"
    pure code
  catch err =>
    IO.eprintln s!"vbp build: generator run failed: {err}"
    pure 1

private def serveScript : String := String.intercalate "\n" [
  "import functools, http.server, socketserver, sys",
  "class ReusableTCPServer(socketserver.TCPServer):",
  "    allow_reuse_address = True",
  "mode = sys.argv[1]",
  "requested = int(sys.argv[2])",
  "directory = sys.argv[3]",
  "host = '127.0.0.1'",
  "ports = [requested] if mode == 'fixed' else [requested, 0]",
  "last_error = None",
  "for port in ports:",
  "    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=directory)",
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
        match ← generatorContext with
        | .error err =>
            IO.eprintln err
            pure 1
        | .ok context =>
            let (canonicalOutput, code) ←
              try
                let canonicalOutput ← VersoBlueprint.Vbp.resolveCanonicalOutputPath opts.output
                -- Prepare the Lean command (building generator imports) before acquiring
                -- the output lock so compilation cannot deadlock against an import that
                -- acquires a build lock for an unrelated destination.
                let spawnArgs? ←
                  try
                    pure (some (← prepareGeneratorCommand context { opts with output := canonicalOutput }))
                  catch err =>
                    IO.eprintln s!"vbp build: generator run failed: {err}"
                    pure none
                let some spawnArgs := spawnArgs?
                  | pure (canonicalOutput, 1)
                let lockDir ← VersoBlueprint.Vbp.defaultBuildLockDir
                let code ← VersoBlueprint.Vbp.withBuildOutputLock lockDir canonicalOutput do
                  let destKey ← VersoBlueprint.Vbp.canonicalOutputPathKey canonicalOutput
                  let pid ← IO.Process.getPID
                  let handoffPath := lockDir / s!"{destKey}.{pid}.handoff.json"
                  VersoBlueprint.Vbp.writeRouteHandoff handoffPath {
                    lockedDestination := canonicalOutput.toString
                  }
                  try
                    let code ← runPreparedGenerator context.generatorFile spawnArgs
                      #[(VersoBlueprint.Vbp.routeHandoffEnvVar, some handoffPath.toString)]
                    if code != 0 then
                      pure code
                    else
                      let handoff ← VersoBlueprint.Vbp.readRouteHandoff handoffPath
                      if handoff.lockedDestination != canonicalOutput.toString then
                        throw <| IO.userError
                          s!"route handoff destination mismatch: expected '{canonicalOutput}', got '{handoff.lockedDestination}'"
                      if handoff.emittedMultiHtml then
                        let previousRoutes ← VersoBlueprint.Vbp.loadCommittedOwnedHtmlRoutes canonicalOutput
                        let pruned ← VersoBlueprint.Vbp.commitRetiredAndOwnedHtmlRoutes
                          canonicalOutput (canonicalOutput / "html-multi") previousRoutes
                        if opts.verbose && !pruned.isEmpty then
                          IO.eprintln s!"Pruned {pruned.size} retired generated HTML route(s): {String.intercalate ", " pruned.toList}"
                      pure 0
                  finally
                    let _ ← (VersoBlueprint.Vbp.removeRouteHandoffIfExists handoffPath).toBaseIO
                pure (canonicalOutput, code)
              catch err =>
                IO.eprintln s!"vbp build: {err.toString}"
                pure (opts.output, 1)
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
              let manifest ← VersoBlueprint.Vbp.readManifestForQuery opts.site
              printJson (plan.run manifest)
              pure 0
            catch err =>
              IO.eprintln err.toString
              pure 1

def check (args : List String) : IO UInt32 := do
  if isHelpArgs args then
    IO.println checkHelpText
    pure 0
  else
    match parseSiteOptions args {} with
    | .error err =>
        IO.eprintln err
        pure 2
    | .ok opts =>
        unless opts.rest.isEmpty do
          IO.eprintln s!"unexpected check argument '{opts.rest.head!}'; check accepts only --site <dir>"
          return 2
        try
          let data ← VersoBlueprint.Vbp.readPersistedGeneratedData opts.site
          let errors := VersoBlueprint.Vbp.checkGeneratedData data ++
            (← VersoBlueprint.Vbp.checkHtmlRoutes opts.site)
          printJson (VersoBlueprint.Vbp.checkJsonFromErrors data errors)
          if errors.isEmpty then pure 0 else pure 1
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
  | "check" :: rest => check rest
  | cmd :: _ =>
      if VersoBlueprint.Vbp.hasQuerySelector cmd then
        IO.eprintln s!"unknown command '{cmd}' (did you mean 'lake exe vbp query {cmd}'?)"
      else
        IO.eprintln s!"unknown command '{cmd}'"
      IO.eprintln helpText
      pure 2

end VersoBlueprint.Vbp.Main

def main (args : List String) : IO UInt32 :=
  VersoBlueprint.Vbp.Main.main args
