/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprintRuntime.CodeGroup

public section

/-!
Pure manifest lookup and source-provenance selection policy shared by both the
native JSON oracle (`VersoBlueprintRuntime.ManifestResolver`) and the browser
VIR runtime (`VersoBlueprintVir.Program`).

Intentionally has zero `Lean.Json` or `Std.HashMap` dependencies so the browser
`.irpkg` closure stays minimal and fast to load.
-/

namespace VersoBlueprint.Runtime.ManifestPolicy

open Informal.PreviewManifest (EntryKind)

def trim (value : String) : String :=
  Informal.BrowserString.trim value

def previewKey (label facet : String) : String :=
  let label := trim label
  let facet := trim facet
  let facet := if facet.isEmpty then "statement" else facet
  if label.isEmpty then "" else s!"{label}--{facet}"

def declarationPreviewKey (declaration : String) : String :=
  let declaration := trim declaration
  if declaration.isEmpty then
    ""
  else if declaration.startsWith "Informal.LeanCodePreview." then
    declaration
  else
    "Informal.LeanCodePreview." ++ declaration

structure EntryMeta where
  key : String
  targetKind : Option EntryKind
  label : Option String
  authoredLabel : String
  facet : Option String
  defaultPreview : Bool
  href : String
deriving Inhabited, BEq

/-- Project only the fields used by lookup. A browser probe can read the
selected object in place, without copying a manifest or parsing JSON. Keep
absent labels and facets distinct from explicitly supplied empty strings. -/
def EntryMeta.read? {m : Type → Type} [Monad m]
    (string? : String → m (Option String)) (boolean : String → m Bool)
    (kind? : m (Option EntryKind)) :
    m (Option EntryMeta) := do
  let some key ← string? "key" | return none
  if (trim key).isEmpty then return none
  return some {
    key
    targetKind := ← kind?
    label := ← string? "label"
    authoredLabel := (← string? "authoredLabel").getD ""
    facet := ← string? "facet"
    defaultPreview := ← boolean "defaultPreview"
    href := (← string? "href").getD ""
  }

structure LookupResult where
  ok : Bool
  key : String
  reason : String
  label : String
  facet : String
  declaration : String
  href : String
  sourceLocationError : String
deriving Inhabited, BEq

/-- Visit each canonical label and distinct alias once per entry in manifest
order. The caller owns the storage and need only project the two labels. -/
@[inline] def indexLabelsM {m : Type → Type} [Monad m] {α σ β : Type}
    (entries : Array α) (initial : σ)
    (empty : β) (equal : β → β → m Bool)
    (labels : α → m (β × β))
    (add : σ → β → α → m σ) : m σ := do
  let mut index := initial
  for entry in entries do
    let (label, alias) ← labels entry
    unless ← equal label empty do index ← add index label entry
    unless ← equal alias label do
      unless ← equal alias empty do index ← add index alias entry
  return index

def entryMatchesLabel (entry : EntryMeta) (label : String) : Bool :=
  entry.label == some label || entry.authoredLabel == label

def isBlockEntryForLabel (entry : EntryMeta) (label : String) : Bool :=
  entryMatchesLabel entry label && entry.targetKind == some .block

def isExternalMarkupEntryForLabel (entry : EntryMeta) (label : String) : Bool :=
  entryMatchesLabel entry label && entry.targetKind == some .externalMarkup && entry.facet == some "statement"

/-- Canonical defaults take precedence over authored aliases, regardless of
manifest order. Among aliases the first default wins. -/
private def defaultForLabel? (candidates : Array EntryMeta) (label : String) :
    Option EntryMeta := Id.run do
  let mut alias? := none
  for entry in candidates do
    unless entry.defaultPreview &&
        entry.targetKind.any (·.isBlueprintNodeTarget) do continue
    if entry.label == some label then return some entry
    if entry.authoredLabel == label && alias?.isNone then alias? := some entry
  return alias?

def selectLabelFallback?
    (candidates : Array EntryMeta)
    (label facet : String) (explicitFacet : Bool) : Option EntryMeta := Id.run do
  let mut first? := none
  let mut blockStatement? := none
  let mut externalStatement? := none
  for entry in candidates do
    if isBlockEntryForLabel entry label then
      if first?.isNone then first? := some entry
      if explicitFacet && entry.facet == some facet then return some entry
      if entry.facet == some "statement" && blockStatement?.isNone then blockStatement? := some entry
    else if isExternalMarkupEntryForLabel entry label then
      if first?.isNone then first? := some entry
      if externalStatement?.isNone then externalStatement? := some entry
  if explicitFacet then
    if facet == "statement" then externalStatement? else none
  else
    blockStatement? <|> externalStatement? <|> first?

private def selectLabelM {m : Type → Type} [Monad m]
    (getByKey : String → m (Option EntryMeta))
    (getCandidates : String → m (Array EntryMeta))
    (label facet key : String) (hasExplicit : Bool) : m (Option EntryMeta) := do
  let direct? := (← getByKey key).filter (isBlockEntryForLabel · label)
  if let some entry := direct? then
    if hasExplicit || (entry.defaultPreview && entry.label == some label) then
      return some entry
  let candidates ← getCandidates label
  if !hasExplicit then
    if let some entry := defaultForLabel? candidates label then return some entry
  return direct? <|> selectLabelFallback? candidates label facet hasExplicit

