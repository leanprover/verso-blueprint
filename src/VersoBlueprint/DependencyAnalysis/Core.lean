/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoBlueprint.SourceData
public import VersoBlueprint.DeclarationRoles

public section

/-!
Core automatic dependency inference for Verso Blueprint.

Walks compiled declaration types and bodies through unassociated helpers,
stopping at the first Blueprint-associated declarations on each path. Helper
expansion is enabled by default and can be disabled for direct-only inference.
Capture and individual inventory reads use the same interruptible walk.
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
  decls.filterMapM fun name => do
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

/-- The declarations Lean introduces in one mutual inductive block share
one definition. Constructor references to its types are recursive occurrences,
not prerequisites. Inspect every member's constructors for external inputs,
including in direct-only mode. An attached constructor remains a boundary. -/
private def rootConstants (env : Environment) (attachmentsFor : Name → Array RealizationBase)
    (info : ConstantInfo) : Array Name × Array Name := Id.run do
  let type := info.type.getUsedConstants
  match info with
  | .inductInfo root =>
    let mut body := #[]
    for name in root.all do
      let some (.inductInfo member) := env.find? name | continue
      for ctor in member.ctors do
        if !(attachmentsFor ctor).isEmpty then
          body := body.push ctor
        else if let some ctorInfo := env.find? ctor then
          body := body ++ ctorInfo.type.getUsedConstants
    return (type, body.filter (!root.all.contains ·))
  | .ctorInfo ctor =>
    -- The definition can depend on an attached constructor. Its return
    -- type must not send the walk back to the definition.
    let some (.inductInfo root) := env.find? ctor.induct | return (type, type)
    let external := type.filter (!root.all.contains ·)
    return (external, external)
  | _ => return (type, bodyConstants info)

/-- The memo is valid for exactly this environment and attachment lookup. -/
private structure Search where
  env : Environment
  attachmentsFor : Name → Array RealizationBase
  empty : IO.Ref (Std.HashSet Name)
  children : IO.Ref (Std.HashMap Name (Array Name))

private def startSearch (env : Environment) (attachmentsFor : Name → Array RealizationBase) :
    CoreM Search := do
  -- Inspect locally available bodies even inside a public command.
  return ⟨env.setExporting false, attachmentsFor, ← IO.mkRef {}, ← IO.mkRef {}⟩

/-- Only the immediate references of a helper are independent of the current
walk. Keep them for this resolver. Roots still use `rootConstants` to separate
the statement from the body and to handle mutual inductives. -/
private def Search.helperConstants (search : Search) (decl : Name) : CoreM (Array Name) := do
  if let some children := (← search.children.get)[decl]? then return children
  match search.env.find? decl with
  | none | some (.axiomInfo _) | some (.quotInfo _) => return #[]
  | some info =>
    let children := info.type.getUsedConstants ++ bodyConstants info
    search.children.modify (·.insert decl children)
    return children

