/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.Macros

tex_prelude r#"\newcommand{\sharedmacro}{\mathsf{Shared}}"#

set_option doc.verso true in
/-- Each chapter displays the compiled formula $`\chapterconflict`. -/
theorem compiledChapterFormula : True := trivial
