/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint
import VersoManual
import VersoBlueprintTests.BlueprintExternalDocstring.Owner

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

:::theorem "inline"
```md "inline" (slot := original)
The statement in the original.
```
:::

:::proof "inline"
```tex "inline" (slot := proof) (display := summary)
The proof in the original.
```
:::

:::theorem "adopted" (lean := "ExternalDocstringFixture.selected") (leanDocstring := "ExternalDocstringFixture.selected")
```md "adopted" (slot := statement) (display := source)
Visible attachment beside the docstring.
```
:::

:::theorem "wrongPart"
```md "wrongPart" (slot := proof)
This proof cannot supply a statement.
```
:::

:::theorem "otherLabel"
```md "standalone" (slot := original)
This belongs to a different node.
```
:::

:::theorem "empty"
```md "empty" (slot := original)

```
:::

:::theorem "mixed"
The authored statement cites {uses "standalone"}[a standalone original].

```md "mixed" (slot := statement)
The attached statement.
```
:::

:::proof "mixed"
```md "mixed" (slot := original)
This supplies the proof by its enclosing directive.
```
:::

:::theorem "noProof"
A plain statement.
:::

:::proof "noProof"
```tex "noProof" (slot := statement)
This statement cannot supply a proof.
```
:::
:::::::

def main (args : List String) : IO UInt32 :=
  Informal.PreviewManifest.blueprintMainWithPreviewData
    externalMarkdownLeanRunDoc.toPart
    args
    (extensionImpls := by exact extension_impls%)
