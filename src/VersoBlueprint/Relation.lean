/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.PreviewCache

public section

namespace Informal.Relation

open Lean

/-- Group declaration shared by the site catalog and the graph. Membership
comes from the parent links of the included nodes in each projection. -/
structure GroupMetadata where
  label : Name
  title : String
  declared : Bool := false
deriving Inhabited, Repr, DecidableEq, ToJson, FromJson

/-- Metadata for one dependency facet. The related entry owns the endpoint;
keeping these fields together prevents statement/proof metadata from leaking. -/
structure Dependency where
  facet : PreviewCache.Facet
  origin : Data.UseOrigin := .manual
  intent : Data.UseIntent := .regular
deriving Inhabited, Repr, BEq, ToJson, FromJson

def Dependency.ofUseRef (useRef : Data.UseRef) (facet : PreviewCache.Facet) : Dependency :=
  { facet
    origin := useRef.origin, intent := useRef.intent }

def addUse (dependencies : Array Dependency) (useRef : Data.UseRef) (facet : PreviewCache.Facet) :
    Array Dependency :=
  let dependency := Dependency.ofUseRef useRef facet
  if dependencies.contains dependency then dependencies else dependencies.push dependency

/-- Join the two visible axes of one source by authored target. The first
occurrence fixes the position, with statement dependencies before proof-only
ones. Keep each facet's metadata until the caller selects badges or axes.
This projection needs neither graph nodes nor rendered destinations. -/
def byTarget (statementUses proofUses : Array Data.UseRef) :
    Array (Data.Label × Array Dependency) := Id.run do
  let mut positions : Std.HashMap Name Nat := {}
  let mut rows : Array (Data.Label × Array Dependency) := #[]
  for (facet, uses) in #[(PreviewCache.Facet.statement, statementUses), (.proof, proofUses)] do
    for ref in uses do
      if let some i := positions.get? ref.label then
        rows := rows.modify i fun (label, deps) => (label, addUse deps ref facet)
      else
        positions := positions.insert ref.label rows.size
        rows := rows.push (ref.label, #[Dependency.ofUseRef ref facet])
  return rows

end Informal.Relation
