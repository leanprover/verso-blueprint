/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprintRuntime.DeclSnippet

public section

namespace Informal.HoverRender

/-- A generated fragment names a target in the Blueprint, even when the
link is later embedded in a slide deck. Literal deck links skip this helper. -/
def siteLinkAttrs (href : String) (extra : Array (String × String) := #[]) :
    Array (String × String) :=
  let attrs := #[("href", href)] ++ extra
  if href.startsWith "#" then attrs.push ("data-bp-site-fragment", "") else attrs

/-- Many triggers can name the same manifest entry. The element owns focus
and placement. The key selects the body. The remaining fields describe
the heading for this use of the entry. -/
structure InlinePreviewTarget where
  lookupKey : String
  title : String
  headerLabel? : Option String := none
  headerHref? : Option String := none
  eyebrow? : Option String := none
  status? : Option StatusKeyEntry := none

/-- Use the surface's own caption if this entry has no title. -/
def InlinePreviewTarget.titleOr (target : InlinePreviewTarget) (fallback : String) : String :=
  if target.title.isEmpty then fallback else target.title

/-- A summary link has just a key. Other references may supply header details. -/
def inlinePreviewAttrs (lookupKey : String) (extraClass := "") : Array (String × String) :=
  let cls := if extraClass.isEmpty then "bp_inline_preview_ref" else s!"{extraClass} bp_inline_preview_ref"
  #[("class", cls), ("data-bp-preview-key", lookupKey)]

/-- The trigger attributes, shared by native HTML and typed preview bodies. -/
def InlinePreviewTarget.attrs (target : InlinePreviewTarget) (extraClass := "") : Array (String × String) :=
  let optional (name : String) (value? : Option String) := (value?.map ((name, ·))).toArray
  inlinePreviewAttrs target.lookupKey extraClass ++
    #[("data-bp-preview-title", target.title)] ++
    optional "data-bp-preview-header-label" target.headerLabel? ++
    optional "data-bp-preview-header-href" target.headerHref? ++
    optional "data-bp-preview-eyebrow" target.eyebrow? ++
    optional "data-bp-preview-status-symbol" (target.status?.map (·.symbol)) ++
    optional "data-bp-preview-status-class" (target.status?.map (·.classSuffix)) ++
    optional "data-bp-preview-status-title" (target.status?.map (·.meaning))

end Informal.HoverRender
