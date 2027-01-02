/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintInformal.Shared
import VersoBlueprintTests.Blueprint.Support

open Lean
open Verso Genre Manual
open Informal
open Verso.VersoBlueprintTests.Blueprint.Support
open Verso.VersoBlueprintTests.BlueprintInformal.Shared

namespace Verso.VersoBlueprintTests.BlueprintInformal.LeanRefs

private def manualImpls : ExtensionImpls := extension_impls%

private def attachedInductiveName : Name :=
  `Verso.VersoBlueprintTests.BlueprintInformal.LeanRefs.AttachedInductive

inductive AttachedInductive where
  /-- Constructor used to exercise inductive external references. -/
  | mk

private def attachedInductiveCtorAndRecursor? : CoreM (Option (Name × Name)) := do
  let env ← getEnv
  match env.find? attachedInductiveName with
  | some (.inductInfo info) =>
    pure <| info.ctors.head?.map fun ctorName =>
      (ctorName, Lean.mkRecName info.name)
  | _ =>
    pure none

private def externalRefRejectedWithKind (decl : Name) (expectedKind : String) : CoreM Bool := do
  try
    let _ ← Informal.registerExternalRef (Informal.Data.ExternalRef.ofName decl)
    pure false
  catch ex =>
    let msg ← liftM <| ex.toMessageData.toString
    pure <|
      msg.contains s!"with kind '{expectedKind}'" &&
      msg.contains "Only definition-like declarations, theorems, and axiom-like placeholders are currently supported."

/-- info: true -/
#guard_msgs in
#eval
  Informal.shouldWritePreviewDataByIds (#[] : Array Nat) 7 &&
  Informal.shouldWritePreviewDataByIds #[1, 7, 9] 7 &&
  !(Informal.shouldWritePreviewDataByIds #[1, 2, 3] 7)

/--
error: Label «bad.error»: external Lean name 'No.Such.Decl' could not be resolved in current namespace/open declarations
-/
#guard_msgs in
#docs (Manual) malformedLeanRefDefaultError "Malformed Lean Ref Default Error" :=
:::::::
:::definition "bad.error" (lean := "No.Such.Decl")
Simple body.
:::
:::::::

/--
warning: Label «bad.warning»: external Lean name 'No.Such.Decl' could not be resolved in current namespace/open declarations; reference remains unresolved
-/
#guard_msgs in
set_option verso.blueprint.externalCode.strictResolve false in
#docs (Manual) malformedLeanRef "Malformed Lean Ref" :=
:::::::
:::definition "bad.warning" (lean := "No.Such.Decl")
Simple body.
:::
:::::::

-- The written spelling is itself a valid candidate. It must not win a tie.
def _root_.dupDecl : Nat := 0
def AmbigA.dupDecl : Nat := 1
def AmbigB.dupDecl : Nat := 2

section AmbiguousExternalRef
open AmbigA AmbigB

/--
error: Label «bad.ambiguous.error»: external Lean name 'dupDecl' is ambiguous (Verso.VersoBlueprintTests.BlueprintInformal.LeanRefs.AmbigA.dupDecl, Verso.VersoBlueprintTests.BlueprintInformal.LeanRefs.AmbigB.dupDecl, dupDecl)
-/
#guard_msgs in
#docs (Manual) ambiguousLeanRefDefaultError "Ambiguous Lean Ref Default Error" :=
:::::::
:::definition "bad.ambiguous.error" (lean := "dupDecl")
Simple body.
:::
:::::::

/--
warning: Label «bad.ambiguous.warning»: external Lean name 'dupDecl' is ambiguous (Verso.VersoBlueprintTests.BlueprintInformal.LeanRefs.AmbigA.dupDecl, Verso.VersoBlueprintTests.BlueprintInformal.LeanRefs.AmbigB.dupDecl, dupDecl); reference remains unresolved
-/
#guard_msgs in
set_option verso.blueprint.externalCode.strictResolve false in
#docs (Manual) ambiguousLeanRefOptOut "Ambiguous Lean Ref Opt Out" :=
:::::::
:::definition "bad.ambiguous.warning" (lean := "dupDecl")
Simple body.
:::
:::::::

run_cmd Lean.Elab.Command.liftTermElabM do
  let label := Name.mkSimple "bad.ambiguous.warning"
  let some node := (← currentState).inventory.get? label | throwError "expected retained node"
  let #[ref] := node.externalAssociationSnapshots | throwError "expected one reference"
  unless !ref.present && ref.observedStatus == some .missing &&
      (ref.href? fun _ => some "#wrong").isNone &&
      (← Environment.attachmentsForLeanDecl `dupDecl).isEmpty do
    throwError "an ambiguous spelling must not attach or link to its root namesake"
  let .ok snapshot ← Realizations.Assessment.run | throwError "capture failed"
  let view := snapshot.assessmentFor label
  unless view.statement == some .missing && !view.isComplete do
    throwError "an ambiguous reference must stay missing through capture"

  let (doc, targets) ← Widget.documentView (← getEnv) "file:///LeanRefs.lean"
    ambiguousLeanRefOptOut.toPart (some snapshot) false
  let #[heading] := doc.headings | throwError "expected one heading"
  let #[decl] := heading.decls | throwError "expected one missing row"
  unless !decl.canReveal && targets == #[none] do
    throwError "the editor must not reveal an ambiguous namesake"

