/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Std.Data.HashMap
public import VersoBlueprint.ConceptMetadata
public import VersoBlueprint.Data
public import VersoBlueprint.DeclSnippet.Data
public import VersoBlueprint.Informal.Block.Model
public import VersoBlueprint.Informal.LeanCodePreviewKey
public import VersoBlueprint.Informal.RealizationDisplay
public import VersoBlueprint.Informal.RealizationDocuments
public import VersoBlueprint.Lib.BrowserString
public import VersoBlueprint.Lib.PreviewKey
public import VersoBlueprint.PreviewCache
public import VersoBlueprint.Realizations.Progress
public import VersoBlueprint.Realizations.Snapshot
public import VersoBlueprint.Relation
public import VersoBlueprint.Source.Data
public import VersoBlueprint.Validation
public import VersoBlueprintRuntime.Chunk
public import VersoBlueprintRuntime.ManifestDefaults

public section

namespace Informal.PreviewManifest

open _root_.Lean

def manifestFilename : String := "blueprint-manifest.json"

def htmlCacheFilename : String := "blueprint-html-cache.json"

/-- Internal format marker for generated manifests. -/
def manifestInternalSchemaVersion : Nat := 49

def manifestInternalSchemaVersionField : String := "vbpInternalSchemaVersion"

def manifestRegenerationHint : String :=
  "run `lake exe vbp build` to regenerate generated data with this VBP version"

/--
Stable human-facing string form for Blueprint labels.

String-authored labels are stored as simple Lean names so that semantic APIs can
still use `Name`, but Lean's pretty printer quotes punctuation-heavy components.
This projection keeps those authored labels usable by generated clients without
requiring them to parse Lean pretty-name syntax.
-/
def labelString : Name → String := Data.Label.publicString

/-- One resolved relation for a slide or query. Never stored in the manifest. -/
structure RelatedEntry where
  /-- Informal label for the related node. -/
  label : Name
  /-- Resolved display title for the related node. -/
  title : String
  /-- Canonical link target for the related informal node, if available. -/
  href : Option String := none
  /-- Manifest/cache-backed preview key for this related node, if available. -/
  previewKey : Option Informal.PreviewKey := none
  /-- Facet-bound origin and intent of each dependency connecting these nodes. -/
  dependencies : Array Relation.Dependency := #[]
deriving Inhabited, Repr

/-- A group with its members, in traversal order. -/
structure GroupRelation extends Relation.GroupMetadata where
  entries : Array RelatedEntry := #[]
  deriving Inhabited, Repr

/-- A reader view for one node. A group includes the current node. -/
structure Panels where
  uses : Array RelatedEntry := #[]
  usedBy : Array RelatedEntry := #[]
  group? : Option GroupRelation := none
  deriving Inhabited

/-- Related dependencies that belong to this manifest entry's selected facet. -/
def Panels.usesForFacet (panels : Panels) (facet : PreviewCache.Facet) : Array RelatedEntry :=
  panels.uses.filterMap fun related =>
    let dependencies := related.dependencies.filter (·.facet == facet)
    if dependencies.isEmpty then none else some { related with dependencies }

/-- Tooling omits the current member. Popups include it. -/
def Panels.siblings? (panels : Panels) (label : Name) : Option GroupRelation :=
  panels.group?.map fun group => { group with entries := group.entries.filter (·.label != label) }

/-- A node's display information, independent of a rendered preview resource. A
manifest entry extends it; a node without a resource keeps it alone. -/
structure NodeOccurrenceMetadata extends Informal.BlockMetadata where
  /-- Authored/display label text, preserving string-authored punctuation without pretty-name quoting. -/
  authoredLabel : String := labelString label
  /-- Kind (definition, proposition, lemma, theorem, corollary). -/
  kind : Option Informal.Data.NodeKind := none
  /-- Resolved display title for this node. -/
  title : String
  /-- Canonical link target for the rendered informal node. -/
  href : Option String := none
