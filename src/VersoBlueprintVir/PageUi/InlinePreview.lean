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
  ".bp_inline_preview_ref[data-bp-preview-key]"

private def setInlinePreviewHost (panel trigger : @& Element) : DomM Unit := do
  if ← matchesSel trigger ".bp_summary_preview_wrap" then
    setAttr panel "data-bp-inline-host" "summary"
  else
    removeAttr panel "data-bp-inline-host"

private def resolveInlineTrigger (ev : @& Event) : DomM (Option Element) := do
  let some target ← eventTarget? ev | return none
  closestEl target inlineTriggerSelector

private def isPanelHoverOrFocus (panel : @& Element) : DomM Bool := do
  if ← matchesSel panel ":hover" then return true
  matchesSel panel ":focus-within"

private structure InlineDemand where
  trigger : Element
  activate : Bool

private structure InlineAnchor where
  trigger : Element
  retryable : Bool

private structure InlinePanel where
  surface : PreviewSurface
  previews : TypedPreviews
  -- Keep the visible Escape anchor until a pending selection actually wins.
  shown : RuntimeRef (Option InlineAnchor)
  pending : RuntimeRef (Option InlineDemand)
  timer : HideTimer

/-- Each inline surface owns one Cast portal outside its scrolling body. -/
private def mountInlinePanel (page : PreviewData) (registry : DismissRegistry)
    (shell : PreviewPanel) (onHide : DomM Unit := pure ()) : DomM InlinePanel := do
  -- Activating a preview-only reference moves focus here. The next Tab can
  -- then reach links in the panel, and Escape restores the initiating control.
  let titleId := (← getAttr shell.panel "id") ++ "-title"
  setAttr shell.title "id" titleId
  setAttr shell.panel "aria-labelledby" titleId
  setAttr shell.panel "tabindex" "-1"
  let layer ← createEl (← Document.current) "div" "bp_preview_panel_portal"
  let _ ← shell.panel.appendChild layer
  let shown ← RuntimeRef.new (none : Option InlineAnchor)
  let pending ← RuntimeRef.new (none : Option InlineDemand)
  let timer ← page.bridge.scope.hideTimer
  let surface ← createPreviewSurface page.bridge registry shell (trigger := do
      if let some visible ← shown.get then return some visible.trigger
      return (← pending.get).map (·.trigger))
    (onHide := do
      timer.cancel
      pending.set none
      shown.set none
      onHide)
  return { surface, previews := ← page.forPortal (some layer), shown, pending, timer }

private structure InlineCtx where
  main : InlinePanel
  child : InlinePanel

private def InlinePanel.trigger (p : InlinePanel) : DomM (Option Element) := do
  return (← p.shown.get).map (·.trigger)

private def InlinePanel.ownsFocus (p : InlinePanel) : DomM Bool := do
  let panelFocused ← matchesSel p.surface.panel ":focus-within"
  let some pending ← p.pending.get | return panelFocused
  return ownsInlineFocus panelFocused pending.activate (← matchesSel pending.trigger ":focus-within")

private def InlineCtx.protectsFocus (ctx : InlineCtx) (child : Bool) : DomM Bool := do
  return protectsInlineSelection child (← ctx.main.ownsFocus) (← ctx.child.ownsFocus)

private def InlineCtx.scheduleClose (ctx : InlineCtx) (child : Bool) : DomM Unit := do
  let selected := if child then ctx.child else ctx.main
  selected.timer.schedule do
    unless ← ctx.protectsFocus child do selected.surface.close

private def InlineCtx.triggerInsidePanels (ctx : InlineCtx) (trigger : @& Element) : DomM Bool := do
  return (← elContains ctx.main.surface.panel trigger) || (← elContains ctx.child.surface.panel trigger)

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

