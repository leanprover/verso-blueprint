/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintRuntime.CodeGroup
public import VersoBlueprintRuntime.InlinePreview
public import VersoBlueprintVir.PageUi.Dom
meta import Vir.Compiler.Interface.JsonSafeDecoder

public section

namespace VersoBlueprint.Vir.Manifest

open Lean.Vir
open scoped Lean.Vir.Js
open VersoBlueprint.Vir.PageUi
open Informal.HoverRender (InlinePreviewTarget)
open Informal.PreviewManifest (EntryKind)

deriving instance Lean.Vir.Js.FromJsonSafe for EntryKind

def readEntryKind? (entry : Js.Any) : RuntimeM (Option EntryKind) := do
  let some raw ← jsFieldOpt entry "targetKind" | return none
  return (← Js.decode? (α := EntryKind) raw).toOption

/-- Search the generated arrays in place. Compare Lean strings as at generation:
JavaScript's UTF-16 order differs for supplementary characters. -/
def entry? (rows : Js.Array Js.Any) (key : String) : RuntimeM (Option Js.Any) := do
  let mut lo := 0
  let mut hi := (← rows.length).toUInt64.toNat
  for _ in [:hi] do
    if lo ≥ hi then break
    let mid := (lo + hi) / 2
    let row ← rows.get mid.toFloat
    match compare (← jsStringField row "key") key with
    | .eq => return some row
    | .lt => lo := mid + 1
    | .gt => hi := mid
  return none

def fragment? (rows : Js.Array Js.Any) (key : String) : RuntimeM (Option String) := do
  let some row ← entry? rows key | return none
  let html ← jsStringField row "html"
  return if Informal.BrowserString.isBlank html then none else some html

/-- The selected entry owns both the preview body and its navigation target.
Visible captions need not be unique. -/
def entryTarget (key : String) (entry : Js.Any) : RuntimeM InlinePreviewTarget := do
  let title := Informal.BrowserString.trim (← jsStringField entry "title")
  let label ← jsStringField? entry "authoredLabel"
  return { InlinePreviewTarget.manifestBacked key title with
    headerLabel? := label
    headerHref? := ← jsStringField? entry "href" }

end VersoBlueprint.Vir.Manifest