deriving Inhabited, Repr, ToJson, FromJson

/-- Queryable statement entries carrying owner, tag, priority, or effort metadata. -/
def NodeOccurrenceMetadata.hasTriageMetadata (node : NodeOccurrenceMetadata) : Bool :=
  node.ownerDisplayName.isSome || node.priority.isSome ||
    node.effort.isSome || !node.tags.isEmpty

/--
Semantic preview entry consumed by generated renderers and custom tools.

Each entry describes one resource. The site catalog selects the primary
resource. Ordinary links, popup defaults and dependency membership are
independent choices. Join cached HTML by the resource key.
-/
structure Entry extends NodeOccurrenceMetadata where
  /-- Composite manifest lookup key for this target family. -/
  key : String
  /-- Manifest target family. -/
  targetKind : EntryKind
  /-- Which preview variant this entry contains; non-block entries use `statement`. -/
  facet : PreviewCache.Facet
  /--
  Structured heading caption for renderers that need to lay out the title. A
  proof's caption and label name its statement, as in "Proof of Theorem 1".
  -/
  displayCaption : Option String := none
  /-- Structured heading label or number for renderers that need to lay out the title. -/
  displayLabel : Option String := none
  /-- Source location lookup result for this manifest entry. -/
  sourceLocation : Informal.Data.SourceLocationResult :=
    Informal.Data.SourceLocationResult.unavailable "source location unavailable for this manifest entry"
  /-- Manifest/cache-backed preview keys for Lean code previews associated with this entry. -/
  leanCodePreviewKeys : Array String := #[]
  /-- This facet has no body of its own. Its ordered Lean panels supply the preview. -/
  codeOnlyPreview : Bool := false
  /-- This preview body was rendered from external source markup rather than native Verso prose. -/
  sourceBackedPreview : Bool := false
  /-- The default standalone preview selected after all resource bodies are rendered. -/
  defaultPreview : Bool := false
  /-- Canonical Lean code data associated with this informal node, if any. -/
  codeData : Option Informal.BlockCodeData := none
  /-- A canonical code panel owns its row. Groups address panels in display order
  through `leanCodePreviewKeys`. -/
  declPopupItems : Array VersoBlueprint.DeclSnippet.DeclPopupItem := #[]
  /-- Sparse differences from the panels selected by a code-only facet. -/
  panelOverrides? : Option (Array (String × VersoBlueprint.DeclSnippet.DeclPopupItem)) := none
  /-- Locator of this entry's typed prose body under `-verso-data/bodies/`, when it has
  prose that the browser renders faithfully (`PreviewBody.prepare`). Inline main and
  child popups prefer declaration rows, then this body, then the rendered fragment. -/
  typedBody : Option VersoBlueprint.ChunkLocator := none
  /--
  Issue number derived from `issueUrl` when its trailing path segment is numeric.
  The manifest builder populates it; `issueUrl` stays authoritative, and an entry
  built any other way may leave it `none` even when the URL carries a number.
  -/
  issueNumber : Option Nat := none
  /-- Whether the canonical proof shell is collapsed when this is a proof entry. -/
  foldProofBlock : Bool := false
  /-- Whether the associated Lean code panel is collapsed for this canonical traversal entry. -/
  foldCodeBlock : Bool := false
  /-- Whether this entry's relation popups open on hover rather than on click. -/
  relationPanelsOpenOnHover : Bool := false
  /-- Raw external markup attachments keyed by language and slot. -/
  externalMarkup : Array Informal.Data.ExternalMarkup := #[]
  /-- Original-source provenance attached to this entry. Lean entries may aggregate several nodes. -/
  sources : Array Informal.Source.Ref := #[]
deriving Inhabited, Repr, ToJson, FromJson

/-- Primary source ref for internal block-rendering paths that still accept one source attachment. -/
def Entry.primarySource? (entry : Entry) : Option Informal.Source.Ref :=
  entry.sources[0]?

