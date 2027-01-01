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

/-- The selected entry owns both the preview body and its navigation target.
Visible captions need not be unique. -/
def entryTarget (key : String) (entry : Js.Any) : RuntimeM InlinePreviewTarget := do
  let title := Informal.BrowserString.trim (← jsStringField entry "title")
  let label ← jsStringField? entry "authoredLabel"
  return { InlinePreviewTarget.manifestBacked key title with
    headerLabel? := label
    headerHref? := ← jsStringField? entry "href" }

end VersoBlueprint.Vir.Manifest
