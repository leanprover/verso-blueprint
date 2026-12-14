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

/-- Statement and document previews share one lazily loaded Cast program. -/
public def VersoBlueprintVir.previewResources : Vir.Resources.ResourceSet :=
  include_vir_assets (modules := #[VersoBlueprintVir.Widget.Preview])
