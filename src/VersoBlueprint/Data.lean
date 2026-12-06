/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.SourceData
import VersoBlueprint.Realizations

namespace Informal.Data

open Lean
set_option doc.verso true

/-- The compiled node information of one label: the checked assembly of all its
registrations, together with their module provenance. It is derived state,
rebuilt from the persisted registrations on import, and never exported itself.
This is not an admitted validation registry: source facts and rendered snapshots
cannot establish proof completion. Destinations and scopes remain explicit. -/
structure NodeInventory extends NodeMetadata where
  sources : Array SourceData.SourceSelection := #[]
  uses : Array SourceData.UseDeclaration := #[]
  nativeAssociations : Array SourceData.NativeAssociation := #[]
  /-- The module that introduced the label. An authored introduction takes precedence. -/
  ownerModule : Name := .anonymous
  /-- Every module that contributed an accepted registration. -/
  modules : Array Name := #[]
deriving Repr, Inhabited

/-- Shared metadata for the validation model; source inventory is collected separately. -/
def NodeInventory.toConcept (node : NodeInventory) (label : Name) (title : String) : Realizations.Node :=
  { toNodeMetadata := node.toNodeMetadata, label, title }

private def NodeInventory.presentationOwners (node : NodeInventory) :
    Array (Realizations.RealizationKey × Realizations.OriginKind) :=
  let sources := node.sources.flatMap fun source =>
    match source.payload with
    | .leanInline code =>
      let keys := code.definedDeclNames.flatMap fun name =>
        let roles := (code.presentationRoles.find? (·.1 == name)).map (·.2) |>.getD #[]
        (SourceData.declarationRoles #[] #[source] roles name).map source.destination.keyFor
      keys.map (·, .native)
    | _ =>
      source.destination.role.toArray.map fun role => (source.destination.keyFor role, source.originKind)
  sources ++ node.nativeAssociations.flatMap fun association =>
    association.presentationKeys.map (·, .native)

/-- The concept view omits dependencies owned exclusively by named docstring extensions. -/
def NodeInventory.defaultVisibleUses (node : NodeInventory) : Array SourceData.UseDeclaration :=
  let owners := node.presentationOwners
  node.uses.filter fun use => SourceData.isDefaultVisibleUse use.owner use.axis owners

/-- Effective edge metadata for presentation. Validation consumes every scoped use declaration. -/
def NodeInventory.usesOn (node : NodeInventory) (role : Name) : Array UseRef :=
  UseRef.mergeByLabel #[] ((node.defaultVisibleUses.filter (·.axis == role)).map (·.reference))

private def NodeInventory.proseBodies (node : NodeInventory) (role : Name) :
    Array (Name × InformalBody) :=
  node.sources.filterMap fun source => do
    guard (source.destination.role == some role)
    let .prose body := source.payload | none
    return (source.destination.realization.name, body)

/-- Occupied default candidates, giving the canonical Verso base precedence. -/
def NodeInventory.defaultProseCandidates (node : NodeInventory) (role : Name) :
    Array (Name × InformalBody) :=
  let occupied := (node.proseBodies role).filter (·.2.hasBody)
  let canonical := occupied.filter (·.1 == `verso)
  if canonical.isEmpty then occupied else canonical

/-- A named authored prose view, with an empty placeholder for dependency-only roles. -/
def NodeInventory.proseView (node : NodeInventory) (realization role : Name) : Option InformalBody :=
  let bodies := ((node.proseBodies role).filter (·.1 == realization)).map (·.2)
  bodies.find? (·.hasBody) <|> bodies[0]? <|>
    (if node.defaultVisibleUses.any (·.axis == role) then some default else none)

/-- The unique occupied authored body at the default base or sole alternative. -/
def NodeInventory.authoredProseView (node : NodeInventory) (role : Name) : Option InformalBody :=
  match node.defaultProseCandidates role with
  | #[(_, body)] => some body
  | _ => none

/-- The default authored prose or dependency placeholder for a role. -/
def NodeInventory.defaultProseView (node : NodeInventory) (role : Name) : Option InformalBody :=
  node.authoredProseView role <|> (if node.defaultVisibleUses.any (·.axis == role) then some default else none)

def NodeInventory.ownDocstringStatement? (node : NodeInventory) : Option SourceData.SourceSelection :=
  node.sources.find? fun source =>
    source.originKind == .ownDocstring && source.destination.role == some `statement

/-- Adopted docstring statement registered on this node, regardless of whether an
authored Verso statement also exists. -/
def NodeInventory.adoptedStatement? (node : NodeInventory) :
    Option SourceData.SourceSelection :=
  node.sources.find? fun source =>
    source.originKind == .attachedDocstring && source.destination.role == some `statement

/-- Whether an occupied authored prose body is already registered at one base and role. -/
def NodeInventory.hasProseBodyAt (node : NodeInventory) (realization role : Name) : Bool :=
  (node.proseBodies role).any fun (base, body) => base == realization && body.hasBody

/-- Whether the node has an authored Verso statement body. -/
def NodeInventory.hasAuthoredStatementBody (node : NodeInventory) : Bool :=
  (node.authoredProseView `statement).any (·.hasBody)

/-- Adopted docstring governing the default statement display, present only when
no authored Verso statement body takes precedence. -/
def NodeInventory.defaultAdoptedStatement? (node : NodeInventory) :
    Option SourceData.SourceSelection :=
  if node.hasAuthoredStatementBody then none
  else node.adoptedStatement?

/-- Native source snapshots at one presentation placement, across all realizations.
The original association inventory retains the realization and context. -/
def NodeInventory.nativeRefsOn (node : NodeInventory) (placement : Name) : Array ExternalRef :=
  ExternalRef.mergeSnapshots #[] <|
    (node.nativeAssociations.filter (·.placement == placement)).map (·.reference)

def NodeInventory.inlineCodes (node : NodeInventory) : Array Code :=
  node.sources.filterMap fun source => match source.payload with
    | .leanInline code => some code | _ => none

def NodeInventory.hasAttributeAssociations (node : NodeInventory) : Bool :=
  node.nativeAssociations.any (·.reference.origin == .blueprintAttr)

/-- All captured associations, including arbitrary named placements. -/
def NodeInventory.externalAssociationSnapshots (node : NodeInventory) : Array ExternalRef :=
  node.nativeAssociations.map (·.reference)

/-- Canonical node associations from every placement. Rendering keeps each placement's
snapshot; node-level projections retain every observed status conservatively. -/
def NodeInventory.associatedExternalRefs (node : NodeInventory) : Array ExternalRef :=
  ExternalRef.mergeSnapshots #[] node.externalAssociationSnapshots

def NodeInventory.leanDecls (node : NodeInventory) : Array Name :=
  let external := node.externalAssociationSnapshots.foldl (init := #[]) fun acc ref =>
    if ref.present then pushUniqueNativeName acc ref.canonical else acc
  node.inlineCodes.foldl (init := external) fun acc code =>
    code.definedDeclNames.foldl pushUniqueNativeName acc

def NodeInventory.hasAssociatedCode (node : NodeInventory) : Bool :=
  !node.nativeAssociations.isEmpty || !node.inlineCodes.isEmpty

/-- Whether the node has any default statement body (authored Verso or docstring). -/
def NodeInventory.hasStatementBody (node : NodeInventory) : Bool :=
  node.hasAuthoredStatementBody || node.ownDocstringStatement?.isSome || node.defaultAdoptedStatement?.isSome

def NodeInventory.hasProofBody (node : NodeInventory) : Bool := (node.defaultProseView `proof).any (·.hasBody)

end Informal.Data
