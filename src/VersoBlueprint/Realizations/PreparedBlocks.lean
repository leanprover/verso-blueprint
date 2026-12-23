/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoManual
public import VersoBlueprint.Util.SHA256
public import VersoBlueprint.Validation.BindingEncoding

public section

namespace Informal.Realizations.Capture

open Lean

/-- A displayable statement body and its traversal identity, computed once. -/
structure PreparedBlocks where
  blocks : Array (Verso.Doc.Block Verso.Genre.Manual)
  digest : String
deriving Inhabited, ToJson, FromJson

def PreparedBlocks.ofBlocks (blocks : Array (Verso.Doc.Block Verso.Genre.Manual)) : PreparedBlocks :=
  { blocks, digest := SHA256.text (toJson blocks).compress }

/-- Lossless internal index key for the exact compiled source selection. -/
def docstringBlockKey (key : DocumentKey) : String :=
  (Validation.BindingEncoding.documentKey key).compress

/-- Selection keys and separately stored bodies in deterministic capture order. -/
structure RenderDocstrings where
  selections : Array (String × Nat) := #[]
  bodies : Array PreparedBlocks := #[]
deriving Inhabited, ToJson, FromJson

def RenderDocstrings.ofSelections (entries : Array (String × PreparedBlocks)) : RenderDocstrings := Id.run do
  let mut result : RenderDocstrings := {}
  let mut byDigest : Std.HashMap String (Array Nat) := {}
  for (key, prepared) in entries do
    let candidates := byDigest[prepared.digest]?.getD #[]
    -- Only share genuinely equal bodies, even if a replay supplies a repeated digest.
    let index := candidates.find? fun i =>
      result.bodies[i]?.any (·.blocks == prepared.blocks)
    if let some index := index then
      result := { result with selections := result.selections.push (key, index) }
    else
      let index := result.bodies.size
      result := { selections := result.selections.push (key, index), bodies := result.bodies.push prepared }
      byDigest := byDigest.insert prepared.digest (candidates.push index)
  return result

def RenderDocstrings.lookup? (store : RenderDocstrings) (key : String) : Option PreparedBlocks := do
  let (_, index) ← store.selections.find? (·.1 == key)
  store.bodies[index]?

end Informal.Realizations.Capture
