/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintImportedContributions.Statement

@[blueprint "key_theorem"]
theorem manualAttachment : True := trivial

run_cmd discard <| Informal.Environment.contribute `key_theorem {
  uses := Informal.SourceData.usesFor ⟨`key_theorem, `blueprintFixtures, `verso, `proof⟩ .complete #[{ label := `proof_dep }] }
