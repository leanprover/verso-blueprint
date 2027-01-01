/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintAutoDeps.Support
import VersoBlueprintTests.Blueprint.Support

open Lean Verso Verso.Genre.Manual Informal
open Verso.VersoBlueprintTests.BlueprintAutoDeps.Support
open Verso.VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintAutoDeps.AuthoringOrder

-- Same-module early vs late parity across directives, attributes, and inline
-- Lean fences, including helper-frontier replacement (`root` -> `base`),
-- late second attachments on shared declarations, and explicit metadata edges
-- with `(uses_origin := "automatic")`.

def P1 : Prop := True
theorem root1 : P1 := True.intro
theorem base1 : P1 := root1
theorem consumer1 : P1 := base1

def P2 : Prop := True
theorem root2 : P2 := True.intro
theorem base2 : P2 := root2
theorem consumer2 : P2 := base2

def sharedDecl : Prop := True
theorem sharedConsumerDecl : sharedDecl := True.intro

def P3 : Prop := True
theorem base3 : P3 := True.intro

set_option doc.verso true

-- 1. Early order: root, p, and base attached BEFORE consumer.
#docs (Genre.Manual) earlyDoc "Early Order" :=
:::::::
:::theorem "order.early.root" (lean := "root1")
Early root.
:::

:::definition "order.early.p" (lean := "P1")
Early P.
:::

:::theorem "order.early.base" (lean := "base1")
Early base.
:::

:::theorem "order.early.consumer" (lean := "consumer1") (autoDeps := true)
Early directive consumer.
:::
:::::::

-- 2. Late order: root attached first, then consumer (initially expanding through
--    unassociated `base2` to stale `order.late.root`), then `P2` and `base2`
--    attached later (replacing stale `order.late.root` with `order.late.base`).
#docs (Genre.Manual) lateDoc "Late Order" :=
:::::::
:::theorem "order.late.root" (lean := "root2")
Late root (must be replaced by `order.late.base` on `order.late.consumer`).
:::

:::theorem "order.late.consumer" (lean := "consumer2") (autoDeps := true)
Late directive consumer.
:::

:::theorem "order.late.inline_consumer"
Late inline consumer.
:::

```lean "order.late.inline_consumer" (autoDeps := true)
theorem inlineLateConsumer : P2 := base2
```

:::theorem "order.late.meta_auto" (lean := "consumer2") (autoDeps := true) (uses := "order.late.explicit_auto") (uses_origin := "automatic")
Explicit metadata edge with `uses_origin := "automatic"` must survive automatic refresh.
:::

:::definition "order.late.explicit_auto"
Explicit metadata target.
:::

:::definition "order.late.p" (lean := "P2")
Late P.
:::

:::theorem "order.late.base" (lean := "base2")
Late base.
:::
:::::::

-- 3. Late attachments on a shared declaration:
--    consumer initially sees no associations, then refreshes sequentially as
--    `order.shared.label_a` and `order.shared.label_b` attach to `sharedDecl`.
@[blueprint "order.shared.consumer" (autoDeps := true)]
theorem sharedConsumer : sharedDecl := sharedConsumerDecl

attribute [blueprint "order.shared.label_a"] sharedDecl
attribute [blueprint "order.shared.label_b"] sharedDecl

-- 4. Declaration-based `-decl` exclusion stays excluded even when the excluded
--    declaration acquires a second Blueprint label later.
def exclDeclSource : Prop := True
@[blueprint "order.excl_decl.first"]
theorem exclDeclFirst : exclDeclSource := True.intro

@[blueprint "order.excl_decl.consumer" (autoDeps := true)
  (proofUses := [-exclDeclFirst])]
theorem exclDeclConsumer : True := by
  have _ := exclDeclFirst
  trivial

attribute [blueprint "order.excl_decl.second"] exclDeclFirst

