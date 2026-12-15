/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

/-! Typed prose bodies of site previews, shared by the native generator and the
browser VIR runtime. `Init`-only, like the other `VersoBlueprintRuntime` types. -/

public section
namespace VersoBlueprint.PreviewBody

/-- The inline extension that carries a `ResolvedReference` in a typed body.
Authored references (`Informal.Inline.informal`) carry only their label. -/
def resolvedReferenceExtension : Lean.Name := `Informal.Inline.resolvedReference

/-- An authored reference resolved against the generated site. `trigger` holds the
preview trigger attributes native HTML emits for the selected preview, and is empty
when the target has none. The inline content already holds the title when the author
gave no text. -/
structure ResolvedReference where
  label : String
  href : Option String := none
  trigger : Array (String × String) := #[]
deriving Repr, DecidableEq, Inhabited, BEq

/-- One store chunk: typed prose bodies keyed by preview key, sorted and unique. -/
structure BodyChunk (Block : Type) where
  records : Array (String × Array Block) := #[]
deriving Repr, Inhabited, BEq

/-- The body stored under `recordKey`. -/
def BodyChunk.find? {Block : Type} (chunk : BodyChunk Block) (recordKey : String) :
    Option (Array Block) :=
  (chunk.records.find? (·.1 == recordKey)).map (·.2)

end VersoBlueprint.PreviewBody
