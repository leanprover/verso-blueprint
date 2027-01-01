/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.PageUi.Dom
public import VersoBlueprintVir.PageUi.Placement
public import VersoBlueprintVir.PageUi.Surface
public import VersoBlueprintVir.PageUi.InlinePreview
public import VersoBlueprintVir.PageUi.RelationPanel
public import VersoBlueprintVir.PageUi.Template

public section

/-!
Top-level Page UI controller for Blueprint pages (`VersoBlueprintVir.PageUi`).

One page scope owns inline and relation panels, template descriptors
and graph bindings. Inline bootstrap JS opens hash-target
`<details>` synchronously so deep links require zero VIR requests.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupState (PanelBehavior)
open scoped Lean.Vir.Js

structure PageController where
  typed : TypedPreviews
  registry : DismissRegistry

def PageController.scope (ctrl : PageController) : DomScope := ctrl.typed.bridge.scope

def mountPageController (scope : DomScope) (bridgeObj : @& Js.Object) : DomM PageController := do
  let typed ← TypedPreviews.create (← parseHostBridge scope bridgeObj)
  let registry ← RuntimeRef.new (#[] : Array (DomM Unit))
  scope.addDisposer (registry.set #[])
  mountInlinePreview typed registry
  mountRelationPanels typed registry
  let _ ← bindTemplatePreviewDescriptors typed registry
  return { typed, registry }

def PageController.refreshTemplates (ctrl : PageController) (root? : Option Element) : DomM Nat :=
  bindTemplatePreviewDescriptors ctrl.typed ctrl.registry root?

/-- Delegate from the persistent canvas because Graphviz replaces the SVG on layout.
The surface owns its behavior, active node and hide timer throughout the request. -/
private def bindPreviewNodes (s : PreviewSurface) (canvas : Element)
    (requestFor : Js.Function1 Element Js.Any) (openPreview : Js.Any → DomM Unit)
    (handleGroup? : Option (Js.Function2 Element (Js Bool) (Js Bool)))
    (active : RuntimeRef (Option Element)) (timer : HideTimer) : DomM Unit := do
  let scope := s.bridge.scope
  let node? (ev : Event) : DomM (Option Element) := do
    -- An in-place redraw can leave the old SVG connected until layout finishes.
    unless ← canvas.hasAttribute (← js#"data-bp-graph-render") do return none
    let some target ← eventTarget? ev | return none
    closestEl target "g.node"
  -- Groups change the view on activation, irrespective of preview mode.
  -- Their miniatures follow the pointer, while focus alone keeps the view stable.
  let handleGroup (node : Element) (activate : Bool) (ev : Event) : DomM Bool := do
    let some handle := handleGroup? | return false
    if !activate && (← ev.as? MouseEvent).isNone then return false
    return ← JsValue.toBool (← handle.call node (← JsValue.ofBool activate))
  let enter (activate : Bool) (ev : Event) : DomM Unit := do
    let some node ← node? ev | return ()
    -- Crossing from an SVG shape to its label is still the same visit.
    -- In particular it must not reopen a preview dismissed with Escape.
    unless activate do
      if let some previous ← eventRelatedTarget? ev then
        if ← elContains node previous then return ()
    if ← handleGroup node activate ev then
      if activate then
        ev.preventDefault
        ev.stopPropagation
      return ()
    if (← s.behaviorRef.get).isPinned != activate then return ()
    let request ← requestFor.call node
    unless ← jsIsPresent request do return ()
    if activate then ev.preventDefault
    timer.cancel
    active.set (some node)
    openPreview request
  let leave (ev : Event) : DomM Unit := do
    unless (← s.behaviorRef.get).isHover do return ()
    let some trigger ← active.get | return ()
    if ← shouldKeepOpen (← eventRelatedTarget? ev) (some trigger) (some s.panel) then return ()
    timer.schedule s.close
  let leaveNode (ev : Event) : DomM Unit := do
    let some trigger ← active.get | return ()
    let some node ← node? ev | return ()
    if ← Js.strictEqual trigger node then leave ev
  scope.on canvas "mouseover" fun ev => do
    unless ← isDismissalTransfer ev do enter false ev
  scope.on canvas "focusin" (enter false)
  scope.on canvas "mouseout" leaveNode
  scope.on canvas "focusout" leaveNode
  scope.on canvas "click" fun ev => do
    unless ← ev.getDefaultPrevented do enter true ev
  scope.onKeydown canvas fun ev => do
    if (← ev.getDefaultPrevented) || (← ev.getIsComposing) || (← ev.getRepeat) then return ()
    let key ← JsValue.toString (← ev.getKey)
    if key == "Enter" || key == " " then enter true ev
  scope.on s.panel "mouseenter" fun _ => timer.cancel
  scope.on s.panel "focusin" fun _ => timer.cancel
  scope.on s.panel "mouseleave" leave
  scope.on s.panel "focusout" leave

/-- A graph requests a surface from its mounted page. The page builds and removes
the shell, owns the listeners and guards every command retained by JavaScript. -/
def PageController.createSurface (ctrl : PageController) (opts : Js.Any) : DomM Js.Any := do
  let bridge := ctrl.typed.bridge
  let scope := bridge.scope
  if ← scope.signal.aborted then return ← jsNull
  let shell ← createPreviewPanel scope (← jsStringField opts "roleClass")
    (id := ← jsStringField opts "id") (closeLabel := ← jsStringField opts "closeLabel")
    (parent? := ← jsElementField? opts "parent")
  let panel := shell.panel
  let behavior := PanelBehavior.make
    (← jsStringField opts "mode") (← jsStringField opts "placement")
  let (placementOpts, boundary?) ← readPlacementOptions opts
  let renderBody? : Option (Js.Function2 Element Js.Any Unit) ← jsFnField? opts "renderBody"
  let onHide? : Option (Js.Function0 Unit) ← jsFnField? opts "onHide"
  let active ← RuntimeRef.new (none : Option Element)
  let timer ← scope.hideTimer
  let onHide : DomM Unit := do
    timer.cancel
    active.set none
    if let some fn := onHide? then fn.callVoid
  let s ← createPreviewSurface bridge ctrl.registry shell behavior
      (placementOpts := placementOpts) (boundary? := boundary?) (trigger := active.get)
      (dismissOnOutside := false) (onHide := onHide)

  let setBehavior (arg : Js.Any) : DomM Unit := do
    let cur ← s.behaviorRef.get
    s.setBehavior (PanelBehavior.make (← jsStringField arg "mode") (← jsStringField arg "placement")
      cur.mode cur.placement)
  let showFilled (request : Js.Any) : DomM Unit := do
    let heading ← jsStringField request "heading"
    let some content ← jsFieldOpt request "content" | return ()
    let anchor? ← jsElementField? request "anchor"
    match renderBody? with
    | some render => s.showCustom heading anchor? fun body => render.callVoid body content
    | none => s.showHtml heading (← jsAsString content) anchor?

  let showPreview (content : Js.Any) : DomM Unit := do
    let key ← jsStringField content "previewKey"
    if key.isEmpty then return ()
    let onShown? : Option (Js.Function0 Unit) ← jsFnField? content "onShown"
    let anchor? ← jsElementField? content "anchor"
    -- Escape also cancels a first selection while it is still loading. An
    -- external entry without a body leaves an existing preview untouched.
    s.armDismissal
    let current ← s.beginRequest
    let skip : DomM Unit := do
      if ← isHidden panel then s.dismissal.remove
    ctrl.typed.resolve key current (panelKey := "surface") (onBodyless? := some skip) fun body target => do
      let label := target.headerLabel?.getD ""
      let title := target.titleOr (if label.isEmpty then key else label)
      s.showResolved title body anchor? (target.headerHref?.getD "") (if label == title then "" else label)
      if ← current then
        if let some fn := onShown? then fn.callVoid

  if let some canvas ← jsElementField? opts "canvas" then
    if let some requestFor ← jsFnField? opts "requestFor" then
      bindPreviewNodes s canvas requestFor showPreview (← jsFnField? opts "handleGroup") active timer

  return toAny (← js%{
    "panel" := panel,
    "setBehavior" := ← scope.command setBehavior,
    "show" := ← scope.command showFilled,
    "showPreview" := ← scope.command showPreview,
    "hide" := ← scope.command fun _ => s.close,
    "position" := ← scope.command fun a => do s.position (← Js.cast? (target := Element) a)
  })

def PageController.bindAnchoredPopover (ctrl : PageController) (opts : Js.Any) : DomM Js.Any :=
  VersoBlueprint.Vir.PageUi.bindAnchoredPopover ctrl.scope opts

end VersoBlueprint.Vir.PageUi
