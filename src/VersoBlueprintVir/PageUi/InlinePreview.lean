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
with event delegation on `document`, `RuntimeRef InlinePopupState`, and
RAII-friendly disposal.

Replaces `src/VersoBlueprint/Commands/inline-preview.mjs`.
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
private def inlinePreviews (bridge : HostBridge) (panel : Element) : DomM TypedPreviews := do
  let layer ← match ← querySel panel ":scope > .bp_preview_panel_portal" with
    | some existing => pure existing
    | none =>
      let layer ← createEl (← Document.current) "div" "bp_preview_panel_portal"
      let _ ← panel.appendChild layer
      pure layer
  TypedPreviews.create bridge (some layer)

private def setInlinePreviewHost (panel trigger : @& Element) : DomM Unit := do
  for (selector, kind) in hostPolicies do
    if (← closestEl trigger selector).isSome then
      setAttr panel "data-bp-inline-host" kind
      return ()
  removeAttr panel "data-bp-inline-host"

private def cancelTimerRef (ref : RuntimeRef (Option Timeout)) : DomM Unit := do
  if let some tok ← ref.get then
    ref.set none
    Timer.clearTimeout tok

private def resolveInlineTrigger (ev : @& Event) : DomM (Option Element) := do
  match ← ev.targetOption with
  | none => return none
  | some target =>
    if ← matchesSel target inlineTriggerSelector then return some target
    closestEl target inlineTriggerSelector

private def isPanelHoverOrFocus (panel : @& Element) : DomM Bool := do
  if ← matchesSel panel ":hover" then return true
  matchesSel panel ":focus-within"

private structure InlineCtx where
  stateRef : RuntimeRef InlinePopupState
  activeTriggerRef : RuntimeRef (Option Element)
  childActiveTriggerRef : RuntimeRef (Option Element)
  mainHideTimerRef : RuntimeRef (Option Timeout)
  childHideTimerRef : RuntimeRef (Option Timeout)
  mainSurfaceRef : RuntimeRef (Option PreviewSurface)
  childSurfaceRef : RuntimeRef (Option PreviewSurface)
  main : TypedPreviews
  child : TypedPreviews

