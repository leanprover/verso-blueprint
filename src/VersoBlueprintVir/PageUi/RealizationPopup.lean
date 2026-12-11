/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.PageUi.Surface

public section

/-!
Realization popups on a card's realizations section, in the shared preview panel
shell: a status opens its realization (content, requirements, links), and a link
opens its comparison (claims, then the realizations it relates, side by side).

`Informal.RealizationsSection` renders each popup into a
`<template data-bp-popup-template>` beside a `button[data-bp-popup]` that carries its
address and title, inside a card's visually hidden `.bp_realization_popups`. The
first time a popup opens, its panel is built from the template, each
`[data-bp-preview-slot]` is filled from the preview cache, and each
`pre[data-bp-document-slug]` from its node's manifest row, so pages do not carry
every document.

A popup's address is its button's id, `bp-<kind>=<node>/<slug>`. Any
`[data-bp-popup-opens="<id>"]` on the page, in a card's hover previews or in another
popup, opens it beside itself. A link to the hash opens it beside the card's code
slot, found through `:target`, which the browser decodes, and moves focus into it.
Going back to a location without such a hash closes it. A link to the hash already
in the location fires no `hashchange`, so after a click on any link to a popup
address the controller looks at `:target` again once the browser has followed it.
A popup opened from inside another opens beside the element the first was opened
beside, since the first closes. One popup is open at a time. Addresses resolve by
id, so the program parses no strings and pulls no string libraries.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open scoped Lean.Vir.Js
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupPlacement
open VersoBlueprint.Runtime.PopupState

private def noPreviewHtml : String :=
  "<p class=\"bp_comparison_note\">This content has no rendered preview.</p>"

/-- Fill each preview slot under `root` from the preview cache. -/
private def fillPreviewSlots (bridge : HostBridge) (root : @& Element) : DomM Unit := do
  for slot in ← querySelAllArray root "[data-bp-preview-slot]" do
    let key ← getAttrTrimmed slot "data-bp-preview-slot"
    Js.Function.call3Void bridge.renderHtmlInto slot
      (← jsStr (previewMessageHtml "loading" "Loading preview" "")) (toAny (← Js.Object.empty))
    -- A preview that cannot be shown, for whatever reason, reads as missing.
    let fill (html : String) : DomM Unit := do
      Js.Function.call3Void bridge.renderHtmlInto slot
        (← jsStr (if html.isEmpty then noPreviewHtml else html)) (toAny (← Js.Object.empty))
    bridge.resolvePreviewAsync key
      (fun res => do fill (← if ← jsBoolField res "ok" then jsStringField res "html" else pure ""))
      (fill "")

/-- The text of document `index` (as written in the page) of realization `slug` in a
manifest row, if captured. -/
private def documentText? (row : Js.Any) (slug index : String) : DomM (Option String) := do
  if !(← jsIsPresent row) then return none
  let some display ← jsFieldOpt row "realizations" | return none
  let some realizations ← jsFieldOpt display "realizations" | return none
  let some realizations ← jsAsArray? realizations | return none
  for realization in ← realizations.toLeanArray do
    if (← jsStringField realization "slug") == slug then
      let some documents ← jsFieldOpt realization "documents" | return none
      let some documents ← jsAsArray? documents | return none
      let documents ← documents.toLeanArray
      for h : j in [:documents.size] do
        if toString j == index then
          let text ← jsStringField documents[j] "text"
          return if text.isEmpty then none else some text
      return none
  return none

/-- Fill each document under `root` with its text, from its node's manifest row. -/
private def fillDocuments (bridge : HostBridge) (root : @& Element) : DomM Unit := do
  for pre in ← querySelAllArray root "pre[data-bp-document-slug]" do
    let node ← getAttr pre "data-bp-document-node"
    let slug ← getAttr pre "data-bp-document-slug"
    let index ← getAttr pre "data-bp-document-index"
    setText pre "Loading…"
    let missing := "This document's text could not be loaded."
    let some load := bridge.loadManifestNode? | setText pre missing
    let onLoaded (row : Js.Any) : DomM Unit := do
      match ← documentText? row slug index with
      | some text =>
        -- Code keeps the code font; prose documents restyle it (`bp_comparison_document_prose`).
        clearChildren pre
        let _ ← pre.appendChild (← createEl (← Document.current) "code" "" (some text))
      | none => setText pre missing
    onSettled (← Js.Function.call load (← jsStr node)) onLoaded fun _ => setText pre missing

