/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintRuntime.ManifestPolicy
public import VersoBlueprintVir.PageUi.Dom
meta import Vir.Compiler.Interface.JsonSafeDecoder

public section

namespace VersoBlueprint.Vir.Manifest

open Lean.Vir
open scoped Lean.Vir.Js
open VersoBlueprint.Vir.PageUi
open VersoBlueprint.Runtime.ManifestPolicy
open Informal.PreviewManifest (EntryKind)

deriving instance Lean.Vir.Js.FromJsonSafe for EntryKind

def readEntryKind? (entry : Js.Any) : RuntimeM (Option EntryKind) := do
  let some raw ← jsFieldOpt entry "targetKind" | return none
  return (← Js.decode? (α := EntryKind) raw).toOption

private def readEntryMeta? (obj : Js.Any) :
    RuntimeM (Option EntryMeta) := do
  if !(← jsIsPresent obj) then return none
  EntryMeta.read? (jsStringField? obj)
    (jsBoolField obj) (readEntryKind? obj)

/-- Look directly into the host's keyed store. The host retains the complete
entry, including source documents and rendered bodies. -/
def readByKey? (get : Js.Function1 Js.String Js.Any) (key : String) : RuntimeM (Option EntryMeta) := do
  readEntryMeta? (← get.call (← jsStr key))

/-- Own properties only. Even `__proto__` and `constructor` are valid labels. -/
private def bucket? (index : Js.Any) (key : Js.String) :
    RuntimeM (Option (Js.Array Js.Any)) := do
  unless ← Js.Object.hasOwn index key do return none
  jsAsArray? (← Js.Object.get index key)

private def addCandidate (index : Js.Object) (key : Js.String) (entry : Js.Any) :
    RuntimeM Js.Object := do
  let bucket ← match ← bucket? (toAny index) key with
    | some bucket => pure bucket
    | none => do
      let bucket ← Js.Array.empty (α := Js.Any)
      (Js.Object.Key.ofJs key).set index bucket
      pure bucket
  let _ ← bucket.push entry
  return index

/-- Replace the original array with the completed index on first fallback.
Each file retains its own native references, with no program-bound handles. -/
def readCandidates (file : Js.Object) (label : String) :
    RuntimeM (Array EntryMeta) := do
  let raw ← jsField file "labelIndex"
  let index ← match ← jsAsArray? raw with
    | none => pure raw
    | some entries => do
      -- Keep label strings in the host, including the field names used on each row.
      let empty ← jsStr ""
      let labelKey ← jsStr "label"
      let aliasKey ← jsStr "authoredLabel"
      let read (entry : Js.Any) (key : Js.String) : RuntimeM Js.String := do
        return (← Js.cast? (target := Js.String) (← Js.Object.get entry key)).getD empty
      let index ← indexLabelsM (← entries.toLeanArray) (← Js.Object.empty) empty Js.String.equal
        (fun e => do return (← read e labelKey, ← read e aliasKey)) addCandidate
      jsSet file "labelIndex" index
      pure (toAny index)
  let some bucket ← bucket? index (← jsStr label) | return #[]
  (← bucket.toLeanArray).filterMapM readEntryMeta?

end VersoBlueprint.Vir.Manifest