/-- Native and VIR callers share a direct key probe and lazy candidate selection. -/
def resolveLabelM {m : Type → Type} [Monad m]
    (getByKey : String → m (Option EntryMeta))
    (getCandidates : String → m (Array EntryMeta))
    (rawLabel rawFacet : String) (explicitFacet : Bool) : m LookupResult := do
  let label := trim rawLabel
  let requestedFacet := if explicitFacet then trim rawFacet else ""
  let hasExplicit := !requestedFacet.isEmpty
  let facet := if hasExplicit then requestedFacet else "statement"
  let key := previewKey label facet
  if label.isEmpty then
    return {
      ok := false, key := "", reason := "missing-label", label := "", facet,
      declaration := "", href := "", sourceLocationError := "label missing"
    }
  match ← selectLabelM getByKey getCandidates label facet key hasExplicit with
  | none =>
      return {
        ok := false, key, reason := "label-entry-missing", label, facet,
        declaration := "", href := "", sourceLocationError := "label entry missing"
      }
  | some entry =>
      return {
        ok := true
        key := entry.key
        reason := ""
        label
        facet := entry.facet.getD facet
        declaration := ""
        href := entry.href
        sourceLocationError := ""
      }

private def selectDeclarationM {m : Type → Type} [Monad m]
    (getByKey : String → m (Option EntryMeta))
    (getCandidates : String → m (Array EntryMeta))
    (declaration key : String) : m (Option EntryMeta) := do
  if let some entry ← getByKey key then
    if entry.targetKind == some .leanDecl then
      return some entry
  let candidates ← getCandidates declaration
  return candidates.find? fun entry =>
    entry.targetKind == some .leanDecl && (entry.label == some declaration || entry.key == key)

/--
Single-source declaration resolution parameterized over an O(1) key probe and
lazy candidate fallback.
-/
def resolveDeclarationM {m : Type → Type} [Monad m]
    (getByKey : String → m (Option EntryMeta))
    (getCandidates : String → m (Array EntryMeta))
    (rawDecl : String) : m LookupResult := do
  let declaration := trim rawDecl
  let key := declarationPreviewKey declaration
  if declaration.isEmpty then
    return {
      ok := false, key := "", reason := "missing-declaration", label := "", facet := "",
      declaration := "", href := "", sourceLocationError := "declaration missing"
    }
  match ← selectDeclarationM getByKey getCandidates declaration key with
  | none =>
      return {
        ok := false, key, reason := "declaration-entry-missing", label := "", facet := "",
        declaration, href := "", sourceLocationError := "declaration entry missing"
      }
  | some entry =>
      return {
        ok := true
        key := entry.key
        reason := ""
        label := ""
        facet := ""
        declaration := entry.label.getD declaration
        href := entry.href
        sourceLocationError := ""
      }

structure SourceEntryProbe where
  isObject : Bool
  key : String
  hasMarker : Bool
  sourceDocIds : Array String
deriving Inhabited, BEq

structure SourceInspectInput where
  stringKey : String
  hasOwnManifestEntry : Bool
  nested : SourceEntryProbe
  outer : SourceEntryProbe
  resolved : SourceEntryProbe
deriving Inhabited, BEq

structure SourceInspectResult where
  ok : Bool
  key : String
  reason : String
  /-- `"nested"`, `"outer"`, `"resolved"`, or `""`. -/
  target : String
  documentIds : Array String
deriving Inhabited, BEq

def isSourceMetadataProbe (probe : SourceEntryProbe) : Bool :=
  probe.isObject && !(trim probe.key).isEmpty && probe.hasMarker

def inspectSourceMeta (input : SourceInspectInput) : SourceInspectResult :=
  let direct? : Option (SourceEntryProbe × String) :=
    if input.hasOwnManifestEntry then
      if isSourceMetadataProbe input.nested then some (input.nested, "nested") else none
    else
      if isSourceMetadataProbe input.outer then some (input.outer, "outer") else none
  let key := trim <| match direct? with
    | some (probe, _) => probe.key
    | none =>
        if !(trim input.stringKey).isEmpty then input.stringKey
        else input.outer.key
  if key.isEmpty then
    { ok := false, key := "", reason := "missing-key", target := "", documentIds := #[] }
  else
    let chosen? : Option (SourceEntryProbe × String) :=
      direct? <|> (if input.resolved.isObject then some (input.resolved, "resolved") else none)
    match chosen? with
    | none =>
        { ok := false, key, reason := "manifest-entry-missing", target := "", documentIds := #[] }
    | some (probe, target) =>
        let docIds := probe.sourceDocIds.map trim
        {
          ok := !docIds.isEmpty
          key
          reason := if docIds.isEmpty then "source-missing" else ""
          target
          documentIds := docIds
        }

end VersoBlueprint.Runtime.ManifestPolicy
