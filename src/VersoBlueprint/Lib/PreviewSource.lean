/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Verso
public import VersoManual
public import VersoBlueprint.Data
public import VersoBlueprint.Docstring.Manual
public import VersoBlueprint.Environment
public import VersoBlueprint.PreviewCache
public import VersoBlueprint.PreviewRender
public meta import VersoBlueprint.ExternalRefSnapshot
public meta import VersoBlueprint.Graph
public meta import VersoBlueprint.Macros.Data
public meta import VersoBlueprint.PreviewRender
public meta import VersoBlueprint.Realizations.Snapshot
public meta import VersoBlueprint.TraversalIndex
public import VersoBlueprint.Lib.PreviewKey
public import VersoBlueprint.Resolve
public import VersoBlueprint.TraversalIndex

public section

namespace Informal.PreviewSource

open Lean
open Informal Data Environment

/-!
`PreviewSource` owns phase-specific preview selection: environment previews,
traversal prose selection, and candidate keys for code/markup previews.
These low-level optional queries do not validate required rendering inputs.

`RenderingResolution` interprets traversal stores for rendering consumers. Use its
checked facet and code-panel queries when content and semantic metadata are both
required. It builds on this module's selection policy. Manifest enumeration reads
all stored facets, retaining their storage keys for checked resolution.
-/

abbrev ManualBlock := Verso.Doc.Block Verso.Genre.Manual

/-- A renderable facet from captured or elaborated sources. -/
structure Selection where
  facet : PreviewCache.Facet
  key : String
  blocks : Array ManualBlock
  unverifiedDocstring : Bool := false
deriving Inhabited, Repr

def Selection.ofBlocks (label : Name) (facet : PreviewCache.Facet) (blocks : Array ManualBlock) :
    Selection :=
  { facet, key := PreviewCache.key label facet, blocks }

def traversalEntry?
    (s : Verso.Genre.Manual.TraverseState) (label : Name) : Option PreviewCache.Entry :=
  Informal.TraversalIndex.TraversalPreviews.selectedEntry? s label

def traversalLookupKey?
    (s : Verso.Genre.Manual.TraverseState) (label : Name) : Option String := do
  let facet ← Informal.TraversalIndex.TraversalPreviews.selectedFacet? s label
  pure (PreviewCache.key label facet)

def externalMarkupKey (label : Name) : String :=
  s!"externalMarkup:{label}"

def traversalExternalMarkupLookupKey?
    (s : Verso.Genre.Manual.TraverseState) (label : Name) : Option String := do
  let data ← Informal.TraversalIndex.ExternalMarkup.data? s label
  if data.markup.isEmpty then
    none
  else
    some (externalMarkupKey label)

/--
Preview candidates for a Blueprint label in finished traversal state.

Prefer statement/proof prose, then a code-backed facet, then a source-backed
external-markup preview. Prose-only lookup helpers retain their body semantics. Final
generated data still checks whether the candidate has both a manifest entry and
rendered-fragment cache body before serializing it as a `previewKey`.

An explicit facet never borrows another facet's prose or code. Only statements
may fall back to source-backed external markup.

-/
def traversalPreviewCandidateKeys
    (s : Verso.Genre.Manual.TraverseState) (label : Name)
    (facet? : Option PreviewCache.Facet := none) : Array PreviewKey :=
  let facets := match facet? with
    | none => TraversalIndex.TraversalPreviews.previewFacets s label
    | some facet => #[facet].filter (TraversalIndex.TraversalPreviews.hasRenderablePreview s label)
  let markup := if facet? == some .proof then #[] else (traversalExternalMarkupLookupKey? s label).toArray
  -- Inline panels and external witnesses can be attached after the statement
  -- occurrence. Keep its standard key among the candidates for final resolution.
  let facets := if facet? != some .proof && !facets.contains .statement &&
      (TraversalIndex.TraversalPreviews.object? s (PreviewCache.statementKey label)).isSome &&
      (!markup.isEmpty || (TraversalIndex.InlineCode.blockIds s label).any fun id =>
        (TraversalIndex.LeanCodePreviews.object? s (TraversalIndex.LeanCodePreviews.lookupInlineKey id)).isSome)
    then facets.push .statement else facets
  (facets.map (PreviewCache.key label) ++ markup).filterMap PreviewKey.ofString?

