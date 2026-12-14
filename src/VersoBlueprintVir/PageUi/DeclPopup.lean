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
VIR `Js.FromJsonSafe` (eliminating client-side recomputation of status badges,
provenance origins, and render errors) and loads all referenced snippet chunks
concurrently via `Js.Promise.all`.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open scoped Lean.Vir.Js
open Lean.Vir.Browser
open VersoBlueprint.DeclSnippet

run_elab do
  Vir.Interface.JsonSafeDecoder.generate
    `VersoBlueprint.Vir.PageUi.decodeDeclPopupItem
    (Lean.mkConst ``VersoBlueprint.DeclSnippet.DeclPopupItem)

private def decodeDeclPopupItems? (manifestEntry : Js.Any) : DomM (Option (Array DeclPopupItem)) := do
  let some raw ← jsFieldOpt manifestEntry "declPopupItems" | return none
  let rawItems ← jsArrayItems raw
  if rawItems.isEmpty then return none
  let mut items : Array DeclPopupItem := Array.mkEmpty rawItems.size
  for rawItem in rawItems do
    match ← decodeDeclPopupItem rawItem with
    | .ok item => items := items.push item
    | .error _ => return none
  return some items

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

private def loadChunksConcurrently
    (loadChunk : Js.Function2 Js.Any Js.Any (Js.Promise Js.Any))
    (isCurrent : DomM Bool)
    (items : Array DeclPopupItem)
    (onDone : Option (Array VersoBlueprint.Vir.DeclSnippet.DeclListSpec) → DomM Unit) : DomM Unit := do
  -- Launch one promise per snippet row concurrently via `Js.Promise.all`
  -- (`declSnippetCache` deduplicates concurrent requests to the same chunk).
  let mut snippetIndices : Array Nat := #[]
  let mut promises : Array (Js.Promise Js.Any) := #[]
  for h : idx in [:items.size] do
    if let .snippet loc _ _ := items[idx] then
      let locObj ← locatorToJsObject loc
      promises := promises.push (← loadChunk.call (toAny locObj) (toAny (← js%{})))
      snippetIndices := snippetIndices.push idx
  if promises.isEmpty then
    let specs : Array VersoBlueprint.Vir.DeclSnippet.DeclListSpec := items.filterMap fun
      | .missing written => some (.missing written)
      | .renderError written msg href? => some (.renderError written msg href?)
      | .snippet .. => none
    onDone (if specs.isEmpty then none else some specs)
    return ()
  let allProm ← Js.Promise.all (← Js.Array.ofArray promises)
  let onOk ← domFn1Void fun resultsJs => do
    if !(← isCurrent) then return ()
    let results ← Js.Array.toLeanArray resultsJs
    if results.size != snippetIndices.size then
      onDone none
      return ()
    let mut specs : Array VersoBlueprint.Vir.DeclSnippet.DeclListSpec := Array.mkEmpty items.size
    let mut chunkPos : Nat := 0
    for h : idx in [:items.size] do
      match items[idx] with
      | .missing written =>
        specs := specs.push (.missing written)
      | .renderError written msg href? =>
        specs := specs.push (.renderError written msg href?)
      | .snippet loc badge? origin? =>
        if hPos : chunkPos < results.size then
          let chunkRes := results[chunkPos]
          chunkPos := chunkPos + 1
          if ← jsBoolField chunkRes "ok" then
            if let some handle ← jsFieldOpt chunkRes "value" then
              specs := specs.push (.rendered handle loc.recordKey badge? origin?)
            else
              onDone none
              return ()
          else
            onDone none
            return ()
        else
          onDone none
          return ()
    onDone (some specs)
  let onErr ← domFn1Void fun _ => do
    if ← isCurrent then onDone none
  discard <| Js.Promise.thenVoidWithRejection allProm onOk onErr

/-- Resolve a manifest preview key into a `VersoCast` React declaration-list node
using pre-resolved `declPopupItems` and concurrent chunk loading. Invokes
`onFallback` for non-declaration entries (prose/literate blocks) or on failure. -/
def tryResolveDeclReactPopup
    (bridge : HostBridge)
    (castStateRef : RuntimeRef (Option VersoBlueprint.Vir.DeclSnippet.CastRenderState))
    (lookupKey : String)
    (isCurrent : DomM Bool)
    (onReact : Lean.Vir.React.Node → DomM Unit)
    (onFallback : DomM Unit)
    (panelKey : String := "main") : DomM Unit := do
  match bridge.loadManifestEntry?, bridge.loadDeclSnippetChunk? with
  | some loadManifest, some loadChunk =>
    let entryProm ← loadManifest.call (← jsStr lookupKey) (toAny (← js%{}))
    let onEntryOk ← domFn1Void fun entry => do
      if !(← isCurrent) then return ()
      if !(← jsIsPresent entry) then
        onFallback
        return ()
      match ← decodeDeclPopupItems? entry with
      | none => onFallback
      | some items =>
        loadChunksConcurrently loadChunk isCurrent items fun specs? => do
          if !(← isCurrent) then return ()
          match specs? with
          | some specs =>
            let mathFn ← resolveMathComponent bridge
            if let some node ← Lean.Vir.React.ReactM.run
                (VersoBlueprint.Vir.DeclSnippet.renderDeclListFromSpecs?
                  castStateRef specs mathFn panelKey) then
              onReact node
              return ()
            onFallback
          | none => onFallback
    let onEntryErr ← domFn1Void fun _ => do
      if ← isCurrent then onFallback
    discard <| Js.Promise.thenVoidWithRejection entryProm onEntryOk onEntryErr
  | _, _ => onFallback

end VersoBlueprint.Vir.PageUi
