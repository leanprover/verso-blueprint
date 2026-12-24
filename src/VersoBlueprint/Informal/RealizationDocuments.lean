/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Translations
public import VersoBlueprintRuntime.Chunk

public section

/-! Public document selections for realizations. The admitted registry owns
identity and order. Only identical UTF-8 content is shared. -/

namespace Informal.RealizationDocuments

open Lean Realizations

/-- The same opaque selection reference at registration and in the site catalog. -/
def selectionId (key : DocumentKey) : String :=
  SHA256.text (Validation.BindingEncoding.documentKey key).compress

/-- A path-free reference to one selection. `selection` identifies its document key, which
for a source fragment can include a digest of the text. `digest` is absent exactly for Lean code, which renders separately
(`rendersSeparately`); every other selection carries its text. -/
structure Selection where
  selection : String
  name : String
  format : Name
  digest : Option String
  deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- A selected text, from capture to the site's `realizationDocumentStore`. -/
structure Payload where
  digest : String
  text : String
  deriving Inhabited, Repr, BEq, ToJson, FromJson

/-- Where the site's store has one text, and its size, so that listing documents opens no
chunk. `recordKey` is the text's digest. -/
structure DirectoryEntry extends VersoBlueprint.ChunkLocator where
  /-- UTF-8 bytes of the text, counted when it is packed. -/
  byteCount : Nat
  deriving Inhabited, Repr, BEq, ToJson, FromJson

/-- Local to capture. Document keys never cross the public boundary. -/
structure Capture where
  selections : Std.HashMap DocumentKey Selection := {}
  payloads : Array Payload := #[]

/-- The file name in a document path, before any `#` selection suffix. -/
private def documentName (path : String) : String :=
  let file := (path.splitOn "#").headD path
  ((file.replace "\\" "/").splitOn "/").getLastD file

/-- Lean code renders from its declarations, so its text is not copied. Every
other document keeps its text, including the Verso prose of a node's own block:
which body a site actually shows is not known here, so the site's emission cannot
yet drop it (ROADMAP: realization document payload). The rule reads the document
key alone, so no realization selecting a document can withhold its text from
another. -/
private def rendersSeparately (key : DocumentKey) : Bool :=
  key.context.system == some `lean

/-- Intern by exact text before hashing. Repeated references preserve their
own selection and position, even when their filenames and content agree. -/
def capture (registry : Translations.Registry) : Capture := Id.run do
  let mut selections : Std.HashMap DocumentKey Selection := {}
  let mut payloads := #[]
  let mut byText : Std.HashMap String String := {}
  for model in registry.realizations do
    for key in model.documents do
      if selections.contains key then continue
      -- Admission guarantees the existence and context of every selection.
      let doc := (registry.document? key).get!
      let mut digest := none
      unless rendersSeparately key do
        if let some found := byText[doc.text]? then
          digest := some found
        else
          let hash := SHA256.text doc.text
          byText := byText.insert doc.text hash
          payloads := payloads.push (Payload.mk hash doc.text)
          digest := some hash
      let selection := selectionId key
      selections := selections.insert key { selection, name := documentName key.path, format := doc.format, digest }
  return { selections, payloads }

/-- Check at the file boundary that `directory` locates each digest the selections use
(`used`) exactly once, and nothing else. The store's writer checks each text against
its digest (`RealizationDocuments.pack`). -/
def validate (directory : Array DirectoryEntry) (used : Std.HashSet String) :
    Except String Unit := do
  let mut missing := used
  for loc in directory do
    unless missing.contains loc.recordKey do
      throw s!"duplicate or unreferenced realization document: {loc.recordKey}"
    missing := missing.erase loc.recordKey
  if let some digest := missing.toArray[0]? then
    throw s!"missing realization document: {digest}"

end Informal.RealizationDocuments
