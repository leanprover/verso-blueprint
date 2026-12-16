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

private def readInlinePreviewHost (trigger panel : @& Element) :
    DomM (Option (Element × String)) := do
  if ← elContains panel trigger then
    return none
  for (selector, kind) in hostPolicies do
    if let some host ← closestEl trigger selector then
      return some (host, kind)
  return none

private def clearPanelSizeLock (panel : @& Element) : DomM Unit := do
  if let some st ← ElementCSSInlineStyle.fromElement panel then
    let style ← st.getStyle
    removeStyleProp style "width"
    removeStyleProp style "min-height"

private def lockPanelSizeToCurrentRect (panel : @& Element) : DomM Unit := do
  let rect ← readElementRect panel
  if !rect.isPositiveSize then return ()
  if let some st ← ElementCSSInlineStyle.fromElement panel then
    let style ← st.getStyle
    setStyleProp style "width" (formatPx rect.width)
    setStyleProp style "min-height" (formatPx rect.height)

private def readResolvedPreviewHtml (res : Js.Any) : DomM String := do
  if !(← jsIsPresent res) then return ""
  if ← jsBoolField res "ok" then
    let html ← jsStringField res "html"
    if !html.isEmpty then return html
  jsStringField res "diagnosticHtml"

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
  bridge : HostBridge
  stateRef : RuntimeRef InlinePopupState
  activeTriggerRef : RuntimeRef (Option Element)
  activeHostRef : RuntimeRef (Option Element)
  childActiveTriggerRef : RuntimeRef (Option Element)
  mainHideTimerRef : RuntimeRef (Option Timeout)
  childHideTimerRef : RuntimeRef (Option Timeout)
  updateTimerRef : RuntimeRef (Option Timeout)
  mainSurfaceRef : RuntimeRef (Option PreviewSurface)
  childSurfaceRef : RuntimeRef (Option PreviewSurface)
  castStateRef : RuntimeRef (Option VersoBlueprint.Vir.Manual.CastRenderState)

