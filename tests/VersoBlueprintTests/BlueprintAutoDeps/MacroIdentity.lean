/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintAutoDeps.Support

open Lean Informal
open Verso.VersoBlueprintTests.BlueprintAutoDeps.Support

namespace Verso.VersoBlueprintTests.BlueprintAutoDeps.MacroIdentity

@[blueprint "macro.provider"]
theorem provider : True := True.intro

-- Only the consumer name is supplied by the caller. The helper keeps its macro scope.
macro "makeHiddenConsumer " name:ident : command => `(
  section
  theorem helper : True := provider
  @[blueprint "macro.viaHidden" (autoDeps := true)]
  theorem $name : True := helper
  end)
makeHiddenConsumer viaHidden

theorem ordinary : True := provider
@[blueprint "macro.viaOrdinary" (autoDeps := true)]
theorem viaOrdinary : True := ordinary

macro "makeShadowConsumer " name:ident : command => `(
  section
  theorem shadow : True := True.intro
  @[blueprint "macro.viaShadow" (autoDeps := true)]
  theorem $name : True := shadow
  end)
makeShadowConsumer viaShadow

-- A hidden operand must neither add nor exclude the public declaration of the same spelling.
macro "makeExcludedConsumer " name:ident actual:ident : command => `(
  section
  theorem shadow : True := True.intro
  @[blueprint "macro.excluded" (autoDeps := true) (proofUses := [-shadow])]
  theorem $name : True := $actual
  end)
macro "makeManualConsumer " name:ident : command => `(
  section
  theorem shadow : True := True.intro
  @[blueprint "macro.manual" (proofUses := [shadow])]
  theorem $name : True := True.intro
  end)

@[blueprint "macro.unrelated"]
theorem shadow : True := True.intro

makeExcludedConsumer excluded shadow

/-- error: A hidden macro-generated declaration cannot be a Blueprint dependency. Use a string label or pass an explicit declaration name to the macro. -/
#guard_msgs in
makeManualConsumer manual

run_cmd Lean.Elab.Command.liftCoreM do
  unless (← node? "macro.viaShadow").isSome do throwError "Missing shadow consumer"
  let failures ← expectedUsesFailures #[
    { labelText := "macro.viaHidden", proof := #[useRef "macro.provider" .automatic] },
    { labelText := "macro.viaOrdinary", proof := #[useRef "macro.provider" .automatic] },
    { labelText := "macro.viaShadow" },
    { labelText := "macro.excluded", proof := #[useRef "macro.unrelated" .automatic] }]
  unless failures.isEmpty do throwError "{String.intercalate "\n" failures.toList}"

-- Reject the attribute before looking up the declaration, regardless of any public namesake.
macro "labelHiddenAlone" : command => `(@[blueprint "macro.hidden"] def alone : Nat := 1)
def shared : Nat := 2
macro "labelHiddenShared" : command => `(@[blueprint "macro.wrong"] def shared : Nat := 1)

/-- error: Cannot apply '[blueprint]' to a hidden macro-generated declaration. Pass an explicit declaration name to the macro. -/
#guard_msgs in
labelHiddenAlone

/-- error: Cannot apply '[blueprint]' to a hidden macro-generated declaration. Pass an explicit declaration name to the macro. -/
#guard_msgs in
labelHiddenShared

run_cmd Lean.Elab.Command.liftCoreM do
  unless (← Environment.attachmentsForLeanDecl ``shared).isEmpty do
    throwError "The hidden declaration's label was attached to its public namesake"

end Verso.VersoBlueprintTests.BlueprintAutoDeps.MacroIdentity
