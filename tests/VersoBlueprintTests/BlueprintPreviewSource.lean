/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.Blueprint.Support
import VersoBlueprintTests.BlueprintPreviewSource.Provider
import VersoBlueprint.GraphApi
import VersoBlueprint.Lib.PreviewSource
import VersoBlueprint.Realizations.Assessment

open Lean
open Informal
open Verso.VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintPreviewSource

-- A statement-only surface must stay empty for a proof-only node. General
-- previews keep their proof fallback, before and after capture.
#eval show Lean.Elab.Term.TermElabM Unit from do
  let env ← getEnv
  let .ok snapshot ← Realizations.Assessment.run | throwError "Preview capture failed"
  let statement := Name.mkSimple "preview.imported"
  let proof := Name.mkSimple "preview.proof_fallback"
  for select in #[fun label facet? => PreviewSource.environmentSelection? env label facet?,
      fun label facet? => PreviewSource.capturedSelection? env label snapshot facet?] do
    unless (select proof (some .statement)).isNone &&
        (select statement (some .proof)).isNone &&
        (select proof none).any (·.key == PreviewCache.proofKey proof) &&
        (select proof (some .proof)).any (·.key == PreviewCache.proofKey proof) &&
        (select statement (some .statement)).any (·.key == PreviewCache.statementKey statement) do
      throwError "Preview selection did not respect the requested facet"

/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let label := Name.mkSimple "preview.imported"
    let some selection := Informal.PreviewSource.environmentSelection? (← getEnv) label
      | return false
    pure <|
      selection.facet == .statement &&
      selection.key == PreviewCache.statementKey label &&
      !selection.blocks.isEmpty

