/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import Lean.Data.Json
public import Std.Data.HashMap
public import Std.Data.HashSet
public import VersoBlueprintRuntime.Chunk

public section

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
return each key's locator. `encode` writes one chunk of records. The chunks continue
`previous`, an earlier batch of the same store: a batch never shares a chunk with
another, so a reader of one batch loads none of the other's records. -/
def ChunkStore.pack {α : Type} (store : ChunkStore) (encode : Array (String × α) → String)
    (records : Array (String × α)) (perChunk : Nat := 32) (previous : Array PackedChunk := #[]) :
    Array PackedChunk × Std.HashMap String ChunkLocator := Id.run do
  let sorted := records.qsort (·.1 < ·.1)
  let limit := max 1 perChunk
  let mut chunks := previous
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

/-- Records by key from the chunks of `store` that `locators` name, loading each chunk
once by name with `load`, from disk or from memory. `decode` reads one chunk's records. -/
def ChunkStore.load {α : Type} (store : ChunkStore)
    (decode : Lean.Json → Except String (Array (String × α)))
    (load : String → IO String) (locators : Array ChunkLocator) :
    IO (Std.HashMap String α) := do
  let mut records := {}
  let mut read : Std.HashSet String := {}
  for loc in locators do
    if read.contains loc.chunkName then continue
    read := read.insert loc.chunkName
    let chunk ← IO.ofExcept <| (Lean.Json.parse (← load loc.chunkName) >>= decode).mapError
      (s!"Blueprint {store.directory} chunk {loc.chunkName}: " ++ ·)
    for (key, value) in chunk do
      records := records.insert key value
  return records

/-- Read a chunk file of `store` in a generated data directory. The name comes from a
manifest, so it must be one that `chunkName` writes: nothing else names a chunk, and a
path could leave the store. -/
def ChunkStore.readFile (store : ChunkStore) (dataDir : System.FilePath) (name : String) : IO String := do
  unless store.isChunkName name do
    throw <| IO.userError s!"Blueprint {store.directory} store: invalid chunk name {name.quote}"
  IO.FS.readFile (dataDir / store.directory / name)

/-- `ChunkStore.load` from the chunk files of `store` in a generated data directory. -/
def ChunkStore.read {α : Type} (store : ChunkStore)
    (decode : Lean.Json → Except String (Array (String × α)))
    (dataDir : System.FilePath) (locators : Array ChunkLocator) :
    IO (Std.HashMap String α) :=
  store.load decode (store.readFile dataDir) locators

end VersoBlueprint
