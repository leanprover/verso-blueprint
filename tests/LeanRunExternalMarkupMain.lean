/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint
import VersoBlueprint.SiteBuild
import VersoManual

open Verso.Genre Manual
open Informal

set_option verso.blueprint.project "externalMarkupFixture"

#docs (Manual) externalMarkdownLeanRunDoc "External Markdown Lean Run" :=
:::::::
```md "external.markdown.witness" (slot := statement)
# Markdown witness

For every $n$, **source** text can back a Blueprint node.

<span>raw HTML stays text</span>
```
:::::::

def externalMarkupSite : Informal.SiteBuild := fun capture _ => do
  let some output ← IO.getEnv "VBP_EXTERNAL_MARKUP_OUTPUT"
    | throw <| IO.userError "Missing VBP_EXTERNAL_MARKUP_OUTPUT environment variable"
  Informal.buildSite
    capture
    externalMarkdownLeanRunDoc.toPart
    ["--output", output]

#blueprint_build externalMarkupSite
