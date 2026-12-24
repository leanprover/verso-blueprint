/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean.Data.Json.FromToJson
import VersoBlueprintRuntime.ManifestPolicy
import Lean.Data.Json.Parser
import Lean.Data.Json.Printer
import Std.Data.HashMap
import VersoBlueprintRuntime.ManifestDefaults

public section

/-!
A portable, pure resolver for generated Blueprint manifests.

This module intentionally does not import Blueprint's elaboration, traversal,
rendering, filesystem, or process layers. It consumes the existing generated
manifest JSON, validates the subset used by browser data clients, and answers a
batch of lookup requests. Browser hosts remain responsible for fetching and
caching the JSON.

`resolveBatchJson` is the coarse string-to-string root intended for VIR/FIR
conformance experiments. `prepareManifestJson` and `resolvePreparedJson` split
manifest preparation from request batches so a runtime adapter can retain the
immutable prepared value explicitly. `resolveBatch` is the typed native entry
point used by tests and other Lean callers.
-/

namespace VersoBlueprint.Runtime.ManifestResolver

open Lean

def abiVersion : Nat := 1

inductive RequestKind where
  | preview
  | label
deriving Inhabited, Repr, BEq, ToJson, FromJson

structure Request where
  id : String
  kind : RequestKind
  value : String
  facet : Option String := none
deriving Inhabited, ToJson, FromJson

structure BatchInput where
  abiVersion : Nat
  manifest : Json
  requests : Array Request := #[]
deriving Inhabited, ToJson, FromJson

/-- The manifest-bearing half of the runtime protocol, decoded once per artifact revision. -/
structure ManifestInput where
  abiVersion : Nat
  manifest : Json
deriving Inhabited, ToJson, FromJson

/-- A request batch resolved against an already prepared manifest. -/
structure RequestBatchInput where
  abiVersion : Nat
  requests : Array Request := #[]
  /-- When `some false`, omit `manifestEntry` payloads on resolved entries so
  hosts reattach by `key` without cloning JSON objects. -/
  includeEntry : Option Bool := none
deriving Inhabited, ToJson, FromJson

structure Result where
  requestId : String
  kind : RequestKind
  ok : Bool := false
  key : String := ""
  reason : String := ""
  label : Option String := none
  facet : Option String := none
  manifestEntry : Option Json := none
  href : String := ""
  sourceLocation : Json
deriving Inhabited, ToJson, FromJson

structure BatchOutput where
  abiVersion : Nat := ManifestResolver.abiVersion
  ok : Bool := true
  error : String := ""
  results : Array Result := #[]
deriving Inhabited, ToJson, FromJson

private def trim (value : String) : String :=
  ManifestPolicy.trim value

private def isObject : Json → Bool
  | .obj _ => true
  | _ => false

private def field? (json : Json) (name : String) : Option Json :=
  json.getObjVal? name |>.toOption

private def stringField? (json : Json) (name : String) : Option String :=
  (field? json name).bind (·.getStr?.toOption)

private def boolField (json : Json) (name : String) : Bool :=
  match field? json name with
  | some (.bool value) => value
  | _ => false

private def requiredArrayField
    (json : Json) (name objectMessage missingMessage : String) : Except String (Array Json) := do
  if !isObject json then
    throw objectMessage
  match field? json name with
  | some (.arr values) => pure values
  | _ => throw missingMessage

private def unavailableSourceLocation (message : String) : Json :=
  Json.mkObj [
    ("ok", .bool false),
    ("location", .null),
    ("error", .str message)
  ]

private structure Entry where
  raw : Json
  metadata : ManifestPolicy.EntryMeta
  sourceLocation : Json
deriving Inhabited

private structure Index where
  entriesByLabel : Std.HashMap String (Array ManifestPolicy.EntryMeta) := {}
  entriesByKey : Std.HashMap String Entry := {}
deriving Inhabited

/--
An immutable, validated Blueprint manifest index.

Runtime adapters may retain this value behind their own explicit handle. The
representation remains private so VIR, FIR, and native hosts share the same
preparation and lookup semantics without making the index layout part of the
wire protocol.
-/
structure PreparedManifest where
  private index : Index

private def decodeEntry (raw : Json) (index : Nat) : Except String Entry := do
  if !isObject raw then
    throw s!"Blueprint manifest entry {index} must be an object"
  let kind? := (field? raw "targetKind").bind fun value =>
    (fromJson? (α := Informal.PreviewManifest.EntryKind) value).toOption
  let some metadata := ManifestPolicy.EntryMeta.read? (m := Id) (stringField? raw) (boolField raw) kind?
    | throw s!"Blueprint manifest entry {index} is missing key"
  let sourceLocation ←
    match field? raw "sourceLocation" with
    | some value => pure value
    | none => throw s!"Blueprint manifest entry {index} is missing sourceLocation"
  if !isObject sourceLocation then
    throw s!"Blueprint manifest entry {index} is missing sourceLocation"
  match field? sourceLocation "ok" with
  | some (.bool _) => pure ()
  | _ => throw s!"Blueprint manifest entry {index} sourceLocation.ok must be boolean"
  pure { raw, metadata, sourceLocation }

