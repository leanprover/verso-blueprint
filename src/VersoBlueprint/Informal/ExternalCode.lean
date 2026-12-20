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

private def renderFailedStatus : ExternalDeclStatusView :=
  { className := "bp_external_decl_error", panelText := "render failed", headerText := "render failed" }

private def externalDeclStatusView (decl : Data.ExternalRef) : ExternalDeclStatusView :=
  if (externalRenderFailure? decl).isSome then renderFailedStatus
  else
    let statusView := declarationStatusPresentation decl.provedStatus decl.present
    { className := statusView.externalDeclClass, panelText := statusView.externalPanelText,
      headerText := statusView.externalHeaderText }

private def externalDeclNode (item : LinkedExternalDecl) : Output.Html :=
  let declTxt := html%{<code>{Lean.Html.text s!"{item.decl.written}"}</code>}
  if let some href := item.href then
    Informal.LeanCodeLink.renderResolved
      item.decl.canonical declTxt "" (some href)
      (previewTitle := s!"{item.decl.canonical}")
  else
    declTxt

private structure ExternalDeclRowData where
  liAttrs : Array (String × String) := #[]
  head : Output.Html := .empty
  body : Output.Html := .empty
  footer : Output.Html := .empty

private def externalDeclHead (item : LinkedExternalDecl) (status : ExternalDeclStatusView) : Output.Html :=
  html%{
    <div class="bp_external_decl_head">
      {externalDeclNode item}
      <span class={status.className}>{Lean.Html.text status.panelText}</span>
    </div>
  }

private def renderFailureFooter (href? : Option String) : Output.Html :=
  html%{
    <div class="bp_external_decl_meta bp_external_decl_rendered_meta">
      <span class={s!"bp_external_status_badge bp_external_decl_footer_status {renderFailedStatus.className}"}>
        {Lean.Html.text renderFailedStatus.panelText}
      </span>
      {if let some href := href? then
        html%{<span class="bp_external_decl_rendered_source"><a class="bp_code_link" href={href}>open source</a></span>}
       else .empty}
    </div>
  }

/-- Canonical snippet lookup `(exports, snippet)` keyed by declaration `Name`. -/
abbrev DeclSnippetLookup :=
  Name → Option (VersoBlueprint.DeclSnippet.DenseSubVersoExport × VersoBlueprint.DeclSnippet.ManualDeclSnippet)

/-- An explicit capture failure takes precedence over any available payload. -/
private def resolvePresentSnippet (lookup : Name → Option α) (decl : Data.ExternalRef) :
    Except ExternalDeclRenderError α := do
  if let some err := decl.renderError? then throw err
  let some snippet := lookup decl.canonical | throw (.moduleUnavailable decl.canonical)
  return snippet

/-- Headings and folded panels need the same failure decision as individual rows. -/
def withResolvedRenderError (hasSnippet : Name → Bool)
    (decl : Data.ExternalRef) : Data.ExternalRef :=
  if !decl.present then decl else
  match resolvePresentSnippet (fun name => guard (hasSnippet name)) decl with
  | .ok _ => decl
  | .error err => { decl with renderError? := some err }

/-- Compute the declaration header status badge for one external reference
occurrence (shared by live page/panel rendering and cache-backed grafts). -/
def headerBadgeForDecl (decl : Data.ExternalRef) : ExternalDeclHeaderBadge :=
  let status := externalDeclStatusView decl
  let (markSuffix, symbol) := declarationStatusMark decl.provedStatus decl.present
  -- The mark's meaning, then the status detail when it adds something (where a `sorry` is).
  let meaning := statusMeaning symbol
  let title := if markSuffix == "warning" then s!"{meaning} ({status.headerText})" else meaning
  { className := status.className, markSuffix, symbol, title }

/-- Resolve an occurrence once, using a locator for the manifest or a decoded
snippet for static output. Missing names and failures need no rendering resources. -/
def resolveDeclRow (lookup : Name → Option α) (decl : Data.ExternalRef) :
    VersoBlueprint.DeclSnippet.DeclRow α :=
  if !decl.present then .missing decl.written.toString else
  match resolvePresentSnippet lookup decl with
  | .error err => .renderError decl.written.toString err.message decl.sourceHref?
  | .ok snippet => .snippet snippet (some (headerBadgeForDecl decl)) (externalDeclHeaderSourceOfRef? decl)

