/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintRuntime.PopupState
public import VersoBlueprintVir.PageUi.Placement

public section

/-!
Shared preview panel shell construction, slot management, diagnostic markup,
and `hidePreviewSurfaces` dismissal registry in `DomM`.

Replaces `src/VersoBlueprint/Commands/preview-runtime-surface.mjs`.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupPlacement
open VersoBlueprint.Runtime.PopupState

/-- Build the shared Blueprint preview panel DOM shell (`<aside class="bp_preview_panel ...">`). -/
def createPreviewPanel
    (id roleClass eyebrowText closeLabel mode placement : String)
    (parent? : Option (Js Element)) (append : Bool) : DomM (Js Element) := do
  let doc ← Document.current
  let panel ← Document.createElement doc (← jsStr "aside")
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
  let _ ← Element.appendChild titleLine status
  let title ← createEl doc "div" "bp_preview_panel_title"
  let _ ← Element.appendChild titleLine title
  let label ← createEl doc "a" "bp_preview_panel_label"
  setHidden label true
  let _ ← Element.appendChild titleLine label

  let _ ← Element.appendChild heading eyebrow
  let _ ← Element.appendChild heading titleLine

  let close ← createEl doc "button" "bp_preview_panel_close"
  setAttr close "type" "button"
  setAttr close "aria-label" (if closeLabel.isEmpty then "Close preview" else closeLabel)

  let svgNs ← jsNullStr "http://www.w3.org/2000/svg"
  let svg ← Document.createElementNS doc svgNs (← jsStr "svg")
  setAttr svg "viewBox" "0 0 16 16"
  setAttr svg "width" "16"
  setAttr svg "height" "16"
  setAttr svg "aria-hidden" "true"
  setAttr svg "focusable" "false"
  let path ← Document.createElementNS doc svgNs (← jsStr "path")
  setAttr path "d" "M4 4l8 8M12 4l-8 8"
  let _ ← Element.appendChild svg path
  let _ ← Element.appendChild close svg

  let _ ← Element.appendChild header heading
  let _ ← Element.appendChild header close
  let _ ← Element.appendChild panel header

  let body ← createEl doc "div" "bp_preview_panel_body"
  let _ ← Element.appendChild panel body

  let footer ← createEl doc "div" "bp_preview_panel_footer"
  setHidden footer true
  let _ ← Element.appendChild panel footer

  if append then
    let targetParent? ← match parent? with
      | some p => pure (some p)
      | none => pure ((Js.Nullable.toOption (← Document.getBody doc)).map HTMLElement.toElement)
    if let some parent := targetParent? then
      let _ ← Element.appendChild parent panel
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

def setPreviewEyebrow (eyebrow? : Option (Js Element))
    (source? : Option (Js Element)) (fallback : String) : DomM Unit := do
  let some eyebrow := eyebrow? | return ()
  let fromSource ← match source? with
    | some src => getAttrTrimmed src "data-bp-preview-eyebrow"
    | none => pure ""
  let text := if !fromSource.isEmpty then fromSource else fallback
  setText eyebrow text
  setHidden eyebrow text.isEmpty

def setPreviewStatus (status? : Option (Js Element))
    (source? : Option (Js Element)) : DomM Unit := do
  let some status := status? | return ()
  let (symbol, suffix) ← match source? with
    | some src =>
      pure (← getAttrTrimmed src "data-bp-preview-status-symbol",
            ← getAttrTrimmed src "data-bp-preview-status-class")
    | none => pure ("", "")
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
    let _ ← Element.appendChild status mark
  setHidden status symbol.isEmpty

def setPreviewHeaderLink (label? : Option (Js Element))
    (source? : Option (Js Element)) : DomM Unit := do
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