private def InlineCtx.showFromTrigger (ctx : InlineCtx) (trigger : Element) (child activate : Bool) : DomM Unit := do
  let selected := if child then ctx.child else ctx.main
  let surface := selected.surface
  let lookupKey ← getAttrTrimmed trigger "data-bp-preview-key"
  if lookupKey.isEmpty then
    selected.surface.close
    return ()
  -- Replacement keeps the panel's position and the original Escape target.
  let replacing ← elContains surface.body trigger
  -- Hover, focus and activation can be three events for one selection.
  -- Upgrade a pending request, or enter the already rendered panel.
  if let some demand ← selected.pending.get then
    if ← Js.strictEqual demand.trigger trigger then
      if activate then selected.pending.set (some { demand with activate := true })
      return ()
  else if let some shown ← selected.shown.get then
    if !shown.retryable && (← Js.strictEqual shown.trigger trigger) then
      if activate && (← matchesSel trigger ":focus-within") then focusElement surface.panel
      return ()
  selected.pending.set (some { trigger, activate })
  -- A link in another panel (for example the code summary) keeps Escape
  -- with that panel until its preview is visible. Closing or replacing the
  -- containing panel detaches the link and invalidates the pending request.
  if !child && (← closestEl trigger ".bp_preview_panel").isNone then
    surface.armDismissal
  let current ← surface.beginRequest
  -- An action in the child can replace its own panel. Check the button before
  -- showing the result, but let the surface token guard the ensuing React
  -- commit, which removes that button. External anchors must stay connected.
  let isCurrent : DomM Bool ← if replacing then
      pure current
    else
      pure (do
        unless ← current do return false
        if ← trigger.isConnected then return true
        -- A removed trigger can be reinserted later. Its abandoned load
        -- must no longer absorb fresh demand for that same element.
        selected.pending.set none
        return false)
  selected.previews.resolve lookupKey isCurrent (panelKey := if child then "child" else "main") fun content target => do
    let some demand ← selected.pending.get | return ()
    selected.pending.set none
    unless ← trigger.isConnected do return ()
    if !demand.activate && (← ctx.protectsFocus child) then return ()
    unless replacing do
      selected.shown.set (some { trigger, retryable := content matches .failure _ })
    unless child do
      ctx.child.surface.close
      setInlinePreviewHost surface.panel trigger
    let rawTitle ← getAttrTrimmed trigger "data-bp-preview-title"
    let heading := if !rawTitle.isEmpty then rawTitle else target.titleOr lookupKey
    if replacing then
      -- Transfer focus before either native insertion or a React commit
      -- can remove the focused button. Focus handlers may dismiss the panel.
      if ← matchesSel trigger ":focus-within" then focusElement surface.panel
      if ← current then surface.replace heading content (some trigger)
      return ()
    surface.showResolved heading content (some trigger)
    -- Do not reclaim focus if the reader tabbed away during a cold load.
    if demand.activate && (← isCurrent) && (← matchesSel trigger ":focus-within") then
      focusElement surface.panel

private def InlineCtx.handleTriggerEnter (ctx : InlineCtx) (activate : Bool) (ev : Event) : DomM Unit := do
  let some trigger ← resolveInlineTrigger ev | return ()
  if ← isDismissalTransfer ev then return ()
  -- Only entry cancels a pending hide. A later response must respect any
  -- departure that happened while the content was loading.
  let child ← ctx.triggerInsidePanels trigger
  if !activate && (← ctx.protectsFocus child) then return ()
  ctx.main.timer.cancel
  if child then ctx.child.timer.cancel
  -- There is no third surface. Passive entry must leave the child's
  -- links available for Tab and navigation. Only a button can replace it.
  if !activate && (← elContains ctx.child.surface.body trigger) then return ()
  ctx.showFromTrigger trigger child activate

private def InlineCtx.handleTriggerLeave (ctx : InlineCtx) (ev : Event) : DomM Unit := do
  let some trigger ← resolveInlineTrigger ev | return ()
  if !(← trigger.isConnected) then return ()
  let child ← ctx.triggerInsidePanels trigger
  let selected := if child then ctx.child else ctx.main
  -- Two different triggers can show the same key. Only the selected element
  -- can dismiss the request, including while its first load is still pending.
  let active? ← match ← selected.pending.get with
    | some demand => pure (some demand.trigger)
    | none => selected.trigger
  let some active := active? | return ()
  unless ← Js.strictEqual active trigger do return ()
  let related? ← eventRelatedTarget? ev
  if ← isPanelHoverOrFocus ctx.child.surface.panel then return ()
  if ← shouldKeepOpen related? (some trigger) (some ctx.child.surface.panel)
      (some ctx.main.surface.panel) then return ()
  if child then
    ctx.scheduleClose true
  else
    if ← isPanelHoverOrFocus ctx.main.surface.panel then return ()
    ctx.scheduleClose false

