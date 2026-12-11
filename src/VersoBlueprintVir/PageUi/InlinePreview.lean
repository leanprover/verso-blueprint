/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.PageUi.Surface
public import VersoBlueprintVir.DeclSnippet

public section

/-!
Inline preview popups (main + child panels) implemented directly in Lean `DomM`
with event delegation on `document`, `RuntimeRef InlinePopupState`, and
RAII-friendly disposal.

Replaces `src/VersoBlueprint/Commands/inline-preview.mjs`.
-/

namespace VersoBlueprint.Vir.PageUi

open Lean.Vir
open scoped Lean.Vir.Js
open Lean.Vir.Browser
open VersoBlueprint.Runtime.PopupPlacement
open VersoBlueprint.Runtime.PopupState

def inlineTriggerSelector : String :=
  ".bp_inline_preview_ref[data-bp-preview-id]"

private def hostPolicies : Array (String × String) := #[
  (".bp_relation_panel", "relation"),
  (".bp_graph_preview", "graph"),
  (".bp_group_hover_preview", "graph-group")
]

private def getOrCreateInlinePanel (id roleClass : String) : DomM Element := do
  let doc ← Document.current
  match Js.Nullable.toOption (← doc.getElementById (← jsStr id)) with
  | some existing => return existing
  | none =>
    createPreviewPanel id roleClass "" "Close inline preview" "hover" "anchored" none true

private def readInlinePreviewHost (trigger panel : @& Element) :
    DomM (Option (Element × String)) := do
  if ← elContains panel trigger then
    return none
  for (selector, kind) in hostPolicies do
    if let some host ← closestEl trigger selector then
      return some (host, kind)
  return none

private def clearPanelSizeLock (panel : @& Element) : DomM Unit := do
  if let some st ← ElementCSSInlineStyle.fromElement panel then
    let style ← st.getStyle
    removeStyleProp style "width"
    removeStyleProp style "min-height"

private def lockPanelSizeToCurrentRect (panel : @& Element) : DomM Unit := do
  let rect ← readElementRect panel
  if !rect.isPositiveSize then return ()
  if let some st ← ElementCSSInlineStyle.fromElement panel then
    let style ← st.getStyle
    setStyleProp style "width" (formatPx rect.width)
    setStyleProp style "min-height" (formatPx rect.height)

private def readResolvedPreviewHtml (res : Js.Any) : DomM String := do
  if !(← jsIsPresent res) then return ""
  if ← jsBoolField res "ok" then
    let html ← jsStringField res "html"
    if !html.isEmpty then return html
  jsStringField res "diagnosticHtml"

private def cancelTimerRef (ref : RuntimeRef (Option Timeout)) : DomM Unit := do
  if let some tok ← ref.get then
    ref.set none
    Timer.clearTimeout tok

private def resolveInlineTrigger (ev : @& Event) : DomM (Option Element) := do
  match ← ev.targetOption with
  | none => return none
  | some target =>
    if ← matchesSel target inlineTriggerSelector then return some target
    closestEl target inlineTriggerSelector

private def isPanelHoverOrFocus (panel : @& Element) : DomM Bool := do
  if ← matchesSel panel ":hover" then return true
  matchesSel panel ":focus-within"

private structure InlineCtx where
  bridge : HostBridge
  stateRef : RuntimeRef InlinePopupState
  activeTriggerRef : RuntimeRef (Option Element)
  activeHostRef : RuntimeRef (Option Element)
  childActiveTriggerRef : RuntimeRef (Option Element)
  mainHideTimerRef : RuntimeRef (Option Timeout)
  childHideTimerRef : RuntimeRef (Option Timeout)
  updateTimerRef : RuntimeRef (Option Timeout)
  mainSurfaceRef : RuntimeRef (Option PreviewSurface)
  childSurfaceRef : RuntimeRef (Option PreviewSurface)
  castStylesRef : RuntimeRef (Option VersoCast.Renderer.Styles)

