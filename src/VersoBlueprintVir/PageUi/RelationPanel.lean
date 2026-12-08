/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.PageUi.Surface

public section

/-!
Relation popups (`uses`, `used by`, `group`) implemented directly in Lean `DomM`
using event delegation on `document`, lazy per-popup DOM construction,
`RuntimeRef RelationPopupState`, and full keyboard accessibility.

Replaces `src/VersoBlueprint/Informal/Block/relation-panel.mjs`.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupPlacement
open VersoBlueprint.Runtime.PopupState

private def relationDiagnosticHtml (detail : String) : String :=
  previewMessageHtml "error" "Preview unavailable"
    (if detail.isEmpty then "The preview cache content could not be loaded." else detail)

private def relationBadgeSpec? (code : String) : Option (String × String × String) :=
  match code with
  | "s" => some ("bp_relation_badge_axis bp_relation_badge_statement", "Declared in the statement", "statement")
  | "p" => some ("bp_relation_badge_axis bp_relation_badge_proof", "Declared in the proof", "proof")
  | "oa" => some ("bp_relation_badge_origin bp_relation_badge_origin_automatic", "Origin: automatic", "automatic")
  | "ia" => some ("bp_relation_badge_intent bp_relation_badge_intent_auxiliary", "Intent: auxiliary", "auxiliary")
  | "it" => some ("bp_relation_badge_intent bp_relation_badge_intent_technical", "Intent: technical", "technical")
  | _ => none

private structure RelationRow where
  index : Nat
  title : String
  previewKey : String
  label : String
  href : String
  initialActive : Bool
  current : Bool
  element : Js Element

private def jsArrayLen (arr : Js.Any) : DomM Nat := do
  if !(← jsIsPresent arr) then return 0
  let raw ← Js.Object.get arr (← jsStr "length")
  match ← Js.cast? (target := Js Float) raw with
  | some f => return (← JsValue.toFloat f).toUInt32.toNat
  | none => return 0

private def jsArrayGet (arr : Js.Any) (idx : Nat) : DomM Js.Any := do
  Js.Object.get arr (← jsStr (toString idx))

private def jsAsString (v : Js.Any) : DomM String := do
  match ← Js.cast? (target := Js String) v with
  | some s => JsValue.toString s
  | none => return ""

private def jsAsBool (v : Js.Any) : DomM Bool := do
  match ← Js.cast? (target := Js Bool) v with
  | some b => JsValue.toBool b
  | none => return false

private def createStatusMark (doc : @& Js Document) (statusVal : Js.Any) : DomM (Js Element) := do
  let mark ← createEl doc "span" "bp_relation_status"
  setAttr mark "aria-hidden" "true"
  if (← jsArrayLen statusVal) >= 2 then
    let sym ← jsAsString (← jsArrayGet statusVal 0)
    let clsSuffix ← jsAsString (← jsArrayGet statusVal 1)
    if !sym.isEmpty && !clsSuffix.isEmpty then
      addClass mark s!"bp_code_link_status_{clsSuffix}"
      let symEl ← createEl doc "span" "bp_code_status_symbol" (some sym)
      let _ ← Element.appendChild mark symEl
  return mark

