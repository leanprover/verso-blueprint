/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

meta import Vir.Attributes
public import VersoBlueprintVir.ExternalMarkup
import VersoBlueprint.Lib.HtmlId
public import VersoBlueprintRuntime.ManifestPolicy
meta import VersoBlueprintRuntime.Chunk
public import VersoBlueprintVir.DeclSnippet
public import VersoBlueprintVir.PageUi
public import Vir.Browser
public import Vir.Js

open VersoBlueprint.Runtime.ManifestPolicy
open scoped Lean.Vir.Js

/-- Production external-markup selection policy via typed VIR call (zero JSON). -/
@[vir_export]
public def VersoBlueprint.ExternalMarkup.selectMarkup
    (input : VersoBlueprint.ExternalMarkup.Input) :
    VersoBlueprint.ExternalMarkup.Selection :=
  VersoBlueprint.ExternalMarkup.select input

/-- Reuse the native DOM-id encoding; counters and DOM construction stay in JS. -/
@[vir_export]
public def VersoBlueprint.HtmlId.encode (key : String) : String :=
  Informal.HtmlId.key key

private def readEntryMeta? (obj : Lean.Vir.Js.Any) :
    Lean.Vir.RuntimeM (Option EntryMeta) := do
  if !(← VersoBlueprint.Vir.PageUi.jsIsPresent obj) then return none
  let key ← VersoBlueprint.Vir.PageUi.jsStringField obj "key"
  if (trim key).isEmpty then return none
  return some {
    key
    targetKind := ← VersoBlueprint.Vir.PageUi.jsStringField obj "targetKind"
    label := ← VersoBlueprint.Vir.PageUi.jsStringField? obj "label"
    authoredLabel := ← VersoBlueprint.Vir.PageUi.jsStringField obj "authoredLabel"
    facet := ← VersoBlueprint.Vir.PageUi.jsStringField? obj "facet"
    defaultPreview := ← VersoBlueprint.Vir.PageUi.jsBoolField obj "defaultPreview"
    href := ← VersoBlueprint.Vir.PageUi.jsStringField obj "href"
  }

open Lean.Vir
open VersoBlueprint.Vir.PageUi

/-- Look directly into the host's keyed store. The host retains the complete
entry, including source documents and rendered bodies. -/
private def readByKey? (get : Js.Function1 Js.String Js.Any) (key : String) : RuntimeM (Option EntryMeta) := do
  readEntryMeta? (← get.call (← jsStr key))

private def groupError (reason key detail : String) : RuntimeM Js.Object :=
  js%{ "reason" := (← jsStr reason), "key" := (← jsStr key), "detail" := (← jsStr detail) }

/-- Decode only the requested group's member keys. Every member needs a
canonical code entry and body, even when this occurrence replaces its body.
Keep HTML as host handles and publish the ordered fragments only on success. -/
@[vir_export]
public def VersoBlueprint.Manifest.codeGroup
    (parent : String) (keys : Js.Any) (entry body overrideBody : Js.Function1 Js.String Js.Any) :
    RuntimeM Js.Object := do
  let invalid := groupError "manifest-entry-missing"
  let some rows ← jsAsArray? keys | return ← invalid parent "missing code preview keys"
  let mut fragments := #[]
  for raw in ← rows.toLeanArray do
    let key ← jsAsString raw
    if (trim key).isEmpty then return ← invalid key "empty code preview key"
    if key == parent then return ← invalid key "references itself"
    let k ← jsStr key
    let member ← entry.call k
    unless ← jsIsPresent member do return ← invalid key "missing from manifest"
    let kind ← jsStringField member "targetKind"
    unless kind == "leanDecl" || kind == "inlineLeanCode" do
      return ← invalid key "not a Lean code preview entry"
    let canonical ← body.call k
    unless ← jsIsPresent canonical do
      return ← groupError "html-cache-entry-missing" key "missing from HTML cache"
    let replacement ← overrideBody.call k
    fragments := fragments.push (if ← jsIsPresent replacement then replacement else canonical)
  js%{ "fragments" := (← Js.Array.ofArray fragments) }

private def readIndexedEntry? (indexObj : @& Lean.Vir.Js.Object) (key : String) :
    Lean.Vir.RuntimeM (Option EntryMeta) := do
  readEntryMeta? (← VersoBlueprint.Vir.PageUi.jsField indexObj key)