private abbrev RenderSnippet (m : Type → Type) :=
  VersoBlueprint.DeclSnippet.DenseSubVersoExport → VersoBlueprint.DeclSnippet.ManualDeclSnippet →
    Option ExternalDeclHeaderBadge → Option ExternalDeclHeaderSource → m Output.Html

private def renderWithHovers [Monad m] [MonadStateOf (Verso.Code.Hover.State Output.Html) m] :
    RenderSnippet m :=
  fun exports snippet badge origin =>
    Informal.DeclSnippet.renderDeclSnippetHtmlWithHovers exports snippet badge origin

private def missingExternalDeclBody : Output.Html :=
  html%{
    <pre class="bp_external_decl_stmt bp_code_hover_none">
      {Lean.Html.text s!"declaration not found ({Data.ExternalDeclLookupError.message .notPresentAtRegistration})"}
    </pre>
  }

/-- Said in place of a docstring that the block shows as its statement. -/
private def adoptedDocstringNote : Output.Html :=
  html%{<p class="bp_external_decl_adopted_note">Its docstring is the statement above.</p>}

/-- A row renders its declaration's docstring unless the block adopted it as its
statement (`adoptedDocstring?`), in which case a note stands in for it. -/
private def externalDeclRowDataWith [Monad m]
    (lookupSnippet : DeclSnippetLookup)
    (renderSnippet : RenderSnippet m)
    (adoptedDocstring? : Option Name)
    (item : LinkedExternalDecl) : m ExternalDeclRowData := do
  match resolveDeclRow lookupSnippet item.decl with
  | .missing _ =>
    pure {
      liAttrs := #[("class", "bp_external_decl_item")] ++ item.anchorAttrs
      head := externalDeclHead item (externalDeclStatusView item.decl)
      body := missingExternalDeclBody
    }
  | .renderError _ message href? =>
    pure {
      liAttrs := #[("class", "bp_external_decl_item")] ++ item.anchorAttrs
      head := externalDeclHead item renderFailedStatus
      body := .element "pre" #[("class", "bp_external_decl_stmt bp_external_decl_render_error")]
        (.text s!"Render failed: {message}")
      footer := renderFailureFooter href?
    }
  | .snippet (exports, snippet) badge origin =>
    let html ← renderSnippet exports snippet badge origin
    let body : Output.Html := .element "div" #[("class", "bp_external_decl_rendered")] html
    if adoptedDocstring? == some item.decl.canonical then
      pure {
        liAttrs := #[("class",
          "bp_external_decl_item bp_external_decl_item_rendered bp_external_decl_docstring_adopted")] ++
          item.anchorAttrs
        body
        footer := adoptedDocstringNote
      }
    else
      pure {
        liAttrs := #[("class", "bp_external_decl_item bp_external_decl_item_rendered")] ++ item.anchorAttrs
        body
      }

private def renderExternalDeclRow (row : ExternalDeclRowData) : Output.Html :=
  html%{
    <li {...row.liAttrs}>
      {row.head}
      {row.body}
      {row.footer}
    </li>
  }

/--
Render external declaration rows while leaving the declaration body strategy
abstract.

Isolated preview rendering passes the self-contained body renderer. Normal page
rendering and generated-cache rendering pass direct hover-table body renderers,
but all paths share the row status, anchors, and footer layout.
-/
private def renderExternalDeclRowsWith [Monad m]
    (lookupSnippet : DeclSnippetLookup)
    (renderSnippet : RenderSnippet m)
    (linkedDecls : Array LinkedExternalDecl)
    (adoptedDocstring? : Option Name := none) : m (Array Output.Html) :=
  linkedDecls.mapM fun item => do
    let rowData ← externalDeclRowDataWith lookupSnippet renderSnippet adoptedDocstring? item
    pure <| renderExternalDeclRow rowData

private def renderExternalDeclRows
    (lookupSnippet : DeclSnippetLookup)
    (linkedDecls : Array LinkedExternalDecl)
    (adoptedDocstring? : Option Name) : Array Output.Html :=
  Id.run <| renderExternalDeclRowsWith lookupSnippet
    (fun exports snippet badge origin =>
      pure <| Informal.DeclSnippet.renderDeclSnippetSelfContained exports snippet badge origin)
    linkedDecls adoptedDocstring?

