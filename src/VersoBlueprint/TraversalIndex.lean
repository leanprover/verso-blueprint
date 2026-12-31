/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoManual
public import VersoBlueprint.Informal.Block.Model
public import VersoBlueprint.RenderModel.Data
public import VersoBlueprint.Math.Data
public import VersoBlueprint.Realizations.Snapshot
public import VersoBlueprint.Informal.GroupData
public import VersoBlueprint.Informal.RealizationDisplay
public import VersoBlueprint.Informal.LeanCodePreviewKey
public import VersoBlueprint.Graph
public import VersoBlueprint.PreviewCache
public import VersoBlueprint.Relation
public import VersoBlueprint.Resolve
public import VersoBlueprint.ForeignCode
public import VersoBlueprint.DeclSnippet
public import VersoBlueprint.Progress
public import VersoBlueprint.Source.Data

public section

/-!
Typed accessors for Blueprint's traversal-time stores.

Verso traversal domains are flexible, but raw domain names and JSON payloads are
easy to misuse. This module is the small typed facade used by renderers and
traversal hooks. Each namespace names one store and exposes only the operations
callers should need.
-/

namespace Informal.TraversalIndex

open Lean
open Verso
open Verso.Genre Manual

/--
Classification for traversal-time Blueprint stores.

This is intentionally architectural metadata rather than behavior: the current
storage backend still uses Verso traversal domains in several places, but these
roles clarify whether the stored data is meant to be semantic document state,
a render-time index, a cache, or an accumulator.
-/
inductive StoreKind where
  | semanticDomain
  | internalIndex
  | runtimeCache
  | accumulator
deriving Inhabited, Repr, BEq

structure StoreSpec where
  /-- Concrete Verso traversal-domain name used as the current backend key. -/
  name : Name
  /-- Architectural role of this store. -/
  kind : StoreKind
  /-- Functional key shape, written as documentation rather than encoded behavior. -/
  key : String
  /-- Functional value shape, including whether the value is object data or only anchor IDs. -/
  value : String
  /-- One-line purpose for human readers. -/
  summary : String
deriving Repr

/-- Failed traversal-domain object decode with caller-facing diagnostic context. -/
structure DecodeError where
  canonicalName : String
  message : String
deriving Inhabited, Repr

/-- Decoded traversal-domain object paired with its canonical storage key. -/
structure StoredEntry (α : Type) where
  canonicalName : String
  data : α
deriving Inhabited, Repr

/-- Decode one Verso traversal-domain object while preserving its canonical key for diagnostics. -/
def decodeObjectData [FromJson α] (obj : Verso.Multi.Object) :
    Except DecodeError (StoredEntry α) :=
  match fromJson? (α := α) obj.data with
  | .error err =>
      .error { canonicalName := obj.canonicalName, message := err }
  | .ok data =>
      .ok { canonicalName := obj.canonicalName, data }

/-- Decode every object in a traversal domain without discarding malformed entries.
An object filed under a key other than its own canonical name is malformed: lookups
by that key would otherwise find data that names something else. -/
def decodeDomainEntries [FromJson α] (domain : Verso.Multi.Domain) :
    Array (Except DecodeError (StoredEntry α)) :=
  domain.objects.toArray.map fun (key, obj) =>
    if key == obj.canonicalName then decodeObjectData obj
    else
      let message := s!"stored under '{key}' but its canonical name is '{obj.canonicalName}'"
      .error { canonicalName := key, message }

/-- Decode every object in a named traversal store, returning an empty array when absent. -/
def decodeStoreEntries [FromJson α] (state : TraverseState) (domainName : Name) :
    Array (Except DecodeError (StoredEntry α)) :=
  match state.domains.get? domainName with
  | none => #[]
  | some domain => decodeDomainEntries domain

private def objectData? [FromJson α]
    (state : TraverseState) (domain : Name) (canonicalName : String) : Option α := do
  let obj ← state.getDomainObject? domain canonicalName
  (fromJson? (α := α) obj.data).toOption

private def saveObjectData
    (state : TraverseState) (domain : Name) (canonicalName : String) (data : Json) : TraverseState :=
  state.saveDomainObjectData domain canonicalName data

private def saveObjectId
    (state : TraverseState) (domain : Name) (canonicalName : String)
    (id : Verso.Multi.InternalId) : TraverseState :=
  state.saveDomainObject domain canonicalName id

private def modifyObjectData
    (state : TraverseState) (domain : Name) (canonicalName : String)
    (f : Json → Json) : TraverseState :=
  state.modifyDomainObjectData domain canonicalName f

namespace ResolvedPlacements

