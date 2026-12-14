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
public import VersoBlueprintVir.PageUi.RealizationPopup
public import VersoBlueprintVir.PageUi.Template

public section

/-!
Top-level Page UI controller for Blueprint pages (`VersoBlueprintVir.PageUi`).

Owns the single per-page `PlacementTracker`, `DismissRegistry`, delegated
`InlinePreviewController`, delegated `RelationPanelController`, delegated
`RealizationPopupController`, and `[data-bp-template-preview-root]` binder, with
unified `MonadFinally`-safe `dispose`. Hash-target `<details>` opening runs
synchronously in inline bootstrap JS, so deep links to them need no VIR requests. A
deep link to a realization popup mounts the page UI, which opens it.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupPlacement
open VersoBlueprint.Runtime.PopupState

structure PageController where
  typed : TypedPreviews
  tracker : PlacementTracker
  registry : DismissRegistry
  scope : DomScope
  inline? : Option InlinePreviewController
  relations : RelationPanelController
  realizations : RealizationPopupController

def mountPageController (bridgeObj : @& Js.Object) : DomM PageController := do
  let typed ← TypedPreviews.create (← parseHostBridge bridgeObj)
  let tracker ← PlacementTracker.create
  let registry ← RuntimeRef.new (#[] : Array (Element × DomM Unit))
  let scope ← DomScope.create
  let inline? ← mountInlinePreview typed tracker registry
  let relations ← mountRelationPanels typed tracker registry
  let realizations ← mountRealizationPopups typed.bridge tracker registry
  realizations.openAddressed
  let _ ← bindTemplatePreviewDescriptors typed tracker registry scope none
  return { typed, tracker, registry, scope, inline?, relations, realizations }

def PageController.dispose (ctrl : PageController) : DomM Unit := do
  try
    if let some inlineCtrl := ctrl.inline? then
      inlineCtrl.dispose
    try
      ctrl.relations.dispose
    finally
      ctrl.realizations.dispose
  finally
    try
      ctrl.scope.dispose
    finally
      try
        ctrl.tracker.dispose
      finally
        ctrl.registry.set #[]
        ctrl.typed.castStateRef.set none

def PageController.hideAllPopups (ctrl : PageController) (root? : Option Element) : DomM Unit :=
  hidePreviewSurfaces ctrl.tracker ctrl.registry root?

def PageController.refreshTemplates (ctrl : PageController) (root? : Option Element) : DomM Nat :=
  bindTemplatePreviewDescriptors ctrl.typed ctrl.tracker ctrl.registry ctrl.scope root?

def PageController.createSurface (ctrl : PageController) (opts : Js.Any) : DomM Js.Any :=
  createExternalSurface ctrl.typed.bridge ctrl.tracker ctrl.registry ctrl.scope
    (fun key isCurrent display =>
      -- The graph opens nothing for a node without a preview body.
      ctrl.typed.resolve key isCurrent display (panelKey := "surface") (showBodyless := false))
    opts

def PageController.bindAnchoredPopover (ctrl : PageController) (opts : Js.Any) : DomM Js.Any :=
  VersoBlueprint.Vir.PageUi.bindAnchoredPopover ctrl.scope opts

end VersoBlueprint.Vir.PageUi
