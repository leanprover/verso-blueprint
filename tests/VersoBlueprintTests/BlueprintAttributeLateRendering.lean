/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintAttribute.LatePlacement
import VersoBlueprintTests.Blueprint.Support

open Lean Verso Informal
open Verso.Genre.Manual
open Verso.VersoBlueprintTests.Blueprint.Support
open Verso.VersoBlueprintTests.BlueprintAttribute.LatePlacement

namespace Verso.VersoBlueprintTests.BlueprintAttributeLateRendering

private def manualImpls : ExtensionImpls := extension_impls%

run_cmd do
  let frozenModel ← Lean.Elab.Command.liftTermElabM (Informal.captureRenderModel none)
  let declName := Lean.mkIdent `lateAttributeAttachment
  Lean.Elab.Command.elabCommand (← `(
    @[blueprint "attr.exported.theorem"
      (uses := ["attr.exported.definition"])
      (proofUses := ["attr.exported.undocumented"])]
    theorem $declName : True := trivial))
  Lean.Elab.Command.liftCoreM do
    discard <| Informal.Environment.registerTag "late-attribute" {}
    discard <| Informal.Environment.contribute (Name.mkSimple "attr.exported.theorem") {
      tags := #["late-attribute"]
      effort := some "small"
    }
  let model ← Lean.Elab.Command.liftTermElabM (Informal.captureRenderModel none)
  let label := Name.mkSimple "attr.exported.theorem"
  let expectedStatement : Array Data.UseRef := #[{ label := Name.mkSimple "attr.exported.definition" }]
  let expectedProof : Array Data.UseRef := #[{ label := Name.mkSimple "attr.exported.undocumented" }]
  for doc in #[placedDoc, includedDoc] do
    let (html, state) ← renderManualDocHtmlStringAndState manualImpls doc (model := model)
    let some data := TraversalIndex.Nodes.renderedData? state label
      | throwError "Missing attribute occurrence"
    unless data.statementUses == expectedStatement && data.proofUses == expectedProof &&
        data.tags.contains "late-attribute" && data.effort == some "small" do
      throwError "Attribute placement lost late contributions"
    unless data.foldCodeBlock && data.numberingMode == .global && data.globalCount == some 1 do
      throwError "Rendering lost attribute occurrence options"
    unless hasSubstr html "Exported theorem used to verify" &&
        hasSubstr html "lateAttributeAttachment" do
      throwError "Attribute body or late Lean attachment missing from HTML"
    let files ← buildManualPreviewDataFiles manualImpls doc (model := model)
    let some entry := files.manifest.findEntry? (PreviewCache.statementKey label)
      | throwError "Missing attribute preview"
    unless entry.statementUses == expectedStatement && entry.proofUses == expectedProof &&
        entry.tags.contains "late-attribute" && entry.leanCodePreviewKeys.size == 2 do
      throwError "Attribute preview lost late dependencies, metadata, or code"
    let .ok reference := RenderingResolution.reference state label
      | throwError "Could not resolve reference"
    let .ok resolved := RenderingResolution.canonical state label
      | throwError "Could not resolve attribute metadata"
    unless entry.title == reference.title && entry.href == reference.href &&
        toJson entry.toBlockMetadata == toJson resolved.toBlockMetadata &&
        entry.foldCodeBlock == resolved.foldCodeBlock do
      throwError "Module placement, reference, and manifest resolution disagree"
    let some graphNode := files.graphs.findSome? fun graph =>
        graph.nodes.find? (·.label == label)
      | throwError "Missing attribute graph node"
    unless graphNode.statementUses == entry.statementUses && graphNode.proofUses == entry.proofUses do
      throwError "Attribute graph and preview disagree"

  let (html, state) ← renderManualDocHtmlStringAndState manualImpls includedDoc
    (model := frozenModel)
  let some original := TraversalIndex.Nodes.renderedData? state label
    | throwError "Missing frozen attribute occurrence"
  unless original.statementUses.isEmpty && original.proofUses.isEmpty &&
      original.tags.isEmpty && !hasSubstr html "lateAttributeAttachment" do
    throwError "Later contributions leaked into a captured attribute document"

end Verso.VersoBlueprintTests.BlueprintAttributeLateRendering