def spec : StoreSpec := {
  name := `informalResolvedPlacements
  kind := .internalIndex
  key := "Placement internal ID"
  value := "SHA-256 of the selected default statement blocks"
  summary := "Tracks which body each placement has spliced in this traversal."
}

def digest? (state : TraverseState) (id : Verso.Multi.InternalId) : Option String :=
  objectData? state spec.name (toJson id).compress

def saveDigest (state : TraverseState) (id : Verso.Multi.InternalId) (digest : String) : TraverseState :=
  saveObjectData state spec.name (toJson id).compress (toJson digest)

end ResolvedPlacements

namespace TraversalPreviews

def spec : StoreSpec := {
  name := Resolve.informalPreviewDomainName
  kind := .runtimeCache
  key := "(informal label, preview facet)"
  value := "Selected facet body, source location, provenance, and canonical target"
  summary := "One selected occurrence per statement/proof facet, preferring a nonempty body."
}

def domainName : Name := spec.name

def key (label : Name) (facet : PreviewCache.Facet) : String :=
  PreviewCache.key label facet

def object? (state : TraverseState) (previewKey : String) : Option Verso.Multi.Object :=
  state.getDomainObject? domainName previewKey

def entry? (state : TraverseState) (previewKey : String) : Option PreviewCache.Entry :=
  objectData? state domainName previewKey

private def select? (state : TraverseState) (label : Name)
    (accept : Verso.Multi.Object → Bool) : Option (PreviewCache.Facet × Verso.Multi.Object) :=
  PreviewCache.Facet.select? fun facet => (object? state (key label facet)).filter accept

private def objectHasBody (object : Verso.Multi.Object) : Bool :=
  -- Inspect body presence without decoding the document AST for links and keys.
  (object.data.getObjVal? "blocks" >>= Json.getArr?).toOption.any (fun blocks => !blocks.isEmpty)

private def objectHasRenderablePreview (object : Verso.Multi.Object) : Bool :=
  (fromJson? (α := PreviewCache.Metadata) object.data).toOption.any fun metadata =>
    metadata.hasRenderablePreview (objectHasBody object)

/-- Whether the requested facet has prose or code for a preview, without decoding its AST. -/
def hasRenderablePreview (state : TraverseState) (label : Name) (facet : PreviewCache.Facet) : Bool :=
  (object? state (key label facet)).any objectHasRenderablePreview

/-- Candidate facets in preview priority order, before any bodies are rendered. -/
def previewFacets (state : TraverseState) (label : Name) : Array PreviewCache.Facet :=
  let facets := #[PreviewCache.Facet.statement, PreviewCache.Facet.proof]
  let prose := facets.filter fun facet =>
    (object? state (key label facet)).any objectHasBody
  prose ++ facets.filter fun facet =>
    !prose.contains facet && hasRenderablePreview state label facet

private def selectBody? (state : TraverseState) (label : Name) :
    Option (PreviewCache.Facet × Verso.Multi.Object) :=
  select? state label objectHasBody

/-- The preferred nonempty facet, without decoding its document body. -/
def selectedFacet? (state : TraverseState) (label : Name) : Option PreviewCache.Facet :=
  (selectBody? state label).map (·.1)

/-- Decode the selected nonempty body only when the caller needs its content. -/
def selectedEntry? (state : TraverseState) (label : Name) : Option PreviewCache.Entry := do
  let (_, object) ← selectBody? state label
  (fromJson? object.data).toOption

/-- Canonical links prefer a nonempty body but may target a bodyless occurrence. -/
def canonicalTarget? (state : TraverseState) (label : Name) :
    Option (PreviewCache.Facet × PreviewCache.Occurrence) := do
  let (facet, object) ← selectBody? state label <|> select? state label (fun _ => true)
  let occurrence ← (fromJson? object.data).toOption
  return (facet, occurrence)

def canonicalOccurrence? (state : TraverseState) (label : Name) : Option PreviewCache.Occurrence :=
  (canonicalTarget? state label).map (·.2)

def href? (state : TraverseState) (previewKey : String) : Option String :=
  (objectData? (α := PreviewCache.Occurrence) state domainName previewKey).bind (·.target) |>.bind fun id =>
    (state.externalTags[id]?).map (·.relativeLink)

def hrefFor? (state : TraverseState) (label : Name) (facet : PreviewCache.Facet) :
    Option String :=
  href? state (key label facet)

def saveId
    (state : TraverseState) (previewKey : String) (id : Verso.Multi.InternalId) : TraverseState :=
  saveObjectId state domainName previewKey id

def saveData (state : TraverseState) (previewKey : String) (data : Json) : TraverseState :=
  saveObjectData state domainName previewKey data

/-- Commit a selected facet's body, source metadata, and target together. -/
def saveSelected (state : TraverseState) (id : Verso.Multi.InternalId)
    (entry : PreviewCache.Entry) : TraverseState :=
  let previewKey := key entry.label entry.facet
  saveId (saveData state previewKey (toJson { entry with target := some id })) previewKey id

/-- Decode every statement/proof traversal-preview entry, preserving per-entry decode errors. -/
def entries (state : TraverseState) :
    Array (Except DecodeError (StoredEntry PreviewCache.Entry)) :=
  decodeStoreEntries state domainName

end TraversalPreviews

/-- Supply a rendering context through Verso's normal initialization hook. -/
def withInitializer (impls : ExtensionImpls) (initializeState : TraverseState → TraverseState) : ExtensionImpls :=
  impls.insertBlock `Informal.renderModel {
    init := initializeState
    traverse := fun _ _ _ => pure none
    toHtml := none
    toTeX := none
  }

namespace Nodes

def spec : StoreSpec := {
  name := Resolve.informalDomainName
  kind := .semanticDomain
  key := "informal label"
  value := "RenderNode plus node anchor ids"
  summary := "Shared rendering nodes, initialized at capture and completed by traversal."
}

def domainName : Name := spec.name

def object? (state : TraverseState) (label : Name) : Option Verso.Multi.Object :=
  state.getDomainObject? domainName label.toString

def node? (state : TraverseState) (label : Name) : Option Informal.RenderNode :=
  objectData? state domainName label.toString

private def requiredAs [FromJson α] (state : TraverseState) (label : Name) : Except String α := do
  let some object := object? state label
    | if (state.getDomainObject? `Informal.renderOverviews "graph").isNone then
        throw s!"Missing rendering node '{label}'; initialize traversal with the document's RenderModel"
      else
        throw s!"Unknown Blueprint label '{label}' in the document's RenderModel"
  fromJson? object.data |>.mapError (fun error => s!"Malformed rendering node '{label}': {error}")

/-- Required semantic lookups distinguish absent captures, unknown labels, and corrupt entries. -/
def required (state : TraverseState) (label : Name) : Except String Informal.RenderNode :=
  requiredAs state label

/-- Read the metadata inherited by a captured node without decoding assessments,
declarations or occurrence data for a whole-catalog audit. -/
def requiredMetadata (state : TraverseState) (label : Name) : Except String Informal.BlockMetadata :=
  requiredAs state label

/-- Resolve canonical source metadata from the selected facet while preserving node numbering. -/
def resolveCanonical (state : TraverseState) (node : Informal.RenderNode) : Informal.BlockData :=
  let data := node.toBlockData
  match TraversalPreviews.canonicalOccurrence? state node.label with
  | none => data
  | some occurrence => { data with
      sourceLocation := occurrence.sourceLocation
      sourceModule? := occurrence.sourceModule?
      sourceRef := occurrence.sourceRef }

/-- Rendering metadata is available even before this node has a document occurrence. -/
def capturedData? (state : TraverseState) (label : Name) : Option Informal.BlockData :=
  (node? state label).map (resolveCanonical state)

/-- Canonical occurrence data is present only for traversed nodes. -/
def hasRenderedOccurrence (state : TraverseState) (label : Name) : Bool :=
  (object? state label).any fun object =>
    !object.ids.isEmpty && (object.data.getObjVal? "occurrence").toOption.any (· != .null)

/-- Read the occurrence without decoding semantic metadata or external code payloads. -/
def occurrence? (state : TraverseState) (label : Name) : Option Informal.BlockOccurrence := do
  let object ← object? state label
  guard (!object.ids.isEmpty)
  (object.data.getObjValAs? (Option Informal.BlockOccurrence) "occurrence").toOption.join

/-- Resolve a node only after traversal has allocated its occurrence and target. -/
def renderedData? (state : TraverseState) (label : Name) : Option Informal.BlockData := do
  guard (hasRenderedOccurrence state label)
  capturedData? state label

def resolve (state : TraverseState) (occurrence : Informal.BlockOccurrence) : Except String Informal.BlockData :=
  (required state occurrence.label).map (·.resolve occurrence)

def href? (state : TraverseState) (label : Name) : Option String :=
  ((TraversalPreviews.canonicalOccurrence? state label).bind (·.target)).bind (fun id => (state.externalTags[id]?).map (·.relativeLink)) <|>
    Resolve.resolveDomainHref? state domainName label.toString

/-- The selected body target when available, otherwise the first traversal target. -/
def target? (state : TraverseState) (label : Name) : Option Verso.Multi.InternalId :=
  (TraversalPreviews.canonicalOccurrence? state label).bind (·.target) <|> (object? state label).bind (·.ids.toArray[0]?)

def saveId (state : TraverseState) (label : Name) (id : Verso.Multi.InternalId) : TraverseState :=
  saveObjectId state domainName label.toString id

def saveNode (state : TraverseState) (node : Informal.RenderNode) : TraverseState :=
  saveObjectData state domainName node.label.toString (toJson node)

def saveOccurrence (state : TraverseState) (occurrence : Informal.BlockOccurrence) : TraverseState :=
  match object? state occurrence.label with
  | none => state
  | some object =>
    -- The occurrence is the only mutable part of the captured record. Preserve
    -- external declaration payloads without decoding or serializing them again.
    saveObjectData state domainName occurrence.label.toString
      (object.data.setObjVal! "occurrence" (toJson (some occurrence)))

def install (state : TraverseState) (nodes : Array Informal.RenderNode) : TraverseState :=
  nodes.foldl saveNode state

/-- Every captured node, including nodes without a rendered occurrence. -/
def allEntries (state : TraverseState) :
    Array (Except DecodeError (StoredEntry Informal.RenderNode)) :=
  decodeStoreEntries state domainName

/-- Only traversed nodes participate in document numbering and relation indexes. -/
def entries (state : TraverseState) :
    Array (Except DecodeError (StoredEntry Informal.BlockData)) :=
  (allEntries state).filterMap fun decoded =>
    match decoded with
    | .error err => some (.error err)
    | .ok stored =>
      if !hasRenderedOccurrence state stored.data.label then none else
        stored.data.occurrence.map fun occurrence =>
          .ok { canonicalName := stored.canonicalName, data := stored.data.resolve occurrence }

end Nodes

namespace DocstringBlocks

def spec : StoreSpec := {
  name := `Informal.docstringBlocks
  kind := .internalIndex
  key := "body index"
  value := "PreparedBlocks"
  summary := "Verified compiled docstring bodies, shared by every statement placement."
}

def selectionSpec : StoreSpec := {
  name := `Informal.docstringSelections
  kind := .internalIndex
  key := "structural document key"
  value := "body index"
  summary := "Locates the shared body for an independently verified docstring selection."
}

def install (state : TraverseState) (store : Informal.Realizations.Capture.RenderDocstrings) :
    TraverseState := Id.run do
  let mut state := state
  for (prepared, index) in store.bodies.zipIdx do
    state := saveObjectData state spec.name (toString index) (toJson prepared)
  return store.selections.foldl (fun state (key, index) =>
    saveObjectData state selectionSpec.name key (toJson index)) state

def lookup? (state : TraverseState) (key : String) : Option Informal.Realizations.Capture.PreparedBlocks := do
  let index ← objectData? (α := Nat) state selectionSpec.name key
  objectData? state spec.name (toString index)

def resolve? (state : TraverseState) (ref : Informal.StatementBlocksRef) :
    Option Informal.Realizations.Capture.PreparedBlocks :=
  ref.resolve? (lookup? state)

end DocstringBlocks

namespace ExternalDeclSnippets

def locatorsStateKey : Name := `Informal.externalDeclSnippetLocators
def chunksStateKey : Name := `Informal.externalDeclSnippetChunks
def chunkOrderStateKey : Name := `Informal.externalDeclSnippetChunkOrder

/-- Replace the snippet store, including when the new model is empty. Keyed
lookups decode only the requested locator or chunk. Keep the packer's chunk
order for deterministic batch emission. -/
def install (state : TraverseState) (store : Informal.DeclSnippet.RenderExternalDeclSnippets) :
    TraverseState :=
  let locObj := store.locators.foldl (init := Lean.Json.mkObj []) fun acc (decl, loc) =>
    acc.setObjVal! decl.eraseMacroScopes.toString (toJson loc)
  let chunkObj := store.chunks.foldl (init := Lean.Json.mkObj []) fun acc emitted =>
    acc.setObjVal! emitted.chunkName (toJson emitted)
  let order := toJson (store.chunks.map (·.chunkName))
  let state := state.set locatorsStateKey locObj (by unfold locatorsStateKey; grind)
  let state := state.set chunksStateKey chunkObj (by unfold chunksStateKey; grind)
  state.set chunkOrderStateKey order (by unfold chunkOrderStateKey; grind)

def lookupLocator? (state : TraverseState) (decl : Name) :
    Option VersoBlueprint.ChunkLocator := do
  let obj ← (state.get? (α := Lean.Json) locatorsStateKey).bind Except.toOption
  let val ← (obj.getObjVal? decl.eraseMacroScopes.toString).toOption
  (fromJson? val).toOption

def hasSnippet (state : TraverseState) (decl : Name) : Bool :=
  (lookupLocator? state decl).isSome

def lookupChunk? (state : TraverseState) (chunkName : String) :
    Option Informal.DeclSnippet.EmittedDeclChunk := do
  let obj ← (state.get? (α := Lean.Json) chunksStateKey).bind Except.toOption
  let val ← (obj.getObjVal? chunkName).toOption
  (fromJson? val).toOption

def lookupSnippet? (state : TraverseState) (decl : Name) :
    Option (VersoBlueprint.DeclSnippet.DenseSubVersoExport × VersoBlueprint.DeclSnippet.ManualDeclSnippet) := do
  let lookup : Informal.DeclSnippet.Lookup := { locator? := lookupLocator? state, chunk? := lookupChunk? state }
  lookup.snippet? decl

def loadChunks (state : TraverseState) : Array Informal.DeclSnippet.EmittedDeclChunk :=
  match (state.get? (α := Lean.Json) chunkOrderStateKey).bind Except.toOption with
  | none => #[]
  | some orderJson =>
    match (fromJson? (α := Array String) orderJson).toOption with
    | none => #[]
    | some names => names.filterMap (lookupChunk? state)

end ExternalDeclSnippets

/-- Install the shared rendering inputs for Manual documents and widget previews. -/
def installRenderSources (state : TraverseState) (nodes : Array Informal.RenderNode)
    (docstringBlocks : Informal.Realizations.Capture.RenderDocstrings)
    (projectPreludeChunks : Array String)
    (externalDeclSnippets : Informal.DeclSnippet.RenderExternalDeclSnippets := {}) : TraverseState :=
  let state := Informal.Math.installProjectPreludeData state projectPreludeChunks
  let state := Nodes.install state nodes
  let state := DocstringBlocks.install state docstringBlocks
  ExternalDeclSnippets.install state externalDeclSnippets

/- Project overviews captured alongside the shared rendering nodes. -/
namespace RenderOverviews

def spec : StoreSpec := {
  name := `Informal.renderOverviews
  kind := .internalIndex
  key := "overview name"
  value := "Typed captured graph or summary data"
  summary := "Project overviews selected by the generator and reused by traversal and rendering."
}

def required [FromJson α] (state : TraverseState) (name : Name) : Except String α := do
  let some object := state.getDomainObject? spec.name name.toString
    | throw s!"Missing captured Blueprint {name}; initialize traversal with the document's RenderModel"
  fromJson? object.data |>.mapError (fun error => s!"Malformed captured Blueprint {name}: {error}")

def optional [FromJson α] (state : TraverseState) (name : Name) : Except String (Option α) := do
  let some object := state.getDomainObject? spec.name name.toString | return none
  some <$> (fromJson? object.data |>.mapError (fun error => s!"Malformed captured Blueprint {name}: {error}"))

def saveData [ToJson α] (state : TraverseState) (name : Name) (data : α) : TraverseState :=
  saveObjectData state spec.name name.toString (toJson data)

end RenderOverviews

/- Unfinished requests by node, derived from the captured frontier when traversal starts. -/
namespace OpenWork

def spec : StoreSpec := {
  name := `_versoBlueprintOpenWork
  kind := .internalIndex
  key := "informal label"
  value := "Array RealizationDisplay.OpenItem"
  summary := "Each node's unfinished requests as its card lists them."
}

def items (state : TraverseState) (label : Name) : Array Informal.RealizationDisplay.OpenItem :=
  (objectData? state spec.name label.toString).getD #[]

def saveData (state : TraverseState) (label : Name)
    (items : Array Informal.RealizationDisplay.OpenItem) : TraverseState :=
  saveObjectData state spec.name label.toString (toJson items)

end OpenWork

/- The links between realizations by node, derived from the same frontier. -/
namespace CardLinks

def spec : StoreSpec := {
  name := `_versoBlueprintCardLinks
  kind := .internalIndex
  key := "informal label"
  value := "Array RealizationDisplay.LinkItem"
  summary := "Each node's links as its card shows them."
}

def items (state : TraverseState) (label : Name) : Array Informal.RealizationDisplay.LinkItem :=
  (objectData? state spec.name label.toString).getD #[]

def saveData (state : TraverseState) (label : Name)
    (items : Array Informal.RealizationDisplay.LinkItem) : TraverseState :=
  saveObjectData state spec.name label.toString (toJson items)

end CardLinks

namespace InlineCode

def spec : StoreSpec := {
  name := Resolve.informalCodeDomainName
  kind := .internalIndex
  key := "source code-block identity"
  value := "InlineCodeData plus code-panel anchor ids and folding settings"
  summary := "Traversal-local code panels, each retaining its declarations and source identity."
}

def labelSpec : StoreSpec := {
  name := `Informal.Block.inlineCodeLabels
  kind := .internalIndex
  key := "informal label"
  value := "Ordered array of source code-block identities"
  summary := "Index from each informal label to all of its rendered literate code blocks."
}

def domainName : Name := spec.name

def object? (state : TraverseState) (blockId : Name) : Option Verso.Multi.Object :=
  state.getDomainObject? domainName blockId.toString

def data? (state : TraverseState) (blockId : Name) : Option Informal.InlineCodeData :=
  objectData? state domainName blockId.toString

/-- Required panel metadata, preserving decoding and source-identity failures. -/
def required (state : TraverseState) (blockId : Name) : Except String Informal.InlineCodeData := do
  let some object := object? state blockId
    | throw s!"Missing Blueprint inline-code metadata for '{blockId}'"
  let block ← (fromJson? (α := Informal.InlineCodeData) object.data).mapError
    (fun error => s!"Malformed Blueprint inline-code metadata for '{blockId}': {error}")
  unless block.blockId == blockId do
    throw s!"Mismatched Blueprint inline-code identity for '{blockId}'"
  return block

def href? (state : TraverseState) (blockId : Name) : Option String :=
  Resolve.resolveDomainHref? state domainName blockId.toString

/-- Included block identities in document order, without decoding their payloads. -/
def blockIds (state : TraverseState) (label : Name) : Array Name :=
  (objectData? state labelSpec.name label.toString).getD #[]

/-- Distinct blocks in document order; the block store remains the single owner of their data. -/
def blocks (state : TraverseState) (label : Name) : Informal.InlineCodeBlocks :=
  (blockIds state label).filterMap (data? state)

def firstHref? (state : TraverseState) (label : Name) : Option String :=
  (blockIds state label).findSome? (href? state)

def forDecl? (state : TraverseState) (label decl : Name) : Option Informal.InlineCodeData :=
  (blocks state label).find? fun block =>
    block.declNames.any (fun candidate => candidate.eraseMacroScopes == decl.eraseMacroScopes)

def saveId (state : TraverseState) (blockId : Name) (id : Verso.Multi.InternalId) : TraverseState :=
  saveObjectId state domainName blockId.toString id

def saveData (state : TraverseState) (data : Informal.InlineCodeData) : TraverseState :=
  let ids := blockIds state data.label
  let ids := if ids.contains data.blockId then ids else ids.push data.blockId
  saveObjectData (saveObjectData state domainName data.blockId.toString (toJson data))
    labelSpec.name data.label.toString (toJson ids)

end InlineCode

namespace ForeignInlineCode

def spec : StoreSpec := {
  name := Informal.ForeignCode.informalForeignCodeDomain
  kind := .internalIndex
  key := "foreign code key (label, origin, language, role)"
  value := "ForeignCode.InlineCodeData plus code-panel anchor ids and folding settings"
  summary := "Traversal-local index for Blueprint foreign-language code panels."
}

def domainName : Name := spec.name

def object? (state : TraverseState) (label origin language role : Name) :
    Option Verso.Multi.Object :=
  state.getDomainObject? domainName (Informal.ForeignCode.indexKey label origin language role)

def data? (state : TraverseState) (label origin language role : Name) :
    Option Informal.ForeignCode.InlineCodeData :=
  objectData? state domainName (Informal.ForeignCode.indexKey label origin language role)

def saveId (state : TraverseState) (label origin language role : Name)
    (id : Verso.Multi.InternalId) : TraverseState :=
  saveObjectId state domainName (Informal.ForeignCode.indexKey label origin language role) id

def saveData (state : TraverseState) (label origin language role : Name)
    (data : Informal.ForeignCode.InlineCodeData) : TraverseState :=
  saveObjectData state domainName (Informal.ForeignCode.indexKey label origin language role)
    (toJson data)

end ForeignInlineCode

namespace SourceDocuments

def spec : StoreSpec := {
  name := Resolve.sourceDocumentDomainName
  kind := .semanticDomain
  key := "source document id"
  value := "Source.Document declaration metadata"
  summary := "Semantic index for original source documents referenced by Blueprint nodes."
}

def domainName : Name := spec.name

def data? (state : TraverseState) (id : String) : Option Informal.Source.Document :=
  objectData? state domainName id

/-- The registered documents that `refs` name. -/
def forRefs (state : TraverseState) (refs : Array Informal.Source.Ref) : Array Informal.Source.Document :=
  refs.filterMap fun ref => data? state ref.document

def saveData (state : TraverseState) (id : String) (data : Informal.Source.Document) :
    TraverseState :=
  saveObjectData state domainName id (toJson data)

def entries (state : TraverseState) :
    Array (Except DecodeError (StoredEntry Informal.Source.Document)) :=
  decodeStoreEntries state domainName

end SourceDocuments

namespace ExternalMarkup

def spec : StoreSpec := {
  name := Resolve.externalMarkupDomainName
  kind := .semanticDomain
  key := "informal label"
  value := "ExternalMarkupData plus markup block anchor ids"
  summary := "Semantic index for raw external markup attachments keyed by informal label."
}

def domainName : Name := spec.name

def data? (state : TraverseState) (label : Name) : Option Informal.Data.ExternalMarkupData :=
  objectData? state domainName label.toString

def saveId (state : TraverseState) (label : Name) (id : Verso.Multi.InternalId) : TraverseState :=
  saveObjectId state domainName label.toString id

def saveData (state : TraverseState) (label : Name) (data : Json) : TraverseState :=
  saveObjectData state domainName label.toString data

/-- Decode every external-markup store entry, preserving per-entry decode errors. -/
def entries (state : TraverseState) :
    Array (Except DecodeError (StoredEntry Informal.Data.ExternalMarkupData)) :=
  decodeStoreEntries state domainName

end ExternalMarkup

namespace Groups

def spec : StoreSpec := {
  name := Resolve.informalGroupDomainName
  kind := .semanticDomain
  key := "group label"
  value := "GroupBlockData declaration metadata"
  summary := "Semantic declaration index for Blueprint parent/group labels."
}

def domainName : Name := spec.name

def data? (state : TraverseState) (label : Name) : Option Informal.GroupBlockData :=
  objectData? state domainName label.toString

def saveData (state : TraverseState) (label : Name) (data : Json) : TraverseState :=
  saveObjectData state domainName label.toString data

/-- A group's displayed title and whether it was declared. A declared group shows its header
unless that is blank; otherwise the title is the label's public form. -/
def header (state : TraverseState) (label : Name) : String × Bool :=
  match data? state label with
  | some data =>
    let header := data.header.trimAscii.toString
    (if header.isEmpty then Data.Label.publicString label else header, true)
  | none => (Data.Label.publicString label, false)

end Groups

namespace Graphs

def spec : StoreSpec := {
  name := Resolve.graphDomainName
  kind := .runtimeCache
  key := "graph block key"
  value := "semantic GraphModel, render options, and graph block anchor ids"
  summary := "Traversal-cached Blueprint graph data finalized by GraphApi for manifest and browser consumers."
}

def domainName : Name := spec.name

def saveId
    (state : TraverseState) (key : String) (id : Verso.Multi.InternalId) : TraverseState :=
  saveObjectId state domainName key id

def saveData (state : TraverseState) (key : String) (data : Informal.Graph.CachedGraphData) :
    TraverseState :=
  saveObjectData state domainName key (toJson data)

/-- Decode every cached graph entry, preserving per-entry decode errors. -/
def entries (state : TraverseState) :
    Array (Except DecodeError (StoredEntry Informal.Graph.CachedGraphData)) :=
  decodeStoreEntries state domainName

end Graphs



namespace LeanCodePreviews

def spec : StoreSpec := {
  name := Informal.LeanCodePreviewKey.domainName
  kind := .runtimeCache
  key := "external Lean declaration name or source code-block identity"
  value := "LeanCodePreview.Entry plus code-preview anchor ids"
  summary := "Traversal-cached Lean code preview payloads keyed by external declaration name or source code-block identity."
}

def domainName : Name := spec.name

def lookupKey (decl : Name) : String :=
  Informal.LeanCodePreviewKey.lookupKey decl

def lookupInlineKey (blockId : Name) : String :=
  Informal.LeanCodePreviewKey.inlineLookupKey blockId

def object? (state : TraverseState) (previewKey : String) : Option Verso.Multi.Object :=
  state.getDomainObject? domainName previewKey

def href? (state : TraverseState) (previewKey : String) : Option String :=
  (Resolve.resolveDomainHrefs state domainName previewKey)[0]?

def saveId
    (state : TraverseState) (previewKey : String) (id : Verso.Multi.InternalId) : TraverseState :=
  saveObjectId state domainName previewKey id

def saveData (state : TraverseState) (previewKey : String) (data : Json) : TraverseState :=
  saveObjectData state domainName previewKey data

end LeanCodePreviews

namespace ExternalDeclAnchors

def spec : StoreSpec := {
  name := Resolve.externalRenderedDeclDomainName
  kind := .internalIndex
  key := "(occurrence, canonical declaration), plus (label, declaration) fallback"
  value := "rendered declaration row anchor ids"
  summary := "Visible declaration rows and the first visible fallback when the selected prose occurrence has no code."
}

def domainName : Name := spec.name

def key (occurrence : Verso.Multi.InternalId) (decl : Name) : String :=
  Resolve.externalRenderedDeclTargetKey occurrence decl

def object? (state : TraverseState) (targetKey : String) : Option Verso.Multi.Object :=
  state.getDomainObject? domainName targetKey

/-- HTML `id` attributes for a registered rendered external-declaration row. -/
def htmlIdAttrs (state : TraverseState) (occurrence : Verso.Multi.InternalId) (decl : Name) : Array (String × String) :=
  match object? state (key occurrence decl) with
  | none => #[]
  | some obj =>
    match obj.ids.toArray[0]? with
    | some targetId => state.htmlId targetId
    | none => #[]

def saveId
    (state : TraverseState) (targetKey : String) (id : Verso.Multi.InternalId) : TraverseState :=
  saveObjectId state domainName targetKey id

end ExternalDeclAnchors

namespace Bibliography

def spec : StoreSpec := {
  name := Resolve.bibliographyDomainName
  kind := .semanticDomain
  key := "citation label"
  value := "bibliography block anchor ids"
  summary := "Each citation label identifies the bibliography block containing its entry."
}

def domainName : Name := spec.name

def href? (state : TraverseState) (label : String) : Option String :=
  Resolve.resolveDomainHref? state domainName label

def saveId (state : TraverseState) (label : String) (id : Verso.Multi.InternalId) : TraverseState :=
  saveObjectId state domainName label id

end Bibliography

namespace CitationUsages

def spec : StoreSpec := {
  name := Resolve.citationUsageDomainName
  kind := .accumulator
  key := "citation label"
  value := "CitedWork"
  summary := "One preview per cited work and one backlink per citation occurrence."
}

def domainName : Name := spec.name

def object? (state : TraverseState) (label : String) : Option Verso.Multi.Object :=
  state.getDomainObject? domainName label

def modifyData (state : TraverseState) (label : String) (f : Json → Json) : TraverseState :=
  modifyObjectData state domainName label f

end CitationUsages

namespace RelatedPanelUsedByCache

/-- Compact reverse-dependency metadata; canonical source-node data remains in `Nodes`. -/
structure Entry where
  sourceLabel : Data.Label
  dependencies : Array Relation.Dependency := #[]
deriving FromJson, ToJson

def spec : StoreSpec := {
  name := `_versoBlueprintRelationUsedByCache
  kind := .internalIndex
  key := "informal label"
  value := "precomputed reverse-dependency metadata keyed by source label"
  summary := "Traversal-local render cache for Blueprint relation-panel reverse dependencies."
}

def domainName : Name := spec.name

def data? (state : TraverseState) (label : Data.Label) : Option (Array Entry) :=
  objectData? state domainName label.toString

def saveData (state : TraverseState) (label : Data.Label) (entries : Array Entry) :
    TraverseState :=
  saveObjectData state domainName label.toString (toJson entries)

end RelatedPanelUsedByCache

namespace RelatedPanelGroupMembersCache

def spec : StoreSpec := {
  name := `_versoBlueprintRelationGroupMembersCache
  kind := .internalIndex
  key := "group label"
  value := "ordered statement-member labels"
  summary := "Traversal-local render cache for Blueprint relation-panel group membership."
}

def domainName : Name := spec.name

def data? (state : TraverseState) (label : Data.Label) : Option (Array Data.Label) :=
  objectData? state domainName label.toString

def saveData (state : TraverseState) (label : Data.Label) (members : Array Data.Label) :
    TraverseState :=
  saveObjectData state domainName label.toString (toJson members)

end RelatedPanelGroupMembersCache

namespace BlockPartJoins

def spec : StoreSpec := {
  name := `_versoBlueprintBlockPartJoins
  kind := .internalIndex
  key := "block internal ID"
  value := "adjacency card-join flags (continues / joined) for sibling Blueprint wrappers"
  summary := "Precomputed build-time card-join classes for adjacent same-owner Blueprint blocks."
}

def domainName : Name := spec.name

def joinOf (state : TraverseState) (id : Verso.Multi.InternalId) : BlockPartJoin :=
  (objectData? state domainName (toJson id).compress).getD {}

def saveData (state : TraverseState) (id : Verso.Multi.InternalId) (join : BlockPartJoin) :
    TraverseState :=
  if join.isEmpty then state
  else saveObjectData state domainName (toJson id).compress (toJson join)

end BlockPartJoins

namespace Progress

/-- Whether a captured node is included in the rendered site, matching
`PreviewManifest.prepareSiteInputs` (`TraversalPreviews`, nonempty
`ExternalMarkup`, or a rendered node occurrence). -/
def isInSite (state : TraverseState) (label : Name) : Bool :=
  Nodes.hasRenderedOccurrence state label ||
    (TraversalPreviews.object? state (PreviewCache.statementKey label)).isSome ||
    (TraversalPreviews.object? state (PreviewCache.proofKey label)).isSome ||
    (ExternalMarkup.data? state label).any (!·.markup.isEmpty)

def entryOfRenderNode (state : TraverseState) (node : Informal.RenderNode) :
    Informal.Progress.Entry :=
  {
    label := node.label
    href := Nodes.href? state node.label
    kind := some node.kind
    owner := node.owner
    ownerDisplayName := node.ownerDisplayName
    parent := node.parent
    parentTitle := node.parent.map fun parent => (Groups.header state parent).1
    tags := node.tags
    completion := node.completion
    assessment := node.assessment
    prUrl := node.prUrl
    priority := node.priority
    effort := node.effort
  }

/-- Derive the site-scoped progress index on demand from traversal state without
storing a second copy of every node. -/
def buildFromState (state : TraverseState) : Except String Informal.Progress.SiteIndex := do
  let frontier : Informal.Frontier.Snapshot ←
    RenderOverviews.required state `frontier
  let declaredTags : Array Data.TagDeclaration ←
    RenderOverviews.required state `tags
  let declaredAuthors : Array (Data.AuthorId × Data.AuthorInfo) :=
    (← RenderOverviews.optional state `authors).getD #[]
  let extraOwners : Array (Name × Option String) :=
    declaredAuthors.map fun (id, info) =>
      let display := info.displayName.trimAscii.toString
      (id, if display.isEmpty then none else some display)
  let mut siteEntries : Array Informal.Progress.Entry := #[]
  let mut outsideSiteEntries : Array Informal.Progress.Entry := #[]
  for decoded in Nodes.allEntries state do
    match decoded with
    | .ok stored =>
      let entry := entryOfRenderNode state stored.data
      if isInSite state stored.data.label then
        siteEntries := siteEntries.push entry
      else
        outsideSiteEntries := outsideSiteEntries.push entry
    | .error err =>
      throw s!"Malformed rendering node '{err.canonicalName}': {err.message}"
  let sortEntries (xs : Array Informal.Progress.Entry) :=
    xs.qsort fun a b => Data.Label.publicString a.label < Data.Label.publicString b.label
  let mut extraGroups : Array (Name × Option String) := #[]
  if let some graphObj := state.getDomainObject? RenderOverviews.spec.name (`graph).toString then
    if let .ok gmJson := graphObj.data.getObjVal? "groupMetadata" then
      let gms ← (fromJson? (α := Array Informal.Relation.GroupMetadata) gmJson).mapError
        (fun err => s!"Malformed captured Blueprint graph groupMetadata: {err}")
      for g in gms do
        let title := g.title.trimAscii.toString
        extraGroups := extraGroups.push (g.label, if title.isEmpty then none else some title)
  for decoded in decodeStoreEntries (α := Informal.GroupBlockData) state Groups.domainName do
    match decoded with
    | .ok stored =>
      let header := stored.data.header.trimAscii.toString
      extraGroups := extraGroups.push
        (stored.data.label, if header.isEmpty then none else some header)
    | .error err =>
      throw s!"Malformed Blueprint group '{err.canonicalName}': {err.message}"
  return Informal.Progress.SiteIndex.build (sortEntries siteEntries) (sortEntries outsideSiteEntries)
    frontier (declaredTags := declaredTags) (extraOwners := extraOwners) (extraGroups := extraGroups)

/-- Per-emission read-only session that builds `Informal.Progress.SiteIndex`
at most once across a finalized HTML render pass without storing a second
copy in `TraverseState`. -/
structure Session where
  private mk ::
  private ref : IO.Ref (Option (Except String Informal.Progress.SiteIndex))

/-- Create a fresh lazy progress-index session for one finalized HTML emit. -/
def newSession : IO Session :=
  return ⟨← IO.mkRef none⟩

/-- Resolve `SiteIndex` once for this finalized traversal state and reuse it
for subsequent summary and live-progress directives in the same render pass. -/
def Session.resolve (session : Session) (state : TraverseState) :
    IO (Except String Informal.Progress.SiteIndex) := do
  match ← session.ref.get with
  | some cached => pure cached
  | none =>
    let built := buildFromState state
    session.ref.set (some built)
    pure built

end Progress

/--
Code-side inventory of the traversal indexes owned by Blueprint.

This is documentation-oriented metadata: callers should still use the typed
namespaces above. The list exists so reviews of the design-rationale schema can
compare against one source location instead of rediscovering each domain name.
-/
def allSpecs : Array StoreSpec := #[
  Nodes.spec,
  RenderOverviews.spec,
  OpenWork.spec,
  CardLinks.spec,
  InlineCode.spec,
  InlineCode.labelSpec,
  ForeignInlineCode.spec,
  SourceDocuments.spec,
  ExternalMarkup.spec,
  Groups.spec,
  Graphs.spec,
  ResolvedPlacements.spec,
  DocstringBlocks.spec,
  DocstringBlocks.selectionSpec,
  TraversalPreviews.spec,
  LeanCodePreviews.spec,
  ExternalDeclAnchors.spec,
  Bibliography.spec,
  CitationUsages.spec,
  RelatedPanelUsedByCache.spec,
  RelatedPanelGroupMembersCache.spec,
  BlockPartJoins.spec
]

end Informal.TraversalIndex
