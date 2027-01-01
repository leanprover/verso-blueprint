/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.Blueprint.Support
import VersoBlueprintTests.BlueprintInformal.Shared

open Lean
open Verso Genre Manual
open Informal
open Verso.VersoBlueprintTests.Blueprint.Support
open Verso.VersoBlueprintTests.BlueprintInformal.Shared

namespace Verso.VersoBlueprintTests.BlueprintInformal.Structure

private def manualImpls : ExtensionImpls := extension_impls%

elab "retainedBlueprintBodyBlock" : term => do
  logInfo "retained Blueprint body elaborated"
  Lean.Elab.Term.elabTerm
    (← ``((Verso.Doc.Block.para #[Verso.Doc.Inline.text "Retained body output."] :
      Verso.Doc.Block Verso.Genre.Manual))) none

@[code_block]
def retainedBodyProbe : Verso.Doc.Elab.CodeBlockExpanderOf Unit
  | _, _ => do
    `(retainedBlueprintBodyBlock)

/--
info: retained Blueprint body elaborated
-/
#guard_msgs in
#docs (Manual) retainedBodyDoc "Retained Body" :=
:::::::
:::definition "retained.body"
```retainedBodyProbe
probe
```
:::
:::::::

/-- info: true -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM Bool from do
  let model ← Informal.captureRenderModel none
  let out ← renderManualDocHtmlString manualImpls retainedBodyDoc (model := model)
  pure <| hasSubstr out "Retained body output."

#docs (Manual) groupHeaderDoc "Group Header" :=
:::::::
:::group "grp.quoted"
A "quoted" heading.
:::
:::::::

/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let state ← currentState
    pure <| state.groups.get? (Name.mkSimple "grp.quoted") == some "A \"quoted\" heading."

/--
error: Label «dup.statement» already defined
-/
#guard_msgs in
#docs (Manual) duplicateStatementRejected "Duplicate Statement Rejected" :=
:::::::
:::definition "dup.statement"
First statement.
:::

:::definition "dup.statement"
Second statement.
:::
:::::::

/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let state ← currentState
    let some node := state.inventory.get? (Name.mkSimple "dup.statement")
      | return false
    pure ((node.proseView `blueprintFixtures `verso `statement).isSome && (node.proseView `blueprintFixtures `verso `proof).isNone)

#docs (Manual) propositionKindDoc "Proposition Kind" :=
:::::::
:::proposition "prop.kind"
Proposition body.
:::
:::::::

/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let state ← currentState
    let some node := state.inventory.get? (Name.mkSimple "prop.kind")
      | return false
    pure (node.kind == .proposition && (node.proseView `blueprintFixtures `verso `statement).isSome)

/--
error: Cannot find proof for label «ghost.proof»
-/
#guard_msgs in
#docs (Manual) proofWithoutStatementRejected "Proof Without Statement Rejected" :=
:::::::
:::proof "ghost.proof"
Ghost proof body.
:::
:::::::

/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let state ← currentState
    pure <| !(state.inventory.contains (Name.mkSimple "ghost.proof"))

end Verso.VersoBlueprintTests.BlueprintInformal.Structure