def configureCloseButton (bridge : HostBridge) (closeBtn? : Option (Js Element))
    (onClose : DomM Unit) (behavior : PanelBehavior) : DomM Unit := do
  let some btn := closeBtn? | return ()
  let pinned := behavior.isPinned
  setHidden btn (!pinned)
  if let some styleTarget ← ElementCSSInlineStyle.fromElement btn then
    let style ← ElementCSSInlineStyle.getStyle styleTarget
    if pinned then removeStyleProp style "display"
    else setStyleProp style "display" "none"
  setAttr btn "aria-hidden" (if pinned then "false" else "true")
  Js.Function.call2Void bridge.setTabIndex btn (← JsValue.ofFloat (if pinned then (0 : Float) else (-1 : Float)))
  if !pinned then return ()
  if (← getAttr btn "data-bp-bound") == "1" then return ()
  setAttr btn "data-bp-bound" "1"
  let listener ← EventListener.ofLean fun ev => do
    Event.preventDefault ev
    Event.stopPropagation ev
    onClose
  Element.addEventListener btn (← jsStr "click") listener

/-- Registry of surface dismiss callbacks so `hidePreviewSurfaces` cancels even hidden pending popups. -/
abbrev DismissRegistry := RuntimeRef (Array (Js Element × DomM Unit))

def registerSurfaceDismisser (registry : DismissRegistry) (panel : Js Element)
    (dismiss : DomM Unit) : DomM Unit := do
  let entries ← registry.get
  let mut updated : Array (Js Element × DomM Unit) := Array.mkEmpty (entries.size + 1)
  let mut replaced := false
  for (p, fn) in entries do
    if ← sameElement p panel then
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
    (root? : Option (Js Element) := none) : DomM Unit := do
  let dismissEntries ← registry.get
  let hideOne (panel : Js Element) : DomM Unit := do
    let mut handled := false
    for (regPanel, dismiss) in dismissEntries do
      if ← sameElement regPanel panel then
        dismiss
        handled := true
        break
    if !handled then
      setHidden panel true
    tracker.untrack panel
  let panels ← match root? with
    | some root => do
      let mut arr : Array (Js Element) := #[]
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
  panel : Js Element
  eyebrow? : Option (Js Element)
  status? : Option (Js Element)
  title : Js Element
  headerLabel? : Option (Js Element)
  body : Js Element
  footer? : Option (Js Element)
  closeButton? : Option (Js Element)
  defaultEyebrow : String
  footerHtmlAttr : String
  defaultBehavior : PanelBehavior
  placementOpts : PlacementOptions
  behaviorRef : RuntimeRef PanelBehavior
  onClose : DomM Unit

def PreviewSurface.isOpen (s : PreviewSurface) : DomM Bool :=
  return !(← isHidden s.panel)

def PreviewSurface.setBehavior (s : PreviewSurface) (next : PanelBehavior) : DomM PanelBehavior := do
  let cur ← s.behaviorRef.get
  let normalized := PanelBehavior.make next.mode next.placement cur.mode cur.placement
  s.behaviorRef.set normalized
  setAttr s.panel "data-bp-preview-mode" normalized.mode
  setAttr s.panel "data-bp-preview-placement" normalized.placement
  configureCloseButton s.bridge s.closeButton? s.onClose normalized
  return normalized

def PreviewSurface.setFooterSource (s : PreviewSurface) (source? : Option (Js Element)) : DomM Unit := do
  let some footer := s.footer? | return ()
  if s.footerHtmlAttr.isEmpty then return ()
  let footerHtml ← match source? with
    | some src => getAttrTrimmed src s.footerHtmlAttr
    | none => pure ""
  if !footerHtml.isEmpty then
    let emptyOpts ← Js.Object.empty
    Js.Function.call3Void s.bridge.renderHtmlInto footer (← jsStr footerHtml) (toAny emptyOpts)
    setHidden footer false
  else
    clearChildren footer
    setHidden footer true

def PreviewSurface.setSource (s : PreviewSurface) (source? : Option (Js Element)) : DomM Unit := do
  setPreviewEyebrow s.eyebrow? source? s.defaultEyebrow
  setPreviewStatus s.status? source?
  setPreviewHeaderLink s.headerLabel? source?
  s.setFooterSource source?

