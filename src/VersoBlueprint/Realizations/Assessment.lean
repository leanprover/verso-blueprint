/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Realizations.Elaboration

/-! Assess replayed or freshly collected facts. Only the configured entry point reads project options. -/

namespace Informal.Realizations.Assessment

open Lean Elab Term Capture

/-- Replay with authored policies alone. To reproduce a configured build,
save the policies from `Environment.configuredPolicies` alongside the observations
and pass them to `Elaboration.assess` after `Capture.replay`. -/
def evaluate (p : Plan) (observations : Observations) : Except (Array Diagnostic) Snapshot := do
  Elaboration.evaluate (← replay p observations)

initialize registerTraceClass `blueprint.capture

/-- Collect fresh facts and elaborate them under the configured policies.
Collection timings include both source providers and replay. -/
def run : TermElabM (Except (Array Diagnostic) Snapshot) := do
  let state ← match ← Environment.resolveInventory.run with
    | .ok state => pure state
    | .error issue => return .error #[issue]
  let selected ← match ← Environment.configuredPolicies state with
    | .ok selected => pure selected
    | .error issue => return .error #[issue]
  let started ← IO.monoMsNow
  let observed ← collect (Raw.ofState state)
  let observedAt ← IO.monoMsNow
  trace[blueprint.capture] "collect: {observedAt - started} ms"
  match observed with
  | .error issues => return .error issues
  | .ok facts =>
    let result := Elaboration.assess facts selected
    -- Force pure evaluation before sampling the end of the phase.
    let ok := result.isOk
    let evaluatedAt ← IO.monoMsNow
    trace[blueprint.capture] "elaborate: {evaluatedAt - observedAt} ms (success: {ok})"
    return result

end Informal.Realizations.Assessment
