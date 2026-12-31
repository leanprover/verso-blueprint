/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.RenderModel.Data
public import VersoBlueprint.RenderModel.Install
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

/-- Environment-derived capture inputs collected in `TermElabM`, before pure projection
and IO source-link/path finalization. -/
private structure CollectedSite where
  snapshot : Realizations.Assessment.Snapshot
  state : Environment.State
  options : Lean.Options
  projectTexPreludeChunks : Array String
  externalDeclSnippets : Informal.DeclSnippet.RenderExternalDeclSnippets
  externalRefFacts : ExternalRefEnvFacts

/-- Raw inline-declaration source locations captured per node before workspace reconciliation. -/
private abbrev InlineDeclLocations := Lean.NameMap (Option Name × Data.SourceLocationResult)

/-- Purely projected site data before IO source-link and path reconciliation.
`model` stays private to this staging boundary until `finishSite` reconciles its nodes. -/
private structure ProjectedSite where
  model : RenderModel
  inlineLocations : Std.HashMap Name InlineDeclLocations
  options : Lean.Options
  externalRefFacts : ExternalRefEnvFacts

/-- Stage 1: collect all `Environment`/options/declaration-range facts inside `TermElabM`. -/
private def collectSite (snapshot : Realizations.Assessment.Snapshot) :
    Lean.Elab.Term.TermElabM CollectedSite := do
  checkCaptureEnvironment
  let env ← getEnv
  let options ← getOptions
  let state := Environment.informalExt.getState env
  let externalCanonicals := presentExternalCanonicals (state.inventory.toArray.map (·.2))
  let externalDeclSnippets ← checkedExternalDeclSnippetStore externalCanonicals
  let externalRefFacts ← ExternalRefEnvFacts.collect externalCanonicals
  let projectTexPreludeChunks := Macros.texPreludeChunksOfEnv env
  return {
    snapshot
    state
    options
    projectTexPreludeChunks
    externalDeclSnippets
    externalRefFacts
  }

/-- Stage 2: pure projection from collected capture data to nodes, graph, summary,
frontier, and raw inline-declaration locations (no `TermElabM` or `IO`). -/
private def projectSite (collected : CollectedSite) : ProjectedSite :=
  let snapshot := collected.snapshot
  let state := collected.state
  let (completion, frontier, realizationDocuments) := snapshot.completionWithFrontier
  let actionableStages := frontier.actionableStageMap
  let assessments := snapshot.assessmentMap
  let assessmentFor (label : Name) :=
    match assessments.get? label with
    | some assessment => assessment
    | none => snapshot.assessmentFor label
  let rawNodes := Informal.RenderNode.capture state (some snapshot)
    (fun label => some (assessmentFor label))
  let nodes := rawNodes.map fun node =>
    { node with completion := completion.byNode.get? node.label }
  let inlineLocations : Std.HashMap Name InlineDeclLocations :=
    rawNodes.foldl (init := {}) fun acc node =>
      match state.inventory.get? node.label with
      | some inv =>
        if inv.inlineCodes.isEmpty then acc else
          let sourceInfo : InlineDeclLocations :=
            inv.inlineCodes.foldl (init := {}) fun acc code =>
              let mod? := if code.moduleName.isAnonymous then none else some code.moduleName
              let acc := code.definedDefs.foldl (init := acc) fun acc decl =>
                acc.insert decl.name.eraseMacroScopes (mod?, decl.sourceLocation)
              code.definedTheorems.foldl (init := acc) fun acc decl =>
                acc.insert decl.name.eraseMacroScopes (mod?, decl.sourceLocation)
          acc.insert node.label sourceInfo
      | none => acc
  let graph := Graph.buildModel snapshot (snapshot.registry.nodes.map (·.label))
    (groupTitles := state.groups.toArray) (assessmentFor := assessmentFor) (actionableStages := actionableStages)
  let showDebugDiagnostics :=
    collected.options.get
      Commands.verso.blueprint.summary.debugDiagnostics.name
      Commands.verso.blueprint.summary.debugDiagnostics.defValue
  let summary := Commands.buildSummaryPure state snapshot showDebugDiagnostics
    (assessmentFor := assessmentFor) (actionableStages := actionableStages) (completion := completion.progress)
  {
    model := {
      nodes
      graph
      summary
      frontier
      realizationDocuments
      docstringBlocks := snapshot.renderDocstringBlocks
      externalDeclSnippets := collected.externalDeclSnippets
      projectTexPreludeChunks := collected.projectTexPreludeChunks
    }
    inlineLocations
    options := collected.options
    externalRefFacts := collected.externalRefFacts
  }

/-- Stage 3: IO-only finalization of external declaration source links and inline
declaration source paths, deduplicating search paths, `.olean` lookups, external ref
resolution, and module path reconciliation across all nodes. -/
private def finishSite (root : System.FilePath) (projected : ProjectedSite) : IO RenderModel := do
  let refreshExternalRef ← makeExternalRefRefresher projected.options root projected.externalRefFacts
  let reconcileCache ← IO.mkRef ({} : Std.HashMap (Option Name × String) (Except String String))
  let reconcileCached (mod? : Option Name) (rawLoc : Data.SourceLocationResult) :
      IO Data.SourceLocationResult := do
    let some loc := rawLoc.location | return rawLoc
    if !rawLoc.ok then
      return rawLoc
    let key := (mod?, loc.path)
    let reconciled ← match (← reconcileCache.get)[key]? with
      | some cached => pure cached
      | none =>
        let res ← Data.SourceLocationResult.reconcilePathForModule root mod? loc.path
        reconcileCache.modify (·.insert key res)
        pure res
    return Data.SourceLocationResult.applyReconciledPath rawLoc reconciled
  let nodes ← projected.model.nodes.mapM fun node => do
    let externalRefs ← node.externalRefs.mapM refreshExternalRef
    let proofExternalRefs ← node.proofExternalRefs.mapM refreshExternalRef
    let literateDeclarations ← match projected.inlineLocations.get? node.label with
      | some sourceInfo =>
        let reconcileDecl (entry : CodeDeclData) : IO CodeDeclData := do
          match sourceInfo.get? entry.name.eraseMacroScopes with
          | some (mod?, rawLoc) =>
            let sourceLocation ← reconcileCached mod? rawLoc
            pure { entry with sourceLocation }
          | none => pure entry
        let definedDefs ← node.literateDeclarations.definedDefs.mapM reconcileDecl
        let definedTheorems ← node.literateDeclarations.definedTheorems.mapM reconcileDecl
        pure { definedDefs, definedTheorems }
      | none => pure node.literateDeclarations
    pure { node with
      externalRefs
      proofExternalRefs
      literateDeclarations }
  return { projected.model with nodes }

/-- Project an assessed realization snapshot and the current environment into a
typed `RenderModel`. -/
def RenderModel.ofSnapshot (snapshot : Realizations.Assessment.Snapshot) :
    Lean.Elab.Term.TermElabM RenderModel := do
  let collected ← collectSite snapshot
  let projected := projectSite collected
  let root ← workspaceRoot
  liftM <| finishSite root projected

/-- Capture the project's typed `RenderModel` through the single configured
realization projection (`Realizations.Assessment.elabRender`). -/
def captureRenderModel : Lean.Elab.Term.TermElabM RenderModel := do
  checkCaptureEnvironment
  Realizations.Assessment.elabRender RenderModel.ofSnapshot

/-- Capture the project's typed `RenderModel` for site builders invoked via
`#blueprint_build`. -/
def captureBlueprint : Lean.Elab.Term.TermElabM BlueprintCapture := do
  let model ← captureRenderModel
  return { model }

end Informal

end
