/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import VersoBlueprint.DependencyAnalysis.Core
import VersoBlueprint.Environment

/-!
Automatic dependency inference helpers bound to the active Blueprint
environment extension.
-/

namespace Informal

open Lean Realizations

namespace DependencyAnalysis

def infer (decl : Name) (info : ConstantInfo) : CoreM DeclarationReferences := do
  let env ← getEnv
  let state := Environment.informalExt.getState env
  let attachmentsFor (name : Name) : Array RealizationBase :=
    state.leanNameLabels.getD name.eraseMacroScopes #[]
  let expandHelpers := verso.blueprint.autoDeps.expandUntagged.get (← getOptions)
  return (← inferWithM (Core.checkSystem "Blueprint dependency inference")
    env attachmentsFor expandHelpers decl info).1

def inferDecl? (decl : Name) : CoreM DeclarationReferences := do
  let decl := decl.eraseMacroScopes
  match (← getEnv).find? decl with
  | some info => infer decl info
  | none => pure {}

def inferDeclUses (base : RealizationBase) (decls : Array Name) : CoreM (Array AuthoredUse) := do
  let env ← getEnv
  let state := Environment.informalExt.getState env
  let attachmentsFor (name : Name) : Array RealizationBase :=
    state.leanNameLabels.getD name.eraseMacroScopes #[]
  let expandHelpers := verso.blueprint.autoDeps.expandUntagged.get (← getOptions)
  let decls ← autoDepDecls decls
  let spec : SourceData.AutoDepSpec := { base, decls, expandHelpers }
  return (inferSpecWith env attachmentsFor spec).1

end DependencyAnalysis

end Informal
