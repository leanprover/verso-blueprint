/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Environment
public import VersoBlueprint.Graft.Node
public import VersoBlueprint.Informal.Block.Common

public section

namespace Informal.Graft

open Lean Verso Doc Elab

/--
One visible placement. An optional statement occurrence materializes attribute
contributions lazily during traversal; it is not a second, invisible source
block. The placement's id owns any emitted code destinations. Explicit folding
options override the selected facet's defaults, without changing that facet or
the node's number.
-/
structure Placement where
  config : BlueprintNodeConfig
  statement : Option BlockOccurrence := none
  /-- Active expansion path, set only on grafts within spliced statement blocks. -/
  expandingAncestors : Array (Data.Label × String) := #[]
  foldProofBlock : Option Bool := none
  foldCodeBlock : Option Bool := none
  relationPanelsOpenOnHover : Option Bool := none
deriving ToJson, FromJson, Quote

def Placement.showsCode (placement : Placement) : Bool :=
  !placement.config.compact && placement.config.toNode.facet == "statement"

def nodeHasBlueprintAttributeAttachments (node : Data.NodeInventory) : Bool :=
  node.hasAttributeAssociations

end Informal.Graft
