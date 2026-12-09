/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import Verso
import VersoManual
import VersoBlueprint.DirectiveArgParsing
import VersoBlueprint.ExternalRefSnapshot
import VersoBlueprint.Informal.Block.Common
import VersoBlueprint.Informal.LeanCodeLink
import VersoBlueprint.LeanNameParsing

/-!
Parsing and rendering support for external Lean declarations attached to an
informal block.

Directive authors write names with `(lean := "...")`. This module turns those
names into stable external references during elaboration, then renders the
shared external-code panel and hover-preview rows during HTML generation.
-/

namespace Informal

/--
If enabled, unresolved or ambiguous external Lean names in `(lean := "...")` are treated as
errors instead of warnings.
-/
register_option verso.blueprint.externalCode.strictResolve : Bool := {
  defValue := false
  descr := "Treat unresolved or ambiguous `(lean := ...)` external references as errors"
}

namespace ExternalCode

open Verso Doc Elab
open Lean Elab

/--
Parse and normalize `(lean := "a,b,c")` directive values into canonical external refs.

Returns `(refs, invalidEntries)` where invalid entries keep the original token plus parse error.
-/
def parseExternalCodeList (lean : Option String) :
    Array Data.ExternalRef × Array String :=
  match lean with
  | none => (#[], #[])
  | some s =>
    (DirectiveArgParsing.splitCommaSeparatedList s).foldl (init := (#[], #[])) fun (acc, invalid) ref =>
      match LeanNameParsing.parseE ref with
      | .ok name =>
        let extRef := Data.ExternalRef.ofName name .directiveLean
        (acc.push extRef, invalid)
      | .error err =>
        (acc, invalid.push s!"{ref} ({err})")

private def parsedExternalRef (ref : Data.ExternalRef) : Data.ExternalRef :=
  { ref with canonical := ref.written.eraseMacroScopes }

private def resolvedExternalRef (ref : Data.ExternalRef) (resolved : Name) : Data.ExternalRef :=
  { ref with canonical := resolved.eraseMacroScopes }

section
variable {m : Type → Type} [Monad m]

private def resolveExternalNameCandidates [MonadResolveName m] [MonadOptions m] [MonadEnv m]
    [MonadLog m] [AddMessageContext m]
    (name : Name) : m (Array Name) := do
  let resolved ← Lean.resolveGlobalName name (enableLog := false)
  return resolved.foldl (init := #[]) fun acc (candidate, fieldList) =>
    if fieldList.isEmpty && !acc.contains candidate then
      acc.push candidate
    else
      acc

private def pushExternalRefUnique [MonadError m]
    (label : Name) (labelSyntax : Syntax)
    (acc : Array Data.ExternalRef) (ref : Data.ExternalRef) : m (Array Data.ExternalRef) := do
  match acc.find? (fun entry => entry.canonical == ref.canonical) with
  | some prev =>
    throwErrorAt labelSyntax
      m!"Label {label} has duplicate external Lean reference '{ref.written}' (canonical '{ref.canonical}'); previously declared as '{prev.written}'"
  | none =>
    return acc.push ref

/--
Resolve parsed external refs in the current namespace/open scope.

Resolution keeps provenance snapshots and rejects duplicate canonical names as errors.
When strict mode is disabled, unresolved/ambiguous names are kept as parsed and reported as warnings.
-/
def resolveExternalCodeList [MonadResolveName m] [MonadOptions m] [MonadLiftT CoreM m] [MonadEnv m]
    [MonadLog m] [AddMessageContext m] [MonadError m]
    (label : Name) (labelSyntax : Syntax)
    (refs : Array Data.ExternalRef) : m (Array Data.ExternalRef) := do
  let strictResolve :=
    (← getOptions).get
      verso.blueprint.externalCode.strictResolve.name
      verso.blueprint.externalCode.strictResolve.defValue
  let resolvedRefs ← refs.foldlM (init := #[]) fun acc ref => do
    let candidates ← resolveExternalNameCandidates ref.written
    match candidates.toList with
    | [] =>
      let msg := m!"Label {label}: external Lean name '{ref.written}' could not be resolved in current namespace/open declarations"
      if strictResolve then
        throwErrorAt labelSyntax msg
      else
        logWarningAt labelSyntax m!"{msg}; keeping parsed name"
        let ref := parsedExternalRef ref
        pushExternalRefUnique label labelSyntax acc ref
    | [resolved] =>
      let ref := resolvedExternalRef ref resolved
      pushExternalRefUnique label labelSyntax acc ref
    | many =>
      let msg := m!"Label {label}: external Lean name '{ref.written}' is ambiguous ({String.intercalate ", " (many.map toString)})"
      if strictResolve then
        throwErrorAt labelSyntax msg
      else
        logWarningAt labelSyntax m!"{msg}; keeping parsed name"
        let ref := parsedExternalRef ref
        pushExternalRefUnique label labelSyntax acc ref
  liftM <| registerExternalRefsAtCurrentDir (← getOptions) resolvedRefs

end

private structure LinkedExternalDecl where
  decl : Data.ExternalRef
  href : Option String := none
  anchorAttrs : Array (String × String) := #[]

/-- Build the small render model used by both preview and panel rows. -/
private def linkedExternalDecl
    (getDeclHref : Name → Option String)
    (getDeclAnchorAttrs : Data.ExternalRef → Array (String × String))
    (decl : Data.ExternalRef) : LinkedExternalDecl :=
  {
    decl
    href := decl.href? getDeclHref
    anchorAttrs := getDeclAnchorAttrs decl
  }

/--
Status-derived rendering data for one linked external declaration.

The panel badge and rendered footer intentionally share one view so status
wording and CSS classification cannot drift between compact and expanded rows.
-/
private structure ExternalDeclStatusView where
  className : String
  panelText : String
  headerText : String

private def externalDeclStatusView (item : LinkedExternalDecl) : ExternalDeclStatusView :=
  let statusView := declarationStatusPresentation item.decl.provedStatus item.decl.present
  if (externalRenderFailure? item.decl).isSome then
    { className := "bp_external_decl_error", panelText := "render failed", headerText := "render failed" }
  else
    { className := statusView.externalDeclClass, panelText := statusView.externalPanelText,
      headerText := statusView.externalHeaderText }

private def externalDeclNode (item : LinkedExternalDecl) : Output.Html :=
  open Verso.Output.Html in
  let declTxt := {{<code>{{.text s!"{item.decl.written}"}}</code>}}
  if let some href := item.href then
    Informal.LeanCodeLink.renderResolved
      item.decl.canonical declTxt "" (some href)
      (previewTitle := s!"{item.decl.canonical}")
  else
    declTxt

private partial def htmlNodeToVersoHtml :
    VersoBlueprint.Runtime.ExternalDeclView.HtmlNode Output.Html → Output.Html
  | .raw html => .raw html
  | .text value => .text value
  | .elem tag attrs children =>
    .element tag attrs (.seq (children.map htmlNodeToVersoHtml))
  | .seq items => .seq (items.map htmlNodeToVersoHtml)
  | .embed html => html

/-- Resolve whether a present external declaration has a stored canonical view.
If missing and no explicit render error is already recorded, attach
`moduleUnavailable` so headings, folded panels, and rows agree on the warning. -/
def withResolvedRenderError (lookupHtml : Name → Option ExternalDeclRenderedHtml)
    (decl : Data.ExternalRef) : Data.ExternalRef :=
  if !decl.present || decl.renderError?.isSome then
    decl
  else
    match lookupHtml decl.canonical with
    | some _ => decl
    | none => { decl with renderError? := some (.moduleUnavailable decl.canonical) }

/-- Compute the declaration header status badge for one external reference
occurrence. -/
def headerBadgeForDecl (decl : Data.ExternalRef) : ExternalDeclHeaderBadge :=
  let status := externalDeclStatusView { decl }
  let (markSuffix, symbol) := declarationStatusMark decl.provedStatus decl.present
  -- The mark's meaning, then the status detail when it adds something (where a `sorry` is).
  let meaning := statusMeaning symbol
  let title := if markSuffix == "warning" then s!"{meaning} ({status.headerText})" else meaning
  { className := status.className, markSuffix, symbol, title }

/-- Compute the single-source-of-truth per-occurrence presentation record from
an already-resolved `ExternalRef`. -/
def occurrenceViewOfResolvedDecl (decl : Data.ExternalRef)
    (adoptedDocstring? : Option Name := none) : ExternalDeclOccurrenceView :=
  let status := externalDeclStatusView { decl }
  let badge := headerBadgeForDecl decl
  let origin? := externalDeclHeaderSourceOfRef? decl
  let openSourceHref? := if decl.present then decl.sourceHref? else none
  let adoptedDocstring := adoptedDocstring? == some decl.canonical
  if !decl.present then
    {
      written := decl.written.toString
      kind := .missing
      panelText := status.panelText
      badge
      origin? := none
      openSourceHref? := none
      adoptedDocstring := false
    }
  else
    match decl.renderError? with
    | some err =>
      {
        written := decl.written.toString
        kind := .renderError
        panelText := status.panelText
        renderError? := some err.message
        badge
        origin?
        openSourceHref?
        adoptedDocstring := false
      }
    | none =>
      {
        written := decl.written.toString
        kind := .ok
        panelText := status.panelText
        badge
        origin?
        openSourceHref?
        adoptedDocstring
      }

def occurrenceViewForDecl (lookupHtml : Name → Option ExternalDeclRenderedHtml)
    (decl : Data.ExternalRef) (adoptedDocstring? : Option Name := none) :
    ExternalDeclOccurrenceView :=
  occurrenceViewOfResolvedDecl (withResolvedRenderError lookupHtml decl) adoptedDocstring?

def occurrenceViewForCachedDecl (decl : Data.ExternalRef)
    (view? : Option CanonicalExternalDeclView)
    (adoptedDocstring? : Option Name := none) : ExternalDeclOccurrenceView :=
  let resolved :=
    if !decl.present || decl.renderError?.isSome || view?.isSome then decl
    else { decl with renderError? := some (.moduleUnavailable decl.canonical) }
  occurrenceViewOfResolvedDecl resolved adoptedDocstring?

private def registerHoverPayload [Monad m] [MonadStateOf (Verso.Code.Hover.State Output.Html) m]
    (payload : ExternalDeclHoverPayload) : m Nat :=
  modifyGet fun st =>
    let (id, dedup) := st.dedup.insert (.raw payload.html)
    (id, { st with dedup })

private def renderedViewWithHoverTable [Monad m]
    (registerHoverPayload : ExternalDeclHoverPayload → m Nat)
    (renderedHtml : ExternalDeclRenderedHtml) : m CanonicalExternalDeclView := do
  -- This is the local version of the future upstream Verso helper described in
  -- doc/ROADMAP.md: register portable fragment hovers, then remap local ids.
  let rewrites ← renderedHtml.hoverPayloads.mapM fun payload => do
    let hoverId ← registerHoverPayload payload
    pure {
      localId := payload.localId
      attrReplacement := s!"data-verso-hover=\"{hoverId}\""
      inlineReplacement := ""
    }
  pure <| renderedHtml.rewriteHoversView rewrites

/--
Transfer snippet-local hover payloads into the real Verso page hover table so
identical payloads share a page hover id across all rendered declarations.
-/
private def renderedViewWithPageHovers [Monad m]
    (renderedHtml : ExternalDeclRenderedHtml) :
    Verso.Doc.Html.HtmlT Verso.Genre.Manual m CanonicalExternalDeclView :=
  renderedViewWithHoverTable registerHoverPayload renderedHtml

private abbrev ExternalDeclCacheHoverRender :=
  StateM (Verso.Code.Hover.State Output.Html)

private def renderedViewWithCacheHovers
    (renderedHtml : ExternalDeclRenderedHtml) :
    ExternalDeclCacheHoverRender CanonicalExternalDeclView :=
  renderedViewWithHoverTable registerHoverPayload renderedHtml

/--
Render external declaration rows while leaving only the hover-table transfer
strategy abstract. All paths share `occurrenceViewForDecl` and
`VersoBlueprint.Runtime.ExternalDeclView.renderDeclRowNode`, keeping links as
structured `Output.Html` elements so Verso's page finalizer can relativize them.
-/
private def renderExternalDeclRowsWith [Monad m]
    (lookupHtml : Name → Option ExternalDeclRenderedHtml)
    (transferView : ExternalDeclRenderedHtml → m CanonicalExternalDeclView)
    (linkedDecls : Array LinkedExternalDecl)
    (adoptedDocstring? : Option Name := none) :
    m (Array (VersoBlueprint.Runtime.ExternalDeclView.HtmlNode Output.Html)) :=
  linkedDecls.mapM fun item => do
    let occ := occurrenceViewForDecl lookupHtml item.decl adoptedDocstring?
    let view? ←
      if occ.kind == .ok then
        match lookupHtml item.decl.canonical with
        | some rendered => some <$> transferView rendered
        | none => pure none
      else
        pure none
    pure <| VersoBlueprint.Runtime.ExternalDeclView.renderDeclRowNode occ view?
      (declNode? := some (.embed (externalDeclNode item)))
      (anchorAttrs := item.anchorAttrs)

private def renderExternalDeclListHtml
    (rows : Array (VersoBlueprint.Runtime.ExternalDeclView.HtmlNode Output.Html)) : Output.Html :=
  if rows.isEmpty then .empty
  else htmlNodeToVersoHtml (VersoBlueprint.Runtime.ExternalDeclView.renderDeclListNode rows)

/--
Render the canonical hover-preview body for external Lean code references.

This is the standalone variant for callers that do not have a page or generated
cache hover table. Generated HTML-cache entries should use
`renderCanonicalCacheEntry` or `renderPreviewHtmlWithCacheHovers` instead.
`adoptedDocstring?` names a declaration whose docstring the block shows as its
statement.
-/
def renderPreviewHtml
    (externalDecls : Array Data.ExternalRef)
    (lookupHtml : Name → Option ExternalDeclRenderedHtml)
    (getDeclHref : Name → Option String := fun _ => none)
    (getDeclAnchorAttrs : Data.ExternalRef → Array (String × String) := fun _ => #[])
    (adoptedDocstring? : Option Name := none) : Output.Html :=
  if externalDecls.isEmpty then
    .empty
  else
    let linkedDecls := externalDecls.map (linkedExternalDecl getDeclHref getDeclAnchorAttrs)
    let rows := Id.run <| renderExternalDeclRowsWith lookupHtml
      (fun rendered => pure rendered.selfContainedView) linkedDecls adoptedDocstring?
    renderExternalDeclListHtml rows

/--
Transfer one canonical external declaration into the generated HTML-cache hover
table, returning the hover-remapped `CanonicalExternalDeclView` (when available)
paired with its default `ExternalDeclOccurrenceView`.
-/
def renderCanonicalCacheEntry
    (decl : Data.ExternalRef)
    (hoverState : Verso.Code.Hover.State Output.Html)
    (lookupHtml : Name → Option ExternalDeclRenderedHtml) :
    Option CanonicalExternalDeclView × ExternalDeclOccurrenceView × Verso.Code.Hover.State Output.Html :=
  let occ := occurrenceViewForDecl lookupHtml decl
  if occ.kind != .ok then
    (none, occ, hoverState)
  else
    match lookupHtml decl.canonical with
    | none =>
      (none, occurrenceViewForCachedDecl decl none, hoverState)
    | some renderedHtml =>
      let (view, hoverState) := (renderedViewWithCacheHovers renderedHtml).run hoverState
      (some view, occ, hoverState)

/--
Render one external declaration occurrence against a cached canonical view
(used by cache-backed grafts without HTML string surgery).
-/
def renderCachedOccurrenceHtml (decl : Data.ExternalRef)
    (view? : Option CanonicalExternalDeclView)
    (adoptedDocstring? : Option Name := none) : Output.Html :=
  let occ := occurrenceViewForCachedDecl decl view? adoptedDocstring?
  htmlNodeToVersoHtml <| VersoBlueprint.Runtime.ExternalDeclView.renderDeclListNode
    #[VersoBlueprint.Runtime.ExternalDeclView.renderDeclRowNode (α := Output.Html) occ view?]

/--
Render the canonical hover-preview body for external Lean code references into
the generated HTML-cache hover table.

Unlike `renderPreviewHtml`, this does not expand isolated hover payloads inline.
Generated cache entries carry normal `data-verso-hover` attributes and the
payloads live in `HtmlCache.hoverDocs`, matching other cached Lean fragments.
-/
def renderPreviewHtmlWithCacheHovers
    (externalDecls : Array Data.ExternalRef)
    (hoverState : Verso.Code.Hover.State Output.Html)
    (lookupHtml : Name → Option ExternalDeclRenderedHtml)
    (getDeclHref : Name → Option String := fun _ => none) :
    Output.Html × Verso.Code.Hover.State Output.Html :=
  if externalDecls.isEmpty then
    (.empty, hoverState)
  else
    let linkedDecls := externalDecls.map (linkedExternalDecl getDeclHref (fun _ => #[]))
    let (rows, hoverState) :=
      (renderExternalDeclRowsWith lookupHtml renderedViewWithCacheHovers linkedDecls).run hoverState
    (renderExternalDeclListHtml rows, hoverState)

/--
Render an external-code panel into a real page `Html.State`.

This is the normal page-rendering path for `(lean := ...)` references. It
remaps declaration-local highlighted-code hover ids into Verso's page hover
table, so repeated external declaration docstrings are emitted once per page
instead of once per occurrence.
-/
def renderPanelWithPageHovers [Monad m] (panelHeader : CodePanelHeader)
    (summaryTitle : String) (indicator : Output.Html)
    (externalDecls : Array Data.ExternalRef)
    (lookupHtml : Name → Option ExternalDeclRenderedHtml)
    (getDeclHref : Name → Option String)
    (getDeclAnchorAttrs : Data.ExternalRef → Array (String × String) := fun _ => #[])
    (folded : Bool := false)
    (adoptedDocstring? : Option Name := none) :
    Verso.Doc.Html.HtmlT Verso.Genre.Manual m Output.Html := do
  if externalDecls.isEmpty then
    pure .empty
  else
    let linkedDecls := externalDecls.map (linkedExternalDecl getDeclHref getDeclAnchorAttrs)
    let rows ← renderExternalDeclRowsWith lookupHtml
      renderedViewWithPageHovers linkedDecls adoptedDocstring?
    pure <| mkCodePanel panelHeader summaryTitle indicator
      (renderExternalDeclListHtml rows)
      (folded := folded)

end ExternalCode
end Informal
