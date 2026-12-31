/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

meta import Vir.Attributes
public import VersoBlueprintVir.ExternalMarkup
public import VersoBlueprintVir.Manifest
public import VersoBlueprintVir.DeclSnippet
public import VersoBlueprintVir.PageUi
public import Vir.Browser
public import Vir.Js

open VersoBlueprint.Runtime.ManifestPolicy
open scoped Lean.Vir.Js

/-- Production external-markup selection policy via typed VIR call (zero JSON). -/
@[vir_export]
public def VersoBlueprint.ExternalMarkup.selectMarkup
    (input : VersoBlueprint.ExternalMarkup.Input) :
    VersoBlueprint.ExternalMarkup.Selection :=
  VersoBlueprint.ExternalMarkup.select input

open Lean.Vir
open VersoBlueprint.Vir.PageUi
open VersoBlueprint.Vir.Manifest

@[vir_export]
public def VersoBlueprint.Manifest.resolveLabel
    (entry : Js.Function1 Js.String Js.Any) (file : Js.Object)
    (rawLabel rawFacet : String) (explicitFacet : Bool) : RuntimeM LookupResult :=
  resolveLabelM (readByKey? entry) (readCandidates file) rawLabel rawFacet explicitFacet

/-- Build the shared preview panel DOM shell directly in `DomM`. -/
@[vir_export]
public def VersoBlueprint.PageUi.createPreviewPanel
    (id roleClass eyebrowText closeLabel mode placement : String)
    (parent : @& Lean.Vir.Js.Any)
    (append : Bool) :
    Lean.Vir.Browser.DomM Lean.Vir.Browser.Element := do
  let parent? ← Js.cast? (target := Lean.Vir.Browser.Element) parent
  VersoBlueprint.Vir.PageUi.createPreviewPanel id roleClass eyebrowText closeLabel mode placement parent? append

/-- Mount the page's inline, relation and template previews and return the controller. -/
@[vir_export]
public def VersoBlueprint.PageUi.mountPage
    (bridge : @& Lean.Vir.Js.Object) :
    Lean.Vir.Browser.DomM Lean.Vir.Js.Object := VersoBlueprint.Vir.PageUi.DomScope.mount fun scope => do
  let ctrl ← VersoBlueprint.Vir.PageUi.mountPageController scope bridge
  let hideAllFn ← Lean.Vir.Browser.DomM.domCallback fun rootVal => do
    ctrl.hideAllPopups (← Js.cast? (target := Lean.Vir.Browser.Element) rootVal)
  let refreshTemplatesFn ← Lean.Vir.Browser.DomM.domCallback fun rootVal => do
    let _ ← ctrl.refreshTemplates (← Js.cast? (target := Lean.Vir.Browser.Element) rootVal)
  return ← js%{
    -- Graph listeners and renderers retire with the same mount as their Lean surfaces.
    "signal" := scope.signal,
    "hideAll" := hideAllFn,
    "refreshTemplates" := refreshTemplatesFn,
    "createSurface" := ← VersoBlueprint.Vir.PageUi.domFn1 ctrl.createSurface,
    "bindAnchoredPopover" := ← VersoBlueprint.Vir.PageUi.domFn1 ctrl.bindAnchoredPopover,
    "dispose" := ← Lean.Vir.Browser.DomM.domAction scope.dispose
  }
