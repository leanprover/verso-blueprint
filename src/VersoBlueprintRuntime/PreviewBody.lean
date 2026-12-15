/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import Lean.Data.Json.FromToJson

/-! Typed prose bodies of site previews, shared by the native generator and the
browser VIR runtime, with the JSON codec both use for resolved references. -/

public section
namespace VersoBlueprint.PreviewBody

/-- The inline extension that carries a `ResolvedReference` in a typed body.
Authored references (`Informal.Inline.informal`) carry only their label. -/
def resolvedReferenceExtension : Lean.Name := `Informal.Inline.resolvedReference

/-- Blueprint inline math, `Informal.Math.Inline.bpMath`. -/
def mathExtension : Lean.Name := `Informal.Math.Inline.bpMath

/-- The only extensions a typed body may contain. The browser's Cast renderers render
each as native HTML does. The generator lowers authored references, citations and
resolved Verso section references first, and keeps any body with another extension,
inline or block, on its rendered fragment. -/
def typedInlineExtensions : Array Lean.Name := #[resolvedReferenceExtension, mathExtension]

/-- An authored reference resolved against the generated site. `trigger` holds the
preview trigger attributes native HTML emits for the selected preview, and is empty
when the target has none. The inline content already holds the title when the author
gave no text. -/
structure ResolvedReference where
  label : String
  href : Option String := none
  trigger : Array (String × String) := #[]
deriving Repr, DecidableEq, Inhabited, BEq, Lean.ToJson, Lean.FromJson

/-- One store chunk: typed prose bodies keyed by preview key, sorted, unique and nonempty. -/
structure BodyChunk (Block : Type) where
  records : Array (String × Array Block) := #[]
deriving Repr, Inhabited, BEq

/-- The body stored under `recordKey`. -/
def BodyChunk.find? {Block : Type} (chunk : BodyChunk Block) (recordKey : String) :
    Option (Array Block) :=
  (chunk.records.find? (·.1 == recordKey)).map (·.2)

end VersoBlueprint.PreviewBody
