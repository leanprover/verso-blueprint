/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintAutoDeps.MacroIdentity

open Lean Informal
open Verso.VersoBlueprintTests.BlueprintAutoDeps.Support
open Verso.VersoBlueprintTests.BlueprintAutoDeps.MacroIdentity
set_option verso.blueprint.project "blueprintFixtures"

-- Check the rebuilt attachment index using the actual names in imported proof terms.
run_cmd Lean.Elab.Command.liftCoreM do
  let .thmInfo viaHiddenProof ← getConstInfo ``viaHidden | throwError "Expected a theorem"
  let some hidden := viaHiddenProof.value.getUsedConstants.find? Name.hasMacroScopes
    | throwError "Expected the scoped helper in viaHidden"
  let .thmInfo viaShadowProof ← getConstInfo ``viaShadow | throwError "Expected a theorem"
  let some hiddenShadow := viaShadowProof.value.getUsedConstants.find? Name.hasMacroScopes
    | throwError "Expected the scoped namesake in viaShadow"
  unless hiddenShadow.eraseMacroScopes == ``shadow do throwError "Fixture has no collision"
  unless (← Environment.attachmentsForLeanDecl hiddenShadow).isEmpty do throwError "Aliased attachment"
  let direct ← DependencyAnalysis.inferDecl? hidden
  unless direct.body.map (·.node) == #[label "macro.provider"] do throwError "Hidden root lost"
  let ordinary ← Environment.attachmentsForLeanDecl ``shadow
  unless ordinary.map (·.node) == #[label "macro.unrelated"] do throwError "Lost public name"
  let auto ← DependencyAnalysis.autoDepDecls #[hidden, hiddenShadow, ``shadow]
  unless auto.map (·.name) == #[hidden, hiddenShadow, ``shadow] do throwError "Changed auto-dependency roots"
  let .ok inventory ← Environment.resolveInventory.run | throwError "Inventory cannot be resolved"
  for l in ["macro.viaHidden", "macro.viaOrdinary", "macro.viaShadow", "macro.excluded"] do
    let some resolved := inventory.inventory.get? (label l) | throwError "No {l}"
    unless resolved.usesOn `proof == (← proofUses l) do throwError "Reader mismatch for {l}"
