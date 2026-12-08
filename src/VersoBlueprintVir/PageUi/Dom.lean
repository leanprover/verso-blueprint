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
Shared DOM helpers and temporary host-bridge bindings for `VersoBlueprintVir.PageUi`.

Helpers marked `TEMPORARY` cover the 5 DOM gaps reported to `lean-vir` before
`v4.37.0-rc2` (`capture`-phase listeners, `MouseEvent`/`FocusEvent.relatedTarget`/
`detail`/`clientX`/`clientY`, `Element.isConnected`/`offsetParent`/scroll metrics,
and `Js.strictEqual`). Once `v4.37.0-rc2` lands, they collapse into direct
`Vir.Browser` calls.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupPlacement

/-- Host callbacks supplied once by JS during VIR-2a (retired in VIR-2b when render/data move to Lean). -/
structure HostBridge where
  /-- `resolvePreview(key, opts)` -> `Promise<BlueprintPreviewResult>` -/
  resolvePreview : Js.Function2 (Js String) Js.Any (Js.Promise Js.Any)
  /-- `renderHtmlInto(target, html, opts)` -/
  renderHtmlInto : Js.Function3 (Js Element) (Js String) Js.Any Unit
  /-- `hydrate(root, opts)` -/
  hydrate : Js.Function2 (Js Element) Js.Any Unit
  /-- `parseJson(raw)` -> parsed JS value or `null` -/
  parseJson : Js.Function1 (Js String) Js.Any
  /-- TEMPORARY until `Vir.Browser` adds capture-phase `addEventListener`. -/
  addCaptureListener : Js.Function3 Js.Any (Js String) (Js EventListener) Unit
  /-- TEMPORARY until `Vir.Browser` adds capture-phase `removeEventListener`. -/
  removeCaptureListener : Js.Function3 Js.Any (Js String) (Js EventListener) Unit
  /-- TEMPORARY until `Vir.Browser` exposes `Element.getClientRects` / `Element.attributes` / `HTMLElement.tabIndex`. -/
  copyRowLinkAttrs : Js.Function2 (Js Element) (Js Element) Unit
  /-- TEMPORARY until `Vir.Browser` exposes `Element.getClientRects`. -/
  hasClientRects : Js.Function1 (Js Element) (Js Bool)
  /-- TEMPORARY until `Vir.Browser` exposes `HTMLElement.setTabIndex`. -/
  setTabIndex : Js.Function2 (Js Element) (Js Float) Unit

def jsStr (s : String) : DomM (Js String) :=
  JsValue.ofString s

def jsNullStr (s : String) : DomM (Js.Nullable (Js String)) := do
  return Js.Nullable.ofJs (← jsStr s)

@[inline] def toAny {α : Type} [JsHandleView α] (v : α) : Js.Any :=
  Js.erase v

def jsIsPresent (value : Js.Any) : DomM Bool := do
  if ← Js.UndefinedOr.isUndefined (Js.UndefinedOr.ofJs value) then
    return false
  return !(Js.Nullable.ofJs value).isNull

def jsField (obj : @& Js.Object) (name : String) : DomM Js.Any := do
  Js.Object.get obj (← jsStr name)

def jsStringField (obj : Js.Any) (name : String) : DomM String := do
  let raw ← Js.Object.get obj (← jsStr name)
  match ← Js.cast? (target := Js String) raw with
  | some s => JsValue.toString s
  | none => return ""

def jsBoolField (obj : Js.Any) (name : String) : DomM Bool := do
  let raw ← Js.Object.get obj (← jsStr name)
  match ← Js.cast? (target := Js Bool) raw with
  | some b => JsValue.toBool b
  | none => return false

def jsFloatField (obj : Js.Any) (name : String) : DomM Float := do
  let raw ← Js.Object.get obj (← jsStr name)
  match ← Js.cast? (target := Js Float) raw with
  | some f => JsValue.toFloat f
  | none => return (0 : Float)

def jsFloatField? (obj : Js.Any) (name : String) : DomM (Option Float) := do
  let raw ← Js.Object.get obj (← jsStr name)
  match ← Js.cast? (target := Js Float) raw with
  | some f =>
    let v ← JsValue.toFloat f
    if v.isFinite then return some v else return none
  | none => return none

def parseHostBridge (obj : @& Js.Object) : DomM HostBridge := do
  let getFn {α : Type} [JsHandleView α] (name : String) : DomM α := do
    let raw ← Js.Object.get obj (← jsStr name)
    return JsHandleView.unsafeCast raw
  return {
    resolvePreview := ← getFn "resolvePreview"
    renderHtmlInto := ← getFn "renderHtmlInto"
    hydrate := ← getFn "hydrate"
    parseJson := ← getFn "parseJson"
    addCaptureListener := ← getFn "addCaptureListener"
    removeCaptureListener := ← getFn "removeCaptureListener"
    copyRowLinkAttrs := ← getFn "copyRowLinkAttrs"
    hasClientRects := ← getFn "hasClientRects"
    setTabIndex := ← getFn "setTabIndex"
  }

