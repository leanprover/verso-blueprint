/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.PageUi.Surface
public import VersoBlueprintVir.PageUi.TypedPopup

public section

/-!
Inline preview popups (main + child panels) implemented directly in Lean `DomM`
with event delegation on `document`. Each panel has its own hide timer and
request token. The page scope owns the pair.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open scoped Lean.Vir.Js
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupPlacement
open VersoBlueprint.Runtime.PopupState

def inlineTriggerSelector : String :=
  ".bp_inline_preview_ref[data-bp-preview-id]"

private def hostPolicies : Array (String × String) := #[
  (".bp_relation_panel", "relation"),
  (".bp_graph_preview", "graph"),
  (".bp_group_hover_preview", "graph-group")
]

private def getOrCreateInlinePanel (id roleClass : String) : DomM Element := do
  let doc ← Document.current
  match Js.Nullable.toOption (← doc.getElementById (← jsStr id)) with
  | some existing => return existing
  | none =>
    createPreviewPanel id roleClass "" "Close inline preview" "hover" "anchored" none true

/-- A stable sibling of the scrolling body, reused when the page UI remounts. -/
private def inlinePreviews (page : PreviewData) (panel : Element) : DomM TypedPreviews := do
  let layer ← match ← querySel panel ":scope > .bp_preview_panel_portal" with
    | some existing => pure existing
    | none =>
      let layer ← createEl (← Document.current) "div" "bp_preview_panel_portal"
      let _ ← panel.appendChild layer
      pure layer
  page.forPortal (some layer)

private def setInlinePreviewHost (panel trigger : @& Element) : DomM Unit := do
  for (selector, kind) in hostPolicies do
    if (← closestEl trigger selector).isSome then
      setAttr panel "data-bp-inline-host" kind
      return ()
  removeAttr panel "data-bp-inline-host"

private def resolveInlineTrigger (ev : @& Event) : DomM (Option Element) := do
  match ← eventTarget? ev with
  | none => return none
  | some target =>
    if ← matchesSel target inlineTriggerSelector then return some target
    closestEl target inlineTriggerSelector

private def isPanelHoverOrFocus (panel : @& Element) : DomM Bool := do
  if ← matchesSel panel ":hover" then return true
  matchesSel panel ":focus-within"

private structure InlineCtx where
  activeTriggerRef : RuntimeRef (Option Element)
  childActiveTriggerRef : RuntimeRef (Option Element)
  mainHide : HideTimer
  childHide : HideTimer
  mainSurfaceRef : RuntimeRef (Option PreviewSurface)
  childSurfaceRef : RuntimeRef (Option PreviewSurface)
  main : TypedPreviews
  child : TypedPreviews

private def InlineCtx.hideChild (ctx : InlineCtx) : DomM Unit := do
  ctx.childHide.cancel
  ctx.childActiveTriggerRef.set none
  if let some childSurf ← ctx.childSurfaceRef.get then
    childSurf.hideContent

private def InlineCtx.hideMain (ctx : InlineCtx) : DomM Unit := do
  ctx.mainHide.cancel
  ctx.hideChild
  ctx.activeTriggerRef.set none
  if let some mainSurf ← ctx.mainSurfaceRef.get then
    mainSurf.hideContent
    removeAttr mainSurf.panel "data-bp-inline-host"

private def InlineCtx.triggerInsidePanels (ctx : InlineCtx) (trigger : @& Element) : DomM Bool := do
  if let some mainSurf ← ctx.mainSurfaceRef.get then
    if ← elContains mainSurf.panel trigger then return true
  if let some childSurf ← ctx.childSurfaceRef.get then
    if ← elContains childSurf.panel trigger then return true
  return false

private def applyBindingHighlight (panel : @& Element) (binding : String) (active : Bool) :
    DomM Unit := do
  if binding.isEmpty then return ()
  let tokens ← querySelAllArray panel "[data-binding]"
  for tok in tokens do
    if (← getAttr tok "data-binding") == binding then
      let cl ← tok.getClassList
      if active then
        cl.add (← jsStr "binding-hl")
      else
        cl.remove (← jsStr "binding-hl")

