/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.PageUi.Dom
public import VersoBlueprintVir.PageUi.Surface
public import VersoBlueprintVir.DeclSnippet
public import VersoBlueprintVir.Manifest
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
open Informal.PreviewManifest
open VersoBlueprint (ChunkLocator)
open VersoBlueprint.PreviewBody (BodyChunk)
open VersoBlueprint.DeclSnippet
open VersoBlueprint.Vir.DeclSnippet
open VersoBlueprint.Vir.Manual (CastRenderState)

abbrev ManualBlock := Verso.Doc.Block Verso.Genre.Manual

-- Generate decoders for the closed manifest types, never the loaded chunks.
run_elab do
  Vir.Interface.JsonSafeDecoder.generateInstance
    `VersoBlueprint.Vir.PageUi.decodePopupRow (Lean.mkConst ``DeclPopupItem)

run_elab do
  Vir.Interface.JsonSafeDecoder.generateInstance
    `VersoBlueprint.Vir.PageUi.decodeChunkLocator (Lean.mkConst ``ChunkLocator)

/-- A rich inline extension can have a rendered fragment instead of a typed row.
Only that member requests the HTML cache. -/
private abbrev Panel := DeclPopupItem ⊕ String

private def readRows (entry : Js.Any) : DomM (Option (Array Panel)) := do
  let some raw ← jsFieldOpt entry "declPopupItems" | return some #[]
  let some rows ← jsAsArray? raw | return none
  let mut items : Array Panel := #[]
  for row in ← rows.toLeanArray do
    let .ok item ← decodePopupRow row | return none
    items := items.push (.inl item)
  return some items

/-- Read group members from the same ready manifest, applying only the occurrence
differences. A malformed member fails the whole preview. -/
private def groupPanels? (bridge : HostBridge) (entry : Js.Any) : DomM (Option (Array Panel)) := do
  let some rawKeys ← jsFieldOpt entry "leanCodePreviewKeys" | return none
  let some keys ← jsAsArray? rawKeys | return none
  let mut overrides := #[]
  if let some raw ← jsFieldOpt entry "panelOverrides" then
    let some pairs ← jsAsArray? raw | return none
    for pair in ← pairs.toLeanArray do
      let some fields ← jsAsArray? pair | return none
      let #[key, value] ← fields.toLeanArray | return none
      let .ok row ← decodePopupRow value | return none
      overrides := overrides.push (← jsAsString key, row)
  let keys ← liftM ((← keys.toLeanArray).mapM jsAsString)
  let member? (key : String) : DomM (Option (EntryKind × Js.Any)) := do
    let member ← bridge.manifestEntry.call (← jsStr key)
    let some kind ← Manifest.readEntryKind? member | return none
    return some (kind, member)
  let panel (key : String) (kind : EntryKind) (member : Js.Any) : DomM (Except String Panel) := do
    if let some (_, row) := overrides.find? (·.1 == key) then return .ok (.inl row)
    match ← readRows member with
    | some #[row] => return .ok row
    | some #[] => if kind == .inlineLeanCode then return .ok (.inr key)
    | _ => pure ()
    return .error s!"{key} (unavailable code panel)"
  return (← collectCodePanels (← jsStringField entry "key") keys true member? panel).toOption

private def decodeTypedBody? (manifestEntry : Js.Any) : DomM (Option ChunkLocator) := do
  let some raw ← jsFieldOpt manifestEntry "typedBody" | return none
  return (← decodeChunkLocator raw).toOption

private def locatorToJsObject (loc : ChunkLocator) : DomM Js.Object :=
  js%{
    "chunkName" := (← jsStr loc.chunkName),
    "revision" := (← jsStr loc.revision),
    "recordKey" := (← jsStr loc.recordKey)
  }

/-- Request one chunk of `store` from the host's bounded cache, which decodes it with
the store's own decoder. -/
private def requestChunk (loadChunk : Js.Function3 Js.String Js.String Js.Any (Js.Promise Js.Any))
    (store : VersoBlueprint.ChunkStore) (loc : ChunkLocator) : DomM (Js.Promise Js.Any) := do
  loadChunk.call (← jsStr store.directory) (← jsStr store.decoder) (toAny (← locatorToJsObject loc))

/-- A handle from `declSnippetStore`, whose decoder returns this type. -/
private def declChunkOfHandle (handle : @& Js.Any) : RuntimeM ManualDeclChunk :=
  LeanRef.fromJSL (JsHandleView.unsafeCast handle)

