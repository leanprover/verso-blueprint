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

/-- Before capture, a native association or inline source may own any role on its base.
Hide a use only when every possible matching source is a named docstring. -/
def NodeInventory.defaultVisibleUses (node : NodeInventory) : Array SourceData.UseDeclaration :=
  node.uses.filter fun use =>
    match use.owner with
    | .concept => true
    | .realization origin format role =>
      let matchesBase (base : Realizations.RealizationBase) :=
        base.origin == origin && base.format == format
      let matchesSource (source : SourceData.SourceSelection) :=
        matchesBase source.destination.realization &&
          match source.destination.role with
          | some sourceRole => role.all (· == sourceRole) &&
              Validation.NativeLean.roleOwnsAxis sourceRole use.axis
          | none => source.payload matches .leanInline _
      let matching := node.sources.filter matchesSource
      matching.isEmpty || matching.any (! ·.isNamedDocstring) ||
        node.nativeAssociations.any (fun association => matchesBase association.realization)

/-- Prefer the producing project's source on a default facet. Otherwise a sole
candidate can provide the default, with competing choices left ambiguous. -/
private def defaultSourceCandidates (sources : Array SourceData.SourceSelection) :
    Array SourceData.SourceSelection :=
  let localSources := sources.filter fun source =>
    source.destination.realization.origin == source.context.project
  if localSources.isEmpty then sources else localSources

private def NodeInventory.proseSources (node : NodeInventory) (role : Name) :
    Array SourceData.SourceSelection :=
  node.sources.filter fun source =>
    source.destination.role == some role && (source.payload matches .prose _)

private def proseBody? (source : SourceData.SourceSelection) :
    Option InformalBody :=
  match source.payload with
  | .prose body => some body
  | _ => none

/-- Occupied authored defaults, preferring Verso and then the producing project. -/
def NodeInventory.defaultProseCandidates (node : NodeInventory) (role : Name) :
    Array SourceData.SourceSelection :=
  let occupied := (node.proseSources role).filter fun source => (proseBody? source).any (·.hasBody)
  let verso := occupied.filter (·.format == `verso)
  defaultSourceCandidates (if verso.isEmpty then occupied else verso)

private def uniqueSource (sources : Array SourceData.SourceSelection) :
    Option SourceData.SourceSelection :=
  match sources with
  | #[source] => some source
  | _ => none

/-- A named authored prose view, with an empty placeholder for dependency-only roles. -/
def NodeInventory.proseView (node : NodeInventory) (origin format role : Name) : Option InformalBody :=
  let bodies := (node.proseSources role).filterMap fun source => do
    guard (source.destination.realization.origin == origin && source.format == format)
    proseBody? source
  bodies.find? (·.hasBody) <|> bodies[0]? <|>
    (if node.defaultVisibleUses.any (·.axis == role) then some default else none)

def NodeInventory.authoredProseView (node : NodeInventory) (role : Name) : Option InformalBody :=
  (uniqueSource (node.defaultProseCandidates role)).bind proseBody?

/-- The default authored prose or dependency placeholder for a role. -/
def NodeInventory.defaultProseView (node : NodeInventory) (role : Name) : Option InformalBody :=
  node.authoredProseView role <|> (if node.defaultVisibleUses.any (·.axis == role) then some default else none)

private def NodeInventory.docstringCandidates (node : NodeInventory)
    (accept : SourceData.ProviderPayload → Bool) : Array SourceData.SourceSelection :=
  defaultSourceCandidates <| node.sources.filter fun source =>
    source.destination.role == some `statement && Realizations.isDocstringFormat source.format &&
      accept source.payload

def NodeInventory.ownDocstringCandidates (node : NodeInventory) : Array SourceData.SourceSelection :=
  node.docstringCandidates (· matches .ownDocstring _)

def NodeInventory.attachedDocstringCandidates (node : NodeInventory) : Array SourceData.SourceSelection :=
  node.docstringCandidates (· matches .attachedDocstring _)

def NodeInventory.ownDocstringStatement? (node : NodeInventory) : Option SourceData.SourceSelection :=
  uniqueSource node.ownDocstringCandidates

/-- The unique attached docstring candidate, independently of authored prose. -/
def NodeInventory.adoptedStatement? (node : NodeInventory) : Option SourceData.SourceSelection :=
  uniqueSource node.attachedDocstringCandidates

/-- Whether an occupied authored prose body is already registered at one destination. -/
def NodeInventory.hasProseBodyAt (node : NodeInventory) (origin format role : Name) : Bool :=
  (node.proseSources role).any fun source =>
    source.destination.realization.origin == origin && source.format == format &&
      (proseBody? source).any (·.hasBody)

/-- Whether the node has a selected authored statement body. -/
def NodeInventory.hasAuthoredStatementBody (node : NodeInventory) : Bool :=
  (node.authoredProseView `statement).any (·.hasBody)

/-- Adopted docstring governing the default statement display, present only when
no authored statement body takes precedence. -/
def NodeInventory.defaultAdoptedStatement? (node : NodeInventory) :
    Option SourceData.SourceSelection :=
  if node.hasAuthoredStatementBody then none
  else node.adoptedStatement?

/-- Effective default curated prose source for a role, matching the statement
and proof renderers. -/
def NodeInventory.defaultCuratedSource? (node : NodeInventory) (role : Name) :
    Option SourceData.SourceSelection :=
  uniqueSource (node.defaultProseCandidates role) <|>
    if role == `statement then node.defaultAdoptedStatement? <|> node.ownDocstringStatement?
    else none

/-- Effective edge metadata for presentation, merged by target label. -/
def NodeInventory.usesOn (node : NodeInventory) (role : Name) : Array UseRef :=
  let explicitUses := (node.defaultVisibleUses.filter (·.axis == role)).map (·.reference)
  let adopted := if role == `statement then node.defaultAdoptedStatement?.bind (·.adoption) else none
  let adoptedUses := (adopted.map (·.directUses)).getD #[]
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

/-- Positively identified Lean declarations with their producer identities. -/
def NodeInventory.leanAttachments (node : NodeInventory) :
    Array (Name × Realizations.RealizationBase × Realizations.Context) :=
  let external := node.nativeAssociations.filterMap fun association =>
    if association.reference.present then
      some (association.reference.canonical, association.realization, association.context)
    else none
  external ++ node.sources.flatMap fun source =>
    match source.payload with
    | .leanInline code => code.definedDeclNames.map (·, source.destination.realization, source.context)
    | _ => #[]

def NodeInventory.leanDecls (node : NodeInventory) : Array Name :=
  (node.leanAttachments.map (·.1)).foldl pushUniqueNativeName #[]

def NodeInventory.hasAssociatedCode (node : NodeInventory) : Bool :=
  !node.nativeAssociations.isEmpty || !node.inlineCodes.isEmpty

/-- Whether the node has any default statement body (authored Verso or docstring). -/
def NodeInventory.hasStatementBody (node : NodeInventory) : Bool :=
  node.hasAuthoredStatementBody || node.ownDocstringStatement?.isSome || node.defaultAdoptedStatement?.isSome

def NodeInventory.hasProofBody (node : NodeInventory) : Bool := (node.defaultProseView `proof).any (·.hasBody)

end Informal.Data
