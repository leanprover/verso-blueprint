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

end Informal.Widget
