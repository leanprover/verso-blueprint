/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoManual
import VersoBlueprint.Rosetta.PackageTarget
import VersoBlueprint.Informal.ExternalMarkupRender

namespace Informal.PreviewManifest

open Verso.Genre Manual

def parseRenderConfigOptions (config : RenderConfig := {}) :
    List String → ReaderT ExtensionImpls IO RenderConfig
  | ("--output"::dir::more) => parseRenderConfigOptions { config with destination := dir } more
  | ("--depth"::n::more) => parseRenderConfigOptions { config with htmlDepth := n.toNat! } more

  | ("--with-tex"::more) => parseRenderConfigOptions { config with emitTeX := true } more
  | ("--without-tex"::more) => parseRenderConfigOptions { config with emitTeX := false } more

  | ("--with-html-single"::more) =>
      parseRenderConfigOptions { config with emitHtmlSingle := .immediately } more
  | ("--delay-html-single"::more) =>
    match Verso.CLI.requireFilename "--delay-html-single" more with
    | .ok f more' _ => parseRenderConfigOptions { config with emitHtmlSingle := .delay f } more'
    | .error e => throw (↑ e)
  | ("--resume-html-single"::more) =>
    match Verso.CLI.requireFilename "--resume-html-single" more with
    | .ok f more' _ => parseRenderConfigOptions { config with emitHtmlSingle := .resumeFrom f } more'
    | .error e => throw (↑ e)
  | ("--without-html-single"::more) =>
      parseRenderConfigOptions { config with emitHtmlSingle := .no } more

  | ("--with-html-multi"::more) =>
      parseRenderConfigOptions { config with emitHtmlMulti := .immediately } more
  | ("--delay-html-multi"::more) =>
    match Verso.CLI.requireFilename "--delay-html-multi" more with
    | .ok f more' _ => parseRenderConfigOptions { config with emitHtmlMulti := .delay f } more'
    | .error e => throw (↑ e)
  | ("--resume-html-multi"::more) =>
    match Verso.CLI.requireFilename "--resume-html-multi" more with
    | .ok f more' _ => parseRenderConfigOptions { config with emitHtmlMulti := .resumeFrom f } more'
    | .error e => throw (↑ e)
  | ("--without-html-multi"::more) =>
      parseRenderConfigOptions { config with emitHtmlMulti := .no } more

  | ("--with-word-count"::more) =>
    match Verso.CLI.requireFilename "--with-word-count" more with
    | .ok file more' _ => parseRenderConfigOptions { config with wordCount := some file } more'
    | .error e => throw (↑ e)
  | ("--without-word-count"::more) => parseRenderConfigOptions { config with wordCount := none } more
  | ("--draft"::more) => parseRenderConfigOptions { config with draft := true } more
  | ("--verbose"::more) => parseRenderConfigOptions { config with verbose := true } more
  | ("--remote-config"::more) =>
    match Verso.CLI.requireFilename "--remote-config" more with
    | .ok file more' _ => parseRenderConfigOptions { config with remoteConfigFile := some file } more'
    | .error e => throw (↑ e)
  | (other :: _) => throw (↑ s!"Unknown option {other}")
  | [] => pure config

def externalMarkupRenderFlag : String := "--external-markup-render"

private partial def parseExternalMarkupRenderOptions (config : Informal.ExternalMarkupRender.Config := {}) :
    List String → Except String (Informal.ExternalMarkupRender.Config × List String)
  | [] => .ok (config, [])
  | flag :: value :: more =>
      if flag == externalMarkupRenderFlag then
        match Informal.ExternalMarkupRender.Mode.parse? value with
        | some mode => parseExternalMarkupRenderOptions { config with mode } more
        | none =>
            .error s!"Unknown value for {externalMarkupRenderFlag}: {value}. Expected one of: {Informal.ExternalMarkupRender.Mode.cliValues}"
      else
        match parseExternalMarkupRenderOptions config (value :: more) with
        | .ok (config, options) => .ok (config, flag :: options)
        | .error err => .error err
  | [flag] =>
      if flag == externalMarkupRenderFlag then
        .error s!"Missing value for {externalMarkupRenderFlag}. Expected one of: {Informal.ExternalMarkupRender.Mode.cliValues}"
      else
        .ok (config, [flag])

def parseExternalMarkupRenderOptionsIO
    (config : Informal.ExternalMarkupRender.Config) (options : List String) :
    IO (Informal.ExternalMarkupRender.Config × List String) :=
  match parseExternalMarkupRenderOptions config options with
  | .ok parsed => pure parsed
  | .error err => throw <| IO.userError err

