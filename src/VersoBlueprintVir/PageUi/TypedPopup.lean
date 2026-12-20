/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.PageUi.Dom
public import VersoBlueprintVir.PageUi.Surface
public import VersoBlueprintVir.DeclSnippet
meta import Vir.Compiler.Interface.JsonSafeDecoder

public section

/-!
Typed popups: a manifest entry's declaration rows or typed prose body, rendered
by Cast from chunks decoded with VIR `json-safe-v1`.

Declaration rows arrive pre-resolved from `PreviewManifest` (status badges,
provenance origins and render errors are never recomputed here) and their
chunks load concurrently via `Js.Promise.all`. A prose body is one chunk record
whose references and citations the generator already resolved. Neither typed
path falls back to the HTML cache. Any other entry takes its rendered fragment.
Loading failures show one diagnostic, whichever path failed.

Every preview surface makes this one choice: inline popups, relation panels,
template previews and the graph's node panel.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open scoped Lean.Vir.Js
open Lean.Vir.Browser
open VersoBlueprint (ChunkLocator)
open VersoBlueprint.PreviewBody (BodyChunk)
open VersoBlueprint.DeclSnippet
open VersoBlueprint.Vir.DeclSnippet
open VersoBlueprint.Vir.Manual (CastRenderState)

abbrev ManualBlock := Verso.Doc.Block Verso.Genre.Manual

-- Generate decoders for the closed manifest types, never the loaded chunks.
run_elab do
  Vir.Interface.JsonSafeDecoder.generateInstance
    `VersoBlueprint.Vir.PageUi.decodePopupRows
    (Lean.mkApp (Lean.mkConst ``Array [.zero]) (Lean.mkConst ``DeclPopupItem))

run_elab do
  Vir.Interface.JsonSafeDecoder.generateInstance
    `VersoBlueprint.Vir.PageUi.decodeChunkLocator (Lean.mkConst ``ChunkLocator)

/-- Decode `declPopupItems` when present on `manifestEntry`:
- `.ok none`: absent or empty (`[]`), so the entry uses `typedBody` or its rendered fragment;
- `.ok (some items)`: non-empty declaration rows rendered exclusively via Cast;
- `.error ()`: malformed rows, reported as unavailable without touching the HTML cache. -/
private def decodeDeclPopupItems? (manifestEntry : Js.Any) :
    DomM (Except Unit (Option (Array DeclPopupItem))) := do
  let some raw ← jsFieldOpt manifestEntry "declPopupItems" | return .ok none
  match ← decodePopupRows raw with
  | .ok items => return .ok (if items.isEmpty then none else some items)
  | .error _ => return .error ()

/-- A chunk locator from the manifest, or `none` when `raw` is not one, such as `null`. -/
def chunkLocator? (raw : Js.Any) : DomM (Option ChunkLocator) :=
  return (← decodeChunkLocator raw).toOption

private def decodeTypedBody? (manifestEntry : Js.Any) : DomM (Option ChunkLocator) := do
  let some raw ← jsFieldOpt manifestEntry "typedBody" | return none
  chunkLocator? raw

private def locatorToJsObject (loc : ChunkLocator) : DomM Js.Object :=
  js%{
    "chunkName" := (← jsStr loc.chunkName),
    "revision" := (← jsStr loc.revision),
    "recordKey" := (← jsStr loc.recordKey)
  }

/-- Request one chunk of `store` from the host's bounded cache, which decodes it with
the store's own decoder. -/
def requestChunk (loadChunk : Js.Function3 Js.String Js.String Js.Any (Js.Promise Js.Any))
    (store : VersoBlueprint.ChunkStore) (loc : ChunkLocator) : DomM (Js.Promise Js.Any) := do
  loadChunk.call (← jsStr store.directory) (← jsStr store.decoder) (toAny (← locatorToJsObject loc))

/-- A handle from `declSnippetStore`, whose decoder returns this type. -/
private def declChunkOfHandle (handle : @& Js.Any) : RuntimeM ManualDeclChunk :=
  LeanRef.fromJSL (JsHandleView.unsafeCast handle)

