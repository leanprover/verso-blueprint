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
deriving Repr, DecidableEq, Inhabited

/-- Declaration snippet chunks for typed declaration popups. -/
def declSnippetStore : ChunkStore :=
  { directory := "snippets", decoder := "VersoBlueprint.DeclSnippet.decodeChunk" }

/-- Typed prose body chunks for site prose popups. -/
def previewBodyStore : ChunkStore :=
  { directory := "bodies", decoder := "VersoBlueprint.PreviewBody.decodeChunk" }

end VersoBlueprint
