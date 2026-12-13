/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import VersoBlueprint.SourceData
import VersoBlueprint.Validation.Lean

/-!
Core automatic dependency inference for Verso Blueprint.

Walks compiled declaration types and bodies through unassociated helpers,
stopping at the first Blueprint-associated declarations on each path. Helper
expansion is enabled by default and can be disabled for direct-only inference.
Inference takes the environment and association lookup explicitly so both
incremental elaboration (in any `MonadEnv` monad) and full capture resolve
every persisted `AutoDepSpec` against the same association inventory.
-/

namespace Informal

open Lean Realizations

namespace DependencyAnalysis

register_option verso.blueprint.autoDeps : Bool := {
  defValue := false
  descr := "Infer Blueprint dependencies by default, using the configured helper expansion policy"
}

register_option verso.blueprint.autoDeps.expandUntagged : Bool := {
  defValue := true
  descr := "Infer dependencies through Lean declarations without Blueprint associations, stopping at associated declarations; false inspects direct references only. Requires autoDeps to be enabled."
}

/-- Blueprint attachments reached from the type and value of one compiled declaration,
before assigning a source realization or a target requirement. -/
structure DeclarationReferences where
  type : Array RealizationBase := #[]
  body : Array RealizationBase := #[]
deriving Inhabited, Repr

/-- Resolved output of one or more persisted site-scoped `AutoDepSpec`s:
effective uses (canonicalized automatic uses followed by surviving site-local
authored uses), any surviving dynamic proof-planning slots, and every
declaration name consulted via `attachmentsFor`. -/
structure ResolvedAutoDeps where
  uses : Array AuthoredUse := #[]
  planning : Array (RealizationKey × Context) := #[]
  queried : NameSet := {}

def enabled (opts : Options) (local? : Option Bool) : Bool :=
  local?.getD (verso.blueprint.autoDeps.get opts)

