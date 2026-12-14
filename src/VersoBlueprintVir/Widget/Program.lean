/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

meta import Vir.Attributes
public import VersoBlueprintVir.Widget.GraphPanel
public import Vir.React

/-! The Infoview uses a separate VIR program from the generated website. -/

public section
namespace VersoBlueprint.Vir.Widget

open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js

@[vir_export]
def createShell (_ : @& Js.Any) : RuntimeM Js.Object := do
  let panel ← createGraphPanel
  js%{ "graphPanel" := panel }

end VersoBlueprint.Vir.Widget
