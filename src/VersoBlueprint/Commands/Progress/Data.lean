/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoBlueprint.Progress

public section

/-!
Pure wire types for `{blueprint_count}` and `{blueprint_list}`.

Only author-selected filter and presentation options are serialized at
elaboration time; live rendering lives in `Commands.Progress.Render`.
-/

namespace Informal.Commands

open Lean

/-- Author-configured options for `{blueprint_count ...}[]`. Stores no counts. -/
structure BlueprintCountInlineData where
  filter : Informal.Progress.NodeFilter := {}
deriving Inhabited, Repr, BEq, FromJson, ToJson

/-- Author-configured options for `{blueprint_list ...}`. Stores no entries. -/
structure BlueprintListBlockData where
  filter : Informal.Progress.NodeFilter := {}
  title : Option String := none
  emptyText : Option String := none
deriving Inhabited, Repr, BEq, FromJson, ToJson

end Informal.Commands