/-- Build one relation list `<li>` matching `RelatedPanel.panelEntryDataHtml`:
`[title, previewKey?, label, href?, badgeCodes, active, status?, current]`. -/
private def createRelationRow (doc : @& Js Document) (idx : Nat) (entry : Js.Any) :
    DomM (Option RelationRow) := do
  if (← jsArrayLen entry) == 0 then return none
  let title ← jsAsString (← jsArrayGet entry 0)
  let previewKey ← jsAsString (← jsArrayGet entry 1)
  let label ← jsAsString (← jsArrayGet entry 2)
  let href ← jsAsString (← jsArrayGet entry 3)
  let badgesVal ← jsArrayGet entry 4
  let initialActive ← jsAsBool (← jsArrayGet entry 5)
  let statusVal ← jsArrayGet entry 6
  let current ← jsAsBool (← jsArrayGet entry 7)

  let item ← createEl doc "li" "bp_relation_item"
  if current then addClass item "bp_relation_item_current"
  if !previewKey.isEmpty then setAttr item "data-bp-relation-preview-key" previewKey
  if !label.isEmpty then setAttr item "data-bp-preview-header-label" label
  if !href.isEmpty then setAttr item "data-bp-preview-header-href" href

  let isLink := !href.isEmpty && !current
  let target ← createEl doc (if isLink then "a" else "span") "bp_relation_target"
  if isLink then setAttr target "href" href
  if !label.isEmpty then setAttr target "title" label
  let _ ← Element.appendChild target (← createStatusMark doc statusVal)
  let nameText := if title.isEmpty then label else title
  let _ ← Element.appendChild target (← createEl doc "span" "bp_relation_target_name" (some nameText))
  if current then
    let _ ← Element.appendChild target (← createEl doc "span" "bp_relation_current_tag" (some "this block"))
  let badgeCount ← jsArrayLen badgesVal
  for bi in [:badgeCount] do
    let code ← jsAsString (← jsArrayGet badgesVal bi)
    if let some (cls, bTitle, bText) := relationBadgeSpec? code then
      let badge ← createEl doc "span" s!"bp_relation_axis_badge {cls}" (some bText)
      setAttr badge "title" bTitle
      let _ ← Element.appendChild target badge
  let _ ← Element.appendChild item target
  return some { index := idx, title, previewKey, label, href, initialActive, current, element := item }

private def readRelationEntries (bridge : HostBridge) (wrap : @& Js Element) :
    DomM (Array RelationRow) := do
  let some script ← querySel wrap ":scope > script.bp-relation-entries"
    | return #[]
  let raw ← getTextTrimmed script
  Element.remove script
  if raw.isEmpty then return #[]
  let parsed ← Js.Function.call bridge.parseJson (← jsStr raw)
  let len ← jsArrayLen parsed
  let doc ← Document.current
  let mut rows := Array.mkEmpty len
  for i in [:len] do
    if let some row ← createRelationRow doc i (← jsArrayGet parsed i) then
      rows := rows.push row
  return rows

private structure RelationView where
  panel : Js Element
  surface : PreviewSurface
  rows : Array RelationRow
  headingStatus? : Option (Js Element)
  headingBadges? : Option (Js Element)

private structure RelationCtx where
  bridge : HostBridge
  tracker : PlacementTracker
  registry : DismissRegistry
  panelCounterRef : RuntimeRef Nat
  wrap : Js Element
  chip : Js Element
  configuredMode : String
  inSlide : Bool
  loadingHtml : String
  stateRef : RuntimeRef RelationPopupState
  viewRef : RuntimeRef (Option RelationView)
  hideTimerRef : RuntimeRef (Option (Js Timeout))
  outsideListenerRef : RuntimeRef (Option (Js EventListener))
  keydownListenerRef : RuntimeRef (Option (Js EventListener))

private def RelationCtx.cancelHide (ctx : RelationCtx) : DomM Unit := do
  if let some tok ← ctx.hideTimerRef.get then
    ctx.hideTimerRef.set none
    Timer.clearTimeout tok
  ctx.stateRef.modify RelationPopupState.cancelHide

private def RelationCtx.withinPopup (ctx : RelationCtx) (node? : Option (Js Element)) : DomM Bool := do
  let some node := node? | return false
  if ← elContains ctx.chip node then return true
  if let some v ← ctx.viewRef.get then
    if ← elContains v.panel node then return true
  return (← closestEl node ".bp_inline_preview_panel").isSome

private def RelationCtx.removeGlobalListeners (ctx : RelationCtx) : DomM Unit := do
  let doc ← Document.current
  if let some l ← ctx.outsideListenerRef.get then
    ctx.outsideListenerRef.set none
    Js.Function.call3Void ctx.bridge.removeCaptureListener (toAny doc) (← jsStr "pointerdown") l
  if let some l ← ctx.keydownListenerRef.get then
    ctx.keydownListenerRef.set none
    Document.removeEventListener doc (← jsStr "keydown") l

private def RelationCtx.hidePanelDom (ctx : RelationCtx) (v : RelationView) : DomM Unit := do
  setHidden v.panel true
  let _ ← v.surface.setBehavior (PanelBehavior.make ctx.configuredMode "anchored")
  if !ctx.inSlide then v.surface.position none
  setAttr ctx.chip "aria-expanded" "false"
  removeClass ctx.wrap "bp_relation_wrap_open"
  ctx.removeGlobalListeners