/-- Convert manifest entry metadata to the shared informal block model. -/
def Entry.blockData (entry : Entry) (assessment : Option Validation.NodeAssessment := none)
    (completion : Option Realizations.Assessment.Completion.Counts := none) : Informal.BlockData := {
  completion
  assessment
  toBlockMetadata := entry.toBlockMetadata
  kind := entry.kind.getD .theorem
  role := if entry.facet == .proof then .proof else .authoredStatement
  codeData := entry.codeData
  sourceRef := entry.primarySource?
  sourceLocation := entry.sourceLocation
  foldProofBlock := entry.foldProofBlock
  foldCodeBlock := entry.foldCodeBlock
  relationPanelsOpenOnHover := entry.relationPanelsOpenOnHover
  count := 0
}

/--
Heading text for manifest-backed block rendering.

The optional override is used by embedding surfaces such as slides that want a
local display label without mutating the manifest entry.
-/
def Entry.heading (entry : Entry) (displayLabelOverride? : Option String := none) :
    BlockHeading :=
  let kindText :=
    match entry.kind with
    | some kind => toString kind
    | none => "Blueprint"
  let caption := (entry.displayCaption.getD kindText).trimAscii.toString
  let fallbackLabel := entry.label.toString
  let displayLabel := ((displayLabelOverride? <|> entry.displayLabel).getD fallbackLabel).trimAscii.toString
  { caption, displayLabel }

/-- Whether this manifest entry represents a source-backed external-markup node. -/
def Entry.isExternalMarkup (entry : Entry) : Bool :=
  match entry.targetKind with
  | .externalMarkup => true
  | _ => false

/-- Whether this manifest entry is a Lean code preview, the only valid target of
`Entry.leanCodePreviewKeys`. -/
def Entry.isLeanCodePreview (entry : Entry) : Bool :=
  entry.targetKind.isLeanCodePreview

/-- Whether this manifest entry represents an informal Blueprint block. -/
def Entry.isBlock (entry : Entry) : Bool :=
  match entry.targetKind with
  | .block => true
  | _ => false

/-- Whether this manifest entry represents an informal Blueprint node target. -/
def Entry.isBlueprintNodeTarget (entry : Entry) : Bool :=
  entry.targetKind.isBlueprintNodeTarget

/-- Whether this manifest entry represents the statement facet. -/
def Entry.isStatement (entry : Entry) : Bool :=
  match entry.facet with
  | .statement => true
  | _ => false

/-- Whether this manifest entry is a statement-facet Blueprint node query row. -/
def Entry.isQueryableStatement (entry : Entry) : Bool :=
  entry.isStatement && entry.isBlueprintNodeTarget

/-- Whether this manifest entry's authored public label matches `label`. -/
def Entry.matchesAuthoredLabel (entry : Entry) (label : String) : Bool :=
  entry.authoredLabel == label

/-- Whether this manifest entry carries original-source provenance for the document id. -/
def Entry.hasSourceDocument (entry : Entry) (id : String) : Bool :=
  entry.sources.any fun sourceRef => sourceRef.document == id

/-- Search whether the entry references Lean code whose key or declaration text contains `decl`. -/
def Entry.matchesCode (entry : Entry) (decl : String) : Bool :=
  entry.leanCodePreviewKeys.any (fun key => key.contains decl) ||
    entry.codeData.any fun code =>
      code.literateDeclarations.declarations.any (fun candidate => candidate.name.toString.contains decl) ||
      code.externalDecls.any fun externalRef =>
        externalRef.requestName.toString.contains decl || externalRef.written.toString.contains decl

/-- Keep the shared panel unless this facet has its own declaration evidence. -/
def Entry.declarationFor? (entry panel : Entry) : Option Data.ExternalRef := do
  let facts ← entry.codeData
  facts.displayExternalDecls.find? (LeanCodePreviewKey.externalKey · == panel.key)

