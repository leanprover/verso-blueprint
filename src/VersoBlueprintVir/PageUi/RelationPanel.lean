/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.PageUi.Surface
public import VersoBlueprintVir.PageUi.TypedPopup
public import VersoBlueprintRuntime.Relation
meta import Vir.Compiler.Interface.JsonSafeDecoder

public section

/-!
Relation popups (`uses`, `used by`, `group`) implemented directly in Lean `DomM`
using event delegation on `document` and lazy per-popup DOM construction.
Chips sharing one table each own their current position and selection.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open scoped Lean.Vir.Js
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupPlacement
open VersoBlueprint.Runtime.PopupState

open Informal.RelatedPanel (Badge Row)

deriving instance Lean.Vir.Js.FromJsonSafe for Row

private def relationBadgeSpec : Badge → String × String × String
  | .statement => ("bp_relation_badge_axis bp_relation_badge_statement", "Declared in the statement", "statement")
  | .proof => ("bp_relation_badge_axis bp_relation_badge_proof", "Declared in the proof", "proof")
  | .automatic => ("bp_relation_badge_origin bp_relation_badge_origin_automatic", "Origin: automatic", "automatic")
  | .auxiliary => ("bp_relation_badge_intent bp_relation_badge_intent_auxiliary", "Intent: auxiliary", "auxiliary")
  | .technical => ("bp_relation_badge_intent bp_relation_badge_intent_technical", "Intent: technical", "technical")

private structure RelationRow where
  index : Nat
  title : String
  previewKey : Option String
  current : Bool
  element : Element

private def createStatusMark (doc : @& Document) (status? : Option Informal.StatusKeyEntry) : DomM Element := do
  let mark ← createEl doc "span" "bp_relation_status"
  if let some status := status? then
    -- Give the symbol one accessible name in the list and the single-row heading.
    setAttr mark "role" "img"
    setAttr mark "aria-label" status.meaning
    addClass mark s!"bp_code_link_status_{status.classSuffix}"
    setAttr mark "title" status.meaning
    let _ ← mark.appendChild (← createEl doc "span" "bp_code_status_symbol" (some status.symbol))
  return mark

private def createRelationRow (doc : @& Document) (index : Nat) (row : Row)
    (current : Bool) : DomM RelationRow := do
  let item ← createEl doc "li" "bp_relation_item"
  if current then addClass item "bp_relation_item_current"
  if let some key := row.previewKey then setAttr item "data-bp-relation-preview-key" key
  setAttr item "data-bp-preview-header-label" row.label
  if let some href := row.href then setAttr item "data-bp-preview-header-href" href

  let link? := if current then none else row.href
  let target ← createEl doc (if link?.isSome then "a" else "span") "bp_relation_target"
  if let some href := link? then setAttr target "href" href
  setAttr target "title" row.label
  let _ ← target.appendChild (← createStatusMark doc row.status)
  let name := if row.title.isEmpty then row.label else row.title
  let _ ← target.appendChild (← createEl doc "span" "bp_relation_target_name" (some name))
  if current then
    let _ ← target.appendChild (← createEl doc "span" "bp_relation_current_tag" (some "this block"))
  for code in row.badges do
    let (cls, title, text) := relationBadgeSpec code
    let badge ← createEl doc "span" s!"bp_relation_axis_badge {cls}" (some text)
    setAttr badge "title" title
    let _ ← target.appendChild badge
  let _ ← item.appendChild target
  return { index, title := name, previewKey := row.previewKey, current, element := item }

private abbrev RelationTable := Array Row
private abbrev RelationTables := Array (String × RelationTable)

private def readRelationScript (script : @& Element) : DomM RelationTable := do
  let text ← script.getTextContent
  let value ← try
    Js.JSON.parse text
  catch e =>
    if (← e.name?) == some "SyntaxError" then return #[]
    throw e
  -- Never drop an individual row. That would shift every later chip position.
  return (← Js.decode? (α := RelationTable) value).toOption.getD #[]

