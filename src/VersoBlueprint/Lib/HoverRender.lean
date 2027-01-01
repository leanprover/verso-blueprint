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

/-- A local preview is one trigger with one sibling template containing a single
element. The page clones it on demand, so a key, a selector and a separate store
would all repeat the same association. -/
def templatePreviewRoot
    (rootClass triggerClass activeTriggerClass previewTitle panelClass : String)
    (trigger body : Verso.Output.Html)
    (focusable : Bool := false)
    (ariaLabel? : Option String := none)
    (eyebrow : String := "")
    (closeLabel : String := "Close preview")
    (extraTriggerAttrs : Array (String × String) := #[]) : Verso.Output.Html :=
  let triggerAttrs := Id.run do
    let mut attrs := #[
      ("class", s!"{triggerClass} {activeTriggerClass}"),
      ("data-bp-template-preview", panelClass),
      ("data-bp-preview-close-label", closeLabel),
      ("data-bp-preview-title", previewTitle)
    ]
    if !eyebrow.isEmpty then attrs := attrs.push ("data-bp-preview-eyebrow", eyebrow)
    if focusable then
      attrs := attrs.push ("tabindex", "0")
      attrs := attrs.push ("role", "button")
    if let some ariaLabel := ariaLabel? then
      attrs := attrs.push ("aria-label", ariaLabel)
    pure (attrs ++ extraTriggerAttrs)
  html%{
    <span class={rootClass}>
      <span {...triggerAttrs}>
        {trigger}
      </span>
      <template>
        {body}
      </template>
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
