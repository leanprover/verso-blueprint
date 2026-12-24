/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintAutoDeps.Preview
import VersoBlueprintTests.BlueprintExternalMarkup
import VersoBlueprintTests.BlueprintGraft
import VersoBlueprintTests.BlueprintLinkHover
import VersoBlueprintTests.BlueprintMetadataPanel
import VersoBlueprintTests.BlueprintPreviewSource.Provider
import VersoBlueprintTests.BlueprintPreviewWiring.Shared
import VersoBlueprintTests.BlueprintPreviewWiring.StateShowcase
import VersoBlueprintTests.BlueprintRustCode
import VersoBlueprintTests.BlueprintSummaryLinks.Shared
import VersoBlueprintTests.BlueprintTexMacros
import VersoBlueprintTests.BlueprintImportedContributions.LateRender
import VersoBlueprintTests.BlueprintImportedContributions.LiterateRender
import VersoBlueprintTests.BlueprintImportedContributions.FacetRender
import VersoBlueprintTests.TestBlueprintRegistryMeta

open Lean
open Verso.VersoBlueprintTests.TestBlueprintRegistry
open Verso.VersoBlueprintTests.TestBlueprintRegistryMeta

namespace Verso.VersoBlueprintTests.TestBlueprintRegistryCoverage

private structure Fixture extends CuratedTestBlueprintMeta where
  moduleName : Name
deriving ToJson

/-- Join the catalog to the actual markers, with exactly one of each per slug. -/
private def fixtures (catalog : Array CuratedTestBlueprintMeta) (entries : Array (String × Name)) :
    Except String (Array Fixture) := do
  let mut owners : Std.HashMap String Name := {}
  for (slug, owner) in entries do
    if let some previous := owners[slug]? then
      throw s!"Duplicate test blueprint '{slug}' in {previous} and {owner}"
    owners := owners.insert slug owner
  let mut result := #[]
  for item in catalog do
    let some moduleName := owners[item.slug]?
      | throw s!"Missing test blueprint or duplicate catalog entry for '{item.slug}'"
    owners := owners.erase item.slug
    result := result.push { toCuratedTestBlueprintMeta := item, moduleName }
  unless owners.isEmpty do throw s!"Unlisted test blueprints {owners.keys}"
  return result

-- The list must come from the fixture modules, even when two import paths
-- contribute the same slug or a catalog item has lost its marker.
#guard
  let item : CuratedTestBlueprintMeta := {
    slug := "example", title := "Example", category := "Preview", summary := "Example", tags := #[] }
  let entry := (item.slug, `VersoBlueprintTests.One)
  (fixtures #[item] #[entry]).isOk &&
    !(fixtures #[item] #[]).isOk &&
    !(fixtures #[] #[entry]).isOk &&
    !(fixtures #[item, item] #[entry]).isOk &&
    !(fixtures #[item] #[entry, (item.slug, `VersoBlueprintTests.Two)]).isOk

run_cmd do
  let sites ← ofExcept <| fixtures curatedTestBlueprintMetas (markers.getState (← getEnv))
  let path := blueprint.testCatalog.get (← getOptions)
  unless path.isEmpty do
    IO.FS.writeFile path (toJson sites).compress

end Verso.VersoBlueprintTests.TestBlueprintRegistryCoverage
