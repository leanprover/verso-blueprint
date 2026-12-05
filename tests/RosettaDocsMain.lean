/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import RosettaProverProfiles
import RosettaDocs.Blueprint
import VersoBlueprintRosetta

open Lean Verso Verso.Doc Verso.Genre.Manual Rosetta

private def requests : IO (Array Request) := do
  let plain ← IO.ofExcept <| VersoRosetta.collect RosettaDocs.plain.toPart
  let blueprint ← IO.ofExcept <| VersoRosetta.collect RosettaDocs.blueprintDocument.text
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
  let rustProfile ← (ProverProfiles.rustProfile {
    client := { command := rust, root := rustRoot, timeoutMs := 60000 }
    provenance := Json.mkObj [("profile", toJson "vbp-rust-fixture"), ("serverCommand", toJson rust)]
  } "rust-values" "src/lib.rs").toIO (IO.userError ∘ toString)
  let mut result := #[rustProfile]
  for key in #["rocq-names", "rocq-invalid"] do
    let rocqRoot := root / key
    IO.FS.createDirAll rocqRoot
    unless ← (rocqRoot / "_CoqProject").pathExists do
      IO.FS.writeFile (rocqRoot / "_CoqProject") "-Q . VersoDocs\n"
    unless ← (rocqRoot / "Probe.v").pathExists do
      IO.FS.writeFile (rocqRoot / "Probe.v") "(* Owned analysis overlay target. *)\n"
    let profile ← (ProverProfiles.coqProfile {
      client := { command := rocq, root := rocqRoot, timeoutMs := 60000 }
      provenance := Json.mkObj [("profile", toJson "vbp-rocq-fixture"), ("serverCommand", toJson rocq)]
    } key "Probe.v").toIO (IO.userError ∘ toString)
    result := result.push profile
  return result

private def loadBundle (path : String) : IO Bundle := do
  let bundle ← IO.ofExcept <| Json.parse (← IO.FS.readFile path) >>= fromJson? (α := Bundle)
  IO.ofExcept bundle.validate
  return bundle

/-- Reuse exact compiled requests on separate pages and include one twice.
The logical analysis plan remains five requests; render occurrences are distinct. -/
private def navigationPart : IO (Part Verso.Genre.Manual) := do
  let plan ← requests
  let blocks : Array (Verso.Doc.Block Verso.Genre.Manual) := plan.filterMap fun request =>
    if request.kind == .code then some (.other (VersoRosetta.Block.lspCode request) #[]) else none
  let references : Array (Verso.Doc.Block Verso.Genre.Manual) := plan.filterMap fun request =>
    if request.kind == .reference then
      some (.para #[.other (VersoRosetta.Inline.lspReference request) #[]]) else none
  let page : String → Array (Verso.Doc.Block Verso.Genre.Manual) → Part Verso.Genre.Manual := fun name content => Part.mk #[.text name] name
    (some { file := some name, htmlSplit := .default }) content #[]
  let repeated := blocks.extract 0 1
  return Part.mk #[.text "Rosetta navigation"] "Rosetta navigation" none #[] #[
    page "definitions" blocks, page "references" references, page "repeated" repeated]

private def render (bundlePath output kind : String) : IO UInt32 := do
  let arguments := ["--output", output, "--with-html-single", "--without-html-multi", "--with-tex"]
  if kind == "blueprint" then
    Informal.blueprintMainWithRosetta RosettaDocs.blueprintDocument
      (arguments ++ ["--rosetta-bundle", bundlePath])
  else if kind == "grafted" then
    Informal.blueprintMainWithRosetta RosettaDocs.graftedBlueprintDocument
      (arguments ++ ["--rosetta-bundle", bundlePath])
  else if kind == "navigation" then
    let text ← IO.ofExcept <| VersoRosetta.enrich (← loadBundle bundlePath) (← navigationPart)
    manualMain text (extensionImpls := by exact extension_impls%)
      ["--output", output, "--with-html-single", "--with-html-multi", "--without-tex"]
  else if kind == "plain" then
    let text ← IO.ofExcept <| VersoRosetta.enrich (← loadBundle bundlePath) RosettaDocs.plain.toPart
    manualMain text (extensionImpls := by exact extension_impls%) arguments
  else throw <| IO.userError "expected plain, blueprint, grafted or navigation"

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
    let bundle ← loadBundle bundlePath
    let requestPlan ← requests
    for request in requestPlan do discard <| IO.ofExcept <| bundle.find request
    let request := requestPlan[0]!
    unless !(bundle.find { request with text := request.text ++ " " }).isOk do
      throw <| IO.userError "changed source accepted an obsolete snapshot"
    let some saved := bundle.requests[0]? | throw <| IO.userError "expected a nonempty analysis bundle"
    unless !({ bundle with requests := bundle.requests.push saved }.validate).isOk do
      throw <| IO.userError "duplicate snapshot identity was accepted"
    let once ← IO.ofExcept <| VersoRosetta.enrich bundle RosettaDocs.plain.toPart
    let twice ← IO.ofExcept <| VersoRosetta.enrich bundle once
    unless toJson once == toJson twice do throw <| IO.userError "snapshot replay is not idempotent"
    IO.println "Compiled plans agree, snapshot replay matches, and changed source is rejected"
    return 0
  | _ => throw <| IO.userError "usage: rosetta-docs plan FILE | analyze FILE RUNTIME_ROOT RUST ROCQ | render BUNDLE OUTPUT plain|blueprint|grafted|navigation | check BUNDLE | baseline OUTPUT"
