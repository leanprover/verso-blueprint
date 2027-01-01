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
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open scoped Lean.Vir.Js
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupPlacement
open VersoBlueprint.Runtime.PopupState

/-- The panel and the elements the surface updates. A relation panel directs
title and body updates to its selected row, keeping the outer list intact. -/
structure PreviewPanel where
  panel : Element
  heading : Element
  eyebrow : Element
  status : Element
  title : Element
  body : Element
  closeButton : Element
  headerLabel? : Option Element := none
  defaultEyebrow : String
  reactRootPrefix : String

def setPanelRole (panel : Element) (roleClass : String) : DomM Unit := do
  let panelClass :=
    if roleClass.isEmpty then "bp_preview_panel" else s!"bp_preview_panel {roleClass}"
  setAttr panel "class" panelClass

/-- All shells, including the two inline panels, belong to their page mount. -/
def createPreviewPanel (scope : DomScope) (roleClass : String)
    (id : String := "") (eyebrowText : String := "") (closeLabel : String := "")
    (parent? : Option Element := none) : DomM PreviewPanel := do
  let doc ← Document.current
  let panel ← doc.createElement (← js#"aside")
  if !id.isEmpty then setAttr panel "id" id
  setPanelRole panel roleClass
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

  scope.addDisposer panel.remove
  match parent? with
  | some parent => let _ ← parent.appendChild panel
  | none =>
    if let some bodyEl := Js.Nullable.toOption (← doc.getBody) then
      let _ ← bodyEl.appendChild panel
  return {
    panel, heading, eyebrow, status, title, body
    closeButton := close
    defaultEyebrow := Informal.BrowserString.trim eyebrowText
    reactRootPrefix := if id.isEmpty then "vbp-panel-" else s!"vbp-{id}-"
  }

/-- Render a loading or diagnostic message for a preview panel. -/
def previewMessageHtml (kind title detail : String) : String :=
  let head :=
    s!"<div class=\"bp_preview_message\" data-bp-preview-message=\"{escapeHtml kind}\">" ++
    s!"<div class=\"bp_preview_message_title\">{escapeHtml title}</div>"
  let body :=
    if detail.isEmpty then ""
    else s!"<div class=\"bp_preview_message_detail\">{escapeHtml detail}</div>"
  head ++ body ++ "</div>"

private def setPreviewEyebrow (eyebrow : Element)
    (source? : Option Element) (fallback : String) : DomM Unit := do
  let fromSource ← match source? with
    | some src => getAttrTrimmed src "data-bp-preview-eyebrow"
    | none => pure ""
  let text := if !fromSource.isEmpty then fromSource else fallback
  setText eyebrow text
  setHidden eyebrow text.isEmpty

private def setPreviewStatus (status : Element)
    (source? : Option Element) : DomM Unit := do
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

private def previewHeader (source? : Option Element) : DomM (String × String) := do
  let some src := source? | return ("", "")
  let label ← getAttrTrimmed src "data-bp-preview-header-label"
  let href ← getAttrTrimmed src "data-bp-preview-header-href"
  return (label, href)

private def setHeaderDestination (link : Element) (source? : Option Element) (href : String) :
    DomM Unit := do
  -- Slides needs the original URL and fragment ownership on a second
  -- hydration. Only copy navigation, never the source's presentation.
  let navigation := ["target", "rel", "data-bp-slide-link", "data-bp-slide-href", "data-bp-site-fragment"]
  for attr in navigation do removeAttr link attr
  if href.isEmpty then return ← removeAttr link "href"
  setAttr link "href" href
  let some src := source? | return ()
  let some anchor ← querySel src ":scope > a[data-bp-slide-href]" | return ()
  unless (← getAttrTrimmed anchor "data-bp-slide-href") == href do return ()
  for attr in "href" :: navigation do
    let name ← JsValue.ofString attr
    if let some value := Js.Nullable.toOption (← anchor.getAttribute name) then
      link.setAttribute name value

private def setPreviewTitleLabel (titleEl : @& Element) (source? : Option Element) : DomM Unit := do
  let (label, href) ← previewHeader source?
  if !label.isEmpty then setAttr titleEl "title" label
  else removeAttr titleEl "title"
  let text ← JsValue.toString (← titleEl.getTextContent)
  if href.isEmpty || text.isEmpty then return ()
  if (← querySel titleEl "a").isSome then return ()
  let doc ← Document.current
  let link ← doc.createElement (← js#"a")
  setHeaderDestination link source? href
  setText link text
  titleEl.replaceChildren (← js#[link])

private def setPreviewHeaderLink (label : Element)
    (source? : Option Element) : DomM Unit := do
  let (text, href) ← previewHeader source?
  setText label text
  setHeaderDestination label source? (if text.isEmpty then "" else href)
  setHidden label text.isEmpty

/-- All mounted surfaces participate, even during a DOM move or a pending load. -/
abbrev DismissRegistry := RuntimeRef (Array (DomM Unit))

def hidePreviewSurfaces (registry : DismissRegistry) : DomM Unit := do
  runCleanups (← registry.get)

/-- Diagnostics render like fragments, but a new demand can retry them
without consulting the DOM or parsing the message HTML. -/
inductive PreviewContent where
  | react (node : Lean.Vir.React.Node)
  | html (fragment : String)
  | failure (message : String)

/-- Unmount the React root in `rootRef`, if there is one. -/
def unmountReactRoot (rootRef : RuntimeRef (Option Lean.Vir.React.Root)) : DomM Unit := do
  if let some root ← rootRef.modifyGet fun root => (root, none) then
    Lean.Vir.React.Root.unmount root

/-- A panel with its presentation state and dismissal behavior. -/
structure PreviewSurface extends PreviewPanel where
  bridge : HostBridge
  geometry : PanelGeometry
  placementOpts : PlacementOptions
  boundary? : Option Element
  behaviorRef : RuntimeRef PanelBehavior
  reactRootRef : RuntimeRef (Option Lean.Vir.React.Root)
  /-- Advances whenever the panel's content is replaced or dismissed, so a pending
  request can tell that it was superseded. -/
  requestRef : RuntimeRef Nat
  dismissal : PanelDismissal
  onClose? : Option (DomM Unit)
  closeOnDetach : Bool
  onHide : DomM Unit

def PreviewSurface.setBehavior (s : PreviewSurface) (next : PanelBehavior) : DomM Unit := do
  if (← s.behaviorRef.get).isAnchored && !next.isAnchored then s.geometry.clear s.panel
  s.behaviorRef.set next
  setAttr s.panel "data-bp-preview-mode" next.mode
  setAttr s.panel "data-bp-preview-placement" next.placement
  setHidden s.closeButton (!next.isPinned)

private def PreviewSurface.supersede (s : PreviewSurface) : DomM Nat :=
  s.requestRef.modifyGet fun n => (n + 1, n + 1)

private def PreviewSurface.isCurrent (s : PreviewSurface) (token : Nat) : DomM Bool := do
  if ← s.bridge.scope.signal.aborted then return false
  return (← s.requestRef.get) == token

/-- Start a selection before its first lookup. Keep the same check through any
loading message, resolution, and React commit. Only a newer selection, a synchronous
show, or dismissal invalidates it. -/
def PreviewSurface.beginRequest (s : PreviewSurface) : DomM (DomM Bool) := do
  let token ← s.supersede
  return s.isCurrent token

private def PreviewSurface.setSource (s : PreviewSurface) (source? : Option Element) : DomM Unit := do
  setPreviewEyebrow s.eyebrow source? s.defaultEyebrow
  setPreviewStatus s.status source?
  if let some label := s.headerLabel? then
    setPreviewHeaderLink label source?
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
  s.title.replaceChildren (← js#[link])

/-- Hide and empty the panel, superseding any pending request. Runs no owner callback. -/
def PreviewSurface.hideContent (s : PreviewSurface) : DomM Unit := do
  s.dismissal.remove
  let _ ← s.supersede
  unmountReactRoot s.reactRootRef
  setHidden s.panel true
  setText s.title ""
  clearChildren s.body
  s.setSource none
  s.geometry.clear s.panel

def PreviewSurface.close (s : PreviewSurface) : DomM Unit := do
  match s.onClose? with
  | some close => close
  | none =>
    s.hideContent
    s.onHide

/-- An owner can arm early to let Escape cancel a pending first load. Child
panels join on display so Escape still closes the parent during that wait. -/
def PreviewSurface.armDismissal (s : PreviewSurface) : DomM Unit :=
  s.dismissal.openPanel s.close

def PreviewSurface.position (s : PreviewSurface) (anchor? : Option Element) : DomM Unit := do
  let anchored := (← s.behaviorRef.get).isAnchored && !(← isHidden s.panel)
  s.geometry.place s.panel (if anchored then anchor? else none) s.placementOpts s.boundary?
    (if s.closeOnDetach then s.close else pure ())

/-- Reuse the surface's React root for typed content and unmount it before inserting
a generated fragment. A transient relation status needs no hydration. -/
private def PreviewSurface.renderContent (s : PreviewSurface) (content : PreviewContent)
    (hydrateHtml : Bool := true) : DomM Unit := do
  match content with
  | .react node =>
    let root ← match ← s.reactRootRef.get with
      | some existing => pure existing
      | none =>
        clearChildren s.body
        let created ← Lean.Vir.React.Root.createWithPrefix s.body (← jsStr s.reactRootPrefix)
        s.reactRootRef.set (some created)
        pure created
    Lean.Vir.React.Root.render root node
  | .html html | .failure html =>
    unmountReactRoot s.reactRootRef
    if html.isEmpty then return ← clearChildren s.body
    s.body.setInnerHTML (← jsStr html)
    if hydrateHtml then s.bridge.hydrate.callVoid s.body (← JsValue.ofBool true)

/-- A renderer or hydrator can synchronously hide, replace or dispose the panel.
Only the request that survived the callback may publish its content. -/
private def PreviewSurface.fillCurrent (s : PreviewSurface) (fill : DomM Unit) : DomM Bool := do
  let token ← s.requestRef.get
  fill
  s.isCurrent token

/-- Fill the panel with `fill` under `heading`, then open it at `anchor?`. -/
private def PreviewSurface.present (s : PreviewSurface)
    (heading headingHref headingTitle : String) (anchor? : Option Element)
    (fill : DomM Unit) : DomM Unit := do
  s.setHeading heading headingHref headingTitle
  s.setSource anchor?
  unless ← s.fillCurrent fill do return ()
  s.armDismissal
  setHidden s.panel false
  s.position anchor?

/-- Present the result of the current request without invalidating its React commit. -/
def PreviewSurface.showResolved (s : PreviewSurface) (heading : String)
    (content : PreviewContent) (anchor? : Option Element)
    (headingHref headingTitle : String := "") : DomM Unit :=
  s.present heading headingHref headingTitle anchor? (s.renderContent content)

/-- Show a synchronous fragment in place of any pending preview. -/
def PreviewSurface.showHtml (s : PreviewSurface) (heading html : String)
    (anchor? : Option Element) : DomM Unit := do
  let _ ← s.supersede
  s.showResolved heading (.html html) anchor?

/-- Render a local template or a graph group directly into the body. -/
def PreviewSurface.showCustom (s : PreviewSurface) (heading : String) (anchor? : Option Element)
    (render : Element → DomM Unit) : DomM Unit := do
  let _ ← s.supersede
  s.present heading "" "" anchor? do
    unmountReactRoot s.reactRootRef
    render s.body

/-- Update the current request in place. A relation row supplies its source when
selected, then retains that chrome when the loading message gives way to content. -/
def PreviewSurface.replace (s : PreviewSurface) (heading : String) (content : PreviewContent)
    (source? : Option Element := none) (hydrateHtml : Bool := true) : DomM Unit := do
  s.setHeading heading
  if let some source := source? then
    s.setSource (some source)
  unless ← s.fillCurrent (s.renderContent content hydrateHtml) do return ()
  setHidden s.panel false

/-- Attach behavior to the elements returned by the builder. -/
def createPreviewSurface
    (bridge : HostBridge) (registry : DismissRegistry) (shell : PreviewPanel)
    (behavior : PanelBehavior := {})
    (placementOpts : PlacementOptions := previewPlacement)
    (boundary? : Option Element := none)
    (trigger : DomM (Option Element) := pure none)
    (dismissOnOutside : Bool := true)
    (onClose? : Option (DomM Unit) := none)
    (closeOnDetach : Bool := false)
    (onHide : DomM Unit := pure ()) : DomM PreviewSurface := do
  let behaviorRef ← RuntimeRef.new behavior
  let reactRootRef ← RuntimeRef.new (none : Option Lean.Vir.React.Root)
  let requestRef ← RuntimeRef.new (0 : Nat)
  let surf : PreviewSurface := {
    toPreviewPanel := shell
    geometry := ← bridge.scope.panelGeometry
    bridge, placementOpts, boundary?, behaviorRef, reactRootRef
    requestRef, onClose?, closeOnDetach, onHide
    dismissal := ← bridge.scope.panelDismissal shell.panel trigger dismissOnOutside
  }
  -- Unmount even a partially initialized surface, without calling the owner's
  -- interactive close handler or restoring focus into a page being retired.
  bridge.scope.addDisposer surf.hideContent
  surf.setBehavior behavior
  bridge.scope.on shell.closeButton "click" fun ev => do
    unless (← behaviorRef.get).isPinned do return ()
    ev.preventDefault
    ev.stopPropagation
    surf.close
  registry.modify (·.push surf.close)
  return surf

end VersoBlueprint.Vir.PageUi
