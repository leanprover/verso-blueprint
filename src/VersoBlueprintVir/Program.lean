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
  EntryMeta.read? (VersoBlueprint.Vir.PageUi.jsStringField? obj)
    (VersoBlueprint.Vir.PageUi.jsBoolField obj) (VersoBlueprint.Vir.PageUi.readEntryKind? obj)

open Lean.Vir
open VersoBlueprint.Vir.PageUi

/-- Look directly into the host's keyed store. The host retains the complete
entry, including source documents and rendered bodies. -/
private def readByKey? (get : Js.Function1 Js.String Js.Any) (key : String) : RuntimeM (Option EntryMeta) := do
  readEntryMeta? (← get.call (← jsStr key))

/-- Own properties only. Even `__proto__` and `constructor` are valid labels. -/
private def bucket? (index : Js.Any) (key : Js.String) :
    RuntimeM (Option (Js.Array Js.Any)) := do
  unless ← Js.Object.hasOwn index key do return none
  jsAsArray? (← Js.Object.get index key)

private def addCandidate (index : Js.Object) (key : Js.String) (entry : Js.Any) :
    RuntimeM Js.Object := do
  let bucket ← match ← bucket? (toAny index) key with
    | some bucket => pure bucket
    | none => do
      let bucket ← Js.Array.empty (α := Js.Any)
      (Js.Object.Key.ofJs key).set index bucket
      pure bucket
  let _ ← bucket.push entry
  return index

/-- Replace the original array with the completed index on first fallback.
Each file retains its own native references, with no program-bound handles. -/
private def readCandidates (file : Js.Object) (label : String) :
    RuntimeM (Array EntryMeta) := do
  let raw ← jsField file "labelIndex"
  let index ← match ← jsAsArray? raw with
    | none => pure raw
    | some entries => do
      -- Keep label strings in the host, including the field names used on each row.
      let empty ← jsStr ""
      let labelKey ← jsStr "label"
      let aliasKey ← jsStr "authoredLabel"
      let read (entry : Js.Any) (key : Js.String) : RuntimeM Js.String := do
        return (← Js.cast? (target := Js.String) (← Js.Object.get entry key)).getD empty
      let index ← indexLabelsM (← entries.toLeanArray) (← Js.Object.empty) empty Js.String.equal
        (fun e => do return (← read e labelKey, ← read e aliasKey)) addCandidate
      jsSet file "labelIndex" index
      pure (toAny index)
  let some bucket ← bucket? index (← jsStr label) | return #[]
  (← bucket.toLeanArray).filterMapM readEntryMeta?

@[vir_export]
public def VersoBlueprint.Manifest.resolveLabel
    (entry : Js.Function1 Js.String Js.Any) (file : Js.Object)
    (rawLabel rawFacet : String) (explicitFacet : Bool) : RuntimeM LookupResult :=
  resolveLabelM (readByKey? entry) (readCandidates file) rawLabel rawFacet explicitFacet

@[vir_export]
public def VersoBlueprint.Manifest.resolveDeclaration
    (entry : Js.Function1 Js.String Js.Any) (file : Js.Object) (rawDecl : String) : RuntimeM LookupResult :=
  resolveDeclarationM (readByKey? entry) (readCandidates file) rawDecl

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
    let (opts, boundary?) ← VersoBlueprint.Vir.PageUi.readPlacementOptions optsVal
    match ← ctrl.tracker.placeAnchoredPanel panel anchorVal opts boundary? with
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