private def bindPanelTokenHover (scope : DomScope) (panel : Element) : DomM Unit := do
  -- Keep Cast from reopening an uncovered token during the same dismissal.
  scope.on panel "mouseover" (capture := true) fun ev => do
    if let some target ← eventTarget? ev then
      if (← closestEl target "[data-verso-token-index]").isSome then
        if ← isDismissalTransfer ev then ev.stopPropagation
  scope.on panel "mouseover" fun ev => do
    if let some target ← eventTarget? ev then
      if let some tok ← closestEl target ".hl.lean .token[data-binding]" then
        applyBindingHighlight panel (← getAttr tok "data-binding") true
  scope.on panel "mouseout" fun ev => do
    if let some target ← eventTarget? ev then
      if let some tok ← closestEl target ".hl.lean .token[data-binding]" then
        applyBindingHighlight panel (← getAttr tok "data-binding") false

private def InlineCtx.showFromTrigger (ctx : InlineCtx) (trigger : Element) (child : Bool) : DomM Unit := do
  let some surface ← (if child then ctx.childSurfaceRef else ctx.mainSurfaceRef).get | return ()
  let key ← getAttrTrimmed trigger "data-bp-preview-id"
  let lookupKey ← getAttrTrimmed trigger "data-bp-preview-key"
  if key.isEmpty || lookupKey.isEmpty then
    if child then ctx.hideChild else ctx.hideMain
    return ()
  let activeRef := if child then ctx.childActiveTriggerRef else ctx.activeTriggerRef
  activeRef.set (some trigger)
  -- A link in another panel (for example the code summary) keeps Escape
  -- with that panel until its preview is visible. Closing or replacing the
  -- containing panel detaches the link and invalidates the pending request.
  if !child && (← closestEl trigger ".bp_preview_panel").isNone then
    surface.armDismissal
  let current ← surface.beginRequest
  -- A link in the child can replace its own panel. Check the link before
  -- showing the result, but let the surface token guard the ensuing React
  -- commit, which removes that link. External anchors must stay connected.
  let isCurrent : DomM Bool ← if ← elContains surface.body trigger then
      pure current
    else
      pure (do return (← current) && (← trigger.isConnected))
  let previews := if child then ctx.child else ctx.main
  previews.resolve lookupKey isCurrent (panelKey := if child then "child" else "main") fun content _ => do
    unless ← trigger.isConnected do return ()
    unless child do
      ctx.hideChild
      setInlinePreviewHost surface.panel trigger
    let rawTitle ← getAttrTrimmed trigger "data-bp-preview-title"
    surface.showResolved (if rawTitle.isEmpty then key else rawTitle) content (some trigger)

private def InlineCtx.handleTriggerEnter (ctx : InlineCtx) (ev : Event) : DomM Unit := do
  let some trigger ← resolveInlineTrigger ev | return ()
  if ← isDismissalTransfer ev then return ()
  -- Only entry cancels a pending hide. A later response must respect any
  -- departure that happened while the content was loading.
  ctx.mainHide.cancel
  let child ← ctx.triggerInsidePanels trigger
  if child then ctx.childHide.cancel
  ctx.showFromTrigger trigger child

private def InlineCtx.handleTriggerLeave (ctx : InlineCtx) (ev : Event) : DomM Unit := do
  let (some mainSurface, some childSurface) := (← ctx.mainSurfaceRef.get, ← ctx.childSurfaceRef.get)
    | return ()
  let some trigger ← resolveInlineTrigger ev | return ()
  if !(← trigger.isConnected) then return ()
  let child ← ctx.triggerInsidePanels trigger
  let activeRef := if child then ctx.childActiveTriggerRef else ctx.activeTriggerRef
  -- Two different triggers can show the same key. Only the selected element
  -- can dismiss the request, including while its first load is still pending.
  let some active ← activeRef.get | return ()
  unless ← Js.strictEqual active trigger do return ()
  let related? ← eventRelatedTarget? ev
  if ← isPanelHoverOrFocus childSurface.panel then return ()
  if ← shouldKeepOpen related? (some trigger) (some childSurface.panel) then return ()
  if child then
    ctx.childHide.schedule ctx.hideChild
  else
    if ← isPanelHoverOrFocus mainSurface.panel then return ()
    if ← shouldKeepOpen related? none (some mainSurface.panel) then return ()
    ctx.mainHide.schedule ctx.hideMain

