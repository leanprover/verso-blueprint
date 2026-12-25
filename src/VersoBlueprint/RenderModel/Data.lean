/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Commands.Graph.Data
public import VersoBlueprint.Commands.Summary.Sections
public import VersoBlueprint.ExternalRefSnapshot.Data
public import VersoBlueprint.Informal.CardLinks
public import VersoBlueprint.Informal.OpenWork
public import VersoBlueprint.Math.Data
public import VersoBlueprint.Realizations.Elaboration
public import VersoBlueprint.TraversalIndex

public section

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
  let index := RealizationDisplay.Index.ofRecords model.frontier.toRecords
  let state := OpenWork.install state index model.frontier
  let state := CardLinks.install state index
  TraversalIndex.RenderOverviews.saveData state `realizationDocuments model.realizationDocuments

/-- Use Verso's initialization boundary for HTML, TeX and previews. -/
def RenderModel.withExtensions (model : RenderModel) (impls : ExtensionImpls) : ExtensionImpls :=
  TraversalIndex.withInitializer impls model.install

/-- Captured project rendering data plus environment-backed docstring lookup,
passed to a project's `site` function by `#blueprint_build`. -/
structure BlueprintCapture where
  model : RenderModel
  docstring? : Name → IO (Option String) := fun _ => pure none

/-- Entry point signature for a Blueprint site built by `lake exe vbp build`. -/
abbrev SiteBuild := BlueprintCapture → List String → IO UInt32

end Informal