private def RelationCtx.closePopup (ctx : RelationCtx) : DomM Unit := do
  ctx.cancelHide
  let wasOpen ← ctx.stateRef.modifyGet fun s =>
    let (next, wo) := s.closePopup
    (wo, next)
  if !wasOpen then return ()
  let some v ← ctx.viewRef.get | return ()
  let doc ← Document.current
  let hadFocus ← match Js.Nullable.toOption (← Document.getActiveElement doc) with
    | some active => elContains v.panel active
    | none => pure false
  ctx.hidePanelDom v
  if hadFocus then focusElement ctx.chip

private def RelationCtx.scheduleHide (ctx : RelationCtx) (ev : Js Event) : DomM Unit := do
  let related? ← eventRelatedTarget? ev
  let within ← ctx.withinPopup related?
  let gen? ← ctx.stateRef.modifyGet fun s =>
    let (next, g?) := s.scheduleHide within
    (g?, next)
  if let some gen := gen? then
    if let some tok ← ctx.hideTimerRef.get then
      ctx.hideTimerRef.set none
      Timer.clearTimeout tok
    let tok ← Timer.setTimeout (do
      let shouldClose ← ctx.stateRef.modifyGet fun s =>
        let (next, ok) := s.fireHide gen
        (ok, next)
      if shouldClose then
        if let some v ← ctx.viewRef.get then
          if !(← isHidden v.panel) then
            ctx.hidePanelDom v) (180 : Float)
    ctx.hideTimerRef.set (some tok)

private def showRowMarks (v : RelationView) (row : RelationRow) : DomM Unit := do
  let (some hs, some hb) := (v.headingStatus?, v.headingBadges?) | return ()
  clearChildren hs
  if let some st ← querySel row.element ".bp_relation_status" then
    let cloned ← Element.cloneNode st true
    let _ ← Element.appendChild hs cloned
  clearChildren hb
  for badge in ← querySelAllArray row.element ".bp_relation_axis_badge" do
    let cloned ← Element.cloneNode badge true
    let _ ← Element.appendChild hb cloned

private def RelationCtx.activateRow (ctx : RelationCtx) (v : RelationView) (row : RelationRow) : DomM Unit := do
  if row.current then return ()
  let token ← ctx.stateRef.modifyGet fun s =>
    let (next, t) := s.beginRowActivation row.index
    (t, next)
  for other in v.rows do
    toggleClass other.element "bp_relation_item_active" (other.index == row.index)
  let noHydrateOpts ← Js.Object.empty
  Js.Object.set noHydrateOpts (← jsStr "hydrate") (toAny (← JsValue.ofBool false))
  Js.Object.set noHydrateOpts (← jsStr "renderMath") (toAny (← JsValue.ofBool false))
  let initialHtml :=
    if !row.previewKey.isEmpty then ctx.loadingHtml
    else relationDiagnosticHtml "This block has no rendered preview."
  v.surface.replaceBody row.title initialHtml (some row.element) (updateSource := true) (some (toAny noHydrateOpts))
  if let some previewLabel ← querySel v.panel ".bp_relation_preview_label" then
    if let some rowLink ← querySel row.element ":scope > a.bp_relation_target" then
      Js.Function.call2Void ctx.bridge.copyRowLinkAttrs previewLabel rowLink
  showRowMarks v row
  if row.previewKey.isEmpty then return ()
  let emptyOpts ← Js.Object.empty
  let prom ← Js.Function.call2 ctx.bridge.resolvePreview (← jsStr row.previewKey) (toAny emptyOpts)
  let onFulfilled ← Js.Function.ofLeanVoid fun res => DomM.toRuntime do
    if !(← ctx.stateRef.get).shouldRenderRow token then return ()
    let ok ← jsBoolField res "ok"
    let resultTitle ← do
      let entry ← Js.Object.get res (← jsStr "manifestEntry")
      if ← jsIsPresent entry then
        pure (Informal.BrowserString.trim (← jsStringField entry "title"))
      else
        pure ""
    let heading := if resultTitle.isEmpty then row.title else resultTitle
    if ok then
      let html ← jsStringField res "html"
      v.surface.replaceBody heading html none (updateSource := false) (some (toAny emptyOpts))
    else
      let reason ← jsStringField res "reason"
      let diag ← jsStringField res "diagnosticHtml"
      let html :=
        if reason == "semantic-preview-body-missing" then
          relationDiagnosticHtml "This block has no rendered preview."
        else if !diag.isEmpty then diag
        else relationDiagnosticHtml ""
      v.surface.replaceBody heading html none (updateSource := false) (some (toAny noHydrateOpts))
  let onRejected ← Js.Function.ofLeanVoid fun _ => DomM.toRuntime do
    if !(← ctx.stateRef.get).shouldRenderRow token then return ()
    v.surface.replaceBody row.title
      (relationDiagnosticHtml "The preview cache content could not be loaded. Refresh the page, or rebuild the site if this persists.")
      none (updateSource := false) (some (toAny noHydrateOpts))
  let _ ← Js.Promise.thenVoidWithRejection prom onFulfilled onRejected

