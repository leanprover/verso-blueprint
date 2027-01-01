/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import Lean.Data.Json.FromToJson

/-! Typed prose bodies and resolved references shared by the native generator and the browser. -/

public section
namespace VersoBlueprint.PreviewBody

/-- The inline extension that carries a `ResolvedReference` in a typed body.
Authored references (`Informal.Inline.informal`) carry only their label. -/
def resolvedReferenceExtension : Lean.Name := `Informal.Inline.resolvedReference

/-- Blueprint inline math, `Informal.Math.Inline.bpMath`. -/
def mathExtension : Lean.Name := `Informal.Math.Inline.bpMath

/-- An authored reference resolved against the generated site. `trigger` holds the
preview trigger attributes native HTML emits for the selected preview, and is empty
when the target has none. The inline content already includes the default text
for an empty reference in prose or a declaration docstring. -/
structure ResolvedReference where
  label : String
  href : Option String := none
  trigger : Array (String × String) := #[]
deriving Repr, DecidableEq, Inhabited, BEq, Lean.ToJson, Lean.FromJson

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
    (children : Array α) : m α := do
  let title := ("title", reference.label)
  let body ← match reference.href with
    | some href =>
      -- A fragment from a single-page site belongs to that site, even in a deck.
      let attrs := #[("href", href), title]
      let attrs := if href.startsWith "#" then attrs.push ("data-bp-site-fragment", "") else attrs
      element "a" attrs children
    | none =>
      if reference.trigger.isEmpty then element "span" #[title] children
      else element "button" #[("type", "button"), ("class", "bp_preview_only"), title] children
  if reference.trigger.isEmpty then return body
  element "span" reference.trigger #[body]

/-- One store chunk: typed prose bodies keyed by preview key, sorted, unique and nonempty. -/
structure BodyChunk (Block : Type) where
  records : Array (String × Array Block) := #[]
deriving Repr, Inhabited, BEq

/-- The body stored under `recordKey`. -/
def BodyChunk.find? {Block : Type} (chunk : BodyChunk Block) (recordKey : String) :
    Option (Array Block) :=
  (chunk.records.find? (·.1 == recordKey)).map (·.2)

end VersoBlueprint.PreviewBody
