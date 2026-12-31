/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

-- Single-root plugin facade for `VersoBlueprintSiteAssets`, owning all
-- embedded page/slide browser assets (`embeddedBlueprintAssets`,
-- `blueprintMathJs`) and compiled VIR page resources.

public import VersoBlueprint.Commands.GraphvizBundle
public import VersoBlueprint.Site.BrowserAssets
public import VersoBlueprint.Site.EmbeddedAssets
