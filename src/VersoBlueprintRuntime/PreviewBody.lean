/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import Lean.Data.Json.FromToJson
public import VersoBlueprintRuntime.InlinePreview

/-! Typed prose bodies and resolved references shared by the native generator and the browser. -/

public section
namespace VersoBlueprint.PreviewBody

/-- The inline extension that carries a `ResolvedReference` in a typed body.
Authored references (`Informal.Inline.informal`) carry only their label. -/
def resolvedReferenceExtension : Lean.Name := `Informal.Inline.resolvedReference

/-- Blueprint inline math, `Informal.Math.Inline.bpMath`. -/
def mathExtension : Lean.Name := `Informal.Math.Inline.bpMath

deriving instance Lean.ToJson, Lean.FromJson for Informal.StatusKeyEntry

/-- Authored references carry a heading. Summary links use the selected entry's
own heading. In either case the header follows the reference destination. -/
structure ReferenceHeading where
  title : String
  /-- Only compound names that need Lean escaping differ from the display label. -/
  labelOverride? : Option String := none
  status : Informal.StatusKeyEntry
deriving Repr, DecidableEq, Inhabited, BEq, Lean.ToJson, Lean.FromJson

structure ReferencePreview where
  lookupKey : String
  heading : Option ReferenceHeading := none
deriving Repr, DecidableEq, Inhabited, BEq, Lean.ToJson, Lean.FromJson

/-- The selected preview is independent of the ordinary link. The children
already include the default text for an empty reference. -/
structure ResolvedReference where
  label : String
  href : Option String := none
  preview : Option ReferencePreview := none
deriving Repr, DecidableEq, Inhabited, BEq, Lean.ToJson, Lean.FromJson

/-- Produce markup only at the rendering boundary, for both native and Cast. -/
def ResolvedReference.triggerAttrs (reference : ResolvedReference) (extraClass := "") :
    Array (String × String) := Id.run do
  let some preview := reference.preview | return #[]
  let some heading := preview.heading
    | return Informal.HoverRender.inlinePreviewAttrs preview.lookupKey extraClass
  let target : Informal.HoverRender.InlinePreviewTarget := {
    lookupKey := preview.lookupKey, title := heading.title
    headerLabel? := some (heading.labelOverride?.getD reference.label), headerHref? := reference.href
    status? := some heading.status }
  return target.attrs extraClass

/-- All hosts read the same private extension. The build log can report a
failure, while a standalone excerpt can still show the authored children. -/
def ResolvedReference.decode (data : Lean.Json) : Except String ResolvedReference :=
  (Lean.fromJson? data).mapError fun error => s!"Malformed resolved reference ({error}): {data}"

/-- The same reference on a static page and in Cast. A destination keeps its
native link behavior. A selected preview without a destination gets a keyboard
action. With neither, leave the authored text out of the tab order. -/
def ResolvedReference.render {α : Type} {m : Type → Type} [Monad m]
    (reference : ResolvedReference)
    (element : String → Array (String × String) → Array α → m α)
    (children : Array α) (extraClass := "") : m α := do
  let title := ("title", reference.label)
  let body ← match reference.href with
    | some href =>
      element "a" (Informal.HoverRender.siteLinkAttrs href #[title]) children
    | none =>
      if reference.preview.isNone then element "span" #[title] children
      else element "button" #[("type", "button"), ("class", "bp_preview_only"), title] children
  if reference.preview.isNone then return body
  element "span" (reference.triggerAttrs extraClass) #[body]

/-- One store chunk: typed prose bodies keyed by preview key, sorted, unique and nonempty. -/
structure BodyChunk (Block : Type) where
  records : Array (String × Array Block) := #[]
deriving Repr, Inhabited, BEq

/-- The body stored under `recordKey`. -/
def BodyChunk.find? {Block : Type} (chunk : BodyChunk Block) (recordKey : String) :
    Option (Array Block) :=
  (chunk.records.find? (·.1 == recordKey)).map (·.2)

end VersoBlueprint.PreviewBody
