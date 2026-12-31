/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.PageUi.Chunks
public import VersoBlueprintVir.PageUi.Surface
public import VersoBlueprintVir.DeclSnippet
public import VersoBlueprintRuntime.CodeGroup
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

deriving instance Lean.Vir.Js.FromJsonSafe for EntryKind

private def readEntryKind? (entry : Js.Any) : RuntimeM (Option EntryKind) := do
  let some raw ← jsFieldOpt entry "targetKind" | return none
  return (← Js.decode? (α := EntryKind) raw).toOption

-- Decode the closed manifest types directly from their JS values.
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
    let some kind ← readEntryKind? member | return none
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

abbrev ManualBodyChunk := BodyChunk ManualBlock

run_elab do
  Vir.Interface.JsonSafeDecoder.generateInstance
    `VersoBlueprint.Vir.PageUi.decodeDeclChunk (Lean.mkConst ``ManualDeclChunk)

run_elab do
  Vir.Interface.JsonSafeDecoder.generateInstance
    `VersoBlueprint.Vir.PageUi.decodeBodyChunk (Lean.mkConst ``ManualBodyChunk)

/-- Every surface on the page reads from these two stores. -/
structure PreviewData where
  private mk ::
  bridge : HostBridge
  private snippets : ChunkCache ManualDeclChunk
  private bodies : ChunkCache ManualBodyChunk

/-- A Cast highlighter belongs to one fixed portal. Keep its target and state
together so a panel cannot accidentally reuse another panel's renderer. -/
structure TypedPreviews extends PreviewData where
  private mk ::
  private renderer : Js.Any → Lean.Vir.React.ReactM CastRenderState

def PreviewData.forPortal (page : PreviewData) (target? : Option Element) : DomM TypedPreviews := do
  let state ← RuntimeRef.new none
  page.bridge.scope.addDisposer (state.set none)
  return { toPreviewData := page
           renderer := fun math => CastRenderState.getOrCreate state math target? }

def TypedPreviews.create (bridge : HostBridge) : DomM TypedPreviews := do
  let page : PreviewData := {
    bridge
    snippets := ← ChunkCache.create bridge VersoBlueprint.declSnippetStore decodeDeclChunk
    bodies := ← ChunkCache.create bridge VersoBlueprint.previewBodyStore decodeBodyChunk
  }
  page.forPortal none

private def requestBody (page : PreviewData) (loc : ChunkLocator) :
    DomM (Request (Array ManualBlock)) := do
  return (← page.bodies.load loc).filterMap (·.find? loc.recordKey)

private def requestRow (page : PreviewData) (item : Panel) :
    DomM (Request LoadedDeclRow) := do
  match item with
  | .inl (.missing written) => return .done (some (.missing written))
  | .inl (.renderError written msg href) => return .done (some (.renderError written msg href))
  | .inl (.inlineCode loc) =>
    return (← requestBody page loc).filterMap fun blocks => some (.inlineCode (.inl blocks))
  | .inl (.snippet loc badge origin) =>
    return (← page.snippets.load loc).filterMap fun chunk => do
      let snippet ← chunk.record? loc.recordKey
      return .snippet (chunk.exports, snippet) badge origin
  | .inr key =>
    Request.start page.bridge (← page.bridge.loadFragment.call (← jsStr key)) fun raw => do
      let html ← jsStringFieldD raw "html" ""
      return if html.isEmpty then none else some (.inlineCode (.inr html))

/-- Start all requests together, then read typed results in panel order.
A missing member fails the group instead of displaying a partial list. -/
private def withRequests (bridge : HostBridge) (isCurrent : DomM Bool)
    (requests : Array (Request α)) (onDone : Option (Array α) → DomM Unit) : DomM Unit := do
  let finish : DomM Unit := do
    unless ← isCurrent do return ()
    let mut rows := #[]
    for request in requests do
      let some row ← request.read | return ← onDone none
      rows := rows.push row
    onDone (some rows)
  let waits := requests.filterMap (·.ready?)
  if waits.isEmpty then return ← finish
  let all ← Js.Promise.all (← Js.Array.ofArray waits)
  discard <| bridge.scope.onSettled all (fun _ => finish) fun _ => do
    if ← isCurrent then onDone none

private def resolveMathComponent (bridge : HostBridge) : DomM Js.Any := do
  match bridge.resolveMathComponent? with
  | some fn => fn.call (← jsNull)
  | none => jsNull

/-- Run `onReady` once the page's React host is ready, `onFail` if it cannot load. -/
private def whenReactHostReady (bridge : HostBridge)
    (isCurrent : DomM Bool)
    (onReady onFail : DomM Unit) : DomM Unit := do
  discard <| bridge.scope.onSettled (← bridge.ensureReactHost.call)
    (onFulfilled := fun _ => do if ← isCurrent then onReady)
    (onRejected := fun _ => do if ← isCurrent then onFail)

