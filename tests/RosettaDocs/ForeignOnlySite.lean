/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import RosettaDocs.ForeignOnly
import VersoBlueprint.PreviewManifest

open Informal

def RosettaDocs.foreignOnlySite : Informal.SiteBuild := fun capture args =>
  Informal.PreviewManifest.blueprintMainWithPreviewData capture RosettaDocs.foreignOnlyPart args
    (config := { emitTeX := true })
