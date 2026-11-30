/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import Lean.DocString.Extension
import Lean.OriginalConstKind

/-!
Default-on migration warnings for Blueprint constructs that change behavior or
are rejected in the v4.37 realization model.

Set `set_option verso.blueprint.warnRealizationMigration false` to silence these
warnings when migrating incrementally or building under `-DwarningAsError=true`.
-/

namespace Informal

register_option verso.blueprint.warnRealizationMigration : Bool := {
  defValue := true
  descr := "Emit warnings for Blueprint constructs that change behavior or require migration for the v4.37 realization model"
}

register_option verso.blueprint.project : String := {
  defValue := ""
  descr := "Explicit logical project for ordinary Blueprint sources and native associations (required in v4.37)"
}

namespace MigrationWarnings

open Lean

def enabled (opts : Options) : Bool :=
  verso.blueprint.warnRealizationMigration.get opts

def formatLabel (label : Name) : String :=
  label.toStringWithSep "." false

def warnAt {m} [Monad m] [MonadOptions m] [MonadLog m] [AddMessageContext m]
    (ref : Syntax) (msg : MessageData) : m Unit := do
  if enabled (← getOptions) then
    logWarningAt ref m!"[v4.37 migration] {msg}"

def warn {m} [Monad m] [MonadOptions m] [MonadLog m] [AddMessageContext m]
    (msg : MessageData) : m Unit := do
  if enabled (← getOptions) then
    logWarning m!"[v4.37 migration] {msg}"

initialize missingProjectWarnedExt : EnvExtension (Array String) ←
  registerEnvExtension (pure #[])

/-- Warn at most once per module (per distinct invalid value) when
`verso.blueprint.project` is unset or non-canonical, since v4.37 makes an
explicit canonical project identifier fatal to omit. -/
def warnMissingProjectOnce {m} [Monad m] [MonadEnv m] [MonadOptions m] [MonadLog m]
    [AddMessageContext m] (ref : Syntax) : m Unit := do
  let opts ← getOptions
  unless enabled opts do return
  let value := (verso.blueprint.project.get opts).trimAscii.toString
  let project := value.toName
  if !project.isAnonymous && project.toString == value then return
  let seen := missingProjectWarnedExt.getState (← getEnv)
  if seen.contains value then return
  modifyEnv (missingProjectWarnedExt.setState · (seen.push value))
  if value.isEmpty then
    logWarningAt ref
      m!"[v4.37 migration] Option 'verso.blueprint.project' is not set (this becomes a fatal error in v4.37). Set 'leanOptions := #[⟨`weak.verso.blueprint.project, \"<ProjectName>\"⟩]' in 'lakefile.lean' (or 'set_option verso.blueprint.project \"<ProjectName>\"' per module)."
  else
    logWarningAt ref
      m!"[v4.37 migration] Option 'verso.blueprint.project' value '{value}' is not a canonical Lean identifier (this becomes a fatal error in v4.37). Use a canonical name such as 'MyProject'."

private def isOriginalAxiom (env : Environment) (info : ConstantInfo) : Bool :=
  match info with
  | .axiomInfo _ => getOriginalConstKind? env info.name == some .axiom
  | _ => false

/-- Whether a declaration is statement-only in the v4.37 realization model
(a proposition axiom or a proposition definition `def ... : Prop`), having
neither a `proof` nor an `implementation` native role. Data axioms and imported
body-hidden theorems are not statement-only. -/
def isStatementOnlyDecl (info : ConstantInfo) : CoreM Bool := do
  let env ← getEnv
  Meta.MetaM.run' do
    let proofValued ← Meta.isProp info.type
    if proofValued then
      return isOriginalAxiom env info
    let ty ← Meta.whnf info.type
    return ty matches .sort .zero

private unsafe def isOwnDocstringUnsafe (env : Environment) (decl : Name) : IO Bool := do
  let plain? := Lean.docStringExt.find? env decl (level := .server)
  let verso? := Lean.versoDocStringExt.find? env decl (level := .server)
  let effective? ← Lean.findInternalDocString? env decl (includeBuiltin := false)
  match plain?, verso?, effective? with
  | none, none, none => return true
  | none, none, some _ => return false
  | some plain, none, some (.inl effective) =>
    return ptrEq plain effective && plain == effective
  | none, some verso, some (.inr effective) =>
    return ptrEq verso effective
  | _, _, _ => return false

@[implemented_by isOwnDocstringUnsafe]
private opaque isOwnDocstring (env : Environment) (decl : Name) : IO Bool

/-- Whether `decl` relies on an inherited docstring (`@[inherit_doc]`) rather
than its own direct docstring metadata. -/
def usesInheritedDocstring (decl : Name) : CoreM Bool := do
  let env ← getEnv
  return !(← liftM <| isOwnDocstring env decl)

/-- Whether a canonical Lean declaration name fails the lossless `Name.toString.toName`
round-trip required by the v4.37 native adapter. -/
def hasUnsupportedNativeIdentity (name : Name) : Bool :=
  name.isAnonymous || name.toString.toName != name

end MigrationWarnings

end Informal