private def RelationCtx.buildView (ctx : RelationCtx) : DomM (Option RelationView) := do
  let rows ← readRelationEntries ctx.bridge ctx.wrap
  let single := rows.size == 1
  let eyebrow ← getAttr ctx.wrap "data-bp-relation-eyebrow"
  let ownerTitle ← getAttr ctx.wrap "data-bp-relation-title"
  let ownerLabel ← getAttr ctx.wrap "data-bp-relation-label"
  let ownerHref ← getAttr ctx.wrap "data-bp-relation-href"
  let note ← getAttr ctx.wrap "data-bp-relation-note"
  let roleClass :=
    "bp_relation_panel" ++
    (if ctx.inSlide then "" else " bp_relation_panel_placed") ++
    (if single then " bp_relation_panel_single" else "")
  let closeLabel := s!"Close {(if eyebrow.isEmpty then "popup" else eyebrow).toLower}"
  let panel ← createPreviewPanel "" roleClass eyebrow closeLabel ctx.configuredMode "anchored"
    (if ctx.inSlide then some ctx.wrap else none) true
  let panelNum ← ctx.panelCounterRef.modifyGet fun n => (n + 1, n + 1)
  let panelId := s!"bp-relation-popup-{panelNum}"
  setAttr panel "id" panelId
  setAttr panel "role" "dialog"
  let ariaLabel :=
    if !eyebrow.isEmpty && !ownerTitle.isEmpty then s!"{eyebrow}: {ownerTitle}"
    else if !eyebrow.isEmpty then eyebrow else ownerTitle
  setAttr panel "aria-label" ariaLabel
  setAttr ctx.chip "aria-controls" panelId

  if let some titleEl ← querySel panel ".bp_preview_panel_title" then
    setText titleEl ownerTitle
  if let some labelEl ← querySel panel ".bp_preview_panel_label" then
    if !ownerLabel.isEmpty then
      setText labelEl ownerLabel
      if !ownerHref.isEmpty then setAttr labelEl "href" ownerHref
      setHidden labelEl false

  let doc ← Document.current
  let some bodyEl ← querySel panel ".bp_preview_panel_body" | return none
  if !note.isEmpty then
    let _ ← Element.appendChild bodyEl (← createEl doc "div" "bp_relation_note" (some note))
  let list ← createEl doc "ul" "bp_relation_list"
  for row in rows do
    let _ ← Element.appendChild list row.element
  let preview ← createEl doc "section" "bp_relation_preview"
  let heading ← createEl doc "div" "bp_relation_preview_heading"
  let headingStatus ← createEl doc "span" "bp_relation_preview_status"
  let headingBadges ← createEl doc "span" "bp_relation_preview_badges"
  if single then let _ ← Element.appendChild heading headingStatus
  let _ ← Element.appendChild heading (← createEl doc "span" "bp_relation_preview_title")
  if single then let _ ← Element.appendChild heading headingBadges
  let previewLabel ← createEl doc "a" "bp_relation_preview_label"
  setHidden previewLabel true
  let _ ← Element.appendChild heading previewLabel
  let _ ← Element.appendChild preview heading
  let _ ← Element.appendChild preview (← createEl doc "div" "bp_relation_preview_body")
  let _ ← Element.appendChild bodyEl list
  let _ ← Element.appendChild bodyEl preview

  let hydrateOpts ← Js.Object.empty
  Js.Object.set hydrateOpts (← jsStr "renderMath") (toAny (← JsValue.ofBool false))
  Js.Function.call2Void ctx.bridge.hydrate panel (toAny hydrateOpts)

  let some surface ← createPreviewSurface ctx.bridge ctx.tracker ctx.registry panel
      (titleSelector := ".bp_relation_preview_title")
      (headerLabelSelector := ".bp_relation_preview_label")
      (bodySelector := ".bp_relation_preview_body")
      (defaultBehavior := PanelBehavior.make ctx.configuredMode "anchored")
      (onClose? := some ctx.closePopup)
    | return none
  let view : RelationView := {
    panel, surface, rows
    headingStatus? := if single then some headingStatus else none
    headingBadges? := if single then some headingBadges else none
  }
  for row in rows do
    if !row.current then
      let onRowEnter ← EventListener.ofLean fun _ => ctx.activateRow view row
      Element.addEventListener row.element (← jsStr "mouseenter") onRowEnter
      Element.addEventListener row.element (← jsStr "focusin") onRowEnter
  let onPanelEnter ← EventListener.ofLean fun _ => ctx.cancelHide
  Element.addEventListener panel (← jsStr "mouseenter") onPanelEnter
  if ctx.configuredMode == "hover" then
    let onPanelLeave ← EventListener.ofLean ctx.scheduleHide
    Element.addEventListener panel (← jsStr "mouseleave") onPanelLeave
  ctx.viewRef.set (some view)
  return some view

