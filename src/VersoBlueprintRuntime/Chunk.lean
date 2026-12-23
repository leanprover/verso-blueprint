/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

/-! Locators for the content-hashed data chunks that the native generator writes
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

/-- A chunk store: the `-verso-data/` directory the generator writes and the VIR export
that decodes its chunks. The browser runtime receives both from Lean with each request,
so the pairing that decides a chunk's type is written once, here. -/
structure ChunkStore where
  directory : String
  decoder : String
  /-- Leading part of every chunk filename in this store. -/
  chunkPrefix : String
deriving Repr, DecidableEq, Inhabited

/-- Declaration snippet chunks for typed declaration popups. -/
def declSnippetStore : ChunkStore :=
  { directory := "snippets", decoder := "VersoBlueprint.DeclSnippet.decodeChunk", chunkPrefix := "decls" }

/-- Typed prose and inline Lean chunks for site popups. -/
def previewBodyStore : ChunkStore :=
  { directory := "bodies", decoder := "VersoBlueprint.PreviewBody.decodeChunk", chunkPrefix := "bodies" }

/-- Realization document text, keyed by its SHA-256 digest, for alternative realizations
that the page does not render itself. -/
def realizationDocumentStore : ChunkStore :=
  { directory := "documents", decoder := "VersoBlueprint.RealizationDocuments.decodeChunk",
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

end VersoBlueprint