/-- A handle from `previewBodyStore`, whose decoder returns this type. -/
private def bodyChunkOfHandle (handle : @& Js.Any) : RuntimeM (BodyChunk ManualBlock) :=
  LeanRef.fromJSL (JsHandleView.unsafeCast handle)

/-- The decoded chunk handle of a successful load result. -/
def loadedHandle? (result : Js.Any) : DomM (Option Js.Any) := do
  unless ← jsBoolField result "ok" do return none
  jsFieldOpt result "value"

private def resolveMathComponent (bridge : HostBridge) : DomM Js.Any := do
  match bridge.resolveMathComponent? with
  | some fn => fn.call (← jsNull)
  | none => jsNull

/-- Promise.all preserves request order. Only snippet rows consume a result.
Fail the whole preview on a failed or mismatched load so the popup never renders
a partial list. -/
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
      let chunk ← declChunkOfHandle handle
      let some snippet := chunk.record? loc.recordKey | return none
      rows := rows.push (.snippet (chunk.exports, snippet) badge origin)
      next := next + 1
  return if next == results.size then some rows else none

private def loadDeclRows
    (loadChunk : Js.Function3 Js.String Js.String Js.Any (Js.Promise Js.Any))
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
    (loadChunk : Js.Function3 Js.String Js.String Js.Any (Js.Promise Js.Any))
    (isCurrent : DomM Bool)
    (loc : ChunkLocator)
    (onDone : Option (Array ManualBlock) → DomM Unit) : DomM Unit := do
  let prom ← requestChunk loadChunk VersoBlueprint.previewBodyStore loc
  discard <| DomM.onSettled prom
    (onFulfilled := fun result => do
      if !(← isCurrent) then return ()
      let some handle ← loadedHandle? result | return ← onDone none
      onDone ((← bodyChunkOfHandle handle).find? loc.recordKey))
    (onRejected := fun _ => do
      if ← isCurrent then onDone none)

/-- Run `onReady` once the page's React host is ready, `onFail` if it cannot load. -/
private def whenReactHostReady (ensureHost : Js.Function0 (Js.Promise Js.Any)) (isCurrent : DomM Bool)
    (onReady onFail : DomM Unit) : DomM Unit := do
  discard <| DomM.onSettled (← ensureHost.call)
    (onFulfilled := fun _ => do if ← isCurrent then onReady)
    (onRejected := fun _ => do if ← isCurrent then onFail)

/-- Wrap a typed popup so the page's preview hydrators run on it once React commits it,
as they run on rendered fragments: Slides, for example, point its links at the
Blueprint site. Cast renders math itself. -/
private def withPreviewHydrators (bridge : HostBridge) (isCurrent : DomM Bool)
    (node : Lean.Vir.React.ReactM Lean.Vir.React.Node) (onCommitted : DomM Unit) :
    DomM (Lean.Vir.React.ReactM Lean.Vir.React.Node) := do
  let opts ← js%{ "renderMath" := ← JsValue.ofBool false }
  let onCommit ← domFn1Void fun (element : Js.Any) => do
    -- React passes `null` when it detaches the element.
    if let some element ← Element.fromAny element then
      -- React can commit after the user has selected another preview.
      if !(← isCurrent) then return ()
      bridge.hydrate.callVoid element (toAny opts)
      onCommitted
  return do
    let props ← js%{ "ref" := onCommit }
    let inner ← node
    jsx%{<div @props={props}>{pure inner}</div>}

/-- The diagnostic for a preview whose content could not be loaded. -/
private def unavailablePreviewHtml (lookupKey : String) : String :=
  previewMessageHtml "error" "Preview unavailable"
    s!"The preview of {lookupKey} could not be loaded. Refresh the page, or rebuild the site if this persists."