def pdfFlag : String := "--pdf"
def pdfEngineFlag : String := "--pdf-engine"
def pdfRunsFlag : String := "--pdf-runs"

structure PdfOptions where
  enabled : Bool := false
  engine : String := "lualatex"
  runs : Nat := 2
deriving Inhabited, Repr, BEq

private partial def parsePdfOptionsCore :
    List String → PdfOptions → List String → Except String (PdfOptions × List String)
  | [], opts, rest => .ok (opts, rest.reverse)
  | flag :: args, opts, rest =>
      if flag == pdfFlag then
        parsePdfOptionsCore args { opts with enabled := true } rest
      else if flag == pdfEngineFlag then
        match args with
        | engine :: more =>
            let engine := engine.trimAscii.toString
            if engine.isEmpty then
              .error s!"empty value after {pdfEngineFlag}"
            else
              parsePdfOptionsCore more { opts with enabled := true, engine } rest
        | [] => .error s!"missing value after {pdfEngineFlag}"
      else if flag == pdfRunsFlag then
        match args with
        | raw :: more =>
            match raw.toNat? with
            | some runs =>
                if runs == 0 then
                  .error s!"invalid {pdfRunsFlag} value '{raw}'; expected a positive integer"
                else
                  parsePdfOptionsCore more { opts with enabled := true, runs } rest
            | none => .error s!"invalid {pdfRunsFlag} value '{raw}'"
        | [] => .error s!"missing value after {pdfRunsFlag}"
      else
        parsePdfOptionsCore args opts (flag :: rest)

def parsePdfOptions (args : List String) : Except String (PdfOptions × List String) :=
  parsePdfOptionsCore args {} []

def rosettaBundleFlag : String := "--rosetta-bundle"
def rosettaSourceDirFlag : String := "--rosetta-source-dir"
def rosettaPackageSrcDirFlag : String := "--rosetta-package-src-dir"
def rosettaPackageTargetFlag : String := "--rosetta-package-target"

private def parseFlagFilename (flag : String) (args : List String) :
    Except String (System.FilePath × List String) :=
  match Verso.CLI.requireFilename flag args with
  | .ok file rest _ =>
      if file.trimAscii.isEmpty then
        .error s!"empty path after {flag}"
      else
        .ok (file, rest)
  | .error err => .error err

/-- Parse a filename argument for `--rosetta-bundle` using Verso's CLI rule. -/
def parseRosettaBundleFilename (args : List String) :
    Except String (System.FilePath × List String) :=
  parseFlagFilename rosettaBundleFlag args

private def parseRosettaSourceDirFilename (args : List String) :
    Except String (System.FilePath × List String) :=
  parseFlagFilename rosettaSourceDirFlag args

private def parseRosettaPackageSrcDirArg (args : List String) :
    Except String ((String × System.FilePath) × List String) :=
  match args with
  | [] => .error s!"Missing package source directory after {rosettaPackageSrcDirFlag}"
  | raw :: rest =>
      match raw.splitOn "=" with
      | pkgId :: dirHead :: dirTail =>
          let pkgId := pkgId.trimAscii.toString
          let dir := (String.intercalate "=" (dirHead :: dirTail)).trimAscii.toString
          if pkgId.isEmpty || dir.isEmpty then
            .error s!"expected '<package>=<dir>' after {rosettaPackageSrcDirFlag}, got '{raw}'"
          else
            .ok ((pkgId, System.FilePath.mk dir), rest)
      | _ => .error s!"expected '<package>=<dir>' after {rosettaPackageSrcDirFlag}, got '{raw}'"

private def parseRosettaPackageTargetArg (args : List String) :
    Except String (Informal.RosettaReplay.PackageSourceTarget × List String) :=
  match args with
  | [] => .error s!"Missing package target JSON after {rosettaPackageTargetFlag}"
  | raw :: rest => do
      let json ← Lean.Json.parse raw |>.mapError fun err =>
        s!"invalid JSON after {rosettaPackageTargetFlag}: {err}"
      let target ← Lean.fromJson? (α := Informal.RosettaReplay.PackageSourceTarget) json |>.mapError fun err =>
        s!"invalid package target after {rosettaPackageTargetFlag}: {err}"
      if target.packageId.trimAscii.isEmpty || target.dir.trimAscii.isEmpty then
        throw s!"empty packageId or dir in {rosettaPackageTargetFlag}"
      return (target, rest)