/-- info: true -/
#guard_msgs in
#eval
  show CoreM Bool from do
    let label := Name.mkSimple "preview.proof_fallback"
    let some selection := Informal.PreviewSource.environmentSelection? (← getEnv) label
      | return false
    pure <|
      selection.facet == .proof &&
      selection.key == PreviewCache.proofKey label &&
      !selection.blocks.isEmpty

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel
    let (_out, st) ← renderManualDocHtmlStringAndState extension_impls%
      Verso.VersoBlueprintTests.BlueprintPreviewSource.Provider.proofFallbackPreviewSourceDoc
      (model := model)
    let label := Name.mkSimple "preview.proof_fallback"
    let entry? := Informal.PreviewSource.traversalEntry? st label
    let lookupKey? := Informal.PreviewSource.traversalLookupKey? st label
    pure <|
      match entry?, lookupKey? with
      | some entry, some lookupKey =>
        entry.facet == .proof &&
        !entry.blocks.isEmpty &&
        lookupKey == PreviewCache.proofKey label
      | _, _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel
    let (_out, st) ← renderManualDocHtmlStringAndState extension_impls%
      Verso.VersoBlueprintTests.BlueprintPreviewSource.Provider.proofFallbackPreviewSourceDoc
      (model := model)
    let label := Name.mkSimple "preview.proof_fallback"
    let proofKey := PreviewCache.proofKey label
    let decoded := Informal.TraversalIndex.TraversalPreviews.entries st
    let entries := decoded.filterMap fun
      | .ok entry => some entry
      | .error _ => none
    pure <|
      decoded.all (fun
        | .ok _ => true
        | .error _ => false) &&
      entries.any (fun stored =>
        stored.canonicalName == proofKey &&
        stored.data.label == label &&
        stored.data.facet == .proof &&
        !stored.data.blocks.isEmpty)

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel
    let (_out, st) ← renderManualDocHtmlStringAndState extension_impls%
      Verso.VersoBlueprintTests.BlueprintPreviewSource.Provider.proofFallbackPreviewSourceDoc
      (model := model)
    let label := Name.mkSimple "preview.proof_fallback"
    let statementKey := PreviewCache.statementKey label
    let proofKey := PreviewCache.proofKey label
    let semantic : Informal.Graph.GraphModel := {
      nodes := #[{
        label
        title := "Proof fallback"
        displayLabel := "Proof fallback"
        previewKey := PreviewKey.ofString? statementKey
        visual := { fillcolor := "#ffffff" }
      }]
    }
    let finalized ← IO.ofExcept <| Informal.GraphApi.finishData st "preview-proof-fallback" semantic {}
    pure <|
      match finalized.nodes[0]? with
      | some node =>
        node.previewKey == PreviewKey.ofString? proofKey &&
        finalized.variants.any (fun variant =>
          variant.previewKeyByNodeId.any (fun (_, key) => key == proofKey))
      | none => false

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel
    let (_out, st) ← renderManualDocHtmlStringAndState extension_impls%
      Verso.VersoBlueprintTests.BlueprintPreviewSource.Provider.proofFallbackPreviewSourceDoc
      (model := model)
    let label := Name.mkSimple "preview.missing"
    let statementKey := PreviewCache.statementKey label
    let semantic : Informal.Graph.GraphModel := {
      nodes := #[{
        label
        title := "Missing preview"
        displayLabel := "Missing preview"
        previewKey := PreviewKey.ofString? statementKey
        visual := { fillcolor := "#ffffff" }
      }]
    }
    let finalized ← IO.ofExcept <| Informal.GraphApi.finishData st "preview-missing" semantic {}
    pure <|
      finalized.nodes.isEmpty &&
      finalized.edges.isEmpty &&
      finalized.groups.isEmpty &&
      finalized.variants.all (fun variant =>
        variant.previewKeyByNodeId.all (fun (_, key) =>
          !key.isEmpty && key != statementKey))

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel
    let (_out, st) ← renderManualDocHtmlStringAndState extension_impls%
      Verso.VersoBlueprintTests.BlueprintPreviewSource.Provider.proofFallbackPreviewSourceDoc
      (model := model)
    let label := Name.mkSimple "preview.unknown"
    let semantic : Informal.Graph.GraphModel := {
      nodes := #[{
        label
        title := "Unknown preview"
        displayLabel := "Unknown preview"
        previewKey := PreviewKey.ofString? (PreviewCache.statementKey label)
        warnings := { unknownRef := true }
        visual := { fillcolor := "#ffffff" }
      }]
    }
    let finalized ← IO.ofExcept <| Informal.GraphApi.finishData st "preview-unknown" semantic {}
    pure <|
      match finalized.nodes[0]? with
      | some node =>
        node.label == label &&
        node.warnings.unknownRef &&
        node.previewKey.isNone &&
        finalized.variants.all (fun variant => variant.previewKeyByNodeId.isEmpty)
      | none => false

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel
    let (_out, st) ← renderManualDocHtmlStringAndState extension_impls%
      Verso.VersoBlueprintTests.BlueprintPreviewSource.Provider.externalMarkupPreviewSourceDoc
      (model := model)
    let label := Name.mkSimple "preview.external_bodyless"
    let statementKey := PreviewCache.statementKey label
    let semantic : Informal.Graph.GraphModel := {
      nodes := #[{
        label
        title := "External bodyless"
        displayLabel := "External bodyless"
        visual := { fillcolor := "#ffffff" }
      }]
    }
    let finalized ← IO.ofExcept <| Informal.GraphApi.finishData st "preview-external" semantic {}
    pure <|
      match finalized.nodes[0]? with
      | some node =>
        node.previewKey == PreviewKey.ofString? statementKey &&
          finalized.variants.any (fun variant =>
            variant.previewKeyByNodeId.any (fun (_, key) => key == statementKey))
      | none => false

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel
    let (_out, st) ← renderManualDocHtmlStringAndState extension_impls%
      Verso.VersoBlueprintTests.BlueprintPreviewSource.Provider.externalMarkupGraphPreviewSourceDoc
      (model := model)
    let label := Name.mkSimple "preview.external_graph_bodyless"
    let externalKey := Informal.PreviewSource.externalMarkupKey label
    let files ← Informal.PreviewManifest.buildPreviewDataFiles extension_impls% (fun _ => pure ())
      (Informal.PreviewManifest.PreparedPreviewState.prepare st)
      ({ mode := .none } : Informal.ExternalMarkupRender.Config)
    let some entry := files.manifest.previews.find? (fun entry => entry.key == externalKey)
      | return false
    let some graph := files.graphs[0]?
      | return false
    let some node := graph.nodes.find? (fun node => node.label == label)
      | return false
    pure <|
      entry.targetKind == .externalMarkup &&
        (files.htmlCache.findHtml? externalKey).isNone &&
        node.previewKey.isNone &&
        graph.variants.all (fun variant =>
          variant.previewKeyByNodeId.all (fun (_, key) => key != externalKey))

#docs (Verso.Genre.Manual) embeddedGraphPreview "Embedded graph in a widget preview" :=
:::::::
:::definition "preview.embedded_graph"
Text before the embedded graph.

{blueprint_graph}

Text after the embedded graph.
:::
:::::::

#eval show Lean.Elab.Term.TermElabM Unit from do
  let .ok snapshot ← Informal.Realizations.Assessment.run
    | throwError "Capture failed for embedded graph preview"
  let selection? := Informal.PreviewSource.capturedSelection? (← getEnv)
    (Name.mkSimple "preview.embedded_graph") snapshot
  let model ← Informal.captureRenderModel
  let quotedModel : Informal.RenderModel := blueprint_render_model%
  unless toJson model == toJson quotedModel do
    throwError "captureRenderModel and blueprint_render_model% produced different models"
  let html := (← renderManualSelectionHtml extension_impls% selection? model).render
  unless hasSubstr html "Text before the embedded graph." &&
      hasSubstr html "bp_graph_canvas" && hasSubstr html "Text after the embedded graph." do
    throwError "The preview rendering lost the embedded Blueprint graph"

end Verso.VersoBlueprintTests.BlueprintPreviewSource
