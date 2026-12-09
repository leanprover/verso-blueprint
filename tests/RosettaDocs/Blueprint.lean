/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import RosettaDocs.Plain
import VersoBlueprint

namespace RosettaDocs
open Verso Verso.Doc Verso.Doc.Elab Verso.Genre.Manual
open Informal
open VersoRosetta

/-- Include the same compiled chapter inside a Blueprint node, exercising
extension children and the captured Blueprint model without copying requests. -/
@[directive]
def sharedLspExample : DirectiveExpanderOf Unit
  | (), _ => ``(Doc.Block.concat plain.toPart.content)

set_option doc.verso true
set_option verso.blueprint.project "RosettaDocs"

#docs (Genre.Manual) blueprint "Rosetta analysis inside Blueprint" :=
:::::::
:::definition "lsp.background"
The background specification.
:::

::::definition "lsp.shared" (uses := "lsp.background")
These foreign-language examples retain their analysis inside a Blueprint node.

:::sharedLspExample
:::
::::

:::proof "lsp.shared"
Foreign-language lookup does not alter Blueprint proof progress.
:::
:::::::

def blueprintDocument : Informal.BlueprintDocument := .capture blueprint.toPart

/-- The same Blueprint document with a grafted copy of {lit}`"lsp.shared"` on the same page. -/
def graftedBlueprintDocument : Informal.BlueprintDocument :=
  let graft : Doc.Block Verso.Genre.Manual :=
    .other (Informal.Graft.Block.blueprintGraftNode { config := { label := "lsp.shared" } }) #[]
  { blueprintDocument with
    text := { blueprintDocument.text with content := blueprintDocument.text.content.push graft } }

#docs (Genre.Manual) foreignPanelsBlueprint "Rosetta-analyzed Blueprint foreign code panels" :=
:::::::
:::definition "lsp.foreign.panel"
Blueprint node with Rosetta-analyzed Rust ({lspRef "panel-rust-ref" (context := "rust-values")}[`step`])
and Rocq ({lspRef "panel-rocq-ref" (context := "rocq-names")}[`step`]) realization panels.
:::

```rust "lsp.foreign.panel" (context := "rust-values") (key := "rust-panel")
pub fn step(n: u64) -> u64 { n + 1 }
```

```rocq "lsp.foreign.panel" (role := "statement") (context := "rocq-names") (key := "rocq-panel")
Definition step (n : nat) : nat := S n.
```

```foreign "lsp.foreign.panel" (language := "c++") (display := "C++") (context := "cpp-values") (key := "cpp-panel")
int step(int n) { return n + 1; }
```
:::::::

def foreignPanelsDocument : Informal.BlueprintDocument := .capture foreignPanelsBlueprint.toPart

#docs (Genre.Manual) foreignOnlyBlueprint "Relocatable Blueprint foreign code panels" :=
:::::::
:::definition "lsp.foreign.relocatable"
Blueprint node with relocatable Rosetta-tagged foreign code panels and no
standalone inline references.
:::

```rust "lsp.foreign.relocatable" (context := "rust-values") (key := "reloc-rust")
pub fn step(n: u64) -> u64 { n + 1 }
```

```rocq "lsp.foreign.relocatable" (role := "statement") (context := "rocq-names") (key := "reloc-rocq")
Definition step (n : nat) : nat := S n.
```

```foreign "lsp.foreign.relocatable" (language := "c++") (display := "C++") (context := "cpp-values") (key := "reloc-cpp")
int step(int n) { return n + 1; }
```

```isabelle "lsp.foreign.relocatable" (role := "statement") (context := "isabelle-theories") (key := "reloc-isabelle")
definition step :: "nat ⇒ nat" where "step n = Suc n"
```
:::::::

def foreignOnlyDocument : Informal.BlueprintDocument := .capture foreignOnlyBlueprint.toPart

end RosettaDocs
