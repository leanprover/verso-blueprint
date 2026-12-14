/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoCast.Manual.Codec
public meta import VersoCast.Manual.Preview.Server

/-! Native Manual codecs and checked page access for non-module Blueprint clients. -/

namespace Informal.Widget

public abbrev ManualPage := Verso.Doc.Part Verso.Genre.Manual

/-- The active `#doc` context is available before its final declaration.
Local `#docs` terms and imported chapters do not enter that context. -/
public meta def inManual (env : Lean.Environment) : Bool :=
  (Verso.Doc.Concrete.docEnvironmentExt.getState env).ctx.genre.consumeMData.isConstOf
    ``Verso.Genre.Manual

end Informal.Widget
