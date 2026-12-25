/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import RosettaDocs.Blueprint
import VersoBlueprint.PreviewManifest

open Informal

def RosettaDocs.site : Informal.SiteBuild := fun capture args =>
  Informal.PreviewManifest.blueprintMainWithPreviewData capture RosettaDocs.blueprintPart args
    (config := { emitTeX := true })

def RosettaDocs.graftedSite : Informal.SiteBuild := fun capture args =>
  Informal.PreviewManifest.blueprintMainWithPreviewData capture RosettaDocs.graftedBlueprintPart args
    (config := { emitTeX := true })
