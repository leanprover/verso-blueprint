/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoManual
import VersoBlueprint.Informal.Block.Model
import VersoBlueprint.Informal.Block.Store
import VersoBlueprint.Informal.LeanCodePreview
import VersoBlueprint.Lib.ExtensionDecode
import VersoBlueprint.PreviewCache
import VersoBlueprint.Resolve
import VersoBlueprint.TraversalIndex

namespace Informal

open Lean
open Verso
open Verso.Genre Manual

/--
Whether traversal should refresh preview payload data for an existing object id set.

The first writer initializes the preview payload. Later writers may refresh it
only when they correspond to the same object id, which keeps duplicate labels
from clobbering the canonical preview.
-/
def shouldWritePreviewDataByIds [BEq α] (existingIds : Array α) (currentId : α) : Bool :=
  existingIds.isEmpty || existingIds.contains currentId

private def shouldWritePreviewData (existing? : Option Verso.Multi.Object) (id : Verso.Multi.InternalId) : Bool :=
  shouldWritePreviewDataByIds ((existing?.map (·.ids.toArray)).getD #[]) id

private def externalDeclsOfBlock (blockData : BlockData) : Array Data.ExternalRef :=
  blockData.codeData.map (·.externalDecls) |>.getD #[]

/-- Select a facet occurrence, preferring its filled body over earlier placeholders. -/
def registerBlockPreviewData
    {m}
    [Monad m]
    [MonadReaderOf TraverseContext m]
    [MonadStateOf TraverseState m]
    [MonadLiftT IO m]
    (id : Verso.Multi.InternalId)
    (blockData : BlockData)
    (contents : Array (Verso.Doc.Block Verso.Genre.Manual)) :
    m Unit := do
  let previewFacet := if blockData.isProof then PreviewCache.Facet.proof else .statement
  let previewKey := PreviewCache.key blockData.label previewFacet
  let leanCodePreviewKeys :=
    (externalDeclsOfBlock blockData).map fun decl =>
      Informal.TraversalIndex.LeanCodePreviews.lookupKey decl.canonical
  let previewData := {
    PreviewCache.Entry.ofBlocks blockData.label previewFacet contents
      (sourceLocation := blockData.sourceLocation)
      (leanCodePreviewKeys := leanCodePreviewKeys)
      (sourceRef := blockData.sourceRef) with
    sourceModule? := blockData.sourceModule?
    occurrenceRole := some blockData.role
    foldProofBlock := blockData.foldProofBlock
    foldCodeBlock := blockData.foldCodeBlock
    isAuthoredStatement := blockData.role == .authoredStatement && !contents.isEmpty
    relationPanelsOpenOnHover := blockData.relationPanelsOpenOnHover
  }
  let existingPreview? := Informal.TraversalIndex.TraversalPreviews.entry? (← get) previewKey
  let fillsPlaceholder :=
    previewData.hasRenderedBody &&
      !existingPreview?.any (·.hasRenderedBody)
  let supersedesNonAuthored :=
    previewData.isAuthoredStatement &&
      !existingPreview?.any (·.isAuthoredStatement)
  let sameWriter := existingPreview?.any (·.target == some id)
  if existingPreview?.isNone || sameWriter || fillsPlaceholder || supersedesNonAuthored then
    let path := (← read).path
    let _ ← Verso.Genre.Manual.externalTag id path s!"--informal-preview-{previewKey}"
    modify λ s => Informal.TraversalIndex.TraversalPreviews.saveSelected s id previewData

private def registerExternalCodePreview
    {m}
    [Monad m]
    [MonadReaderOf TraverseContext m]
    [MonadStateOf TraverseState m]
    [MonadLiftT IO m]
    (id : Verso.Multi.InternalId)
    (decl : Data.ExternalRef) :
    m Unit := do
  let state ← get
  let codePreviewKey := Informal.TraversalIndex.LeanCodePreviews.lookupKey decl.canonical
  let canonicalDecl := LeanCodePreview.canonicalExternalDeclRef state decl
  let codePreviewData := toJson (LeanCodePreview.Entry.ofExternalDecl decl.canonical canonicalDecl)
  let existingCodePreview? := Informal.TraversalIndex.LeanCodePreviews.object? state codePreviewKey
  let existingDecl? :=
    match Informal.TraversalIndex.LeanCodePreviews.entry? state codePreviewKey with
    | some { source := .externalDecl existingDecl, .. } => some existingDecl
    | _ => none
  let upgradeExisting :=
    existingDecl?.isSome && LeanCodePreview.shouldUpgradeExternalDecl existingDecl? canonicalDecl
  if shouldWritePreviewData existingCodePreview? id || upgradeExisting then
    modify λ s => Informal.TraversalIndex.LeanCodePreviews.saveData s codePreviewKey codePreviewData
  if existingCodePreview?.isNone then
    let path := (← read).path
    let _ ← Verso.Genre.Manual.externalTag id path s!"--lean-code-preview-{codePreviewKey}"
    modify λ s => Informal.TraversalIndex.LeanCodePreviews.saveId s codePreviewKey id

private def registerExternalCodePreviews
    {m}
    [Monad m]
    [MonadReaderOf TraverseContext m]
    [MonadStateOf TraverseState m]
    [MonadLiftT IO m]
    (id : Verso.Multi.InternalId)
    (decls : Array Data.ExternalRef) :
    m Unit := do
  for decl in decls do
    registerExternalCodePreview id decl

private def registerExternalDeclAnchor
    {m}
    [Monad m]
    [MonadReaderOf TraverseContext m]
    [MonadStateOf TraverseState m]
    [MonadLiftT IO m]
    (occurrence : Verso.Multi.InternalId)
    (label : Data.Label)
    (decl : Data.ExternalRef) :
    m Unit := do
  let key := Resolve.externalRenderedDeclTargetKey occurrence decl.canonical
  if (Informal.TraversalIndex.ExternalDeclAnchors.object? (← get) key).isNone then
    let declId ← Verso.Genre.Manual.freshId
    let path := (← read).path
    let _ ← Verso.Genre.Manual.externalTag declId path
      s!"--informal-external-decl-{(toJson occurrence).compress}-{decl.canonical}"
    modify λ s => Informal.TraversalIndex.ExternalDeclAnchors.saveId s key declId
    let fallbackKey := Resolve.externalRenderedDeclFallbackKey label decl.canonical
    if (Informal.TraversalIndex.ExternalDeclAnchors.object? (← get) fallbackKey).isNone then
      modify λ s => Informal.TraversalIndex.ExternalDeclAnchors.saveId s fallbackKey declId

def registerExternalDeclAnchors
    {m}
    [Monad m]
    [MonadReaderOf TraverseContext m]
    [MonadStateOf TraverseState m]
    [MonadLiftT IO m]
    (occurrence : Verso.Multi.InternalId)
    (label : Data.Label)
    (decls : Array Data.ExternalRef) :
    m Unit := do
  for decl in decls do
    registerExternalDeclAnchor occurrence label decl

/--
Register all traversal-time preview and anchor data owned by an informal block.

This keeps the block extension focused on orchestration while the traversal
store owns hover-preview payloads, external Lean previews, and rendered
declaration anchors.
-/
private def registerTraversedBlockAssets
    {m}
    [Monad m]
    [MonadReaderOf TraverseContext m]
    [MonadStateOf TraverseState m]
    [MonadLiftT IO m]
    (id : Verso.Multi.InternalId)
    (blockData : BlockData)
    (contents : Array (Verso.Doc.Block Verso.Genre.Manual))
    (showsCode : Bool) :
    m Unit := do
  let externalDecls := externalDeclsOfBlock blockData
  registerBlockPreviewData id blockData contents
  registerExternalCodePreviews id (blockData.codeData.map (·.displayExternalDecls) |>.getD #[])
  if showsCode then
    registerExternalDeclAnchors id blockData.label externalDecls

/--
Resolve and register one decoded informal occurrence through the shared traversal path.

This applies the current numbering context, stores preview and declaration
assets with their facet-local provenance, and saves the canonical occurrence.
-/
def registerTraversedBlock
    {m}
    [Monad m]
    [MonadReaderOf TraverseContext m]
    [MonadStateOf TraverseState m]
    [MonadLiftT IO m]
    [MonadBuildLog m]
    (id : Verso.Multi.InternalId)
    (occurrence : BlockOccurrence)
    (contents : Array (Verso.Doc.Block Verso.Genre.Manual))
    (showsCode : Bool := true) :
    m Unit := do
  let some blockData ← ExtensionDecode.report? (TraversalIndex.Nodes.resolve (← get) occurrence)
    | return
  let blockData := blockData.withTraversalNumberingContext (← read)
  registerTraversedBlockAssets id blockData contents showsCode
  saveTraversedBlockData id blockData

end Informal