private def readSharedRelationTable (tablesRef : RuntimeRef RelationTables)
    (wrap : @& Element) (tableId : String) : DomM RelationTable := do
  for (cachedId, cachedRows) in ← tablesRef.get do
    if cachedId == tableId then
      return cachedRows
  -- A malformed copy must not mask a usable table or poison later opens.
  let tryTable (script : Element) : DomM (Option RelationTable) := do
    unless (← getAttr script "data-bp-relation-table") == tableId do return none
    let items ← readRelationScript script
    if items.isEmpty then return none
    tablesRef.modify (·.push (tableId, items))
    return some items
  let ownScript? ← querySel wrap ":scope > script.bp-relation-table"
  if let some script := ownScript? then
    if let some items ← tryTable script then return items
  let doc ← Document.current
  for candidate in ← docQuerySelAllArray doc "script.bp-relation-table" do
    if let some script := ownScript? then
      if ← Js.strictEqual script candidate then continue
    if let some items ← tryTable candidate then return items
  (← Console.current).error (← jsStr s!"Blueprint: missing or invalid group table '{tableId}'")
  return #[]

private def readRelationEntries (tablesRef : RuntimeRef RelationTables)
    (wrap : @& Element) :
    DomM (Array RelationRow) := do
  let doc ← Document.current
  let tableId ← getAttr wrap "data-bp-relation-table"
  let items ←
    if !tableId.isEmpty then readSharedRelationTable tablesRef wrap tableId
    else if let some script ← querySel wrap ":scope > script.bp-relation-entries" then
      readRelationScript script
    else pure #[]
  let currentIndex? := (← getAttr wrap "data-bp-relation-current-index").toNat?
  let mut rows := Array.mkEmpty items.size
  for h : i in [:items.size] do
    rows := rows.push (← createRelationRow doc i items[i] (currentIndex? == some i))
  return rows

private structure RelationView where
  panel : Element
  surface : PreviewSurface
  rows : Array RelationRow
  headingStatus? : Option Element
  headingBadges? : Option Element

private structure RelationCtx where
  typed : TypedPreviews
  tracker : PlacementTracker
  registry : DismissRegistry
  panelCounterRef : RuntimeRef Nat
  tablesRef : RuntimeRef RelationTables
  wrap : Element
  chip : Element
  configuredMode : String
  inSlide : Bool
  loadingHtml : String
  stateRef : RuntimeRef RelationPopupState
  viewRef : RuntimeRef (Option RelationView)
  hideTimer : HideTimer

private def RelationCtx.withinPopup (ctx : RelationCtx) (node? : Option Element) : DomM Bool := do
  let some node := node? | return false
  if ← elContains ctx.chip node then return true
  if let some v ← ctx.viewRef.get then
    if ← elContains v.panel node then return true
  return (← closestEl node ".bp_inline_preview_panel").isSome

private def RelationCtx.resetChip (ctx : RelationCtx) : DomM Unit := do
  setAttr ctx.chip "aria-expanded" "false"
  removeClass ctx.wrap "bp_relation_wrap_open"

private def RelationCtx.closePopup (ctx : RelationCtx) : DomM Unit := do
  ctx.hideTimer.cancel
  let wasOpen ← ctx.stateRef.modifyGet fun s =>
    let (next, wo) := s.closePopup
    (wo, next)
  if !wasOpen then return ()
  let some v ← ctx.viewRef.get | return ()
  let doc ← Document.current
  let hadFocus ← match Js.Nullable.toOption (← doc.getActiveElement) with
    | some active => elContains v.panel active
    | none => pure false
  ctx.resetChip
  v.surface.hideContent
  let _ ← v.surface.setBehavior (PanelBehavior.make ctx.configuredMode "anchored")
  if hadFocus then focusElement ctx.chip

private def RelationCtx.scheduleHide (ctx : RelationCtx) (ev : Event) : DomM Unit := do
  let related? ← eventRelatedTarget? ev
  let within ← ctx.withinPopup related?
  if (← ctx.stateRef.get).shouldScheduleHide within then
    ctx.hideTimer.schedule ctx.closePopup

private def showRowMarks (v : RelationView) (row : RelationRow) : DomM Unit := do
  let (some hs, some hb) := (v.headingStatus?, v.headingBadges?) | return ()
  clearChildren hs
  if let some st ← querySel row.element ".bp_relation_status" then
    let cloned ← st.cloneNode true
    let _ ← hs.appendChild cloned
  clearChildren hb
  for badge in ← querySelAllArray row.element ".bp_relation_axis_badge" do
    let cloned ← badge.cloneNode true
    let _ ← hb.appendChild cloned

