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

private def jsIsPresent (value : Lean.Vir.Js.Any) : Lean.Vir.RuntimeM Bool := do
  if ← Lean.Vir.Js.UndefinedOr.isUndefined (Lean.Vir.Js.UndefinedOr.ofJs value) then
    return false
  return !(Lean.Vir.Js.Nullable.ofJs value).isNull

private def jsStringField? (obj : Lean.Vir.Js.Any) (field : String) :
    Lean.Vir.RuntimeM (Option String) := do
  let raw ← Lean.Vir.Js.Object.get obj (← Lean.Vir.JsValue.ofString field)
  match ← Lean.Vir.Js.cast? (target := Lean.Vir.Js.String) raw with
  | some s => return some (← Lean.Vir.JsValue.toString s)
  | none => return none

private def jsStringField (obj : Lean.Vir.Js.Any) (field : String) :
    Lean.Vir.RuntimeM String :=
  return (← jsStringField? obj field).getD ""

private def jsBoolField (obj : Lean.Vir.Js.Any) (field : String) :
    Lean.Vir.RuntimeM Bool := do
  let raw ← Lean.Vir.Js.Object.get obj (← Lean.Vir.JsValue.ofString field)
  match ← Lean.Vir.Js.cast? (target := Lean.Vir.Js Bool) raw with
  | some b => Lean.Vir.JsValue.toBool b
  | none => return false

private def readEntryMeta? (obj : Lean.Vir.Js.Any) :
    Lean.Vir.RuntimeM (Option EntryMeta) := do
  if !(← jsIsPresent obj) then return none
  let key ← jsStringField obj "key"
  if (trim key).isEmpty then return none
  return some {
    key
    targetKind := ← jsStringField obj "targetKind"
    label := ← jsStringField? obj "label"
    authoredLabel := ← jsStringField obj "authoredLabel"
    facet := ← jsStringField? obj "facet"
    defaultPreview := ← jsBoolField obj "defaultPreview"
    href := ← jsStringField obj "href"
  }

private def readIndexedEntry? (indexObj : @& Lean.Vir.Js.Object) (key : String) :
    Lean.Vir.RuntimeM (Option EntryMeta) := do
  readEntryMeta? (← Lean.Vir.Js.Object.get indexObj (← Lean.Vir.JsValue.ofString key))