/-- Exceptional ordinary links. Usually both title and destination come from
the primary resource. A click can select another facet, or a statement anchor
can exist even when only the proof has a preview. Hover is independent. -/
inductive ReferenceOverride where
  | facet (target : PreviewCache.Facet)
  | anchor (title : String) (href : Option String)
  deriving Inhabited, Repr, ToJson, FromJson

/-- One included label and its independently captured assessment. A resource
supplies its display metadata when present; an occurrence without a resource
retains its own metadata and has no preview key. -/
structure NodeRow where
  label : Name
  primaryKey : Option String := none
  /-- Only present when the ordinary occurrence differs from its primary resource. -/
  reference? : Option ReferenceOverride := none
  bodyless : Option NodeOccurrenceMetadata := none
  assessment : Option Validation.NodeAssessment
  completion : Option Realizations.Assessment.Completion.Counts := none
  deriving Inhabited, Repr, ToJson, FromJson

/-- Fields independent of the representation of frontier references. -/
structure Contents where
  /-- Included Blueprint labels, independent of graph blocks and preview multiplicity. -/
  nodes : Array NodeRow := #[]
  /-- Progress across the entire blueprint, including off-site requests. -/
  completion : Option Realizations.Assessment.Completion.Progress := none
  /--
  Internal generated-data schema marker for VBP tooling; not part of the public
  interface.
  -/
  vbpInternalSchemaVersion : Nat := manifestInternalSchemaVersion
  /--
  Semantic manifest entries keyed by `PreviewCache`, `PreviewKey.externalMarkup`,
  Lean preview key, or citation key. Strictly increasing in Lean string order
  for direct lookup by the page runtime.
  -/
  previews : Array Entry := #[]
  /-- Groups referenced by node parent links, in first appearance order. -/
  groups : Array Relation.GroupMetadata := #[]
  /-- Declared project tags (`:::tag`), sorted by normalized id, including tags with zero entries. -/
  tags : Array Informal.Data.TagDeclaration := #[]
  /-- Referenced off-site labels in traversal order paired with the number
  of preceding site nodes. Unknown labels have no placement. -/
  offsiteOrder : Array (Name × Nat) := #[]
  /-- Where the text of each document the included realization rows select is stored:
  one entry per digest (its `recordKey`) in `realizationDocumentStore`, in digest order,
  with the text's size. -/
  realizationDocuments : Array RealizationDocuments.DirectoryEntry := #[]
  /-- Original source documents referenced by source provenance entries. -/
  sourceDocuments : Array Informal.Source.Document := #[]
  /-- Project-wide TeX macro prelude shared by math formulas in this site. -/
  texPrelude : String := ""
deriving Inhabited, Repr

/-- In memory all references have their semantic keys. -/
structure File extends Contents where
  /-- All captured rows with structural keys, including off-site helpers. -/
  frontier : Informal.Frontier.Snapshot := default
deriving Inhabited, Repr

/-- Only the persisted file uses row numbers. It also determines the schema. -/
structure StoredFile extends Contents where
  /-- Exact captured frontier, including helpers without a rendered row. -/
  frontier : Informal.Frontier.Layout.Snapshot Nat := default
deriving Inhabited, Repr, ToJson, FromJson

/-- Encode the site or dump, rejecting missing or ambiguous live references
before the writer creates any files. -/
def File.encode (file : File) : Except String Json := do
  let frontier ← file.frontier.pack.mapError (s!"Blueprint manifest: {·}")
  return toJson ({ toContents := file.toContents, frontier } : StoredFile)

instance : FromJson File where
  fromJson? json := do
    let file : StoredFile ← fromJson? json
    return { toContents := file.toContents, frontier := ← file.frontier.unpack }

/-- Declared source document with the given id, if present. -/
def File.sourceDocument? (file : File) (id : String) : Option Informal.Source.Document :=
  file.sourceDocuments.find? fun document => document.id == id

