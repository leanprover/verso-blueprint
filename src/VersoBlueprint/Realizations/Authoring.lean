/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Environment

public section

/-! Raw authoring uses the existing Environment extension. Only a query after
normal declaration/import elaboration materializes and admits the complete batch.
Only authored records are persisted, including explicit human judgments and their
original bindings. Native observations and the derived Registry are capture-local. -/

namespace Informal.Realizations.Authoring

open Lean

private def orThrow (result : Except (Array Diagnostic) Unit) : CoreM Unit := do
  if let .error issues := result then throwError "{repr issues}"

/-- Configure this exact module, without enrolling its importers. -/
def configureProject (project : Name) : CoreM Unit := do
  orThrow (← Environment.configureAuthoringProject project)

/-- Retain a whole source envelope, not an admitted semantic model. -/
def stage (id : Name) (batch : Environment.AuthoredBatch) : CoreM Unit := do
  orThrow (← Environment.stageAuthored id batch)

/-- Require the configured project's Lean proof of an existing node to
establish an independently defined proposition. With no attached witness
the requirement is pending, even without a formalization policy. -/
def expectNative (id node expectedProposition : Name) : CoreM Unit := do
  orThrow (← Environment.stageNativeExpectation id node expectedProposition)

end Informal.Realizations.Authoring
