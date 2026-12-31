/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Informal.CardLinks
public import VersoBlueprint.Informal.OpenWork
public import VersoBlueprint.Math.Render
public import VersoBlueprint.RenderModel.Data
public import VersoBlueprint.TraversalIndex

public section

open Verso.Genre.Manual

namespace Informal

/-- Initialize the same node registry later completed by document traversal. -/
def RenderModel.install (model : RenderModel) (state : TraverseState) : TraverseState :=
  let state := TraversalIndex.installRenderSources state model.nodes model.docstringBlocks
    model.projectTexPreludeChunks model.externalDeclSnippets
  let state := Informal.Math.installProjectPreludeAssets state model.projectTexPreludeChunks
  let state := TraversalIndex.RenderOverviews.saveData state `tags model.tags
  let state := TraversalIndex.RenderOverviews.saveData state `authors model.authors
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

end Informal
