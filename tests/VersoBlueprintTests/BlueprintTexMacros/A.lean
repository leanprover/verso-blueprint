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

set_option doc.verso false in
/--
![Swatch](data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgSFsFAAF6ARHEUiK3AAAAAElFTkSuQmCC)

![](http://example.invalid/blank.png)

![CDN swatch](//assets.example.invalid/swatch.png)

![Query swatch](swatch.png?v=2)

![Fragment swatch](swatch.png#fig)

![Local swatch](swatch.png)
-/
def compiledMarkdownSwatch : Nat := 0

set_option doc.verso true in
/-- ![Verso swatch](https://example.invalid/verso.png) -/
def compiledVersoSwatch : Nat := 0
