/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

meta import Vir.Attributes
public import VersoBlueprintVir.ExternalMarkup
public import VersoBlueprintVir.DeclSnippet
public import VersoBlueprintVir.PageUi
public import Vir.Browser
public import Vir.Js

open scoped Lean.Vir.Js

/-- Production external-markup selection policy via typed VIR call (zero JSON). -/
@[vir_export]
public def VersoBlueprint.ExternalMarkup.selectMarkup
    (input : VersoBlueprint.ExternalMarkup.Input) :
    VersoBlueprint.ExternalMarkup.Selection :=
  VersoBlueprint.ExternalMarkup.select input

open Lean.Vir
open VersoBlueprint.Vir.PageUi

/-- Mount the page's inline, relation and template previews and return the controller. -/
@[vir_export]
public def VersoBlueprint.PageUi.mountPage
    (bridge : @& Lean.Vir.Js.Object) :
    Lean.Vir.Browser.DomM Lean.Vir.Js.Object := VersoBlueprint.Vir.PageUi.DomScope.mount fun scope => do
  let ctrl ← VersoBlueprint.Vir.PageUi.mountPageController scope bridge
  let hideAllFn ← scope.command fun rootVal => do
    ctrl.hideAllPopups (← Js.cast? (target := Lean.Vir.Browser.Element) rootVal)
  let refreshTemplatesFn ← scope.command fun rootVal => do
    let _ ← ctrl.refreshTemplates (← Js.cast? (target := Lean.Vir.Browser.Element) rootVal)
  return ← js%{
    -- Graph listeners and renderers retire with the same mount as their Lean surfaces.
    "signal" := scope.signal,
    "hideAll" := hideAllFn,
    "refreshTemplates" := refreshTemplatesFn,
    "createSurface" := ← VersoBlueprint.Vir.PageUi.domFn1 ctrl.createSurface,
    "bindAnchoredPopover" := ← VersoBlueprint.Vir.PageUi.domFn1 ctrl.bindAnchoredPopover,
    "dispose" := ← scope.command fun _ => scope.dispose
  }