/-- A handle from `previewBodyStore`, whose decoder returns this type. -/
private def bodyChunkOfHandle (handle : @& Js.Any) : RuntimeM (BodyChunk ManualBlock) :=
  LeanRef.fromJSL (JsHandleView.unsafeCast handle)

/-- The decoded chunk handle of a successful load result. -/
private def loadedHandle? (result : Js.Any) : DomM (Option Js.Any) := do
  unless ← jsBoolField result "ok" do return none
  jsFieldOpt result "value"

private def loadedBody? (result : Js.Any) (loc : ChunkLocator) : DomM (Option (Array ManualBlock)) := do
  let some handle ← loadedHandle? result | return none
  return (← bodyChunkOfHandle handle).find? loc.recordKey

private def resolveMathComponent (bridge : HostBridge) : DomM Js.Any := do
  match bridge.resolveMathComponent? with
  | some fn => fn.call (← jsNull)
  | none => jsNull

/-- Promise.all preserves request order. Diagnostic rows consume no result.
Fail the whole preview on a failed or mismatched load so the popup never renders
a partial list. -/
private def loadedRows? (items : Array Panel) (results : Array Js.Any) :
    DomM (Option (Array LoadedDeclRow)) := do
  let mut rows : Array LoadedDeclRow := Array.mkEmpty items.size
  let mut next := 0
  for item in items do
    let .inl item := item | do
      let some result := results[next]? | return none
      let html ← jsStringFieldD result "html" ""
      if html.isEmpty then return none
      rows := rows.push (.inlineCode (.inr html))
      next := next + 1
      continue
    match item with
    | .missing written => rows := rows.push (.missing written)
    | .renderError written msg href => rows := rows.push (.renderError written msg href)
    | .inlineCode loc =>
      let some result := results[next]? | return none
      let some blocks ← loadedBody? result loc | return none
      rows := rows.push (.inlineCode (.inl blocks))
      next := next + 1
    | .snippet loc badge origin =>
      let some result := results[next]? | return none
      let some handle ← loadedHandle? result | return none
      let chunk ← declChunkOfHandle handle
      let some snippet := chunk.record? loc.recordKey | return none
      rows := rows.push (.snippet (chunk.exports, snippet) badge origin)
      next := next + 1
  return if next == results.size then some rows else none