private def RelationCtx.focusPopup (ctx : RelationCtx) (v : RelationView) : DomM Unit := do
  let selectors := #[
    ".bp_relation_item:not(.bp_relation_item_current) > a.bp_relation_target",
    "a.bp_relation_preview_label[href]",
    ".bp_preview_panel_close"
  ]
  for sel in selectors do
    if let some node ← querySel v.panel sel then
      let visible ← JsValue.toBool (← Js.Function.call ctx.bridge.hasClientRects node)
      if visible then
        focusElement node
        return ()

private def selectedRow (rows : Array RelationRow) : Option RelationRow :=
  (rows.find? fun r => r.initialActive && !r.current) <|> (rows.find? fun r => !r.current)

private def RelationCtx.openPopup (ctx : RelationCtx) (pin : Bool) : DomM Unit := do
  ctx.cancelHide
  let v? ← match ← ctx.viewRef.get with
    | some v => pure (some v)
    | none => ctx.buildView
  let some v := v? | return ()
  let newlyOpened ← ctx.stateRef.modifyGet fun s =>
    let (next, no) := s.openPopup pin
    (no, next)
  let effMode := (← ctx.stateRef.get).effectiveMode
  let _ ← v.surface.setBehavior (PanelBehavior.make effMode "anchored")
  if !newlyOpened then return ()
  setHidden v.panel false
  if !ctx.inSlide then v.surface.position (some ctx.chip)
  setAttr ctx.chip "aria-expanded" "true"
  addClass ctx.wrap "bp_relation_wrap_open"
  let doc ← Document.current
  let onOutside ← EventListener.ofLean fun ev => do
    if !(← ctx.withinPopup (← Event.targetOption ev)) then ctx.closePopup
  let onKeydown ← EventListener.ofLean fun ev => do
    if let some kb ← KeyboardEvent.fromEvent ev then
      if (← JsValue.toString (← KeyboardEvent.getKey kb)) == "Escape" then ctx.closePopup
  ctx.outsideListenerRef.set (some onOutside)
  ctx.keydownListenerRef.set (some onKeydown)
  Js.Function.call3Void ctx.bridge.addCaptureListener (toAny doc) (← jsStr "pointerdown") onOutside
  Document.addEventListener doc (← jsStr "keydown") onKeydown
  if let some row := selectedRow v.rows then
    ctx.activateRow v row