private def isOwnLinkAttr (name : String) : Bool :=
  name == "class" || name == "title" || name == "hidden"

private def copyRowLinkAttrs (label link : Element) : DomM Unit := do
  if !(← matchesSel label "a") || !(← matchesSel link "a") then return ()
  let labelAttrs ← Js.Array.toLeanArray (← label.getAttributeNames)
  for attrNameJs in labelAttrs do
    let attrName ← JsValue.toString attrNameJs
    if !isOwnLinkAttr attrName && !(← link.hasAttribute attrNameJs) then
      label.removeAttribute attrNameJs
  let linkAttrs ← Js.Array.toLeanArray (← link.getAttributeNames)
  for attrNameJs in linkAttrs do
    let attrName ← JsValue.toString attrNameJs
    if !isOwnLinkAttr attrName then
      if let some val := Js.Nullable.toOption (← link.getAttribute attrNameJs) then
        label.setAttribute attrNameJs val

-- Fit once per opening, on the first row that actually commits. Keyboard focus
-- or pointer movement can supersede the initial selection before it loads.
private def RelationCtx.fitHeight (ctx : RelationCtx) (v : RelationView) : DomM Unit := do
  if v.rows.size < 2 || !(← ctx.stateRef.get).isOpen then return ()
  if let some htmlPanel ← v.panel.as? HTMLElement then
    let style ← htmlPanel.getStyle
    if !(← getStyleProp style "height").isEmpty then return ()
    let rect ← readElementRect v.panel
    setStyleProp style "height" (formatPx (rect.bottom - rect.top))
    if !ctx.inSlide then v.surface.position (some ctx.chip)

private def RelationCtx.activateRow (ctx : RelationCtx) (v : RelationView) (row : RelationRow) :
    DomM Unit := do
  if row.current || !(← ctx.stateRef.get).isOpen then return ()
  let isCurrent ← v.surface.beginRequest
  for other in v.rows do
    toggleClass other.element "bp_relation_item_active" (other.index == row.index)
  -- A transient status message has no links, templates or math.
  let initialHtml :=
    if row.previewKey.isSome then ctx.loadingHtml
    else previewMessageHtml "error" "Preview unavailable" "This block has no rendered preview."
  v.surface.replace row.title (.inr initialHtml) (some row.element)
    (hydrateHtml := false)
  if let some previewLabel ← querySel v.panel ".bp_relation_preview_label" then
    if let some rowLink ← querySel row.element ":scope > a.bp_relation_target" then
      copyRowLinkAttrs previewLabel rowLink
  showRowMarks v row
  let some previewKey := row.previewKey | do
    ctx.fitHeight v
    return ()
  ctx.typed.resolve previewKey isCurrent (panelKey := "relation")
    (onCommitted := ctx.fitHeight v)
    fun content title => v.surface.replace (if title.isEmpty then row.title else title) content

