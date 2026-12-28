/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import Vir.Browser
public import Vir.Js
public import VersoBlueprint.Lib.BrowserString
public import VersoBlueprintRuntime.PopupPlacement

public section

/-!
Shared DOM helpers and RAII `DomScope` for `VersoBlueprintVir.PageUi`.

Built directly on `Vir.Browser` nominal DOM views (`Element`, `HTMLElement`,
`HTMLDetailsElement`, `EventTarget`, `MouseEvent`, `FocusEvent`, `DOMRect`),
`CoeOut` upcasts, inherited dot notation, and nominal `Js.String`.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open scoped Lean.Vir.Js
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupPlacement

/-- One lifetime for DOM listeners, timers, promise callbacks and owned resources.
An opening that ends before its page gets a signal that aborts with either. -/
structure DomScope where
  signal : AbortSignal
  private abort : DomM Unit
  private disposers : RuntimeRef (Array (DomM Unit))

def DomScope.create (parent? : Option DomScope := none) : DomM DomScope := do
  let controller ← AbortController.create
  let own ← controller.getSignal
  let signal ← match parent? with
    | none => pure own
    | some parent => AbortSignal.any (← js#[parent.signal, own])
  return { signal, abort := controller.abort, disposers := ← RuntimeRef.new #[] }

def DomScope.addDisposer (scope : DomScope) (cleanup : DomM Unit) : DomM Unit := do
  if ← scope.signal.aborted then cleanup
  else scope.disposers.modify (·.push cleanup)

/-- Detach the stack before aborting so even a reentrant dispose runs it once.
No listener or timer can observe the ensuing cleanup. Drain in reverse order,
reporting the first error only after giving every resource a turn. -/
def DomScope.dispose (scope : DomScope) : DomM Unit := do
  let disposers ← scope.disposers.modifyGet fun arr => (arr, #[])
  try
    scope.abort
  finally
    let mut failure := none
    for cleanup in disposers.reverse do
      try cleanup
      catch e => if failure.isNone then failure := some e
    if let some e := failure then throw e

/-- A failed mount has no caller to dispose the partially bound page. -/
def DomScope.mount (setup : DomScope → DomM α) : DomM α := do
  let scope ← DomScope.create
  try setup scope
  catch e =>
    scope.dispose
    throw e

/-- Delegated pointer and focus handlers also accept synthetic base events. -/
def DomScope.on (scope : DomScope) (target : EventTarget) (name : String)
    (handler : Event → DomM Unit) (capture : Bool := false) : DomM Unit := do
  target.addEventListener name handler capture (signal := scope.signal)

/-- Narrow once at the native boundary using VIR's event map. -/
def DomScope.onKeydown (scope : DomScope) (target : EventTarget)
    (handler : KeyboardEvent → DomM Unit) : DomM Unit := do
  target.addEventListener "keydown" handler (signal := scope.signal)

/-- A popup owns at most one pending hide. VIR cancels the native timer on
abort. Clear it earlier when a new hover supersedes it and forget the handle
before calling the action, which can itself schedule another hide. -/
structure HideTimer where
  private signal : AbortSignal
  private pending : RuntimeRef (Option Timeout)

def DomScope.hideTimer (scope : DomScope) : DomM HideTimer := do
  return { signal := scope.signal, pending := ← RuntimeRef.new none }

def HideTimer.cancel (timer : HideTimer) : DomM Unit := do
  if let some tok ← timer.pending.modifyGet fun cur => (cur, none) then
    unless ← timer.signal.aborted do Timer.clearTimeout tok

def HideTimer.schedule (timer : HideTimer) (hide : DomM Unit) (delay : Float := 180) :
    DomM Unit := do
  timer.cancel
  let tok? ← timer.signal.delay? (do timer.pending.set none; hide) delay
  timer.pending.set tok?

/-- Browser services supplied when mounting the page controller. -/
structure HostBridge where
  /-- Page lifetime, independent of individual surface requests. -/
  scope : DomScope
  /-- Entry lookups fulfill with an entry or null and reject with a normalized load error. -/
  loadFragment : Js.Function1 Js.String (Js.Promise Js.Any)
  /-- `hydrate(root, renderMath)`. The relation shell only needs its links bound. -/
  hydrate : Js.Function2 Element (Js Bool) Unit
  /-- `ensureReactHost()` -> `Promise`, settled once the React host can render typed popups -/
  ensureReactHost : Js.Function0 (Js.Promise Js.Any)
  /-- `loadManifestEntry(key)` -> `Promise<ManifestEntry | null>` -/
  loadManifestEntry : Js.Function1 Js.String (Js.Promise Js.Any)
  /-- Synchronous member lookup in the already loaded manifest. -/
  manifestEntry : Js.Function1 Js.String Js.Any
  /-- Optional `resolveLabel(label, opts)` -> `Promise<BlueprintResolveLabelResult>` -/
  resolveLabel? : Option (Js.Function2 Js.String Js.Any (Js.Promise Js.Any)) := none
  /-- Transport a generated data path using the page's configured provider. -/
  fetchChunk : Js.Function2 Js.String AbortSignal (Js.Promise Js.Any)
  reportChunkFailure : Js.Function2 Js.String Js.String Unit
  /-- Optional `resolveMathComponent(explicitPrelude?)` -> React `MathFormula` component or `null` -/
  resolveMathComponent? : Option (Js.Function1 Js.Any Js.Any) := none

def jsStr (s : String) : RuntimeM Js.String :=
  JsValue.ofString s

def jsNullStr (s : String) : RuntimeM (Js.Nullable Js.String) := do
  return Js.Nullable.ofJs (← jsStr s)

@[inline] def toAny {α : Type} [JsHandleView α] (v : α) : Js.Any :=
  Js.erase v

@[inline] def jsNull : RuntimeM Js.Any :=
  toAny <$> Js.Nullable.null (α := Js.Any)

@[inline] def domFn0 {α : Type} [JsHandleView α] (f : DomM α) : DomM (Js.Function0 α) :=
  Js.Function.ofLean0 f.toRuntime

@[inline] def domFn1 {α β : Type} [JsHandleView α] [JsHandleView β] (f : α → DomM β) :
    DomM (Js.Function1 α β) :=
  Js.Function.ofLean fun a => (f a).toRuntime

@[inline] def domFn2Void {α β : Type} [JsHandleView α] [JsHandleView β]
    (f : α → β → DomM Unit) : DomM (Js.Function2 α β Unit) :=
  Js.Function.ofLean2Void fun a b => (f a b).toRuntime

@[inline] def domFn3 {α β γ δ : Type} [JsHandleView α] [JsHandleView β] [JsHandleView γ] [JsHandleView δ]
    (f : α → β → γ → DomM δ) : DomM (Js.Function3 α β γ δ) :=
  Js.Function.ofLean3 fun a b c => (f a b c).toRuntime

@[inline] def domFn3Void {α β γ : Type} [JsHandleView α] [JsHandleView β] [JsHandleView γ]
    (f : α → β → γ → DomM Unit) : DomM (Js.Function3 α β γ Unit) :=
  Js.Function.ofLean3Void fun a b c => (f a b c).toRuntime

def jsIsPresent (value : Js.Any) : RuntimeM Bool := do
  if ← Js.UndefinedOr.isUndefined (Js.UndefinedOr.ofJs value) then
    return false
  return !(Js.Nullable.ofJs value).isNull

def jsAsString? (v : Js.Any) : RuntimeM (Option String) := do
  match ← Js.cast? (target := Js.String) v with
  | some s => some <$> JsValue.toString s
  | none => return none

def jsAsString (v : Js.Any) : RuntimeM String :=
  return (← jsAsString? v).getD ""

def jsAsBool (v : Js.Any) : RuntimeM Bool := do
  match ← Js.cast? (target := Js Bool) v with
  | some b => JsValue.toBool b
  | none => return false

def jsAsArray? (v : @& Js.Any) : RuntimeM (Option (Js.Array Js.Any)) := do
  if ← Js.Array.isArray v then
    return some (JsHandleView.unsafeCast v)
  else
    return none

def jsField (obj : @& Js.Object) (name : String) : RuntimeM Js.Any := do
  Js.Object.get obj (← jsStr name)

def jsStringField? (obj : Js.Any) (name : String) : RuntimeM (Option String) := do
  jsAsString? (← Js.Object.get obj (← jsStr name))

def jsStringField (obj : Js.Any) (name : String) : RuntimeM String :=
  return (← jsStringField? obj name).getD ""

def jsBoolField (obj : Js.Any) (name : String) : RuntimeM Bool := do
  jsAsBool (← Js.Object.get obj (← jsStr name))

def jsFloatField? (obj : Js.Any) (name : String) : RuntimeM (Option Float) := do
  let raw ← Js.Object.get obj (← jsStr name)
  match ← Js.cast? (target := Js Float) raw with
  | some f =>
    let v ← JsValue.toFloat f
    if v.isFinite then return some v else return none
  | none => return none

def jsFieldOpt (obj : Js.Any) (name : String) : RuntimeM (Option Js.Any) := do
  if !(← jsIsPresent obj) then return none
  let raw ← Js.Object.get obj (← jsStr name)
  if ← jsIsPresent raw then return some raw else return none

def jsFnField? {α : Type} [JsHandleView α] (obj : Js.Any) (name : String) : RuntimeM (Option α) := do
  let some raw ← jsFieldOpt obj name | return none
  unless ← Js.Function.isFunction raw do return none
  return some (JsHandleView.unsafeCast raw)

def jsStringFieldD (obj : Js.Any) (name default : String) : RuntimeM String := do
  if !(← jsIsPresent obj) then return default
  let v ← jsStringField obj name
  return if v.isEmpty then default else v

def jsBoolFieldD (obj : Js.Any) (name : String) (default : Bool) : RuntimeM Bool := do
  if !(← jsIsPresent obj) then return default
  let raw ← Js.Object.get obj (← jsStr name)
  match ← Js.cast? (target := Js Bool) raw with
  | some b => JsValue.toBool b
  | none => return default

def jsElementField? (obj : Js.Any) (name : String) : DomM (Option Element) := do
  match ← jsFieldOpt obj name with
  | some raw => Js.cast? (target := Element) raw
  | none => return none

def jsTruthy (v : Js.Any) : RuntimeM Bool := do
  if !(← jsIsPresent v) then return false
  if let some b ← Js.cast? (target := Js Bool) v then
    return ← JsValue.toBool b
  if let some s ← Js.cast? (target := Js.String) v then
    return (← s.length) > (0 : Float)
  if let some f ← Js.cast? (target := Js Float) v then
    let n ← JsValue.toFloat f
    return n != (0 : Float) && !n.isNaN
  return true

def jsSet {α : Type} [JsHandleView α] (obj : @& Js.Object) (name : String) (val : α) : RuntimeM Unit := do
  Js.Object.set obj (← jsStr name) (toAny val)

def parseHostBridge (scope : DomScope) (obj : @& Js.Object) : DomM HostBridge := do
  let getFn {α : Type} [JsHandleView α] (name : String) : DomM α := do
    let raw ← Js.Object.get obj (← jsStr name)
    return JsHandleView.unsafeCast raw
  let getFnOpt {α : Type} [JsHandleView α] (name : String) : DomM (Option α) := do
    let raw ← Js.Object.get obj (← jsStr name)
    if ← jsIsPresent raw then
      return some (JsHandleView.unsafeCast raw)
    else
      return none
  return {
    scope
    loadFragment := ← getFn "loadFragment"
    hydrate := ← getFn "hydrate"
    ensureReactHost := ← getFn "ensureReactHost"
    loadManifestEntry := ← getFn "loadManifestEntry"
    manifestEntry := ← getFn "manifestEntry"
    resolveLabel? := ← getFnOpt "resolveLabel"
    fetchChunk := ← getFn "fetchChunk"
    reportChunkFailure := ← getFn "reportChunkFailure"
    resolveMathComponent? := ← getFnOpt "resolveMathComponent"
  }

/-- All page requests use VIR's pre-entry lifetime guard. A live surface
still checks that the result belongs to its current selection. -/
def DomScope.onSettled (scope : DomScope) {α : Type} [JsHandleView α]
    (promise : Js.Promise α) (onFulfilled : α → DomM Unit) (onRejected : Lean.Vir.Error → DomM Unit) :
    DomM (Js.Promise Js.Undefined) := do
  DomM.onSettled promise onFulfilled onRejected (signal := some scope.signal)

def setAttr (el : @& Element) (name value : String) : DomM Unit := do
  el.setAttribute (← jsStr name) (← jsStr value)

def removeAttr (el : @& Element) (name : String) : DomM Unit := do
  el.removeAttribute (← jsStr name)

def getAttr (el : @& Element) (name : String) : DomM String := do
  match Js.Nullable.toOption (← el.getAttribute (← jsStr name)) with
  | some s => JsValue.toString s
  | none => return ""

def getAttrTrimmed (el : @& Element) (name : String) : DomM String := do
  match Js.Nullable.toOption (← el.getAttribute (← jsStr name)) with
  | some s => JsValue.toString (← s.trim)
  | none => return ""

def setText (el : @& Element) (value : String) : DomM Unit := do
  el.setTextContent (← jsNullStr value)

def getTextTrimmed (el : @& Element) : DomM String := do
  let raw ← el.getTextContent
  JsValue.toString (← raw.trim)

def setHidden (el : @& Element) (hidden : Bool) : DomM Unit := do
  if let some htmlEl ← el.as? HTMLElement then
    htmlEl.setHidden (← JsValue.ofBool hidden)
  else if hidden then
    setAttr el "hidden" ""
  else
    removeAttr el "hidden"

def isHidden (el : @& Element) : DomM Bool := do
  el.hasAttribute (← js#"hidden")

def setStyleProp (style : @& CSSStyleDeclaration) (prop value : String) : DomM Unit := do
  style.setProperty (← jsStr prop) (← jsNullStr value)

def removeStyleProp (style : @& CSSStyleDeclaration) (prop : String) : DomM Unit := do
  let _ ← style.removeProperty (← jsStr prop)

def getStyleProp (style : @& CSSStyleDeclaration) (prop : String) : DomM String := do
  JsValue.toString (← style.getPropertyValue (← jsStr prop))

def querySel (el : @& Element) (selector : String) : DomM (Option Element) := do
  return Js.Nullable.toOption (← el.querySelector (← jsStr selector))

def querySelAllArray (el : @& Element) (selector : String) : DomM (Array Element) := do
  Js.NodeList.toLeanArray (← el.querySelectorAll (← jsStr selector))

def docQuerySelAllArray (doc : @& Document) (selector : String) : DomM (Array Element) := do
  Js.NodeList.toLeanArray (← doc.querySelectorAll (← jsStr selector))

def matchesSel (el : @& Element) (selector : String) : DomM Bool := do
  el.matchesSelector (← jsStr selector)

def closestEl (el : @& Element) (selector : String) : DomM (Option Element) := do
  return Js.Nullable.toOption (← el.closest (← jsStr selector))

def elContains (parent child : @& Element) : DomM Bool :=
  DOMNode.contains parent child

def createEl (doc : @& Document) (tag : String) (cls : String := "")
    (text? : Option String := none) : DomM Element := do
  let el ← doc.createElement (← jsStr tag)
  if !cls.isEmpty then setAttr el "class" cls
  if let some t := text? then setText el t
  return el

def clearChildren (el : @& Element) : DomM Unit := do
  el.replaceChildren (← js#[])

def addClass (el : @& Element) (cls : String) : DomM Unit := do
  (← el.getClassList).add (← jsStr cls)

def removeClass (el : @& Element) (cls : String) : DomM Unit := do
  (← el.getClassList).remove (← jsStr cls)

def toggleClass (el : @& Element) (cls : String) (force : Bool) : DomM Unit := do
  if force then addClass el cls else removeClass el cls

def readElementRect (el : @& Element) : DomM Rect := do
  let r ← el.getBoundingClientRect
  return {
    left := ← r.getLeft
    top := ← r.getTop
    right := ← r.getRight
    bottom := ← r.getBottom
  }

def eventTarget? (ev : @& Event) : DomM (Option Element) := do
  (← ev.getTarget).as? Element

def eventRelatedTarget? (ev : @& Event) : DomM (Option Element) := do
  if let some me ← ev.as? MouseEvent then
    return ← (← me.getRelatedTarget).as? Element
  if let some fe ← ev.as? FocusEvent then
    return ← (← fe.getRelatedTarget).as? Element
  return none

def eventDetail (ev : @& Event) : DomM Float := do
  if let some me ← ev.as? MouseEvent then
    me.getDetail
  else
    return (0 : Float)

def eventClientXY? (ev : @& Event) : DomM (Option (Float × Float)) := do
  if let some me ← ev.as? MouseEvent then
    let x ← me.getClientX
    let y ← me.getClientY
    if x.isFinite && y.isFinite then return some (x, y)
  return none

/-- Parse leading CSS pixel number (e.g. `"12px"`, `"1.5px"`, `"0px"`). -/
def parseCssPx (raw : String) : Float := Id.run do
  let zero : Float := (0 : Float)
  let ten : Float := (10 : Float)
  let mut i : Nat := 0
  let bytes := raw.toUTF8
  while i < bytes.size && (bytes[i]! == 32 || bytes[i]! == 9) do
    i := i + 1
  let mut neg := false
  if i < bytes.size && bytes[i]! == 45 then
    neg := true
    i := i + 1
  else if i < bytes.size && bytes[i]! == 43 then
    i := i + 1
  let mut intPart : Float := zero
  let mut hasDigits := false
  while i < bytes.size && bytes[i]! >= 48 && bytes[i]! <= 57 do
    hasDigits := true
    intPart := intPart * ten + (bytes[i]! - 48).toNat.toFloat
    i := i + 1
  let mut fracPart : Float := zero
  let mut fracScale : Float := (1 : Float)
  if i < bytes.size && bytes[i]! == 46 then
    i := i + 1
    while i < bytes.size && bytes[i]! >= 48 && bytes[i]! <= 57 do
      hasDigits := true
      fracScale := fracScale * ten
      fracPart := fracPart + (bytes[i]! - 48).toNat.toFloat / fracScale
      i := i + 1
  if !hasDigits then return zero
  else
    let v := intPart + fracPart
    return if neg then -v else v

/-- Format CSS pixel values with up to 2 decimal places without pulling in `Float.toString`. -/
def formatPx (v : Float) : String :=
  let zero : Float := (0 : Float)
  let neg := v < zero
  let absVal := if neg then -v else v
  let hundredths := (jsRound (absVal * (100 : Float))).toUInt32.toNat
  let whole := hundredths / 100
  let frac := hundredths % 100
  let sign := if neg && hundredths > 0 then "-" else ""
  if frac == 0 then
    s!"{sign}{whole}px"
  else if frac % 10 == 0 then
    s!"{sign}{whole}.{frac / 10}px"
  else if frac < 10 then
    s!"{sign}{whole}.0{frac}px"
  else
    s!"{sign}{whole}.{frac}px"

def escapeHtml (text : String) : String := Id.run do
  let mut out := ""
  for c in text.toList do
    match c with
    | '&' => out := out ++ "&amp;"
    | '<' => out := out ++ "&lt;"
    | '>' => out := out ++ "&gt;"
    | '"' => out := out ++ "&quot;"
    | '\'' => out := out ++ "&#39;"
    | other => out := out.push other
  return out

def focusElement (el : @& Element) : DomM Unit := do
  if let some htmlEl ← el.as? HTMLElement then
    htmlEl.focus

end VersoBlueprint.Vir.PageUi
