/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.SourceData
public import VersoBlueprint.Realizations

public section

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
  authoredUses : Array Realizations.AuthoredUse := #[]
  /-- Only populated on a resolved view. Never recover these from the origin tag. -/
  inferredUses : Array SourceData.InferredUse := #[]
  /-- Pending per-site inputs, consumed when producing a resolved view. -/
  autoDeps : Array SourceData.AutoDepSpec := #[]
  planning : Array (Realizations.RealizationKey × Realizations.Context) := #[]
  nativeAssociations : Array SourceData.NativeAssociation := #[]
  /-- The module that introduced the label. An authored introduction takes precedence. -/
  ownerModule : Name := .anonymous
  /-- Every module that contributed an accepted registration. -/
  modules : Array Name := #[]
deriving Repr, Inhabited

/-- Visible selectors in canonical inference order followed by authored order. -/
def NodeInventory.uses (node : NodeInventory) : Array Realizations.AuthoredUse := Id.run do
  let inferred := SourceData.InferredUse.visible node.inferredUses
  if node.authoredUses.isEmpty then return inferred
  -- Keep producer inputs intact. A reader sees an identical selector once.
  let mut seen : Std.TreeSet Realizations.AuthoredUse := .ofArray inferred
  let mut uses := inferred
  for use in node.authoredUses do
    unless seen.contains use do
      seen := seen.insert use
      uses := uses.push use
  return uses

/-- Shared metadata for the validation model; source inventory is collected separately. -/
def NodeInventory.toConcept (node : NodeInventory) (label : Name) (title : String) : Realizations.Node :=
  { toNodeMetadata := node.toNodeMetadata, label, title }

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

/-- A named authored prose view. Empty planning sources supply no body. -/
def NodeInventory.proseView (node : NodeInventory) (origin format role : Name) : Option InformalBody :=
  (node.proseSources role).findSome? fun source => do
    guard (source.destination.realization.origin == origin && source.format == format)
    let body ← proseBody? source
    guard body.hasBody
    return body

def NodeInventory.authoredProseView (node : NodeInventory) (role : Name) : Option InformalBody :=
  (uniqueSource (node.defaultProseCandidates role)).bind proseBody?

/-- The selected authored prose for this role. -/
def NodeInventory.defaultProseView (node : NodeInventory) (role : Name) : Option InformalBody :=
  node.authoredProseView role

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
  if !(node.defaultProseCandidates `statement).isEmpty then none
  else node.adoptedStatement?

/-- Effective default curated prose source for a role, matching the statement
and proof renderers. -/
def NodeInventory.defaultCuratedSource? (node : NodeInventory) (role : Name) :
    Option SourceData.SourceSelection :=
  let candidates := node.defaultProseCandidates role
  if !candidates.isEmpty then uniqueSource candidates
  else if role == `statement then
    let attached := node.attachedDocstringCandidates
    uniqueSource (if attached.isEmpty then node.ownDocstringCandidates else attached)
  else none

/-- Projection for the concept graph. Exact authored uses remain available even
when their edition is excluded from the default presentation. -/
def NodeInventory.hiddenSourceKeys (node : NodeInventory) : Std.HashSet Realizations.RealizationKey :=
  let defaultAdoption := (node.defaultAdoptedStatement?).bind SourceData.SourceSelection.roleKey?
  node.sources.foldl (init := {}) fun out source =>
    match source.roleKey? with
    | some key =>
      if source.isNamedDocstring || ((source.payload matches .attachedDocstring _) && defaultAdoption != some key)
      then out.insert key else out
    | none => out

def NodeInventory.defaultVisibleUses (node : NodeInventory) : Array Realizations.AuthoredUse :=
  let hidden := node.hiddenSourceKeys
  (node.uses ++ node.sources.flatMap SourceData.SourceSelection.adoptedUses).filter fun use =>
    !hidden.contains use.source

/-- Effective edge metadata for presentation, merged by target label. -/
def NodeInventory.usesOn (node : NodeInventory) (role : Name) : Array UseRef :=
  UseRef.mergeByLabel #[] ((node.defaultVisibleUses.filter (·.sourceAxis == role)).map (·.reference))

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

/-- InfoTree entry corresponding to a node in the Blueprint graph. -/
structure NodeInfo where
  label : Label
  /-- Formal declaration represented by this info node, when applicable. -/
  decl? : Option Name := none
deriving TypeName, Repr, DecidableEq

def NodeInfo.save [Monad m] [Elab.MonadInfoTree m]
    (stx : Syntax) (label : Label) (decl? : Option Name := none) : m Unit := do
  Elab.pushInfoLeaf <|
    .ofCustomInfo { stx := stx, value := Dynamic.mk ({ label, decl? } : NodeInfo) }

end Informal.Data
