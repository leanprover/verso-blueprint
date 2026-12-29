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

/-- Compiled references and manifest labels both use the canonical `Name`
spelling. Index only the defaults selected by the generator. Define own data
properties so labels such as `__proto__` work like every other name. -/
private def indexDefaults (rows : Js.Array Js.Any) : RuntimeM Js.Object := do
  let index ← Js.Object.empty
  let labelKey ← jsStr "label"
  for entry in ← rows.toLeanArray do
    unless ← jsBoolField entry "defaultPreview" do continue
    let some label ← Js.cast? (target := Js.String) (← Js.Object.get entry labelKey) | continue
    (Js.Object.Key.ofJs label).set index entry
  return index

/-- Only declaration docstrings arrive before the site has selected its
defaults. Resolve those labels when Cast renders them, sharing the index
across portals. Direct-key previews never build it. -/
def docstringTargets (bridge : HostBridge) :
    Browser.DomM (String → RuntimeM (Option InlinePreviewTarget)) := do
  let cache ← RuntimeRef.new (none : Option Js.Object)
  bridge.scope.addDisposer (cache.set none)
  return fun label => do
    let index ← match ← cache.get with
      | some index => pure index
      | none => do
        let index ← indexDefaults (← bridge.manifestEntries.call)
        cache.set (some index)
        pure index
    let name ← jsStr label
    unless ← Js.Object.hasOwn index name do return none
    let entry ← Js.Object.get index name
    let title ← jsStringField entry "title"
    let display ← jsStringField entry "authoredLabel"
    let key ← jsStringField entry "key"
    return some { InlinePreviewTarget.manifestBacked key (if title.isEmpty then display else title) with
      headerLabel? := some display
      headerHref? := ← jsStringField? entry "href" }

end VersoBlueprint.Vir.Manifest
