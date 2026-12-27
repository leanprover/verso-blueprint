/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import IsabelleBlueprint.Document
import VersoBlueprint.Site

open Informal

def IsabelleBlueprint.site : Informal.SiteBuild := fun capture args =>
  Informal.buildSite capture IsabelleBlueprint.documentPart
    (["--with-html-single", "--with-html-multi", "--with-tex"] ++ args)
    (rosettaSourceDirs := #["tests"])
    (rosettaPackageSrcDirs := #[("VersoBlueprint", "tests")])
