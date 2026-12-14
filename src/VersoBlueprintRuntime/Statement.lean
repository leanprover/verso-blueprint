/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintRuntime.BlockHeading
public import VersoBlueprintRuntime.DeclSnippet

public section
namespace Informal.Widget

/-- Navigation targets stay in the host, in the same order as these declarations. -/
structure StatementDecl where
  name : String
  badge : Option VersoBlueprint.DeclSnippet.DeclHeaderBadge
  canReveal : Bool

/-- The selected statement, independent of graph focus and document numbering. -/
structure StatementPanelData (Block : Type) where
  heading : BlockHeading
  label : String
  decls : Array StatementDecl := #[]
  blocks : Array Block := #[]
  canOpen : Bool := false
  warning : Option String := none

/-- A heading belongs to a particular occurrence. The same proof can be
adjacent to a statement on one page and detached on another. -/
structure DocumentHeading where
  label : String
  title : String
  proof : Bool := false
  folded : Bool := false
  decls : Array StatementDecl := #[]
  targetOffset : Nat := 0

/-- Each Blueprint block indexes its own heading. Other blocks retain their
original Manual data and all blocks keep their source positions. -/
structure DocumentPanelData (Part : Type) where
  page : Part
  headings : Array DocumentHeading := #[]

end Informal.Widget