end AmbiguousExternalRef

section
def AmbigA.uniqueDecl : Nat := 3
open AmbigA
#docs (Manual) uniqueLeanRef "Unique binding" :=
:::::::
:::definition "unique.binding" (lean := "uniqueDecl")
Simple body.
:::
:::::::
end

def _root_.uniqueDecl : Nat := 4

run_cmd Lean.Elab.Command.liftTermElabM do
  let some node := (← currentState).inventory.get? (Name.mkSimple "unique.binding")
    | throwError "expected unique node"
  let #[ref] := node.externalAssociationSnapshots | throwError "expected one association"
  unless ref.present && ref.requestName == ``AmbigA.uniqueDecl &&
      (ref.href? fun name => if name == `uniqueDecl then some "#wrong" else none).isNone do
    throwError "a later namesake must not supply a missing canonical link"
  let (doc, targets) ← Widget.documentView (← getEnv) "file:///LeanRefs.lean" uniqueLeanRef.toPart none false
  let some ranges ← findDeclarationRanges? ``AmbigA.uniqueDecl | throwError "missing ranges"
  unless doc.headings.any (·.decls.any (·.canReveal)) &&
      targets.map (·.map Prod.snd) == #[some ranges.selectionRange.toLspRange] do
    throwError "the editor must navigate to the selected declaration"

/--
error: Label «bad.duplicate» has duplicate external Lean reference 'Nat.add' (canonical 'Nat.add'); previously declared as 'Nat.add'
-/
#guard_msgs in
#docs (Manual) duplicateLeanRefs "Duplicate Lean Refs" :=
:::::::
:::definition "bad.duplicate" (lean := "Nat.add, Nat.add")
Simple body.
:::
:::::::

#docs (Manual) conflictExternalThenInline "Conflict External Then Inline" :=
:::::::
:::definition "conflict.ext.inline" (lean := "Nat.add")
Simple body.
:::

```lean "conflict.ext.inline"
def conflictExternalThenInlineValue : Nat := Nat.succ 0
```
:::::::

#docs (Manual) conflictInlineThenExternal "Conflict Inline Then External" :=
:::::::
```lean "conflict.inline.ext"
def conflictInlineThenExternalValue : Nat := Nat.succ 1
```

:::definition "conflict.inline.ext" (lean := "Nat.add")
Simple body.
:::
:::::::

private def hasLabel (labels : Array Informal.Data.Label) (label : String) : Bool :=
  labels.contains (Name.mkSimple label)

/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let natAddLabels := (← Environment.attachmentsForLeanDecl `Nat.add).map (·.node)
    let extInlineLabels := (← Environment.attachmentsForLeanDecl `Verso.VersoBlueprintTests.BlueprintInformal.LeanRefs.conflictExternalThenInlineValue).map (·.node)
    let inlineExtLabels := (← Environment.attachmentsForLeanDecl `Verso.VersoBlueprintTests.BlueprintInformal.LeanRefs.conflictInlineThenExternalValue).map (·.node)
    let state ← currentState
    let some extInlineNode := state.inventory.get? (Name.mkSimple "conflict.ext.inline")
      | pure false
    let some inlineExtNode := state.inventory.get? (Name.mkSimple "conflict.inline.ext")
      | pure false
    pure <|
      hasLabel natAddLabels "conflict.ext.inline" &&
      hasLabel natAddLabels "conflict.inline.ext" &&
      hasLabel extInlineLabels "conflict.ext.inline" &&
      hasLabel inlineExtLabels "conflict.inline.ext" &&
      (extInlineNode.nativeRefsOn `statement).any (fun ref => ref.requestName == `Nat.add) &&
      (inlineExtNode.nativeRefsOn `statement).any (fun ref => ref.requestName == `Nat.add) &&
      extInlineNode.inlineCodes.size == 1 &&
      inlineExtNode.inlineCodes.size == 1

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let extInlineOut ← renderManualDocHtmlString manualImpls conflictExternalThenInline (model := model)
    let inlineExtOut ← renderManualDocHtmlString manualImpls conflictInlineThenExternal (model := model)
    pure <|
      hasSubstr extInlineOut "bp_external_decl_rendered" &&
      hasSubstr extInlineOut "Nat.add" &&
      hasSubstr extInlineOut "conflictExternalThenInlineValue" &&
      appearsBefore extInlineOut "Simple body." "bp_external_decl_rendered" &&
      appearsBefore extInlineOut "bp_external_decl_rendered" "conflictExternalThenInlineValue" &&
      hasSubstr inlineExtOut "bp_external_decl_rendered" &&
      hasSubstr inlineExtOut "Nat.add" &&
      hasSubstr inlineExtOut "conflictInlineThenExternalValue" &&
      appearsBefore inlineExtOut "conflictInlineThenExternalValue" "Simple body." &&
      appearsBefore inlineExtOut "Simple body." "bp_external_decl_rendered"

