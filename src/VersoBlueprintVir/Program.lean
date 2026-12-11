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
    (entriesByKey : @& Lean.Vir.Js.Object)
    (entriesByLabel : @& Lean.Vir.Js.Object)
    (rawLabel rawFacet : String)
    (explicitFacet : Bool) :
    Lean.Vir.RuntimeM LookupResult :=
  resolveLabelM
    (readIndexedEntry? defaultByLabel)
    (readIndexedEntry? entriesByKey)
    (readCandidateArray entriesByLabel)
    rawLabel rawFacet explicitFacet

/-- Zero-copy lazy declaration resolution via Js.Object handles (0 ms VIR prep, zero JSON). -/
@[vir_export]
public def VersoBlueprint.Manifest.resolveDeclaration
    (entriesByKey : @& Lean.Vir.Js.Object)
    (declsByLabel : @& Lean.Vir.Js.Object)
    (rawDecl : String) :
    Lean.Vir.RuntimeM LookupResult :=
  resolveDeclarationM
    (readIndexedEntry? entriesByKey)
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
  VersoBlueprint.Vir.DeclSnippet.toChunkHandle chunk

/-- Render a declaration record directly from a `ManualDeclChunk` into a `VersoCast` React node
(returns `null` if `recordKey` is absent). -/
@[vir_export]
public def VersoBlueprint.DeclSnippet.renderChunkDirect
    (chunk : VersoBlueprint.Vir.DeclSnippet.ManualDeclChunk)
    (recordKey : String)
    (mathFn : @& Lean.Vir.Js.Any) :
    Lean.Vir.React.ReactM (Lean.Vir.Js.Nullable Lean.Vir.React.Node) := do
  match ← VersoBlueprint.Vir.DeclSnippet.renderChunkDirect? chunk recordKey none none mathFn with
  | some node => return Lean.Vir.Js.Nullable.ofJs node
  | none => Lean.Vir.Js.Nullable.null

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