private def readCandidateArray (indexObj : @& Lean.Vir.Js.Object) (key : String) :
    Lean.Vir.RuntimeM (Array EntryMeta) := do
  let raw ← VersoBlueprint.Vir.PageUi.jsField indexObj key
  let some arr ← VersoBlueprint.Vir.PageUi.jsAsArray? raw | return #[]
  (← arr.toLeanArray).filterMapM readEntryMeta?

/-- Zero-copy lazy label resolution via Js.Object handles (0 ms VIR prep, zero JSON). -/
@[vir_export]
public def VersoBlueprint.Manifest.resolveLabel
    (defaultByLabel : @& Lean.Vir.Js.Object)
    (entry : Js.Function1 Js.String Js.Any)
    (entriesByLabel : @& Lean.Vir.Js.Object)
    (rawLabel rawFacet : String)
    (explicitFacet : Bool) :
    Lean.Vir.RuntimeM LookupResult :=
  resolveLabelM
    (readIndexedEntry? defaultByLabel)
    (readByKey? entry)
    (readCandidateArray entriesByLabel)
    rawLabel rawFacet explicitFacet

/-- Zero-copy lazy declaration resolution via Js.Object handles (0 ms VIR prep, zero JSON). -/
@[vir_export]
public def VersoBlueprint.Manifest.resolveDeclaration
    (entry : Js.Function1 Js.String Js.Any)
    (declsByLabel : @& Lean.Vir.Js.Object)
    (rawDecl : String) :
    Lean.Vir.RuntimeM LookupResult :=
  resolveDeclarationM
    (readByKey? entry)
    (readCandidateArray declsByLabel)
    rawDecl

/-- Source selection/reference policy via typed VIR call (zero JSON). -/
@[vir_export]
public def VersoBlueprint.Manifest.inspectSource
    (input : SourceInspectInput) : SourceInspectResult :=
  inspectSourceMeta input

/-- Build the shared preview panel DOM shell directly in `DomM`. -/
@[vir_export]
public def VersoBlueprint.PageUi.createPreviewPanel
    (id roleClass eyebrowText closeLabel mode placement : String)
    (parent : @& Lean.Vir.Js.Any)
    (append : Bool) :
    Lean.Vir.Browser.DomM Lean.Vir.Browser.Element := do
  let parent? ← Lean.Vir.Browser.Element.fromAny parent
  VersoBlueprint.Vir.PageUi.createPreviewPanel id roleClass eyebrowText closeLabel mode placement parent? append

/-- Pure diagnostic/loading preview message HTML (zero DOM needed). -/
@[vir_export]
public def VersoBlueprint.PageUi.previewMessageHtml
    (kind title detail rootClass titleClass detailClass kindAttr : String) : String :=
  VersoBlueprint.Vir.PageUi.previewMessageHtml kind title detail
    (if rootClass.isEmpty then "bp_preview_message" else rootClass)
    (if titleClass.isEmpty then "bp_preview_message_title" else titleClass)
    (if detailClass.isEmpty then "bp_preview_message_detail" else detailClass)
    (if kindAttr.isEmpty then "data-bp-preview-message" else kindAttr)

/-- Compute and apply anchored panel placement directly in `DomM`. -/
@[vir_export]
public def VersoBlueprint.PageUi.computeAndApplyPlacement
    (panel anchor : @& Lean.Vir.Browser.Element)
    (vertical : Bool) (margin offset : Float) (previousSide : String) :
    Lean.Vir.Browser.DomM String := do
  let res? ← VersoBlueprint.Vir.PageUi.computeAndApplyPlacementRect
    panel (VersoBlueprint.Vir.PageUi.toAny anchor)
    { vertical, margin, offset } none previousSide
  return (res?.map (·.side)).getD ""

/-- Clear inline placement styles and caps directly in `DomM` (`MonadFinally`). -/
@[vir_export]
public def VersoBlueprint.PageUi.clearPlacement
    (panel : @& Lean.Vir.Browser.Element) :
    Lean.Vir.Browser.DomM Unit :=
  VersoBlueprint.Vir.PageUi.clearPlacement panel

