/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

import Lean.Data.Json.FromToJson
import VersoBlueprintRuntime.ManifestPolicy
import Lean.Data.Json.Parser
import Lean.Data.Json.Printer
import Std.Data.HashMap
import VersoBlueprintRuntime.ManifestDefaults

/-!
Native test oracle for the browser manifest conformance campaign.
The host representation here is JSON. Selection uses the same Lean policy as VIR.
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

/-- A request batch resolved against an already prepared manifest. -/
structure RequestBatchInput where
  abiVersion : Nat
  requests : Array Request := #[]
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
def prepareManifest (input : BatchInput) : Except String PreparedManifest := do
  ensureAbiVersion input.abiVersion
  pure { index := ← Index.decode input.manifest }

/-- Resolve a typed request batch without rebuilding the manifest index. -/
def resolvePrepared (prepared : PreparedManifest) (requests : Array Request) : BatchOutput :=
  { results := requests.map prepared.index.resolve }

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
    pure (resolvePrepared prepared input.requests)

def resolveBatch (input : BatchInput) : Except String BatchOutput := do
  let prepared ← prepareManifest input
  pure (resolvePrepared prepared input.requests)

def resolveBatchJson (inputJson : String) : String :=
  batchOutputJson do
    let input ← Json.parse inputJson >>= fromJson? (α := BatchInput)
    resolveBatch input

private def checkPrepared (source output : String) : IO Unit := do
  let .ok input := Lean.Json.parse source >>= Lean.fromJson? (α := BatchInput) | return
  let .ok prepared := prepareManifest input | return
  let requests : RequestBatchInput := {
    abiVersion := input.abiVersion, requests := input.requests }
  let requestJson := (Lean.toJson requests).compress
  let resolve := resolvePreparedJson prepared
  unless resolve requestJson == output do
    throw <| IO.userError "Prepared lookup differs from batch lookup"
  for rejected in #["not json", (Lean.toJson { requests with abiVersion := requests.abiVersion + 1 }).compress] do
    let .ok result := Lean.Json.parse (resolve rejected) >>= Lean.fromJson? (α := BatchOutput)
      | throw <| IO.userError "Malformed failure envelope"
    unless !result.ok && !result.error.isEmpty && result.results.isEmpty do
      throw <| IO.userError "Prepared lookup did not reject malformed request"
  unless resolve requestJson == output do
    throw <| IO.userError "Rejected requests damaged retained prepared index"

end VersoBlueprint.Runtime.ManifestResolver

open VersoBlueprint.Runtime.ManifestResolver

/-- Native correctness oracle for the shared browser conformance cases. -/
public def main : IO Unit := do
  let input ← IO.getStdin
  let output ← IO.getStdout
  repeat
    let source ← input.getLine
    if source.isEmpty then break
    let result := resolveBatchJson source
    checkPrepared source result
    output.putStrLn result