-- 5. Attribute consumer declared BEFORE attribute/directive attachments on its
--    statement (`P3`) and proof (`base3`), plus explicit exclusion & opt-out.
@[blueprint "order.attr.late_consumer" (autoDeps := true)]
theorem attrLateConsumer : P3 := base3

@[blueprint "order.attr.late_excluded" (autoDeps := true)
  (proofUses := [-"order.attr.base3"])]
theorem attrLateExcluded : P3 := base3

-- Negative declaration exclusions work even before the target declaration has
-- any Blueprint attachment, on both statement and proof axes.
@[blueprint "order.attr.late_excluded_stmt_decl" (autoDeps := true)
  (uses := [-P3])]
theorem attrLateExcludedStmtDecl : P3 := base3

@[blueprint "order.attr.late_excluded_proof_decl" (autoDeps := true)
  (proofUses := [-base3])]
theorem attrLateExcludedProofDecl : P3 := base3

-- Mixed explicit label + negative declaration targeting the same label on the
-- same site must disappear identically in early and late order, for both
-- `autoDeps := true` and `autoDeps := false`, and for attribute docstrings.
@[blueprint "order.attr.late_mixed_stmt" (autoDeps := true)
  (uses := ["order.attr.p3", -P3])]
theorem attrLateMixedStmt : P3 := base3

@[blueprint "order.attr.late_mixed_proof" (autoDeps := true)
  (proofUses := ["order.attr.base3", -base3])]
theorem attrLateMixedProof : P3 := base3

@[blueprint "order.attr.late_mixed_disabled_proof" (autoDeps := false)
  (proofUses := ["order.attr.base3", -base3])]
theorem attrLateMixedDisabledProof : P3 := base3

/-- {uses "order.attr.p3"}[] -/
@[blueprint "order.attr.late_mixed_docstring" (autoDeps := true)
  (uses := [-P3])]
theorem attrLateMixedDocstring : P3 := base3

-- Negative declaration exclusions remain scoped strictly to their declaring
-- site: explicit uses contributed by another site on the same label survive.
@[blueprint "order.attr.site_scoped" (autoDeps := true)
  (uses := ["order.attr.p3", -P3]) (proofUses := ["order.attr.base3", -base3])]
theorem attrSiteScoped : P3 := base3

#docs (Genre.Manual) siteScopedDoc "Site-scoped exclusions" :=
:::::::
:::theorem "order.attr.site_scoped" (uses := "order.attr.p3")
Another site contributes `order.attr.p3` on the statement axis.
:::

:::proof "order.attr.site_scoped" (uses := "order.attr.base3")
Another site contributes `order.attr.base3` on the proof axis.
:::

:::theorem "order.attr.site_scoped_before" (uses := "order.attr.p3")
An earlier site contributes `order.attr.p3` before a later attribute excludes `-P3`.
:::

:::proof "order.attr.site_scoped_before" (uses := "order.attr.base3")
An earlier site contributes `order.attr.base3` before a later attribute excludes `-base3`.
:::
:::::::

@[blueprint "order.attr.site_scoped_before" (autoDeps := true)
  (uses := ["order.attr.p3", -P3]) (proofUses := ["order.attr.base3", -base3])]
theorem attrSiteScopedBefore : P3 := base3

@[blueprint "order.attr.late_opt_out" (autoDeps := false)]
theorem attrLateOptOut : P3 := base3

-- Negative declaration exclusions also work cleanly when `autoDeps := false`
-- before any attachment exists, while positive unattached declarations still fail.
theorem untaggedManualDecl : True := True.intro

@[blueprint "order.attr.disabled_late_excl" (autoDeps := false)
  (proofUses := [-untaggedManualDecl])]
theorem attrDisabledLateExcl : True := untaggedManualDecl

/-- error: Blueprint dependency declaration 'Verso.VersoBlueprintTests.BlueprintAutoDeps.AuthoringOrder.untaggedManualDecl' has no registered Blueprint attachment; use a string label or tag it with '[blueprint]' first -/
#guard_msgs in
@[blueprint "order.attr.positive_unregistered_fails" (autoDeps := true)
  (proofUses := [untaggedManualDecl])]