private def loadDeclRows (bridge : HostBridge)
    (isCurrent : DomM Bool)
    (items : Array Panel)
    (onDone : Option (Array LoadedDeclRow) → DomM Unit) : DomM Unit := do
  -- The host cache shares concurrent requests for the same chunk.
  let mut promises : Array (Js.Promise Js.Any) := #[]
  for item in items do
    match item with
    | .inr key => promises := promises.push (← bridge.loadFragment.call (← jsStr key))
    | .inl (.snippet loc _ _) =>
      promises := promises.push (← requestChunk bridge.loadChunk VersoBlueprint.declSnippetStore loc)
    | .inl (.inlineCode loc) =>
      promises := promises.push (← requestChunk bridge.loadChunk VersoBlueprint.previewBodyStore loc)
    | .inl (.missing ..) | .inl (.renderError ..) => pure ()
  if promises.isEmpty then
    return ← onDone (← loadedRows? items #[])
  let allProm ← Js.Promise.all (← Js.Array.ofArray promises)
  discard <| bridge.onSettled allProm
    (onFulfilled := fun results => do
      if ← isCurrent then onDone (← loadedRows? items (← Js.Array.toLeanArray results)))
    (onRejected := fun _ => do
      if ← isCurrent then onDone none)

private def loadBody (bridge : HostBridge)
    (isCurrent : DomM Bool)
    (loc : ChunkLocator)
    (onDone : Option (Array ManualBlock) → DomM Unit) : DomM Unit := do
  let prom ← requestChunk bridge.loadChunk VersoBlueprint.previewBodyStore loc
  discard <| bridge.onSettled prom
    (onFulfilled := fun result => do
      if ← isCurrent then onDone (← loadedBody? result loc))
    (onRejected := fun _ => do
      if ← isCurrent then onDone none)

/-- Run `onReady` once the page's React host is ready, `onFail` if it cannot load. -/
private def whenReactHostReady (bridge : HostBridge)
    (isCurrent : DomM Bool)
    (onReady onFail : DomM Unit) : DomM Unit := do
  discard <| bridge.onSettled (← bridge.ensureReactHost.call)
    (onFulfilled := fun _ => do if ← isCurrent then onReady)
    (onRejected := fun _ => do if ← isCurrent then onFail)

/-- Wrap a typed popup so the page's preview hydrators run on it once React commits it,
as they run on rendered fragments: Slides, for example, point its links at the
Blueprint site. The math hydrator targets Blueprint markers in rich members.
Cast renders its own formula leaves without those markers. -/
private def withPreviewHydrators (bridge : HostBridge) (isCurrent : DomM Bool)
    (node : Lean.Vir.React.ReactM Lean.Vir.React.Node) (onCommitted : DomM Unit) :
    DomM (Lean.Vir.React.ReactM Lean.Vir.React.Node) := do
  let onCommit ← domFn1Void fun (element : Js.Any) => do
    -- React passes `null` when it detaches the element.
    if let some element ← Js.cast? (target := Element) element then
      -- React can commit after the user has selected another preview.
      if !(← isCurrent) then return ()
      bridge.hydrate.callVoid element (← jsNull)
      onCommitted
  return do
    let props ← js%{ "ref" := onCommit }
    let inner ← node
    jsx%{<div @props={props}>{pure inner}</div>}

/-- The diagnostic for a preview whose content could not be loaded. -/
private def unavailablePreviewHtml (lookupKey : String) : String :=
  previewMessageHtml "error" "Preview unavailable"
    s!"The preview of {lookupKey} could not be loaded. Refresh the page, or rebuild the site if this persists."

/-- The host supplies transport state. Show missing entries separately from
load failures, keeping all provider text inside the escaped message renderer. -/
private def storeDiagnostic (store key : String) (status : Js.Any) : DomM String := do
  match ← jsStringField status "state" with
  | "ready" =>
    return previewMessageHtml "error" s!"Preview entry missing from {store}."
      s!"The site has no entry for {key}."
  | "error" =>
    let error ← jsStringField status "lastError"
    let detail := s!"Could not load {key}. Retry or rebuild the site."
    return previewMessageHtml "error" s!"Preview {store} unavailable."
      (if error.isEmpty then detail else s!"{detail} {error}")
  | _ => return unavailablePreviewHtml key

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
- other entries use the fragment cache. With `showBodyless := false`, an external
  markup entry absent from a ready cache shows nothing. Store failures still surface.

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
  let key ← jsStr lookupKey
  discard <| bridge.onSettled (← bridge.loadManifestEntry.call key)
    (onFulfilled := fun entry => do
      if !(← isCurrent) then return ()
      if !(← jsIsPresent entry) then
        return ← showHtml (← storeDiagnostic "manifest" lookupKey (← bridge.readManifestStatus.call)) ""
      let title := Informal.BrowserString.trim (← jsStringField entry "title")
      let render (view : CastRenderState → Lean.Vir.React.ReactM Lean.Vir.React.Node) : DomM Unit := do
        if !(← isCurrent) then return ()
        let mathFn ← resolveMathComponent bridge
        let node := do
          let cast ← CastRenderState.getOrCreate castStateRef mathFn portalTarget?
          view cast
        display (.inl (← Lean.Vir.React.ReactM.run (← withPreviewHydrators bridge isCurrent node onCommitted))) title
      let group ← jsBoolField entry "codeOnlyPreview"
      let some items ← (if group then groupPanels? bridge entry else readRows entry)
        | return ← showHtml "" title
      if !items.isEmpty then
        return ← whenReactHostReady bridge isCurrent (onFail := showHtml "" title) do
          loadDeclRows bridge isCurrent items fun
            | some rows => render fun cast => renderDeclList cast rows panelKey
            | none => showHtml "" title
      if let some loc ← decodeTypedBody? entry then
        return ← whenReactHostReady bridge isCurrent (onFail := showHtml "" title) do
          loadBody bridge isCurrent loc fun
            | some blocks => render fun cast => cast.renderBlocks blocks
            | none => showHtml "" title
      discard <| bridge.onSettled (← bridge.loadFragment.call key)
        (onFulfilled := fun result => do
          if !(← isCurrent) then return ()
          let html ← jsStringFieldD result "html" ""
          if !html.isEmpty then return ← showHtml html title
          let status ← bridge.readHtmlCacheStatus.call
          if (← jsStringField status "state") == "ready" && (← Manifest.readEntryKind? entry) == some .externalMarkup then
            if !showBodyless then return ()
            return ← showHtml (previewMessageHtml "info" "Preview body unavailable."
              s!"No preview body was generated for {lookupKey}.") title
          showHtml (← storeDiagnostic "HTML cache" lookupKey status) title)
        (onRejected := fun _ => showHtml "" title))
    (onRejected := fun _ => showHtml "" "")

end VersoBlueprint.Vir.PageUi
