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

private def configureCloseButton (closeBtn? : Option Element) (behavior : PanelBehavior) : DomM Unit := do
  let some btn := closeBtn? | return ()
  let pinned := behavior.isPinned
  setHidden btn (!pinned)
  if let some htmlBtn ← HTMLElement.fromElement btn then
    let style ← htmlBtn.getStyle
    if pinned then removeStyleProp style "display"
    else setStyleProp style "display" "none"
    htmlBtn.setTabIndex (if pinned then (0 : Float) else (-1 : Float))
  setAttr btn "aria-hidden" (if pinned then "false" else "true")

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

/-- Run the dismisser registered for `panel`, if any. Returns whether one ran. -/
def dismissSurface (registry : DismissRegistry) (panel : Element) : DomM Bool := do
  for (registered, dismiss) in ← registry.get do
    if ← Js.strictEqual registered panel then
      dismiss
      return true
  return false

/-- Whether `ev` is an Escape that should close a preview panel among `panels`: not
already handled, not part of an input method's composition, not a held key's repeat,
and not owed to a Cast tooltip in one of them. Cast's document listener runs after
ours, so while a panel holds a tooltip, including a pointer hover's, the first Escape
is Cast's. -/
def isDismissEscape (ev : Event) (panels : Array Element) : DomM Bool := do
  let some kb ← KeyboardEvent.fromEvent ev | return false
  if (← JsValue.toString (← kb.getKey)) != "Escape" then return false
  let event := toAny ev
  if (← jsBoolField event "defaultPrevented") || (← jsBoolField event "isComposing") ||
      (← jsBoolField event "repeat") then return false
  for panel in panels do
    if (← querySel panel "[data-verso-hover-popover], [data-verso-hover-anchor]").isSome then return false
  return true

/-- Close a pinned `panel` on Escape or on a press outside it, while `isOpen` holds. A
press inside any preview panel keeps it, since popups opened from it stack on it, as
does a press on a target `keepOpen` names, such as its trigger. `onEscape` runs instead
of `close` for Escape, for an owner that returns focus first. Both listeners belong to
`scope`. -/
def bindPinnedDismissal (scope : DomScope) (panel : Element) (isOpen : DomM Bool)
    (keepOpen : Element → DomM Bool) (close : DomM Unit)
    (onEscape : Option (DomM Unit) := none) : DomM Unit := do
  let doc ← Document.current
  scope.on doc "pointerdown" (capture := true) fun ev => do
    if !(← isOpen) then return ()
    if let some target ← ev.targetOption then
      if (← closestEl target ".bp_preview_panel").isSome then return ()
      if ← keepOpen target then return ()
    close
  scope.on doc "keydown" fun ev => do
    if !(← isOpen) then return ()
    if ← isDismissEscape ev #[panel] then onEscape.getD close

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

/-- What a preview panel shows: a React node (`.inl`), or a rendered HTML fragment
(`.inr`). -/
abbrev PreviewContent := Lean.Vir.React.Node ⊕ String

/-- Unmount the React root in `rootRef`, if there is one. -/
def unmountReactRoot (rootRef : RuntimeRef (Option Lean.Vir.React.Root)) : DomM Unit := do
  if let some root ← rootRef.modifyGet fun root => (root, none) then
    Lean.Vir.React.Root.unmount root

/-- Put `content` in a panel `body`. A React node renders through the root in `rootRef`,
created with `rootPrefix` on first use; a fragment replaces that root and renders with
the host's `renderHtmlInto` and `renderOpts?`. -/
def renderPreviewContent (bridge : HostBridge) (rootRef : RuntimeRef (Option Lean.Vir.React.Root))
    (rootPrefix : String) (body : Element) (content : PreviewContent)
    (renderOpts? : Option Js.Any := none) : DomM Unit := do
  match content with
  | .inl node =>
    let root ← match ← rootRef.get with
      | some existing => pure existing
      | none =>
        clearChildren body
        let created ← Lean.Vir.React.Root.createWithPrefix body (← jsStr rootPrefix)
        rootRef.set (some created)
        pure created
    Lean.Vir.React.Root.render root node
  | .inr html =>
    unmountReactRoot rootRef
    let opts ← match renderOpts? with
      | some o => pure o
      | none => toAny <$> js%{}
    bridge.renderHtmlInto.callVoid body (← jsStr html) opts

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
  placementOpts : PlacementOptions
  boundary? : Option Element
  behaviorRef : RuntimeRef PanelBehavior
  reactRootRef : RuntimeRef (Option Lean.Vir.React.Root)
  reactRootPrefix : String
  /-- Advances whenever the panel's content is replaced or dismissed, so a pending
  request can tell that it was superseded. -/
  requestRef : RuntimeRef Nat
  onClose : DomM Unit

