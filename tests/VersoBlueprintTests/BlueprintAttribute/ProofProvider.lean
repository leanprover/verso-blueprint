/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprintTests.BlueprintAttribute.Provider

open Verso Informal

namespace Verso.VersoBlueprintTests.BlueprintAttribute.ProofProvider

/-- A statement with proof dependencies but no informal proof body. -/
@[blueprint "imported.proof.metadata" (proofUses := ["attr.exported.definition"])]
theorem metadataOnly : True := trivial

/-- An attribute-backed theorem whose proof contains a cyclic self-graft. -/
@[blueprint "imported.proof.cycle"]
theorem cyclicProofTarget : True := trivial

-- The proof is contributed by a different module from the tagged declaration.
-- Consumers import this module without including this document as content.
set_option verso.blueprint.foldProofBlocks true in
#docs (Genre.Manual) proofDocument "Provider proof" :=
:::::::
:::proof "attr.exported.theorem"
The *imported informal argument* uses
{uses "attr.exported.definition"}[the auxiliary definition].
:::
:::::::

-- Ordinary non-attribute informal nodes still require traversing their document.
#docs (Genre.Manual) ordinaryDocument "Ordinary provider" :=
:::::::
:::theorem "ordinary.nonattr.theorem"
Ordinary statement without an attribute attachment.
:::

:::proof "ordinary.nonattr.theorem"
Ordinary proof that must not be materialized without document inclusion.
:::
:::::::

#docs (Genre.Manual) cyclicProofDocument "Cyclic provider proof" :=
:::::::
:::proof "imported.proof.cycle"
Before cycle.

{blueprint_node "imported.proof.cycle" (facet := "proof")}
:::
:::::::

end Verso.VersoBlueprintTests.BlueprintAttribute.ProofProvider
