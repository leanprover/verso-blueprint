/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

meta import Vir.Attributes
public import VersoBlueprintVir.ExternalMarkup
import VersoBlueprint.Lib.HtmlId
public import VersoBlueprintRuntime.ManifestPolicy
public import Vir.Js

open VersoBlueprint.Runtime.ManifestPolicy

/-- Production external-markup selection policy via typed VIR call (zero JSON). -/
@[vir_export]
public def VersoBlueprint.ExternalMarkup.selectMarkup
    (input : VersoBlueprint.ExternalMarkup.Input) :
    VersoBlueprint.ExternalMarkup.Selection :=
  VersoBlueprint.ExternalMarkup.select input

/-- Reuse the native DOM-id encoding; counters and DOM construction stay in JS. -/
@[vir_export]
public def VersoBlueprint.HtmlId.encode (key : String) : String :=
  Informal.HtmlId.key key

private def jsIsPresent (value : Lean.Vir.Js.Any) : Lean.Vir.RuntimeM Bool := do
  let isUndef ← Lean.Vir.JsValue.toBool
    (← Lean.Vir.Js.UndefinedOr.isUndefined (Lean.Vir.Js.UndefinedOr.ofJs value))
  if isUndef then return false
  let nullable ← Lean.Vir.Js.Nullable.ofJs value
  let isN ← Lean.Vir.JsValue.toBool (← Lean.Vir.Js.Nullable.isNull nullable)
  return !isN

private def jsStringField? (obj : Lean.Vir.Js.Any) (field : String) :
    Lean.Vir.RuntimeM (Option String) := do
  let raw ← Lean.Vir.Js.Object.get obj (← Lean.Vir.JsValue.ofString field)
  match ← Lean.Vir.Js.cast? (target := String) raw with
  | some s => return some (← Lean.Vir.JsValue.toString s)
  | none => return none

private def jsStringField (obj : Lean.Vir.Js.Any) (field : String) :
    Lean.Vir.RuntimeM String :=
  return (← jsStringField? obj field).getD ""

private def jsBoolField (obj : Lean.Vir.Js.Any) (field : String) :
    Lean.Vir.RuntimeM Bool := do
  let raw ← Lean.Vir.Js.Object.get obj (← Lean.Vir.JsValue.ofString field)
  match ← Lean.Vir.Js.cast? (target := Bool) raw with
  | some b => Lean.Vir.JsValue.toBool b
  | none => return false

private def readEntryMeta? (obj : Lean.Vir.Js.Any) :
    Lean.Vir.RuntimeM (Option EntryMeta) := do
  if !(← jsIsPresent obj) then return none
  let key ← jsStringField obj "key"
  if (trim key).isEmpty then return none
  let label? ← jsStringField? obj "label"
  let facet? ← jsStringField? obj "facet"
  return some {
    key
    targetKind := ← jsStringField obj "targetKind"
    label := label?.getD ""
    hasLabel := label?.isSome
    authoredLabel := ← jsStringField obj "authoredLabel"
    facet := facet?.getD ""
    hasFacet := facet?.isSome
    defaultPreview := ← jsBoolField obj "defaultPreview"
    href := ← jsStringField obj "href"
  }

private def readCandidateArray (indexObj : @& Lean.Vir.Js.Object) (key : String) :
    Lean.Vir.RuntimeM (Array EntryMeta) := do
  let raw ← Lean.Vir.Js.Object.get indexObj (← Lean.Vir.JsValue.ofString key)
  if !(← jsIsPresent raw) then return #[]
  let lenRaw ← Lean.Vir.Js.Object.get raw (← Lean.Vir.JsValue.ofString "length")
  let len ← match ← Lean.Vir.Js.cast? (target := Float) lenRaw with
    | some f => pure (← Lean.Vir.JsValue.toFloat f).toUInt32.toNat
    | none => return #[]
  let mut out : Array EntryMeta := Array.mkEmpty len
  for i in [:len] do
    let item ← Lean.Vir.Js.Object.get raw (← Lean.Vir.JsValue.ofString (toString i))
    if let some entry ← readEntryMeta? item then
      out := out.push entry
  return out

/-- Zero-copy lazy label resolution via Js.Object handles (0 ms VIR prep, zero JSON). -/
@[vir_export]
public def VersoBlueprint.Manifest.resolveLabel
    (defaultByLabel : @& Lean.Vir.Js.Object)
    (entriesByKey : @& Lean.Vir.Js.Object)
    (entriesByLabel : @& Lean.Vir.Js.Object)
    (rawLabel rawFacet : String)
    (explicitFacet : Bool) :
    Lean.Vir.RuntimeM LookupResult := do
  let label := trim rawLabel
  let requestedFacet := if explicitFacet then trim rawFacet else ""
  let hasExplicit := !requestedFacet.isEmpty
  let effFacet := if hasExplicit then requestedFacet else "statement"
  if label.isEmpty then
    return resolveLabelMeta none none #[] rawLabel rawFacet explicitFacet
  let defaultEntry? ←
    if !hasExplicit then
      readEntryMeta? (← Lean.Vir.Js.Object.get defaultByLabel (← Lean.Vir.JsValue.ofString label))
    else
      pure none
  if defaultEntry?.isSome then
    return resolveLabelMeta defaultEntry? none #[] rawLabel rawFacet explicitFacet
  let exactKey := previewKey label effFacet
  let exactEntry? ←
    readEntryMeta? (← Lean.Vir.Js.Object.get entriesByKey (← Lean.Vir.JsValue.ofString exactKey))
  if exactEntry?.any (isBlockEntryForLabel · label) then
    return resolveLabelMeta none exactEntry? #[] rawLabel rawFacet explicitFacet
  let candidates ← readCandidateArray entriesByLabel label
  return resolveLabelMeta defaultEntry? exactEntry? candidates rawLabel rawFacet explicitFacet

/-- Zero-copy lazy declaration resolution via Js.Object handles (0 ms VIR prep, zero JSON). -/
@[vir_export]
public def VersoBlueprint.Manifest.resolveDeclaration
    (entriesByKey : @& Lean.Vir.Js.Object)
    (declsByLabel : @& Lean.Vir.Js.Object)
    (rawDecl : String) :
    Lean.Vir.RuntimeM LookupResult := do
  let decl := trim rawDecl
  if decl.isEmpty then
    return resolveDeclarationMeta none #[] rawDecl
  let exactKey := declarationPreviewKey decl
  let exactEntry? ←
    readEntryMeta? (← Lean.Vir.Js.Object.get entriesByKey (← Lean.Vir.JsValue.ofString exactKey))
  if exactEntry?.any (·.targetKind == "leanDecl") then
    return resolveDeclarationMeta exactEntry? #[] rawDecl
  let candidates ← readCandidateArray declsByLabel decl
  return resolveDeclarationMeta exactEntry? candidates rawDecl

/-- Source selection/reference policy via typed VIR call (zero JSON). -/
@[vir_export]
public def VersoBlueprint.Manifest.inspectSource
    (input : SourceInspectInput) : SourceInspectResult :=
  inspectSourceMeta input
