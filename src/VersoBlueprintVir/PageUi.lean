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
  inline? : Option InlinePreviewController
  relations : RelationPanelController
  hashListener : Js EventListener

/-- Single active page controller stored in Lean (initialised lazily via `mountPage`). -/
private def installHashListener : DomM (Js EventListener) := do
  let _ ← openTargetDetails ""
  let listener ← EventListener.ofLean fun _ => do
    let _ ← openTargetDetails ""
  let win ← Window.current
  Window.addEventListener win (← jsStr "hashchange") listener
  return listener

def mountPageController (bridgeObj : @& Js.Object) : DomM PageController := do
  let bridge ← parseHostBridge bridgeObj
  let tracker ← PlacementTracker.create bridge
  let registry ← RuntimeRef.new (#[] : Array (Js Element × DomM Unit))
  let hashListener ← installHashListener
  let inline? ← mountInlinePreview bridge tracker registry
  let relations ← mountRelationPanels bridge tracker registry
  let _ ← bindTemplatePreviewDescriptors bridge tracker registry none
  return { bridge, tracker, registry, inline?, relations, hashListener }

def PageController.dispose (ctrl : PageController) : DomM Unit := do
  try
    if let some inlineCtrl := ctrl.inline? then
      inlineCtrl.dispose
    ctrl.relations.dispose
  finally
    try
      ctrl.tracker.dispose
    finally
      let win ← Window.current
      Window.removeEventListener win (← jsStr "hashchange") ctrl.hashListener
      ctrl.registry.set #[]

def PageController.hideAllPopups (ctrl : PageController) (root? : Option (Js Element)) : DomM Unit :=
  hidePreviewSurfaces ctrl.tracker ctrl.registry root?

def PageController.refreshTemplates (ctrl : PageController) (root? : Option (Js Element)) : DomM Nat :=
  bindTemplatePreviewDescriptors ctrl.bridge ctrl.tracker ctrl.registry root?

end VersoBlueprint.Vir.PageUi