def setAttr (el : @& Js Element) (name value : String) : DomM Unit := do
  Element.setAttribute el (← jsStr name) (← jsStr value)

def removeAttr (el : @& Js Element) (name : String) : DomM Unit := do
  Element.removeAttribute el (← jsStr name)

def getAttr (el : @& Js Element) (name : String) : DomM String := do
  match Js.Nullable.toOption (← Element.getAttribute el (← jsStr name)) with
  | some s => JsValue.toString s
  | none => return ""

def getAttrTrimmed (el : @& Js Element) (name : String) : DomM String := do
  return Informal.BrowserString.trim (← getAttr el name)

def setText (el : @& Js Element) (value : String) : DomM Unit := do
  Element.setTextContent el (← jsNullStr value)

def getTextTrimmed (el : @& Js Element) : DomM String := do
  return Informal.BrowserString.trim (← JsValue.toString (← Element.getTextContent el))

def setHidden (el : @& Js Element) (hidden : Bool) : DomM Unit := do
  if hidden then
    setAttr el "hidden" ""
  else
    removeAttr el "hidden"

def isHidden (el : @& Js Element) : DomM Bool := do
  Element.hasAttribute el (← jsStr "hidden")

def setStyleProp (style : @& Js CSSStyleDeclaration) (prop value : String) : DomM Unit := do
  CSSStyleDeclaration.setProperty style (← jsStr prop) (← jsNullStr value)

def removeStyleProp (style : @& Js CSSStyleDeclaration) (prop : String) : DomM Unit := do
  let _ ← CSSStyleDeclaration.removeProperty style (← jsStr prop)

def getStyleProp (style : @& Js CSSStyleDeclaration) (prop : String) : DomM String := do
  JsValue.toString (← CSSStyleDeclaration.getPropertyValue style (← jsStr prop))

def querySel (el : @& Js Element) (selector : String) : DomM (Option (Js Element)) := do
  return Js.Nullable.toOption (← Element.querySelector el (← jsStr selector))

def docQuerySel (doc : @& Js Document) (selector : String) : DomM (Option (Js Element)) := do
  return Js.Nullable.toOption (← Document.querySelector doc (← jsStr selector))

def querySelAllArray (el : @& Js Element) (selector : String) : DomM (Array (Js Element)) := do
  Js.NodeList.toLeanArray (← Element.querySelectorAll el (← jsStr selector))

def docQuerySelAllArray (doc : @& Js Document) (selector : String) : DomM (Array (Js Element)) := do
  Js.NodeList.toLeanArray (← Document.querySelectorAll doc (← jsStr selector))

def matchesSel (el : @& Js Element) (selector : String) : DomM Bool := do
  Element.matchesSelector el (← jsStr selector)

def closestEl (el : @& Js Element) (selector : String) : DomM (Option (Js Element)) := do
  return Js.Nullable.toOption (← Element.closest el (← jsStr selector))

def elContains (parent child : @& Js Element) : DomM Bool :=
  Element.contains parent (Js.Nullable.ofJs (Element.toNode child))

/-- Exact DOM element identity without requiring `Js.strictEqual` (`a.contains(b) && b.contains(a)`). -/
def sameElement (a b : @& Js Element) : DomM Bool := do
  if ← elContains a b then
    elContains b a
  else
    return false

def createEl (doc : @& Js Document) (tag : String) (cls : String := "")
    (text? : Option String := none) : DomM (Js Element) := do
  let el ← Document.createElement doc (← jsStr tag)
  if !cls.isEmpty then setAttr el "class" cls
  if let some t := text? then setText el t
  return el

def clearChildren (el : @& Js Element) : DomM Unit := do
  let emptyArr ← Js.Array.empty
  Element.replaceChildren el emptyArr

def addClass (el : @& Js Element) (cls : String) : DomM Unit := do
  let list ← Element.getClassList el
  DOMTokenList.add list (← jsStr cls)

def removeClass (el : @& Js Element) (cls : String) : DomM Unit := do
  let list ← Element.getClassList el
  DOMTokenList.remove list (← jsStr cls)

def toggleClass (el : @& Js Element) (cls : String) (force : Bool) : DomM Unit := do
  if force then addClass el cls else removeClass el cls

def readElementRect (el : @& Js Element) : DomM Rect := do
  let r ← Element.getBoundingClientRect el
  return {
    left := ← DOMRect.getLeft r
    top := ← DOMRect.getTop r
    right := ← DOMRect.getRight r
    bottom := ← DOMRect.getBottom r
  }

/-- TEMPORARY until `Vir.Browser` exposes `Element.isConnected`. -/
def isElementConnected (el : @& Js Element) : DomM Bool :=
  jsBoolField (toAny el) "isConnected"

