/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Verso
public import VersoManual
public import VersoBlueprint.Lib.HtmlId
public import VersoBlueprint.Lib.PreviewMode
public import VersoBlueprintRuntime.InlinePreview
public import VersoBlueprint.TraversalIndex

public section

namespace Informal.HoverRender

open Lean

def previewKey (s : String) : String :=
  Informal.HtmlId.key s

def inlinePreviewRenderProperty : Name := Name.mkSimple "Informal.inlinePreview.rendering"

def inlinePreviewMarkerBlock : Verso.Genre.Manual.Block := {
  name := Name.mkSimple "Informal.inlinePreview.marker"
  properties := ({} : Verso.NameMap String).insert inlinePreviewRenderProperty "1"
    (by unfold inlinePreviewRenderProperty; grind)
}

def inInlinePreviewRender [Monad m] :
    Verso.Doc.Html.HtmlT Verso.Genre.Manual m Bool := do
  let ctxt ← Verso.Doc.Html.HtmlT.context
  pure <| match ctxt.propertyValue inlinePreviewRenderProperty with
    | some "1" => true
    | _ => false

def withInlinePreviewRenderContext {m α}
    (act : Verso.Doc.Html.HtmlT Verso.Genre.Manual m α) :
    Verso.Doc.Html.HtmlT Verso.Genre.Manual m α :=
  withReader
    (fun ctx =>
      let tctx := ctx.traverseContext
      { ctx with
        traverseContext := {
          tctx with
          blockContext := tctx.blockContext.push (.other inlinePreviewMarkerBlock)
        }
      })
    act

/--
Attributes that let the runtime bind template previews under one root element.

The runtime builds the root's preview panel from the shared shell: `panelClass`
names its role for sizing and placement, and `eyebrow` says what kind of popup it is.
`keyboardEntry` lets Down move into the panel. It is for a root with one trigger: with
several, the panel can belong to the trigger under the pointer, not to the focused one.
-/
def templatePreviewDescriptorAttrs
    (panelClass templateSelector triggerSelector : String)
    (keyAttr : String := "data-bp-preview-label")
    (titleAttr? : Option String := none)
    (triggerBoundAttr : String := "data-bp-bound")
    (allowHtmlCache : Bool := false)
    (mode : PreviewMode := .hover)
    (placement : PreviewPlacement := .anchored)
    (eyebrow : String := "")
    (closeLabel : String := "Close preview")
    (keyboardEntry : Bool := false) : Array (String × String) :=
  let attrs := #[
    ("data-bp-template-preview-root", "true"),
    ("data-bp-template-preview-panel-class", panelClass),
    ("data-bp-template-preview-template-selector", templateSelector),
    ("data-bp-template-preview-trigger-selector", triggerSelector),
    ("data-bp-template-preview-key-attr", keyAttr),
    ("data-bp-template-preview-title-attr", titleAttr?.getD keyAttr),
    ("data-bp-template-preview-trigger-bound-attr", triggerBoundAttr),
    ("data-bp-template-preview-mode", mode.dataValue),
    ("data-bp-template-preview-placement", placement.dataValue),
    ("data-bp-template-preview-close-label", closeLabel)
  ]
  let attrs := if eyebrow.isEmpty then attrs else attrs.push ("data-bp-template-preview-eyebrow", eyebrow)
  let attrs := if keyboardEntry then attrs.push ("data-bp-template-preview-keyboard", "true") else attrs
  if allowHtmlCache then
    attrs.push ("data-bp-template-preview-allow-html-cache", "true")
  else
    attrs

def templatePreviewRoot
    (rootClass triggerClass activeTriggerClass templateClass keyAttr key previewTitle : String)
    (panelClass : String)
    (titleAttr? : Option String := none)
    (trigger body : Verso.Output.Html)
    (focusable : Bool := false)
    (ariaLabel? : Option String := none)
    (eyebrow : String := "")
    (closeLabel : String := "Close preview")
    (extraTriggerAttrs : Array (String × String) := #[])
    (keyboardEntry : Bool := false) :
    Verso.Output.Html :=
  let rootAttrs :=
    #[("class", rootClass)] ++
      templatePreviewDescriptorAttrs
        panelClass
        s!"template.{templateClass}[{keyAttr}]"
        s!".{activeTriggerClass}[{keyAttr}]"
        keyAttr
        titleAttr?
        (eyebrow := eyebrow)
        (closeLabel := closeLabel)
        (keyboardEntry := keyboardEntry)
  let triggerAttrs := Id.run do
    let mut attrs := #[
      ("class", s!"{triggerClass} {activeTriggerClass}"),
      (keyAttr, key),
      ("data-bp-preview-title", previewTitle)
    ]
    if focusable then
      attrs := attrs.push ("tabindex", "0")
      attrs := attrs.push ("role", "button")
    if let some ariaLabel := ariaLabel? then
      attrs := attrs.push ("aria-label", ariaLabel)
    pure (attrs ++ extraTriggerAttrs)
  let templateAttrs := #[("class", templateClass), (keyAttr, key)]
  html%{
    <span {...rootAttrs}>
      <span {...triggerAttrs}>
        {trigger}
      </span>
      <template {...templateAttrs}>
        {body}
      </template>
    </span>
  }

def summaryPreviewWrap
    (labelNode : Verso.Output.Html)
    (previewLabel? : Option Name)
    (previewLookupKey? : Option String := none) : Verso.Output.Html :=
  match previewLabel? with
  | some label =>
      let attrs := Id.run do
        let mut attrs := #[
          ("class", "bp_summary_preview_wrap bp_summary_preview_wrap_active"),
          ("data-bp-preview-label", s!"{label}")
        ]
        if let some previewKey := previewLookupKey? then
          attrs := attrs.push ("data-bp-preview-key", previewKey)
        pure attrs
      .element "span" attrs labelNode
  | none => html%{
      <span class="bp_summary_preview_wrap">
        {labelNode}
      </span>
    }

/-- Wrap `node` in an inline preview trigger with the attributes `trigger`, or leave it
alone when `trigger` is empty. -/
def inlinePreviewTrigger (trigger : Array (String × String)) (node : Verso.Output.Html) :
    Verso.Output.Html :=
  if trigger.isEmpty then node else .element "span" trigger node

/-- Render one inline preview trigger. Set `focusable` when the content has
no keyboard stop of its own. The runtime loads the body by `lookupKey?`. -/
def inlinePreviewTargetNode
    (node : Verso.Output.Html) (target : InlinePreviewTarget) (focusable := false) : Verso.Output.Html :=
  let attrs := if focusable then target.attrs.push ("tabindex", "0") else target.attrs
  inlinePreviewTrigger attrs node

/-- A reference to `label`: a link to `href?` titled with the label, or a titled span when
the target has no destination. Native HTML and typed preview bodies share it, and the
browser's Cast renderer builds the same structure. -/
def referenceLink (label : String) (href? : Option String) (content : Verso.Output.Html) :
    Verso.Output.Html :=
  match href? with
  | some href => .element "a" #[("href", href), ("title", label)] content
  | none => .element "span" #[("title", label)] content

end Informal.HoverRender
