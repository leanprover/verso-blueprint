/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

/-! Locators and cache policy for the content-hashed data chunks that the native generator writes
under `-verso-data/` and the browser VIR runtime loads on demand. `Init`-only, like
the other `VersoBlueprintRuntime` types. -/

public section
namespace VersoBlueprint

/-- Manifest locator pointing one record to its revisioned data chunk. -/
structure ChunkLocator where
  /-- Content-hashed chunk filename inside its store directory under `-verso-data/`. -/
  chunkName : String
  /-- Content revision hash (FNV-1a 64-bit hex) of the encoded chunk JSON. -/
  revision : String
  /-- Record key inside the chunk's `records` array. -/
  recordKey : String
deriving Repr, DecidableEq, Inhabited, BEq

/-- The directory and filename convention for one family of generated chunks. -/
structure ChunkStore where
  directory : String
  /-- Leading part of every chunk filename in this store. -/
  chunkPrefix : String
deriving Repr, DecidableEq, Inhabited

/-- Declaration snippet chunks for typed declaration popups. -/
def declSnippetStore : ChunkStore :=
  { directory := "snippets", chunkPrefix := "decls" }

/-- Typed prose and inline Lean chunks for site popups. -/
def previewBodyStore : ChunkStore :=
  { directory := "bodies", chunkPrefix := "bodies" }

/-- Realization document text, keyed by its SHA-256 digest, for alternative realizations
that the page does not render itself. -/
def realizationDocumentStore : ChunkStore :=
  { directory := "documents",
    chunkPrefix := "documents" }

/-- Every chunk store a site may have, for code that handles them all alike. -/
def chunkStores : Array ChunkStore := #[declSnippetStore, previewBodyStore, realizationDocumentStore]

/-- Lowercase hexadecimal, as content revisions and content ids are written. -/
def isLowerHex (text : String) : Bool :=
  !text.isEmpty && text.all fun c => c.isDigit || ('a' ≤ c && c ≤ 'f')

/-- The filename of a store's chunk at `index` with content `revision`. -/
def ChunkStore.chunkName (store : ChunkStore) (index : Nat) (revision : String) : String :=
  s!"{store.chunkPrefix}-{index}-{revision}.json"

/-- Whether `digits` is written without leading zeros, as `Nat.toDigits` writes a number. -/
private def isUnpadded (digits : String) : Bool :=
  digits == "0" || !digits.startsWith "0"

/-- Whether `name` is a name `chunkName` writes: an unpadded decimal index and an
unpadded 64-bit hexadecimal revision, as the generators produce them. -/
def ChunkStore.isChunkName (store : ChunkStore) (name : String) : Bool :=
  match name.splitOn "-" with
  | [chunkPrefix, index, last] =>
    match last.splitOn "." with
    | [revision, "json"] =>
      chunkPrefix == store.chunkPrefix &&
        !index.isEmpty && index.all Char.isDigit && isUnpadded index &&
        isLowerHex revision && revision.length ≤ 16 && isUnpadded revision
    | _ => false
  | _ => false

/-- Decoded chunks in order of most recent use, keyed by filename within one
store. Pending requests have their own lifetime and do not occupy a slot. -/
structure RecentChunks (α : Type) where
  private mk ::
  private entries : List (String × α)

def RecentChunks.empty : RecentChunks α := ⟨[]⟩

def RecentChunks.insert (recent : RecentChunks α) (key : String) (value : α) : RecentChunks α :=
  ⟨((key, value) :: recent.entries.filter (·.1 != key)).take 8⟩

/-- A hit refreshes the chunk even when the caller needs a different record. -/
def RecentChunks.getAndPromote (recent : RecentChunks α) (key : String) :
    Option α × RecentChunks α :=
  match recent.entries.lookup key with
  | none => (none, recent)
  | some value => (some value, recent.insert key value)

end VersoBlueprint
