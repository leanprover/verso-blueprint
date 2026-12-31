/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Commands.Summary.Data
public import VersoBlueprint.DeclSnippet.Data
public import VersoBlueprint.ExternalRefSnapshot.Data
public import VersoBlueprint.Graph
public import VersoBlueprint.Informal.Block.Model
public import VersoBlueprint.Macros.Data
public import VersoBlueprint.Realizations.Completion
public import VersoBlueprint.Realizations.Elaboration
public import VersoBlueprint.Realizations.Snapshot

public section

open Lean

namespace Informal

/-- Project an optional completed capture into the node records used by rendering.
Without a capture, checks are absent and adopted statement bodies stay hidden. -/
def RenderNode.capture (state : Informal.Environment.State)
    (snapshot? : Option Informal.Realizations.Assessment.Snapshot := none)
    (assessmentFor? : Name → Option Informal.Validation.NodeAssessment :=
      fun label => snapshot?.map (·.assessmentFor label)) :
    Array RenderNode :=
  let nativeChecks : Std.HashMap Informal.Realizations.ObjectKey
      Informal.Validation.NativeLean.CheckedDeclaration :=
    (snapshot?.map (·.nativeChecks)).getD #[] |>.foldl
      (fun checks checked => checks.insert checked.declaration checked) {}
  state.inventory.toArray.map fun (label, node) =>
    let acceptedChecks := snapshot?.map fun snapshot =>
      (snapshot.nativeCheckContracts (snapshot.nativeRealizationsFor label)).foldl (init := {}) fun statuses contract =>
        match nativeChecks[contract.object]? with
        | some checked =>
          if snapshot.acceptsNativeCheck contract checked then
            statuses.insert (contract.realization, contract.object) checked.status
          else statuses
        | none => statuses
    RenderNode.ofNode label node (node.owner.bind state.authors.get?)
      (assessmentFor? label) acceptedChecks
      (verifiedDocstring := fun key => (snapshot?.bind (·.verifiedDocstringBlocks? key)).isSome)
      (usesOn := match snapshot? with
        | some snapshot => snapshot.defaultGraphUses label
        | none => node.usesOn)

/--
Runtime rendering data captured after project imports. Its nodes become the traversal's
canonical registry; blocks contain references and presentation settings only.
-/
structure RenderModel where
  nodes : Array RenderNode := #[]
  tags : Array Data.TagDeclaration := #[]
  authors : Array (Data.AuthorId × Data.AuthorInfo) := #[]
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

/-- Captured project rendering data passed to a project's `site` function by
`#blueprint_build`. -/
structure BlueprintCapture where
  model : RenderModel
  /-- Build-local ownership for prose blocks encountered during traversal. -/
  lakeSources? : Option SourceResolution.LakeSources

/-- Render a model outside a Lake build. Custom sites should forward their capture
or use a record update to preserve the selected sources. -/
def BlueprintCapture.standalone (model : RenderModel) : BlueprintCapture :=
  { model, lakeSources? := none }

/-- Entry point signature for a Blueprint site built by `lake exe vbp build`. -/
abbrev SiteBuild := BlueprintCapture → List String → IO UInt32

end Informal
