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

/-- The `-verso-data/` directory of declaration snippet chunks. The generator writes
it and the browser runtime names it when loading a chunk. -/
def declSnippetStore : String := "snippets"

/-- The `-verso-data/` directory of typed preview body chunks. -/
def previewBodyStore : String := "bodies"

end VersoBlueprint
