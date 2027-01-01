/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public section

namespace Informal.HoverRender

/--
All attributes needed to bind one inline preview trigger to its runtime panel.

`triggerId` is the page-local UI id used for hover state. `lookupKey?` is the
shared preview-data key used to load the preview body; the two are often but
not always the same value. The rest fill the shared panel header: `eyebrow?`
names the kind of popup, `status?` is the target's status mark (its symbol, status
class suffix and meaning), and `headerLabel?`/`headerHref?` are the title's tooltip
and link.
-/
structure InlinePreviewTarget where
  triggerId : String
  title : String
  lookupKey? : Option String := none
  headerLabel? : Option String := none
  headerHref? : Option String := none
  eyebrow? : Option String := none
  status? : Option (String × String × String) := none

/-- Use the surface's own caption if this entry has no title. -/
def InlinePreviewTarget.titleOr (target : InlinePreviewTarget) (fallback : String) : String :=
  if target.title.isEmpty then fallback else target.title

/-- Build a target whose trigger id and manifest lookup key are the same. -/
def InlinePreviewTarget.manifestBacked (lookupKey title : String) : InlinePreviewTarget :=
  { triggerId := lookupKey, title, lookupKey? := some lookupKey }

/-- Build a target with a distinct trigger id and manifest lookup key. -/
def InlinePreviewTarget.withLookupKey (triggerId title lookupKey : String) : InlinePreviewTarget :=
  { triggerId, title, lookupKey? := some lookupKey }

/-- The trigger attributes, shared by native HTML and typed preview bodies. -/
def InlinePreviewTarget.attrs (target : InlinePreviewTarget) : Array (String × String) :=
  let optional (name : String) (value? : Option String) := (value?.map ((name, ·))).toArray
  #[("class", "bp_inline_preview_ref"),
    ("data-bp-preview-id", target.triggerId),
    ("data-bp-preview-title", target.title)] ++
    optional "data-bp-preview-key" target.lookupKey? ++
    optional "data-bp-preview-header-label" target.headerLabel? ++
    optional "data-bp-preview-header-href" target.headerHref? ++
    optional "data-bp-preview-eyebrow" target.eyebrow? ++
    optional "data-bp-preview-status-symbol" (target.status?.map (·.1)) ++
    optional "data-bp-preview-status-class" (target.status?.map (·.2.1)) ++
    optional "data-bp-preview-status-title" (target.status?.map (·.2.2))

end Informal.HoverRender
