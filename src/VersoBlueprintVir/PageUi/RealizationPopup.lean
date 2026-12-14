/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.PageUi.TypedPopup
public import VersoBlueprintRuntime.RealizationDocument

public section

/-!
Realization popups on a card's realizations section, in the shared preview panel
shell: a status opens its realization (content, requirements, links), and a link
opens its comparison (claims, then the realizations it relates, side by side).

`Informal.RealizationsSection` renders each popup into a
`<template data-bp-popup-template>` beside a `button[data-bp-popup]` that carries its
address and title, inside a card's visually hidden `.bp_realization_popups`. The
first time a popup opens, its panel is built. Each time it opens, the panel is filled
from the template: each `[data-bp-preview-slot]` from the page's typed previews, and
each `pre[data-bp-document]` from the site's document store, so pages do not carry
every document. Closing a popup empties it and unmounts its slots' React roots.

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

A card's layers are hidden radios and a side by side checkbox
(`RealizationsSection.layers`). Choosing a layer loads its content the first time and
writes its address, `#bp-view=<node>/<language>`, into the location; side by side loads
every layer of the card. The Lean mark's preview chooses them: `[data-bp-layer-show]`
shows the layer it names, alone or, with `data-bp-layer-side`, beside the Lean code, and
`[data-bp-link-review]` opens a link's pill on the card. Either closes the preview and
brings what it changed into view. A layer's "Back to Lean" is a `[data-bp-layer-show]`
too.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open scoped Lean.Vir.Js
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupPlacement
open VersoBlueprint.Runtime.PopupState

/-- The preview slots shown together: the React root of each, and a generation that
`clear` advances so a pending preview does not land in an emptied slot. -/
private structure PreviewSlots where
  roots : RuntimeRef (Array (RuntimeRef (Option Lean.Vir.React.Root)))
  generation : RuntimeRef Nat

