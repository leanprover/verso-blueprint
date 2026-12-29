/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

-- Root module for the `VersoBlueprintCliSupport` plugin library, shared by
-- `VersoBlueprintSite` and `vbp` (`VersoBlueprintLakeWorkspace`) without
-- coupling authoring modules, Infoview widgets, or user chapters to CLI or
-- output-transaction edits.

public import VersoBlueprint.OutputTransaction
public import VersoBlueprint.PreviewManifest.Cli
public import VersoBlueprint.Rosetta.PackageTarget
public import VersoBlueprint.Informal.ExternalMarkupRender.Config
