/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintRuntime.DeclSnippet

public section

namespace Informal.RelatedPanel

/-- The visible marks of a relation, after combining multiple dependencies on one block. -/
inductive Badge where
  | statement
  | proof
  | automatic
  | auxiliary
  | technical
deriving BEq, Repr, Inhabited

/-- One entry in a page's relation table. A chip supplies the current position
when applicable. No selection is stored in the table. -/
structure Row where
  title : String
  label : String
  href : Option String
  previewKey : Option String
  badges : Array Badge
  status : Option StatusKeyEntry
deriving BEq, Repr, Inhabited

end Informal.RelatedPanel
