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

One page scope owns the placement tracker, inline and relation panels,
template descriptors and graph bindings. Inline bootstrap JS opens hash-target
`<details>` synchronously so deep links require zero VIR requests.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open Lean.Vir.Browser

structure PageController where
  typed : TypedPreviews
  tracker : PlacementTracker
  registry : DismissRegistry

def PageController.scope (ctrl : PageController) : DomScope := ctrl.typed.bridge.scope

def mountPageController (scope : DomScope) (bridgeObj : @& Js.Object) : DomM PageController := do
  let typed ← TypedPreviews.create (← parseHostBridge scope bridgeObj)
  let tracker ← PlacementTracker.create scope
  let registry ← RuntimeRef.new (#[] : Array (Element × DomM Unit))
  scope.addDisposer (registry.set #[])
  mountInlinePreview typed tracker registry
  mountRelationPanels typed tracker registry
  let _ ← bindTemplatePreviewDescriptors typed tracker registry
  return { typed, tracker, registry }

def PageController.hideAllPopups (ctrl : PageController) (root? : Option Element) : DomM Unit :=
  hidePreviewSurfaces ctrl.tracker ctrl.registry root?

def PageController.refreshTemplates (ctrl : PageController) (root? : Option Element) : DomM Nat :=
  bindTemplatePreviewDescriptors ctrl.typed ctrl.tracker ctrl.registry root?

def PageController.createSurface (ctrl : PageController) (opts : Js.Any) : DomM Js.Any :=
  createExternalSurface ctrl.typed.bridge ctrl.tracker ctrl.registry
    (fun key isCurrent display =>
      -- The graph opens nothing for a node without a preview body.
      ctrl.typed.resolve key isCurrent display (panelKey := "surface") (showBodyless := false))
    opts

def PageController.bindAnchoredPopover (ctrl : PageController) (opts : Js.Any) : DomM Js.Any :=
  VersoBlueprint.Vir.PageUi.bindAnchoredPopover ctrl.scope opts

end VersoBlueprint.Vir.PageUi
