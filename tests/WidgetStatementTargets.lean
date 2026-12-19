/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprintTests.BlueprintWidgetDocument

open Lean Informal Verso

set_option verso.blueprint.project "blueprintFixtures"
set_option verso.blueprint.policies "[]"

@[blueprint "placeholder"]
theorem widgetPlaceholder : True := trivial

@[blueprint "importedPlaceholder"]
theorem widgetImported : True := trivial

@[blueprint "ambiguousPlaceholder"]
theorem widgetAmbiguous : True := trivial

@[blueprint "proofOnly"]
theorem widgetProofOnly : True := trivial

-- Give the proof an explicit concept kind without introducing a statement directive.
run_cmd discard <| Environment.contribute `proofOnly { introduces := true, kind := some .theorem }

#docs (Genre.Manual) widgetTargets "Statement destinations" :=
:::::::
:::theorem "placeholder"
:::

:::proof "placeholder" (lean := "widgetPlaceholder")
The graph can visit this proof independently of the empty statement.
:::

:::theorem "ambiguousPlaceholder" (lean := "widgetAmbiguous")
:::

:::theorem "ambiguousPlaceholder"
:::

:::proof "proofOnly" (lean := "widgetProofOnly")
A proof without a statement directive.
:::
:::::::

#eval show Elab.Term.TermElabM Unit from do
  let env ← getEnv
  let .ok snapshot ← Realizations.Assessment.run | throwError "Expected a checked placeholder"
  let statements := Widget.localStatements env env.mainModule (some snapshot)
  let uri := System.Uri.pathToUri (← IO.FS.realPath (← getFileName))
  let target := fun (label : Name) (disk? : Option Widget.DiskGraphSnapshot) => do
    let some statement := statements.get? label | throwError "Missing statement for {label}"
    unless statement.blocks.isEmpty do throwError "Expected no statement body for {label}"
    let view ← Widget.statementView env uri 1 statement disk? false
    return (view.getObjVal? "source").toOption
  let state := Environment.informalExt.getState env
  let siteFor := fun (label : Name) => do
    let #[site] := state.directiveSites label `statement | throwError "Expected one statement for {label}"
    let some loc := site.location | throwError "Missing label range for {label}"
    return loc
  let localSite ← siteFor `placeholder
  let imported ← siteFor `importedPlaceholder
  let importedUri := System.Uri.pathToUri (← IO.FS.realPath "tests/VersoBlueprintTests/BlueprintWidgetDocument.lean")
  unless (state.directiveSites `placeholder `proof).size == 1 &&
      (state.directiveSites `proofOnly `statement).isEmpty &&
      (state.directiveSites `ambiguousPlaceholder `statement).size == 2 do
    throwError "Each occurrence should retain its role independently of native associations"
  let range : Lsp.Range := ⟨⟨0, 0⟩, ⟨0, 1⟩⟩
  let disk (label : Name) (path : String) : Widget.DiskGraphSnapshot := {
    locationsByKey := ({} : Std.HashMap String Data.SourceLocation).insert
      (PreviewCache.statementKey label) { path, range } }
  for saved in [none, some (disk `placeholder localSite.path)] do
    unless (← target `placeholder saved) == some (toJson (uri, localSite.range)) do
      throwError "The live empty statement should win over an old range in the same file"
  for saved in [none, some (disk `importedPlaceholder imported.path)] do
    unless (← target `importedPlaceholder saved) == some (toJson (importedUri, imported.range)) do
      throwError "Expected the imported occurrence in the chapter that registered it"
  for label in [`proofOnly, `ambiguousPlaceholder] do
    for saved in [none, some (disk label localSite.path)] do
      unless (← target label saved) == some Json.null do
        throwError "No unambiguous statement for {label}, even with a stale site"
  let chapter := "tests/VersoBlueprintTests/BlueprintWidget.lean"
  let chapterUri := System.Uri.pathToUri (← IO.FS.realPath chapter)
  unless (← target `placeholder (some (disk `placeholder chapter))) == some (toJson (chapterUri, range)) do
    throwError "Expected the generated statement outside the import closure"
  let stale := disk `placeholder ("/other/.worktrees/stale/" ++ chapter)
  unless (← target `placeholder (some stale)) == some (toJson (uri, localSite.range)) do
    throwError "An old checkout's path should not override the local placeholder"
  unless (← Widget.moduleFromSourceLocation? { localSite with path := "/other/Unavailable.lean" }).isNone do
    throwError "An external file URI should not be treated as a module name"