/-- Determine the immutable body-owner role for one compiled declaration at
registration time. -/
def bodyOwnerRole (info : ConstantInfo) : CoreM Name := do
  let roles ← Validation.NativeLean.declarationRoles info
  return (Validation.NativeLean.roleForAxis roles `proof).toName

/-- Resolve a list of Lean declaration names into persisted `AutoDepDecl` entries
with their immutable body-owner roles. -/
def autoDepDecls (decls : Array Name) : CoreM (Array SourceData.AutoDepDecl) := do
  let env ← getEnv
  decls.filterMapM fun decl => do
    let name := decl.eraseMacroScopes
    match env.find? name with
    | some info =>
      let bodyRole ← bodyOwnerRole info
      return some { name, bodyRole }
    | none => return none

private def bodyConstants (info : ConstantInfo) : Array Name :=
  match info with
  | .defnInfo info => info.value.getUsedConstants
  | .thmInfo info => info.value.getUsedConstants
  | .opaqueInfo info => info.value.getUsedConstants
  | .ctorInfo info => info.type.getUsedConstants
  | .recInfo info => info.type.getUsedConstants
  | .inductInfo info => info.ctors.toArray
  | .axiomInfo _ | .quotInfo _ => #[]

/-- Constructor types are the root inductive's own body, not helper expansion.
Keep direct-only inference for inductive roots while respecting any explicit
constructor associations supplied through the contribution API. Returns every
constructor name whose association lookup was consulted. -/
private def rootBodyConstants (env : Environment) (attachmentsFor : Name → Array RealizationBase)
    (info : ConstantInfo) : Array Name × NameSet := Id.run do
  let .inductInfo info := info | return (bodyConstants info, {})
  let mut constants := #[]
  let mut queried : NameSet := {}
  for ctor in info.ctors do
    let ctorName := ctor.eraseMacroScopes
    queried := queried.insert ctorName
    if !(attachmentsFor ctorName).isEmpty then
      constants := constants.push ctorName
    else if let some ctorInfo := env.find? ctor then
      constants := constants ++ ctorInfo.type.getUsedConstants
  return (constants, queried)

/--
The Blueprint frontier of a declaration graph, following LeanArchitect's
`CollectUsed` boundary: associated declarations and unassociated axioms are
leaves. The frontier retains each reached attachment's origin.
An explicit worklist avoids recursion-depth limits on long helper chains.
The root is reserved to prevent self references crossing axes.
Returns both the frontier attachments and every non-root declaration name whose
association lookup was consulted, enabling exact invalidation when later
associations arrive.
-/
private def frontierAttachmentsM [Monad m] (checkSystem : m Unit)
    (env : Environment) (attachmentsFor : Name → Array RealizationBase)
    (root : Name) (seeds : Array Name) (expandHelpers : Bool) :
    m (Array RealizationBase × NameSet) := do
  let rootName := root.eraseMacroScopes
  let mut pending := seeds
  let mut visited : NameSet := ({} : NameSet).insert rootName
  let mut queried : NameSet := {}
  let mut attachments : Std.HashSet RealizationBase := {}
  while !pending.isEmpty do
    checkSystem
    let decl := pending.back!.eraseMacroScopes
    pending := pending.pop
    if visited.contains decl then
      continue
    visited := visited.insert decl
    queried := queried.insert decl
    let associated := attachmentsFor decl
    if !associated.isEmpty then
      for base in associated do
        attachments := attachments.insert base
      continue
    if !expandHelpers then
      continue
    match env.find? decl with
    | none | some (.axiomInfo _) | some (.quotInfo _) => pure ()
    | some info =>
      pending := pending ++ info.type.getUsedConstants ++ bodyConstants info
  return (canonical attachments.toArray, queried)

private def unionNameSet (target incoming : NameSet) : NameSet :=
  incoming.foldl (fun acc name => acc.insert name) target

/-- Infer Blueprint references for one declaration with an explicit environment,
association lookup, helper-expansion flag, and optional cancellation check. -/
def inferWithM [Monad m] (checkSystem : m Unit) (env : Environment)
    (attachmentsFor : Name → Array RealizationBase) (expandHelpers : Bool)
    (decl : Name) (info : ConstantInfo) : m (DeclarationReferences × NameSet) := do
  let decl := decl.eraseMacroScopes
  let (type, typeQueried) ←
    frontierAttachmentsM checkSystem env attachmentsFor decl info.type.getUsedConstants expandHelpers
  let (bodySeeds, rootQueried) := rootBodyConstants env attachmentsFor info
  let (body, bodyQueried) ←
    frontierAttachmentsM checkSystem env attachmentsFor decl bodySeeds expandHelpers
  let queried := unionNameSet (unionNameSet typeQueried rootQueried) bodyQueried
  return ({ type, body }, queried)

/-- Pure declaration-reference inference against an explicit environment and
association lookup. -/
def inferWith (env : Environment) (attachmentsFor : Name → Array RealizationBase)
    (expandHelpers : Bool) (decl : Name) (info : ConstantInfo) :
    DeclarationReferences × NameSet :=
  Id.run <| inferWithM (pure ()) env attachmentsFor expandHelpers decl info

/-- Expand label and declaration exclusions for one site against `attachmentsFor`,
recording every consulted declaration name so later attachments invalidate
tracked frontiers cleanly. -/
private def resolveSpecExclusions (attachmentsFor : Name → Array RealizationBase)
    (spec : SourceData.AutoDepSpec) :
    Array AuthoredTarget × Array AuthoredTarget × NameSet := Id.run do
  let mut queried : NameSet := {}
  let mut stmtExcl := spec.excludedStatementLabels.map (AuthoredTarget.bare · .statement)
  for decl in spec.excludedStatementDecls do
    let name := decl.eraseMacroScopes
    queried := queried.insert name
    for base in attachmentsFor name do
      stmtExcl := stmtExcl.push (.reachedBase base .statement)
  let mut proofExcl := spec.excludedProofLabels.map (AuthoredTarget.bare · .complete)
  for decl in spec.excludedProofDecls do
    let name := decl.eraseMacroScopes
    queried := queried.insert name
    for base in attachmentsFor name do
      proofExcl := proofExcl.push (.reachedBase base .complete)
  return (stmtExcl, proofExcl, queried)

/-- Attach each inferred use to the role that supplies its source content.
Computational definitions have a type and an implementation. Proposition
definitions supply both parts through their statement. -/
private def inferDeclUsesM [Monad m] (checkSystem : m Unit) (env : Environment)
    (attachmentsFor : Name → Array RealizationBase)
    (spec : SourceData.AutoDepSpec)
    (stmtExcl proofExcl : Array AuthoredTarget)
    (decl : SourceData.AutoDepDecl) (info : ConstantInfo) :
    m (Array AuthoredUse × NameSet) := do
  let (refs, queried) ← inferWithM checkSystem env attachmentsFor spec.expandHelpers decl.name info
  if refs.type.isEmpty && refs.body.isEmpty then
    return (#[], queried)
  let mkUses (role : Name) (demand : UseDemand) (targets : Array RealizationBase) :=
    targets.filterMap fun target =>
      let use : AuthoredUse := {
        source := spec.base.keyFor role
        target := .reachedBase target demand
        origin := .automatic }
      if spec.allowsUse stmtExcl proofExcl use then some use else none
  let bodyDemand := if decl.bodyRole == `statement then UseDemand.statement else .complete
  let uses := mkUses `statement .statement refs.type ++ mkUses decl.bodyRole bodyDemand refs.body
  return (uses, queried)

/-- Resolve one persisted site-scoped `AutoDepSpec` into its inferred uses,
surviving site-local authored uses, optional proof planning slot, and queried
declaration names. -/
private def inferSpecPartsWithM [Monad m] (checkSystem : m Unit) (env : Environment)
    (attachmentsFor : Name → Array RealizationBase)
    (spec : SourceData.AutoDepSpec) :
    m (Array AuthoredUse × Array AuthoredUse × Array (RealizationKey × Context) × NameSet) := do
  let (stmtExcl, proofExcl, exclQueried) := resolveSpecExclusions attachmentsFor spec
  let mut inferred := #[]
  let mut queried := exclQueried
  for decl in spec.decls do
    let name := decl.name.eraseMacroScopes
    if let some info := env.find? name then
      let (declUses, declQueried) ←
        inferDeclUsesM checkSystem env attachmentsFor spec stmtExcl proofExcl decl info
      inferred := inferred ++ declUses
      queried := unionNameSet queried declQueried
  let authored := spec.authoredUses.filter (spec.allowsUse stmtExcl proofExcl)
  let planning := match spec.proofPlanning? with
    | some ctx =>
      let proofKey := spec.base.keyFor `proof
      if authored.any (fun use => use.source == proofKey) then #[(proofKey, ctx)] else #[]
    | none => #[]
  return (inferred, authored, planning, queried)

/-- Resolve one persisted automatic-dependency specification with an explicit
environment, association lookup, and optional cancellation check. -/
def inferSpecWithM [Monad m] (checkSystem : m Unit) (env : Environment)
    (attachmentsFor : Name → Array RealizationBase)
    (spec : SourceData.AutoDepSpec) : m (Array AuthoredUse × NameSet) := do
  let (inferred, authored, _, queried) ← inferSpecPartsWithM checkSystem env attachmentsFor spec
  return (canonical inferred ++ authored, queried)

/-- Pure resolution of one persisted automatic-dependency specification. -/
def inferSpecWith (env : Environment) (attachmentsFor : Name → Array RealizationBase)
    (spec : SourceData.AutoDepSpec) : Array AuthoredUse × NameSet :=
  Id.run <| inferSpecWithM (pure ()) env attachmentsFor spec

/-- Resolve all persisted site-scoped dependency specifications for a node with
an explicit environment, association lookup, and optional cancellation check. -/
def resolveSpecsWithM [Monad m] (checkSystem : m Unit) (env : Environment)
    (attachmentsFor : Name → Array RealizationBase)
    (specs : Array SourceData.AutoDepSpec) : m ResolvedAutoDeps := do
  let mut inferred := #[]
  let mut authored := #[]
  let mut planning := #[]
  let mut queried : NameSet := {}
  for spec in specs do
    let (specInferred, specAuthored, specPlanning, specQueried) ←
      inferSpecPartsWithM checkSystem env attachmentsFor spec
    inferred := inferred ++ specInferred
    authored := authored ++ specAuthored
    planning := planning ++ specPlanning
    queried := unionNameSet queried specQueried
  return { uses := canonical inferred ++ authored, planning, queried }

/-- Pure resolution of all persisted site-scoped dependency specifications for a node. -/
def resolveSpecsWith (env : Environment) (attachmentsFor : Name → Array RealizationBase)
    (specs : Array SourceData.AutoDepSpec) : ResolvedAutoDeps :=
  Id.run <| resolveSpecsWithM (pure ()) env attachmentsFor specs

end DependencyAnalysis

end Informal
