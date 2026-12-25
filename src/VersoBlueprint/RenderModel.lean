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

/-- Reject environments whose imported facts are hidden or conflicting. -/
private def checkCaptureEnvironment : Lean.Elab.Term.TermElabM Unit := do
  if (← getEnv).header.isModule then
    throwError "Blueprint capture cannot run from inside a `module` file because Lean hides imported `.olean.private` proof bodies and `.olean.server` docstrings/ranges. Run `lake exe vbp build` (which runs `#blueprint_build` from a disposable non-module wrapper) or invoke `#blueprint_build` from a non-module file; see `doc/GETTING_STARTED.md`."
  Environment.reportImportedConflicts

/-- Project an assessed realization snapshot and the current environment into a
typed `RenderModel`. -/
def RenderModel.ofSnapshot (snapshot : Realizations.Assessment.Snapshot) :
    Lean.Elab.Term.TermElabM RenderModel := do
  checkCaptureEnvironment
  let env ← getEnv
  let state := Environment.informalExt.getState env
  let externalDeclSnippets ← checkedExternalDeclSnippetStore (state.inventory.toArray.map (·.2))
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
          let sourceInfo : Lean.NameMap (Option Name × Data.SourceLocationResult) :=
            inv.inlineCodes.foldl (init := {}) fun acc code =>
              let mod? := if code.moduleName.isAnonymous then none else some code.moduleName
              let acc := code.definedDefs.foldl (init := acc) fun acc decl =>
                acc.insert decl.name.eraseMacroScopes (mod?, decl.sourceLocation)
              code.definedTheorems.foldl (init := acc) fun acc decl =>
                acc.insert decl.name.eraseMacroScopes (mod?, decl.sourceLocation)
          let reconcileDecl (entry : CodeDeclData) : Lean.Elab.Term.TermElabM CodeDeclData := do
            match sourceInfo.get? entry.name.eraseMacroScopes with
            | some (mod?, rawLoc) =>
              let sourceLocation ← liftM <| Data.SourceLocationResult.reconcileForModule root mod? rawLoc
              pure { entry with sourceLocation }
            | none => pure entry
          let definedDefs ← node.literateDeclarations.definedDefs.mapM reconcileDecl
          let definedTheorems ← node.literateDeclarations.definedTheorems.mapM reconcileDecl
          pure { definedDefs, definedTheorems }
        | none => pure node.literateDeclarations
      pure { node with externalRefs, proofExternalRefs, literateDeclarations
                       completion := completion.byNode.get? node.label }
  let graph := Graph.buildModel snapshot (snapshot.registry.nodes.map (·.label))
    (groupTitles := state.groups.toArray) (assessmentFor := assessmentFor) (actionableStages := actionableStages)
  let summary ← Commands.buildSummary snapshot (assessmentFor := assessmentFor)
    (actionableStages := actionableStages) (completion := completion.progress)
  let projectTexPreludeChunks := Macros.texPreludeChunksOfEnv env
  return {
    nodes, graph, summary
    frontier
    realizationDocuments
    docstringBlocks := snapshot.renderDocstringBlocks
    externalDeclSnippets
    projectTexPreludeChunks }

/-- Capture the project's typed `RenderModel` through the single configured
realization projection (`Realizations.Assessment.elabRender`). -/
def captureRenderModel : Lean.Elab.Term.TermElabM RenderModel := do
  checkCaptureEnvironment
  Realizations.Assessment.elabRender RenderModel.ofSnapshot

/-- Capture the project's typed `RenderModel` together with an environment-backed
docstring lookup for site builders invoked via `#blueprint_build`. -/
def captureBlueprint : Lean.Elab.Term.TermElabM BlueprintCapture := do
  let model ← captureRenderModel
  let env ← getEnv
  let opts ← getOptions
  return {
    model
    docstring? := fun decl => Lean.findDocString? env decl (options := opts)
  }

end Informal

end