def PreviewSurface.isOpen (s : PreviewSurface) : DomM Bool :=
  return !(← isHidden s.panel)

def PreviewSurface.setBehavior (s : PreviewSurface) (next : PanelBehavior) : DomM PanelBehavior := do
  let cur ← s.behaviorRef.get
  let normalized := PanelBehavior.make next.mode next.placement cur.mode cur.placement
  s.behaviorRef.set normalized
  setAttr s.panel "data-bp-preview-mode" normalized.mode
  setAttr s.panel "data-bp-preview-placement" normalized.placement
  configureCloseButton s.closeButton? normalized
  return normalized

private def PreviewSurface.supersede (s : PreviewSurface) : DomM Nat :=
  s.requestRef.modifyGet fun n => (n + 1, n + 1)

/-- Start a selection before its first lookup. Keep the same check through any
loading message, resolution, and React commit. Only a newer selection, a synchronous
show, or dismissal invalidates it. -/
def PreviewSurface.beginRequest (s : PreviewSurface) : DomM (DomM Bool) := do
  let token ← s.supersede
  return (do return (← s.requestRef.get) == token)

private def PreviewSurface.setSource (s : PreviewSurface) (source? : Option Element) : DomM Unit := do
  setPreviewEyebrow s.eyebrow? source? s.defaultEyebrow
  setPreviewStatus s.status? source?
  if s.headerLabel?.isSome then
    setPreviewHeaderLink s.headerLabel? source?
  else
    setPreviewTitleLabel s.title source?

