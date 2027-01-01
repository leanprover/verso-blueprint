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
public import VersoBlueprint.SiteBuild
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
  let capturedNodes := Informal.RenderNode.capture state (some snapshot)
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

-- Direct `captureRenderModel` and `#blueprint_build` calls must fail loudly
-- inside a `module` file rather than silently capturing exported-only
-- unverified statuses.
private def dummySite : Informal.SiteBuild := fun _ _ => pure 0

/--
error: Blueprint capture cannot run from inside a `module` file because Lean hides imported `.olean.private` proof bodies and `.olean.server` docstrings/ranges. Run `lake exe vbp build` (which runs `#blueprint_build` from a disposable non-module wrapper) or invoke `#blueprint_build` from a non-module file; see `doc/GETTING_STARTED.md`.
-/
#guard_msgs in
#eval show TermElabM Unit from do
  discard (Informal.captureRenderModel none)

/--
error: Blueprint capture cannot run from inside a `module` file because Lean hides imported `.olean.private` proof bodies and `.olean.server` docstrings/ranges. Run `lake exe vbp build` (which runs `#blueprint_build` from a disposable non-module wrapper) or invoke `#blueprint_build` from a non-module file; see `doc/GETTING_STARTED.md`.
-/
#guard_msgs in
#eval show TermElabM Unit from do
  discard <| Informal.Realizations.Assessment.elabRender (Informal.RenderModel.ofSnapshot none)

/--
error: Blueprint capture cannot run from inside a `module` file because Lean hides imported `.olean.private` proof bodies and `.olean.server` docstrings/ranges. Run `lake exe vbp build` (which runs `#blueprint_build` from a disposable non-module wrapper) or invoke `#blueprint_build` from a non-module file; see `doc/GETTING_STARTED.md`.
-/
#guard_msgs in
#eval show TermElabM Unit from do
  let .ok snapshot ← Informal.Realizations.Assessment.run
    | throwError "unexpected assessment failure"
  discard <| Informal.RenderModel.ofSnapshot none snapshot

/--
error: Blueprint capture cannot run from inside a `module` file because Lean hides imported `.olean.private` proof bodies and `.olean.server` docstrings/ranges. Run `lake exe vbp build` (which runs `#blueprint_build` from a disposable non-module wrapper) or invoke `#blueprint_build` from a non-module file; see `doc/GETTING_STARTED.md`.
-/
#guard_msgs in
#blueprint_build dummySite

/--
error: `#blueprint_build` cannot run inside the Lean language server because site output writes to process stdout/stderr; run `lake exe vbp build` from the command line instead.
-/
#guard_msgs in
set_option Elab.inServer true in
#blueprint_build dummySite

end
