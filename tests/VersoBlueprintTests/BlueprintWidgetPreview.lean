/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint

open Verso.Genre Informal

tex_prelude "\\newcommand{\\RR}{\\mathbb{R}}"

@[blueprint "widget.preview.base"]
theorem previewWidgetBase : True := trivial

#doc (Manual) "Blueprint Live Preview Fixture" =>

Introductory paragraph with inline math $`x \in \RR` and a display equation:

$$`\sum_{k=1}^{n} k = \frac{n(n+1)}{2}`

:::theorem "widget.preview.main" (uses := "widget.preview.base")
Every element $`x \in \RR` satisfies the live Cast preview property using {uses "widget.preview.base"}`base result`.
:::

:::proof "widget.preview.main"
Immediate from the base formalization.
:::

# Secondary Section

This section verifies double-click navigation from the Cast preview back to the Lean editor.

{blueprint_summary}

{blueprint_graph}
