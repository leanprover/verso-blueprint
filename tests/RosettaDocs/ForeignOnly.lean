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

def foreignOnlyPart : Verso.Doc.Part Verso.Genre.Manual := foreignOnlyBlueprint.toPart

end RosettaDocs
