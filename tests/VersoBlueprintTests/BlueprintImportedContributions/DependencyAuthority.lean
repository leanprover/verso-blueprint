/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint

open Informal.Data
open Informal.NodeAssembly

-- Validate all permutations and every contiguous registration batching.
#eval show IO Unit from do
  let a : Informal.SourceData.Registration := { uses := Informal.SourceData.usesFor ⟨`target, `blueprintFixtures, `lean, `proof⟩ .complete #[{ label := `dep, origin := .automatic }] }
  let b : Informal.SourceData.Registration := { uses := Informal.SourceData.usesFor ⟨`target, `blueprintFixtures, `lean, `proof⟩ .complete #[{ label := `dep, origin := .automatic, intent := .technical }] }
  let m : Informal.SourceData.Registration := { uses := Informal.SourceData.usesFor ⟨`target, `blueprintFixtures, `lean, `proof⟩ .complete #[{ label := `dep, intent := .auxiliary }] }
  for refs in #[#[a,b,m], #[a,m,b], #[b,a,m], #[b,m,a], #[m,a,b], #[m,b,a]] do
    for batches in #[#[refs], #[refs[:1].toArray, refs[1:].toArray],
        #[refs[:2].toArray, refs[2:].toArray], refs.map (#[·])] do
      let result := batches.foldlM (fun node batch => node.applyRegistrations `target batch) ({} : NodeInventory)
      match result with
      | .error _ => pure ()
      | .ok _ => throw <| IO.userError "A manual override hid conflicting automatic intents"
  for refs in #[#[a,m], #[m,a], #[a,a,m,m]] do
    let .ok node := ({} : NodeInventory).applyRegistrations `target refs
      | throw <| IO.userError "Compatible authority levels were rejected"
    unless node.usesOn `proof == #[{ label := `dep, intent := .auxiliary }] do
      throw <| IO.userError "Manual metadata lost precedence"
    let expected := refs.flatMap (·.uses)
    unless node.authoredUses == expected do
      throw <| IO.userError "Raw scoped validation evidence or its registration order changed"
    unless node.uses.toList == expected.toList.eraseDups do
      throw <| IO.userError "Visible selectors must retain each distinct use in first-seen order"

-- This is also reachable through ordinary author syntax, regardless of role order.
open Verso.Genre Informal

#docs (Manual) authorityStatement "Statement" :=
:::::::
:::theorem "authority_target"
Statement.
:::
:::::::

/-- error: Label authority_target declares conflicting proof dependency intents for 'dep' (automatic): existing 'regular', new 'technical' -/
#guard_msgs in
#docs (Manual) authorityAutomaticFirst "Automatic first" :=
:::::::
:::proof "authority_target"
{uses "dep" (origin := "automatic")}[Automatic regular].
{uses "dep" (origin := "automatic") (intent := "technical")}[Automatic technical].
{uses "dep" (intent := "auxiliary")}[Manual auxiliary].
:::
:::::::

/-- error: Label authority_target declares conflicting proof dependency intents for 'dep' (automatic): existing 'regular', new 'technical' -/
#guard_msgs in
#docs (Manual) authorityManualFirst "Manual first" :=
:::::::
:::proof "authority_target"
{uses "dep" (intent := "auxiliary")}[Manual auxiliary].
{uses "dep" (origin := "automatic")}[Automatic regular].
{uses "dep" (origin := "automatic") (intent := "technical")}[Automatic technical].
:::
:::::::