structure RosettaReplayOptions where
  bundle? : Option System.FilePath := none
  sourceDirs : Array System.FilePath := #[]
  packageSrcDirs : Array (String × System.FilePath) := #[]
  packageTargets : Array Informal.RosettaReplay.PackageSourceTarget := #[]
deriving Inhabited, Repr, BEq

private partial def parseRosettaReplayOptionsCore :
    List String → RosettaReplayOptions → List String →
    Except String (RosettaReplayOptions × List String)
  | [], opts, rest => .ok (opts, rest.reverse)
  | flag :: args, opts, rest =>
      if flag == rosettaBundleFlag then
        if opts.bundle?.isSome then
          .error s!"{rosettaBundleFlag} may only be given once"
        else
          match parseRosettaBundleFilename args with
          | .ok (file, more) => parseRosettaReplayOptionsCore more { opts with bundle? := some file } rest
          | .error err => .error err
      else if flag == rosettaSourceDirFlag then
        match parseRosettaSourceDirFilename args with
        | .ok (dir, more) =>
            parseRosettaReplayOptionsCore more { opts with sourceDirs := opts.sourceDirs.push dir } rest
        | .error err => .error err
      else if flag == rosettaPackageSrcDirFlag then
        match parseRosettaPackageSrcDirArg args with
        | .ok (entry, more) =>
            parseRosettaReplayOptionsCore more { opts with packageSrcDirs := opts.packageSrcDirs.push entry } rest
        | .error err => .error err
      else if flag == rosettaPackageTargetFlag then
        match parseRosettaPackageTargetArg args with
        | .ok (target, more) =>
            parseRosettaReplayOptionsCore more { opts with packageTargets := opts.packageTargets.push target } rest
        | .error err => .error err
      else
        parseRosettaReplayOptionsCore args opts (flag :: rest)

def parseRosettaReplayOptions (args : List String) :
    Except String (RosettaReplayOptions × List String) := do
  let (opts, rest) ← parseRosettaReplayOptionsCore args {} []
  if (!opts.sourceDirs.isEmpty || !opts.packageSrcDirs.isEmpty || !opts.packageTargets.isEmpty) &&
      opts.bundle?.isNone then
    throw s!"{rosettaSourceDirFlag} and {rosettaPackageSrcDirFlag} require {rosettaBundleFlag}"
  return (opts, rest)

def dumpSchemaFlag : String := "--dump-schema"
def dumpManifestFlag : String := "--dump-manifest"
def dumpHtmlCacheFlag : String := "--dump-html-cache"
def helpFlag : String := "--help"

def helpText : String := String.intercalate "\n" [
  "Blueprint manifest/cache options:",
  s!"  {dumpSchemaFlag}       Print the semantic manifest JSON Schema and exit.",
  s!"  {dumpManifestFlag}     Print the generated semantic manifest JSON and exit.",
  s!"  {dumpHtmlCacheFlag}  Print the generated rendered-fragment cache JSON and exit.",
  s!"  {externalMarkupRenderFlag} <mode>  Render source-backed external fragments in the cache ({Informal.ExternalMarkupRender.Mode.cliValues}; default markdown, rendered by MD4Lean with source fallback).",
  s!"  {helpFlag}              Show this help text and exit.",
  "",
  "Blueprint PDF options:",
  s!"  {pdfFlag}               Emit TeX and build pdf/main.pdf with lualatex.",
  s!"  {pdfEngineFlag} <cmd>  Use a lualatex-compatible command for PDF builds.",
  s!"  {pdfRunsFlag} <n>      Number of LaTeX passes for PDF builds, default 2.",
  "",
  "Blueprint Rosetta replay options:",
  s!"  {rosettaBundleFlag} <file>      Replay a saved Rosetta analysis bundle into foreign blocks and references.",
  s!"  {rosettaSourceDirFlag} <dir>  Additional Lean source directory for resolving authored modules during replay.",
  s!"  {rosettaPackageSrcDirFlag} <pkg>=<dir>  Package-scoped active Lean source directory mapping for replay.",
  "",
  "Standard manual rendering options:",
  "  --output <dir>",
  "  --depth <n>",
  "  --with-tex | --without-tex",
  "  --with-html-single | --delay-html-single <file> | --resume-html-single <file> | --without-html-single",
  "  --with-html-multi | --delay-html-multi <file> | --resume-html-multi <file> | --without-html-multi",
  "  --with-word-count <file> | --without-word-count",
  "  --draft",
  "  --verbose                  Show phase timing and progress diagnostics.",
  "  --remote-config <file>"
]

def stripFlag (flag : String) (args : List String) : List String :=
  args.filter (· != flag)

end Informal.PreviewManifest