private def RelationCtx.handleClick (ctx : RelationCtx) (detail : Float) : DomM Unit := do
  let cur ← ctx.stateRef.get
  if cur.isOpen && cur.pinned then
    ctx.closePopup
  else
    ctx.openPopup true
    if detail == (0 : Float) then
      if let some v ← ctx.viewRef.get then
        ctx.focusPopup v

private def createRelationInstance
    (bridge : HostBridge) (tracker : PlacementTracker) (registry : DismissRegistry)
    (panelCounterRef : RuntimeRef Nat) (wrap chip : Js Element) : DomM RelationCtx := do
  let rawMode ← getAttr wrap "data-bp-preview-mode"
  let configuredMode := if rawMode == "hover" then "hover" else "pinned"
  let inSlide := (← closestEl wrap ".bp_slide_node").isSome
  let loadingHtml := previewMessageHtml "loading" "Loading preview" ""
  let stateRef ← RuntimeRef.new ({ configuredMode } : RelationPopupState)
  let viewRef ← RuntimeRef.new (none : Option RelationView)
  let hideTimerRef ← RuntimeRef.new (none : Option (Js Timeout))
  let outsideListenerRef ← RuntimeRef.new (none : Option (Js EventListener))
  let keydownListenerRef ← RuntimeRef.new (none : Option (Js EventListener))
  return {
    bridge, tracker, registry, panelCounterRef, wrap, chip
    configuredMode, inSlide, loadingHtml
    stateRef, viewRef, hideTimerRef, outsideListenerRef, keydownListenerRef
  }

structure RelationPanelController where
  dispose : DomM Unit

def mountRelationPanels
    (bridge : HostBridge) (tracker : PlacementTracker) (registry : DismissRegistry) :
    DomM RelationPanelController := do
  let doc ← Document.current
  let panelCounterRef ← RuntimeRef.new (0 : Nat)
  let instancesRef ← RuntimeRef.new (#[] : Array RelationCtx)

  let getOrCreateInstance (wrap chip : Js Element) : DomM RelationCtx := do
    for inst in ← instancesRef.get do
      if ← sameElement inst.wrap wrap then
        return inst
    setAttr wrap "data-bp-bound" "1"
    let inst ← createRelationInstance bridge tracker registry panelCounterRef wrap chip
    instancesRef.modify (·.push inst)
    return inst

  let resolveChipWrap (ev : @& Js Event) : DomM (Option (Js Element × Js Element)) := do
    let some target ← Event.targetOption ev | return none
    let chip? ←
      if ← matchesSel target "button.bp_relation_chip" then pure (some target)
      else closestEl target "button.bp_relation_chip"
    let some chip := chip? | return none
    let some wrap ← closestEl chip ".bp_relation_wrap" | return none
    return some (wrap, chip)

  let onDocClick ← EventListener.ofLean fun ev => do
    let some (wrap, chip) ← resolveChipWrap ev | return ()
    Event.preventDefault ev
    let inst ← getOrCreateInstance wrap chip
    inst.handleClick (← eventDetail ev)

  let onDocMouseOver ← EventListener.ofLean fun ev => do
    let some (wrap, chip) ← resolveChipWrap ev | return ()
    let inst ← getOrCreateInstance wrap chip
    if inst.configuredMode == "hover" then
      inst.openPopup false

  let onDocMouseOut ← EventListener.ofLean fun ev => do
    let some (wrap, _) ← resolveChipWrap ev | return ()
    for inst in ← instancesRef.get do
      if ← sameElement inst.wrap wrap then
        if inst.configuredMode == "hover" then
          inst.scheduleHide ev
        return ()

  Document.addEventListener doc (← jsStr "click") onDocClick
  Document.addEventListener doc (← jsStr "mouseover") onDocMouseOver
  Document.addEventListener doc (← jsStr "mouseout") onDocMouseOut

  let dispose : DomM Unit := do
    try
      for inst in ← instancesRef.get do
        inst.closePopup
      instancesRef.set #[]
    finally
      Document.removeEventListener doc (← jsStr "click") onDocClick
      Document.removeEventListener doc (← jsStr "mouseover") onDocMouseOver
      Document.removeEventListener doc (← jsStr "mouseout") onDocMouseOut

  return { dispose }

end VersoBlueprint.Vir.PageUi