#docs (Manual) inductiveLeanRefAccepted "Inductive Lean Ref Accepted" :=
:::::::
:::definition "inductive.external" (lean := "AttachedInductive")
Simple body.
:::
:::::::

/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let env ← getEnv
    let state ← currentState
    let some node := state.inventory.get? (Name.mkSimple "inductive.external")
      | pure false
    pure <|
      node.kind == .definition &&
      match node.nativeRefsOn `statement with
      | #[ref] =>
        ref.present &&
        ref.binding?.any (·.kind == .induct) &&
        ref.requestName == `Verso.VersoBlueprintTests.BlueprintInformal.LeanRefs.AttachedInductive &&
        ref.renderError?.isNone &&
        (Informal.externalDeclSnippetLookup? env ref.requestName).isSome
      | _ => false

/-- info: true -/
#guard_msgs in
#eval!
  show CoreM Bool from do
    let some (ctorName, recursorName) ← attachedInductiveCtorAndRecursor?
      | pure false
    let env ← getEnv
    let ctorPresent := (env.find? ctorName).isSome
    let recursorPresent := (env.find? recursorName).isSome
    let ctorRejected ← externalRefRejectedWithKind ctorName "constructor"
    let recursorRejected ← externalRefRejectedWithKind recursorName "recursor"
    pure (ctorPresent && recursorPresent && ctorRejected && recursorRejected)

set_option verso.blueprint.trimTeXLabelPrefix true

/-- error: Label «trim.external.name»: invalid '(lean := ...)' list: invalid Lean name 'thm:Nat.add' -/
#guard_msgs in
#docs (Manual) keepLeanExternalName "Keep Lean External Name" :=
:::::::
:::theorem "trim.external.name" (lean := "Nat.add, thm:Nat.add")
Simple body.
:::
:::::::

