/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

/-! Init-only realization document chunks shared by the native generator and the
browser (`VersoBlueprint.realizationDocumentStore`). -/

public section
namespace VersoBlueprint.RealizationDocuments

/-- One store chunk: document texts keyed by their SHA-256 digest, sorted and unique. -/
structure TextChunk where
  records : Array (String × String) := #[]
deriving Repr, Inhabited, BEq

/-- The text stored under `digest`. -/
def TextChunk.find? (chunk : TextChunk) (digest : String) : Option String :=
  (chunk.records.find? (·.1 == digest)).map (·.2)

end VersoBlueprint.RealizationDocuments