private def RelationCtx.buildView (ctx : RelationCtx) : DomM (Option RelationView) := do
  let rows ← readRelationEntries ctx.tablesRef ctx.wrap
  -- Keep the chip retryable if its descriptor was missing or malformed.
  if rows.isEmpty then return none
  let single := rows.size == 1
  let eyebrow ← getAttr ctx.wrap "data-bp-relation-eyebrow"
  let ownerTitle ← getAttr ctx.wrap "data-bp-relation-title"
  let ownerLabel ← getAttr ctx.wrap "data-bp-relation-label"
  let note ← getAttr ctx.wrap "data-bp-relation-note"
  let roleClass :=
    "bp_relation_panel" ++
    (if ctx.inSlide then "" else " bp_relation_panel_placed") ++
    (if single then " bp_relation_panel_single" else "")
  let closeLabel := s!"Close {(if eyebrow.isEmpty then "popup" else eyebrow).toLower}"
  let panel ← createPreviewPanel "" roleClass eyebrow closeLabel ctx.configuredMode "anchored"
    (if ctx.inSlide then some ctx.wrap else none) true
  let scope := ctx.typed.bridge.scope
  scope.addDisposer panel.remove
  let panelNum ← ctx.panelCounterRef.modifyGet fun n => (n + 1, n + 1)
  let panelId := s!"bp-relation-popup-{panelNum}"
  setAttr panel "id" panelId
  setAttr panel "role" "dialog"
  let ariaLabel :=
    if !eyebrow.isEmpty && !ownerTitle.isEmpty then s!"{eyebrow}: {ownerTitle}"
    else if !eyebrow.isEmpty then eyebrow else ownerTitle
  setAttr panel "aria-label" ariaLabel
  setAttr ctx.chip "aria-controls" panelId

  if let some panelHeading ← querySel panel ".bp_preview_panel_heading" then
    if !ownerLabel.isEmpty then setAttr panelHeading "title" ownerLabel

  let doc ← Document.current
  let some bodyEl ← querySel panel ".bp_preview_panel_body" | return none
  if !note.isEmpty then
    let _ ← bodyEl.appendChild (← createEl doc "div" "bp_relation_note" (some note))
  let list ← createEl doc "ul" "bp_relation_list"
  for row in rows do
    let _ ← list.appendChild row.element
  let preview ← createEl doc "section" "bp_relation_preview"
  let heading ← createEl doc "div" "bp_relation_preview_heading"
  let headingStatus ← createEl doc "span" "bp_relation_preview_status"
  let headingBadges ← createEl doc "span" "bp_relation_preview_badges"
  if single then let _ ← heading.appendChild headingStatus
  let _ ← heading.appendChild (← createEl doc "span" "bp_relation_preview_title")
  if single then let _ ← heading.appendChild headingBadges
  let previewLabel ← createEl doc "a" "bp_relation_preview_label"
  setHidden previewLabel true
  let _ ← heading.appendChild previewLabel
  let _ ← preview.appendChild heading
  let _ ← preview.appendChild (← createEl doc "div" "bp_relation_preview_body")
  let _ ← bodyEl.appendChild list
  let _ ← bodyEl.appendChild preview

  ctx.typed.bridge.hydrate.callVoid panel (← JsValue.ofBool false)

  let some surface ← createPreviewSurface ctx.typed.bridge ctx.tracker ctx.registry panel
      (titleSelector := ".bp_relation_preview_title")
      (headerLabelSelector := ".bp_relation_preview_label")
      (bodySelector := ".bp_relation_preview_body")
      (defaultBehavior := PanelBehavior.make ctx.configuredMode "anchored")
      (trigger := pure (some ctx.chip)) (onClose? := some ctx.closePopup)
    | return none
  let view : RelationView := {
    panel, surface, rows
    headingStatus? := if single then some headingStatus else none
    headingBadges? := if single then some headingBadges else none
  }
  for row in rows do
    if !row.current then
      -- Fitting the first preview above its chip can move another row under a
      -- stationary pointer and fire mouseenter. Only actual motion selects it.
      let selectRow : DomM Unit := do
        unless ← matchesSel row.element ".bp_relation_item_active" do
          ctx.activateRow view row
      scope.on row.element "mousemove" fun _ => selectRow
      scope.on row.element "focusin" fun _ => selectRow
  scope.on panel "mouseenter" fun _ => ctx.hideTimer.cancel
  if ctx.configuredMode == "hover" then
    scope.on panel "mouseleave" ctx.scheduleHide
  ctx.viewRef.set (some view)
  return some view

private def RelationCtx.focusPopup (v : RelationView) : DomM Unit := do
  let selectors := #[
    ".bp_relation_item:not(.bp_relation_item_current) > a.bp_relation_target",
    "a.bp_relation_preview_label[href]",
    ".bp_preview_panel_close"
  ]
  for sel in selectors do
    if let some node ← querySel v.panel sel then
      if let some htmlNode ← node.as? HTMLElement then
        if (← (← htmlNode.getClientRects).getLength) > (0 : Float) then
          htmlNode.focus
          return ()