/-- error: Label «bad.empty»: invalid '(lean := ...)' list: empty name -/
#guard_msgs in
set_option verso.blueprint.externalCode.strictResolve false in
#docs (Manual) emptyLeanName "Empty entry" :=
:::::::
:::definition "bad.empty" (lean := "Nat.succ, , Nat.add")
Simple body.
:::
:::::::

run_cmd Lean.Elab.Command.liftCoreM do
  let state ← currentState
  for label in ["trim.external.name", "bad.empty"] do
    if state.inventory.contains (Name.mkSimple label) then
      throwError "a malformed list must reject the entire directive"
  for text in ["", ", ", "Nat.add,", ",Nat.add", "Nat.add, thm:Nat.add"] do
    if (ExternalCode.parseExternalCodeList (some text)).isOk then
      throwError "unexpectedly accepted '{text}'"

set_option verso.blueprint.trimTeXLabelPrefix false

-- Keep the same written request on two facets and a valid namesake on a third.
-- A code-only occurrence must replay the missing row, even with no prose or override.
section
open AmbigA AmbigB
#guard_msgs (drop warning) in
set_option verso.blueprint.externalCode.strictResolve false in
#docs (Manual) mixedBindings "Shared spelling" :=
:::::::
:::definition "mixedMissing" (lean := "dupDecl")
Ambiguous.
:::
:::definition "mixedEmpty" (lean := "dupDecl")
:::
:::definition "mixedSelected" (lean := "_root_.dupDecl")
Resolved.
:::
:::::::
end

run_cmd Lean.Elab.Command.liftTermElabM do
  let model ← captureRenderModel none
  let files ← buildManualPreviewDataFiles manualImpls mixedBindings (model := model)
    (logError := fun msg => throw (IO.userError msg))
  let some missing := files.manifest.findEntry? "mixedMissing--statement" | throwError "absent prose"
  let some empty := files.manifest.findEntry? "mixedEmpty--statement" | throwError "absent code"
  let some selected := files.manifest.findEntry? "mixedSelected--statement" | throwError "absent selection"
  let some ref := missing.codeData.bind (·.externalDecls[0]?) | throwError "absent missing request"
  let some bound := selected.codeData.bind (·.externalDecls[0]?) | throwError "absent bound request"
  let json := toJson ref
  unless ref.binding?.isNone && bound.boundName? == some ref.written &&
      (← registerExternalRef ref) == ref &&
      (fromJson? (α := Data.ExternalRef) json).toOption == some ref &&
      (fromJson? (α := Data.ExternalRef) (toJson bound)).toOption == some bound &&
      ["canonical", "present", "kind", "provedStatus", "provenance"].all
        (fun field => (json.getObjVal? field).toOption.isNone) do
    throwError "unbound reference acquired declaration metadata"
  let #[missingKey] := missing.leanCodePreviewKeys | throwError "expected one missing panel"
  let #[selectedKey] := selected.leanCodePreviewKeys | throwError "expected one selected panel"
  let some panel := files.manifest.findEntry? missingKey | throwError "missing unresolved panel"
  let some valid := files.manifest.findEntry? selectedKey | throwError "missing selected panel"
  unless missingKey != selectedKey && empty.leanCodePreviewKeys == #[missingKey] &&
      empty.codeOnlyPreview && empty.panelOverrides?.isNone && empty.declarationFor? valid == none &&
      panel.declPopupItems == #[.missing "dupDecl"] && valid.declPopupItems != panel.declPopupItems do
    throwError "preview rows confused the two identities"
  let context ← Graft.RenderContext.ofFiles files
  let .ok #[(_, body)] ← context.codeHtmlEntries empty | throwError "missing replayed panel"
  unless body.contains "declaration not found" do
    throwError "graft replay lost the missing declaration"