/-- Wrap a typed popup so the page's preview hydrators run on it once React commits it,
as they run on rendered fragments: Slides, for example, point its links at the
Blueprint site. The math hydrator targets Blueprint markers in rich members.
Cast renders its own formula leaves without those markers. -/
private def withPreviewHydrators (bridge : HostBridge) (isCurrent : DomM Bool)
    (node : Lean.Vir.React.ReactM Lean.Vir.React.Node) (onCommitted : DomM Unit) :
    DomM (Lean.Vir.React.ReactM Lean.Vir.React.Node) := do
  let onCommit ← DomM.domCallback fun (element : Js.Any) => do
    -- React passes `null` when it detaches the element.
    if let some element ← Js.cast? (target := Element) element then
      -- React can commit after the user has selected another preview.
      if !(← isCurrent) then return ()
      bridge.hydrate.callVoid element (← JsValue.ofBool true)
      if ← isCurrent then onCommitted
  return do
    let props ← js%{ "ref" := onCommit }
    let inner ← node
    jsx%{<div @props={props}>{pure inner}</div>}

/-- The diagnostic for a preview whose content could not be loaded. -/
private def unavailablePreviewHtml (lookupKey : String) : String :=
  previewMessageHtml "error" "Preview unavailable"
    s!"The preview of {lookupKey} could not be loaded. Refresh the page, or rebuild the site if this persists."

private def missingEntryHtml (store key : String) : String :=
  previewMessageHtml "error" s!"Preview entry missing from {store}."
    s!"The site has no entry for {key}."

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
  let page := previews.toPreviewData
  let bridge := page.bridge
  let showHtml (html title : String) : DomM Unit := do
    if ← isCurrent then
      display (.inr (if html.isEmpty then unavailablePreviewHtml lookupKey else html)) title
      if ← isCurrent then onCommitted
  let loadFailed (store title : String) (error : Lean.Vir.Error) : DomM Unit := do
    if !(← isCurrent) then return ()
    let message ← error.message
    let detail := s!"Could not load {lookupKey}. Retry or rebuild the site."
    showHtml (previewMessageHtml "error" s!"Preview {store} unavailable."
      (if message.isEmpty then detail else s!"{detail} {message}")) title
  let key ← jsStr lookupKey
  discard <| bridge.scope.onSettled (← bridge.loadManifestEntry.call key)
    (onFulfilled := fun entry => do
      if !(← isCurrent) then return ()
      if !(← jsIsPresent entry) then
        return ← showHtml (missingEntryHtml "manifest" lookupKey) ""
      let title := Informal.BrowserString.trim (← jsStringField entry "title")
      let render (view : CastRenderState → Lean.Vir.React.ReactM Lean.Vir.React.Node) : DomM Unit := do
        if !(← isCurrent) then return ()
        let mathFn ← resolveMathComponent bridge
        let node := do
          view (← previews.renderer mathFn)
        display (.inl (← Lean.Vir.React.ReactM.run (← withPreviewHydrators bridge isCurrent node onCommitted))) title
      let group ← jsBoolField entry "codeOnlyPreview"
      let some items ← (if group then groupPanels? bridge entry else readRows entry)
        | return ← showHtml "" title
      if !items.isEmpty then
        return ← whenReactHostReady bridge isCurrent (onFail := showHtml "" title) do
          withRequests bridge isCurrent (← items.mapM (requestRow page)) fun
            | some rows => render fun cast => renderDeclList cast rows panelKey
            | none => showHtml "" title
      if let some loc ← decodeTypedBody? entry then
        return ← whenReactHostReady bridge isCurrent (onFail := showHtml "" title) do
          withRequests bridge isCurrent #[← requestBody page loc] fun
            | some #[blocks] => render fun cast => cast.renderBlocks blocks
            | _ => showHtml "" title
      discard <| bridge.scope.onSettled (← bridge.loadFragment.call key)
        (onFulfilled := fun result => do
          if !(← isCurrent) then return ()
          let html ← jsStringFieldD result "html" ""
          if !html.isEmpty then return ← showHtml html title
          if (← readEntryKind? entry) == some .externalMarkup then
            if !showBodyless then return ()
            return ← showHtml (previewMessageHtml "info" "Preview body unavailable."
              s!"No preview body was generated for {lookupKey}.") title
          showHtml (missingEntryHtml "HTML cache" lookupKey) title)
        (onRejected := loadFailed "HTML cache" title))
    (onRejected := loadFailed "manifest" "")

end VersoBlueprint.Vir.PageUi
