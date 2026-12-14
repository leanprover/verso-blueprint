/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.PageUi.Dom
public import VersoBlueprintVir.DeclSnippet
meta import Vir.Compiler.Interface.JsonSafeDecoder

public section

/-!
Typed manifest-to-snippet resolver for Blueprint declaration popups.

Decodes pre-resolved `DeclPopupItem` rows emitted by `PreviewManifest` using
VIR `json-safe-v1` (eliminating client-side recomputation of status badges,
provenance origins, and render errors) and loads all referenced snippet chunks
concurrently via `Js.Promise.all`.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open scoped Lean.Vir.Js
open Lean.Vir.Browser
open VersoBlueprint.DeclSnippet
open VersoBlueprint.Vir.DeclSnippet

-- Generate the decoder for the closed manifest type, never the loaded rows.
run_elab do
  Vir.Interface.JsonSafeDecoder.generateInstance
    `VersoBlueprint.Vir.PageUi.decodePopupRows
    (Lean.mkApp (Lean.mkConst ``Array [.zero]) (Lean.mkConst ``DeclPopupItem))

private def decodeDeclPopupItems? (manifestEntry : Js.Any) : DomM (Option (Array DeclPopupItem)) := do
  let some raw ← jsFieldOpt manifestEntry "declPopupItems" | return none
  match ← decodePopupRows raw with
  | .ok items => return if items.isEmpty then none else some items
  | .error _ => return none

private def locatorToJsObject (loc : DeclSnippetLocator) : DomM Js.Object :=
  js%{
    "chunkName" := (← jsStr loc.chunkName),
    "revision" := (← jsStr loc.revision),
    "recordKey" := (← jsStr loc.recordKey)
  }

private def resolveMathComponent (bridge : HostBridge) : DomM Js.Any := do
  match bridge.resolveMathComponent? with
  | some fn => fn.call (← jsNull)
  | none => jsNull

/-- Promise.all preserves request order. Only snippet rows consume a result.
Fail the whole preview on a failed or mismatched load so the HTML fallback
can show the complete list. -/
private def loadedRows? (items : Array DeclPopupItem) (results : Array Js.Any) :
    DomM (Option (Array LoadedDeclRow)) := do
  let mut rows : Array LoadedDeclRow := Array.mkEmpty items.size
  let mut next := 0
  for item in items do
    match item with
    | .missing written => rows := rows.push (.missing written)
    | .renderError written msg href => rows := rows.push (.renderError written msg href)
    | .snippet loc badge origin =>
      let some result := results[next]? | return none
      unless ← jsBoolField result "ok" do return none
      let some handle ← jsFieldOpt result "value" | return none
      let chunk ← fromChunkHandle handle
      let some snippet := findRecord? chunk loc.recordKey | return none
      rows := rows.push (.snippet (chunk.exports, snippet) badge origin)
      next := next + 1
  return if next == results.size then some rows else none

private def loadChunksConcurrently
    (loadChunk : Js.Function2 Js.Any Js.Any (Js.Promise Js.Any))
    (isCurrent : DomM Bool)
    (items : Array DeclPopupItem)
    (onDone : Option (Array LoadedDeclRow) → DomM Unit) : DomM Unit := do
  -- The host cache shares concurrent requests for the same chunk.
  let mut promises : Array (Js.Promise Js.Any) := #[]
  for item in items do
    if let .snippet loc _ _ := item then
      let locObj ← locatorToJsObject loc
      promises := promises.push (← loadChunk.call (toAny locObj) (toAny (← js%{})))
  if promises.isEmpty then
    return ← onDone (← loadedRows? items #[])
  let allProm ← Js.Promise.all (← Js.Array.ofArray promises)
  discard <| DomM.onSettled allProm
    (onFulfilled := fun results => do
      if ← isCurrent then onDone (← loadedRows? items (← Js.Array.toLeanArray results)))
    (onRejected := fun _ => do
      if ← isCurrent then onDone none)

/-- Resolve a manifest preview key into a `VersoCast` React declaration-list node
using pre-resolved `declPopupItems` and concurrent chunk loading. Invokes
`onFallback` for non-declaration entries (prose/literate blocks) or on failure. -/
def tryResolveDeclReactPopup
    (bridge : HostBridge)
    (castStateRef : RuntimeRef (Option CastRenderState))
    (lookupKey : String)
    (isCurrent : DomM Bool)
    (onReact : Lean.Vir.React.Node → DomM Unit)
    (onFallback : DomM Unit)
    (panelKey : String := "main") : DomM Unit := do
  match bridge.loadManifestEntry?, bridge.loadDeclSnippetChunk? with
  | some loadManifest, some loadChunk =>
    let entryProm ← loadManifest.call (← jsStr lookupKey) (toAny (← js%{}))
    discard <| DomM.onSettled entryProm
      (onFulfilled := fun entry => do
        if !(← isCurrent) then return ()
        if !(← jsIsPresent entry) then
          onFallback
          return ()
        match ← decodeDeclPopupItems? entry with
        | none => onFallback
        | some items =>
          loadChunksConcurrently loadChunk isCurrent items fun rows? => do
            if !(← isCurrent) then return ()
            match rows? with
            | some rows =>
              let mathFn ← resolveMathComponent bridge
              let node ← Lean.Vir.React.ReactM.run (renderDeclList castStateRef rows mathFn panelKey)
              onReact node
            | none => onFallback)
      (onRejected := fun _ => do
        if ← isCurrent then onFallback)
  | _, _ => onFallback

end VersoBlueprint.Vir.PageUi
