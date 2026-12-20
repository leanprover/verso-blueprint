/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import Lean.Data.Json
import Std.Data.HashMap
import Std.Data.HashSet
import VersoBlueprintRuntime.Chunk

/-!
Writing and reading the keyed chunk stores of a generated site
(`VersoBlueprint.ChunkStore`). A store keeps records under string keys in bounded,
content-hashed chunks; the manifest locates each record (`ChunkLocator`). Each store's
module supplies the codec of its chunk type.
-/

namespace VersoBlueprint

/-- Deterministic 64-bit FNV-1a hex content hash for revisioned chunk filenames and locators. -/
def contentRevisionHex (payload : String) : String :=
  let h : UInt64 := payload.toUTF8.foldl
    (init := (14695981039346656037 : UInt64))
    fun acc b => (acc ^^^ b.toUInt64) * (1099511628211 : UInt64)
  String.ofList (Nat.toDigits 16 h.toNat)

/-- An encoded chunk ready to write to its store's directory. -/
structure PackedChunk where
  chunkName : String
  revision : String
  json : String
deriving Repr

/-- Pack keyed records into bounded, content-hashed chunks of `store`, in key order, and
return each key's locator. `encode` writes one chunk of records. -/
def ChunkStore.pack {α : Type} (store : ChunkStore) (encode : Array (String × α) → String)
    (records : Array (String × α)) (perChunk : Nat := 32) :
    Array PackedChunk × Std.HashMap String ChunkLocator := Id.run do
  let sorted := records.qsort (·.1 < ·.1)
  let limit := max 1 perChunk
  let mut chunks := #[]
  let mut locators := {}
  let mut start := 0
  while start < sorted.size do
    let records := sorted.extract start (start + limit)
    let json := encode records
    let revision := contentRevisionHex json
    let chunkName := store.chunkName chunks.size revision
    chunks := chunks.push { chunkName, revision, json }
    for (key, _) in records do
      locators := locators.insert key { chunkName, revision, recordKey := key }
    start := start + limit
  return (chunks, locators)

/-- Records by key from the chunk files of `store` in a generated data directory,
reading each chunk that `locators` name once. `decode` reads one chunk's records. -/
def ChunkStore.read {α : Type} (store : ChunkStore)
    (decode : Lean.Json → Except String (Array (String × α)))
    (dataDir : System.FilePath) (locators : Array ChunkLocator) :
    IO (Std.HashMap String α) := do
  let mut records := {}
  let mut read : Std.HashSet String := {}
  for loc in locators do
    if read.contains loc.chunkName then continue
    read := read.insert loc.chunkName
    let path := dataDir / store.directory / loc.chunkName
    let json ← IO.ofExcept <| Lean.Json.parse (← IO.FS.readFile path)
    let chunk ← IO.ofExcept <| (decode json).mapError (s!"Blueprint {store.directory} chunk {path}: " ++ ·)
    for (key, value) in chunk do
      records := records.insert key value
  return records

end VersoBlueprint
