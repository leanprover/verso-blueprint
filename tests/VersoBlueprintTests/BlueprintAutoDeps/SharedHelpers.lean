/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintAutoDeps.Support

open Lean Informal Realizations
open Verso.VersoBlueprintTests.BlueprintAutoDeps.Support

namespace Verso.VersoBlueprintTests.BlueprintAutoDeps.SharedHelpers

set_option verso.blueprint.project "blueprintFixtures"

def provider : Nat := 3
def providerType := Nat
def typedHelper : providerType := provider
def throughTypedHelper : Nat := typedHelper
def sharedCarrier := provider
def leftArm := sharedCarrier
def rightArm := sharedCarrier

@[blueprint "shared.both" (autoDeps := true)] def both := leftArm + rightArm
@[blueprint "shared.left" (autoDeps := true)] def onlyLeft := leftArm
@[blueprint "shared.right" (autoDeps := true)] def onlyRight := rightArm
set_option verso.blueprint.autoDeps.expandUntagged false in
@[blueprint "shared.direct" (autoDeps := true)] def directOnly := sharedCarrier

-- Resolving a whole inventory and resolving its nodes independently must agree,
-- even when a later attribute changes which helper is the first labelled one.
private def checkInventory (expanded direct : Array Name) : CoreM Unit := do
  let .ok resolved ← Environment.resolveInventory.run | throwError "Could not resolve inventory"
  for key in labels #["shared.both", "shared.right", "shared.left", "shared.direct"] do
    let some whole := resolved.inventory.get? key | throwError "Missing {key} in inventory"
    let some single ← Environment.getNodeInventory? key | throwError "Missing standalone node {key}"
    let expected := if key == label "shared.direct" then direct else expanded
    unless whole.uses == single.uses && whole.uses.map (·.target.node) == expected do
      throwError "Expected {expected} at {key}, got {repr whole.uses} and {repr single.uses}"

run_cmd Lean.Elab.Command.liftCoreM <| checkInventory #[] #[]
attribute [blueprint "shared.late"] provider
run_cmd Lean.Elab.Command.liftCoreM <| checkInventory #[label "shared.late"] #[]
attribute [blueprint "shared.near"] sharedCarrier
run_cmd Lean.Elab.Command.liftCoreM <| checkInventory #[label "shared.near"] #[label "shared.near"]

inductive Ticket where
  | issue : Ticket
def userOfTicket (t : Ticket) : Ticket := t
def viaCore (x : Nat) := Nat.succ x
def useCore := viaCore
theorem noLinks : True := True.intro

private def base (node : Name) (origin : Name := `blueprintFixtures) : RealizationBase :=
  { node, origin, format := `lean }

private def expect (resolve : DependencyAnalysis.SpecResolver)
    (name : Name) (expand : Bool) (expected : Array RealizationBase) : CoreM Unit := do
  let result ← resolve #[{
    base := base `consumer
    decls := #[{ name, bodyRole := `implementation }]
    expandHelpers := expand }]
  let uses := SourceData.InferredUse.visible result.inferred
  let targets := uses.filterMap fun use =>
    match use.target with | .reachedBase b _ => some b | _ => none
  unless targets.size == uses.size && canonical targets == canonical expected do
    throwError "Unexpected dependencies at {name} (expand={expand}), got {repr uses}"

/- Force search order independently of the inventory map's iteration order. -/
run_cmd Lean.Elab.Command.liftCoreM do
  let pair := #[base `tag `One, base `tag `Two]
  let resolve ← DependencyAnalysis.makeResolver (← getEnv) fun name =>
    if name == ``Ticket.issue then #[base `constructor]
    else if name == ``provider then pair
    else #[]
  -- Two source names reach one declaration through different helpers.
  -- Each attachment keeps its origin even when the visible selectors coincide.
  let owners := #[``onlyLeft, ``onlyRight]
  let grouped ← resolve #[{
    base := base `consumer
    decls := owners.map fun name => { name, bodyRole := `implementation } }]
  let expected := owners.flatMap fun owner => pair.map fun target =>
    ({ source := (base `consumer).keyFor `implementation, owner, target,
       reached := ``provider } : SourceData.InferredUse)
  unless grouped.inferred == canonical expected &&
      (SourceData.InferredUse.visible grouped.inferred).size == 2 do
    throwError "Lost declaration attribution or duplicated a visible selector"
  -- The return type of an attached constructor must not create a reverse edge.
  let family ← DependencyAnalysis.makeResolver (← getEnv) fun name =>
    if name == ``Ticket then #[base `ticket]
    else if name == ``Ticket.issue then #[base `constructor]
    else #[]
  expect family ``Ticket false #[base `constructor]
  expect family ``Ticket.issue true #[]
  expect resolve ``Ticket.issue true #[]
  expect resolve ``userOfTicket true #[base `constructor]
  expect resolve ``directOnly false #[]
  expect resolve ``directOnly true pair
  expect resolve ``directOnly false #[]
  -- Both paths through a diamond must stay live on subsequent searches.
  expect resolve ``both true pair
  expect resolve ``onlyLeft true pair
  expect resolve ``onlyRight true pair
  expect resolve ``noLinks true #[]
  expect resolve ``noLinks true #[]
  -- A helper contributes both axes to its caller. The same declaration as
  -- a root must still separate the statement from the implementation.
  let typed ← DependencyAnalysis.makeResolver (← getEnv) fun name =>
    if name == ``providerType then #[base `signature]
    else if name == ``provider then #[base `value]
    else #[]
  expect typed ``throughTypedHelper true #[base `signature, base `value]
  let split ← typed #[{
    base := base `consumer
    decls := #[{ name := ``typedHelper, bodyRole := `implementation }] }]
  let hit (role target reached : Name) : SourceData.InferredUse :=
    { source := (base `consumer).keyFor role, owner := ``typedHelper, target := base target, reached }
  unless split.inferred == canonical #[hit `statement `signature ``providerType,
      hit `implementation `value ``provider] do
    throwError "Helper references leaked across root axes: {repr split.inferred}"
  let core ← DependencyAnalysis.makeResolver (← getEnv) fun name =>
    if name == ``Nat.succ then #[base `succ] else #[]
  expect core ``useCore true #[base `succ]
  expect core ``useCore false #[]

end Verso.VersoBlueprintTests.BlueprintAutoDeps.SharedHelpers