private structure PopupView where
  panel : Element
  surface : PreviewSurface

private structure PopupCtx where
  button : Element
  kind : String
  viewRef : RuntimeRef (Option PopupView)

/-- An open popup, the element it opened beside, and whether the location hash
opened it. -/
private structure OpenPopup where
  ctx : PopupCtx
  view : PopupView
  anchor : Element
  addressed : Bool := false

structure RealizationPopupController where
  /-- Open the popup the location hash addresses, if any. -/
  openAddressed : DomM Unit
  dispose : DomM Unit

def mountRealizationPopups
    (bridge : HostBridge) (tracker : PlacementTracker) (registry : DismissRegistry) :
    DomM RealizationPopupController := do
  let doc ← Document.current
  let instancesRef ← RuntimeRef.new (#[] : Array PopupCtx)
  let currentRef ← RuntimeRef.new (none : Option OpenPopup)
  let panelCounterRef ← RuntimeRef.new (0 : Nat)
  let scope ← DomScope.create
  let openScope ← DomScope.create

  let close : DomM Unit := do
    let some current ← currentRef.modifyGet fun cur => (cur, none) | return ()
    openScope.dispose
    setAttr current.anchor "aria-expanded" "false"
    let v := current.view
    let hadFocus ← match Js.Nullable.toOption (← doc.getActiveElement) with
      | some active => elContains v.panel active
      | none => pure false
    setHidden v.panel true
    tracker.untrack v.panel
    if hadFocus then focusElement current.anchor

  let instanceFor (button : Element) : DomM PopupCtx := do
    for ctx in ← instancesRef.get do
      if ← Js.strictEqual ctx.button button then return ctx
    let ctx : PopupCtx := {
      button
      kind := ← getAttr button "data-bp-popup"
      viewRef := ← RuntimeRef.new none
    }
    instancesRef.modify (·.push ctx)
    return ctx

  -- The popup whose button has id `address`.
  let find? (address : String) : DomM (Option PopupCtx) := do
    let some button := Js.Nullable.toOption (← doc.getElementById (← jsStr address)) | return none
    if !(← matchesSel button "button[data-bp-popup]") then return none
    return some (← instanceFor button)

  let buildView (ctx : PopupCtx) (anchor : Element) : DomM (Option PopupView) := do
    let some parent := Js.Nullable.toOption (← ctx.button.getParentElement) | return none
    let some template ← querySel parent ":scope > template[data-bp-popup-template]" | return none
    let html ← JsValue.toString (← template.getInnerHTML)
    let eyebrow ← getAttr ctx.button "data-bp-preview-eyebrow"
    let title ← getAttr ctx.button "data-bp-popup-title"
    let panel ← createPreviewPanel "" s!"bp_realization_popup_panel bp_realization_popup_{ctx.kind}"
      eyebrow s!"Close {title}" "pinned" "anchored" none true
    let panelNum ← panelCounterRef.modifyGet fun n => (n + 1, n + 1)
    setAttr panel "id" s!"bp-realization-popup-{panelNum}"
    setAttr panel "role" "dialog"
    setAttr panel "aria-label" (if eyebrow.isEmpty then title else s!"{eyebrow}: {title}")
    let some surface ← createPreviewSurface bridge tracker registry panel
        (defaultBehavior := PanelBehavior.make "pinned" "anchored")
        (onClose? := some close)
      | panel.remove; return none
    -- The popup's own button carries its eyebrow and title, whichever opener opened it.
    let _ ← surface.showContent title html (some anchor) (some ctx.button)
    fillPreviewSlots bridge surface.body
    fillDocuments bridge surface.body
    let view := { panel, surface }
    ctx.viewRef.set (some view)
    return some view

  let openPopup (ctx : PopupCtx) (anchor : Element) (focus : Bool) (addressed := false) : DomM Unit := do
    if let some cur ← currentRef.get then
      if (← Js.strictEqual cur.ctx.button ctx.button) && (← Js.strictEqual cur.anchor anchor) then return ()
    close
    let v? ← match ← ctx.viewRef.get with
      | some v => pure (some v)
      | none => buildView ctx anchor
    let some v := v? | return ()
    currentRef.set (some { ctx, view := v, anchor, addressed })
    setHidden v.panel false
    v.surface.position (some anchor)
    setAttr anchor "aria-expanded" "true"
    setAttr anchor "aria-controls" (← getAttr v.panel "id")
    openScope.on doc "pointerdown" (capture := true) fun ev => do
      let some target ← ev.targetOption | return ()
      if ← elContains v.panel target then return ()
      if ← elContains anchor target then return ()
      -- Hover previews shown from inside the popup stay part of it.
      if (← closestEl target ".bp_preview_panel").isSome then return ()
      close
    openScope.on doc "keydown" fun ev => do
      if let some kb ← KeyboardEvent.fromEvent ev then
        if (← JsValue.toString (← kb.getKey)) == "Escape" then close
    if focus then
      if let some closeButton ← querySel v.panel ".bp_preview_panel_close" then
        focusElement closeButton

  -- A popup opened by address sits beside the card's code slot, which holds its
  -- hidden button.
  let cardAnchor (ctx : PopupCtx) : DomM Element := do
    let some popups ← closestEl ctx.button ".bp_realization_popups" | return ctx.button
    return (Js.Nullable.toOption (← popups.getParentElement)).getD ctx.button

  -- A layer's previews and documents load the first time it shows.
  let fillLayer (layer : Element) : DomM Unit := do
    if (← getAttr layer "data-bp-filled") == "1" then return ()
    setAttr layer "data-bp-filled" "1"
    fillPreviewSlots bridge layer
    fillDocuments bridge layer

  -- The layer a layer radio shows. Layer names are language names, safe in a selector.
  let layerOf? (choice : Element) : DomM (Option Element) := do
    let some layers ← closestEl choice ".bp_layers" | return none
    querySel layers s!":scope > .bp_layer[data-bp-layer=\"{← getAttr choice "value"}\"]"

  -- The browser decodes the hash into `:target`, so the program does not. Without a
  -- target, a popup the hash opened closes: the reader went back.
  let openAddressed : DomM Unit := do
    let some button ← docQuerySel doc "button[data-bp-popup]:target"
      | if let some cur ← currentRef.get then
          if cur.addressed then close
    let ctx ← instanceFor button
    openPopup ctx (← cardAnchor ctx) true (addressed := true)

  scope.on doc "click" fun ev => do
    let some target ← ev.targetOption | return ()
    if let some opener ← closestEl target "[data-bp-popup-opens]" then
      ev.preventDefault
      let some ctx ← find? (← getAttr opener "data-bp-popup-opens") | return ()
      let current ← currentRef.get
      let isCurrent ← match current with
        | some cur => pure ((← Js.strictEqual cur.ctx.button ctx.button) && (← Js.strictEqual cur.anchor opener))
        | none => pure false
      -- An opener inside the open popup is hidden once it closes.
      let anchor ← match current with
        | some cur => pure (if ← elContains cur.view.panel opener then cur.anchor else opener)
        | none => pure opener
      if isCurrent then close
      else openPopup ctx anchor ((← eventDetail ev) == (0 : Float))
    -- A link to the hash already in the location fires no `hashchange`. The browser
    -- moves `:target` before the next task, so look then, whichever hash it named.
    else if (← closestEl target "a[href*=\"#bp-\"]").isSome then
      let _ ← Timer.setTimeout openAddressed 0
  scope.on (← Window.current) "hashchange" fun _ => openAddressed
  scope.on doc "change" fun ev => do
    let some target ← ev.targetOption | return ()
    if !(← matchesSel target ".bp_layer_choice > input") then return ()
    if let some layer ← layerOf? target then fillLayer layer

  let dispose : DomM Unit := do
    try
      close
    finally
      try
        scope.dispose
      finally
        for ctx in ← instancesRef.modifyGet fun arr => (arr, #[]) do
          if let some v ← ctx.viewRef.modifyGet fun cur => (cur, none) then
            v.panel.remove

  return { openAddressed, dispose }

end VersoBlueprint.Vir.PageUi