/-- Decode a revisioned `ManualDeclChunk` via `json-safe-v1` into a self-owning `JSL` handle
for bounded LRU caching on the browser side. -/
@[vir_export]
public def VersoBlueprint.DeclSnippet.decodeChunk
    (chunk : VersoBlueprint.Vir.DeclSnippet.ManualDeclChunk) :
    Lean.Vir.RuntimeM Lean.Vir.Js.Any :=
  VersoBlueprint.Vir.Manual.toChunkHandle chunk

/-- Decode a revisioned typed prose body chunk via `json-safe-v1` into a self-owning
`JSL` handle, cached by the browser like declaration chunks. -/
@[vir_export]
public def VersoBlueprint.PreviewBody.decodeChunk
    (chunk : VersoBlueprint.PreviewBody.BodyChunk (Verso.Doc.Block Verso.Genre.Manual)) :
    Lean.Vir.RuntimeM Lean.Vir.Js.Any :=
  VersoBlueprint.Vir.Manual.toChunkHandle chunk

/-- Mount the complete Blueprint Page UI controller (delegated inline previews,
delegated relation panels, template previews, and placement tracker) and return a JS controller handle. -/
@[vir_export]
public def VersoBlueprint.PageUi.mountPage
    (bridge : @& Lean.Vir.Js.Object) :
    Lean.Vir.Browser.DomM Lean.Vir.Js.Object := do
  let ctrl ← VersoBlueprint.Vir.PageUi.mountPageController bridge
  let hideAllFn ← VersoBlueprint.Vir.PageUi.domFn1Void fun rootVal => do
    ctrl.hideAllPopups (← Lean.Vir.Browser.Element.fromAny rootVal)
  let refreshTemplatesFn ← VersoBlueprint.Vir.PageUi.domFn1Void fun rootVal => do
    let _ ← ctrl.refreshTemplates (← Lean.Vir.Browser.Element.fromAny rootVal)
  let placeFn ← VersoBlueprint.Vir.PageUi.domFn3 fun panelVal anchorVal optsVal => do
    let some panel ← Lean.Vir.Browser.Element.fromAny panelVal
      | return ← VersoBlueprint.Vir.PageUi.jsNull
    let (vertical, margin, offset, boundary?) ←
      if ← VersoBlueprint.Vir.PageUi.jsIsPresent optsVal then
        let sideStr ← VersoBlueprint.Vir.PageUi.jsStringField optsVal "side"
        let margin := (← VersoBlueprint.Vir.PageUi.jsFloatField? optsVal "margin").getD (12 : Float)
        let offset := (← VersoBlueprint.Vir.PageUi.jsFloatField? optsVal "offset").getD (8 : Float)
        let boundary? ← VersoBlueprint.Vir.PageUi.jsElementField? optsVal "boundary"
        pure (sideStr != "beside", margin, offset, boundary?)
      else
        pure (true, (12 : Float), (8 : Float), none)
    match ← ctrl.tracker.placeAnchoredPanel panel anchorVal { vertical, margin, offset } boundary? with
    | none => return ← VersoBlueprint.Vir.PageUi.jsNull
    | some placed =>
      let resObj ← js%{
        "left" := ← Lean.Vir.JsValue.ofFloat placed.left,
        "top" := ← Lean.Vir.JsValue.ofFloat placed.top,
        "side" := ← Lean.Vir.JsValue.ofString placed.side
      }
      return Lean.Vir.Js.erase resObj
  return ← js%{
    "hideAll" := hideAllFn,
    "refreshTemplates" := refreshTemplatesFn,
    "placeAnchoredPanel" := placeFn,
    "createSurface" := ← VersoBlueprint.Vir.PageUi.domFn1 ctrl.createSurface,
    "bindAnchoredPopover" := ← VersoBlueprint.Vir.PageUi.domFn1 ctrl.bindAnchoredPopover,
    "dispose" := ← VersoBlueprint.Vir.PageUi.domFn0Void ctrl.dispose
  }

-- Each store's decoder, named once in `VersoBlueprint.ChunkStore`, is the export above.
#guard VersoBlueprint.declSnippetStore.decoder == (``VersoBlueprint.DeclSnippet.decodeChunk).toString
#guard VersoBlueprint.previewBodyStore.decoder == (``VersoBlueprint.PreviewBody.decodeChunk).toString