private def InlineCtx.handleMainPanelLeave (ctx : InlineCtx) (ev : Event) : DomM Unit := do
  let (some mainSurface, some childSurface) := (← ctx.mainSurfaceRef.get, ← ctx.childSurfaceRef.get)
    | return ()
  let related? ← eventRelatedTarget? ev
  let childContainsRel ← match related? with
    | some rel => elContains childSurface.panel rel
    | none => pure false
  let childActive := childContainsRel || (← isPanelHoverOrFocus childSurface.panel)
  let ptrWithin ← pointerWithinPanel mainSurface.panel ev
  let panelActive ← isPanelHoverOrFocus mainSurface.panel
  if childActive || ptrWithin || panelActive then return ()
  if ← shouldKeepOpen related? (← ctx.activeTriggerRef.get) (some mainSurface.panel) then return ()
  ctx.mainHide.schedule ctx.hideMain

private def InlineCtx.handleChildPanelLeave (ctx : InlineCtx) (ev : Event) : DomM Unit := do
  let some childSurface ← ctx.childSurfaceRef.get | return ()
  if ← pointerWithinPanel childSurface.panel ev then return ()
  let related? ← eventRelatedTarget? ev
  if ← shouldKeepOpen related? (← ctx.childActiveTriggerRef.get) (some childSurface.panel) then return ()
  ctx.childHide.schedule ctx.hideChild

def mountInlinePreview
    (typed : TypedPreviews) (registry : DismissRegistry) :
    DomM Unit := do
  let doc ← Document.current
  if (← doc.getBody).isNull then return ()
  let bridge := typed.bridge
  let scope := bridge.scope

  let mainPanelEl ← getOrCreateInlinePanel "bp-inline-preview-panel" "bp_inline_preview_panel"
  let childPanelEl ← getOrCreateInlinePanel
    "bp-inline-preview-child-panel"
    "bp_inline_preview_panel bp_inline_preview_panel_child"

  let ctx : InlineCtx := {
    activeTriggerRef := ← RuntimeRef.new none
    childActiveTriggerRef := ← RuntimeRef.new none
    mainHide := ← scope.hideTimer
    childHide := ← scope.hideTimer
    mainSurfaceRef := ← RuntimeRef.new none
    childSurfaceRef := ← RuntimeRef.new none
    main := ← inlinePreviews typed.toPreviewData mainPanelEl
    child := ← inlinePreviews typed.toPreviewData childPanelEl
  }

  scope.addDisposer (removeAttr mainPanelEl "data-bp-inline-host")
  let some mainSurface ← createPreviewSurface bridge registry mainPanelEl
      (defaultBehavior := {})
      (trigger := ctx.activeTriggerRef.get) (onClose? := some ctx.hideMain)
    | return ()
  let some childSurface ← createPreviewSurface bridge registry childPanelEl
      (defaultBehavior := {})
      (trigger := ctx.childActiveTriggerRef.get) (onClose? := some ctx.hideChild)
    | return ()
  ctx.mainSurfaceRef.set (some mainSurface)
  ctx.childSurfaceRef.set (some childSurface)

  scope.on doc "mouseover" ctx.handleTriggerEnter
  scope.on doc "focusin" ctx.handleTriggerEnter
  scope.on doc "mouseout" ctx.handleTriggerLeave
  scope.on doc "focusout" ctx.handleTriggerLeave

  scope.on mainSurface.panel "mouseenter" fun _ => ctx.mainHide.cancel
  scope.on mainSurface.panel "focusin" fun _ => ctx.mainHide.cancel
  scope.on mainSurface.panel "mouseleave" ctx.handleMainPanelLeave
  scope.on mainSurface.panel "focusout" ctx.handleMainPanelLeave
  scope.on childSurface.panel "mouseenter" fun _ => do
    ctx.mainHide.cancel
    ctx.childHide.cancel
  scope.on childSurface.panel "focusin" fun _ => do
    ctx.mainHide.cancel
    ctx.childHide.cancel
  scope.on childSurface.panel "mouseleave" ctx.handleChildPanelLeave
  scope.on childSurface.panel "focusout" ctx.handleChildPanelLeave
  bindPanelTokenHover scope mainSurface.panel
  bindPanelTokenHover scope childSurface.panel

end VersoBlueprint.Vir.PageUi
