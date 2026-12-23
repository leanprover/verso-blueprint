/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Commands.Graph.Data
public import VersoBlueprint.Commands.Summary.Sections
public import VersoBlueprint.ExternalRefSnapshot.Data
public import VersoBlueprint.Math.Data
public import VersoBlueprint.Realizations.Assessment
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

def RenderModel.fromJsonString (serialized : String) : Except String RenderModel :=
  Json.parse serialized >>= fromJson?

def RenderModel.fromJsonString! (serialized : String) : RenderModel :=
  match RenderModel.fromJsonString serialized with
  | .error error => panic! s!"Invalid Blueprint render model: {error}"
  | .ok model => model

def RenderModel.fromJsonFile (path : System.FilePath) : IO (Except String RenderModel) := do
  try
    let serialized ← IO.FS.readFile path
    return (RenderModel.fromJsonString serialized).mapError fun err =>
      s!"Invalid Blueprint render model at '{path}': {err}"
  catch err =>
    return .error s!"Could not read Blueprint render model at '{path}': {err}"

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
  TraversalIndex.RenderOverviews.saveData state `realizationDocuments model.realizationDocuments

/-- Use Verso's initialization boundary for HTML, TeX and previews. -/
def RenderModel.withExtensions (model : RenderModel) (impls : ExtensionImpls) : ExtensionImpls :=
  TraversalIndex.withInitializer impls model.install

/-- A document paired with its complete project rendering context. -/
structure BlueprintDocument where
  text : Part Manual
  model : RenderModel

end Informal