private def RelationCtx.openPopup (ctx : RelationCtx) (pin : Bool) : DomM Unit := do
  ctx.hideTimer.cancel
  let v? ← match ← ctx.viewRef.get with
    | some v => pure (some v)
    | none => ctx.buildView
  let some v := v? | return ()
  let newlyOpened ← ctx.stateRef.modifyGet fun s =>
    let (next, no) := s.openPopup pin
    (no, next)
  let effMode := (← ctx.stateRef.get).effectiveMode ctx.configuredMode
  let _ ← v.surface.setBehavior (PanelBehavior.make effMode "anchored")
  if !newlyOpened then return ()
  v.surface.armDismissal
  setHidden v.panel false
  if !ctx.inSlide then v.surface.position (some ctx.chip)
  setAttr ctx.chip "aria-expanded" "true"
  addClass ctx.wrap "bp_relation_wrap_open"
  if v.rows.size >= 2 then
    if let some htmlPanel ← v.panel.as? HTMLElement then
      removeStyleProp (← htmlPanel.getStyle) "height"
  if let some row := v.rows.find? (!·.current) then
    ctx.activateRow v row

private def RelationCtx.handleClick (ctx : RelationCtx) (detail : Float) : DomM Unit := do
  let cur ← ctx.stateRef.get
  if cur.shouldCloseOnClick then
    ctx.closePopup
  else
    ctx.openPopup true
    if detail == (0 : Float) then
      if let some v ← ctx.viewRef.get then
        RelationCtx.focusPopup v

private def createRelationInstance
    (typed : TypedPreviews) (tracker : PlacementTracker) (registry : DismissRegistry)
    (panelCounterRef : RuntimeRef Nat)
    (tablesRef : RuntimeRef RelationTables)
    (wrap chip : Element) : DomM RelationCtx := do
  let rawMode ← getAttr wrap "data-bp-preview-mode"
  let configuredMode := if rawMode == "hover" then "hover" else "pinned"
  let inSlide := (← closestEl wrap ".bp_slide_node").isSome
  let loadingHtml := previewMessageHtml "loading" "Loading preview" ""
  let ctx : RelationCtx := {
    typed, tracker, registry, panelCounterRef, tablesRef, wrap, chip
    configuredMode, inSlide, loadingHtml
    stateRef := ← RuntimeRef.new {}
    viewRef := ← RuntimeRef.new none
    hideTimer := ← typed.bridge.scope.hideTimer
  }
  typed.bridge.scope.addDisposer do
    ctx.resetChip
    removeAttr chip "aria-controls"
    removeAttr wrap "data-bp-bound"
  return ctx

def mountRelationPanels
    (typed : TypedPreviews) (tracker : PlacementTracker) (registry : DismissRegistry) :
    DomM Unit := do
  let doc ← Document.current
  let panelCounterRef ← RuntimeRef.new (0 : Nat)
  let tablesRef ← RuntimeRef.new (#[] : RelationTables)
  let instancesRef ← RuntimeRef.new (#[] : Array RelationCtx)

  let getOrCreateInstance (wrap chip : Element) : DomM RelationCtx := do
    for inst in ← instancesRef.get do
      if ← Js.strictEqual inst.wrap wrap then
        return inst
    setAttr wrap "data-bp-bound" "1"
    let inst ← createRelationInstance typed tracker registry panelCounterRef tablesRef wrap chip
    instancesRef.modify (·.push inst)
    return inst

  let resolveChipWrap (ev : @& Event) : DomM (Option (Element × Element)) := do
    let some target ← eventTarget? ev | return none
    let chip? ←
      if ← matchesSel target "button.bp_relation_chip" then pure (some target)
      else closestEl target "button.bp_relation_chip"
    let some chip := chip? | return none
    let some wrap ← closestEl chip ".bp_relation_wrap" | return none
    return some (wrap, chip)

  let scope := typed.bridge.scope
  scope.on doc "click" fun ev => do
    let some (wrap, chip) ← resolveChipWrap ev | return ()
    ev.preventDefault
    let inst ← getOrCreateInstance wrap chip
    inst.handleClick (← eventDetail ev)
  scope.on doc "mouseover" fun ev => do
    let some (wrap, chip) ← resolveChipWrap ev | return ()
    if ← isDismissalTransfer ev then return ()
    let inst ← getOrCreateInstance wrap chip
    if inst.configuredMode == "hover" then
      inst.openPopup false
  scope.on doc "mouseout" fun ev => do
    let some (wrap, _) ← resolveChipWrap ev | return ()
    for inst in ← instancesRef.get do
      if ← Js.strictEqual inst.wrap wrap then
        if inst.configuredMode == "hover" then
          inst.scheduleHide ev
        return ()

end VersoBlueprint.Vir.PageUi