section
open AmbigA AmbigB
/--
warning: Label duplicateMixed: external Lean name 'dupDecl' is ambiguous (Verso.VersoBlueprintTests.BlueprintInformal.LeanRefs.AmbigA.dupDecl, Verso.VersoBlueprintTests.BlueprintInformal.LeanRefs.AmbigB.dupDecl, dupDecl); reference remains unresolved
---
error: Label duplicateMixed has duplicate external Lean reference '_root_.dupDecl' (canonical 'dupDecl'); previously declared as 'dupDecl'
-/
#guard_msgs in
set_option verso.blueprint.externalCode.strictResolve false in
#docs (Manual) duplicateMixed "Duplicate" :=
:::::::
:::definition "duplicateMixed" (lean := "dupDecl, _root_.dupDecl")
Ambiguous spelling and explicit namesake.
:::
:::::::
end

run_cmd Lean.Elab.Command.liftCoreM do
  if (← currentState).inventory.contains `duplicateMixed then
    throwError "a conflicting request list must fail atomically"

-- When a name is introduced later on the same node, the earlier request
-- stays missing. The valid declaration keeps its own panel and evidence.
#guard_msgs (drop warning) in
set_option verso.blueprint.externalCode.strictResolve false in
#docs (Manual) sameNodeNames "Namesakes" :=
:::::::
:::definition "mixedInline" (lean := "laterInline")
Missing at this point.
:::
```lean "mixedInline"
def _root_.laterInline : Nat := 9
```
:::theorem "mixedAttribute" (lean := "laterAttribute")
The statement is written before the attribute.
:::
:::theorem "mixedUnfinished" (lean := "laterUnfinished")
Missing before a later admitted declaration.
:::
:::theorem "proofCollision"
A theorem.
:::
:::proof "proofCollision" (lean := "sharedLater")
This proof request cannot resolve yet.
:::
:::theorem "proofControl"
Another theorem.
:::
:::proof "proofControl" (lean := "neverSelected")
Same request placement with an unrelated spelling.
:::
{blueprint_summary}
:::::::

@[blueprint "mixedAttribute"] theorem _root_.laterAttribute : True := trivial

@[blueprint "proofCollision"] theorem _root_.sharedLater : True := trivial
attribute [blueprint "proofControl"] _root_.sharedLater

/-- warning: declaration uses `sorry` -/
#guard_msgs in
@[blueprint "mixedUnfinished"] theorem _root_.laterUnfinished : True := by sorry

run_cmd Lean.Elab.Command.liftTermElabM do
  let model ← captureRenderModel none
  let files ← buildManualPreviewDataFiles manualImpls sameNodeNames (model := model)
    (logError := fun msg => throw (IO.userError msg))
  let some inlineEntry := files.manifest.findEntry? "mixedInline--statement"
    | throwError "absent inline occurrence"
  let some inlineCode := inlineEntry.codeData | throwError "absent inline data"
  let #[decl] := inlineCode.summaryLiterateDeclarations.declarations | throwError "absent inline declaration"
  unless decl.name == `laterInline && decl.provedStatus.isProved &&
      inlineCode.summaryExternalDecls.map (·.boundName?) == #[none] && inlineCode.externalChecks.isEmpty do
    throwError "missing reference overwrote an inline declaration"
  let some attr := files.manifest.findEntry? "mixedAttribute--statement" | throwError "absent attribute occurrence"
  let some code := attr.codeData | throwError "absent attribute data"
  let rows := code.displayExternalDecls
  unless rows.size == 2 && rows.any (fun r => !r.present && r.observedStatus == some .missing) &&
      rows.any (fun r => r.boundName? == some `laterAttribute && r.observedStatus == some .proved) &&
      code.externalChecks == #[(`laterAttribute, some .proved)] &&
      attr.leanCodePreviewKeys.size == 2 do
    throwError "attribute and missing spelling failed to retain separate evidence"
  for key in attr.leanCodePreviewKeys do
    let some panel := files.manifest.findEntry? key | throwError "absent panel {key}"
    let some occurrence := attr.declarationFor? panel | throwError "absent occurrence {key}"
    unless LeanCodePreviewKey.externalKey occurrence == key do throwError "panel attached to wrong request"
  let .ok snapshot ← Realizations.Assessment.run | throwError "missing assessment"
  let summary ← Commands.buildSummary snapshot
  let indexed (label decl : Name) :=
    (summary.theoremLikeIndex ++ summary.definitionIndex).any fun row =>
      row.label == label && row.leanObjects == [decl]
  unless indexed `mixedInline `laterInline && indexed `mixedAttribute `laterAttribute &&
      indexed `mixedUnfinished `laterUnfinished &&
      summary.incompleteDetails.any (fun row => row.label == `mixedUnfinished && row.decl == `laterUnfinished) do
    throwError "An unresolved spelling hid a selected declaration or its incomplete proof"
  -- Both nodes refer to the very same checked theorem. Only the spelling of
  -- their unresolved proof differs. A namesake must not affect the statement.
  for (label, written) in #[(`proofCollision, `sharedLater), (`proofControl, `neverSelected)] do
    let a := snapshot.assessmentFor label
    unless a.statement == some .complete && a.proof == some .missing && !a.isComplete &&
        indexed label `sharedLater &&
        (summary.missingLeanDecls.filter (·.label == label)).map (·.written) == [written] do
      throwError "Missing proof changed an independent statement or index on {label}"
    let some statement := (snapshot.nativeRealizationsFor label).find? (·.key.role == `statement)
      | throwError "Absent statement on {label}"
    let select := Realizations.Elaboration.selectNativeTarget snapshot.registry.contributions
      (Std.HashMap.ofArray (snapshot.nativeChecks.map fun c => (c.declaration, c))) statement.key.base
    unless (select .statement).isOk && !(select .complete).isOk do
      throwError "Unresolved proof was attributed to the wrong dependency demand on {label}"
  for label in [`mixedInline, `mixedAttribute, `mixedUnfinished] do
    unless !(snapshot.assessmentFor label).isComplete do throwError "namesake completed {label}"
  let html ← renderManualDocHtmlString manualImpls sameNodeNames (model := model)
  unless html.contains "Missing external Lean declaration: <code>laterInline</code>" &&
      html.contains "Missing external Lean declaration: <code>laterAttribute</code>" do
    throwError "missing request was linked to a different declaration"

-- A public alias can select a macro-scoped declaration. It must not attach
-- to the public theorem with the same base name, even in permissive mode.
elab "addProbeAlias " name:ident target:ident : command => Lean.Elab.Command.liftCoreM do
  let decl ← Lean.Elab.realizeGlobalConstNoOverloadWithInfo target
  modifyEnv (Lean.addAlias · name.getId decl)

macro "makeHiddenAlias " name:ident : command => `(
  section
  theorem aliasTarget : True := by sorry
  addProbeAlias $name aliasTarget
  end)

/-- warning: declaration uses `sorry` -/
#guard_msgs in
makeHiddenAlias hiddenProofAlias
theorem aliasTarget : True := trivial
addProbeAlias publicProofAlias aliasTarget

/-- error: External Lean reference 'hiddenProofAlias' selects a hidden macro-generated declaration. Pass an explicit declaration name to the macro. -/
#guard_msgs in
set_option verso.blueprint.externalCode.strictResolve false in
#docs (Manual) rejectHiddenAlias "Hidden target" :=
:::::::
:::theorem "wrongAlias" (lean := "hiddenProofAlias")
The selected theorem contains a hole.
:::
:::::::

#docs (Manual) acceptPublicAlias "Public target" :=
:::::::
:::theorem "goodAlias" (lean := "publicProofAlias")
The public theorem has a proof.
:::
:::::::

run_cmd Lean.Elab.Command.liftCoreM do
  let [(hidden, [])] ← resolveGlobalName `hiddenProofAlias | throwError "alias did not resolve"
  unless hidden.hasMacroScopes && (Data.ExternalRef.ofName hidden).boundName? == some hidden do
    throwError "constructing a reference stripped the selected declaration's scopes"
  let state ← Informal.Environment.resolvedState
  if state.inventory.contains `wrongAlias then throwError "hidden alias registered a node"
  let some node := state.inventory.get? `goodAlias | throwError "public alias lost"
  unless node.leanDecls == #[``aliasTarget] do throwError "wrong target for public alias"

end Verso.VersoBlueprintTests.BlueprintInformal.LeanRefs
