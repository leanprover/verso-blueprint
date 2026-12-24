/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoBlueprint.DependencyAnalysis.Core
public import VersoBlueprint.Environment

public section

/-!
Automatic dependency inference helpers bound to the active Blueprint
environment extension.
-/

namespace Informal

open Lean

namespace DependencyAnalysis

def infer (decl : Name) (info : ConstantInfo) : CoreM DeclarationReferences := do
  let env ← getEnv
  let state := Environment.informalExt.getState env
  let expandHelpers := verso.blueprint.autoDeps.expandUntagged.get (← getOptions)
  inferWith env state.attachmentsForLeanDecl expandHelpers decl info

def inferDecl? (decl : Name) : CoreM DeclarationReferences := do
  let env := (← getEnv).setExporting false
  match env.find? decl with
  | some info => infer decl info
  | none => pure {}

end DependencyAnalysis

end Informal