private def InlineCtx.hideChild (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.childHideTimerRef
  ctx.stateRef.modify InlinePopupState.hideChild
  ctx.childActiveTriggerRef.set none
  if let some childSurf ← ctx.childSurfaceRef.get then
    childSurf.hideContent

private def InlineCtx.hideMain (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.mainHideTimerRef
  ctx.hideChild
  ctx.stateRef.modify InlinePopupState.hideMain
  ctx.activeTriggerRef.set none
  if let some mainSurf ← ctx.mainSurfaceRef.get then
    mainSurf.hideContent
    removeAttr mainSurf.panel "data-bp-inline-host"

private def InlineCtx.cancelMainHide (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.mainHideTimerRef
  ctx.stateRef.modify InlinePopupState.cancelMainHide

private def InlineCtx.cancelChildHide (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.childHideTimerRef
  ctx.stateRef.modify InlinePopupState.cancelChildHide

private def InlineCtx.scheduleMainHide (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.mainHideTimerRef
  let gen ← ctx.stateRef.modifyGet fun s =>
    let (next, g) := s.scheduleMainHide
    (g, next)
  let tok ← Timer.setTimeout (do
    let shouldFire ← ctx.stateRef.modifyGet fun s =>
      let (next, ok) := s.fireMainHide gen
      (ok, next)
    if shouldFire then ctx.hideMain) (180 : Float)
  ctx.mainHideTimerRef.set (some tok)

private def InlineCtx.scheduleChildHide (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.childHideTimerRef
  let gen ← ctx.stateRef.modifyGet fun s =>
    let (next, g) := s.scheduleChildHide
    (g, next)
  let tok ← Timer.setTimeout (do
    let shouldFire ← ctx.stateRef.modifyGet fun s =>
      let (next, ok) := s.fireChildHide gen
      (ok, next)
    if shouldFire then ctx.hideChild) (180 : Float)
  ctx.childHideTimerRef.set (some tok)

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

private def isHiddenDismissalTransfer (previous : @& Element) : DomM Bool := do
  if !(← previous.isConnected) then return true
  return (← closestEl previous ".bp_inline_preview_panel[hidden]").isSome

private def bindPanelTokenHover (scope : DomScope) (panel : Element) : DomM Unit := do
  -- Hiding an overlapping child panel under a stationary pointer can fire a
  -- synthetic mouseover on an uncovered Cast token (detached relatedTarget in
  -- Chromium, hidden panel ancestor in Firefox). Filter only that transfer so
  -- real pointer re-entry still opens the tooltip.
  scope.on panel "mouseover" (capture := true) fun ev => do
    if let some target ← ev.targetOption then
      if (← closestEl target "[data-verso-token-index]").isSome then
        if let some previous ← eventRelatedTarget? ev then
          if ← isHiddenDismissalTransfer previous then
            ev.stopPropagation
  scope.on panel "mouseover" fun ev => do
    if let some target ← ev.targetOption then
      if let some tok ← closestEl target ".hl.lean .token[data-binding]" then
        applyBindingHighlight panel (← getAttr tok "data-binding") true
  scope.on panel "mouseout" fun ev => do
    if let some target ← ev.targetOption then
      if let some tok ← closestEl target ".hl.lean .token[data-binding]" then
        applyBindingHighlight panel (← getAttr tok "data-binding") false

private def InlineCtx.showChildForKey (ctx : InlineCtx) (childSurface : PreviewSurface)
    (trigger : Element) (key lookupKey : String) (isCurrent : DomM Bool) (titleOverride : String := "") :
    DomM Unit := do
  let resolveHeading : DomM String := do
    if !titleOverride.isEmpty then return titleOverride
    let rawTitle ← getAttrTrimmed trigger "data-bp-preview-title"
    return if rawTitle.isEmpty then key else rawTitle
  ctx.child.resolve lookupKey isCurrent (panelKey := "child") fun content _ => do
    ctx.stateRef.modify InlinePopupState.commitChildShow
    cancelTimerRef ctx.mainHideTimerRef
    cancelTimerRef ctx.childHideTimerRef
    ctx.childActiveTriggerRef.set (some trigger)
    childSurface.showResolved (← resolveHeading) content (some trigger)

private def InlineCtx.showChildFromTrigger (ctx : InlineCtx) (trigger : Element) : DomM Unit := do
  let some childSurface ← ctx.childSurfaceRef.get | return ()
  let key ← getAttrTrimmed trigger "data-bp-preview-id"
  if key.isEmpty then
    ctx.hideChild
    return ()
  let lookupKey ← getAttrTrimmed trigger "data-bp-preview-key"
  let isCurrent ← childSurface.beginRequest
  if !lookupKey.isEmpty then
    ctx.showChildForKey childSurface trigger key lookupKey isCurrent
    return ()
  -- Canonical label resolution for docstring `{uses}`/`{bpref}` references (handles
  -- quoted names, proof-only previews, and missing statements via `ManifestPolicy.resolveLabel`).
  let label ← getAttrTrimmed trigger "data-bp-preview-label"
  if label.isEmpty then
    ctx.hideChild
    return ()
  match ctx.child.bridge.resolveLabel? with
  | none => ctx.hideChild
  | some resolveLabel =>
    let prom ← resolveLabel.call (← jsStr label) (toAny (← js%{}))
    let onOk ← domFn1Void fun res => do
      if !(← isCurrent) then return ()
      if !(← jsIsPresent res) || !(← jsBoolField res "ok") then
        ctx.hideChild
        return ()
      let resolvedKey ← jsStringField res "key"
      if resolvedKey.isEmpty then
        ctx.hideChild
        return ()
      let titleOverride ← do
        if let some entry ← jsFieldOpt res "manifestEntry" then
          let title ← jsStringField entry "title"
          if !title.isEmpty then pure title else pure label
        else pure label
      ctx.showChildForKey childSurface trigger key resolvedKey isCurrent titleOverride
    let onErr ← domFn1Void fun _ => do
      if ← isCurrent then ctx.hideChild
    discard <| Js.Promise.thenVoidWithRejection prom onOk onErr

private def InlineCtx.showMainFromTrigger (ctx : InlineCtx) (trigger : Element) : DomM Unit := do
  let some mainSurface ← ctx.mainSurfaceRef.get | return ()
  let key ← getAttrTrimmed trigger "data-bp-preview-id"
  if key.isEmpty then
    ctx.hideMain
    return ()
  let lookupKey ← getAttrTrimmed trigger "data-bp-preview-key"
  if lookupKey.isEmpty then
    ctx.hideMain
    return ()
  ctx.cancelMainHide
  let isCurrent ← mainSurface.beginRequest
  ctx.main.resolve lookupKey isCurrent (panelKey := "main") fun content _ => do
    cancelTimerRef ctx.mainHideTimerRef
    ctx.hideChild
    ctx.stateRef.modify fun s => s.commitMainShow key
    ctx.activeTriggerRef.set (some trigger)
    setInlinePreviewHost mainSurface.panel trigger
    let rawTitle ← getAttrTrimmed trigger "data-bp-preview-title"
    mainSurface.showResolved (if rawTitle.isEmpty then key else rawTitle) content (some trigger)

private def InlineCtx.handleTriggerEnter (ctx : InlineCtx) (ev : Event) : DomM Unit := do
  let some trigger ← resolveInlineTrigger ev | return ()
  -- Hiding a panel under a stationary pointer can fire mouseover on the
  -- trigger underneath it. A real re-entry comes from a visible element.
  if let some previous ← eventRelatedTarget? ev then
    if (← MouseEvent.fromEvent ev).isSome && (← isHiddenDismissalTransfer previous) then return ()
  if ← ctx.triggerInsidePanels trigger then
    ctx.cancelChildHide
    ctx.showChildFromTrigger trigger
  else
    ctx.showMainFromTrigger trigger

private def InlineCtx.handleTriggerLeave (ctx : InlineCtx) (ev : Event) : DomM Unit := do
  let (some mainSurface, some childSurface) := (← ctx.mainSurfaceRef.get, ← ctx.childSurfaceRef.get)
    | return ()
  let some trigger ← resolveInlineTrigger ev | return ()
  let related? ← eventRelatedTarget? ev
  if ← ctx.triggerInsidePanels trigger then
    if ← isPanelHoverOrFocus childSurface.panel then return ()
    if ← shouldKeepOpen related? (some trigger) (some childSurface.panel) then return ()
    ctx.scheduleChildHide
  else
    let state ← ctx.stateRef.get
    let connected ← trigger.isConnected
    let triggerKey ← getAttrTrimmed trigger "data-bp-preview-id"
    let childContainsRel ← match related? with
      | some rel => elContains childSurface.panel rel
      | none => pure false
    let childActive := childContainsRel || (← isPanelHoverOrFocus childSurface.panel)
    let panelActive ← isPanelHoverOrFocus mainSurface.panel
    if state.shouldIgnoreMainTriggerLeave triggerKey connected childActive panelActive then
      return ()
    if ← shouldKeepOpen related? (some trigger) (some mainSurface.panel) then return ()
    ctx.scheduleMainHide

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
  ctx.scheduleMainHide

private def InlineCtx.handleChildPanelLeave (ctx : InlineCtx) (ev : Event) : DomM Unit := do
  let some childSurface ← ctx.childSurfaceRef.get | return ()
  if ← pointerWithinPanel childSurface.panel ev then return ()
  let related? ← eventRelatedTarget? ev
  if ← shouldKeepOpen related? (← ctx.childActiveTriggerRef.get) (some childSurface.panel) then return ()
  ctx.scheduleChildHide

structure InlinePreviewController where
  dispose : DomM Unit

def mountInlinePreview
    (typed : TypedPreviews) (tracker : PlacementTracker) (registry : DismissRegistry) :
    DomM (Option InlinePreviewController) := do
  let doc ← Document.current
  let some body := Js.Nullable.toOption (← doc.getBody)
    | return none
  setAttr body "data-bp-inline-preview-bound" "1"
  let bridge := typed.bridge

  let mainPanelEl ← getOrCreateInlinePanel "bp-inline-preview-panel" "bp_inline_preview_panel"
  let childPanelEl ← getOrCreateInlinePanel
    "bp-inline-preview-child-panel"
    "bp_inline_preview_panel bp_inline_preview_panel_child"

  let ctx : InlineCtx := {
    stateRef := ← RuntimeRef.new ({} : InlinePopupState)
    activeTriggerRef := ← RuntimeRef.new none
    childActiveTriggerRef := ← RuntimeRef.new none
    mainHideTimerRef := ← RuntimeRef.new none
    childHideTimerRef := ← RuntimeRef.new none
    mainSurfaceRef := ← RuntimeRef.new none
    childSurfaceRef := ← RuntimeRef.new none
    main := ← inlinePreviews bridge mainPanelEl
    child := ← inlinePreviews bridge childPanelEl
  }

  let scope ← DomScope.create
  let some mainSurface ← createPreviewSurface bridge tracker registry scope mainPanelEl
      (defaultBehavior := {})
      (onClose? := some ctx.hideMain)
    | return none
  let some childSurface ← createPreviewSurface bridge tracker registry scope childPanelEl
      (defaultBehavior := {})
      (onClose? := some ctx.hideChild)
    | return none
  ctx.mainSurfaceRef.set (some mainSurface)
  ctx.childSurfaceRef.set (some childSurface)

  scope.on doc "mouseover" ctx.handleTriggerEnter
  scope.on doc "focusin" ctx.handleTriggerEnter
  scope.on doc "mouseout" ctx.handleTriggerLeave
  scope.on doc "focusout" ctx.handleTriggerLeave
  scope.on doc "keydown" fun ev => do
    if let some kb ← KeyboardEvent.fromEvent ev then
      let key ← JsValue.toString (← kb.getKey)
      if key != "Escape" then return ()
      let event := toAny ev
      if (← jsBoolField event "defaultPrevented") || (← jsBoolField event "isComposing") ||
          (← jsBoolField event "repeat") then return ()
      -- Cast's document listener runs after ours. Leave it the first Escape
      -- while either inline panel owns a tooltip, including pointer hovers.
      for surface in [childSurface, mainSurface] do
        if (← querySel surface.panel "[data-verso-hover-popover], [data-verso-hover-anchor]").isSome then return ()
      if ← childSurface.isOpen then ctx.hideChild else ctx.hideMain

  scope.on mainSurface.panel "mouseenter" fun _ => ctx.cancelMainHide
  scope.on mainSurface.panel "focusin" fun _ => ctx.cancelMainHide
  scope.on mainSurface.panel "mouseleave" ctx.handleMainPanelLeave
  scope.on mainSurface.panel "focusout" ctx.handleMainPanelLeave
  scope.on childSurface.panel "mouseenter" fun _ => do
    ctx.cancelMainHide
    ctx.cancelChildHide
  scope.on childSurface.panel "focusin" fun _ => do
    ctx.cancelMainHide
    ctx.cancelChildHide
  scope.on childSurface.panel "mouseleave" ctx.handleChildPanelLeave
  scope.on childSurface.panel "focusout" ctx.handleChildPanelLeave
  bindPanelTokenHover scope mainSurface.panel
  bindPanelTokenHover scope childSurface.panel

  let dispose : DomM Unit := do
    try
      ctx.hideMain
    finally
      ctx.main.castStateRef.set none
      ctx.child.castStateRef.set none
      scope.dispose

  return some { dispose }

end VersoBlueprint.Vir.PageUi