private def decodeEntries (manifest : Json) :
    Except String (Array ManifestPolicy.EntryMeta × Std.HashMap String Entry) := do
  let rawEntries ← requiredArrayField manifest "previews"
    "Blueprint manifest must be an object with a previews array"
    "Blueprint manifest is missing previews array"
  let mut entries := #[]
  let mut entriesByKey : Std.HashMap String Entry := {}
  for index in [:rawEntries.size] do
    let entry ← decodeEntry rawEntries[index]! index
    let key := trim entry.metadata.key
    if entriesByKey.contains key then
      throw s!"Blueprint manifest contains duplicate key {key}"
    entries := entries.push entry.metadata
    entriesByKey := entriesByKey.insert key entry
  pure (entries, entriesByKey)

private def Index.decode (manifest : Json) : Except String Index := do
  let (entries, entriesByKey) ← decodeEntries manifest
  let mut defaults := {}
  for entry in entries do
    if entry.defaultPreview then
      defaults ← Informal.PreviewManifest.recordDefault defaults (entry.label.getD "") entry.targetKind
  let entriesByLabel : Std.HashMap String (Array ManifestPolicy.EntryMeta) :=
    ManifestPolicy.indexLabelsM (m := Id) entries {} "" (· == ·)
      (fun e => (e.label.getD "", e.authoredLabel))
      (fun index label e => index.alter label fun es => some ((es.getD #[]).push e))
  pure { entriesByLabel, entriesByKey }

private def Index.byKey (index : Index) (key : String) : Option ManifestPolicy.EntryMeta :=
  index.entriesByKey[key]?.map (·.metadata)

private def Index.candidates (index : Index) (label : String) : Array ManifestPolicy.EntryMeta :=
  index.entriesByLabel.getD label #[]

private def missingResult
    (request : Request) (key reason message : String) : Result := {
  requestId := request.id
  kind := request.kind
  key
  reason
  sourceLocation := unavailableSourceLocation message
}

/-- Reattach the original entry and source location to the shared lookup result. -/
private def lookupResult (index : Index) (request : Request)
    (result : ManifestPolicy.LookupResult) : Result :=
  let entry := if result.ok then index.entriesByKey[trim result.key]? else none
  {
    requestId := request.id
    kind := request.kind
    ok := result.ok
    key := result.key
    reason := result.reason
    label := some result.label
    facet := some result.facet
    manifestEntry := entry.map (·.raw)
    href := result.href
    sourceLocation := match entry with
      | some e => e.sourceLocation
      | none => unavailableSourceLocation result.sourceLocationError
  }

private def resolvePreview (index : Index) (request : Request) : Result :=
  let key := trim request.value
  if key.isEmpty then
    missingResult request "" "missing-key" "preview key missing"
  else
    match index.entriesByKey.get? key with
    | none => missingResult request key "manifest-entry-missing" "manifest entry missing"
    | some entry => {
        requestId := request.id, kind := request.kind, ok := true, key
        manifestEntry := some entry.raw, href := entry.metadata.href
        sourceLocation := entry.sourceLocation }

private def Index.resolve (index : Index) (request : Request) : Result :=
  match request.kind with
  | .preview => resolvePreview index request
  | .label => lookupResult index request <|
      ManifestPolicy.resolveLabelM (m := Id) index.byKey index.candidates
        (trim request.value) (request.facet.getD "") request.facet.isSome

private def ensureAbiVersion (actual : Nat) : Except String Unit :=
  if actual == ManifestResolver.abiVersion then
    pure ()
  else
    throw s!"unsupported manifest resolver ABI version {actual}"

/-- Validate a manifest and construct its immutable lookup index. -/
def prepareManifest (input : ManifestInput) : Except String PreparedManifest := do
  ensureAbiVersion input.abiVersion
  pure { index := ← Index.decode input.manifest }

/-- Decode and prepare the manifest-bearing half of the JSON protocol. -/
def prepareManifestJson (inputJson : String) : Except String PreparedManifest := do
  let input ← Json.parse inputJson >>= fromJson? (α := ManifestInput)
  prepareManifest input

/-- Resolve a typed request batch without rebuilding the manifest index. -/
def resolvePrepared
    (prepared : PreparedManifest) (requests : Array Request)
    (includeEntry : Bool := true) : BatchOutput :=
  { results := requests.map fun request =>
      let result := prepared.index.resolve request
      if includeEntry then result else { result with manifestEntry := none } }

private def batchOutputJson (output : Except String BatchOutput) : String :=
  let output : BatchOutput :=
    match output with
    | .error error => { ok := false, error }
    | .ok output => output
  toJson output |>.compress

/-- Decode and resolve a request-only JSON batch against a prepared manifest. -/
def resolvePreparedJson (prepared : PreparedManifest) (inputJson : String) : String :=
  batchOutputJson do
    let input ← Json.parse inputJson >>= fromJson? (α := RequestBatchInput)
    ensureAbiVersion input.abiVersion
    pure (resolvePrepared prepared input.requests (input.includeEntry.getD true))

def resolveBatch (input : BatchInput) : Except String BatchOutput := do
  let prepared ← prepareManifest { abiVersion := input.abiVersion, manifest := input.manifest }
  pure (resolvePrepared prepared input.requests)

def resolveBatchJson (inputJson : String) : String :=
  batchOutputJson do
    let input ← Json.parse inputJson >>= fromJson? (α := BatchInput)
    resolveBatch input

end VersoBlueprint.Runtime.ManifestResolver