/-- TEMPORARY until `Vir.Browser` exposes `MouseEvent`/`FocusEvent.relatedTarget`. -/
def eventRelatedTarget? (ev : @& Js Event) : DomM (Option (Js Element)) := do
  let raw ← Js.Object.get ev (← jsStr "relatedTarget")
  Element.fromAny raw

/-- TEMPORARY until `Vir.Browser` exposes `MouseEvent.detail`. -/
def eventDetail (ev : @& Js Event) : DomM Float :=
  jsFloatField (toAny ev) "detail"

/-- TEMPORARY until `Vir.Browser` exposes `MouseEvent.clientX`/`clientY`. -/
def eventClientXY? (ev : @& Js Event) : DomM (Option (Float × Float)) := do
  match ← jsFloatField? (toAny ev) "clientX", ← jsFloatField? (toAny ev) "clientY" with
  | some x, some y => return some (x, y)
  | _, _ => return none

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

def focusElement (el : @& Js Element) : DomM Unit := do
  if let some htmlEl := Js.Nullable.toOption (← HTMLElement.fromElementNullable el) then
    HTMLElement.focus htmlEl

/-- Lightweight RAII disposer stack for DOM listeners and observers.
Disposers run in LIFO order with `MonadFinally` isolation, and `dispose` is idempotent. -/
structure DomScope where
  disposersRef : RuntimeRef (Array (DomM Unit))

def DomScope.create : DomM DomScope := do
  return { disposersRef := ← RuntimeRef.new #[] }

def DomScope.addDisposer (scope : DomScope) (cleanup : DomM Unit) : DomM Unit :=
  scope.disposersRef.modify (·.push cleanup)

def DomScope.dispose (scope : DomScope) : DomM Unit := do
  let disposers ← scope.disposersRef.modifyGet fun arr => (arr, #[])
  let rec runReverse : Nat → DomM Unit
    | 0 => pure ()
    | k + 1 =>
      if h : k < disposers.size then
        try
          disposers[k]
        finally
          runReverse k
      else
        runReverse k
  runReverse disposers.size

def DomScope.onElement (scope : DomScope) (el : Js Element) (eventType : String)
    (handler : Js Event → DomM Unit) : DomM Unit := do
  let listener ← EventListener.ofLean handler
  let evName ← jsStr eventType
  Element.addEventListener el evName listener
  scope.addDisposer (Element.removeEventListener el evName listener)

def DomScope.onDocument (scope : DomScope) (doc : Js Document) (eventType : String)
    (handler : Js Event → DomM Unit) : DomM Unit := do
  let listener ← EventListener.ofLean handler
  let evName ← jsStr eventType
  Document.addEventListener doc evName listener
  scope.addDisposer (Document.removeEventListener doc evName listener)

def DomScope.onWindow (scope : DomScope) (win : Js Window) (eventType : String)
    (handler : Js Event → DomM Unit) : DomM Unit := do
  let listener ← EventListener.ofLean handler
  let evName ← jsStr eventType
  Window.addEventListener win evName listener
  scope.addDisposer (Window.removeEventListener win evName listener)

def DomScope.onDocumentCapture (scope : DomScope) (bridge : HostBridge) (doc : Js Document)
    (eventType : String) (handler : Js Event → DomM Unit) : DomM Unit := do
  let listener ← EventListener.ofLean handler
  let evName ← jsStr eventType
  Js.Function.call3Void bridge.addCaptureListener (toAny doc) evName listener
  scope.addDisposer (Js.Function.call3Void bridge.removeCaptureListener (toAny doc) evName listener)

def DomScope.onWindowCapture (scope : DomScope) (bridge : HostBridge) (win : Js Window)
    (eventType : String) (handler : Js Event → DomM Unit) : DomM Unit := do
  let listener ← EventListener.ofLean handler
  let evName ← jsStr eventType
  Js.Function.call3Void bridge.addCaptureListener (toAny win) evName listener
  scope.addDisposer (Js.Function.call3Void bridge.removeCaptureListener (toAny win) evName listener)

def openTargetDetails (targetId : String) : DomM Bool := do
  let id ←
    if !targetId.isEmpty then
      pure targetId
    else do
      let win ← Window.current
      let loc ← Window.getLocation win
      let hash ← JsValue.toString (← Location.getHash loc)
      pure (if hash.startsWith "#" then (hash.drop 1).toString else hash)
  if id.isEmpty then
    return false
  let doc ← Document.current
  let some target := Js.Nullable.toOption (← Document.getElementById doc (← jsStr id))
    | return false
  let details? ←
    if ← matchesSel target "details" then pure (some target)
    else closestEl target "details"
  match details? with
  | none => return false
  | some details =>
    setAttr details "open" ""
    return true

end VersoBlueprint.Vir.PageUi
