/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import RosettaDocs.ForeignPanels
import VersoBlueprint.Site

open Informal

def RosettaDocs.foreignPanelsSite : Informal.SiteBuild := fun capture args =>
  Informal.buildSite capture RosettaDocs.foreignPanelsPart args
    (config := { emitTeX := true })
