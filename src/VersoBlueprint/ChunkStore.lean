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

/-- A chunk named by its encoded contents. Declarations retain the structured
chunk for native rendering. Stores that only need the JSON keep that instead. -/
structure NamedChunk (α : Type) where
  chunkName : String
  revision : String
  chunk : α
deriving Repr, Inhabited, BEq, Lean.ToJson, Lean.FromJson

abbrev PackedChunk := NamedChunk String

def PackedChunk.json (c : PackedChunk) : String := c.chunk

/-- Name the exact bytes that the site will publish, including any resolved links. -/
def ChunkStore.named {α : Type} (store : ChunkStore) (index : Nat) (encode : α → String)
    (chunk : α) : NamedChunk α :=
  let revision := contentRevisionHex (encode chunk)
  { chunkName := store.chunkName index revision, revision, chunk }

/-- Pack keyed records once, in wire-key order. Store-specific preparation can fail
(e.g. when merging highlighted declaration signatures). Keep the original keys
for the caller, including structured Lean names. Batches continue the numbering
of `previous` without sharing a chunk with it. -/
def ChunkStore.packM {m : Type → Type} [Monad m] {κ α β : Type} (store : ChunkStore)
    (key : κ → String) (prepare : Array (κ × α) → m β) (encode : β → String)
    (records : Array (κ × α)) (perChunk : Nat := 32) (previous : Array (NamedChunk β) := #[]) :
    m (Array (NamedChunk β) × Array (κ × ChunkLocator)) := do
  let sorted := records.qsort (fun a b => key a.1 < key b.1)
  let limit := max 1 perChunk
  let mut chunks := previous
  let mut locators := Array.mkEmpty records.size
  let mut start := 0
  while start < sorted.size do
    let batch := sorted.extract start (start + limit)
    let emitted := store.named chunks.size encode (← prepare batch)
    chunks := chunks.push emitted
    for (name, _) in batch do
      locators := locators.push (name, {
        chunkName := emitted.chunkName, revision := emitted.revision, recordKey := key name })
    start := start + limit
  return (chunks, locators)

/-- Pack records that are only needed as encoded JSON after generation. -/
def ChunkStore.pack {α : Type} (store : ChunkStore) (encode : Array (String × α) → String)
    (records : Array (String × α)) (perChunk : Nat := 32) (previous : Array PackedChunk := #[]) :
    Array PackedChunk × Std.HashMap String ChunkLocator :=
  let (chunks, locators) := store.packM (m := Id) id encode id records perChunk previous
  (chunks, Std.HashMap.ofArray locators)

/-- Write one store into a fresh generated data directory. Encode structured
chunks only as they are written. -/
def ChunkStore.write {α : Type} (store : ChunkStore) (dataDir : System.FilePath)
    (encode : α → String) (chunks : Array (NamedChunk α)) : IO Unit := do
  if chunks.isEmpty then return ()
  let directory := dataDir / store.directory
  IO.FS.createDirAll directory
  for c in chunks do
    IO.FS.writeFile (directory / c.chunkName) (encode c.chunk)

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