private def PreviewSlots.create : DomM PreviewSlots :=
  return { roots := ← RuntimeRef.new #[], generation := ← RuntimeRef.new 0 }

/-- Unmount every slot's root, and drop the previews still pending for them. -/
private def PreviewSlots.clear (slots : PreviewSlots) : DomM Unit := do
  slots.generation.modify (· + 1)
  for root in ← slots.roots.modifyGet fun roots => (roots, #[]) do
    unmountReactRoot root

/-- Fill each preview slot under `root` through the page's typed previews. Each slot has
its own React root and `panelKey`, so slots shown together keep distinct heading ids;
`counter` numbers them across the page. -/
private def PreviewSlots.fill (slots : PreviewSlots) (typed : TypedPreviews)
    (counter : RuntimeRef Nat) (root : @& Element) : DomM Unit := do
  let generation ← slots.generation.get
  let isCurrent : DomM Bool := return (← slots.generation.get) == generation
  for slot in ← querySelAllArray root "[data-bp-preview-slot]" do
    let key ← getAttrTrimmed slot "data-bp-preview-slot"
    let n ← counter.modifyGet fun n => (n + 1, n + 1)
    let rootRef ← RuntimeRef.new (none : Option Lean.Vir.React.Root)
    slots.roots.modify (·.push rootRef)
    let display (content : PreviewContent) : DomM Unit :=
      renderPreviewContent typed.bridge rootRef s!"vbp-realization-slot-{n}-" slot content
    display (.inr (previewMessageHtml "loading" "Loading preview" ""))
    typed.resolve key isCurrent (fun content _ => display content) (panelKey := s!"realization-{n}")

/-- A handle from `realizationDocumentStore`, whose decoder returns this type. -/
private def textChunkOfHandle (handle : @& Js.Any) : RuntimeM VersoBlueprint.RealizationDocuments.TextChunk :=
  LeanRef.fromJSL (JsHandleView.unsafeCast handle)

/-- Fill each document under `root` with its text: the manifest locates its digest in
`realizationDocumentStore`, and the page's chunk cache loads that chunk once for every
document it holds. -/
private def fillDocuments (bridge : HostBridge) (root : @& Element) : DomM Unit := do
  -- `data-bp-document-state` is `loading` or `loaded`; a document that failed to load
  -- has none, so showing it again retries.
  for pre in ← querySelAllArray root "pre[data-bp-document]:not([data-bp-document-state])" do
    setText pre "Loading…"
    setAttr pre "data-bp-document-state" "loading"
    let missing : DomM Unit := do
      setText pre "This document's text could not be loaded."
      removeAttr pre "data-bp-document-state"
    let digest ← getAttr pre "data-bp-document"
    let display (text : String) : DomM Unit := do
      -- Code keeps the code font; prose documents restyle it (`bp_comparison_document_prose`).
      -- A captured document can be empty, which is not the same as missing.
      clearChildren pre
      if text.isEmpty then
        setText pre "This document is empty."
      else
        let _ ← pre.appendChild (← createEl (← Document.current) "code" "" (some text))
      setAttr pre "data-bp-document-state" "loaded"
    let onChunk (result : Js.Any) : DomM Unit := do
      let some handle ← loadedHandle? result | missing
      match (← textChunkOfHandle handle).find? digest with
      | some text => display text
      | none => missing
    match bridge.locateRealizationDocument?, bridge.loadChunk? with
    | some locate, some loadChunk =>
      let onLocator (raw : Js.Any) : DomM Unit := do
        match ← chunkLocator? raw with
        | some loc =>
          discard <| DomM.onSettled (← requestChunk loadChunk VersoBlueprint.realizationDocumentStore loc)
            onChunk fun _ => missing
        | none => missing
      discard <| DomM.onSettled (← locate.call (← jsStr digest)) onLocator fun _ => missing
    | _, _ => missing

private structure PopupView where
  panel : Element
  surface : PreviewSurface
  /-- The template's markup, which fills the panel each time it opens. -/
  html : String
  title : String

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
    (typed : TypedPreviews) (tracker : PlacementTracker) (registry : DismissRegistry) :
    DomM RealizationPopupController := do
  let bridge := typed.bridge
  let doc ← Document.current
  let instancesRef ← RuntimeRef.new (#[] : Array PopupCtx)
  let currentRef ← RuntimeRef.new (none : Option OpenPopup)
  let panelCounterRef ← RuntimeRef.new (0 : Nat)
  let scope ← DomScope.create
  let openScope ← DomScope.create
  -- The open popup's slots, and every shown layer's, which stay until disposal.
  let popupSlots ← PreviewSlots.create
  let layerSlots ← PreviewSlots.create
  let slotCounter ← RuntimeRef.new (0 : Nat)

  let close : DomM Unit := do
    let some current ← currentRef.modifyGet fun cur => (cur, none) | return ()
    openScope.dispose
    setAttr current.anchor "aria-expanded" "false"
    let v := current.view
    let hadFocus ← match Js.Nullable.toOption (← doc.getActiveElement) with
      | some active => elContains v.panel active
      | none => pure false
    popupSlots.clear
    v.surface.hideContent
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

  -- The panel and its surface; the controller's scope owns the surface's close handler.
  let buildView (ctx : PopupCtx) : DomM (Option PopupView) := do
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
    let some surface ← createPreviewSurface bridge tracker registry scope panel
        (defaultBehavior := PanelBehavior.make "pinned" "anchored")
        (onClose? := some close)
      | panel.remove; return none
    let view := { panel, surface, html, title }
    ctx.viewRef.set (some view)
    return some view

  let openPopup (ctx : PopupCtx) (anchor : Element) (focus : Bool) (addressed := false) : DomM Unit := do
    if let some cur ← currentRef.get then
      if (← Js.strictEqual cur.ctx.button ctx.button) && (← Js.strictEqual cur.anchor anchor) then return ()
    close
    let v? ← match ← ctx.viewRef.get with
      | some v => pure (some v)
      | none => buildView ctx
    let some v := v? | return ()
    -- The popup's own button carries its eyebrow and title, whichever opener opened it.
    v.surface.showHtml v.title v.html (some anchor) (source? := some ctx.button)
    -- Each opening fills the panel afresh, so a failed document or preview retries.
    popupSlots.fill typed slotCounter v.surface.body
    fillDocuments bridge v.surface.body
    currentRef.set (some { ctx, view := v, anchor, addressed })
    setAttr anchor "aria-expanded" "true"
    setAttr anchor "aria-controls" (← getAttr v.panel "id")
    bindPinnedDismissal openScope v.panel (pure true) (elContains anchor ·) close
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
    if (← getAttr layer "data-bp-filled") != "1" then
      setAttr layer "data-bp-filled" "1"
      layerSlots.fill typed slotCounter layer
    fillDocuments bridge layer

  -- The layer a layer radio shows. Layer names are language names, safe in a selector.
  let layerOf? (choice : Element) : DomM (Option Element) := do
    let some layers ← closestEl choice ".bp_layers" | return none
    querySel layers s!":scope > .bp_layer_stage > .bp_layer[data-bp-layer=\"{← getAttr choice "value"}\"]"

  -- The address names the layer shown, replacing the entry so switching adds no
  -- history. The bootstrap checks the radio a `#bp-view=…` address targets. The URL
  -- keeps the page's path: Verso pages set `<base href>`, against which a bare `#…`
  -- names another page.
  let chosen (choice : Element) : DomM Unit := do
    if let some layer ← layerOf? choice then fillLayer layer
    let window ← Window.current
    let location ← window.getLocation
    let page := (← JsValue.toString (← location.getPathname)) ++ (← JsValue.toString (← location.getSearch))
    let history ← window.getHistory
    history.replaceState (← history.getState) (← jsStr "") (← jsNullStr s!"{page}#{← getAttr choice "id"}")

  -- Side by side may show a layer whose radio is not checked, so it fills every layer.
  let fillAllLayers (layers : Element) : DomM Unit := do
    for layer in ← querySelAllArray layers ":scope > .bp_layer_stage > .bp_layer" do fillLayer layer

  -- A preview panel holding `el`, such as the Lean mark's, closes: it covered the card
  -- it just changed.
  let closePanelOf (el : Element) : DomM Unit := do
    let some panel ← closestEl el ".bp_preview_panel" | return ()
    discard <| dismissSurface registry panel

  -- A `[data-bp-layer-show]` shows the layer whose radio it names, beside the Lean code
  -- when it has `data-bp-layer-side`, else alone: it opens a folded code panel, checks
  -- the radio, sets side by side, closes the preview it was in, and moves focus to the
  -- layer, which scrolls it into view. "Back to Lean" names the Lean radio.
  let showLayer (shower : Element) : DomM Unit := do
    let some choice := Js.Nullable.toOption (← doc.getElementById (← jsStr (← getAttr shower "data-bp-layer-show")))
      | return ()
    let some input ← HTMLInputElement.fromElement choice | return ()
    let some layers ← closestEl choice ".bp_layers" | return ()
    if let some panel ← closestEl layers "details" then setAttr panel "open" ""
    input.setChecked true
    let side ← matchesSel shower "[data-bp-layer-side]"
    if let some box ← querySel layers ":scope > .bp_layer_tools > .bp_side_by_side > input" then
      if let some box ← HTMLInputElement.fromElement box then box.setChecked side
    chosen choice
    if side then fillAllLayers layers
    closePanelOf shower
    if let some layer ← layerOf? choice then focusElement layer

  -- A `[data-bp-link-review]` opens the link pill it names on the card, and a folded
  -- "N more" holding it, then moves focus to the pill.
  let openReview (opener : Element) : DomM Unit := do
    let some pill := Js.Nullable.toOption (← doc.getElementById (← jsStr (← getAttr opener "data-bp-link-review")))
      | return ()
    if let some more ← closestEl pill ".bp_link_more" then setAttr more "open" ""
    setAttr pill "open" ""
    closePanelOf opener
    if let some summary ← querySel pill ":scope > summary" then focusElement summary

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
    else if let some shower ← closestEl target "[data-bp-layer-show]" then
      showLayer shower
    else if let some opener ← closestEl target "[data-bp-link-review]" then
      openReview opener
    -- A link to the hash already in the location fires no `hashchange`. The browser
    -- moves `:target` before the next task, so look then, whichever hash it named.
    else if (← closestEl target "a[href*=\"#bp-\"]").isSome then
      let _ ← Timer.setTimeout openAddressed 0
  scope.on (← Window.current) "hashchange" fun _ => openAddressed
  scope.on doc "change" fun ev => do
    let some target ← ev.targetOption | return ()
    if ← matchesSel target ".bp_layer_choice > input" then chosen target
    else if ← matchesSel target ".bp_side_by_side > input" then
      if let some layers ← closestEl target ".bp_layers" then fillAllLayers layers

  -- A layer checked before the program mounted, by its address or by the reader,
  -- loads now; the URL already says what it should.
  for choice in ← docQuerySelAllArray doc ".bp_layer_choice > input:checked" do
    if let some layer ← layerOf? choice then fillLayer layer

  let dispose : DomM Unit := do
    try
      close
      layerSlots.clear
    finally
      try
        scope.dispose
      finally
        for ctx in ← instancesRef.modifyGet fun arr => (arr, #[]) do
          if let some v ← ctx.viewRef.modifyGet fun cur => (cur, none) then
            v.panel.remove

  return { openAddressed, dispose }

end VersoBlueprint.Vir.PageUi