/-- Set the heading, as a link to `headingHref` with tooltip `headingTitle` when given. -/
private def PreviewSurface.setHeading (s : PreviewSurface) (heading : String)
    (headingHref headingTitle : String := "") : DomM Unit := do
  let href := Informal.BrowserString.trim headingHref
  if href.isEmpty || heading.isEmpty then
    setText s.title heading
    return ()
  let link ← (← Document.current).createElement (← js#"a")
  setAttr link "href" href
  let tooltip := Informal.BrowserString.trim headingTitle
  if !tooltip.isEmpty then setAttr link "title" tooltip
  setText link heading
  s.title.replaceChildren (← js#[NodeOrText.ofNode link])

/-- Hide and empty the panel, superseding any pending request. Runs no owner callback. -/
def PreviewSurface.hideContent (s : PreviewSurface) : DomM Unit := do
  let _ ← s.supersede
  unmountReactRoot s.reactRootRef
  setHidden s.panel true
  setText s.title ""
  clearChildren s.body
  s.setSource none
  s.tracker.untrack s.panel

def PreviewSurface.position (s : PreviewSurface) (anchor? : Option Element) : DomM Unit := do
  let behavior ← s.behaviorRef.get
  match anchor? with
  | some anchor =>
    if behavior.isAnchored then
      let _ ← s.tracker.placeAnchoredPanel s.panel (toAny anchor) s.placementOpts s.boundary?
    else
      s.tracker.untrack s.panel
  | none =>
    s.tracker.untrack s.panel

private def PreviewSurface.renderContent (s : PreviewSurface) (content : PreviewContent)
    (renderOpts? : Option Js.Any) : DomM Unit :=
  renderPreviewContent s.bridge s.reactRootRef s.reactRootPrefix s.body content renderOpts?

/-- Fill the panel with `fill` under `heading`, then open it at `anchor?`. Its chrome
(eyebrow, status, title link) comes from `source?`, else from the anchor. -/
private def PreviewSurface.present (s : PreviewSurface)
    (heading headingHref headingTitle : String) (anchor? : Option Element)
    (fill : DomM Unit) (source? : Option Element := none) : DomM Unit := do
  s.setHeading heading headingHref headingTitle
  s.setSource (source? <|> anchor?)
  fill
  setHidden s.panel false
  s.position anchor?

/-- Present the result of the current request without invalidating its React commit. -/
def PreviewSurface.showResolved (s : PreviewSurface) (heading : String)
    (content : PreviewContent) (anchor? : Option Element)
    (headingHref headingTitle : String := "") : DomM Unit :=
  s.present heading headingHref headingTitle anchor? (s.renderContent content none)

/-- Show a synchronous fragment in place of any pending preview. The panel opens at
`anchor?` and takes its chrome from `source?` when that differs, as a popup opened by
another element does. -/
def PreviewSurface.showHtml (s : PreviewSurface) (heading html : String)
    (anchor? : Option Element) (source? : Option Element := none) : DomM Unit := do
  let _ ← s.supersede
  s.present heading "" "" anchor? (s.renderContent (.inr html) none) source?

/-- Update the current request in place. A relation row supplies its source when
selected, then retains that chrome when the loading message gives way to content. -/
def PreviewSurface.replace (s : PreviewSurface) (heading : String) (content : PreviewContent)
    (source? : Option Element := none) (renderOpts? : Option Js.Any := none) : DomM Unit := do
  s.setHeading heading
  if let some source := source? then
    s.setSource (some source)
  s.renderContent content renderOpts?
  setHidden s.panel false

/-- Show a preview key's content, as `TypedPreviews.resolve` does:
`(key, isCurrent, display content title)`. -/
abbrev PreviewResolver :=
  String → DomM Bool → (PreviewContent → String → DomM Unit) → DomM Unit

/-- Open the panel on the preview of `key` once `resolve` has it, unless the content is
replaced or dismissed first, then run `onShown`. -/
def PreviewSurface.showPreview (s : PreviewSurface) (resolve : PreviewResolver) (key : String)
    (heading : String) (anchor? : Option Element)
    (headingHref headingTitle : String := "") (onShown : DomM Unit := pure ()) : DomM Unit := do
  let isCurrent ← s.beginRequest
  resolve key isCurrent fun content _ => do
    s.showResolved heading content anchor? headingHref headingTitle
    onShown

/-- Wrap the `.bp_preview_panel` shell `panel` in a surface. Closing it runs `onClose?`, or
hides it and then runs `onHide`; `hidePreviewSurfaces` closes it the same way. -/
def createPreviewSurface
    (bridge : HostBridge) (tracker : PlacementTracker) (registry : DismissRegistry)
    (scope : DomScope) (panel : Element)
    (titleSelector : String := ".bp_preview_panel_title")
    (headerLabelSelector : String := "")
    (bodySelector : String := ".bp_preview_panel_body")
    (defaultBehavior : PanelBehavior := {})
    (placementOpts : PlacementOptions := { vertical := true, margin := (12 : Float), offset := (10 : Float) })
    (boundary? : Option Element := none)
    (onClose? : Option (DomM Unit) := none)
    (onHide : DomM Unit := pure ()) : DomM (Option PreviewSurface) := do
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
  let requestRef ← RuntimeRef.new (0 : Nat)
  let panelId ← getAttrTrimmed panel "id"
  let reactRootPrefix := if panelId.isEmpty then "vbp-panel-" else s!"vbp-{panelId}-"
  let surfaceRef ← RuntimeRef.new (none : Option PreviewSurface)
  let dismissAction : DomM Unit := do
    match onClose? with
    | some cb => cb
    | none =>
      if let some surf ← surfaceRef.get then
        surf.hideContent
        onHide
  let surf : PreviewSurface := {
    bridge, tracker, panel, eyebrow?, status?, title, headerLabel?, body, closeButton?
    defaultEyebrow, placementOpts, boundary?, behaviorRef, reactRootRef, reactRootPrefix
    requestRef, onClose := dismissAction
  }
  surfaceRef.set (some surf)
  let _ ← surf.setBehavior initialBehavior
  -- A shell may outlive its controller. Release its close handler with the owner.
  if let some btn := closeButton? then
    scope.on btn "click" fun ev => do
      unless (← behaviorRef.get).isPinned do return ()
      ev.preventDefault
      ev.stopPropagation
      dismissAction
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

/-- The browser API's `createPreviewSurface(options)`, used by `graph.mjs`: a
`PreviewSurface` on a `createPreviewPanel` shell (`options.panel`) that the page scope
hides on teardown. `options.defaults` gives its `{mode, placement}`, `side`, `margin`,
`offset` and `boundary` its placement, and `onHide(surface)` runs after it is closed.
`show(heading, content, anchor)` passes `content` to `options.renderBody(body, content,
surface)` when given and otherwise renders it as HTML; `showPreview({previewKey, heading,
headingHref, headingTitle, anchor, onShown})` shows a preview key through `resolvePreview`. -/
def createExternalSurface
    (bridge : HostBridge) (tracker : PlacementTracker) (registry : DismissRegistry)
    (scope : DomScope) (resolvePreview : PreviewResolver) (opts : Js.Any) : DomM Js.Any := do
  let some panel ← jsElementField? opts "panel"
    | return ← jsNull
  let defaultBehavior ← match ← jsFieldOpt opts "defaults" with
    | some d => pure (PanelBehavior.make (← jsStringField d "mode") (← jsStringField d "placement"))
    | none => pure {}
  let (placementOpts, boundary?) ← readPlacementOptions opts { margin := (12 : Float), offset := (10 : Float) }
  let renderBody? : Option (Js.Function3 Element Js.Any Js.Any Unit) ← jsFnField? opts "renderBody"
  let onHide? : Option (Js.Function1 Js.Any Unit) ← jsFnField? opts "onHide"
  let jsSurf ← Js.Object.empty
  let some s ← createPreviewSurface bridge tracker registry scope panel
      (defaultBehavior := defaultBehavior) (placementOpts := placementOpts) (boundary? := boundary?)
      (onHide := if let some fn := onHide? then fn.callVoid (toAny jsSurf) else pure ())
    | return ← jsNull
  -- Page teardown hides the panel without running the page script's callbacks.
  scope.addDisposer s.hideContent

  let publishBehavior (b : PanelBehavior) : DomM Js.Object := do
    let obj ← behaviorToJsObject b
    jsSet jsSurf "behavior" obj
    return obj
  let setBehavior (arg : Js.Any) : DomM Js.Object := do
    let next : PanelBehavior ←
      if ← jsIsPresent arg then
        pure { mode := ← jsStringField arg "mode", placement := ← jsStringField arg "placement" }
      else
        s.behaviorRef.get
    publishBehavior (← s.setBehavior next)

  let showFilled (headingVal content anchorVal : Js.Any) : DomM Unit := do
    let heading ← match ← Js.cast? (target := Js.String) headingVal with
      | some h => JsValue.toString h
      | none => pure ""
    let anchor? ← Element.fromAny anchorVal
    match renderBody? with
    | some render =>
      let _ ← s.supersede
      s.present heading "" "" anchor? do
        unmountReactRoot s.reactRootRef
        render.callVoid s.body content (toAny jsSurf)
    | none =>
      let html ← match ← Js.cast? (target := Js.String) content with
        | some h => JsValue.toString h
        | none => pure ""
      s.showHtml heading html anchor?

  let showPreview (content : Js.Any) : DomM Unit := do
    let key ← jsStringField content "previewKey"
    if key.isEmpty then return ()
    let onShown? : Option (Js.Function0 Unit) ← jsFnField? content "onShown"
    s.showPreview resolvePreview key (← jsStringField content "heading")
      (← jsElementField? content "anchor")
      (headingHref := ← jsStringField content "headingHref")
      (headingTitle := ← jsStringField content "headingTitle")
      (onShown := if let some fn := onShown? then fn.callVoid else pure ())

  let getBehaviorFn ← domFn0 do toAny <$> behaviorToJsObject (← s.behaviorRef.get)

  jsSet jsSurf "panel" panel
  jsSet jsSurf "setBehavior" (← domFn1 fun b => do toAny <$> setBehavior b)
  jsSet jsSurf "show" (← domFn3Void showFilled)
  jsSet jsSurf "showPreview" (← domFn1Void showPreview)
  jsSet jsSurf "hide" (← domFn0Void s.onClose)
  jsSet jsSurf "position" (← domFn1Void fun a => do s.position (← Element.fromAny a))
  jsSet jsSurf "bindTriggers" (← domFn1 fun rawOpts => do
    toAny <$> bindPreviewTriggers scope rawOpts (defaultPanel? := some panel)
      (defaultGetBehavior? := some getBehaviorFn))
  jsSet jsSurf "bindRepositioner" (← domFn1 fun rawOpts =>
    bindPanelRepositioner scope rawOpts (defaultOwner? := some panel))
  jsSet jsSurf "bindDismissal" (← domFn1 fun rawOpts => do
    toAny <$> bindDismissHandlers scope rawOpts (defaultPanel? := some panel))
  let _ ← publishBehavior (← s.behaviorRef.get)
  return toAny jsSurf

end VersoBlueprint.Vir.PageUi
