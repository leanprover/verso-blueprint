/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lake
import VersoBlueprint.LakeWorkspace

/-!
Real Lake workspace guard for the `VersoBlueprint` library split.
Runs via `scripts/lean-low-priority lake lean tests/integration/check_lake_library_ownership.lean`.

Exercises Lake's actual loaded workspace (`getModuleArray`, `findModule?`,
`LeanLib.isPlugin`, `LeanLib.libName`, `defaultTargets`, and `lib.config.needs`)
rather than regex-parsing `lakefile.lean`:
1. Every `.lean` file under `src/VersoBlueprint` (+ `src/VersoBlueprint.lean`)
   maps uniquely via both `lib.getModuleArray` and `ws.findModule?` to its
   expected Lake library (`VersoBlueprint` facade owns only `VersoBlueprint`).
2. Every production plugin library satisfies `lib.isPlugin`, `roots.size == 1`,
   `lib.libName == mkModuleInitializationStem lib.roots[0]! lib.pkg.id?`, and
   `precompileLibrary` and `platformIndependent`, without `precompileModules`.
3. Zero `*Laws` modules appear in any `@[default_target]` library; all `*Laws`
   modules live in non-default, non-precompiled `VersoBlueprintLaws`.
4. Embedded asset `needs` stay isolated to their owning libraries
   (`VersoBlueprintSiteAssets` owns only its 4 leaf asset modules).
5. Each `VersoBlueprintVir*Resources` library keeps its direct `:virResourcePack`
   `PartialBuildKey` entry in `lib.config.needs`, matching upstream `lean_vir`'s
   `needsResourcePack` cycle detector.
-/

open Lean System Lake
open VersoBlueprint.LakeWorkspace

private partial def collectLeanModules (srcRoot dir : FilePath) (prefixName : Name) :
    IO (Array Name) := do
  let mut out : Array Name := #[]
  for entry in ← dir.readDir do
    let path := entry.path
    if ← path.isDir then
      let sub ← collectLeanModules srcRoot path (.str prefixName entry.fileName)
      out := out ++ sub
    else if path.extension == some "lean" then
      let some stem := path.fileStem
        | throw <| IO.userError s!"Missing file stem for {path}"
      out := out.push (.str prefixName stem)
  return out

private def sortedNames (names : Array Name) : Array Name :=
  names.qsort (fun a b => a.toString < b.toString)

private def isLawModule (mod : Name) : Bool :=
  mod.toString.endsWith "Laws"

private def libHasNeedKey (lib : LeanLib) (needle : String) : Bool :=
  lib.config.needs.any fun key => key.toString == needle || key.toString.endsWith s!":{needle}"

/-- Exact mirror of `lean_vir/lakefile.lean:needsResourcePack`. -/
private def needsResourcePack (lib : LeanLib) (mod : Lake.Module) : Bool :=
  lib.config.needs.any fun
    | .facet (.module name) facet =>
        facet == `virResourcePack && name == mod.name && lib.pkg.keyName == mod.pkg.keyName
    | .packageModuleFacet pkg name facet =>
        facet == `virResourcePack && name == mod.name &&
          (pkg == mod.pkg.keyName || pkg == mod.pkg.baseName)
    | _ => false

private def requireLib (pkg : Package) (libName : Name) : IO LeanLib := do
  let some lib := pkg.findLeanLib? libName
    | throw <| IO.userError s!"Missing expected Lake library `{libName}`"
  return lib