/--
The Blueprint frontier of a declaration graph, following LeanArchitect's
`CollectUsed` boundary: associated declarations and unassociated axioms are
leaves. The frontier retains each reached attachment's origin.
An explicit worklist avoids recursion-depth limits on long helper chains.
The root is reserved to prevent self references crossing axes.
Keep Lean's exact names throughout the walk. A macro helper and an unrelated
labelled declaration can have the same spelling once macro scopes are erased.
-/
private def Search.frontierAttachments (search : Search)
    (root : Name) (seeds : Array Name) (expandHelpers : Bool) :
    CoreM (Array (Name × RealizationBase)) := do
  let empty ← search.empty.get
  let mut pending := seeds
  let mut visited : Std.HashSet Name := ({} : Std.HashSet Name).insert root
  let mut attachments : Std.HashSet (Name × RealizationBase) := {}
  let mut parents : Std.HashMap Name (Array Name) := {}
  let mut barriers := #[root]
  while !pending.isEmpty do
    Core.checkSystem "Blueprint dependency inference"
    let decl := pending.back!
    pending := pending.pop
    if empty.contains decl || visited.contains decl then continue
    visited := visited.insert decl
    let associated := search.attachmentsFor decl
    if !associated.isEmpty then
      barriers := barriers.push decl
      for base in associated do attachments := attachments.insert (decl, base)
      continue
    if !expandHelpers then continue
    for child in ← search.helperConstants decl do
      if empty.contains child then continue
      -- A second path matters even if the forward search saw the child earlier.
      parents := parents.alter child fun ps => some ((ps.getD #[]).push decl)
      pending := pending.push child
  if expandHelpers then
    -- A path to the reserved root was cut short. It is just as inconclusive
    -- for later searches as a path to an attachment, even through a cycle.
    while !barriers.isEmpty do
      Core.checkSystem "Blueprint dependency inference"
      let decl := barriers.back!
      barriers := barriers.pop
      if !visited.contains decl then continue
      visited := visited.erase decl
      barriers := barriers ++ parents.getD decl #[]
    unless visited.isEmpty do
      search.empty.modify fun known => visited.fold (·.insert ·) known
  return attachments.toArray

private def Search.infer (search : Search) (expandHelpers : Bool)
    (decl : Name) (info : ConstantInfo) : CoreM (Array (Name × RealizationBase) × Array (Name × RealizationBase)) := do
  let walk := search.frontierAttachments decl
  let (types, bodies) := rootConstants search.env search.attachmentsFor info
  let type ← walk types expandHelpers
  let body ← walk bodies expandHelpers
  return (type, body)

/-- Inspect one declaration independently of any inventory capture. -/
def inferWith (env : Environment) (attachmentsFor : Name → Array RealizationBase)
    (expandHelpers : Bool) (decl : Name) (info : ConstantInfo) : CoreM DeclarationReferences := do
  let (type, body) ← (← startSearch env attachmentsFor).infer expandHelpers decl info
  return { type := canonical (type.map (·.2)), body := canonical (body.map (·.2)) }

/-- Resolve exclusions at the same time and against the same associations as positive uses. -/
private def resolveSpecExclusions (attachmentsFor : Name → Array RealizationBase)
    (spec : SourceData.AutoDepSpec) : Array AuthoredTarget × Array AuthoredTarget := Id.run do
  let mut stmtExcl := spec.excludedStatementLabels.map (AuthoredTarget.bare · .statement)
  for decl in spec.excludedStatementDecls do
    for base in attachmentsFor decl do
      stmtExcl := stmtExcl.push (.reachedBase base .statement)
  let mut proofExcl := spec.excludedProofLabels.map (AuthoredTarget.bare · .complete)
  for decl in spec.excludedProofDecls do
    for base in attachmentsFor decl do
      proofExcl := proofExcl.push (.reachedBase base .complete)
  return (stmtExcl, proofExcl)

/-- Attach each inferred use to the role that supplies its source content.
Computational definitions have a type and an implementation. Proposition
definitions supply both parts through their statement. -/
private def Search.inferDeclUsesFor (search : Search)
    (spec : SourceData.AutoDepSpec)
    (stmtExcl proofExcl : Array AuthoredTarget)
    (decl : SourceData.AutoDepDecl) (info : ConstantInfo) :
    CoreM (Array SourceData.InferredUse) := do
  let (type, body) ← search.infer spec.expandHelpers decl.name info
  let mkUses (role : Name) (targets : Array (Name × RealizationBase)) :=
    targets.filterMap fun (reached, target) =>
      let hit : SourceData.InferredUse := { source := spec.base.keyFor role, owner := decl.name, target, reached }
      -- The search already reserves the root. Other declarations under the
      -- same label still supply contracts, even when the graph hides the edge.
      let excluded := if role == `statement then stmtExcl else proofExcl
      if SourceData.excludedDependency excluded target then none else some hit
  return mkUses `statement type ++ mkUses decl.bodyRole body

structure Resolution where
  inferred : Array SourceData.InferredUse
  authored : Array AuthoredUse
  planning : Array (RealizationKey × Context)

/-- Resolve all sites together. Only inferred edges are canonicalized. An exclusion
belongs to the site that declared it, even when another site uses the same label. -/
private def Search.resolve (search : Search) (specs : Array SourceData.AutoDepSpec) :
    CoreM Resolution := do
  let mut inferred := #[]
  let mut authored := #[]
  let mut planning := #[]
  for spec in specs do
    Core.checkSystem "Blueprint dependency inference"
    let (stmtExcl, proofExcl) := resolveSpecExclusions search.attachmentsFor spec
    for decl in spec.decls do
      if let some info := search.env.find? decl.name then
        inferred := inferred ++ (← search.inferDeclUsesFor spec stmtExcl proofExcl decl info)
    let localUses := spec.authoredUses.filter (spec.allowsUse stmtExcl proofExcl)
    authored := authored ++ localUses
    if let some ctx := spec.proofPlanning? then
      let key := spec.base.keyFor `proof
      if localUses.any (·.source == key) then
        planning := planning.push (key, ctx)
  return { inferred := canonical inferred, authored, planning }

abbrev SpecResolver := Array SourceData.AutoDepSpec →
  CoreM Resolution

/-- Bind the associations once. No names or lookup results are saved in the environment. -/
def makeResolver (env : Environment) (attachmentsFor : Name → Array RealizationBase) :
    CoreM SpecResolver := do
  return (← startSearch env attachmentsFor).resolve

end DependencyAnalysis

end Informal
