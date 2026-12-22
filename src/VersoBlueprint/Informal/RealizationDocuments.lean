/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Translations

public section

/-! Public document selections for realizations. The admitted registry owns
identity and order. Only identical UTF-8 content is shared. -/

namespace Informal.RealizationDocuments

open Lean Realizations

/-- The same opaque selection reference at registration and in the site catalog. -/
def selectionId (key : DocumentKey) : String :=
  SHA256.text (Validation.BindingEncoding.documentKey key).compress

/-- A path-free reference to one selection. Its identity is independent of its
current bytes. Lean and Verso already render their content separately. -/
structure Selection where
  selection : String
  name : String
  format : Name
  digest : Option String
  deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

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
      unless key.context.system == some `lean || doc.format == `verso do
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

/-- A copied site contains everything needed to resolve selections offline. -/
abbrev Index := Std.HashMap String String

def index (payloads : Array Payload) : Index :=
  payloads.foldl (fun out p => out.insert p.digest p.text) {}

/-- Resolve all referenced bytes once at the file boundary. Distinguish a missing
body from captured empty text and separately rendered source. -/
def validate (payloads : Array Payload) (used : Std.HashSet String) : Except String Unit := do
  let mut missing := used
  for body in payloads do
    unless SHA256.text body.text == body.digest do
      throw s!"realization document digest mismatch: {body.digest}"
    unless missing.contains body.digest do
      throw s!"duplicate or unreferenced realization document: {body.digest}"
    missing := missing.erase body.digest
  if let some digest := missing.toArray[0]? then
    throw s!"missing realization document: {digest}"

end Informal.RealizationDocuments
