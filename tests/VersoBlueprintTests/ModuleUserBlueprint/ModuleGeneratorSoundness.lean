/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

-- Soundness boundary check: when a `module` imports `Formalization` and
-- `Chapter` via ordinary `public import` (without transitive `.olean.private`
-- / `.olean.server`), `Assessment.run` must NOT falsely mark body-hidden
-- theorems as proved.
public import VersoBlueprint.Realizations.Assessment
public import VersoBlueprintTests.ModuleUserBlueprint.Chapter
public import VersoBlueprintTests.ModuleUserBlueprint.Formalization

public meta section

open Lean Elab Term Informal Informal.Data
open Verso.VersoBlueprintTests.ModuleUserBlueprint.Formalization

/-- info: true -/
#guard_msgs in
#eval show TermElabM Bool from do
  let .ok snapshot ← Informal.Realizations.Assessment.run
    | return false
  let checkedByName (decl : Name) : Option ProvedStatus :=
    (snapshot.nativeChecks.find? (·.declaration.native == decl.toString)).map (·.status)
  let provedStatus? := checkedByName ``provedThm
  let coreStatus? := checkedByName ``Nat.add_assoc
  let sorryStatus? := checkedByName ``sorryThm
  return provedStatus?.any (fun s => s.isIncomplete && s.hasUnverifiedCoverage && !s.isProved) &&
    coreStatus?.any (fun s => s.isIncomplete && s.hasUnverifiedCoverage && !s.isProved) &&
    sorryStatus?.any (fun s => s.isIncomplete && !s.isProved)

end
