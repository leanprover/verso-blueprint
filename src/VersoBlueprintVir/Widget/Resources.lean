/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import Vir.Resources.Assets
public import Vir.Resources.Site

/-- The Blueprint Infoview widget VIR program and its exact matching runtime. -/
public def VersoBlueprintVir.widgetResources : Vir.Resources.ResourceSet :=
  include_vir_assets (modules := #[VersoBlueprintVir.Widget.Program])

/-- Fetch Cast only when a marked declaration has a statement to show. -/
public def VersoBlueprintVir.statementResources : Vir.Resources.ResourceSet :=
  include_vir_assets (modules := #[VersoBlueprintVir.Widget.Statement])
