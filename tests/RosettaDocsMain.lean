/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import RosettaProverProfiles
import RosettaDocs.Blueprint
import VersoBlueprint

open Lean Verso Verso.Doc Verso.Genre.Manual Rosetta Informal.RosettaReplay

private def resolverFor (part : Part Verso.Genre.Manual) : IO VersoRosetta.SourceResolver := do
  let dirs ← defaultReplaySourceDirs #["tests"]
  IO.ofExcept (← (resolveBlueprintModuleSources dirs part).run)

private def requests : IO (Array Request) := do
  let plainResolve ← resolverFor RosettaDocs.plain.toPart
  let blueprintResolve ← resolverFor RosettaDocs.blueprintDocument.text
  let plain ← IO.ofExcept <| VersoRosetta.collect plainResolve RosettaDocs.plain.toPart
  let blueprint ← IO.ofExcept <| collectRosettaRequests blueprintResolve RosettaDocs.blueprintDocument.text
  unless plain == blueprint do throw <| IO.userError "Blueprint changed the compiled analysis requests"
  return plain

/-- Only this fixture runner creates project scaffolding, under the requested
experiment output. The reusable analyzer never writes project source. -/
private def profiles (root : System.FilePath) (rust rocq : String) : IO (Array ContextProfile) := do
  IO.FS.createDirAll root
  let root ← IO.FS.realPath root
  let rustRoot := root / "rust-values"
  IO.FS.createDirAll (rustRoot / "src")
  unless ← (rustRoot / "Cargo.toml").pathExists do
    IO.FS.writeFile (rustRoot / "Cargo.toml")
      "[package]\nname = \"rosetta-docs\"\nversion = \"0.0.0\"\nedition = \"2021\"\n[workspace]\n"
  unless ← (rustRoot / "src/lib.rs").pathExists do
    IO.FS.writeFile (rustRoot / "src/lib.rs") "// Owned analysis overlay target.\n"
  let rustProfile ← (ProverProfiles.rustProfile "rust-values" {
    client := { command := rust, root := rustRoot, timeoutMs := 60000 }
    document := "src/lib.rs"
    provenance := Json.mkObj [("profile", toJson "vbp-rust-fixture"), ("serverCommand", toJson rust)]
  }).toIO (IO.userError ∘ toString)
  let mut result := #[rustProfile]
  for key in #["rocq-names", "rocq-invalid"] do
    let rocqRoot := root / key
    IO.FS.createDirAll rocqRoot
    unless ← (rocqRoot / "_CoqProject").pathExists do
      IO.FS.writeFile (rocqRoot / "_CoqProject") "-Q . VersoDocs\n"
    unless ← (rocqRoot / "Probe.v").pathExists do
      IO.FS.writeFile (rocqRoot / "Probe.v") "(* Owned analysis overlay target. *)\n"
    let profile ← (ProverProfiles.coqProfile key {
      client := { command := rocq, root := rocqRoot, timeoutMs := 60000 }
      document := "Probe.v"
      provenance := Json.mkObj [("profile", toJson "vbp-rocq-fixture"), ("serverCommand", toJson rocq)]
    }).toIO (IO.userError ∘ toString)
    result := result.push profile
  return result

private def render (bundlePath output kind : String) : IO UInt32 := do
  let arguments := ["--output", output, "--with-html-single", "--without-html-multi", "--with-tex"]
  if kind == "blueprint" then
    let doc := RosettaDocs.blueprintDocument
    Informal.PreviewManifest.blueprintMainWithPreviewData doc.text
      (arguments ++ ["--rosetta-bundle", bundlePath])
      (extensionImpls := by exact extension_impls%) (model := doc.model)
      (rosettaSourceDirs := #["tests"])
  else if kind == "grafted" then
    let doc := RosettaDocs.graftedBlueprintDocument
    Informal.PreviewManifest.blueprintMainWithPreviewData doc.text
      (arguments ++ ["--rosetta-bundle", bundlePath])
      (extensionImpls := by exact extension_impls%) (model := doc.model)
      (rosettaSourceDirs := #["tests"])
  else if kind == "plain" then
    let bundle ← IO.ofExcept (← loadRosettaBundle bundlePath)
    let resolve ← resolverFor RosettaDocs.plain.toPart
    let text ← IO.ofExcept <| VersoRosetta.enrich resolve bundle RosettaDocs.plain.toPart
    manualMain text (extensionImpls := by exact extension_impls%) arguments
  else throw <| IO.userError "expected plain, blueprint, or grafted"

def main (args : List String) : IO UInt32 := do
  match args with
  | ["plan", output] =>
    IO.FS.writeFile output (toJson (← requests)).pretty
    return 0
  | ["analyze", output, runtimeRoot, rust, rocq] =>
    let bundle ← (analyze (← profiles runtimeRoot rust rocq) (← requests)).toIO (IO.userError ∘ toString)
    IO.FS.writeFile output (toJson bundle).pretty
    IO.println s!"Analyzed {bundle.requests.size} requests in {bundle.contexts.size} contexts"
    return 0
  | ["render", bundle, output, kind] => render bundle output kind
  | ["baseline", output] =>
    let document := RosettaDocs.blueprintDocument
    Informal.PreviewManifest.blueprintMainWithPreviewData document.text
      ["--output", output, "--with-html-single", "--without-html-multi", "--with-tex"]
      (extensionImpls := by exact extension_impls%) (model := document.model)
  | ["check", bundlePath] =>
    let bundle ← IO.ofExcept (← loadRosettaBundle bundlePath)
    let requestPlan ← requests
    for request in requestPlan do discard <| IO.ofExcept <| bundle.find request
    let request := requestPlan[0]!
    unless !(bundle.find { request with text := request.text ++ " " }).isOk do
      throw <| IO.userError "changed source accepted an obsolete snapshot"
    let some saved := bundle.requests[0]? | throw <| IO.userError "expected a nonempty analysis bundle"
    unless !({ bundle with requests := bundle.requests.push saved }.validate).isOk do
      throw <| IO.userError "duplicate snapshot identity was accepted"
    let resolve ← resolverFor RosettaDocs.plain.toPart
    let once ← IO.ofExcept <| VersoRosetta.enrich resolve bundle RosettaDocs.plain.toPart
    let twice ← IO.ofExcept <| VersoRosetta.enrich resolve bundle once
    unless toJson once == toJson twice do throw <| IO.userError "snapshot replay is not idempotent"
    IO.println "Compiled plans agree, snapshot replay matches, and changed source is rejected"
    return 0
  | _ => throw <| IO.userError "usage: rosetta-docs plan FILE | analyze FILE RUNTIME_ROOT RUST ROCQ | render BUNDLE OUTPUT plain|blueprint|grafted | check BUNDLE | baseline OUTPUT"
