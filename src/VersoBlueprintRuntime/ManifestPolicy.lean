/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

import VersoBlueprint.Lib.BrowserString

public section

/-!
Pure manifest lookup and source-provenance selection policy shared by both the
native JSON oracle (`VersoBlueprintRuntime.ManifestResolver`) and the browser
VIR runtime (`VersoBlueprintVir.Program`).

Intentionally has zero `Lean.Json` or `Std.HashMap` dependencies so the browser
`.irpkg` closure stays minimal and fast to load.
-/

namespace VersoBlueprint.Runtime.ManifestPolicy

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
  targetKind : String
  label : String
  hasLabel : Bool := true
  authoredLabel : String
  facet : String
  hasFacet : Bool := true
  defaultPreview : Bool
  href : String
deriving Inhabited, BEq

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

def entryMatchesLabel (entry : EntryMeta) (label : String) : Bool :=
  entry.label == label || entry.authoredLabel == label

def isBlockEntryForLabel (entry : EntryMeta) (label : String) : Bool :=
  entryMatchesLabel entry label && entry.targetKind == "block"

def isExternalMarkupEntryForLabel (entry : EntryMeta) (label : String) : Bool :=
  entryMatchesLabel entry label && entry.targetKind == "externalMarkup" && entry.facet == "statement"

def selectLabelEntry?
    (defaultEntry? exactEntry? : Option EntryMeta)
    (candidates : Array EntryMeta)
    (label facet : String) (explicitFacet : Bool) : Option EntryMeta :=
  let prepared? := if !explicitFacet then defaultEntry? else none
  let exact? := exactEntry?.filter (isBlockEntryForLabel · label)
  prepared? <|> exact? <|> Id.run do
    let mut first? := none
    let mut blockStatement? := none
    let mut externalStatement? := none
    for entry in candidates do
      if isBlockEntryForLabel entry label then
        if first?.isNone then first? := some entry
        if explicitFacet && entry.facet == facet then return some entry
        if entry.facet == "statement" && blockStatement?.isNone then blockStatement? := some entry
      else if isExternalMarkupEntryForLabel entry label then
        if first?.isNone then first? := some entry
        if externalStatement?.isNone then externalStatement? := some entry
    if explicitFacet then
      if facet == "statement" then externalStatement? else none
    else
      blockStatement? <|> externalStatement? <|> first?

def resolveLabelMeta
    (defaultEntry? exactEntry? : Option EntryMeta)
    (candidates : Array EntryMeta)
    (rawLabel rawFacet : String) (explicitFacet : Bool) : LookupResult :=
  let label := trim rawLabel
  let requestedFacet := if explicitFacet then trim rawFacet else ""
  let hasExplicitFacet := !requestedFacet.isEmpty
  let facet := if hasExplicitFacet then requestedFacet else "statement"
  let key := previewKey label facet
  if label.isEmpty then
    {
      ok := false, key := "", reason := "missing-label", label := "", facet,
      declaration := "", href := "", sourceLocationError := "label missing"
    }
  else
    match selectLabelEntry? defaultEntry? exactEntry? candidates label facet hasExplicitFacet with
    | none =>
        {
          ok := false, key, reason := "label-entry-missing", label, facet,
          declaration := "", href := "", sourceLocationError := "label entry missing"
        }
    | some entry =>
        {
          ok := true
          key := entry.key
          reason := ""
          label
          facet := if entry.hasFacet then entry.facet else facet
          declaration := ""
          href := entry.href
          sourceLocationError := ""
        }

def selectDeclarationEntry?
    (exactEntry? : Option EntryMeta)
    (candidates : Array EntryMeta)
    (declaration : String) : Option EntryMeta :=
  let key := declarationPreviewKey declaration
  let exact? := exactEntry?.filter (·.targetKind == "leanDecl")
  exact? <|> candidates.find? fun entry =>
    entry.targetKind == "leanDecl" && (entry.label == declaration || entry.key == key)

def resolveDeclarationMeta
    (exactEntry? : Option EntryMeta)
    (candidates : Array EntryMeta)
    (rawDecl : String) : LookupResult :=
  let declaration := trim rawDecl
  let key := declarationPreviewKey declaration
  if declaration.isEmpty then
    {
      ok := false, key := "", reason := "missing-declaration", label := "", facet := "",
      declaration := "", href := "", sourceLocationError := "declaration missing"
    }
  else
    match selectDeclarationEntry? exactEntry? candidates declaration with
    | none =>
        {
          ok := false, key, reason := "declaration-entry-missing", label := "", facet := "",
          declaration, href := "", sourceLocationError := "declaration entry missing"
        }
    | some entry =>
        {
          ok := true
          key := entry.key
          reason := ""
          label := ""
          facet := ""
          declaration := if entry.hasLabel then entry.label else declaration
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
