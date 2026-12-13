/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint

open Lean Verso Verso.Genre.Manual Informal

namespace Verso.VersoBlueprintTests.BlueprintAutoDeps.OrderConsumerProvider

def P : Prop := True
theorem rootLemma : P := True.intro
theorem base : P := rootLemma
theorem indirectHelper : P := base
theorem consumer : P := base
theorem indirectConsumer : P := indirectHelper

-- Only `root` is associated when this provider module elaborates.
-- `P` and `base` are attached later by `OrderLateProvider`.
@[blueprint "order.mod.root"]
theorem rootOwner : P := rootLemma

@[blueprint "order.mod.attr_consumer" (autoDeps := true)]
theorem attrConsumer : P := base

@[blueprint "order.mod.indirect_expand" (autoDeps := true)]
theorem indirectExpandConsumer : P := indirectHelper

set_option verso.blueprint.autoDeps.expandUntagged false in
@[blueprint "order.mod.indirect_direct_only" (autoDeps := true)]
theorem indirectDirectOnlyConsumer : P := indirectHelper

@[blueprint "order.mod.opt_out" (autoDeps := false)]
theorem optOutConsumer : P := base

@[blueprint "order.mod.excluded" (autoDeps := true)
  (uses := [-"order.mod.p"]) (proofUses := [-"order.mod.base"])]
theorem excludedConsumer : P := base

-- Negative declaration exclusions before `P` or `base` has any Blueprint attachment.
@[blueprint "order.mod.excluded_decl_stmt" (autoDeps := true)
  (uses := [-P])]
theorem excludedDeclStmtConsumer : P := base

@[blueprint "order.mod.excluded_decl_proof" (autoDeps := true)
  (proofUses := [-base])]
theorem excludedDeclProofConsumer : P := base

@[blueprint "order.mod.excluded_decl_both" (autoDeps := true)
  (uses := [-P]) (proofUses := [-base])]
theorem excludedDeclBothConsumer : P := base

-- Mixed explicit label + negative declaration before `P`/`base` are attached in
-- `OrderLateProvider`, plus site-scoped preservation across separate sites.
@[blueprint "order.mod.mixed_stmt" (autoDeps := true)
  (uses := ["order.mod.p", -P])]
theorem mixedStmtConsumer : P := base

@[blueprint "order.mod.mixed_proof" (autoDeps := true)
  (proofUses := ["order.mod.base", -base])]
theorem mixedProofConsumer : P := base

@[blueprint "order.mod.mixed_disabled_proof" (autoDeps := false)
  (proofUses := ["order.mod.base", -base])]
theorem mixedDisabledProofConsumer : P := base

@[blueprint "order.mod.site_scoped_cross" (autoDeps := true)
  (proofUses := ["order.mod.base", -base])]
theorem siteScopedCrossConsumer : P := base

@[blueprint "order.mod.manual_and_auto" (autoDeps := true)
  (uses := ["order.mod.p"]) (proofUses := ["order.mod.manual_extra"])]
theorem manualAndAutoConsumer : P := base

set_option doc.verso true

#docs (Genre.Manual) orderConsumerDoc "Early Consumers" :=
:::::::
:::theorem "order.mod.directive_consumer" (lean := "consumer") (autoDeps := true)
A directive consumer authored before its dependencies acquire Blueprint associations.
:::

:::theorem "order.mod.inline_consumer"
An inline Lean consumer authored before its dependencies acquire Blueprint associations.
:::

```lean "order.mod.inline_consumer" (autoDeps := true)
theorem inlineOrderConsumer : P := base
```

:::theorem "order.mod.site_scoped_cross"
Statement shell for the cross-module site-scoping fixture.
:::

:::proof "order.mod.site_scoped_cross" (uses := "order.mod.base")
Explicit proof use from a second site must survive the attribute site's `-base` exclusion.
:::
:::::::

end Verso.VersoBlueprintTests.BlueprintAutoDeps.OrderConsumerProvider

-- Must not leak into downstream modules.
set_option verso.blueprint.autoDeps.expandUntagged false
