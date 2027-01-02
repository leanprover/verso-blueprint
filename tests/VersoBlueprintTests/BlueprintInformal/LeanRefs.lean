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
  let opts ← getOptions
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
  unless ref.present && ref.canonical == ``AmbigA.uniqueDecl &&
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
      (extInlineNode.nativeRefsOn `statement).any (fun ref => ref.canonical == `Nat.add) &&
      (inlineExtNode.nativeRefsOn `statement).any (fun ref => ref.canonical == `Nat.add) &&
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
        ref.kind == .induct &&
        ref.canonical == `Verso.VersoBlueprintTests.BlueprintInformal.LeanRefs.AttachedInductive &&
        ref.renderError?.isNone &&
        (Informal.externalDeclSnippetLookup? env ref.canonical).isSome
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

end Verso.VersoBlueprintTests.BlueprintInformal.LeanRefs
