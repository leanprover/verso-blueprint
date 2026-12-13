/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintAutoDeps.OrderLateProvider
import VersoBlueprintTests.BlueprintAutoDeps.Support

open Lean Informal
open Verso.VersoBlueprintTests.BlueprintAutoDeps.Support

namespace Verso.VersoBlueprintTests.BlueprintAutoDeps.OrderImportedOnly

-- Deliberately define ZERO local Blueprint nodes in this module so that every
-- check exercises pure import-only resolution across `OrderConsumerProvider`
-- (early consumers) and `OrderLateProvider` (late attachments).

private def expectResolved (labelText : String)
    (expectedStatement expectedProof : Array (Name × Data.UseOrigin × Data.UseIntent)) :
    Elab.Term.TermElabM Unit := do
  let rawBefore := reprStr (Environment.informalExt.getState (← getEnv))
  let state ← Environment.resolvedState
  let some stateNode := state.inventory.get? (label labelText)
    | throwError "Missing node in resolvedState: {labelText}"
  let some singleNode ← Environment.getNodeInventory? (label labelText)
    | throwError "Missing node in getNodeInventory?: {labelText}"
  let rawAfter := reprStr (Environment.informalExt.getState (← getEnv))
  unless rawBefore == rawAfter do
    throwError "Read-only autoDeps resolution mutated informalExt for {labelText}"
  let checkInventory (source : String) (node : Data.NodeInventory) : Elab.Term.TermElabM Unit := do
    let stmt := useRefSummary (node.usesOn `statement)
    let prf := useRefSummary (node.usesOn `proof)
    unless stmt == expectedStatement && prf == expectedProof do
      throwError "{labelText} ({source}): statement expected {summaryString expectedStatement}, got {summaryString stmt}; proof expected {summaryString expectedProof}, got {summaryString prf}"
  checkInventory "resolvedState" stateNode
  checkInventory "getNodeInventory?" singleNode

