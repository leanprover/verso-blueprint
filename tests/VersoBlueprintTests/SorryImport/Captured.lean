/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.Blueprint.Support
import VersoBlueprintTests.SorryImport.Provider

open Lean Verso Genre Manual Informal Informal.Data

namespace Verso.VersoBlueprintTests.SorryImport.Captured

@[blueprint "sorry.capture.type-only" (autoDeps := false)]
theorem capturedTypeOnly : sorryImportSpec := True.intro

@[blueprint "sorry.capture.both" (autoDeps := false)]
theorem capturedBoth : sorryImportSpec := by sorry

@[blueprint "sorry.capture.proof-only" (autoDeps := false)]
theorem capturedProofOnly : True := sorryImportAdmitted

@[blueprint "sorry.capture.complete" (autoDeps := false)]
theorem capturedComplete : True := True.intro

#docs (Manual) statusCaptureDoc "Captured status evidence" :=
:::::::
:::theorem "sorry.capture.external" (lean := "capturedBoth")
The external attachment retains simultaneous statement and proof gaps.
:::

:::theorem "sorry.capture.inline"
A checked proof can depend on an admitted helper without a Blueprint edge.
:::

```lean "sorry.capture.inline"
theorem inlineStatusComposition : True :=
  sorryImportAdmitted
```

:::definition "sorry.capture.inline-record"
A direct hole in a constructor field belongs to the structure's statement.
:::

```lean "sorry.capture.inline-record"
structure InlineIncompleteRecord where
  payload : (by sorry : Type)
```
:::::::

private def capturedStatus? (model : RenderModel) (label : String) : Option ProvedStatus := do
  let node ← model.nodes.find? (·.label == Name.mkSimple label)
  let (_, status) ← node.statementExternalChecks[0]?
  status

private def capturedAssessment? (model : RenderModel) (label : String) : Option Validation.NodeAssessment := do
  let node ← model.nodes.find? (·.label == Name.mkSimple label)
  node.assessment

/-- info: true -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM Bool from do
  let model ← Informal.captureRenderModel none
  let statement : SorryInfo := { location := .statement, origin := .dependency }
  let proof : SorryInfo := { location := .proof }
  let inheritedProof : SorryInfo := { location := .proof, origin := .dependency }
  pure <|
    capturedStatus? model "sorry.capture.type-only" == some (.incomplete { knownSorry := #[statement] }) &&
      capturedStatus? model "sorry.capture.both" == some (.incomplete { knownSorry := #[statement, proof, inheritedProof] }) &&
      capturedStatus? model "sorry.capture.proof-only" == some (.incomplete { knownSorry := #[inheritedProof] }) &&
      capturedStatus? model "sorry.capture.complete" == some .proved &&
      capturedStatus? model "sorry.capture.external" == capturedStatus? model "sorry.capture.both"

/-- info: #[] -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM (Array String) from do
  let model ← Informal.captureRenderModel none
  let stageMap := model.frontier.actionableStageMap
  let graphNode? (label : String) :=
    model.graph.nodes.find? (·.label == Name.mkSimple label)
  let summaryStatus (label : String) :=
    model.summary.incompleteDetails.find? (·.label == Name.mkSimple label) |>.map (·.status)
  let graphMatchesAssessment (label : String) := Id.run do
    let some renderNode := model.nodes.find? (·.label == Name.mkSimple label) | return false
    let some graphNode := graphNode? label | return false
    let some assessment := renderNode.assessment | return false
    (graphNode.statementStatus, graphNode.proofStatus) == Graph.statusesForAssessment assessment graphNode.actionableStage &&
      graphNode.actionableStage == stageMap.get? graphNode.label
  let checks : Array (String × Bool) := #[
    ("graph projects the captured native status", ["sorry.capture.type-only", "sorry.capture.both",
      "sorry.capture.proof-only", "sorry.capture.inline", "sorry.capture.complete"].all graphMatchesAssessment),
    ("type-only source gap is retained", (summaryStatus "sorry.capture.type-only").any
      (fun status => status.hasTypeGap && !status.hasProofGap)),
    ("type and proof source gaps are retained", (summaryStatus "sorry.capture.both").any
      (fun status => status.hasTypeGap && status.hasProofGap)),
    ("transitive source hole is retained", (summaryStatus "sorry.capture.inline").any
      (fun status => status.dependsOnSorry && !status.containsExplicitSorry)),
    ("complete declaration is absent from incomplete details", (summaryStatus "sorry.capture.complete").isNone),
    ("incomplete source declarations remain inventoried", model.summary.incompleteDecls > 5),
    ("fresh native summary retains inline record type hole", (summaryStatus "sorry.capture.inline-record").any
      (fun status => status.hasTypeGap && status.containsExplicitSorry)),
    ("native proof completeness remains separate", (capturedAssessment? model "sorry.capture.both").any fun assessment =>
      assessment.hasBodyRequirement && !assessment.isLocallyComplete)]
  pure <| checks.filterMap fun (name, ok) => if ok then none else some name

-- Captured producer evidence survives duplicate snapshot merging, including a
-- later consumer whose neutral lookup contributes no additional evidence.
/-- info: true -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM Bool from do
  let model ← Informal.captureRenderModel none
  pure <| match capturedStatus? model "sorry.capture.both" with
  | none => false
  | some status =>
    let merged := status.mergeConservative .proved
    merged == status && merged.mergeConservative status == status &&
      merged.hasTypeGap && merged.hasProofGap && merged.containsExplicitSorry && merged.dependsOnSorry

end Verso.VersoBlueprintTests.SorryImport.Captured
