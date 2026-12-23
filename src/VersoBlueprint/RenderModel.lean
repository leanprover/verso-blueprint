/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.RenderModel.Data
public meta import VersoBlueprint.RenderModel.Data
public meta import VersoBlueprint.Commands.Graph.Data
public meta import VersoBlueprint.Commands.Summary.Collect
public meta import VersoBlueprint.ExternalRefSnapshot
public meta import VersoBlueprint.ExternalRefSnapshot.Data
public meta import VersoBlueprint.Macros.Data
public meta import VersoBlueprint.Realizations.Assessment
public meta import VersoBlueprint.TraversalIndex

public meta section

open Lean Verso Doc
open Verso.Genre (Manual)
open Verso.Genre.Manual

namespace Informal

private def serializeRenderModel (externalDeclSnippets : DeclSnippet.RenderExternalDeclSnippets)
    (snapshot : Realizations.Assessment.Snapshot) : Lean.Elab.Term.TermElabM String := do
  let env ← getEnv
  let state := Environment.informalExt.getState env
  let (completion, frontier, realizationDocuments) := snapshot.completionWithFrontier
  let actionableStages := frontier.actionableStageMap
  let assessments := snapshot.assessmentMap
  let assessmentFor (label : Name) :=
    match assessments.get? label with
    | some assessment => assessment
    | none => snapshot.assessmentFor label
  let projectOpts ← getOptions
  let root ← workspaceRoot
  let nodes ← (TraversalIndex.Nodes.capture state (some snapshot)
    (fun label => some (assessmentFor label))).mapM fun node => do
      let externalRefs ← liftM <| node.externalRefs.mapM (refreshExternalRefSourceHref projectOpts root)
      let proofExternalRefs ← liftM <| node.proofExternalRefs.mapM (refreshExternalRefSourceHref projectOpts root)
      let literateDeclarations ← match state.inventory.get? node.label with
        | some inv =>
          let capturedDefs := node.literateDeclarations.definedDefs
          let capturedThms := node.literateDeclarations.definedTheorems
          let definedDefs ← inv.inlineCodes.foldlM (init := #[]) fun acc code => do
            let mod? := if code.moduleName.isAnonymous then none else some code.moduleName
            let mut acc := acc
            for decl in code.definedDefs do
              let loc ← liftM <| Data.SourceLocationResult.reconcileForModule root mod? decl.sourceLocation
              let entry := CodeDeclData.ofLiterateDef decl loc
              let provedStatus := match capturedDefs[acc.size]? with
                | some found => if found.name == entry.name then found.provedStatus else entry.provedStatus
                | none => entry.provedStatus
              acc := acc.push { entry with provedStatus }
            pure acc
          let definedTheorems ← inv.inlineCodes.foldlM (init := #[]) fun acc code => do
            let mod? := if code.moduleName.isAnonymous then none else some code.moduleName
            let mut acc := acc
            for decl in code.definedTheorems do
              let loc ← liftM <| Data.SourceLocationResult.reconcileForModule root mod? decl.sourceLocation
              let entry := CodeDeclData.ofLiterateThm decl loc
              let provedStatus := match capturedThms[acc.size]? with
                | some found => if found.name == entry.name then found.provedStatus else entry.provedStatus
                | none => entry.provedStatus
              acc := acc.push { entry with provedStatus }
            pure acc
          pure { definedDefs, definedTheorems }
        | none => pure node.literateDeclarations
      pure { node with externalRefs, proofExternalRefs, literateDeclarations
                       completion := completion.byNode.get? node.label }
  let graph := Graph.buildModel snapshot (snapshot.registry.nodes.map (·.label))
    (groupTitles := state.groups.toArray) (assessmentFor := assessmentFor) (actionableStages := actionableStages)
  let summary ← Commands.buildSummary snapshot (assessmentFor := assessmentFor)
    (actionableStages := actionableStages) (completion := completion.progress)
  let projectTexPreludeChunks := Macros.texPreludeChunksOfEnv env
  let model : RenderModel := {
    nodes, graph, summary
    frontier
    realizationDocuments
    docstringBlocks := snapshot.renderDocstringBlocks
    externalDeclSnippets
    projectTexPreludeChunks }
  return (toJson model).compress

/-- Single canonical Blueprint capture entry point returning compressed `RenderModel` JSON. -/
def captureRenderModelJson : Lean.Elab.Term.TermElabM String := do
  Environment.reportImportedConflicts
  let externalDeclSnippets ← refreshCheckedExternalDeclSnippetStore
  Realizations.Assessment.renderToString (serializeRenderModel externalDeclSnippets)

/-- Write the captured `RenderModel` JSON directly to `path` without quoting it into a Lean term.
Used by `vbp build`'s out-of-`Main` capture step. -/
def writeRenderModelToFile (path : System.FilePath) : Lean.Elab.Command.CommandElabM Unit := do
  let serialized ← Lean.Elab.Command.liftTermElabM <|
    withOptions (fun opts => maxHeartbeats.set opts 0) do
      Core.withCurrHeartbeats captureRenderModelJson
  IO.FS.writeFile path serialized

/-- Write the captured `RenderModel` JSON to the file named by `VBP_CAPTURE_OUTPUT_FILE`. -/
def writeRenderModelFromEnv : Lean.Elab.Command.CommandElabM Unit := do
  let some rawPath ← IO.getEnv "VBP_CAPTURE_OUTPUT_FILE"
    | throwError "VBP_CAPTURE_OUTPUT_FILE environment variable is not set"
  if rawPath.trimAscii.isEmpty then
    throwError "VBP_CAPTURE_OUTPUT_FILE environment variable is empty"
  writeRenderModelToFile (System.FilePath.mk rawPath)

/-- Internal/test elaborator capturing runtime data in the current environment.
Production projects use `lake exe vbp build`, which captures via `writeRenderModelFromEnv`
outside `*Main.lean`. -/
elab "blueprint_render_model%" : term => do
  let serialized ← captureRenderModelJson
  Lean.Elab.Term.elabTerm (← `(RenderModel.fromJsonString! $(quote serialized))) none

end Informal

end

public section

open Verso Doc
open Verso.Genre (Manual)

namespace Informal

/-- Capture once at the project boundary; wrappers pass the selected model explicitly. -/
def BlueprintDocument.capture (text : Part Manual)
    (model : RenderModel := by exact blueprint_render_model%) : BlueprintDocument :=
  { text, model }

end Informal

end
