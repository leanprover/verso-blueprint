/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Realizations.Elaboration
public import VersoBlueprint.RenderModel.Data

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

private def configuredStep (name : String) (action : CoreM (Except Diagnostic α)) :
    CaptureM α := do
  let started ← IO.monoMsNow
  let result ← action
  let finished ← IO.monoMsNow
  trace[blueprint.capture] "{name}: {finished - started} ms (success: {result.isOk})"
  match result with
  | .ok value => return value
  | .error issue => throwThe (Array Diagnostic) #[issue]

private def configured : CaptureM (Raw × Array TranslationPolicy) := do
  let state ← configuredStep "resolveInventory" Environment.resolveInventory.run
  let policies ← configuredStep "configuredPolicies" (Environment.configuredPolicies state)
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

/-- Plan and assess under the same policies, returning only a projected
`RenderModel` so partial snapshot evidence stays contained. Use `run` for
reusable evidence. -/
def elabRender (render : Snapshot → TermElabM RenderModel) : TermElabM RenderModel := do
  let action : CaptureM RenderModel := do
    let (raw, policies) ← configured
    let started ← IO.monoMsNow
    elabProjection raw (Elaboration.renderDemand · policies) fun facts => do
      let snapshot ← assess started facts policies
      liftM (render snapshot)
  match ← action.run with
  | .ok model => return model
  | .error issues => throwError m!"Cannot capture Blueprint realization state: {repr issues}"

end Informal.Realizations.Assessment