private def renderExternalDeclList (rows : Array Output.Html) : Output.Html :=
  html%{<ul class="bp_code_hover_list bp_external_decl_list">{Output.Html.seq rows}</ul>}

private abbrev ExternalDeclCacheHoverRender :=
  StateM (Verso.Code.Hover.State Output.Html)

/--
Render the canonical hover-preview body for external Lean code references.

This is the standalone variant for callers that do not have a page or generated
cache hover table. Generated HTML-cache entries should use
`renderPreviewHtmlWithCacheHovers` instead. `adoptedDocstring?` names a declaration
whose docstring the block shows as its statement.
-/
def renderPreviewHtml
    (externalDecls : Array Data.ExternalRef)
    (lookupSnippet : DeclSnippetLookup)
    (getDeclHref : Name → Option String := fun _ => none)
    (getDeclAnchorAttrs : Data.ExternalRef → Array (String × String) := fun _ => #[])
    (adoptedDocstring? : Option Name := none) : Output.Html :=
  if externalDecls.isEmpty then
    .empty
  else
    let linkedDecls := externalDecls.map (linkedExternalDecl getDeclHref getDeclAnchorAttrs)
    renderExternalDeclList <| renderExternalDeclRows lookupSnippet linkedDecls adoptedDocstring?

/--
Render external Lean code references into
the generated HTML-cache hover table.

Unlike `renderPreviewHtml`, this registers highlighted-code hovers directly in
`hoverState` so generated cache entries carry normal `data-verso-hover` attributes
and the payloads live in `HtmlCache.hoverDocs`, matching other cached Lean fragments.
Canonical entries retain the docstring. A facet that shows it as prose can
request a separate panel with the adoption note.
-/
def renderPreviewHtmlWithCacheHovers
    (externalDecls : Array Data.ExternalRef)
    (hoverState : Verso.Code.Hover.State Output.Html)
    (lookupSnippet : DeclSnippetLookup)
    (getDeclHref : Name → Option String := fun _ => none)
    (adoptedDocstring? : Option Name := none) :
    Output.Html × Verso.Code.Hover.State Output.Html :=
  if externalDecls.isEmpty then
    (.empty, hoverState)
  else
    let linkedDecls := externalDecls.map (linkedExternalDecl getDeclHref (fun _ => #[]))
    let (rows, hoverState) :=
      (renderExternalDeclRowsWith (m := ExternalDeclCacheHoverRender) lookupSnippet
        renderWithHovers linkedDecls adoptedDocstring?).run hoverState
    (renderExternalDeclList rows, hoverState)

/--
Render an external-code panel into a real page `Html.State`.

This is the normal page-rendering path for `(lean := ...)` references. It renders
directly from canonical `DeclSnippet` payloads into Verso's page hover table, so
repeated external declaration docstrings are emitted once per page without any
intermediate hover-marker rewriting.
-/
def renderPanelWithPageHovers [Monad m] (panelHeader : CodePanelHeader)
    (summaryTitle : String) (indicator : Output.Html)
    (externalDecls : Array Data.ExternalRef)
    (lookupSnippet : DeclSnippetLookup)
    (getDeclHref : Name → Option String)
    (getDeclAnchorAttrs : Data.ExternalRef → Array (String × String) := fun _ => #[])
    (folded : Bool := false)
    (adoptedDocstring? : Option Name := none)
    (wrapBody : Output.Html → Output.Html := id) :
    Verso.Doc.Html.HtmlT Verso.Genre.Manual m Output.Html := do
  if externalDecls.isEmpty then
    pure .empty
  else
    let linkedDecls := externalDecls.map (linkedExternalDecl getDeclHref getDeclAnchorAttrs)
    let rows ← renderExternalDeclRowsWith lookupSnippet
      renderWithHovers linkedDecls adoptedDocstring?
    pure <| mkCodePanel panelHeader summaryTitle indicator
      (wrapBody (renderExternalDeclList rows))
      (folded := folded)

end ExternalCode
end Informal