def traversalPreviewCandidateKey?
    (s : Verso.Genre.Manual.TraverseState) (label : Name)
    (facet? : Option PreviewCache.Facet := none) : Option PreviewKey :=
  (traversalPreviewCandidateKeys s label facet?)[0]?

private def selection? (env : Environment) (label : Name) (facet? : Option PreviewCache.Facet)
    (resolveDocstring : SourceData.SourceSelection → Option (Array ManualBlock))
    (unverified : Bool := false) : Option Selection := do
  let node ← (informalExt.getState env).inventory.get? label
  let (facet, (blocks, docstring)) ← PreviewCache.Facet.select? fun facet => do
    guard (facet?.all (· == facet))
    -- Resolve ambiguity before considering a docstring. A missing default
    -- can mean competing editions, even when a direct docstring exists.
    let source ← node.defaultCuratedSource? (match facet with
      | .statement => `statement
      | .proof => `proof)
    let (blocks, docstring) ← match source.payload with
      | .prose body => some (body.blocks, false)
      | .ownDocstring _ | .attachedDocstring _ => (·, true) <$> resolveDocstring source
      | _ => none
    guard (!blocks.isEmpty)
    return (blocks, docstring)
  return { Selection.ofBlocks label facet blocks with unverifiedDocstring := docstring && unverified }

/-- Failed capture permits a display-only preview of an attributed own docstring.
An explicit facet never falls back to another facet. -/
def environmentSelection? (env : Environment) (label : Name)
    (facet? : Option PreviewCache.Facet := none) : Option Selection :=
  selection? env label facet? (unverified := true) fun source => do
    let owner ← source.ownDocstring
    let doc ← (Docstring.directCompiled env owner.canonical).toOption
    guard (Docstring.isNonEmpty doc && Realizations.docstringFormat (Docstring.format doc) == source.format)
    return Docstring.manualBlocks doc

/-- Select a verified preview for one facet, or prefer statement then proof
when no facet is requested. -/
def capturedSelection? (env : Environment) (label : Name)
    (snapshot : Realizations.Assessment.Snapshot) (facet? : Option PreviewCache.Facet := none) :
    Option Selection :=
  selection? env label facet? fun source =>
    (snapshot.verifiedDocstringBlocks? source.selectedDocumentKey).map (·.blocks)

end Informal.PreviewSource

end

public meta section

namespace Informal

open Verso
open Verso.Genre (Manual)

private unsafe def getExtensionImpls : Lean.Elab.Term.TermElabM Verso.Genre.Manual.ExtensionImpls := do
  let tyExpr ← Lean.Elab.Term.elabType (← `(Verso.Genre.Manual.ExtensionImpls))
  let implExpr ← Lean.Elab.Term.elabTermAndSynthesize (← `(extension_impls%)) (some tyExpr)
  Lean.Meta.evalExpr Verso.Genre.Manual.ExtensionImpls tyExpr implExpr