#eval show IO Unit from do
  let ws ← match ← loadWorkspace (some ".") with
    | .ok ws => pure ws
    | .error err => throw <| IO.userError s!"Failed to load Lake workspace: {err}"
  let pkg := ws.root

  -- 1. Collect every production `.lean` file under `src/VersoBlueprint` (+ `src/VersoBlueprint.lean`).
  let srcRoot : FilePath := "src"
  let mut diskMods := #[`VersoBlueprint]
  diskMods := diskMods ++ (← collectLeanModules srcRoot (srcRoot / "VersoBlueprint") `VersoBlueprint)
  diskMods := sortedNames diskMods

  let partitionLibNames : Array Name := #[
    `VersoBlueprint,
    `VersoBlueprintAuthoring,
    `VersoBlueprintLaws,
    `VersoBlueprintWidget,
    `VersoBlueprintCliSupport,
    `VersoBlueprintSite,
    `VersoBlueprintSiteAssets,
    `VersoBlueprintHtmlId,
    `VersoBlueprintRuntime,
    `VersoBlueprintLakeWorkspace,
    `VersoBlueprintRosettaAnalysis
  ]

  let explicitGlobLibs : Array Name := #[
    `VersoBlueprint,
    `VersoBlueprintAuthoring,
    `VersoBlueprintLaws,
    `VersoBlueprintWidget,
    `VersoBlueprintCliSupport,
    `VersoBlueprintSite,
    `VersoBlueprintSiteAssets
  ]

  -- Check `lib.getModuleArray` across the partitioned libraries (zero overlaps,
  -- and every enumerated module resolves back to its own library via `ws.findModule?`).
  let mut globOwners : Std.HashMap Name (Array Name) := {}
  let mut libModsMap : Std.HashMap Name (Array Name) := {}
  for libName in partitionLibNames do
    let lib ← requireLib pkg libName
    let mods ← lib.getModuleArray
    let modNames := sortedNames (mods.map (·.name))
    libModsMap := libModsMap.insert libName modNames
    for mod in mods do
      let prev := globOwners.getD mod.name #[]
      globOwners := globOwners.insert mod.name (prev.push libName)

  let mut issues : Array String := #[]
  for (modName, claimed) in globOwners.toList do
    if claimed.size != 1 then
      issues := issues.push s!"{modName}: duplicate getModuleArray owners = {claimed.toList}"
  for modName in diskMods do
    match ws.findModule? modName with
    | none =>
        issues := issues.push s!"{modName}: ws.findModule? returned none"
    | some resolved =>
        let ownerLib := resolved.lib.name
        unless partitionLibNames.contains ownerLib do
          issues := issues.push s!"{modName}: ws.findModule? resolved to unexpected library `{ownerLib}`"
        let claimed := globOwners.getD modName #[]
        if explicitGlobLibs.contains ownerLib then
          if claimed != #[ownerLib] then
            issues := issues.push
              s!"{modName}: ws.findModule? -> `{ownerLib}`, but getModuleArray owners = {claimed.toList}"
        else if !claimed.isEmpty && claimed != #[ownerLib] then
          issues := issues.push
            s!"{modName}: ws.findModule? -> `{ownerLib}`, but getModuleArray owners = {claimed.toList}"
  unless issues.isEmpty do
    throw <| IO.userError s!"Lake module ownership mismatch:\n{"\n".intercalate issues.toList}"

  -- Verify `VersoBlueprint.LakeWorkspace.ReadConfig` is NOT compiled by `getModuleArray`
  -- (it is a standalone `--run` script loaded via `include_str`), while `ws.findModule?`
  -- still maps it to `VersoBlueprintLakeWorkspace` rather than the `VersoBlueprint` facade.
  if (globOwners.getD `VersoBlueprint.LakeWorkspace.ReadConfig #[]).size != 0 then
    throw <| IO.userError "VersoBlueprint.LakeWorkspace.ReadConfig must not be compiled in any library's getModuleArray"
  match ws.findModule? `VersoBlueprint.LakeWorkspace.ReadConfig with
  | some m =>
      unless m.lib.name == `VersoBlueprintLakeWorkspace do
        throw <| IO.userError s!"ReadConfig resolved to `{m.lib.name}` instead of VersoBlueprintLakeWorkspace"
  | none =>
      throw <| IO.userError "ws.findModule? did not locate VersoBlueprint.LakeWorkspace.ReadConfig"

  -- Facade owns ONLY `VersoBlueprint`.
  let facadeMods := libModsMap.getD `VersoBlueprint #[]
  unless facadeMods == #[`VersoBlueprint] do
    throw <| IO.userError s!"VersoBlueprint facade must own only `VersoBlueprint`, got {facadeMods.toList}"

  -- Narrow asset carrier owns ONLY the 4 leaf asset modules.
  let expectedSiteAssetsMods := sortedNames #[
    `VersoBlueprint.Commands.GraphvizBundle,
    `VersoBlueprint.Site.Assets,
    `VersoBlueprint.Site.BrowserAssets,
    `VersoBlueprint.Site.EmbeddedAssets
  ]
  let siteAssetsMods := libModsMap.getD `VersoBlueprintSiteAssets #[]
  unless siteAssetsMods == expectedSiteAssetsMods do
    throw <| IO.userError
      s!"VersoBlueprintSiteAssets must own exactly {expectedSiteAssetsMods.toList}, got {siteAssetsMods.toList}"

  -- 2. Verify real Lake plugin status, single root, stem match, and precompilation.
  let pluginLibNames : Array Name := #[
    `VersoBlueprint,
    `VersoBlueprintAuthoring,
    `VersoBlueprintWidget,
    `VersoBlueprintCliSupport,
    `VersoBlueprintSite,
    `VersoBlueprintSiteAssets
  ]
  for libName in pluginLibNames do
    let lib ← requireLib pkg libName
    unless lib.roots.size == 1 do
      throw <| IO.userError s!"Plugin library `{libName}` must have 1 root, got {lib.roots.toList}"
    let expectedStem := Lean.mkModuleInitializationStem lib.roots[0]! lib.pkg.id?
    unless lib.libName == expectedStem do
      throw <| IO.userError
        s!"Plugin library `{libName}` libName `{lib.libName}` != expected stem `{expectedStem}`"
    unless lib.isPlugin do
      throw <| IO.userError s!"Library `{libName}` failed Lake `LeanLib.isPlugin`"
    unless lib.shouldPrecompile do
      throw <| IO.userError s!"Plugin library `{libName}` must have `precompileLibrary := true`"
    if lib.precompileModules || lib.config.platformIndependent != some true then
      throw <| IO.userError s!"Plugin library `{libName}` must keep native code out of rebuild keys: \
        use `platformIndependent := some true` and leave `precompileModules` unset"

  -- 3. Verify zero `*Laws` modules in `@[default_target]` libraries and full isolation in `VersoBlueprintLaws`.
  let lawsLib ← requireLib pkg `VersoBlueprintLaws
  if pkg.defaultTargets.contains `VersoBlueprintLaws then
    throw <| IO.userError "`VersoBlueprintLaws` must not be a `@[default_target]`"
  if lawsLib.shouldPrecompile then
    throw <| IO.userError "`VersoBlueprintLaws` must not be precompiled"
  let diskLaws := diskMods.filter isLawModule
  unless diskLaws.size >= 12 do
    throw <| IO.userError s!"Expected at least 12 *Laws modules under src/VersoBlueprint, found {diskLaws.size}"
  let lawsMods := libModsMap.getD `VersoBlueprintLaws #[]
  unless lawsMods == diskLaws do
    throw <| IO.userError s!"VersoBlueprintLaws mismatch: expected {diskLaws.toList}, got {lawsMods.toList}"
  for targetName in pkg.defaultTargets do
    if let some defaultLib := pkg.findLeanLib? targetName then
      let mods ← defaultLib.getModuleArray
      let leaked := mods.map (·.name) |>.filter isLawModule
      unless leaked.isEmpty do
        throw <| IO.userError
          s!"Default target library `{targetName}` leaked *Laws modules: {leaked.toList}"

  -- 4. Verify real `lib.config.needs` isolation across split libraries.
  let authoringLib ← requireLib pkg `VersoBlueprintAuthoring
  unless libHasNeedKey authoringLib "mathLintWorkerJs" &&
      libHasNeedKey authoringLib "lakeConfigReader" &&
      !libHasNeedKey authoringLib "embeddedBlueprintAssets" &&
      !libHasNeedKey authoringLib "blueprintMathJs" &&
      !libHasNeedKey authoringLib "widgetHostJs" do
    throw <| IO.userError
      s!"Unexpected VersoBlueprintAuthoring needs: {authoringLib.config.needs.map (·.toString) |>.toList}"

  let widgetLib ← requireLib pkg `VersoBlueprintWidget
  unless libHasNeedKey widgetLib "widgetHostJs" &&
      !libHasNeedKey widgetLib "embeddedBlueprintAssets" &&
      !libHasNeedKey widgetLib "blueprintMathJs" do
    throw <| IO.userError
      s!"Unexpected VersoBlueprintWidget needs: {widgetLib.config.needs.map (·.toString) |>.toList}"

  let facadeLib ← requireLib pkg `VersoBlueprint
  unless facadeLib.config.needs.isEmpty do
    throw <| IO.userError
      s!"VersoBlueprint facade must have empty needs, got {facadeLib.config.needs.map (·.toString) |>.toList}"

  let siteLib ← requireLib pkg `VersoBlueprintSite
  unless siteLib.config.needs.isEmpty do
    throw <| IO.userError
      s!"VersoBlueprintSite must have empty needs (assets live in VersoBlueprintSiteAssets), got {siteLib.config.needs.map (·.toString) |>.toList}"

  let siteAssetsLib ← requireLib pkg `VersoBlueprintSiteAssets
  unless libHasNeedKey siteAssetsLib "embeddedBlueprintAssets" &&
      libHasNeedKey siteAssetsLib "blueprintMathJs" do
    throw <| IO.userError
      s!"Unexpected VersoBlueprintSiteAssets needs: {siteAssetsLib.config.needs.map (·.toString) |>.toList}"

  -- 5. Verify VIR resource libraries preserve direct `:virResourcePack` needs for upstream cycle detection.
  let virChecks : Array (Name × Array Name) := #[
    (`VersoBlueprintVirResources, #[`VersoBlueprintVir.Program]),
    (`VersoBlueprintVirWidgetResources, #[`VersoBlueprintVir.Widget.Program, `VersoBlueprintVir.Widget.Preview]),
    (`VersoBlueprintVirClientResources, #[`VersoBlueprintVirClientTests.Program])
  ]
  for (resLibName, progModNames) in virChecks do
    let resLib ← requireLib pkg resLibName
    for progModName in progModNames do
      let some progMod := ws.findModule? progModName
        | throw <| IO.userError s!"Missing VIR program module `{progModName}`"
      unless needsResourcePack resLib progMod do
        throw <| IO.userError
          s!"Library `{resLibName}` is missing direct `{progModName}:virResourcePack` need required by lean_vir cycle detection"

  IO.println s!"[lake-ownership] OK: {diskMods.size} modules partitioned across {partitionLibNames.size} libraries, {pluginLibNames.size} plugins verified, {diskLaws.size} law modules isolated, VIR cycle-detection needs intact."
