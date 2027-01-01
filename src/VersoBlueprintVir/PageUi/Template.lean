/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.PageUi.Surface

public section

/-!
A page has one local preview surface. A code or source trigger is followed
by its own template. Read it on entry, including for newly inserted markup.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open scoped Lean.Vir.Js
open Lean.Vir.Browser

/-- Both renderers put a single element in the template. Clone just that element,
leaving the original available for later visits. -/
private def templateBody? (trigger : Element) : DomM (Option Element) := do
  let some root := Js.Nullable.toOption (← trigger.getParentElement) | return none
  let some tpl ← querySel root ":scope > template" | return none
  let some content ← jsFieldOpt (toAny tpl) "content" | return none
  jsElementField? content "firstElementChild"

private def templateTrigger? (ev : @& Event) : DomM (Option Element) := do
  let some target ← eventTarget? ev | return none
  closestEl target "[data-bp-template-preview]"

/-- Delegate to the document so replacing hydrated markup neither loses the binding
nor leaves a panel or listeners behind for a retired trigger. -/
def mountTemplatePreviews (bridge : HostBridge) (registry : DismissRegistry)
    (inlinePanel? : Option Element) : DomM Unit := do
  let scope := bridge.scope
  let doc ← Document.current
  let shell ← createPreviewPanel scope ""
  let panel := shell.panel
  let active ← RuntimeRef.new (none : Option Element)
  let timer ← scope.hideTimer
  let surface ← createPreviewSurface bridge registry shell (trigger := active.get) (closeOnDetach := true)
    (onHide := do
      timer.cancel
      active.set none)

  let showTrigger (trigger : Element) : DomM Unit := do
    timer.cancel
    if let some previous ← active.get then
      if ← Js.strictEqual previous trigger then return ()
    let some content ← templateBody? trigger | return ← surface.close
    active.set (some trigger)
    setPanelRole panel (← getAttrTrimmed trigger "data-bp-template-preview")
    surface.showCustom (← getAttrTrimmed trigger "data-bp-preview-title") (some trigger) fun body => do
      let clone ← content.cloneNode true
      body.replaceChildren (← js#[clone])
      bridge.hydrate.callVoid body (← JsValue.ofBool true)

  let enter (ev : Event) : DomM Unit := do
    let some trigger ← templateTrigger? ev | return ()
    if ← matchesSel panel ":focus-within" then return ()
    unless ← isDismissalTransfer ev do showTrigger trigger
  let leave (ev : Event) : DomM Unit := do
    let some trigger ← active.get | return ()
    if ← shouldKeepOpen (← eventRelatedTarget? ev) (some trigger) (some panel) inlinePanel? then return ()
    timer.schedule do
      unless ← matchesSel panel ":focus-within" do surface.close
  let leaveTrigger (ev : Event) : DomM Unit := do
    let some trigger ← active.get | return ()
    let some source ← templateTrigger? ev | return ()
    if ← Js.strictEqual trigger source then leave ev
  scope.on doc "mouseover" enter
  scope.on doc "focusin" enter
  scope.on doc "mouseout" leaveTrigger
  scope.on doc "focusout" leaveTrigger
  scope.on panel "mouseenter" fun _ => timer.cancel
  scope.on panel "focusin" fun _ => timer.cancel
  scope.on panel "mouseleave" leave
  scope.on panel "focusout" leave

  -- Enter, Space and assistive activation all produce a native button click.
  -- ArrowDown also works on links, without repurposing their normal click.
  let activate (ev : Event) : DomM Unit := do
    if ← ev.getDefaultPrevented then return ()
    let some trigger ← templateTrigger? ev | return ()
    showTrigger trigger
    let some link ← querySel surface.body "a[href]" | return ()
    ev.preventDefault
    focusElement link
  scope.on doc "click" fun ev => do
    let some target ← eventTarget? ev | return ()
    if (← closestEl target "button").isSome then activate ev
  scope.on doc "bp-activate-preview" activate
  scope.onActivationKey doc fun ev key => do
    if key == "ArrowDown" then activate ev
  scope.on panel "click" fun ev => do
    let some target ← eventTarget? ev | return ()
    if (← closestEl target "a[href]").isSome then surface.close

end VersoBlueprint.Vir.PageUi
