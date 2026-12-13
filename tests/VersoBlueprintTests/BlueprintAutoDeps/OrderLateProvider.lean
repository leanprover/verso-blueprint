/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintAutoDeps.OrderConsumerProvider

open Lean Verso Verso.Genre.Manual Informal

namespace Verso.VersoBlueprintTests.BlueprintAutoDeps.OrderLateProvider

open OrderConsumerProvider

-- Attach `P` and `base` via directives in a separate downstream module,
-- after `OrderConsumerProvider` was already compiled into its `.olean`.
@[blueprint "order.mod.manual_extra"]
theorem manualExtra : True := True.intro

set_option doc.verso true

#docs (Genre.Manual) orderLateDoc "Late Providers" :=
:::::::
:::definition "order.mod.p" (lean := "OrderConsumerProvider.P")
Late directive association for `P`.
:::

:::theorem "order.mod.base" (lean := "OrderConsumerProvider.base")
Late directive association for `base`.
:::
:::::::

end Verso.VersoBlueprintTests.BlueprintAutoDeps.OrderLateProvider