/-- Manifest entries carrying original-source provenance. -/
def File.entriesWithSource (file : File) : Array Entry :=
  file.previews.filter fun entry => !entry.sources.isEmpty

/-- Manifest entries whose original-source provenance points at the given document id. -/
def File.entriesForSourceDocument (file : File) (id : String) : Array Entry :=
  file.previews.filter fun entry => entry.hasSourceDocument id

/-- Statement-facet block entries, the primary row set for client label queries. -/
def File.blockStatementEntries (file : File) : Array Entry :=
  file.previews.filter (fun entry => entry.isBlock && entry.isStatement)

/-- All block entries matching the authored public label string, including non-statement facets. -/
def File.findBlockEntriesByLabel (file : File) (label : String) : Array Entry :=
  file.previews.filter fun entry =>
    entry.isBlock && entry.matchesAuthoredLabel label

/--
All queryable Blueprint entries matching the authored public label string,
including non-statement facets for normal blocks.
-/
def File.findQueryableEntriesByLabel (file : File) (label : String) : Array Entry :=
  file.previews.filter fun entry =>
    if entry.isBlock then
      entry.matchesAuthoredLabel label
    else
      entry.isExternalMarkup && entry.isStatement && entry.matchesAuthoredLabel label

/--
Best public block entry for a label.

Statement entries are primary because most clients ask for node metadata rather
than a proof-only rendered facet. If a label only has another facet, return it.
-/
def File.findPrimaryBlockEntry? (file : File) (label : String) : Option Entry :=
  let entries := file.findBlockEntriesByLabel label
  entries.find? (·.isStatement) <|> entries[0]?

/-- Build a reusable projection once when querying multiple nodes. -/
def File.realizationIndex (file : File) : RealizationDisplay.Index :=
  RealizationDisplay.Index.ofRecords file.frontier.toRecords

/-
Rendered-fragment cache paired with the semantic preview manifest.

This namespace owns presentation artifacts only: opaque rendered fragments
and the Verso hover payloads referenced by those fragments. Semantic facts that
custom consumers may need to query belong in `PreviewManifest.Entry`, not in
HTML attributes or text that consumers would need to scrape from cached markup.
-/
namespace HtmlCache

/--
First hover id reserved for cache-rendered fragments.

Verso writes page-local hover tables after rendering the main document. Cache
fragments are rendered separately and then merged into that table, so their ids
must live outside the normal small page-local range unless the HTML fragments are
structurally remapped. Keeping a reserved range preserves normal
`data-verso-hover` markup without duplicating hover payloads into each fragment.
-/
def hoverIdStart : Nat := 1000000

structure HoverDoc where
  /-- Numeric `data-verso-hover` id reserved for a cached rendered fragment. -/
  id : Nat
  /-- Rendered hover payload HTML for this id. -/
  html : String
deriving Inhabited, Repr, ToJson, FromJson

structure Entry where
  /-- Composite preview lookup key for this rendered fragment. -/
  key : String
  /-- Rendered fragment for content without a typed renderer. -/
  html : String
deriving Inhabited, Repr, ToJson, FromJson

/-- Whether this record supplies a rendered body to the page runtime. -/
def Entry.hasBody (entry : Entry) : Bool :=
  !BrowserString.isBlank entry.html

structure File where
  /-- Opaque rendered fragments in the same strict key order as the manifest. -/
  entries : Array Entry := #[]
  /-- Verso hover payloads referenced by the rendered fragments. -/
  hoverDocs : Array HoverDoc := #[]
deriving Inhabited, Repr, ToJson, FromJson

def File.hoverDocsJson (file : File) : Json :=
  file.hoverDocs.foldl (init := Json.mkObj []) fun out doc =>
    out.setObjVal! (toString doc.id) (Json.str doc.html)

end HtmlCache

end Informal.PreviewManifest