theorem attrPositiveUnregisteredFails : True := untaggedManualDecl

attribute [blueprint "order.attr.p3"] P3
attribute [blueprint "order.attr.base3"] base3

-- Early-order controls for mixed explicit label + negative declaration.
@[blueprint "order.attr.early_mixed_stmt" (autoDeps := true)
  (uses := ["order.attr.p3", -P3])]
theorem attrEarlyMixedStmt : P3 := base3

@[blueprint "order.attr.early_mixed_proof" (autoDeps := true)
  (proofUses := ["order.attr.base3", -base3])]
theorem attrEarlyMixedProof : P3 := base3

#eval show Elab.Term.TermElabM Unit from do
  -- Registration never computes automatic edges, even when the provider is already known.
  let raw := Environment.informalExt.getState (← getEnv)
  for text in #["order.early.consumer", "order.late.consumer", "order.late.inline_consumer"] do
    let some input := raw.inventory.get? (label text) | throwError "Missing raw {text}"
    unless input.uses.isEmpty && !input.autoDeps.isEmpty do
      throwError "Expected only inference inputs before resolution for {text}"
  -- A direct caller of the pure capture API must not silently lose these edges.
  let pending := Realizations.Capture.Raw.ofState raw
  let early := label "order.early.consumer"
  let plan := Realizations.Capture.plan { pending with nodes := pending.nodes.filter (·.1 == early) }
  let .error #[issue] ← Realizations.Capture.observe plan
    | throwError "Capture accepted an unresolved inventory"
  unless issue.code == Realizations.DiagnosticCode.invalidNode && issue.subject == early.toString do
    throwError "Unexpected diagnostic for unresolved inventory: {issue.message}"
  -- 1. Check effective uses through the individual inventory reader.
  let expected : Array ExpectedUses := #[
    { labelText := "order.early.consumer",
      statement := #[useRef "order.early.p" .automatic],
      proof := #[useRef "order.early.base" .automatic] },
    { labelText := "order.late.consumer",
      statement := #[useRef "order.late.p" .automatic],
      proof := #[useRef "order.late.base" .automatic] },
    { labelText := "order.late.inline_consumer",
      statement := #[useRef "order.late.p" .automatic],
      proof := #[useRef "order.late.base" .automatic] },
    { labelText := "order.late.meta_auto",
      statement := #[useRef "order.late.p" .automatic, useRef "order.late.explicit_auto" .automatic],
      proof := #[useRef "order.late.base" .automatic] },
    { labelText := "order.shared.consumer",
      statement := #[useRef "order.shared.label_a" .automatic, useRef "order.shared.label_b" .automatic],
      proof := #[useRef "order.shared.label_a" .automatic, useRef "order.shared.label_b" .automatic] },
    { labelText := "order.excl_decl.consumer" },
    { labelText := "order.attr.late_consumer",
      statement := #[useRef "order.attr.p3" .automatic],
      proof := #[useRef "order.attr.base3" .automatic] },
    { labelText := "order.attr.late_excluded",
      statement := #[useRef "order.attr.p3" .automatic] },
    { labelText := "order.attr.late_excluded_stmt_decl",
      proof := #[useRef "order.attr.base3" .automatic] },
    { labelText := "order.attr.late_excluded_proof_decl",
      statement := #[useRef "order.attr.p3" .automatic] },
    { labelText := "order.attr.late_mixed_stmt",
      proof := #[useRef "order.attr.base3" .automatic] },
    { labelText := "order.attr.early_mixed_stmt",
      proof := #[useRef "order.attr.base3" .automatic] },
    { labelText := "order.attr.late_mixed_proof",
      statement := #[useRef "order.attr.p3" .automatic] },
    { labelText := "order.attr.early_mixed_proof",
      statement := #[useRef "order.attr.p3" .automatic] },
    { labelText := "order.attr.late_mixed_disabled_proof" },
    { labelText := "order.attr.late_mixed_docstring",
      proof := #[useRef "order.attr.base3" .automatic] },
    { labelText := "order.attr.site_scoped",
      statement := #[useRef "order.attr.p3" .manual],
      proof := #[useRef "order.attr.base3" .manual] },
    { labelText := "order.attr.site_scoped_before",
      statement := #[useRef "order.attr.p3" .manual],
      proof := #[useRef "order.attr.base3" .manual] },
    { labelText := "order.attr.disabled_late_excl" },
    { labelText := "order.attr.late_opt_out" }
  ]
  let failures ← expectedUsesFailures expected
  unless failures.isEmpty do
    throwError "Inventory usesOn failures: {failures}"

  -- 2. Check agreement across `Assessment.run`, saved frontier, and `Graph.buildModel`.
  let .ok snapshot ← Realizations.Assessment.run
    | throwError "Capture failed on same-module authoring-order fixture"
  let graph := Graph.buildModel snapshot (snapshot.registry.nodes.map Realizations.Node.label)
  for item in expected do
    let l := label item.labelText
    let capStmt := useRefSummary (snapshot.defaultGraphUses l `statement)
    let capProof := useRefSummary (snapshot.defaultGraphUses l `proof)
    unless capStmt == item.statement && capProof == item.proof do
      throwError "Capture mismatch for {item.labelText}: stmt={summaryString capStmt} (expected {summaryString item.statement}), proof={summaryString capProof} (expected {summaryString item.proof})"
    let some graphNode := graph.nodes.find? (·.label == l)
      | throwError "Missing graph node for {item.labelText}"
    unless useRefSummary graphNode.statementUses == item.statement &&
        useRefSummary graphNode.proofUses == item.proof do
      throwError "Graph mismatch for {item.labelText}"

private def impls : Genre.Manual.ExtensionImpls := extension_impls%

-- 3. Check rendered preview manifest (`buildManualPreviewDataFiles`) agrees for
--    both early and late docs, including `manifest.previews` and `manifest.frontier.uses`.
#eval show Lean.Elab.Term.TermElabM Unit from do
  let model ← Informal.captureRenderModel none
  let earlyFiles ← buildManualPreviewDataFiles impls earlyDoc (model := model)
  let lateFiles ← buildManualPreviewDataFiles impls lateDoc (model := model)
  let checkPreview (files : PreviewManifest.Files) (labelText pText baseText : String) : IO Unit := do
    let some entry := files.manifest.previews.find? (fun e =>
        e.label == Name.mkSimple labelText && e.facet == .statement)
      | throw <| IO.userError s!"Missing rendered preview for {labelText}"
    unless entry.statementUses == #[dataUseRef pText .automatic] &&
        entry.proofUses == #[dataUseRef baseText .automatic] do
      throw <| IO.userError s!"Rendered preview mismatch for {labelText}: stmt={reprStr entry.statementUses}, proof={reprStr entry.proofUses}"
    let frontierUses := files.manifest.frontier.uses.filter (·.source.node == Name.mkSimple labelText)
    let fStmt := frontierUses.filter (·.source.role == `statement) |>.flatMap (·.selectedTargets.map (·.node))
    let fProof := frontierUses.filter (·.source.role == `proof) |>.flatMap (·.selectedTargets.map (·.node))
    unless fStmt == #[Name.mkSimple pText] && fProof == #[Name.mkSimple baseText] do
      throw <| IO.userError s!"Rendered frontier mismatch for {labelText}: stmt={fStmt}, proof={fProof}"
  checkPreview earlyFiles "order.early.consumer" "order.early.p" "order.early.base"
  checkPreview lateFiles "order.late.consumer" "order.late.p" "order.late.base"
  checkPreview lateFiles "order.late.inline_consumer" "order.late.p" "order.late.base"

-- Reads must respect cancellation even when the module has local registrations.
#eval show CoreM Unit from do
  let token ← IO.CancelToken.new
  token.set
  let context : Core.Context ← read
  let state : Core.State ← get
  let lookup := Environment.getNodeInventory? (label "order.late.consumer")
  let result ← liftM <| (lookup.run' { context with cancelTk? := some token } state).toBaseIO
  let .error error := result | throwError "Cancelled inference returned a node"
  unless error.isInterrupt do throwError "Expected a cancellation exception"
  let some node ← lookup | throwError "Failed to retry the interrupted read"
  unless !node.uses.isEmpty do throwError "Interrupted resolution lost dependencies"

-- 6. Replacing a stale automatic edge (`root` -> `base`) must not cause a false
--    conflict with an authored `.automatic` `.technical` use on the replaced `root`
--    target, whereas a genuine conflict must fail resolution and capture.
def conflictP : Prop := True
@[blueprint "order.stale_conflict.root"]
theorem staleConflictRoot : conflictP := True.intro
theorem staleConflictBase : conflictP := staleConflictRoot

@[blueprint "order.stale_conflict.consumer" (autoDeps := true)]
theorem staleConflictConsumer : conflictP := staleConflictBase

-- Attaching `staleConflictBase` replaces the stale `root` edge on `consumer`.
attribute [blueprint "order.stale_conflict.base"] staleConflictBase

-- Now adding an explicit `.automatic` `.technical` edge to the replaced `root`
-- target must succeed without falsely colliding with the replaced stale edge.
#eval show CoreM Unit from do
  let label := Name.mkSimple "order.stale_conflict.consumer"
  let project ← Environment.sourceProject
  let some _ ← Environment.contribute label {
    uses := #[{
      source := ⟨label, project, `lean, `proof⟩
      target := .reachedBase ⟨Name.mkSimple "order.stale_conflict.root", project, `lean⟩ .complete
      origin := .automatic
      intent := .technical }] }
    | throwError "Explicit automatic edge on replaced stale target was falsely rejected"
  let some node ← Environment.getNodeInventory? label | throwError "Missing consumer"
  let proofSummary := useRefSummary (node.usesOn `proof)
  unless proofSummary == #[
      useRef "order.stale_conflict.base" .automatic .regular,
      useRef "order.stale_conflict.root" .automatic .technical] do
    throwError "Unexpected proof uses after stale edge replacement: {summaryString proofSummary}"

-- An equal-authority conflict is only meaningful after all associations are known.
theorem lateConflictTarget : True := True.intro
@[blueprint "order.late_conflict.consumer" (autoDeps := true)]
theorem lateConflictConsumer : True := lateConflictTarget

attribute [blueprint "order.late_conflict.target"] lateConflictTarget

#eval show Elab.Term.TermElabM Unit from withoutModifyingEnv do
  let consumerLabel := Name.mkSimple "order.late_conflict.consumer"
  let targetLabel := Name.mkSimple "order.late_conflict.target"
  let project ← Environment.sourceProject
  let some _ ← Environment.contribute consumerLabel {
    uses := #[{
      source := ⟨consumerLabel, project, `lean, `proof⟩
      target := .reachedBase ⟨targetLabel, project, `lean⟩ .complete
      origin := .automatic
      intent := .technical }] }
    | throwError "Failed to seed technical automatic edge for late-conflict test"

  let .error issue ← Environment.resolveInventory.run
    | throwError "Conflicting inventory was presented as settled"
  unless issue.code == Realizations.DiagnosticCode.conflictingDependencyIntents &&
      issue.subject == consumerLabel.toString do
    throwError "Unexpected inventory error {issue.message}"
  let .error issues ← Realizations.Assessment.run
    | throwError "Capture accepted conflicting dependency intents"
  unless issues == #[issue] do throwError "Capture and inventory disagree on the conflict"

end Verso.VersoBlueprintTests.BlueprintAutoDeps.AuthoringOrder
