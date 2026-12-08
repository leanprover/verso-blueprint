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

Owns the single per-page `PlacementTracker`, `DismissRegistry`, hash-target
`<details>` opener, delegated `InlinePreviewController`, delegated
`RelationPanelController`, and `[data-bp-template-preview-root]` binder,
with unified `MonadFinally`-safe `dispose`.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupPlacement
open VersoBlueprint.Runtime.PopupState

structure PageController where
  bridge : HostBridge
  tracker : PlacementTracker
  registry : DismissRegistry
  scope : DomScope
  inline? : Option InlinePreviewController
  relations : RelationPanelController

def mountPageController (bridgeObj : @& Js.Object) : DomM PageController := do
  let bridge ← parseHostBridge bridgeObj
  let tracker ← PlacementTracker.create
  let registry ← RuntimeRef.new (#[] : Array (Element × DomM Unit))
  let scope ← DomScope.create
  let _ ← openTargetDetails ""
  let win ← Window.current
  scope.on win "hashchange" fun _ => do
    let _ ← openTargetDetails ""
  let inline? ← mountInlinePreview bridge tracker registry
  let relations ← mountRelationPanels bridge tracker registry
  let _ ← bindTemplatePreviewDescriptors bridge tracker registry scope none
  return { bridge, tracker, registry, scope, inline?, relations }

def PageController.dispose (ctrl : PageController) : DomM Unit := do
  try
    if let some inlineCtrl := ctrl.inline? then
      inlineCtrl.dispose
    ctrl.relations.dispose
  finally
    try
      ctrl.scope.dispose
    finally
      try
        ctrl.tracker.dispose
      finally
        ctrl.registry.set #[]

def PageController.hideAllPopups (ctrl : PageController) (root? : Option Element) : DomM Unit :=
  hidePreviewSurfaces ctrl.tracker ctrl.registry root?

def PageController.refreshTemplates (ctrl : PageController) (root? : Option Element) : DomM Nat :=
  bindTemplatePreviewDescriptors ctrl.bridge ctrl.tracker ctrl.registry ctrl.scope root?

def PageController.createSurface (ctrl : PageController) (opts : Js.Any) : DomM Js.Any :=
  createExternalSurface ctrl.bridge ctrl.tracker ctrl.registry ctrl.scope opts

def PageController.bindAnchoredPopover (ctrl : PageController) (opts : Js.Any) : DomM Js.Any :=
  VersoBlueprint.Vir.PageUi.bindAnchoredPopover ctrl.scope opts

end VersoBlueprint.Vir.PageUi
