/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public meta import Lean

open Lean

/-- A persisted label must identify the exact declaration supplied by the author.
Erasing a macro scope could silently redirect it to an unrelated declaration. -/
public meta def Informal.checkAttributeTarget (attr : String) (decl : Name)
    (stx : Syntax) (kind : AttributeKind) : CoreM Unit := do
  unless kind == AttributeKind.global do
    throwError "invalid attribute '[{attr}]', must be global"
  if decl.hasMacroScopes then
    throwErrorAt stx "Cannot apply '[{attr}]' to a hidden macro-generated declaration. Pass an explicit declaration name to the macro."
  unless ((← getEnv).getModuleIdxFor? decl).isNone do
    throwError "invalid attribute '[{attr}]', declaration is in an imported module"