/-- Share the page bridge and cache Cast renderers for one fixed portal target.
Surfaces without a portal share the page's default renderers. -/
structure TypedPreviews where
  bridge : HostBridge
  castStateRef : RuntimeRef (Option CastRenderState)
  portalTarget? : Option Element

def TypedPreviews.create (bridge : HostBridge) (portalTarget? : Option Element := none) :
    DomM TypedPreviews :=
  return { bridge, castStateRef := ← RuntimeRef.new none, portalTarget? }

/-- Show the preview of a manifest key through `display`, which receives the content and the
entry's title (empty when unknown). Every preview surface uses this one choice:
- an entry with declaration rows shows only those rows in `VersoCast`, or a diagnostic if they cannot load;
- an entry with a typed body shows only that body, or a diagnostic if it cannot load;
- any other entry shows its rendered fragment, or the host's diagnostic for it. With
  `showBodyless := false`, an entry without a preview body shows nothing.

Content is shown only while `isCurrent` holds, and `onCommitted` runs once it is in the
page, for layout that measures it. -/
def TypedPreviews.resolve
    (previews : TypedPreviews)
    (lookupKey : String)
    (isCurrent : DomM Bool)
    (display : PreviewContent → String → DomM Unit)
    (panelKey : String := "main")
    (showBodyless : Bool := true)
    (onCommitted : DomM Unit := pure ()) : DomM Unit := do
  let { bridge, castStateRef, portalTarget? } := previews
  let showHtml (html title : String) : DomM Unit := do
    if ← isCurrent then
      display (.inr (if html.isEmpty then unavailablePreviewHtml lookupKey else html)) title
      onCommitted
  let fallback : DomM Unit :=
    bridge.resolvePreviewAsync lookupKey
      (fun result => do
        let title ← match ← jsFieldOpt result "manifestEntry" with
          | some entry => pure (Informal.BrowserString.trim (← jsStringField entry "title"))
          | none => pure ""
        if ← jsBoolField result "ok" then
          showHtml (← jsStringField result "html") title
        else if showBodyless || (← jsStringField result "reason") != "semantic-preview-body-missing" then
          showHtml (← jsStringField result "diagnosticHtml") title)
      (showHtml "" "")
  match bridge.loadManifestEntry?, bridge.loadChunk?, bridge.ensureReactHost? with
  | some loadManifest, some loadChunk, some ensureHost =>
    let entryProm ← loadManifest.call (← jsStr lookupKey)
    discard <| DomM.onSettled entryProm
      (onFulfilled := fun entry => do
        if !(← isCurrent) then return ()
        if !(← jsIsPresent entry) then
          return ← fallback
        let title := Informal.BrowserString.trim (← jsStringField entry "title")
        let render (view : CastRenderState → Lean.Vir.React.ReactM Lean.Vir.React.Node) : DomM Unit := do
          if !(← isCurrent) then return ()
          let mathFn ← resolveMathComponent bridge
          let node := do
            let cast ← CastRenderState.getOrCreate castStateRef mathFn portalTarget?
            view cast
          display (.inl (← Lean.Vir.React.ReactM.run (← withPreviewHydrators bridge isCurrent node onCommitted))) title
        match ← decodeDeclPopupItems? entry with
        | .error () => return ← showHtml "" title
        | .ok (some items) =>
          return ← whenReactHostReady ensureHost isCurrent (onFail := showHtml "" title) do
            loadDeclRows loadChunk isCurrent items fun
              | some rows => render fun cast => renderDeclList cast rows panelKey
              | none => showHtml "" title
        | .ok none => pure ()
        if let some loc ← decodeTypedBody? entry then
          return ← whenReactHostReady ensureHost isCurrent (onFail := showHtml "" title) do
            loadBody loadChunk isCurrent loc fun
              | some blocks => render fun cast =>
                VersoCast.Renderer.renderBlocks cast.styles blocks { chrome := .bare } cast.renderers
              | none => showHtml "" title
        fallback)
      (onRejected := fun _ => do
        if ← isCurrent then fallback)
  | _, _, _ => fallback

end VersoBlueprint.Vir.PageUi
