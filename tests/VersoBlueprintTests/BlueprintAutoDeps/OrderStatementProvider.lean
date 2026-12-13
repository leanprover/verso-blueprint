/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintAutoDeps.OrderConsumerProvider

open Lean Verso Verso.Genre.Manual Informal

namespace Verso.VersoBlueprintTests.BlueprintAutoDeps.OrderStatementProvider

open OrderConsumerProvider

set_option doc.verso true

#docs (Genre.Manual) orderStatementDoc "Statement provider" :=
:::::::
:::definition "order.mod.p" (lean := "OrderConsumerProvider.P")
Late directive association for `P`.
:::
:::::::

end Verso.VersoBlueprintTests.BlueprintAutoDeps.OrderStatementProvider