private def InlineCtx.hideChild (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.childHideTimerRef
  ctx.stateRef.modify InlinePopupState.hideChild
  ctx.childActiveTriggerRef.set none
  if let some childSurf ← ctx.childSurfaceRef.get then
    childSurf.hideContent

private def InlineCtx.applyHostKind (ctx : InlineCtx) (panel : Element)
    (host? : Option (Element × String)) : DomM Unit := do
  match host? with
  | some (el, kind) =>
    ctx.activeHostRef.set (some el)
    if !kind.isEmpty then setAttr panel "data-bp-inline-host" kind
    else removeAttr panel "data-bp-inline-host"
  | none =>
    ctx.activeHostRef.set none
    removeAttr panel "data-bp-inline-host"

private def InlineCtx.hideMain (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.mainHideTimerRef
  cancelTimerRef ctx.updateTimerRef
  ctx.hideChild
  ctx.stateRef.modify InlinePopupState.hideMain
  ctx.activeTriggerRef.set none
  if let some mainSurf ← ctx.mainSurfaceRef.get then
    clearPanelSizeLock mainSurf.panel
    mainSurf.hideContent
    let _ ← mainSurf.setBehavior {}
    ctx.applyHostKind mainSurf.panel none

private def InlineCtx.cancelMainHide (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.mainHideTimerRef
  ctx.stateRef.modify InlinePopupState.cancelMainHide

private def InlineCtx.cancelChildHide (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.childHideTimerRef
  ctx.stateRef.modify InlinePopupState.cancelChildHide

private def InlineCtx.scheduleMainHide (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.mainHideTimerRef
  let gen? ← ctx.stateRef.modifyGet fun s =>
    let (next, g?) := s.scheduleMainHide
    (g?, next)
  match gen? with
  | none => ctx.hideMain
  | some gen =>
    let tok ← Timer.setTimeout (do
      let shouldFire ← ctx.stateRef.modifyGet fun s =>
        let (next, ok) := s.fireMainHide gen
        (ok, next)
      if shouldFire then ctx.hideMain) (180 : Float)
    ctx.mainHideTimerRef.set (some tok)

private def InlineCtx.scheduleChildHide (ctx : InlineCtx) : DomM Unit := do
  cancelTimerRef ctx.childHideTimerRef
  let gen ← ctx.stateRef.modifyGet fun s =>
    let (next, g) := s.scheduleChildHide
    (g, next)
  let tok ← Timer.setTimeout (do
    let shouldFire ← ctx.stateRef.modifyGet fun s =>
      let (next, ok) := s.fireChildHide gen
      (ok, next)
    if shouldFire then ctx.hideChild) (180 : Float)
  ctx.childHideTimerRef.set (some tok)

private def InlineCtx.triggerInsidePanels (ctx : InlineCtx) (trigger : @& Element) : DomM Bool := do
  if let some mainSurf ← ctx.mainSurfaceRef.get then
    if ← elContains mainSurf.panel trigger then return true
  if let some childSurf ← ctx.childSurfaceRef.get then
    if ← elContains childSurf.panel trigger then return true
  return false

private inductive EffectiveStatus where
  | missing
  | awaiting
  | proved
  | axiomLike
  | incomplete (direct dependency hasAny : Bool)

private def parseProvedStatus? (raw : Js.Any) : DomM (Option EffectiveStatus) := do
  if !(← jsIsPresent raw) then return none
  if let some sJs ← Js.cast? (target := Js.String) raw then
    let s ← JsValue.toString sJs
    match s with
    | "missing" => return some .missing
    | "proved" => return some .proved
    | "axiomLike" => return some .axiomLike
    | _ => return some (.incomplete false false false)
  if let some info ← jsFieldOpt raw "incomplete" then
    let knownSorry ← jsArrayItems (← jsField (JsHandleView.unsafeCast info) "knownSorry")
    let mut direct := false
    let mut dep := false
    for item in knownSorry do
      let origin ← jsStringField item "origin"
      if origin == "direct" then direct := true
      else if origin == "dependency" then dep := true
    return some (.incomplete direct dep (!knownSorry.isEmpty))
  return some (.incomplete false false false)

private def mergeStatusConservative (left right : Option EffectiveStatus) : Option EffectiveStatus :=
  match left, right with
  | none, r => r
  | l, none => l
  | some .missing, _ | _, some .missing => some .missing
  | some .axiomLike, _ | _, some .axiomLike => some .axiomLike
  | some .proved, r => r
  | l, some .proved => l
  | some (.incomplete d1 p1 a1), some (.incomplete d2 p2 a2) =>
    some (.incomplete (d1 || d2) (p1 || p2) (a1 || a2))
  | some .awaiting, r => r
  | l, some .awaiting => l

private def badgeOfStatus (present : Bool) (status : EffectiveStatus) :
    VersoBlueprint.Vir.DeclSnippet.DeclHeaderBadge :=
  if !present then
    { className := "bp_external_decl_missing", markSuffix := "missing", symbol := "!",
      title := "a Lean declaration named here was not found" }
  else
    match status with
    | .missing =>
      { className := "bp_external_decl_missing", markSuffix := "missing", symbol := "!",
        title := "a Lean declaration named here was not found" }
    | .awaiting =>
      { className := "bp_external_decl_awaiting", markSuffix := "awaiting", symbol := "…",
        title := "the declaration awaits capture" }
    | .proved =>
      { className := "bp_external_decl_ok", markSuffix := "proved", symbol := "✓",
        title := "complete: the Lean code checks, and so does everything it relies on" }
    | .axiomLike =>
      { className := "bp_external_decl_sorry", markSuffix := "axiom", symbol := "A",
        title := "relies on an axiom-like declaration, so it is assumed rather than proved" }
    | .incomplete direct dep hasAny =>
      let headerText :=
        if direct then "contains sorry"
        else if dep then "depends on sorry"
        else if hasAny then "sorry detected"
        else "unverified"
      { className := "bp_external_decl_sorry", markSuffix := "warning", symbol := "⚠",
        title := s!"the Lean code is unfinished ({headerText})" }

private def findExternalDeclObj? (manifestEntry : Js.Any) (canonical : String) : DomM (Option Js.Any) := do
  let some codeData ← jsFieldOpt manifestEntry "codeData" | return none
  let decls ← jsArrayItems (← jsField (JsHandleView.unsafeCast codeData) "externalDecls")
  for d in decls do
    if (← jsStringField d "canonical") == canonical then
      return some d
  return none

private def readEffectiveBadge? (ownerEntry : Js.Any) (declObj? : Option Js.Any) (canonical : String) :
    DomM (Option VersoBlueprint.Vir.DeclSnippet.DeclHeaderBadge) := do
  let present ← match declObj? with
    | some d => jsBoolFieldD d "present" true
    | none => pure true
  if !present then
    return some (badgeOfStatus false .missing)
  let mut hasCheck := false
  let mut mergedCheck : Option EffectiveStatus := none
  if let some codeData ← jsFieldOpt ownerEntry "codeData" then
    let checks ← jsArrayItems (← jsField (JsHandleView.unsafeCast codeData) "externalChecks")
    for pair in checks do
      let items ← jsArrayItems pair
      if h : items.size >= 2 then
        let name ← match ← Js.cast? (target := Js.String) items[0] with
          | some s => JsValue.toString s
          | none => pure ""
        if name == canonical then
          hasCheck := true
          let parsed ← parseProvedStatus? items[1]
          mergedCheck := mergeStatusConservative mergedCheck parsed
  let status : EffectiveStatus ←
    if hasCheck then
      pure (mergedCheck.getD (.incomplete false false false))
    else
      match declObj? with
      | some d =>
        let rawStatus ← jsField (JsHandleView.unsafeCast d) "provedStatus"
        pure ((← parseProvedStatus? rawStatus).getD .awaiting)
      | none =>
        return none
  return some (badgeOfStatus true status)

private def readRenderErrorMessage? (declObj : Js.Any) (canonical : String) : DomM (Option String) := do
  let raw? ← match ← jsFieldOpt declObj "renderError?" with
    | some r => pure (some r)
    | none => jsFieldOpt declObj "renderError"
  let some raw := raw? | return none
  if let some sJs ← Js.cast? (target := Js.String) raw then
    return some (← JsValue.toString sJs)
  if let some modUnavail ← jsFieldOpt raw "moduleUnavailable" then
    if let some sJs ← Js.cast? (target := Js.String) modUnavail then
      return some s!"module unavailable for {← JsValue.toString sJs}"
    let d ← jsStringField modUnavail "decl"
    if !d.isEmpty then return some s!"module unavailable for {d}"
  if let some exc ← jsFieldOpt raw "exception" then
    let d ← jsStringFieldD exc "decl" canonical
    let msg ← jsStringField exc "message"
    return some (if d.isEmpty then msg else s!"{d}: {msg}")
  return some (if canonical.isEmpty then "render failed" else s!"module unavailable for {canonical}")

private def readDeclOrigin? (manifestEntry : Js.Any) (declObj? : Option Js.Any) :
    DomM (Option VersoBlueprint.Vir.DeclSnippet.DeclHeaderOrigin) := do
  let mut origin := "source"
  if let some d := declObj? then
    if let some prov ← jsFieldOpt d "provenance" then
      if let some outWs ← jsFieldOpt prov "outWorkspace" then
        let modName ← jsStringField outWs "moduleName"
        if !modName.isEmpty then origin := modName
  if let some srcLoc ← jsFieldOpt manifestEntry "sourceLocation" then
    if ← jsBoolField srcLoc "ok" then
      if let some loc ← jsFieldOpt srcLoc "location" then
        let href ← jsStringField loc "href"
        let path ← jsStringField loc "path"
        let modName ← jsStringField loc "moduleName"
        let text := if !path.isEmpty then path else modName
        if !text.isEmpty || !href.isEmpty then
          return some { origin, text, href? := if href.isEmpty then none else some href }
  if let some d := declObj? then
    let href ← match ← jsFieldOpt d "sourceHref?" with
      | some h => match ← Js.cast? (target := Js.String) h with | some s => JsValue.toString s | none => pure ""
      | none => jsStringField d "sourceHref"
    if !href.isEmpty then
      return some { origin, text := origin, href? := some href }
  return none

private def readDeclSnippetLocator? (entry : Js.Any) : DomM (Option (Js.Any × String)) := do
  let some locator ← jsFieldOpt entry "declSnippet" | return none
  let chunkName ← jsStringField locator "chunkName"
  let revision ← jsStringField locator "revision"
  let recordKey ← jsStringField locator "recordKey"
  if chunkName.isEmpty || revision.isEmpty || recordKey.isEmpty then return none
  return some (locator, recordKey)

private inductive PendingDeclItem where
  | snippet (locator : Js.Any) (recordKey : String)
      (badge? : Option VersoBlueprint.Vir.DeclSnippet.DeclHeaderBadge)
      (origin? : Option VersoBlueprint.Vir.DeclSnippet.DeclHeaderOrigin)
  | missing (written : String)
  | renderError (written : String) (message : String) (sourceHref? : Option String)

private def buildPendingDeclItem?
    (ownerEntry : Js.Any) (codeEntry : Js.Any) (facetDecl? : Option Js.Any) :
    DomM (Option PendingDeclItem) := do
  if (← jsStringField codeEntry "targetKind") != "leanDecl" then return none
  let canonical ← jsStringField codeEntry "label"
  let declObj? ← match facetDecl? with
    | some d => pure (some d)
    | none => findExternalDeclObj? codeEntry canonical
  let written ← match declObj? with
    | some d => jsStringFieldD d "written" canonical
    | none => pure canonical
  if let some d := declObj? then
    if !(← jsBoolFieldD d "present" true) then
      return some (.missing written)
    if let some errMsg ← readRenderErrorMessage? d canonical then
      let href ← match ← jsFieldOpt d "sourceHref?" with
        | some h => match ← Js.cast? (target := Js.String) h with | some s => JsValue.toString s | none => pure ""
        | none => jsStringField d "sourceHref"
      return some (.renderError written errMsg (if href.isEmpty then none else some href))
  let some (locator, recordKey) ← readDeclSnippetLocator? codeEntry | return none
  let badge? ← readEffectiveBadge? ownerEntry declObj? canonical
  let origin? ← readDeclOrigin? codeEntry declObj?
  return some (.snippet locator recordKey badge? origin?)

private partial def resolvePendingItemsRec
    (loadChunk : Js.Function2 Js.Any Js.Any (Js.Promise Js.Any))
    (isCurrent : DomM Bool)
    (items : Array PendingDeclItem)
    (idx : Nat)
    (acc : Array VersoBlueprint.Vir.DeclSnippet.DeclListSpec)
    (onDone : Option (Array VersoBlueprint.Vir.DeclSnippet.DeclListSpec) → DomM Unit) : DomM Unit := do
  if !(← isCurrent) then return ()
  if h : idx < items.size then
    match items[idx] with
    | .missing written =>
      resolvePendingItemsRec loadChunk isCurrent items (idx + 1) (acc.push (.missing written)) onDone
    | .renderError written msg href? =>
      resolvePendingItemsRec loadChunk isCurrent items (idx + 1)
        (acc.push (.renderError written msg href?)) onDone
    | .snippet locator recordKey badge? origin? =>
      let chunkOpts ← Js.Object.empty
      let chunkProm ← Js.Function.call2 loadChunk locator (toAny chunkOpts)
      let onOk ← Js.Function.ofLeanVoid fun chunkRes => DomM.toRuntime do
        if !(← isCurrent) then return ()
        if (← jsBoolField chunkRes "ok") then
          if let some handle ← jsFieldOpt chunkRes "value" then
            resolvePendingItemsRec loadChunk isCurrent items (idx + 1)
              (acc.push (.rendered handle recordKey badge? origin?)) onDone
            return ()
        onDone none
      let onErr ← Js.Function.ofLeanVoid fun _ => DomM.toRuntime do
        if ← isCurrent then onDone none
      let _ ← Js.Promise.thenVoidWithRejection chunkProm onOk onErr
  else
    onDone (some acc)

private partial def collectCodeOnlyItemsRec
    (loadManifest : Js.Function2 Js.String Js.Any (Js.Promise Js.Any))
    (isCurrent : DomM Bool)
    (manifestEntry : Js.Any)
    (selfKey : String)
    (codeKeys : Array String)
    (idx : Nat)
    (acc : Array PendingDeclItem)
    (onDone : Option (Array PendingDeclItem) → DomM Unit) : DomM Unit := do
  if !(← isCurrent) then return ()
  if h : idx < codeKeys.size then
    let codeKey := codeKeys[idx]
    if codeKey.isEmpty || codeKey == selfKey then
      onDone none
      return ()
    let emptyOpts ← Js.Object.empty
    let prom ← Js.Function.call2 loadManifest (← jsStr codeKey) (toAny emptyOpts)
    let onOk ← Js.Function.ofLeanVoid fun codeEntry => DomM.toRuntime do
      if !(← isCurrent) then return ()
      if !(← jsIsPresent codeEntry) then
        onDone none
        return ()
      let canonical ← jsStringField codeEntry "label"
      let facetDecl? ← findExternalDeclObj? manifestEntry canonical
      match ← buildPendingDeclItem? manifestEntry codeEntry facetDecl? with
      | some item =>
        collectCodeOnlyItemsRec loadManifest isCurrent manifestEntry selfKey codeKeys
          (idx + 1) (acc.push item) onDone
      | none => onDone none
    let onErr ← Js.Function.ofLeanVoid fun _ => DomM.toRuntime do
      if ← isCurrent then onDone none
    let _ ← Js.Promise.thenVoidWithRejection prom onOk onErr
  else
    onDone (if acc.isEmpty then none else some acc)

private def resolveMathComponent (bridge : HostBridge) : DomM Js.Any := do
  match bridge.resolveMathComponent? with
  | some fn =>
    let undef := Js.erase (← Js.Nullable.null (α := Js.Any))
    Js.Function.call fn undef
  | none =>
    return Js.erase (← Js.Nullable.null (α := Js.Any))

private def tryResolveDeclReactPopup
    (ctx : InlineCtx)
    (lookupKey : String)
    (isCurrent : DomM Bool)
    (onReact : Lean.Vir.React.Node → DomM Unit)
    (onFallback : DomM Unit) : DomM Unit := do
  match ctx.bridge.loadManifestEntry?, ctx.bridge.loadDeclSnippetChunk? with
  | some loadManifest, some loadChunk =>
    let emptyOpts ← Js.Object.empty
    let entryProm ← Js.Function.call2 loadManifest (← jsStr lookupKey) (toAny emptyOpts)
    let renderPending (items : Array PendingDeclItem) : DomM Unit := do
      resolvePendingItemsRec loadChunk isCurrent items 0 #[] fun specs? => do
        if !(← isCurrent) then return ()
        match specs? with
        | some specs =>
          let mathFn ← resolveMathComponent ctx.bridge
          if let some node ← Lean.Vir.React.ReactM.run
              (VersoBlueprint.Vir.DeclSnippet.renderDeclListFromSpecs?
                ctx.castStylesRef specs mathFn) then
            onReact node
            return ()
          onFallback
        | none => onFallback
    let onEntryOk ← Js.Function.ofLeanVoid fun entry => DomM.toRuntime do
      if !(← isCurrent) then return ()
      if !(← jsIsPresent entry) then
        onFallback
        return ()
      let targetKind ← jsStringField entry "targetKind"
      if targetKind == "leanDecl" then
        match ← buildPendingDeclItem? entry entry none with
        | some item => renderPending #[item]
        | none => onFallback
      else if ← jsBoolField entry "codeOnlyPreview" then
        let rawKeys ← jsArrayItems (← jsField (JsHandleView.unsafeCast entry) "leanCodePreviewKeys")
        let mut codeKeys : Array String := #[]
        for rk in rawKeys do
          if let some sJs ← Js.cast? (target := Js.String) rk then
            codeKeys := codeKeys.push (← JsValue.toString sJs)
        if codeKeys.isEmpty then
          onFallback
        else
          collectCodeOnlyItemsRec loadManifest isCurrent entry lookupKey codeKeys 0 #[] fun items? => do
            if !(← isCurrent) then return ()
            match items? with
            | some items => renderPending items
            | none => onFallback
      else
        onFallback
    let onEntryErr ← Js.Function.ofLeanVoid fun _ => DomM.toRuntime do
      if ← isCurrent then onFallback
    let _ ← Js.Promise.thenVoidWithRejection entryProm onEntryOk onEntryErr
  | _, _ => onFallback

private def applyBindingHighlight (panel : @& Element) (binding : String) (active : Bool) :
    DomM Unit := do
  if binding.isEmpty then return ()
  let tokens ← querySelAllArray panel "[data-binding]"
  for tok in tokens do
    if (← getAttr tok "data-binding") == binding then
      let cl ← tok.getClassList
      if active then
        cl.add (← jsStr "binding-hl")
      else
        cl.remove (← jsStr "binding-hl")

private def bindPanelTokenHover (scope : DomScope) (panel : Element) : DomM Unit := do
  scope.on panel "mouseover" fun ev => do
    if let some target ← ev.targetOption then
      if let some tok ← closestEl target ".hl.lean .token[data-binding]" then
        applyBindingHighlight panel (← getAttr tok "data-binding") true
  scope.on panel "mouseout" fun ev => do
    if let some target ← ev.targetOption then
      if let some tok ← closestEl target ".hl.lean .token[data-binding]" then
        applyBindingHighlight panel (← getAttr tok "data-binding") false

private def InlineCtx.showChildHtml (ctx : InlineCtx) (childSurface : PreviewSurface)
    (trigger : Element) (key : String) (token : Nat) (html : String) : DomM Unit := do
  let committed ← ctx.stateRef.modifyGet fun s =>
    let (next, ok) := s.commitChildShow token
    (ok, next)
  if !committed then return ()
  if html.isEmpty then
    ctx.hideChild
    return ()
  cancelTimerRef ctx.mainHideTimerRef
  cancelTimerRef ctx.childHideTimerRef
  let rawTitle ← getAttrTrimmed trigger "data-bp-preview-title"
  let heading := if rawTitle.isEmpty then key else rawTitle
  ctx.childActiveTriggerRef.set (some trigger)
  let _ ← childSurface.showContent heading html (some trigger) (some trigger) (some {})

private def InlineCtx.showChildFromTrigger (ctx : InlineCtx) (trigger : Element) : DomM Unit := do
  let some childSurface ← ctx.childSurfaceRef.get | return ()
  let key ← getAttrTrimmed trigger "data-bp-preview-id"
  if key.isEmpty then
    ctx.hideChild
    return ()
  let lookupKey ← getAttrTrimmed trigger "data-bp-preview-key"
  if lookupKey.isEmpty then
    ctx.hideChild
    return ()
  let token ← ctx.stateRef.modifyGet fun s =>
    let (next, t) := s.beginChildShow
    (t, next)
  let isCurrent : DomM Bool := return (← ctx.stateRef.get).isChildRequestCurrent token
  let fallbackHtml : DomM Unit :=
    ctx.bridge.resolvePreviewAsync lookupKey
      (fun res => do
        let html ← readResolvedPreviewHtml res
        if !(← isCurrent) then return ()
        ctx.showChildHtml childSurface trigger key token html)
      (do if ← isCurrent then ctx.hideChild)
  tryResolveDeclReactPopup ctx lookupKey isCurrent
    (onReact := fun node => do
      let committed ← ctx.stateRef.modifyGet fun s =>
        let (next, ok) := s.commitChildShow token
        (ok, next)
      if !committed then return ()
      cancelTimerRef ctx.mainHideTimerRef
      cancelTimerRef ctx.childHideTimerRef
      let rawTitle ← getAttrTrimmed trigger "data-bp-preview-title"
      let heading := if rawTitle.isEmpty then key else rawTitle
      ctx.childActiveTriggerRef.set (some trigger)
      let _ ← childSurface.showReactNode heading node (some trigger) (some trigger) (some {}))
    (onFallback := fallbackHtml)

private def InlineCtx.commitMainAndRender (ctx : InlineCtx) (mainSurface : PreviewSurface)
    (trigger : Element) (key : String) (token : Nat)
    (renderBody : String → Bool → PanelBehavior → DomM Unit) : DomM Unit := do
  let inPanel ← elContains mainSurface.panel trigger
  let host? ←
    if inPanel then
      let prevKind := (← ctx.stateRef.get).hostKind
      pure ((← ctx.activeHostRef.get).map fun h => (h, prevKind))
    else
      readInlinePreviewHost trigger mainSurface.panel
  let hostKind := (host?.map (·.2)).getD ""
  let nextBehavior : PanelBehavior := {}
  let committed ← ctx.stateRef.modifyGet fun s =>
    let (next, ok) := s.commitMainShow token key hostKind nextBehavior inPanel
    (ok, next)
  if !committed then return ()
  cancelTimerRef ctx.mainHideTimerRef
  let _ ← mainSurface.setBehavior nextBehavior
  ctx.applyHostKind mainSurface.panel host?
  let rawTitle ← getAttrTrimmed trigger "data-bp-preview-title"
  let heading := if rawTitle.isEmpty then key else rawTitle
  renderBody heading inPanel nextBehavior

private def InlineCtx.showMainHtml (ctx : InlineCtx) (mainSurface : PreviewSurface)
    (trigger : Element) (key : String) (token : Nat) (html : String) : DomM Unit := do
  if !(← ctx.stateRef.get).isMainRequestCurrent token then return ()
  if html.isEmpty then
    ctx.hideMain
    return ()
  ctx.commitMainAndRender mainSurface trigger key token fun heading inPanel nextBehavior => do
    if inPanel then
      lockPanelSizeToCurrentRect mainSurface.panel
      ctx.activeTriggerRef.set none
      mainSurface.replaceBody heading html (some trigger) (updateSource := true)
      cancelTimerRef ctx.updateTimerRef
      let tok ← Timer.setTimeout (ctx.stateRef.modify InlinePopupState.finishPanelUpdate) (180 : Float)
      ctx.updateTimerRef.set (some tok)
    else
      ctx.hideChild
      clearPanelSizeLock mainSurface.panel
      ctx.activeTriggerRef.set (some trigger)
      let _ ← mainSurface.showContent heading html (some trigger) (some trigger) (some nextBehavior)

private def InlineCtx.showMainFromTrigger (ctx : InlineCtx) (trigger : Element) : DomM Unit := do
  if ← ctx.triggerInsidePanels trigger then
    ctx.showChildFromTrigger trigger
    return ()
  let some mainSurface ← ctx.mainSurfaceRef.get | return ()
  let key ← getAttrTrimmed trigger "data-bp-preview-id"
  if key.isEmpty then
    ctx.hideMain
    return ()
  let lookupKey ← getAttrTrimmed trigger "data-bp-preview-key"
  if lookupKey.isEmpty then
    ctx.hideMain
    return ()
  ctx.cancelMainHide
  let token ← ctx.stateRef.modifyGet fun s =>
    let (next, t) := s.beginMainShow
    (t, next)
  let isCurrent : DomM Bool := return (← ctx.stateRef.get).isMainRequestCurrent token
  let fallbackHtml : DomM Unit :=
    ctx.bridge.resolvePreviewAsync lookupKey
      (fun res => do
        let html ← readResolvedPreviewHtml res
        if !(← isCurrent) then return ()
        ctx.showMainHtml mainSurface trigger key token html)
      (do if ← isCurrent then ctx.hideMain)
  tryResolveDeclReactPopup ctx lookupKey isCurrent
    (onReact := fun node => do
      ctx.commitMainAndRender mainSurface trigger key token fun heading inPanel nextBehavior => do
        if inPanel then
          lockPanelSizeToCurrentRect mainSurface.panel
          ctx.activeTriggerRef.set none
          mainSurface.replaceBodyReact heading node (some trigger) (updateSource := true)
          cancelTimerRef ctx.updateTimerRef
          let tok ← Timer.setTimeout (ctx.stateRef.modify InlinePopupState.finishPanelUpdate) (180 : Float)
          ctx.updateTimerRef.set (some tok)
        else
          ctx.hideChild
          clearPanelSizeLock mainSurface.panel
          ctx.activeTriggerRef.set (some trigger)
          let _ ← mainSurface.showReactNode heading node (some trigger) (some trigger) (some nextBehavior))
    (onFallback := fallbackHtml)

private def InlineCtx.handleTriggerEnter (ctx : InlineCtx) (ev : Event) : DomM Unit := do
  let some trigger ← resolveInlineTrigger ev | return ()
  if ← ctx.triggerInsidePanels trigger then
    ctx.cancelChildHide
    ctx.showChildFromTrigger trigger
  else
    ctx.cancelMainHide
    ctx.showMainFromTrigger trigger

private def InlineCtx.handleTriggerLeave (ctx : InlineCtx) (ev : Event) : DomM Unit := do
  let (some mainSurface, some childSurface) := (← ctx.mainSurfaceRef.get, ← ctx.childSurfaceRef.get)
    | return ()
  let some trigger ← resolveInlineTrigger ev | return ()
  let related? ← eventRelatedTarget? ev
  if ← ctx.triggerInsidePanels trigger then
    if ← isPanelHoverOrFocus childSurface.panel then return ()
    if ← shouldKeepOpen related? (some trigger) (some childSurface.panel) then return ()
    ctx.scheduleChildHide
  else
    let state ← ctx.stateRef.get
    if !state.behavior.isHover then return ()
    let connected ← trigger.isConnected
    let triggerKey ← getAttrTrimmed trigger "data-bp-preview-id"
    let childContainsRel ← match related? with
      | some rel => elContains childSurface.panel rel
      | none => pure false
    let childActive := childContainsRel || (← isPanelHoverOrFocus childSurface.panel)
    let panelActive ← isPanelHoverOrFocus mainSurface.panel
    if state.shouldIgnoreMainTriggerLeave triggerKey connected childActive panelActive then
      return ()
    if ← shouldKeepOpen related? (some trigger) (some mainSurface.panel) then return ()
    ctx.scheduleMainHide

private def InlineCtx.handleMainPanelLeave (ctx : InlineCtx) (ev : Event) : DomM Unit := do
  let (some mainSurface, some childSurface) := (← ctx.mainSurfaceRef.get, ← ctx.childSurfaceRef.get)
    | return ()
  let state ← ctx.stateRef.get
  if !state.behavior.isHover then return ()
  let related? ← eventRelatedTarget? ev
  let childContainsRel ← match related? with
    | some rel => elContains childSurface.panel rel
    | none => pure false
  let childActive := childContainsRel || (← isPanelHoverOrFocus childSurface.panel)
  let ptrWithin ← pointerWithinPanel mainSurface.panel ev
  let panelActive ← isPanelHoverOrFocus mainSurface.panel
  let ignored ← ctx.stateRef.modifyGet fun s =>
    let (next, ig) := s.handleMainPanelLeave childActive ptrWithin panelActive
    (ig, next)
  if ignored then return ()
  if ← shouldKeepOpen related? (← ctx.activeTriggerRef.get) (some mainSurface.panel) then return ()
  ctx.scheduleMainHide

private def InlineCtx.handleChildPanelLeave (ctx : InlineCtx) (ev : Event) : DomM Unit := do
  let some childSurface ← ctx.childSurfaceRef.get | return ()
  if ← pointerWithinPanel childSurface.panel ev then return ()
  let related? ← eventRelatedTarget? ev
  if ← shouldKeepOpen related? (← ctx.childActiveTriggerRef.get) (some childSurface.panel) then return ()
  ctx.scheduleChildHide

structure InlinePreviewController where
  mainSurface : PreviewSurface
  childSurface : PreviewSurface
  hideMain : DomM Unit
  hideChild : DomM Unit
  showFromTrigger : Element → DomM Unit
  dispose : DomM Unit

def mountInlinePreview
    (bridge : HostBridge) (tracker : PlacementTracker) (registry : DismissRegistry) :
    DomM (Option InlinePreviewController) := do
  let doc ← Document.current
  let some body := Js.Nullable.toOption (← doc.getBody)
    | return none
  setAttr body "data-bp-inline-preview-bound" "1"

  let ctx : InlineCtx := {
    bridge
    stateRef := ← RuntimeRef.new ({} : InlinePopupState)
    activeTriggerRef := ← RuntimeRef.new none
    activeHostRef := ← RuntimeRef.new none
    childActiveTriggerRef := ← RuntimeRef.new none
    mainHideTimerRef := ← RuntimeRef.new none
    childHideTimerRef := ← RuntimeRef.new none
    updateTimerRef := ← RuntimeRef.new none
    mainSurfaceRef := ← RuntimeRef.new none
    childSurfaceRef := ← RuntimeRef.new none
    castStylesRef := ← RuntimeRef.new none
  }

  let mainPanelEl ← getOrCreateInlinePanel "bp-inline-preview-panel" "bp_inline_preview_panel"
  let childPanelEl ← getOrCreateInlinePanel
    "bp-inline-preview-child-panel"
    "bp_inline_preview_panel bp_inline_preview_panel_child"

  let some mainSurface ← createPreviewSurface bridge tracker registry mainPanelEl
      (defaultBehavior := {})
      (onClose? := some ctx.hideMain)
    | return none
  let some childSurface ← createPreviewSurface bridge tracker registry childPanelEl
      (defaultBehavior := {})
      (onClose? := some ctx.hideChild)
    | return none
  ctx.mainSurfaceRef.set (some mainSurface)
  ctx.childSurfaceRef.set (some childSurface)

  let scope ← DomScope.create
  scope.on doc "mouseover" ctx.handleTriggerEnter
  scope.on doc "focusin" ctx.handleTriggerEnter
  scope.on doc "mouseout" ctx.handleTriggerLeave
  scope.on doc "focusout" ctx.handleTriggerLeave
  scope.on doc "keydown" fun ev => do
    if let some kb ← KeyboardEvent.fromEvent ev then
      let key ← JsValue.toString (← kb.getKey)
      if key == "Escape" then ctx.hideMain

  scope.on mainSurface.panel "mouseenter" fun _ => ctx.cancelMainHide
  scope.on mainSurface.panel "focusin" fun _ => ctx.cancelMainHide
  scope.on mainSurface.panel "mouseleave" ctx.handleMainPanelLeave
  scope.on mainSurface.panel "focusout" ctx.handleMainPanelLeave
  scope.on childSurface.panel "mouseenter" fun _ => do
    ctx.cancelMainHide
    ctx.cancelChildHide
  scope.on childSurface.panel "focusin" fun _ => do
    ctx.cancelMainHide
    ctx.cancelChildHide
  scope.on childSurface.panel "mouseleave" ctx.handleChildPanelLeave
  scope.on childSurface.panel "focusout" ctx.handleChildPanelLeave
  bindPanelTokenHover scope mainSurface.panel
  bindPanelTokenHover scope childSurface.panel

  let dispose : DomM Unit := do
    try
      ctx.hideMain
    finally
      ctx.castStylesRef.set none
      scope.dispose

  return some {
    mainSurface
    childSurface
    hideMain := ctx.hideMain
    hideChild := ctx.hideChild
    showFromTrigger := ctx.showMainFromTrigger
    dispose
  }

end VersoBlueprint.Vir.PageUi