private def InlineCtx.handleMainPanelLeave (ctx : InlineCtx) (ev : Event) : DomM Unit := do
  let related? ← eventRelatedTarget? ev
  let childContainsRel ← match related? with
    | some rel => elContains ctx.child.surface.panel rel
    | none => pure false
  let childActive := childContainsRel || (← isPanelHoverOrFocus ctx.child.surface.panel)
  let ptrWithin ← pointerWithinPanel ctx.main.surface.panel ev
  let panelActive ← isPanelHoverOrFocus ctx.main.surface.panel
  if childActive || ptrWithin || panelActive then return ()
  if ← shouldKeepOpen related? (← ctx.main.trigger) (some ctx.main.surface.panel) then return ()
  ctx.scheduleClose false

private def InlineCtx.handleChildPanelLeave (ctx : InlineCtx) (ev : Event) : DomM Unit := do
  if ← pointerWithinPanel ctx.child.surface.panel ev then return ()
  let related? ← eventRelatedTarget? ev
  if ← shouldKeepOpen related? (← ctx.child.trigger) (some ctx.child.surface.panel)
      (some ctx.main.surface.panel) then return ()
  ctx.scheduleClose true

def mountInlinePreview
    (typed : TypedPreviews) (registry : DismissRegistry) :
    DomM (Option Element) := do
  let doc ← Document.current
  if (← doc.getBody).isNull then return none
  let bridge := typed.bridge
  let scope := bridge.scope

  let mainPanel ← createPreviewPanel scope "bp_inline_preview_panel"
    (id := "bp-inline-preview-panel") (closeLabel := "Close inline preview")
  let childPanel ← createPreviewPanel scope "bp_inline_preview_panel bp_inline_preview_panel_child"
    (id := "bp-inline-preview-child-panel") (closeLabel := "Close inline preview")
  let child ← mountInlinePanel typed.toPreviewData registry childPanel
  let main ← mountInlinePanel typed.toPreviewData registry mainPanel do
    child.surface.close
    removeAttr mainPanel.panel "data-bp-inline-host"
  let ctx : InlineCtx := { main, child }

  scope.on doc "mouseover" (ctx.handleTriggerEnter false)
  scope.on doc "focusin" (ctx.handleTriggerEnter false)
  let activate (ev : Event) : DomM Unit := do
    if ← ev.getDefaultPrevented then return ()
    let some target ← eventTarget? ev | return ()
    if (← closestEl target "button.bp_preview_only").isSome then
      ctx.handleTriggerEnter true ev
  scope.on doc "click" activate
  scope.on doc "bp-activate-preview" activate
  scope.on doc "mouseout" ctx.handleTriggerLeave
  scope.on doc "focusout" ctx.handleTriggerLeave

  let enterChild (_ : Event) : DomM Unit := do
    main.timer.cancel
    child.timer.cancel
  scope.on mainPanel.panel "mouseenter" fun _ => main.timer.cancel
  scope.on mainPanel.panel "focusin" fun _ => main.timer.cancel
  scope.on mainPanel.panel "mouseleave" ctx.handleMainPanelLeave
  scope.on mainPanel.panel "focusout" ctx.handleMainPanelLeave
  scope.on childPanel.panel "mouseenter" enterChild
  scope.on childPanel.panel "focusin" enterChild
  scope.on childPanel.panel "mouseleave" ctx.handleChildPanelLeave
  scope.on childPanel.panel "focusout" fun ev => do
    ctx.handleChildPanelLeave ev
    ctx.handleMainPanelLeave ev
  bindPanelTokenHover scope mainPanel.panel
  bindPanelTokenHover scope childPanel.panel
  return some mainPanel.panel

end VersoBlueprint.Vir.PageUi
