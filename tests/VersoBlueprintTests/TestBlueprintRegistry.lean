/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.PreviewManifest
import VersoBlueprint.RenderModel

open Lean Elab Command Verso.Genre.Manual

register_option blueprint.testCatalog : String := {
  defValue := ""
  descr := "Write the checked test blueprint catalog to this file"
}

register_option blueprint.testSites : String := {
  defValue := ""
  descr := "Destinations for curated sites selected in this invocation of lake lean"
}

namespace Verso.VersoBlueprintTests.TestBlueprintRegistry

/-- Imports expose just the slug and the module that owns its capture point. -/
initialize markers : SimplePersistentEnvExtension (String × Name) (Array (String × Name)) ←
  registerSimplePersistentEnvExtension {
    addEntryFn := Array.push
    addImportedFn := Array.flatten
  }

/-- The harness passes this option only to the selected source file, never to its imports. -/
def registerSite (slug : String) : CommandElabM (Option String) := do
  let owner ← getMainModule
  if (markers.getState (← getEnv)).any (·.1 == slug) then
    throwError "Duplicate test blueprint '{slug}'"
  modifyEnv fun env => markers.addEntry env (slug, owner)
  let request := blueprint.testSites.get (← getOptions)
  if request.isEmpty then return none
  let .ok (directory, slugs) := Json.parse request >>= fromJson? (α := String × Array String)
    | throwError "Expected the output directory and selected test blueprint slugs"
  unless slugs.contains slug do return none
  return some (System.FilePath.mk directory / slug).toString

/-- Capture here, before the next document can add declarations or change associations. -/
macro "#test_blueprint " slug:str doc:term : command =>
  `(run_cmd do
      if let some output ← registerSite $slug then
        let model ← liftTermElabM Informal.captureRenderModel
        let status ← Informal.PreviewManifest.blueprintMainWithPreviewData
          $doc ["--output", output] extension_impls% (model := model)
        unless status == 0 do
          throwError "Rendering test blueprint '{($slug : String)}' failed with status {status}")

end Verso.VersoBlueprintTests.TestBlueprintRegistry