private def InlineCtx.hideChild (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.childHideTimerRef
  ctx.stateRef.modify InlinePopupState.hideChild
  ctx.childActiveTriggerRef.set none
  if let some childSurf ← ctx.childSurfaceRef.get then
    childSurf.hideContent

private def InlineCtx.applyHostKind (ctx : InlineCtx) (panel : Element)
    (host? : Option (Element × String)) : DomM Unit := do
  match host? with
  | some (el, kind) =>
    ctx.activeHostRef.set (some el)
    if !kind.isEmpty then setAttr panel "data-bp-inline-host" kind
    else removeAttr panel "data-bp-inline-host"
  | none =>
    ctx.activeHostRef.set none
    removeAttr panel "data-bp-inline-host"

private def InlineCtx.hideMain (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.mainHideTimerRef
  cancelTimerRef ctx.updateTimerRef
  ctx.hideChild
  ctx.stateRef.modify InlinePopupState.hideMain
  ctx.activeTriggerRef.set none
  if let some mainSurf ← ctx.mainSurfaceRef.get then
    clearPanelSizeLock mainSurf.panel
    mainSurf.hideContent
    let _ ← mainSurf.setBehavior {}
    ctx.applyHostKind mainSurf.panel none

private def InlineCtx.cancelMainHide (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.mainHideTimerRef
  ctx.stateRef.modify InlinePopupState.cancelMainHide

private def InlineCtx.cancelChildHide (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.childHideTimerRef
  ctx.stateRef.modify InlinePopupState.cancelChildHide

private def InlineCtx.scheduleMainHide (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.mainHideTimerRef
  let gen? ← ctx.stateRef.modifyGet fun s =>
    let (next, g?) := s.scheduleMainHide
    (g?, next)
  match gen? with
  | none => ctx.hideMain
  | some gen =>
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

private def bindPanelTokenHover (scope : DomScope) (panel : Element) : DomM Unit := do
  scope.on panel "mouseover" fun ev => do
    if let some target ← ev.targetOption then
      if let some tok ← closestEl target ".hl.lean .token[data-binding]" then
        applyBindingHighlight panel (← getAttr tok "data-binding") true
  scope.on panel "mouseout" fun ev => do
    if let some target ← ev.targetOption then
      if let some tok ← closestEl target ".hl.lean .token[data-binding]" then
        applyBindingHighlight panel (← getAttr tok "data-binding") false

private def InlineCtx.showChildForKey (ctx : InlineCtx) (childSurface : PreviewSurface)
    (trigger : Element) (key lookupKey : String) (token : Nat) (titleOverride : String := "") :
    DomM Unit := do
  let isCurrent : DomM Bool := return (← ctx.stateRef.get).isChildRequestCurrent token
  let resolveHeading : DomM String := do
    if !titleOverride.isEmpty then return titleOverride
    let rawTitle ← getAttrTrimmed trigger "data-bp-preview-title"
    return if rawTitle.isEmpty then key else rawTitle
  let showHtml (html : String) : DomM Unit := do
    if !(← isCurrent) then return ()
    let heading ← resolveHeading
    let committed ← ctx.stateRef.modifyGet fun s =>
      let (next, ok) := s.commitChildShow token
      (ok, next)
    if !committed then return ()
    if html.isEmpty then
      ctx.hideChild
      return ()
    cancelTimerRef ctx.mainHideTimerRef
    cancelTimerRef ctx.childHideTimerRef
    ctx.childActiveTriggerRef.set (some trigger)
    let _ ← childSurface.showContent heading html (some trigger) (some trigger) (some {})
  let fallbackHtml : DomM Unit :=
    ctx.bridge.resolvePreviewAsync lookupKey
      (fun res => do showHtml (← readResolvedPreviewHtml res))
      (do if ← isCurrent then ctx.hideChild)
  tryResolveReactPopup ctx.bridge ctx.castStateRef lookupKey isCurrent
    (onReact := fun node => do
      let committed ← ctx.stateRef.modifyGet fun s =>
        let (next, ok) := s.commitChildShow token
        (ok, next)
      if !committed then return ()
      cancelTimerRef ctx.mainHideTimerRef
      cancelTimerRef ctx.childHideTimerRef
      let heading ← resolveHeading
      ctx.childActiveTriggerRef.set (some trigger)
      let _ ← childSurface.showReactNode heading node (some trigger) (some trigger) (some {}))
    (onFallback := fallbackHtml)
    (onDiagnostic := showHtml)
    (panelKey := "child")

private def InlineCtx.showChildFromTrigger (ctx : InlineCtx) (trigger : Element) : DomM Unit := do
  let some childSurface ← ctx.childSurfaceRef.get | return ()
  let key ← getAttrTrimmed trigger "data-bp-preview-id"
  if key.isEmpty then
    ctx.hideChild
    return ()
  let lookupKey ← getAttrTrimmed trigger "data-bp-preview-key"
  let token ← ctx.stateRef.modifyGet fun s =>
    let (next, t) := s.beginChildShow
    (t, next)
  if !lookupKey.isEmpty then
    ctx.showChildForKey childSurface trigger key lookupKey token
    return ()
  -- Canonical label resolution for docstring `{uses}`/`{bpref}` references (handles
  -- quoted names, proof-only previews, and missing statements via `ManifestPolicy.resolveLabel`).
  let label ← getAttrTrimmed trigger "data-bp-preview-label"
  if label.isEmpty then
    ctx.hideChild
    return ()
  match ctx.bridge.resolveLabel? with
  | none => ctx.hideChild
  | some resolveLabel =>
    let isCurrent : DomM Bool := return (← ctx.stateRef.get).isChildRequestCurrent token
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
      ctx.showChildForKey childSurface trigger key resolvedKey token titleOverride
    let onErr ← domFn1Void fun _ => do
      if ← isCurrent then ctx.hideChild
    discard <| Js.Promise.thenVoidWithRejection prom onOk onErr

private def InlineCtx.commitMainAndRender (ctx : InlineCtx) (mainSurface : PreviewSurface)
    (trigger : Element) (key : String) (token : Nat)
    (renderBody : String → Bool → PanelBehavior → DomM Unit) : DomM Unit := do
  let inPanel ← elContains mainSurface.panel trigger
  let host? ←
    if inPanel then
      let prevKind := (← ctx.stateRef.get).hostKind
      pure ((← ctx.activeHostRef.get).map fun h => (h, prevKind))
    else
      readInlinePreviewHost trigger mainSurface.panel
  let hostKind := (host?.map (·.2)).getD ""
  let nextBehavior : PanelBehavior := {}
  let committed ← ctx.stateRef.modifyGet fun s =>
    let (next, ok) := s.commitMainShow token key hostKind nextBehavior inPanel
    (ok, next)
  if !committed then return ()
  cancelTimerRef ctx.mainHideTimerRef
  let _ ← mainSurface.setBehavior nextBehavior
  ctx.applyHostKind mainSurface.panel host?
  let rawTitle ← getAttrTrimmed trigger "data-bp-preview-title"
  let heading := if rawTitle.isEmpty then key else rawTitle
  renderBody heading inPanel nextBehavior

private def InlineCtx.showMainHtml (ctx : InlineCtx) (mainSurface : PreviewSurface)
    (trigger : Element) (key : String) (token : Nat) (html : String) : DomM Unit := do
  if !(← ctx.stateRef.get).isMainRequestCurrent token then return ()
  if html.isEmpty then
    ctx.hideMain
    return ()
  ctx.commitMainAndRender mainSurface trigger key token fun heading inPanel nextBehavior => do
    if inPanel then
      lockPanelSizeToCurrentRect mainSurface.panel
      ctx.activeTriggerRef.set none
      mainSurface.replaceBody heading html (some trigger) (updateSource := true)
      cancelTimerRef ctx.updateTimerRef
      let tok ← Timer.setTimeout (ctx.stateRef.modify InlinePopupState.finishPanelUpdate) (180 : Float)
      ctx.updateTimerRef.set (some tok)
    else
      ctx.hideChild
      clearPanelSizeLock mainSurface.panel
      ctx.activeTriggerRef.set (some trigger)
      let _ ← mainSurface.showContent heading html (some trigger) (some trigger) (some nextBehavior)

private def InlineCtx.showMainFromTrigger (ctx : InlineCtx) (trigger : Element) : DomM Unit := do
  if ← ctx.triggerInsidePanels trigger then
    ctx.showChildFromTrigger trigger
    return ()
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
  let token ← ctx.stateRef.modifyGet fun s =>
    let (next, t) := s.beginMainShow
    (t, next)
  let isCurrent : DomM Bool := return (← ctx.stateRef.get).isMainRequestCurrent token
  let showHtml (html : String) : DomM Unit := do
    if ← isCurrent then ctx.showMainHtml mainSurface trigger key token html
  let fallbackHtml : DomM Unit :=
    ctx.bridge.resolvePreviewAsync lookupKey
      (fun res => do showHtml (← readResolvedPreviewHtml res))
      (do if ← isCurrent then ctx.hideMain)
  tryResolveReactPopup ctx.bridge ctx.castStateRef lookupKey isCurrent
    (onReact := fun node => do
      ctx.commitMainAndRender mainSurface trigger key token fun heading inPanel nextBehavior => do
        if inPanel then
          lockPanelSizeToCurrentRect mainSurface.panel
          ctx.activeTriggerRef.set none
          mainSurface.replaceBodyReact heading node (some trigger) (updateSource := true)
          cancelTimerRef ctx.updateTimerRef
          let tok ← Timer.setTimeout (ctx.stateRef.modify InlinePopupState.finishPanelUpdate) (180 : Float)
          ctx.updateTimerRef.set (some tok)
        else
          ctx.hideChild
          clearPanelSizeLock mainSurface.panel
          ctx.activeTriggerRef.set (some trigger)
          let _ ← mainSurface.showReactNode heading node (some trigger) (some trigger) (some nextBehavior))
    (onFallback := fallbackHtml)
    (onDiagnostic := showHtml)
    (panelKey := "main")

private def InlineCtx.handleTriggerEnter (ctx : InlineCtx) (ev : Event) : DomM Unit := do
  let some trigger ← resolveInlineTrigger ev | return ()
  -- Hiding a panel under a stationary pointer can fire mouseover on the
  -- trigger underneath it. A real re-entry comes from a visible element.
  if let some previous ← eventRelatedTarget? ev then
    if (← MouseEvent.fromEvent ev).isSome &&
        (← closestEl previous ".bp_inline_preview_panel[hidden]").isSome then return ()
  if ← ctx.triggerInsidePanels trigger then
    ctx.cancelChildHide
    ctx.showChildFromTrigger trigger
  else
    ctx.cancelMainHide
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
    if !state.behavior.isHover then return ()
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
  let state ← ctx.stateRef.get
  if !state.behavior.isHover then return ()
  let related? ← eventRelatedTarget? ev
  let childContainsRel ← match related? with
    | some rel => elContains childSurface.panel rel
    | none => pure false
  let childActive := childContainsRel || (← isPanelHoverOrFocus childSurface.panel)
  let ptrWithin ← pointerWithinPanel mainSurface.panel ev
  let panelActive ← isPanelHoverOrFocus mainSurface.panel
  let ignored ← ctx.stateRef.modifyGet fun s =>
    let (next, ig) := s.handleMainPanelLeave childActive ptrWithin panelActive
    (ig, next)
  if ignored then return ()
  if ← shouldKeepOpen related? (← ctx.activeTriggerRef.get) (some mainSurface.panel) then return ()
  ctx.scheduleMainHide

private def InlineCtx.handleChildPanelLeave (ctx : InlineCtx) (ev : Event) : DomM Unit := do
  let some childSurface ← ctx.childSurfaceRef.get | return ()
  if ← pointerWithinPanel childSurface.panel ev then return ()
  let related? ← eventRelatedTarget? ev
  if ← shouldKeepOpen related? (← ctx.childActiveTriggerRef.get) (some childSurface.panel) then return ()
  ctx.scheduleChildHide

structure InlinePreviewController where
  mainSurface : PreviewSurface
  childSurface : PreviewSurface
  hideMain : DomM Unit
  hideChild : DomM Unit
  showFromTrigger : Element → DomM Unit
  dispose : DomM Unit

def mountInlinePreview
    (bridge : HostBridge) (tracker : PlacementTracker) (registry : DismissRegistry) :
    DomM (Option InlinePreviewController) := do
  let doc ← Document.current
  let some body := Js.Nullable.toOption (← doc.getBody)
    | return none
  setAttr body "data-bp-inline-preview-bound" "1"

  let ctx : InlineCtx := {
    bridge
    stateRef := ← RuntimeRef.new ({} : InlinePopupState)
    activeTriggerRef := ← RuntimeRef.new none
    activeHostRef := ← RuntimeRef.new none
    childActiveTriggerRef := ← RuntimeRef.new none
    mainHideTimerRef := ← RuntimeRef.new none
    childHideTimerRef := ← RuntimeRef.new none
    updateTimerRef := ← RuntimeRef.new none
    mainSurfaceRef := ← RuntimeRef.new none
    childSurfaceRef := ← RuntimeRef.new none
    castStateRef := ← RuntimeRef.new none
  }

  let mainPanelEl ← getOrCreateInlinePanel "bp-inline-preview-panel" "bp_inline_preview_panel"
  let childPanelEl ← getOrCreateInlinePanel
    "bp-inline-preview-child-panel"
    "bp_inline_preview_panel bp_inline_preview_panel_child"

  let some mainSurface ← createPreviewSurface bridge tracker registry mainPanelEl
      (defaultBehavior := {})
      (onClose? := some ctx.hideMain)
    | return none
  let some childSurface ← createPreviewSurface bridge tracker registry childPanelEl
      (defaultBehavior := {})
      (onClose? := some ctx.hideChild)
    | return none
  ctx.mainSurfaceRef.set (some mainSurface)
  ctx.childSurfaceRef.set (some childSurface)

  let scope ← DomScope.create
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
        if (← querySel surface.panel "[data-verso-hover-popover]").isSome then return ()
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
      ctx.castStateRef.set none
      scope.dispose

  return some {
    mainSurface
    childSurface
    hideMain := ctx.hideMain
    hideChild := ctx.hideChild
    showFromTrigger := ctx.showMainFromTrigger
    dispose
  }

end VersoBlueprint.Vir.PageUi
