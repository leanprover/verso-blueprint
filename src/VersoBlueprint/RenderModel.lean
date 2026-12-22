/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.Commands.Graph
import VersoBlueprint.Commands.Summary
import VersoBlueprint.ExternalRefSnapshot
import VersoBlueprint.Informal.OpenWork
import VersoBlueprint.Math
import VersoBlueprint.Realizations.Assessment
import VersoBlueprint.TraversalIndex

open Lean Verso Doc
open Verso.Genre (Manual)
open Verso.Genre.Manual

namespace Informal

/--
Runtime rendering data captured after project imports. Its nodes become the traversal's
canonical registry; blocks contain references and presentation settings only.
-/
structure RenderModel where
  nodes : Array RenderNode := #[]
  graph : Graph.GraphModel := {}
  summary : Commands.Summary := {}
  frontier : Frontier.Snapshot := default
  realizationDocuments : Array RealizationDocuments.Payload := #[]
  docstringBlocks : Realizations.Capture.RenderDocstrings := {}
  externalDeclSnippets : Informal.DeclSnippet.RenderExternalDeclSnippets := {}
  projectTexPreludeChunks : Array String := #[]
deriving Inhabited, FromJson, ToJson

def RenderModel.projectTexPrelude (model : RenderModel) : String :=
  Macros.joinChunks model.projectTexPreludeChunks

def RenderModel.fromJsonString! (serialized : String) : RenderModel :=
  match Json.parse serialized >>= fromJson? with
  | .error error => panic! s!"Invalid Blueprint render model: {error}"
  | .ok model => model

private def elabRenderModel (externalDeclSnippets : DeclSnippet.RenderExternalDeclSnippets)
    (snapshot : Realizations.Assessment.Snapshot) : Lean.Elab.Term.TermElabM Expr := do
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
          let definedDefs ← inv.inlineCodes.foldlM (init := #[]) fun acc code => do
            let mod? := if code.moduleName.isAnonymous then none else some code.moduleName
            let mut acc := acc
            for decl in code.definedDefs do
              let loc ← liftM <| Data.SourceLocationResult.reconcileForModule root mod? decl.sourceLocation
              acc := acc.push (CodeDeclData.ofLiterateDef decl loc)
            pure acc
          let definedTheorems ← inv.inlineCodes.foldlM (init := #[]) fun acc code => do
            let mod? := if code.moduleName.isAnonymous then none else some code.moduleName
            let mut acc := acc
            for decl in code.definedTheorems do
              let loc ← liftM <| Data.SourceLocationResult.reconcileForModule root mod? decl.sourceLocation
              acc := acc.push (CodeDeclData.ofLiterateThm decl loc)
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
  let serialized := (toJson model).compress
  Lean.Elab.Term.elabTerm (← `(RenderModel.fromJsonString! $(quote serialized))) none

/-- Capture runtime data without carrying a Lean environment into the generator. -/
elab "blueprint_render_model%" : term => do
  Environment.reportImportedConflicts
  let externalDeclSnippets ← checkedExternalDeclSnippetStore
  Realizations.Assessment.elabRender (elabRenderModel externalDeclSnippets)

def RenderModel.resolveStatementBlocks? (model : RenderModel) (ref : StatementBlocksRef) :
    Option Realizations.Capture.PreparedBlocks :=
  ref.resolve? model.docstringBlocks.lookup?

/-- Initialize the same node registry later completed by document traversal. -/
def RenderModel.install (model : RenderModel) (state : TraverseState) : TraverseState :=
  let state := TraversalIndex.installRenderSources state model.nodes model.docstringBlocks
    model.projectTexPreludeChunks model.externalDeclSnippets
  let state := TraversalIndex.RenderOverviews.saveData state `graph model.graph
  let state := TraversalIndex.RenderOverviews.saveData state `summary model.summary
  let state := TraversalIndex.RenderOverviews.saveData state `completion model.summary.completion
  let state := TraversalIndex.RenderOverviews.saveData state `frontier model.frontier
  let state := OpenWork.install state model.frontier
  TraversalIndex.RenderOverviews.saveData state `realizationDocuments model.realizationDocuments

/-- Use Verso's initialization boundary for HTML, TeX and previews. -/
def RenderModel.withExtensions (model : RenderModel) (impls : ExtensionImpls) : ExtensionImpls :=
  TraversalIndex.withInitializer impls model.install

/-- A document paired with its complete project rendering context. -/
structure BlueprintDocument where
  text : Part Manual
  model : RenderModel

/-- Capture once at the project boundary; wrappers pass the selected model explicitly. -/
def BlueprintDocument.capture (text : Part Manual)
    (model : RenderModel := by exact blueprint_render_model%) : BlueprintDocument :=
  { text, model }

end Informal
