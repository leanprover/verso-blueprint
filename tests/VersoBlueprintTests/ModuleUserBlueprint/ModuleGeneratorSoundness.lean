/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

-- Soundness boundary check: when a `module` imports `Formalization` and
-- `Chapter` via ordinary `public import` (without transitive `.olean.private`
-- / `.olean.server`), `Assessment.run` must NOT falsely mark body-hidden
-- theorems as proved.
public import VersoBlueprint.Realizations.Assessment
public import VersoBlueprint.RenderModel
public import VersoBlueprintTests.ModuleUserBlueprint.Chapter
public import VersoBlueprintTests.ModuleUserBlueprint.Formalization

public meta section

open Lean Elab Term Informal Informal.Data
open Verso.VersoBlueprintTests.ModuleUserBlueprint.Formalization

/-- info: true -/
#guard_msgs in
#eval show TermElabM Bool from do
  let .ok snapshot ← Informal.Realizations.Assessment.run
    | return false
  let checkedByName (decl : Name) : Option ProvedStatus :=
    (snapshot.nativeChecks.find? (·.declaration.native == decl.toString)).map (·.status)
  let hiddenDefStatus? := checkedByName ``hiddenDef
  let provedStatus? := checkedByName ``provedThm
  let coreStatus? := checkedByName ``Nat.add_assoc
  let sorryStatus? := checkedByName ``sorryThm
  let axiomStatus? := checkedByName ``userAxiom
  -- F2 check (Probe P2): capturing inline nodes inside a `module` file must
  -- preserve chapter-time direct `sorry` evidence rather than downgrading it to
  -- unverified-only.
  let state := Informal.Environment.informalExt.getState (← getEnv)
  let capturedNodes := Informal.TraversalIndex.Nodes.capture state (some snapshot)
  let inlineSorryPreservesDirect :=
    (capturedNodes.find? (·.label == Name.mkSimple "mod.user.inline_sorry")).any fun node =>
      node.literateDeclarations.definedTheorems.any fun d =>
        d.name == `moduleInlineSorry && d.provedStatus.isIncomplete && d.provedStatus.containsExplicitSorry
  return hiddenDefStatus?.any (fun s => s.isIncomplete && s.hasUnverifiedCoverage && !s.isProved) &&
    provedStatus?.any (fun s => s.isIncomplete && s.hasUnverifiedCoverage && !s.isProved) &&
    coreStatus?.any (fun s => s.isIncomplete && s.hasUnverifiedCoverage && !s.isProved) &&
    sorryStatus?.any (fun s => s.isIncomplete && !s.isProved) &&
    axiomStatus?.any (·.isAxiomLike) &&
    inlineSorryPreservesDirect

-- `blueprint_render_model%`, `captureRenderModel`, and `RenderModel.ofSnapshot`
-- (both directly and through `Assessment.elabRender`) must fail loudly inside a
-- `module` file rather than silently capturing exported-only unverified statuses.
/--
error: Blueprint capture cannot run from inside a `module` file because Lean hides imported `.olean.private` proof bodies and `.olean.server` docstrings/ranges. Keep the Blueprint generator entry point (e.g. `*Main.lean`) non-module (omit `module`); see `doc/GETTING_STARTED.md`.
-/
#guard_msgs in
#check (blueprint_render_model% : Informal.RenderModel)

/--
error: Blueprint capture cannot run from inside a `module` file because Lean hides imported `.olean.private` proof bodies and `.olean.server` docstrings/ranges. Keep the Blueprint generator entry point (e.g. `*Main.lean`) non-module (omit `module`); see `doc/GETTING_STARTED.md`.
-/
#guard_msgs in
#eval show TermElabM Unit from do
  discard Informal.captureRenderModel

/--
error: Blueprint capture cannot run from inside a `module` file because Lean hides imported `.olean.private` proof bodies and `.olean.server` docstrings/ranges. Keep the Blueprint generator entry point (e.g. `*Main.lean`) non-module (omit `module`); see `doc/GETTING_STARTED.md`.
-/
#guard_msgs in
#eval show TermElabM Unit from do
  discard <| Informal.Realizations.Assessment.elabRender Informal.RenderModel.ofSnapshot

/--
error: Blueprint capture cannot run from inside a `module` file because Lean hides imported `.olean.private` proof bodies and `.olean.server` docstrings/ranges. Keep the Blueprint generator entry point (e.g. `*Main.lean`) non-module (omit `module`); see `doc/GETTING_STARTED.md`.
-/
#guard_msgs in
#eval show TermElabM Unit from do
  let .ok snapshot ← Informal.Realizations.Assessment.run
    | throwError "unexpected assessment failure"
  discard <| Informal.RenderModel.ofSnapshot snapshot

end
