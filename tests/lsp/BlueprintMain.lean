/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint
import ReplayFixture.Blueprint
import ReplayFixture.ForeignPanels
import ReplayFixture.ForeignOnly

open Lean Rosetta
open Verso.Genre.Manual
open Informal.RosettaReplay

private def fixtureLanguageId (context : String) : String :=
  if context.startsWith "rust" then "rust"
  else if context.startsWith "rocq" then "coq"
  else if context.startsWith "cpp" then "cpp"
  else if context.startsWith "isabelle" then "isabelle"
  else "fixture"

private def resolveFixtureSources (part : Verso.Doc.Part Verso.Genre.Manual)
    (srcDir : System.FilePath := ".") : IO VersoRosetta.SourceResolver := do
  let dirs ← defaultReplaySourceDirs (if srcDir == "." then #[] else #[srcDir])
  IO.ofExcept (← (resolveBlueprintModuleSources dirs part
    (packageSrcDirs := #[("RosettaReplayFixture", srcDir)])).run)

private def fixtureBundleFor (part : Verso.Doc.Part Verso.Genre.Manual)
    (srcDir : System.FilePath := ".") : IO Bundle := do
  let resolve ← resolveFixtureSources part srcDir
  let requests ← IO.ofExcept (collectRosettaRequests resolve part)
  let mut bundle : Bundle := { contexts := #[], requests := #[] }
  for request in requests do
    let languageId := fixtureLanguageId request.context
    let diagnostic : Lsp.Diagnostic := {
      range := { start := ⟨0, 0⟩, «end» := ⟨0, 1⟩ }
      message := "Saved Rosetta fixture diagnostic"
    }
    let diagnostics := if request.kind == .code then #[diagnostic] else #[]
    let queries : Array QuerySnapshot :=
      if request.kind == .reference then
        match requests.find? (fun other => other.kind == .code && other.context == request.context) with
        | some target =>
            let targetRange : Lsp.Range := { start := ⟨0, 0⟩, «end» := ⟨0, 1⟩ }
            #[{
              range := { start := ⟨0, 0⟩, «end» := ⟨0, request.text.length⟩ }
              hover := .ok (some { format := "plaintext", text := s!"Fixture hover for {request.text}" })
              definitions := .ok #[{
                uri := (target.origins[0]?.map (·.uri)).getD "file:///fixture"
                range := targetRange
                selectionRange := targetRange
              }]
              localTargets := #[target.key]
            }]
        | none => #[]
      else #[]
    bundle := { bundle with requests := bundle.requests.push {
      key := request.key, context := request.context, kind := request.kind, text := request.text,
      languageId, tokens := .ok #[], diagnostics, queries } }
    unless bundle.contexts.any (·.key == request.context) do
      bundle := { bundle with contexts := bundle.contexts.push {
        key := request.context, languageId, diagnosticCoverage := "Synthetic fixture"
        completion := .null, generatedDiagnostics := #[] } }
  return bundle

private def withCppLanguageId (bundle : Bundle) (langId : String) : Bundle :=
  { bundle with
    requests := bundle.requests.map fun r =>
      if r.context.startsWith "cpp" then { r with languageId := langId } else r
    contexts := bundle.contexts.map fun c =>
      if c.key.startsWith "cpp" then { c with languageId := langId } else c }

private def runReplayCheck (part : Verso.Doc.Part Verso.Genre.Manual) (args : List String) : IO UInt32 :=
  Informal.PreviewManifest.blueprintMainWithPreviewData { model := {} } part args
    (extensionImpls := by exact extension_impls%)
    (config := { emitTeX := true })
    (rosettaPackageSrcDirs := #[("RosettaReplayFixture", ".")])

def main (args : List String) : IO UInt32 := do
  match args with
  | ["fixture-bundle", path] =>
    IO.FS.writeFile path (toJson (← fixtureBundleFor ReplayFixture.blueprintPart)).compress
    return 0
  | ["fixture-bundle", path, srcDir] =>
    IO.FS.writeFile path (toJson (← fixtureBundleFor ReplayFixture.blueprintPart srcDir)).compress
    return 0
  | ["foreign-panels-plan", path] =>
    let part := ReplayFixture.foreignPanelsPart
    let resolve ← resolveFixtureSources part
    let requests ← IO.ofExcept (collectRosettaRequests resolve part)
    IO.FS.writeFile path (toJson requests).compress
    return 0
  | ["foreign-panels-bundle", path] =>
    let part := ReplayFixture.foreignPanelsPart
    let resolve ← resolveFixtureSources part
    let bundle ← fixtureBundleFor part
    let once ← IO.ofExcept (enrichWithRosetta resolve bundle part)
    let twice ← IO.ofExcept (enrichWithRosetta resolve bundle once)
    unless toJson once == toJson twice do
      throw <| IO.userError "Foreign-panel Rosetta enrichment is not idempotent"
    -- Verify literal "c++" languageId also matches foreign (language := "c++").
    let _ ← IO.ofExcept (enrichWithRosetta resolve (withCppLanguageId bundle "c++") part)
    -- Verify replay rejects a missing source directory.
    match ← (resolveBlueprintModuleSources #["/nonexistent-vbp-rosetta-src-dir"] part).run with
    | .ok _ =>
      throw <| IO.userError "Expected missing source directory to reject replay"
    | .error err =>
      unless (err.splitOn "cannot resolve authored source path").length > 1 do
        throw <| IO.userError s!"Unexpected missing-source-dir error: {err}"
    IO.FS.writeFile path (toJson bundle).compress
    return 0
  | ["foreign-only-bundle", path] =>
    let part := ReplayFixture.foreignOnlyPart
    let resolve ← resolveFixtureSources part
    let bundle ← fixtureBundleFor part
    let _ ← IO.ofExcept (enrichWithRosetta resolve bundle part)
    IO.FS.writeFile path (toJson bundle).compress
    return 0
  | "foreign-only" :: rest => runReplayCheck ReplayFixture.foreignOnlyPart rest
  | "foreign-panels" :: rest => runReplayCheck ReplayFixture.foreignPanelsPart rest
  | "grafted" :: rest => runReplayCheck ReplayFixture.graftedBlueprintPart rest
  | _ => runReplayCheck ReplayFixture.blueprintPart args
