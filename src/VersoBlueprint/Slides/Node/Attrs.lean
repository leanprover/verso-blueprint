/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Verso.Doc.ArgParse
public import Verso.Doc.Elab
public import VersoBlueprint.Graft.Node

public section

namespace Informal.Slides

open Lean
open Verso Doc Elab ArgParse

private def blueprintNodeClassName (node : Informal.Graft.BlueprintNode) : String :=
  if node.compact then
    "bp_slide_node bp_slide_node_compact"
  else
    "bp_slide_node"

def blueprintNodeAttrs (node : Informal.Graft.BlueprintNode) :
    Array (String × String) :=
  Informal.Graft.appendClassAttr node.toAttrs (blueprintNodeClassName node)

def renderedBlueprintNodeAttrs (node : Informal.Graft.BlueprintNode) :
    Array (String × String) :=
  node.renderedAttrsWithClass (blueprintNodeClassName node)

/-- Options of the Slides-only `blueprint_side_by_side` layout. -/
structure SideBySideConfig where
  boxed : Bool := false
deriving Repr, BEq, Inhabited, ToJson, FromJson, Quote

def SideBySideConfig.attrs (cfg : SideBySideConfig) : Array (String × String) :=
  if cfg.boxed then
    #[("class", "bp_slide_side_by_side bp_slide_side_by_side_boxed")]
  else
    #[("class", "bp_slide_side_by_side")]

end Informal.Slides
