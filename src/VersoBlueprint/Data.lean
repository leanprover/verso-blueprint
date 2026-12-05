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

private def NodeInventory.proseBody? (node : NodeInventory) (realization role : Name) : Option InformalBody := Id.run do
  let bodies := node.sources.filterMap fun source =>
    if source.destination.realization.name != realization || source.destination.role != some role then none
    else match source.payload with | .prose body => some body | _ => none
  return bodies.find? (·.hasBody) <|> bodies[0]?

/-- A named authored prose view, with an empty placeholder for dependency-only roles. -/
def NodeInventory.proseView (node : NodeInventory) (realization role : Name) : Option InformalBody :=
  node.proseBody? realization role <|> (if node.uses.any (·.role == role) then some default else none)

/-- Authored Verso prose at the verso realization for a role. Never treats
an adopted or attribute docstring as authored manual prose. -/
def NodeInventory.authoredProseView (node : NodeInventory) (role : Name) : Option InformalBody :=
  node.proseBody? `verso role

/-- The default authored prose or dependency placeholder for a role. -/
def NodeInventory.defaultProseView (node : NodeInventory) (role : Name) : Option InformalBody :=
  node.proseView `verso role

def NodeInventory.ownDocstringStatement? (node : NodeInventory) : Option SourceData.SourceSelection :=
  node.sources.find? fun source =>
    source.destination.realization.name == `docstring &&
      source.destination.role == some `statement &&
      source.ownDocstring.isSome

/-- Adopted docstring statement registered on this node, regardless of whether an
authored Verso statement also exists. -/
def NodeInventory.adoptedStatement? (node : NodeInventory) :
    Option SourceData.SourceSelection :=
  node.sources.find? fun source =>
    source.destination.realization.name == `docstring &&
      source.destination.role == some `statement &&
      source.adoption.isSome

/-- Whether the node has an authored Verso statement body. -/
def NodeInventory.hasAuthoredStatementBody (node : NodeInventory) : Bool :=
  (node.authoredProseView `statement).any (·.hasBody)

/-- Adopted docstring governing the default statement display, present only when
no authored Verso statement body takes precedence. -/
def NodeInventory.defaultAdoptedStatement? (node : NodeInventory) :
    Option SourceData.SourceSelection :=
  if node.hasAuthoredStatementBody then none
  else node.adoptedStatement?

/-- Adopted dependencies belong to the composed default statement. -/
def NodeInventory.defaultAdoptedUses (node : NodeInventory) : Array UseRef :=
  ((node.defaultAdoptedStatement?.bind (·.adoption)).map (·.directUses)).getD #[]

/-- Effective edge metadata for presentation, merged by target label. -/
def NodeInventory.usesOn (node : NodeInventory) (role : Name) : Array UseRef :=
  let explicitUses := (node.uses.filter (·.role == role)).map (·.reference)
  let adoptedUses := if role == `statement then node.defaultAdoptedUses else #[]
  UseRef.mergeByLabel #[] (explicitUses ++ adoptedUses)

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