private def readCandidateArray (indexObj : @& Lean.Vir.Js.Object) (key : String) :
    Lean.Vir.RuntimeM (Array EntryMeta) := do
  let raw ← Lean.Vir.Js.Object.get indexObj (← Lean.Vir.JsValue.ofString key)
  if !(← jsIsPresent raw) then return #[]
  let lenRaw ← Lean.Vir.Js.Object.get raw (← js#"length")
  let len ← match ← Lean.Vir.Js.cast? (target := Lean.Vir.Js Float) lenRaw with
    | some f => pure (← Lean.Vir.JsValue.toFloat f).toUInt32.toNat
    | none => return #[]
  let mut out : Array EntryMeta := Array.mkEmpty len
  for i in [:len] do
    let item ← Lean.Vir.Js.Object.get raw (← Lean.Vir.JsValue.ofString (toString i))
    if let some entry ← readEntryMeta? item then
      out := out.push entry
  return out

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

/-- Open the enclosing `<details>` for a hash target directly in `DomM`. -/
@[vir_export]
public def VersoBlueprint.PageUi.openTargetDetails (targetId : String) :
    Lean.Vir.Browser.DomM Bool :=
  VersoBlueprint.Vir.PageUi.openTargetDetails targetId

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

/-- Mount the complete Blueprint Page UI controller (`openTargetDetails`, delegated inline previews,
delegated relation panels, template previews, and placement tracker) and return a JS controller handle. -/
@[vir_export]
public def VersoBlueprint.PageUi.mountPage
    (bridge : @& Lean.Vir.Js.Object) :
    Lean.Vir.Browser.DomM Lean.Vir.Js.Object := do
  let ctrl ← VersoBlueprint.Vir.PageUi.mountPageController bridge
  let hideAllFn ← Lean.Vir.Js.Function.ofLeanVoid fun (rootVal : Lean.Vir.Js.Any) => Lean.Vir.Browser.DomM.toRuntime do
    let root? ← Lean.Vir.Browser.Element.fromAny rootVal
    ctrl.hideAllPopups root?
  let refreshTemplatesFn ← Lean.Vir.Js.Function.ofLeanVoid fun (rootVal : Lean.Vir.Js.Any) => Lean.Vir.Browser.DomM.toRuntime do
    let root? ← Lean.Vir.Browser.Element.fromAny rootVal
    let _ ← ctrl.refreshTemplates root?
  let placeFn ← Lean.Vir.Js.Function.ofLean3 fun (panelVal anchorVal optsVal : Lean.Vir.Js.Any) => Lean.Vir.Browser.DomM.toRuntime do
    let some panel ← Lean.Vir.Browser.Element.fromAny panelVal
      | return Lean.Vir.Js.erase (← Lean.Vir.Js.Nullable.null (α := Lean.Vir.Js.Any))
    let (vertical, margin, offset, boundary?) ←
      if ← VersoBlueprint.Vir.PageUi.jsIsPresent optsVal then
        let sideStr ← VersoBlueprint.Vir.PageUi.jsStringField optsVal "side"
        let margin := (← VersoBlueprint.Vir.PageUi.jsFloatField? optsVal "margin").getD (12 : Float)
        let offset := (← VersoBlueprint.Vir.PageUi.jsFloatField? optsVal "offset").getD (8 : Float)
        let boundaryRaw ← Lean.Vir.Js.Object.get optsVal (← js#"boundary")
        let boundary? ← Lean.Vir.Browser.Element.fromAny boundaryRaw
        pure (sideStr != "beside", margin, offset, boundary?)
      else
        pure (true, (12 : Float), (8 : Float), none)
    match ← ctrl.tracker.placeAnchoredPanel panel anchorVal { vertical, margin, offset } boundary? with
    | none =>
      return Lean.Vir.Js.erase (← Lean.Vir.Js.Nullable.null (α := Lean.Vir.Js.Any))
    | some placed =>
      let resObj ← Lean.Vir.Js.Object.empty
      VersoBlueprint.Vir.PageUi.jsSet resObj "left" (← Lean.Vir.JsValue.ofFloat placed.left)
      VersoBlueprint.Vir.PageUi.jsSet resObj "top" (← Lean.Vir.JsValue.ofFloat placed.top)
      VersoBlueprint.Vir.PageUi.jsSet resObj "side" (← Lean.Vir.JsValue.ofString placed.side)
      return Lean.Vir.Js.erase resObj
  let createSurfaceFn ← Lean.Vir.Js.Function.ofLean fun (optsVal : Lean.Vir.Js.Any) =>
    Lean.Vir.Browser.DomM.toRuntime (ctrl.createSurface optsVal)
  let bindPopoverFn ← Lean.Vir.Js.Function.ofLean fun (optsVal : Lean.Vir.Js.Any) =>
    Lean.Vir.Browser.DomM.toRuntime (ctrl.bindAnchoredPopover optsVal)
  let disposeFn ← Lean.Vir.Js.Function.ofLean0Void (Lean.Vir.Browser.DomM.toRuntime ctrl.dispose)
  let obj ← Lean.Vir.Js.Object.empty
  VersoBlueprint.Vir.PageUi.jsSet obj "hideAll" hideAllFn
  VersoBlueprint.Vir.PageUi.jsSet obj "refreshTemplates" refreshTemplatesFn
  VersoBlueprint.Vir.PageUi.jsSet obj "placeAnchoredPanel" placeFn
  VersoBlueprint.Vir.PageUi.jsSet obj "createSurface" createSurfaceFn
  VersoBlueprint.Vir.PageUi.jsSet obj "bindAnchoredPopover" bindPopoverFn
  VersoBlueprint.Vir.PageUi.jsSet obj "dispose" disposeFn
  return obj
