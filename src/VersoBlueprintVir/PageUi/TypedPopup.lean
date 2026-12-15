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
Typed popups: a manifest entry's declaration rows or typed prose body, rendered
by Cast from chunks decoded with VIR `json-safe-v1`.

Declaration rows arrive pre-resolved from `PreviewManifest` (status badges,
provenance origins and render errors are never recomputed here) and their
chunks load concurrently via `Js.Promise.all`. A prose body is one chunk record
whose references and citations the generator already resolved. Any other entry,
or any failed load, takes the HTML fallback.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open scoped Lean.Vir.Js
open Lean.Vir.Browser
open VersoBlueprint (ChunkLocator)
open VersoBlueprint.PreviewBody (BodyChunk)
open VersoBlueprint.DeclSnippet
open VersoBlueprint.Vir.DeclSnippet
open VersoBlueprint.Vir.Manual (CastRenderState fromChunkHandle)

-- Generate decoders for the closed manifest types, never the loaded chunks.
run_elab do
  Vir.Interface.JsonSafeDecoder.generateInstance
    `VersoBlueprint.Vir.PageUi.decodePopupRows
    (Lean.mkApp (Lean.mkConst ``Array [.zero]) (Lean.mkConst ``DeclPopupItem))

run_elab do
  Vir.Interface.JsonSafeDecoder.generateInstance
    `VersoBlueprint.Vir.PageUi.decodeChunkLocator (Lean.mkConst ``ChunkLocator)

private def decodeDeclPopupItems? (manifestEntry : Js.Any) : DomM (Option (Array DeclPopupItem)) := do
  let some raw ← jsFieldOpt manifestEntry "declPopupItems" | return none
  match ← decodePopupRows raw with
  | .ok items => return if items.isEmpty then none else some items
  | .error _ => return none

private def decodeTypedBody? (manifestEntry : Js.Any) : DomM (Option ChunkLocator) := do
  let some raw ← jsFieldOpt manifestEntry "typedBody" | return none
  return (← decodeChunkLocator raw).toOption

private def locatorToJsObject (loc : ChunkLocator) : DomM Js.Object :=
  js%{
    "chunkName" := (← jsStr loc.chunkName),
    "revision" := (← jsStr loc.revision),
    "recordKey" := (← jsStr loc.recordKey)
  }

/-- Request one chunk of `store` from the host's bounded cache. -/
private def requestChunk (loadChunk : Js.Function2 Js.String Js.Any (Js.Promise Js.Any))
    (store : String) (loc : ChunkLocator) : DomM (Js.Promise Js.Any) := do
  loadChunk.call (← jsStr store) (toAny (← locatorToJsObject loc))

/-- The decoded chunk handle of a successful load result. -/
private def loadedHandle? (result : Js.Any) : DomM (Option Js.Any) := do
  unless ← jsBoolField result "ok" do return none
  jsFieldOpt result "value"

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
      let some handle ← loadedHandle? result | return none
      let chunk : ManualDeclChunk ← fromChunkHandle handle
      let some snippet := findRecord? chunk loc.recordKey | return none
      rows := rows.push (.snippet (chunk.exports, snippet) badge origin)
      next := next + 1
  return if next == results.size then some rows else none

private def loadDeclRows
    (loadChunk : Js.Function2 Js.String Js.Any (Js.Promise Js.Any))
    (isCurrent : DomM Bool)
    (items : Array DeclPopupItem)
    (onDone : Option (Array LoadedDeclRow) → DomM Unit) : DomM Unit := do
  -- The host cache shares concurrent requests for the same chunk.
  let mut promises : Array (Js.Promise Js.Any) := #[]
  for item in items do
    if let .snippet loc _ _ := item then
      promises := promises.push (← requestChunk loadChunk VersoBlueprint.declSnippetStore loc)
  if promises.isEmpty then
    return ← onDone (← loadedRows? items #[])
  let allProm ← Js.Promise.all (← Js.Array.ofArray promises)
  discard <| DomM.onSettled allProm
    (onFulfilled := fun results => do
      if ← isCurrent then onDone (← loadedRows? items (← Js.Array.toLeanArray results)))
    (onRejected := fun _ => do
      if ← isCurrent then onDone none)

private def loadBody
    (loadChunk : Js.Function2 Js.String Js.Any (Js.Promise Js.Any))
    (isCurrent : DomM Bool)
    (loc : ChunkLocator)
    (onDone : Option (Array (Verso.Doc.Block Verso.Genre.Manual)) → DomM Unit) : DomM Unit := do
  let prom ← requestChunk loadChunk VersoBlueprint.previewBodyStore loc
  discard <| DomM.onSettled prom
    (onFulfilled := fun result => do
      if !(← isCurrent) then return ()
      let some handle ← loadedHandle? result | return ← onDone none
      let chunk : BodyChunk (Verso.Doc.Block Verso.Genre.Manual) ← fromChunkHandle handle
      onDone (chunk.find? loc.recordKey))
    (onRejected := fun _ => do
      if ← isCurrent then onDone none)

/-- Resolve a manifest preview key into a `VersoCast` React node: its declaration
list, else its typed prose body. Invokes `onFallback` for any other entry or on
failure. -/
def tryResolveReactPopup
    (bridge : HostBridge)
    (castStateRef : RuntimeRef (Option CastRenderState))
    (lookupKey : String)
    (isCurrent : DomM Bool)
    (onReact : Lean.Vir.React.Node → DomM Unit)
    (onFallback : DomM Unit)
    (panelKey : String := "main") : DomM Unit := do
  match bridge.loadManifestEntry?, bridge.loadChunk? with
  | some loadManifest, some loadChunk =>
    let render (node : Lean.Vir.React.ReactM Lean.Vir.React.Node) : DomM Unit := do
      if ← isCurrent then onReact (← Lean.Vir.React.ReactM.run node)
    let entryProm ← loadManifest.call (← jsStr lookupKey)
    discard <| DomM.onSettled entryProm
      (onFulfilled := fun entry => do
        if !(← isCurrent) then return ()
        if !(← jsIsPresent entry) then
          return ← onFallback
        if let some items ← decodeDeclPopupItems? entry then
          return ← loadDeclRows loadChunk isCurrent items fun
            | some rows => do render (renderDeclList castStateRef rows (← resolveMathComponent bridge) panelKey)
            | none => onFallback
        if let some loc ← decodeTypedBody? entry then
          return ← loadBody loadChunk isCurrent loc fun
            | some blocks => do
              let mathFn ← resolveMathComponent bridge
              render do (← CastRenderState.getOrCreate castStateRef mathFn).renderBlocks blocks
            | none => onFallback
        onFallback)
      (onRejected := fun _ => do
        if ← isCurrent then onFallback)
  | _, _ => onFallback

end VersoBlueprint.Vir.PageUi
