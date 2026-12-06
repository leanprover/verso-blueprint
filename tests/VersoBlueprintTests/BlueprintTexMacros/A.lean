/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint
import VersoBlueprintTests.BlueprintTexMacros.Shared

open Verso.Genre Informal

tex_prelude r#"\def\chapterconflict{First}"#

#docs (Manual) chapterA "Chapter A" :=
:::::::
:::theorem "tex.macros.chapterA" (lean := "compiledChapterFormula") (leanDocstring := "compiledChapterFormula")
:::
:::::::
