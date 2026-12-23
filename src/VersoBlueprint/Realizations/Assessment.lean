/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Realizations.Elaboration

public section

/-! Assess replayed or freshly collected facts. Only the configured entry point reads project options. -/

namespace Informal.Realizations.Assessment

open Lean Elab Term Capture

/-- Replay with authored policies alone. To reproduce a configured build,
save the policies from `Environment.configuredPolicies` alongside the observations
and pass them to `Elaboration.assess` after `Capture.replay`. -/
def evaluate (p : Plan) (observations : Observations) : Except (Array Diagnostic) Snapshot := do
  Elaboration.evaluate (← replay p observations)

initialize registerTraceClass `blueprint.capture

private def configured : CaptureM (Raw × Array TranslationPolicy) := do
  let state ← match ← Environment.resolveInventory.run with
    | .ok state => pure state
    | .error issue => throwThe (Array Diagnostic) #[issue]
  let policies ← match ← Environment.configuredPolicies state with
    | .ok selected => pure selected
    | .error issue => throwThe (Array Diagnostic) #[issue]
  return (Raw.ofState state, policies)

private def assess (started : Nat) (facts : Facts) (policies : Array TranslationPolicy) :
    CaptureM Snapshot := do
  let observedAt ← IO.monoMsNow
  trace[blueprint.capture] "collect: {observedAt - started} ms"
  let result := Elaboration.assess facts policies
  -- Force pure evaluation before sampling the end of the phase.
  let ok := result.isOk
  let evaluatedAt ← IO.monoMsNow
  trace[blueprint.capture] "elaborate: {evaluatedAt - observedAt} ms (success: {ok})"
  ExceptT.mk (pure result)

/-- Standalone snapshots always carry the complete content bindings. -/
def run : TermElabM (Except (Array Diagnostic) Snapshot) := do
  let action : CaptureM Snapshot := do
    let (raw, policies) ← configured
    let started ← IO.monoMsNow
    assess started (← ExceptT.mk (collect raw)) policies
  action.run

/-- Plan and assess under the same policies, returning serialized render data
without quoting it into an elaborated term. The trusted render callback must
not retain the snapshot or expose its temporary bindings as replay evidence. -/
def renderToString (render : Snapshot → TermElabM String) : TermElabM String := do
  let action : CaptureM String := do
    let (raw, policies) ← configured
    let started ← IO.monoMsNow
    projectRendered raw (Elaboration.renderDemand · policies) fun facts => do
      let snapshot ← assess started facts policies
      liftM (render snapshot)
  match ← action.run with
  | .ok rendered => return rendered
  | .error issues => throwError m!"Cannot capture Blueprint realization state: {repr issues}"

/-- Plan and assess under the same policies. The trusted render callback
must not retain the snapshot or quote its temporary bindings in the returned
term. Use `run` for reusable evidence. -/
def elabRender (render : Snapshot → TermElabM Expr) : TermElabM Expr := do
  let action : CaptureM Expr := do
    let (raw, policies) ← configured
    let started ← IO.monoMsNow
    elabProjection raw (Elaboration.renderDemand · policies) fun facts => do
      let snapshot ← assess started facts policies
      liftM (render snapshot)
  match ← action.run with
  | .ok term => return term
  | .error issues => throwError m!"Cannot capture Blueprint realization state: {repr issues}"

end Informal.Realizations.Assessment
