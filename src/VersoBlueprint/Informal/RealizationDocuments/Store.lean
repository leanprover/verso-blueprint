/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import Vir.Compiler.Interface.JsonSafeWriter
import Vir.Compiler.Interface.JsonSafeReader
import VersoBlueprint.ChunkStore
import VersoBlueprint.Informal.RealizationDocuments
import VersoBlueprintRuntime.RealizationDocument

/-! The site's realization document texts in `realizationDocumentStore`, one record
per digest. The manifest keeps only their locators; pages and native readers load the
text from the store. -/

namespace Informal.RealizationDocuments

open VersoBlueprint (ChunkLocator PackedChunk realizationDocumentStore)
open VersoBlueprint.RealizationDocuments (TextChunk)

run_elab do
  let chunk := Lean.mkConst ``TextChunk
  Vir.Interface.JsonSafeWriter.generate `Informal.RealizationDocuments.encodeChunk chunk
  Vir.Interface.JsonSafeReader.generate `Informal.RealizationDocuments.readChunk chunk

/-- Pack the texts into `realizationDocumentStore`, with their locators in digest order.
Each text is checked against its digest here, since readers trust the store's keys. -/
def pack (payloads : Array Payload) : Except String (Array PackedChunk × Array ChunkLocator) := do
  for payload in payloads do
    unless SHA256.text payload.text == payload.digest do
      throw s!"realization document digest mismatch: {payload.digest}"
  let (chunks, locators) := realizationDocumentStore.pack (fun records => encodeChunk { records })
    (payloads.map fun payload => (payload.digest, payload.text))
  return (chunks, locators.toArray.map (·.2) |>.qsort (·.recordKey < ·.recordKey))

/-- Document texts by digest, from the chunk files of a generated data directory. -/
def readTexts (dataDir : System.FilePath) (locators : Array ChunkLocator) :
    IO (Std.HashMap String String) :=
  realizationDocumentStore.read (fun json => (readChunk json).map (·.records)) dataDir locators

end Informal.RealizationDocuments
