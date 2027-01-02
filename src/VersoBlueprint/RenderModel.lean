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
public meta import VersoBlueprint.DirectiveArgParsing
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

/-- Raw inline-declaration source locations captured per node before workspace reconciliation. -/
private abbrev InlineDeclLocations := Lean.NameMap (Option Name × Data.SourceLocationResult)

/-- Purely projected site data before IO source-link and path reconciliation.
`model` stays private to this staging boundary until `finishSite` reconciles its nodes. -/
private structure ProjectedSite where
  model : RenderModel
  inlineLocations : Std.HashMap Name InlineDeclLocations

/-- Reject nodes (including those populated via `Environment.contribute` or off-site)
that reference tags not declared with `:::tag`. -/
private def checkDeclaredNodeTags (state : Environment.State) :
    Lean.Elab.Term.TermElabM Unit := do
  let mut missing : Array (Name × String) := #[]
  for (label, node) in state.inventory.toArray do
    for tag in node.tags do
      unless state.tags.contains tag do
        missing := missing.push (label, tag)
  unless missing.isEmpty do
    let sorted := missing.qsort fun a b =>
      Data.Label.publicString a.1 < Data.Label.publicString b.1 ||
        (Data.Label.publicString a.1 == Data.Label.publicString b.1 && a.2 < b.2)
    let lines := sorted.map fun (label, tag) =>
      s!"Label {label} uses unknown tag '{tag}'; declare it first with ':::tag'"
    throwError "{String.intercalate "\n" lines.toList}"

/-- Stage 1: collect the inventory, options and snippets inside `TermElabM`. -/
private def collectSite (snapshot : Realizations.Assessment.Snapshot) :
    Lean.Elab.Term.TermElabM CollectedSite := do
  checkCaptureEnvironment
  let env ← getEnv
  let options ← getOptions
  let state := Environment.informalExt.getState env
  checkDeclaredNodeTags state
  let externalDeclSnippets ← checkedExternalDeclSnippetStore state.inventory
  let projectTexPreludeChunks := Macros.texPreludeChunksOfEnv env
  return {
    snapshot
    state
    options
    projectTexPreludeChunks
    externalDeclSnippets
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
  let tags : Array Data.TagDeclaration := state.declaredTags
  let authors := state.authors.toArray.qsort fun a b =>
    Data.Label.publicString a.1 < Data.Label.publicString b.1
  {
    model := {
      nodes
      tags
      authors
      graph
      summary
      frontier
      realizationDocuments
      docstringBlocks := snapshot.renderDocstringBlocks
      externalDeclSnippets := collected.externalDeclSnippets
      projectTexPreludeChunks := collected.projectTexPreludeChunks
    }
    inlineLocations
  }

/-- Stage 3: use the capture's bound refresher for external declarations and
reconcile each inline module and path pair once across the site. -/
private def finishSite (root : System.FilePath) (refreshExternalRef : ExternalRefRefresher)
    (lakeSources? : Option SourceResolution.LakeSources) (projected : ProjectedSite) : IO RenderModel := do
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
        let res ← Data.SourceLocationResult.reconcilePathForModule root mod? loc.path lakeSources?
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
def RenderModel.ofSnapshot (lakeSources? : Option SourceResolution.LakeSources)
    (snapshot : Realizations.Assessment.Snapshot) :
    Lean.Elab.Term.TermElabM RenderModel := do
  let collected ← collectSite snapshot
  let projected := projectSite collected
  let root ← workspaceRoot
  let refresh ← makeExternalRefRefresher collected.options root lakeSources?
  liftM <| finishSite root refresh lakeSources? projected

/-- Capture the project's typed `RenderModel` through the single configured
realization projection (`Realizations.Assessment.elabRender`). -/
def captureRenderModel (lakeSources? : Option SourceResolution.LakeSources) :
    Lean.Elab.Term.TermElabM RenderModel := do
  checkCaptureEnvironment
  Realizations.Assessment.elabRender (RenderModel.ofSnapshot lakeSources?)

/-- Capture the project's typed `RenderModel` for site builders invoked via
`#blueprint_build`. -/
def captureBlueprint (lakeSources? : Option SourceResolution.LakeSources) :
    Lean.Elab.Term.TermElabM BlueprintCapture := do
  let model ← captureRenderModel lakeSources?
  return { model, lakeSources? }

end Informal

end
