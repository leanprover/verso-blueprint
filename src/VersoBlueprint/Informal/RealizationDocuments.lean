/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Translations
import VersoBlueprintRuntime.Chunk

/-! Public document selections for realizations. The admitted registry owns
identity and order. Only identical UTF-8 content is shared. -/

namespace Informal.RealizationDocuments

open Lean Realizations

/-- A path-free reference to one selection. Its identity is independent of its
current bytes. `digest` is absent only when no selector needs the text: every
realization selecting it renders it itself (`rendersOwnContent`). An absent digest
does not identify a node's own block. -/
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

/-- Local to capture. Document keys never cross the public boundary. -/
structure Capture where
  selections : Std.HashMap DocumentKey Selection := {}
  payloads : Array Payload := #[]

/-- The file name in a document path, before any `#` selection suffix. -/
private def documentName (path : String) : String :=
  let file := (path.splitOn "#").headD path
  ((file.replace "\\" "/").splitOn "/").getLastD file

/-- Content the page renders itself, so its text is not copied: Lean code, and the
Verso prose of the node's own block (`Realizations.isOwnBlockProse`). An authored
alternative, or another project's prose, has no block, so its text is copied. -/
private def rendersOwnContent (registry : Translations.Registry) (model : Realization)
    (doc : Document) (key : DocumentKey) : Bool :=
  key.context.system == some `lean ||
    doc.format == `verso && isOwnBlockProse (registry.isGeneratedRealization model.key) model.key
      (model.key.origin == model.context.project)

/-- Intern by exact text before hashing. Repeated references preserve their
own selection and position, even when their filenames and content agree. A
document that one realization renders itself and another selects as an
alternative keeps its text. -/
def capture (registry : Translations.Registry) : Capture := Id.run do
  let mut selections : Std.HashMap DocumentKey Selection := {}
  let mut payloads := #[]
  let mut byText : Std.HashMap String String := {}
  for model in registry.realizations do
    for key in model.documents do
      if selections[key]?.any (·.digest.isSome) then continue
      -- Admission guarantees the existence and context of every selection.
      let doc := (registry.document? key).get!
      let mut digest := none
      unless rendersOwnContent registry model doc key do
        if let some found := byText[doc.text]? then
          digest := some found
        else
          let hash := SHA256.text doc.text
          byText := byText.insert doc.text hash
          payloads := payloads.push (Payload.mk hash doc.text)
          digest := some hash
      if selections.contains key && digest.isNone then continue
      let selection := SHA256.text (Validation.BindingEncoding.documentKey key).compress
      selections := selections.insert key { selection, name := documentName key.path, format := doc.format, digest }
  return { selections, payloads }

/-- Check at the file boundary that `locators` locate each digest the selections use
(`used`) exactly once, and nothing else. The store's writer checks each text against
its digest (`RealizationDocuments.pack`). -/
def validate (locators : Array VersoBlueprint.ChunkLocator) (used : Std.HashSet String) :
    Except String Unit := do
  let mut missing := used
  for loc in locators do
    unless missing.contains loc.recordKey do
      throw s!"duplicate or unreferenced realization document: {loc.recordKey}"
    missing := missing.erase loc.recordKey
  if let some digest := missing.toArray[0]? then
    throw s!"missing realization document: {digest}"

end Informal.RealizationDocuments
