/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Lib.PreviewSource.Env
public import VersoBlueprint.TraversalIndex

public section

namespace Informal.PreviewSource

open Lean

/-!
`PreviewSource` owns phase-specific preview selection: environment previews
(re-exported from `PreviewSource.Env`), traversal prose selection, and
candidate keys for code/markup previews.
These low-level optional queries do not validate required rendering inputs.

`RenderingResolution` interprets traversal stores for rendering consumers. Use its
checked facet and code-panel queries when content and semantic metadata are both
required. It builds on this module's selection policy. Manifest enumeration reads
all stored facets, retaining their storage keys for checked resolution.
-/

def traversalEntry?
    (s : Verso.Genre.Manual.TraverseState) (label : Name) : Option PreviewCache.Entry :=
  Informal.TraversalIndex.TraversalPreviews.selectedEntry? s label

def traversalLookupKey?
    (s : Verso.Genre.Manual.TraverseState) (label : Name) : Option String := do
  let facet ← Informal.TraversalIndex.TraversalPreviews.selectedFacet? s label
  pure (PreviewCache.key label facet)

def traversalExternalMarkupLookupKey?
    (s : Verso.Genre.Manual.TraverseState) (label : Name) : Option String := do
  let data ← Informal.TraversalIndex.ExternalMarkup.data? s label
  if data.markup.isEmpty then
    none
  else
    some (PreviewKey.externalMarkup label)

/--
Preview candidates for a Blueprint label in finished traversal state.

Prefer statement/proof prose, then a code-backed facet, then a source-backed
external-markup preview. Prose-only lookup helpers retain their body semantics. Final
generation selects a candidate only if its entry has typed prose, a rendered
fragment or an available code panel.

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

end Informal.PreviewSource
