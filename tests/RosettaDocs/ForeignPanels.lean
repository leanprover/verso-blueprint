/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint
import VersoRosetta

namespace RosettaDocs
open Verso Verso.Genre.Manual
open Informal
open VersoRosetta

set_option doc.verso true
set_option verso.blueprint.project "RosettaDocs"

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

def foreignPanelsPart : Verso.Doc.Part Verso.Genre.Manual := foreignPanelsBlueprint.toPart

end RosettaDocs