def PreviewSurface.clearChrome (s : PreviewSurface) : DomM Unit :=
  s.setSource none

def PreviewSurface.hideContent (s : PreviewSurface) : DomM Unit := do
  setHidden s.panel true
  setText s.title ""
  clearChildren s.body
  s.clearChrome
  s.tracker.untrack s.panel

def PreviewSurface.position (s : PreviewSurface) (anchor? : Option (Js Element))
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
    (anchor? : Option (Js Element))
    (source? : Option (Js Element) := none)
    (behavior? : Option PanelBehavior := none)
    (renderOpts? : Option Js.Any := none) : DomM Bool := do
  let behavior ← match behavior? with
    | some b => s.setBehavior b
    | none => s.behaviorRef.get
  if html.isEmpty then
    s.hideContent
    return false
  setText s.title heading
  s.setSource (source? <|> anchor?)
  let opts ← match renderOpts? with
    | some o => pure o
    | none => toAny <$> Js.Object.empty
  Js.Function.call3Void s.bridge.renderHtmlInto s.body (← jsStr html) opts
  setHidden s.panel false
  s.position anchor? (some behavior)
  return true

def PreviewSurface.replaceBody (s : PreviewSurface)
    (heading html : String)
    (source? : Option (Js Element) := none)
    (updateSource : Bool := false)
    (renderOpts? : Option Js.Any := none) : DomM Unit := do
  setText s.title heading
  if updateSource then
    s.setSource source?
  let opts ← match renderOpts? with
    | some o => pure o
    | none => toAny <$> Js.Object.empty
  Js.Function.call3Void s.bridge.renderHtmlInto s.body (← jsStr html) opts
  setHidden s.panel false

def createPreviewSurface
    (bridge : HostBridge) (tracker : PlacementTracker) (registry : DismissRegistry)
    (panel : Js Element)
    (titleSelector : String := ".bp_preview_panel_title")
    (headerLabelSelector : String := ".bp_preview_panel_label")
    (bodySelector : String := ".bp_preview_panel_body")
    (footerHtmlAttr : String := "")
    (defaultBehavior : PanelBehavior := {})
    (placementOpts : PlacementOptions := { vertical := true, margin := (12 : Float), offset := (10 : Float) })
    (onClose? : Option (DomM Unit) := none) : DomM (Option PreviewSurface) := do
  let some title ← querySel panel titleSelector | return none
  let some body ← querySel panel bodySelector | return none
  let eyebrow? ← querySel panel ".bp_preview_panel_eyebrow"
  let status? ← querySel panel ".bp_preview_panel_status"
  let headerLabel? ← querySel panel headerLabelSelector
  let footer? ← querySel panel ".bp_preview_panel_footer"
  let closeButton? ← querySel panel ".bp_preview_panel_close"
  let defaultEyebrow ← match eyebrow? with
    | some eb => getTextTrimmed eb
    | none => pure ""
  let rawMode ← getAttrTrimmed panel "data-bp-preview-mode"
  let rawPlacement ← getAttrTrimmed panel "data-bp-preview-placement"
  let initialBehavior := PanelBehavior.make rawMode rawPlacement defaultBehavior.mode defaultBehavior.placement
  let behaviorRef ← RuntimeRef.new initialBehavior
  let surfaceRef ← RuntimeRef.new (none : Option PreviewSurface)
  let dismissAction : DomM Unit := do
    match onClose? with
    | some cb => cb
    | none =>
      if let some surf ← surfaceRef.get then
        surf.hideContent
  let surf : PreviewSurface := {
    bridge, tracker, panel, eyebrow?, status?, title, headerLabel?, body, footer?, closeButton?
    defaultEyebrow, footerHtmlAttr, defaultBehavior, placementOpts, behaviorRef
    onClose := dismissAction
  }
  surfaceRef.set (some surf)
  let _ ← surf.setBehavior initialBehavior
  registerSurfaceDismisser registry panel dismissAction
  return some surf

end VersoBlueprint.Vir.PageUi
