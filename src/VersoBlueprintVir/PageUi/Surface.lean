/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintRuntime.PopupState
public import VersoBlueprintVir.PageUi.Placement
public import Vir.React

public section

/-!
Shared preview panel shell construction, slot management, diagnostic markup,
and `hidePreviewSurfaces` dismissal registry in `DomM`.

Replaces `src/VersoBlueprint/Commands/preview-runtime-surface.mjs`.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open scoped Lean.Vir.Js
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupPlacement
open VersoBlueprint.Runtime.PopupState

/-- Build the shared Blueprint preview panel DOM shell (`<aside class="bp_preview_panel ...">`). -/
def createPreviewPanel
    (id roleClass eyebrowText closeLabel mode placement : String)
    (parent? : Option Element) (append : Bool) : DomM Element := do
  let doc ← Document.current
  let panel ← doc.createElement (← js#"aside")
  if !id.isEmpty then setAttr panel "id" id
  let panelClass :=
    if roleClass.isEmpty then "bp_preview_panel" else s!"bp_preview_panel {roleClass}"
  setAttr panel "class" panelClass
  setAttr panel "data-bp-preview-mode" (normalizeMode mode "hover")
  setAttr panel "data-bp-preview-placement" (normalizePlacement placement "anchored")
  setHidden panel true

  let header ← createEl doc "div" "bp_preview_panel_header"
  let heading ← createEl doc "div" "bp_preview_panel_heading"
  let eyebrow ← createEl doc "div" "bp_preview_panel_eyebrow" (some eyebrowText)
  setHidden eyebrow eyebrowText.isEmpty

  let titleLine ← createEl doc "div" "bp_preview_panel_titleline"
  let status ← createEl doc "span" "bp_preview_panel_status"
  setHidden status true
  setAttr status "aria-hidden" "true"
  let _ ← titleLine.appendChild status
  let title ← createEl doc "div" "bp_preview_panel_title"
  let _ ← titleLine.appendChild title

  let _ ← heading.appendChild eyebrow
  let _ ← heading.appendChild titleLine

  let close ← createEl doc "button" "bp_preview_panel_close"
  setAttr close "type" "button"
  setAttr close "aria-label" (if closeLabel.isEmpty then "Close preview" else closeLabel)

  let svgNs ← jsNullStr "http://www.w3.org/2000/svg"
  let svg ← doc.createElementNS svgNs (← js#"svg")
  setAttr svg "viewBox" "0 0 16 16"
  setAttr svg "width" "16"
  setAttr svg "height" "16"
  setAttr svg "aria-hidden" "true"
  setAttr svg "focusable" "false"
  let path ← doc.createElementNS svgNs (← js#"path")
  setAttr path "d" "M4 4l8 8M12 4l-8 8"
  let _ ← svg.appendChild path
  let _ ← close.appendChild svg

  let _ ← header.appendChild heading
  let _ ← header.appendChild close
  let _ ← panel.appendChild header

  let body ← createEl doc "div" "bp_preview_panel_body"
  let _ ← panel.appendChild body

  if append then
    match parent? with
    | some parent => let _ ← parent.appendChild panel
    | none =>
      if let some bodyEl := Js.Nullable.toOption (← doc.getBody) then
        let _ ← bodyEl.appendChild panel
  return panel

/-- Render diagnostic/loading message HTML matching `previewMessageHtml`. -/
def previewMessageHtml (kind title detail : String)
    (rootClass : String := "bp_preview_message")
    (titleClass : String := "bp_preview_message_title")
    (detailClass : String := "bp_preview_message_detail")
    (kindAttr : String := "data-bp-preview-message") : String :=
  let kind := if kind.isEmpty then "info" else kind
  let title := if title.isEmpty then "Preview unavailable" else title
  let head :=
    s!"<div class=\"{escapeHtml rootClass}\" {escapeHtml kindAttr}=\"{escapeHtml kind}\">" ++
    s!"<div class=\"{escapeHtml titleClass}\">{escapeHtml title}</div>"
  let body :=
    if detail.isEmpty then ""
    else s!"<div class=\"{escapeHtml detailClass}\">{escapeHtml detail}</div>"
  head ++ body ++ "</div>"

def setPreviewEyebrow (eyebrow? : Option Element)
    (source? : Option Element) (fallback : String) : DomM Unit := do
  let some eyebrow := eyebrow? | return ()
  let fromSource ← match source? with
    | some src => getAttrTrimmed src "data-bp-preview-eyebrow"
    | none => pure ""
  let text := if !fromSource.isEmpty then fromSource else fallback
  setText eyebrow text
  setHidden eyebrow text.isEmpty

def setPreviewStatus (status? : Option Element)
    (source? : Option Element) : DomM Unit := do
  let some status := status? | return ()
  let (symbol, suffix, meaning) ← match source? with
    | some src =>
      pure (← getAttrTrimmed src "data-bp-preview-status-symbol",
            ← getAttrTrimmed src "data-bp-preview-status-class",
            ← getAttrTrimmed src "data-bp-preview-status-title")
    | none => pure ("", "", "")
  let cls :=
    if !symbol.isEmpty && !suffix.isEmpty then
      s!"bp_preview_panel_status bp_code_link_status_{suffix}"
    else
      "bp_preview_panel_status"
  setAttr status "class" cls
  clearChildren status
  if !symbol.isEmpty then
    let doc ← Document.current
    let mark ← createEl doc "span" "bp_code_status_symbol" (some symbol)
    let _ ← status.appendChild mark
  if !meaning.isEmpty then setAttr status "title" meaning
  else removeAttr status "title"
  setHidden status symbol.isEmpty

def setPreviewTitleLabel (titleEl : @& Element) (source? : Option Element) : DomM Unit := do
  let (label, href) ← match source? with
    | some src =>
      pure (← getAttrTrimmed src "data-bp-preview-header-label",
            ← getAttrTrimmed src "data-bp-preview-header-href")
    | none => pure ("", "")
  if !label.isEmpty then setAttr titleEl "title" label
  else removeAttr titleEl "title"
  let text ← JsValue.toString (← titleEl.getTextContent)
  if href.isEmpty || text.isEmpty then return ()
  if (← querySel titleEl "a").isSome then return ()
  let doc ← Document.current
  let link ← doc.createElement (← js#"a")
  setAttr link "href" href
  setText link text
  titleEl.replaceChildren (← js#[NodeOrText.ofNode link])

def setPreviewHeaderLink (label? : Option Element)
    (source? : Option Element) : DomM Unit := do
  let some label := label? | return ()
  let (text, href) ← match source? with
    | some src =>
      pure (← getAttrTrimmed src "data-bp-preview-header-label",
            ← getAttrTrimmed src "data-bp-preview-header-href")
    | none => pure ("", "")
  if !text.isEmpty then
    setText label text
    if !href.isEmpty then
      setAttr label "href" href
    else
      removeAttr label "href"
    setHidden label false
  else
    setText label ""
    removeAttr label "href"
    setHidden label true

def configureCloseButton (closeBtn? : Option Element)
    (onClose : DomM Unit) (behavior : PanelBehavior) : DomM Unit := do
  let some btn := closeBtn? | return ()
  let pinned := behavior.isPinned
  setHidden btn (!pinned)
  if let some htmlBtn ← HTMLElement.fromElement btn then
    let style ← htmlBtn.getStyle
    if pinned then removeStyleProp style "display"
    else setStyleProp style "display" "none"
    htmlBtn.setTabIndex (if pinned then (0 : Float) else (-1 : Float))
  setAttr btn "aria-hidden" (if pinned then "false" else "true")
  if !pinned then return ()
  if (← getAttr btn "data-bp-bound") == "1" then return ()
  setAttr btn "data-bp-bound" "1"
  let listener ← EventListener.ofLean fun ev => do
    ev.preventDefault
    ev.stopPropagation
    onClose
  EventTarget.addEventListener btn (← js#"click") listener

/-- Registry of surface dismiss callbacks so `hidePreviewSurfaces` cancels even hidden pending popups. -/
abbrev DismissRegistry := RuntimeRef (Array (Element × DomM Unit))

def registerSurfaceDismisser (registry : DismissRegistry) (panel : Element)
    (dismiss : DomM Unit) : DomM Unit := do
  let entries ← registry.get
  let mut updated : Array (Element × DomM Unit) := Array.mkEmpty (entries.size + 1)
  let mut replaced := false
  for (p, fn) in entries do
    if ← Js.strictEqual p panel then
      updated := updated.push (panel, dismiss)
      replaced := true
    else
      updated := updated.push (p, fn)
  if !replaced then
    updated := updated.push (panel, dismiss)
  registry.set updated

/-- Close every `.bp_preview_panel` under `root`, running registered owner dismissers (even on hidden
panels so pending async loads are cancelled). -/
def hidePreviewSurfaces (tracker : PlacementTracker) (registry : DismissRegistry)
    (root? : Option Element := none) : DomM Unit := do
  let dismissEntries ← registry.get
  let hideOne (panel : Element) : DomM Unit := do
    let mut handled := false
    for (regPanel, dismiss) in dismissEntries do
      if ← Js.strictEqual regPanel panel then
        dismiss
        handled := true
        break
    if !handled then
      setHidden panel true
    tracker.untrack panel
  let panels ← match root? with
    | some root => do
      let mut arr : Array Element := #[]
      if ← matchesSel root ".bp_preview_panel" then
        arr := arr.push root
      pure (arr ++ (← querySelAllArray root ".bp_preview_panel"))
    | none => do
      let doc ← Document.current
      docQuerySelAllArray doc ".bp_preview_panel"
  for panel in panels do
    hideOne panel

/-- Managed preview surface wrapping a `.bp_preview_panel` DOM shell. -/
structure PreviewSurface where
  bridge : HostBridge
  tracker : PlacementTracker
  panel : Element
  eyebrow? : Option Element
  status? : Option Element
  title : Element
  headerLabel? : Option Element
  body : Element
  closeButton? : Option Element
  defaultEyebrow : String
  defaultBehavior : PanelBehavior
  placementOpts : PlacementOptions
  behaviorRef : RuntimeRef PanelBehavior
  reactRootRef : RuntimeRef (Option Lean.Vir.React.Root)
  reactRootPrefix : String
  onClose : DomM Unit

def PreviewSurface.isOpen (s : PreviewSurface) : DomM Bool :=
  return !(← isHidden s.panel)

def PreviewSurface.setBehavior (s : PreviewSurface) (next : PanelBehavior) : DomM PanelBehavior := do
  let cur ← s.behaviorRef.get
  let normalized := PanelBehavior.make next.mode next.placement cur.mode cur.placement
  s.behaviorRef.set normalized
  setAttr s.panel "data-bp-preview-mode" normalized.mode
  setAttr s.panel "data-bp-preview-placement" normalized.placement
  configureCloseButton s.closeButton? s.onClose normalized
  return normalized

def PreviewSurface.setSource (s : PreviewSurface) (source? : Option Element) : DomM Unit := do
  setPreviewEyebrow s.eyebrow? source? s.defaultEyebrow
  setPreviewStatus s.status? source?
  if s.headerLabel?.isSome then
    setPreviewHeaderLink s.headerLabel? source?
  else
    setPreviewTitleLabel s.title source?

def PreviewSurface.clearChrome (s : PreviewSurface) : DomM Unit :=
  s.setSource none

def PreviewSurface.unmountReact (s : PreviewSurface) : DomM Unit := do
  if let some root ← s.reactRootRef.get then
    s.reactRootRef.set none
    Lean.Vir.React.Root.unmount root

def PreviewSurface.hideContent (s : PreviewSurface) : DomM Unit := do
  s.unmountReact
  setHidden s.panel true
  setText s.title ""
  clearChildren s.body
  s.clearChrome
  s.tracker.untrack s.panel

def PreviewSurface.position (s : PreviewSurface) (anchor? : Option Element)
    (behavior? : Option PanelBehavior := none) : DomM Unit := do
  let behavior ← match behavior? with
    | some b => pure b
    | none => s.behaviorRef.get
  match anchor? with
  | some anchor =>
    if behavior.isAnchored then
      let _ ← s.tracker.placeAnchoredPanel s.panel (toAny anchor) s.placementOpts
    else
      s.tracker.untrack s.panel
  | none =>
    s.tracker.untrack s.panel

def PreviewSurface.showContent (s : PreviewSurface)
    (heading html : String)
    (anchor? : Option Element)
    (source? : Option Element := none)
    (behavior? : Option PanelBehavior := none)
    (renderOpts? : Option Js.Any := none) : DomM Bool := do
  let behavior ← match behavior? with
    | some b => s.setBehavior b
    | none => s.behaviorRef.get
  if html.isEmpty then
    s.hideContent
    return false
  s.unmountReact
  setText s.title heading
  s.setSource (source? <|> anchor?)
  let opts ← match renderOpts? with
    | some o => pure o
    | none => toAny <$> js%{}
  s.bridge.renderHtmlInto.callVoid s.body (← jsStr html) opts
  setHidden s.panel false
  s.position anchor? (some behavior)
  return true

private def PreviewSurface.renderReactBody (s : PreviewSurface)
    (node : @& Lean.Vir.React.Node) : DomM Unit := do
  let root ← match ← s.reactRootRef.get with
    | some existing => pure existing
    | none =>
      clearChildren s.body
      let created ← Lean.Vir.React.Root.createWithPrefix s.body (← jsStr s.reactRootPrefix)
      s.reactRootRef.set (some created)
      pure created
  Lean.Vir.React.Root.render root node
  setHidden s.panel false

def PreviewSurface.showReactNode (s : PreviewSurface)
    (heading : String)
    (node : @& Lean.Vir.React.Node)
    (anchor? : Option Element)
    (source? : Option Element := none)
    (behavior? : Option PanelBehavior := none) : DomM Bool := do
  let behavior ← match behavior? with
    | some b => s.setBehavior b
    | none => s.behaviorRef.get
  setText s.title heading
  s.setSource (source? <|> anchor?)
  s.renderReactBody node
  s.position anchor? (some behavior)
  return true

def PreviewSurface.replaceBodyReact (s : PreviewSurface)
    (heading : String)
    (node : @& Lean.Vir.React.Node)
    (source? : Option Element := none)
    (updateSource : Bool := false) : DomM Unit := do
  setText s.title heading
  if updateSource then
    s.setSource source?
  s.renderReactBody node

def PreviewSurface.replaceBody (s : PreviewSurface)
    (heading html : String)
    (source? : Option Element := none)
    (updateSource : Bool := false)
    (renderOpts? : Option Js.Any := none) : DomM Unit := do
  s.unmountReact
  setText s.title heading
  if updateSource then
    s.setSource source?
  let opts ← match renderOpts? with
    | some o => pure o
    | none => toAny <$> js%{}
  s.bridge.renderHtmlInto.callVoid s.body (← jsStr html) opts
  setHidden s.panel false

def createPreviewSurface
    (bridge : HostBridge) (tracker : PlacementTracker) (registry : DismissRegistry)
    (panel : Element)
    (titleSelector : String := ".bp_preview_panel_title")
    (headerLabelSelector : String := "")
    (bodySelector : String := ".bp_preview_panel_body")
    (defaultBehavior : PanelBehavior := {})
    (placementOpts : PlacementOptions := { vertical := true, margin := (12 : Float), offset := (10 : Float) })
    (onClose? : Option (DomM Unit) := none) : DomM (Option PreviewSurface) := do
  let some title ← querySel panel titleSelector | return none
  let some body ← querySel panel bodySelector | return none
  let eyebrow? ← querySel panel ".bp_preview_panel_eyebrow"
  let status? ← querySel panel ".bp_preview_panel_status"
  let headerLabel? ←
    if headerLabelSelector.isEmpty then pure none
    else querySel panel headerLabelSelector
  let closeButton? ← querySel panel ".bp_preview_panel_close"
  let defaultEyebrow ← match eyebrow? with
    | some eb => getTextTrimmed eb
    | none => pure ""
  let rawMode ← getAttrTrimmed panel "data-bp-preview-mode"
  let rawPlacement ← getAttrTrimmed panel "data-bp-preview-placement"
  let initialBehavior := PanelBehavior.make rawMode rawPlacement defaultBehavior.mode defaultBehavior.placement
  let behaviorRef ← RuntimeRef.new initialBehavior
  let reactRootRef ← RuntimeRef.new (none : Option Lean.Vir.React.Root)
  let panelId ← getAttrTrimmed panel "id"
  let reactRootPrefix := if panelId.isEmpty then "vbp-panel-" else s!"vbp-{panelId}-"
  let surfaceRef ← RuntimeRef.new (none : Option PreviewSurface)
  let dismissAction : DomM Unit := do
    match onClose? with
    | some cb => cb
    | none =>
      if let some surf ← surfaceRef.get then
        surf.hideContent
  let surf : PreviewSurface := {
    bridge, tracker, panel, eyebrow?, status?, title, headerLabel?, body, closeButton?
    defaultEyebrow, defaultBehavior, placementOpts, behaviorRef, reactRootRef, reactRootPrefix
    onClose := dismissAction
  }
  surfaceRef.set (some surf)
  let _ ← surf.setBehavior initialBehavior
  registerSurfaceDismisser registry panel dismissAction
  return some surf

private def behaviorToJsObject (b : PanelBehavior) : RuntimeM Js.Object :=
  js%{
    "mode" := ← jsStr b.mode,
    "placement" := ← jsStr b.placement,
    "isPinned" := ← JsValue.ofBool b.isPinned,
    "isHover" := ← JsValue.ofBool b.isHover,
    "isAnchored" := ← JsValue.ofBool b.isAnchored,
    "isDocked" := ← JsValue.ofBool b.isDocked
  }

private def renderSurfaceTitle (titleEl : @& Element) (heading headingHref headingTitle : String) :
    DomM Unit := do
  let href := Informal.BrowserString.trim headingHref
  let titleAttr := Informal.BrowserString.trim headingTitle
  if href.isEmpty || heading.isEmpty then
    setText titleEl heading
    return ()
  let doc ← Document.current
  let link ← doc.createElement (← js#"a")
  setAttr link "href" href
  if !titleAttr.isEmpty then setAttr link "title" titleAttr
  setText link heading
  titleEl.replaceChildren (← js#[NodeOrText.ofNode link])

/-- Resolve a preview key to typed content, as `TypedPreviews.resolve` does:
`(key, isCurrent, onReact node title, onFallback, onDiagnostic html)`. -/
abbrev PreviewResolver :=
  String → DomM Bool → (Lean.Vir.React.Node → String → DomM Unit) → DomM Unit →
    (String → DomM Unit) → DomM Unit

/-- Build an externally callable JS `PreviewSurface` object backed by Lean `DomM` state,
`PlacementTracker`, `DismissRegistry`, and `DomScope` (used by `graph.mjs` and preview API).
Its `showPreview` renders a preview key with `resolvePreview`. -/
def createExternalSurface
    (bridge : HostBridge) (tracker : PlacementTracker) (registry : DismissRegistry)
    (scope : DomScope) (resolvePreview : PreviewResolver) (opts : Js.Any) : DomM Js.Any := do
  let some panel ← jsElementField? opts "panel"
    | return ← jsNull
  let titleSel ← jsStringFieldD opts "titleSelector" ".bp_preview_panel_title"
  let bodySel ← jsStringFieldD opts "bodySelector" ".bp_preview_panel_body"
  let some title ← querySel panel titleSel
    | return ← jsNull
  let some body ← querySel panel bodySel
    | return ← jsNull
  let eyebrow? ← querySel panel (← jsStringFieldD opts "eyebrowSelector" ".bp_preview_panel_eyebrow")
  let status? ← querySel panel (← jsStringFieldD opts "statusSelector" ".bp_preview_panel_status")
  let headerLabelSel ← jsStringFieldD opts "headerLabelSelector" ""
  let headerLabel? ← if headerLabelSel.isEmpty then pure none else querySel panel headerLabelSel
  let closeButton? ← querySel panel (← jsStringFieldD opts "closeSelector" ".bp_preview_panel_close")

  let fallbackEyebrow ← match eyebrow? with
    | some eb => getTextTrimmed eb
    | none => pure ""
  let defaultEyebrow ← jsStringFieldD opts "eyebrow" fallbackEyebrow
  let margin := (← jsFloatField? opts "margin").getD (12 : Float)
  let offset := (← jsFloatField? opts "offset").getD (10 : Float)
  let side ← jsStringFieldD opts "side" "below"
  let placementOpts : PlacementOptions := { vertical := side != "beside", margin, offset }

  let (defMode, defPlace) ← match ← jsFieldOpt opts "defaults" with
    | some d => pure (← jsStringFieldD d "mode" "hover", ← jsStringFieldD d "placement" "anchored")
    | none => pure ("hover", "anchored")
  let rawMode ← getAttrTrimmed panel "data-bp-preview-mode"
  let rawPlace ← getAttrTrimmed panel "data-bp-preview-placement"
  let initialBehavior := PanelBehavior.make rawMode rawPlace defMode defPlace
  let behaviorRef ← RuntimeRef.new initialBehavior

  let renderBodyCb? : Option (Js.Function3 Element Js.Any Js.Any Unit) ← jsFnField? opts "renderBody"
  let positionPanelCb? : Option (Js.Function3 Element Js.Any Js.Any Unit) ← jsFnField? opts "positionPanel"
  let clearBodyCb? : Option (Js.Function1 Element Unit) ← jsFnField? opts "clearBody"
  let onCloseCb? : Option (Js.Function2 Js.Any Js.Any Unit) ← jsFnField? opts "onClose"
  let onHideCb? : Option (Js.Function1 Js.Any Unit) ← jsFnField? opts "onHide"

  let jsSurf ← Js.Object.empty
  -- `showPreview` renders typed previews into a React root it owns until the body is
  -- next cleared or replaced by HTML.
  let reactRootRef ← RuntimeRef.new (none : Option Lean.Vir.React.Root)
  let previewTokenRef ← RuntimeRef.new (0 : Nat)
  let unmountReact : DomM Unit := do
    if let some root ← reactRootRef.modifyGet fun root => (root, none) then
      Lean.Vir.React.Root.unmount root

  let setSource (src? : Option Element) : DomM Unit := do
    setPreviewEyebrow eyebrow? src? defaultEyebrow
    setPreviewStatus status? src?
    if headerLabel?.isSome then
      setPreviewHeaderLink headerLabel? src?
    else
      setPreviewTitleLabel title src?

  let hideContent : DomM Unit := do
    previewTokenRef.modify (· + 1)
    unmountReact
    setHidden panel true
    setText title ""
    match clearBodyCb? with
    | some fn => fn.callVoid body
    | none => clearChildren body
    setSource none
    tracker.untrack panel
    if let some fn := onHideCb? then
      fn.callVoid (toAny jsSurf)

  let closeAction : DomM Unit := do
    match onCloseCb? with
    | some fn => fn.callVoid (toAny jsSurf) (← jsNull)
    | none => hideContent

  let setBehavior (nextArg : Js.Any) : DomM Js.Object := do
    let cur ← behaviorRef.get
    let (nextMode, nextPlace) ←
      if ← jsIsPresent nextArg then
        pure (← jsStringField nextArg "mode", ← jsStringField nextArg "placement")
      else
        pure ("", "")
    let normalized := PanelBehavior.make nextMode nextPlace cur.mode cur.placement
    behaviorRef.set normalized
    setAttr panel "data-bp-preview-mode" normalized.mode
    setAttr panel "data-bp-preview-placement" normalized.placement
    configureCloseButton closeButton? closeAction normalized
    let bObj ← behaviorToJsObject normalized
    jsSet jsSurf "behavior" bObj
    return bObj

  let positionWith (anchor : Js.Any) (nextBeh : Js.Any) : DomM Unit := do
    let cur ← behaviorRef.get
    let eff ←
      if ← jsIsPresent nextBeh then
        pure (PanelBehavior.make (← jsStringField nextBeh "mode") (← jsStringField nextBeh "placement") cur.mode cur.placement)
      else
        pure cur
    match positionPanelCb? with
    | some fn => fn.callVoid panel anchor (toAny jsSurf)
    | none =>
      if eff.isAnchored && (← readAnchorRect anchor).isSome then
        let _ ← tracker.placeAnchoredPanel panel anchor placementOpts
      else
        tracker.untrack panel

  let renderBodyFrom (content : Js.Any) (forceAllowEmpty : Bool) : DomM Bool := do
    unmountReact
    match renderBodyCb? with
    | some fn =>
      let payloadVal ← match ← jsFieldOpt content "payload" with
        | some p => pure p
        | none =>
          match ← jsFieldOpt content "html" with
          | some h => pure h
          | none => toAny <$> Js.UndefinedOr.undefined (α := Js.Any)
      fn.callVoid body payloadVal (toAny jsSurf)
      return true
    | none =>
      let rawHtml ← Js.Object.get content (← js#"html")
      let allowEmpty := forceAllowEmpty || (← jsBoolField content "allowEmpty")
      match ← Js.cast? (target := Js.String) rawHtml with
      | some jsHtml =>
        let html ← JsValue.toString jsHtml
        if html.isEmpty && !allowEmpty then return false
        let rOpts ← match ← jsFieldOpt content "renderOptions" with
          | some o => pure o
          | none => toAny <$> js%{}
        bridge.renderHtmlInto.callVoid body jsHtml rOpts
        return true
      | none =>
        if !allowEmpty then return false
        let rOpts ← match ← jsFieldOpt content "renderOptions" with
          | some o => pure o
          | none => toAny <$> js%{}
        bridge.renderHtmlInto.callVoid body (← js#"") rOpts
        return true

  let showContent (content : Js.Any) : DomM Bool := do
    if !(← jsIsPresent content) then
      hideContent
      return false
    let behArg ← match ← jsFieldOpt content "behavior" with
      | some b =>
        let _ ← setBehavior b
        pure b
      | none => jsNull
    let anchorVal ← match ← jsFieldOpt content "anchor" with
      | some a => pure a
      | none => jsNull
    let source? := (← jsElementField? content "source") <|> (← Element.fromAny anchorVal)
    let heading ← jsStringField content "heading"
    let headingHref ← jsStringField content "headingHref"
    let headingTitle ← jsStringField content "headingTitle"
    renderSurfaceTitle title heading headingHref headingTitle
    setSource source?
    if !(← renderBodyFrom content false) then
      hideContent
      return false
    setHidden panel false
    positionWith anchorVal behArg
    return true

  let replaceBody (content : Js.Any) : DomM Unit := do
    if !(← jsIsPresent content) then return ()
    if let some b ← jsFieldOpt content "behavior" then
      let _ ← setBehavior b
    renderSurfaceTitle title
      (← jsStringField content "heading")
      (← jsStringField content "headingHref")
      (← jsStringField content "headingTitle")
    if (← jsFieldOpt content "source").isSome || (← jsFieldOpt content "anchor").isSome then
      let src? := (← jsElementField? content "source") <|> (← jsElementField? content "anchor")
      setSource src?
    let _ ← renderBodyFrom content true
    setHidden panel false

  /- Show the preview of `content.previewKey`: its typed content when it has some, else
  its rendered fragment. `content` carries the `showContent` chrome fields and an
  optional `onShown()` callback. A later show or hide supersedes a pending one. -/
  let showPreview (content : Js.Any) : DomM Unit := do
    let key ← jsStringField content "previewKey"
    if key.isEmpty then return ()
    let token ← previewTokenRef.modifyGet fun t => (t + 1, t + 1)
    let isCurrent : DomM Bool := return (← previewTokenRef.get) == token
    let onShown? : Option (Js.Function0 Unit) ← jsFnField? content "onShown"
    let shown : DomM Unit := do if let some fn := onShown? then fn.callVoid
    let anchorVal ← match ← jsFieldOpt content "anchor" with
      | some a => pure a
      | none => jsNull
    let chrome : DomM Unit := do
      renderSurfaceTitle title (← jsStringField content "heading")
        (← jsStringField content "headingHref") (← jsStringField content "headingTitle")
      setSource ((← jsElementField? content "source") <|> (← Element.fromAny anchorVal))
    let showHtml (html : String) : DomM Unit := do
      if !(← isCurrent) || html.isEmpty then return ()
      chrome
      let rOpts ← toAny <$> js%{}
      unmountReact
      bridge.renderHtmlInto.callVoid body (← jsStr html) rOpts
      setHidden panel false
      positionWith anchorVal (← jsNull)
      shown
    resolvePreview key isCurrent
      (fun node _ => do
        chrome
        let root ← match ← reactRootRef.get with
          | some root => pure root
          | none =>
            clearChildren body
            let root ← Lean.Vir.React.Root.createWithPrefix body (← jsStr "vbp-surface-")
            reactRootRef.set (some root)
            pure root
        Lean.Vir.React.Root.render root node
        setHidden panel false
        positionWith anchorVal (← jsNull)
        shown)
      (bridge.resolvePreviewAsync key
        (fun res => do
          if (← jsStringField res "reason") == "semantic-preview-body-missing" then return ()
          showHtml (← if ← jsBoolField res "ok" then jsStringField res "html"
            else jsStringField res "diagnosticHtml"))
        (showHtml (previewMessageHtml "error" "Preview unavailable"
          "The preview cache content could not be loaded. Refresh the page, or rebuild the site if this persists.")))
      showHtml

  let getBehaviorFn ← domFn0 do toAny <$> behaviorToJsObject (← behaviorRef.get)

  jsSet jsSurf "panel" panel
  jsSetOpt jsSurf "eyebrow" eyebrow?
  jsSet jsSurf "title" title
  jsSetOpt jsSurf "headerLabel" headerLabel?
  jsSet jsSurf "body" body
  jsSetOpt jsSurf "closeButton" closeButton?
  jsSet jsSurf "isOpen" (← domFn0 do JsValue.ofBool (!(← isHidden panel)))
  jsSet jsSurf "setBehavior" (← domFn1 fun b => do toAny <$> setBehavior b)
  jsSet jsSurf "setSource" (← domFn1Void fun s => do setSource (← Element.fromAny s))
  jsSet jsSurf "clearChrome" (← domFn0Void (setSource none))
  jsSet jsSurf "hideContent" (← domFn0Void hideContent)
  jsSet jsSurf "hide" (← domFn0Void hideContent)
  jsSet jsSurf "showContent" (← domFn1 fun c => do JsValue.ofBool (← showContent c))
  jsSet jsSurf "replaceBody" (← domFn1Void replaceBody)
  jsSet jsSurf "showPreview" (← domFn1Void showPreview)
  jsSet jsSurf "position" (← domFn2Void positionWith)
  jsSet jsSurf "pointerWithin" (← domFn1 fun (ev : Js.Any) => do
    if !(← jsIsPresent ev) then return ← JsValue.ofBool false
    let some (x, y) ← eventClientXY? (JsHandleView.unsafeCast ev) | return ← JsValue.ofBool false
    JsValue.ofBool ((← readElementRect panel).containsPoint x y))
  jsSet jsSurf "shouldKeepOpen" (← domFn2 fun nextT trig => do
    JsValue.ofBool (← shouldKeepOpen (← Element.fromAny nextT) (← Element.fromAny trig) (some panel)))
  jsSet jsSurf "show" (← domFn3 fun (headingVal payloadVal anchorVal : Js.Any) => do
    let heading ← match ← Js.cast? (target := Js.String) headingVal with
      | some s => pure s
      | none => js#""
    let content ← match ← Js.cast? (target := Js.String) payloadVal with
      | some htmlStr => js%{ "heading" := heading, "anchor" := anchorVal, "html" := htmlStr }
      | none => js%{ "heading" := heading, "anchor" := anchorVal, "payload" := payloadVal }
    JsValue.ofBool (← showContent (toAny content)))
  jsSet jsSurf "bindTriggers" (← domFn1 fun rawOpts => do
    let lc ← bindPreviewTriggers scope rawOpts (defaultPanel? := some panel) (defaultGetBehavior? := some getBehaviorFn)
    jsSet jsSurf "triggerLifecycle" lc
    return toAny lc)
  jsSet jsSurf "bindRepositioner" (← domFn1 fun rawOpts => do
    let lc ← bindPanelRepositioner scope rawOpts (defaultOwner? := some panel)
    jsSet jsSurf "repositionLifecycle" lc
    return lc)
  jsSet jsSurf "bindDismissal" (← domFn1 fun rawOpts => do
    let lc ← bindDismissHandlers scope rawOpts (defaultPanel? := some panel) (defaultCloseButton? := closeButton?)
    jsSet jsSurf "dismissLifecycle" lc
    return toAny lc)

  let _ ← setBehavior (← jsNull)
  registerSurfaceDismisser registry panel closeAction
  return toAny jsSurf

end VersoBlueprint.Vir.PageUi