#eval show Elab.Term.TermElabM Unit from do
  -- All three authoring surfaces (attribute, directive, inline Lean) resolve to
  -- `order.mod.p` / `order.mod.base`, replacing stale `order.mod.root`.
  for text in #["order.mod.attr_consumer", "order.mod.directive_consumer",
      "order.mod.inline_consumer"] do
    expectResolved text
      #[useRef "order.mod.p" .automatic]
      #[useRef "order.mod.base" .automatic]
  -- Helper expansion follows `indirectHelper`'s type (`P`) and body (`base`),
  -- stopping at `order.mod.base` instead of stale `order.mod.root`.
  expectResolved "order.mod.indirect_expand"
    #[useRef "order.mod.p" .automatic]
    #[useRef "order.mod.base" .automatic, useRef "order.mod.p" .automatic]
  -- Per-site `expandUntagged := false` is preserved: `indirectHelper` is unassociated,
  -- so proof stays empty while direct statement reference `P` still resolves.
  expectResolved "order.mod.indirect_direct_only"
    #[useRef "order.mod.p" .automatic]
    #[]
  -- Per-site `autoDeps := false` opt-out is preserved.
  expectResolved "order.mod.opt_out" #[] #[]
  -- Explicit label and declaration exclusions drop `order.mod.p` and/or `order.mod.base`
  -- without reopening `base` to `order.mod.root`, even when the first attachment arrives in another module.
  expectResolved "order.mod.excluded" #[] #[]
  expectResolved "order.mod.excluded_decl_stmt" #[] #[useRef "order.mod.base" .automatic]
  expectResolved "order.mod.excluded_decl_proof" #[useRef "order.mod.p" .automatic] #[]
  expectResolved "order.mod.excluded_decl_both" #[] #[]
  expectResolved "order.mod.mixed_stmt" #[] #[useRef "order.mod.base" .automatic]
  expectResolved "order.mod.mixed_proof" #[useRef "order.mod.p" .automatic] #[]
  expectResolved "order.mod.mixed_disabled_proof" #[] #[]
  expectResolved "order.mod.site_scoped_cross"
    #[useRef "order.mod.p" .automatic]
    #[useRef "order.mod.base" .manual]
  -- Manual edges keep `.manual` precedence on `statement` and coexist with automatic edges on `proof`.
  expectResolved "order.mod.manual_and_auto"
    #[useRef "order.mod.p" .manual]
    #[useRef "order.mod.base" .automatic, useRef "order.mod.manual_extra" .manual]

  -- Verify agreement across `Capture.capture`, saved frontier, and `Graph.buildModel`,
  -- and confirm `Capture.capture` does not mutate `informalExt`.
  let rawBeforeCapture := reprStr (Environment.informalExt.getState (← getEnv))
  let .ok snapshot ← Realizations.Capture.capture
    | throwError "Capture failed on import-only cross-module authoring-order fixture"
  let rawAfterCapture := reprStr (Environment.informalExt.getState (← getEnv))
  unless rawBeforeCapture == rawAfterCapture do
    throwError "Capture.capture mutated informalExt on import-only fixture"
  let graph := Graph.buildModel snapshot (snapshot.registry.nodes.map Realizations.Node.label)
  for (text, expectedProofLabels) in #[
      ("order.mod.attr_consumer", #[label "order.mod.base"]),
      ("order.mod.directive_consumer", #[label "order.mod.base"]),
      ("order.mod.inline_consumer", #[label "order.mod.base"]),
      ("order.mod.indirect_expand", #[label "order.mod.base", label "order.mod.p"])] do
    let l := label text
    let expectedProofRefs := expectedProofLabels.map (fun lbl => (lbl, Data.UseOrigin.automatic, Data.UseIntent.regular))
    let capStmt := useRefSummary (Data.UseRef.mergeByLabel #[] (snapshot.defaultGraphUses l `statement))
    let capProof := useRefSummary (Data.UseRef.mergeByLabel #[] (snapshot.defaultGraphUses l `proof))
    unless capStmt == #[useRef "order.mod.p" .automatic] &&
        capProof == expectedProofRefs do
      throwError "Capture mismatch for {text}: stmt={summaryString capStmt}, proof={summaryString capProof}"
    let frontierUses := snapshot.frontier.uses.filter (·.source.node == l)
    let frontierStmt := frontierUses.filter (·.source.role == `statement) |>.flatMap (·.selectedTargets.map (·.node))
    let frontierProof := frontierUses.filter (·.source.role == `proof) |>.flatMap (·.selectedTargets.map (·.node))
    unless frontierStmt == #[label "order.mod.p"] && frontierProof == expectedProofLabels do
      throwError "Frontier mismatch for {text}: stmt={frontierStmt}, proof={frontierProof}"
    let some graphNode := graph.nodes.find? (·.label == l)
      | throwError "Missing graph node for {text}"
    unless graphNode.statementUses.map (·.label) == #[label "order.mod.p"] &&
        graphNode.proofUses.map (·.label) == expectedProofLabels do
      throwError "Graph mismatch for {text}: stmt={graphNode.statementUses.map (·.label)}, proof={graphNode.proofUses.map (·.label)}"

  -- Verify excluded and opt-out nodes agree in Capture and frontier.
  for text in #["order.mod.excluded", "order.mod.excluded_decl_both",
      "order.mod.mixed_disabled_proof", "order.mod.opt_out"] do
    let l := label text
    unless (snapshot.defaultGraphUses l `statement).isEmpty &&
        (snapshot.defaultGraphUses l `proof).isEmpty &&
        (snapshot.frontier.uses.filter (·.source.node == l)).isEmpty do
      throwError "Unexpected captured/frontier edge for {text}"
  for (text, expStmt, expProof) in #[
      ("order.mod.excluded_decl_stmt", #[], #[label "order.mod.base"]),
      ("order.mod.excluded_decl_proof", #[label "order.mod.p"], #[]),
      ("order.mod.mixed_stmt", #[], #[label "order.mod.base"]),
      ("order.mod.mixed_proof", #[label "order.mod.p"], #[]),
      ("order.mod.site_scoped_cross", #[label "order.mod.p"], #[label "order.mod.base"])] do
    let l := label text
    let capStmt := (Data.UseRef.mergeByLabel #[] (snapshot.defaultGraphUses l `statement)).map (·.label)
    let capProof := (Data.UseRef.mergeByLabel #[] (snapshot.defaultGraphUses l `proof)).map (·.label)
    unless capStmt == expStmt && capProof == expProof do
      throwError "Capture mismatch for {text}: stmt={capStmt}, proof={capProof}"
    let some graphNode := graph.nodes.find? (·.label == l)
      | throwError "Missing graph node for {text}"
    unless graphNode.statementUses.map (·.label) == expStmt &&
        graphNode.proofUses.map (·.label) == expProof do
      throwError "Graph mismatch for {text}"

end Verso.VersoBlueprintTests.BlueprintAutoDeps.OrderImportedOnly
