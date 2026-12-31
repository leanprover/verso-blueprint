/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean.Meta.InferType
public import Lean.Meta.WHNF
public import Lean.OriginalConstKind
public import VersoBlueprint.Validation

public section

/-!
Intrinsic Lean declaration classification and native role projection.

Kept separate from `Validation.Lean` so core authoring modules
(`DependencyAnalysis.Core`, `Environment`, `SourcePayload`) can classify
declarations without pulling in `ProvedStatus`, `SorryAnalysis`, or
`Validation.Semantic`.
-/

namespace Informal.Data

open Lean

/-- Recover a declaration's original `ConstantKind` across exported module
imports, where body-hidden theorems, definitions, and opaques appear as
`.axiomInfo`. Non-axiom constants keep `ConstantKind.ofConstantInfo info`;
exported `.axiomInfo` consults `Lean.getOriginalConstKind? env info.name`. -/
def ConstantInfo.originalKind (env : Environment) (info : ConstantInfo) : Option ConstantKind :=
  if info.isAxiom then
    Lean.getOriginalConstKind? env info.name
  else
    some (ConstantKind.ofConstantInfo info)

end Informal.Data

namespace Informal.Validation.NativeLean

open Lean

/-- Intrinsic content and the policy used to check the declaration's statement. -/
inductive DeclarationClassification where
  | proofValued
  | axiomStatement
  | statementDefinition
  | implementation
  deriving BEq

def DeclarationClassification.statementKind : DeclarationClassification → Data.NodeKind
  | .proofValued | .axiomStatement => .theorem
  | .statementDefinition | .implementation => .definition

def DeclarationClassification.roles : DeclarationClassification → Array NativeRole
  | .proofValued => #[.statement, .proof]
  | .axiomStatement | .statementDefinition => #[.statement]
  | .implementation => #[.statement, .implementation]

def classifyDeclarationKind (originalKind : Option ConstantKind) (proofValued propositionValued : Bool) :
    Option DeclarationClassification := do
  let kind ← originalKind
  if kind == .axiom then
    return if proofValued || propositionValued then .axiomStatement else .statementDefinition
  if proofValued then return .proofValued
  if propositionValued then return .statementDefinition
  return .implementation

def declarationClassification (info : ConstantInfo) : CoreM (Option DeclarationClassification) := do
  -- Module imports can expose theorems, definitions, and opaques as axioms.
  let env ← getEnv
  let originalKind := Data.ConstantInfo.originalKind env info
  if originalKind.isNone then return none
  Meta.MetaM.run' do
    let proofValued ← Meta.isProp info.type
    let type ← Meta.whnf info.type
    return classifyDeclarationKind originalKind proofValued (type matches .sort .zero)

/-- The source projection and capture classify the same checked declaration. -/
def declarationRoles (info : ConstantInfo) : CoreM (Array NativeRole) := do
  return ((← declarationClassification info).map (·.roles)).getD #[]

end Informal.Validation.NativeLean
