/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import Lean

/-! Test-only dependency policy for the pinned Lean toolchain. This queries the
checked environment directly; printed output is never an acceptance input. -/

namespace VersoBlueprintTests.Verification.AxiomPolicy
open Lean Elab Command

/-- Reviewed standard axioms. Domain assumptions and `sorryAx` are forbidden. -/
private def allowed : Array Name := #[``propext, ``Classical.choice, ``Quot.sound]

private def auditDeclarations (declarations : Array ConstantInfo) : CommandElabM Unit := do
  let mut theoremCount : Nat := 0
  let mut definitionCount : Nat := 0
  let mut otherCount : Nat := 0
  for info in declarations do
    match info with
    | .thmInfo _ => theoremCount := theoremCount + 1
    | .defnInfo _ | .inductInfo _ => definitionCount := definitionCount + 1
    | _ => otherCount := otherCount + 1
  -- Validate every target before reporting a successful inventory.
  let dependencies ← declarations.mapM fun info => do
    let target := info.name
    let axioms ← collectAxioms target
    let unexpected := axioms.filter fun dependency => !allowed.contains dependency
    unless unexpected.isEmpty do
      throwError "Axiom audit: '{target}' uses forbidden axioms {unexpected.toList}"
    pure (target, axioms)
  for (target, axioms) in dependencies do
    logInfo m!"'{target}' depends on axioms: {axioms.toList}"
  logInfo m!"Axiom policy passed for {declarations.size} declarations ({theoremCount} theorems, {definitionCount} definitions/structures, {otherCount} other declarations)"

/-- Check an explicit inventory, used to exercise the policy on individual test constants. -/
def audit (targets : Array Name) (expectedCount : Nat) : CommandElabM Unit := do
  if targets.isEmpty then
    throwError "Axiom audit: empty target inventory"
  if targets.size != expectedCount then
    throwError "Axiom audit: expected {expectedCount} targets, got {targets.size}"
  let checked := (← getEnv).checked.get
  let mut seen : NameSet := {}
  let mut declarations := #[]
  for target in targets do
    if seen.contains target then
      throwError "Axiom audit: duplicate target '{target}'"
    seen := seen.insert target
    let some info := checked.find? target
      | throwError "Axiom audit: unknown checked declaration '{target}'"
    declarations := declarations.push info
  auditDeclarations declarations

/-- Check every non-private constant declared by each listed imported module.
Use Lean's recorded module inventory and verify every selected name and its owner in
the kernel-checked environment. Imported theorem dependencies include their private
dependencies through Lean's axiom collector. -/
def auditModules (modules : Array Name) : CommandElabM Unit := do
  if modules.isEmpty then
    throwError "Axiom audit: empty module inventory"
  let env ← getEnv
  let checked := env.checked.get
  let mut seen : NameSet := {}
  let mut declarations := #[]
  for moduleName in modules do
    if seen.contains moduleName then
      throwError "Axiom audit: duplicate module '{moduleName}'"
    seen := seen.insert moduleName
    let some moduleIdx := env.getModuleIdx? moduleName
      | throwError "Axiom audit: unknown or unimported module '{moduleName}'"
    let some moduleData := checked.header.moduleData[moduleIdx]?
      | throwError "Axiom audit: missing checked module data for '{moduleName}'"
    let names := moduleData.constNames.filter (!isPrivateName ·)
    if names.isEmpty then
      throwError "Axiom audit: module '{moduleName}' has no non-private checked declarations"
    for target in names do
      let some info := checked.find? target
        | throwError "Axiom audit: unknown checked declaration '{target}' in module '{moduleName}'"
      unless checked.getModuleIdxFor? target == some moduleIdx do
        throwError "Axiom audit: checked declaration '{target}' has a different owner than '{moduleName}'"
      declarations := declarations.push info
  auditDeclarations (declarations.qsort fun left right => Name.lt left.name right.name)

end VersoBlueprintTests.Verification.AxiomPolicy