private unsafe def renderPreviewBlocksHtmlUsingCaptureUnsafe
    (blocks : Array (Verso.Doc.Block Verso.Genre.Manual))
    (snapshot? : Option Realizations.Assessment.Snapshot) :
    Lean.Elab.Term.TermElabM Verso.Output.Html := do
  let impls ← getExtensionImpls
  let env ← Lean.getEnv
  let state ← if snapshot?.isSome then
      pure (Informal.Environment.informalExt.getState env)
    else
      liftM Informal.Environment.resolvedState
  let assessments := (snapshot?.map (·.assessmentMap)).getD {}
  let projectOpts ← Lean.getOptions
  let root ← workspaceRoot
  let nodes ← (TraversalIndex.Nodes.capture state snapshot? assessments.get?).mapM fun node => do
    let externalRefs ← liftM <| node.externalRefs.mapM (refreshExternalRefSourceHref projectOpts root)
    let proofExternalRefs ← liftM <| node.proofExternalRefs.mapM (refreshExternalRefSourceHref projectOpts root)
    pure { node with externalRefs, proofExternalRefs }
  let docstringBlocks := (snapshot?.map (·.renderDocstringBlocks)).getD {}
  let externalDeclSnippets ← checkedExternalDeclSnippetStore (state.inventory.toArray.map (·.2))
  let projectPreludeChunks := Macros.texPreludeChunksOfEnv env
  let impls := TraversalIndex.withInitializer impls fun traverseState =>
    TraversalIndex.installRenderSources traverseState nodes docstringBlocks
      projectPreludeChunks externalDeclSnippets
  monadLift <| do
    let (rendered, traversal) ← traverseManualBlocks blocks impls discardRenderError
    -- Graph blocks register during traversal, including graphs introduced by grafts.
    -- Every graph, including a selection, is resolved against the project model.
    let needsGraph := (TraversalIndex.Graphs.entries traversal).any (·.isOk)
    let traversal := match snapshot?, needsGraph with
      | some snapshot, true =>
        let roots := snapshot.registry.nodes.map Realizations.Node.label
        let graph := Graph.buildModel snapshot roots (groupTitles := state.groups.toArray)
          (assessmentFor := fun label =>
            match assessments.get? label with
            | some assessment => assessment
            | none => snapshot.assessmentFor label)
        TraversalIndex.RenderOverviews.saveData traversal `graph graph
      | _, _ => traversal
    renderManualBlocksHtmlWithState rendered impls traversal

@[implemented_by renderPreviewBlocksHtmlUsingCaptureUnsafe]
private opaque renderPreviewBlocksHtmlUsingCapture
    (blocks : Array (Verso.Doc.Block Verso.Genre.Manual))
    (snapshot? : Option Realizations.Assessment.Snapshot) :
    Lean.Elab.Term.TermElabM Verso.Output.Html

/-- Source-only producer previews do not capture or infer validation. -/
def renderPreviewBlocksHtml
    (blocks : Array (Verso.Doc.Block Verso.Genre.Manual)) : Lean.Elab.Term.TermElabM Verso.Output.Html :=
  renderPreviewBlocksHtmlUsingCapture blocks none

/-- Render a producer preview from an already-captured assessment snapshot. -/
def renderPreviewBlocksHtmlWithSnapshot
    (blocks : Array (Verso.Doc.Block Verso.Genre.Manual))
    (snapshot : Realizations.Assessment.Snapshot) : Lean.Elab.Term.TermElabM Verso.Output.Html :=
  renderPreviewBlocksHtmlUsingCapture blocks (some snapshot)

end Informal

namespace Informal.PreviewSource

open Lean

def renderBlocksHtml (blocks? : Option (Array ManualBlock))
    (snapshot? : Option Realizations.Assessment.Snapshot := none) :
    Lean.Elab.Term.TermElabM Verso.Output.Html := do
  let some blocks := blocks? | return .empty
  if blocks.isEmpty then return .empty
  match snapshot? with
  | none => Informal.renderPreviewBlocksHtml blocks
  | some snapshot => Informal.renderPreviewBlocksHtmlWithSnapshot blocks snapshot

def renderSelectionHtml (selection? : Option Selection)
    (snapshot? : Option Realizations.Assessment.Snapshot := none) :
    Lean.Elab.Term.TermElabM Verso.Output.Html :=
  renderBlocksHtml (selection?.map (·.blocks)) snapshot?

end Informal.PreviewSource
