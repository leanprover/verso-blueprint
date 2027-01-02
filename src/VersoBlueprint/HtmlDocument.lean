/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoManual
public import VersoBlueprint.PreviewRender
public import VersoBlueprint.RenderModel

public section

open Lean Verso Doc Genre Manual

namespace Informal

/-- A document and its captured traversal state, checked at a fixed point for one
HTML layout. Only a successful traversal can construct this pair. -/
structure HtmlDocument where private mk ::
  text : Part Manual
  state : TraverseState
  config : RenderConfig
  mode : Mode

namespace HtmlDocument

private def effectiveConfig (mode : Mode) (config : RenderConfig) : Config :=
  match mode with
  | .single => { config.toConfig with htmlDepth := 0 }
  | .multi => config.toConfig

private def withoutErrors (action : EmitM (Option α)) : EmitM (Option α) := do
  let logger ← readThe (Logger IO)
  let failed ← IO.mkRef false
  let logger := { logger with log := fun severity message location => do
    if severity == .error then failed.set true
    logger.log severity message location }
  let result ← action.run (← readThe ExtensionImpls) |>.run logger
  return if ← failed.get then none else result

private def check (mode : Mode) (config : RenderConfig)
    (text : Part Manual) (state : TraverseState) : EmitM (Option HtmlDocument) := do
  let captured : Except String Unit := do
    let _ ← TraversalIndex.RenderOverviews.required (α := Graph.GraphModel) state `graph
    let _ ← TraversalIndex.RenderOverviews.required (α := Commands.Summary) state `summary
    let frontier ← TraversalIndex.RenderOverviews.required (α := Frontier.Snapshot) state `frontier
    frontier.validateNativeActions
  if let .error error := captured then
    reportError error
    return none
  let cfg := effectiveConfig mode config
  let (text', state') ← traverseMulti cfg.htmlDepth #[] text
    |>.run (← readThe ExtensionImpls) { draft := cfg.draft } state
  unless text' == text && state' == state do
    reportError "Blueprint HTML traversal has not converged; increase maxTraversals or fix an unstable traversal extension"
    return none
  if let .error error := Informal.checkDuplicatePartIds text then
    reportError error
    return none
  return some (HtmlDocument.mk text state config mode)

/-- Run Manual traversal and verify convergence before making the result available
to emitters. Traversal diagnostics also prevent admission. -/
def traverse (mode : Mode) (config : RenderConfig) (text : Part Manual) :
    EmitM (Option HtmlDocument) := withoutErrors do
  let cfg := effectiveConfig mode config
  let input := if cfg.draft then text else removeDraftParts text
  let retained := Informal.collectPartIds {} input
  let (text, state) ←
    if retained.isEmpty then
      Verso.Genre.Manual.traverse input cfg
    else
      let topCtxt : Manual.TraverseContext := { draft := cfg.draft }
      let initial := TraverseState.ofConfig cfg.toHtmlConfig
      let reserved ← match Informal.withTraversalIds initial
          (Informal.collectPartIds initial.ids input) with
        | .ok state => pure state
        | .error error =>
          reportError error
          return none
      let extensionImpls ← readThe ExtensionImpls
      let mut text := input
      let mut state := Informal.initTraverseState extensionImpls <|
        reserved
          |>.setDomainTitle sectionDomain "Sections or chapters of the manual"
          |>.addQuickJumpMapper sectionDomain sectionDomainMapper
      for i in [0:cfg.maxTraversals] do
        if cfg.verbose then
          IO.println s!"Traversal pass {i}"
        let startTime ← IO.monoMsNow
        let (text', state') ← traverseMulti cfg.htmlDepth #[] text
          |>.run extensionImpls topCtxt state
        let endTime ← IO.monoMsNow
        if cfg.verbose then
          IO.println s!"  ... pass {i} completed in {endTime - startTime} ms"
        if text' == text && state' == state then
          text := text'
          state := state'
          break
        state := state'
        text := text'
      pure (text, state)
  check mode config text state

end HtmlDocument
end Informal
