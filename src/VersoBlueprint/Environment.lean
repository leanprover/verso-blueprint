/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean.CoreM
import Lean.EnvExtension
import VersoManual
import VersoBlueprint.Data
import VersoBlueprint.DependencyAnalysis.Core
import VersoBlueprint.NodeAssembly
import VersoBlueprint.Realizations.Policy
import VersoBlueprint.Validation.Lean

namespace Informal.Environment

open Lean
open Informal.Data
open Informal.Contributions

register_option verso.blueprint.project : String := {
  defValue := ""
  descr := "Explicit logical project for ordinary Blueprint sources and native associations"
}

register_option verso.blueprint.policies : String := {
  defValue := ""
  descr := "Project-wide Blueprint translation policies as a JSON array, with [] disabling the implicit policy"
}

def configuredProject (options : Options) : Option Name :=
  let value := (verso.blueprint.project.get options).trimAscii.toString
  let project := value.toName
  if !project.isAnonymous && project.toString == value then some project else none

initialize policyWarnings : EnvExtension NameSet ← registerEnvExtension (pure {})

/--
Elaboration-time builder for the single currently open directive.

This stays separate from `Data.NodeInventory`: it collects authored metadata and uses
before the final checked contribution is assembled.
-/
structure DirectiveDraft extends Data.NodeContribution where
  label : Label
  externalRefs : Array ExternalRef := #[]
  /-- Explicit external docstring plus its directly observed format. -/
  adoption : Option (SourceData.AdoptedDocstring × Name) := none
  /-- Whether this directive supplies an authored Verso body rather than only metadata or an adoption. -/
  hasAuthoredBody : Bool := true
  priority : Option String := none
  uses : Array Realizations.AuthoredUse := #[]
  autoDeps : Array SourceData.AutoDepSpec := #[]
  metadataUses : Array Data.UseRef := #[]
deriving Inhabited, Repr

/-- Pure elaborated outputs returned by a directive body inside `withDirective`. -/
structure DirectiveBodyOutput (α : Type) where
  value : α
  blocks : Array (Verso.Doc.Block Verso.Genre.Manual) := #[]
  sourceText : Option String := none

private def DirectiveDraft.role (draft : DirectiveDraft) : Name :=
  if draft.kind.isSome then `statement else `proof

inductive ImportedConflictKind where
  | node
  | group
  | author
deriving Inhabited, Repr, DecidableEq

structure ImportedConflict where
  kind : ImportedConflictKind
  label : Name
  reasons : Array String := #[]
  modules : Array Name := #[]
deriving Inhabited, Repr, DecidableEq

/-- Unique module catalog in attribute-application order, with indexed membership. -/
structure AttributeLabelCatalog where
  labels : Array Label := #[]
  members : NameSet := {}
deriving Inhabited, Repr

def AttributeLabelCatalog.insert (catalog : AttributeLabelCatalog) (label : Label) :
    AttributeLabelCatalog :=
  if catalog.members.contains label then catalog
  else { labels := catalog.labels.push label, members := catalog.members.insert label }

/-- Source-authored attachments and explicit human judgments. No nodes or native validation observations. -/
structure AuthoredBatch where
  sources : Array Realizations.DocumentRequest := #[]
  references : Array (Realizations.ObjectKey × Option Realizations.DocumentKey) := #[]
  realizations : Array Realizations.Realization := #[]
  translations : Array Translations.Translation := #[]
  claims : Array Translations.Claim := #[]
  requirements : Array Validation.Requirement := #[]
  reviews : Array Validation.ReviewJudgment := #[]
  reviewSelections : Array Validation.ReviewSelection := #[]
  bindingInputs : Array Realizations.BindingInput := #[]
  uses : Array Realizations.AuthoredUse := #[]
  policies : Array Realizations.TranslationPolicy := #[]
deriving Inhabited, Repr, DecidableEq

/-- Persisted source recipe, never an admitted or checked model. -/
structure AuthoringRecord where
  provenance : Realizations.Provenance
  project : Name
  authored : AuthoredBatch := {}
  nativeGoals : Array (Name × Name) := #[]
deriving Inhabited, Repr, DecidableEq

private def nameIdentity : Name → Json
  | .anonymous => Json.arr #[]
  | .str parent value => Json.arr #[toJson "str", nameIdentity parent, toJson value]
  | .num parent value => Json.arr #[toJson "num", nameIdentity parent, toJson value]

/-- Opaque structured identity; no ambiguous module/name concatenation or hash. -/
private def authoringId (parts : Array Json) : Name := Name.mkSimple (Json.arr parts).compress

private def authoringIssue (code message : String) (provenance : Array Realizations.Provenance := #[]) :
    Realizations.Diagnostic :=
  { code, subject := "authoring", message, provenance := Realizations.canonical provenance }

/-- Observed source descriptors and mechanical contract inputs belong to their
providers. Supplemental authoring inputs use their own namespaces. -/
def AuthoringRecord.bindingInputIssues (record : AuthoringRecord) : Array Realizations.Diagnostic :=
  record.authored.bindingInputs.filterMap fun input =>
    if #[`source, `lean, `blueprint].any (·.isPrefixOf input.name) then
      some (authoringIssue Realizations.DiagnosticCode.reservedBindingInputName
        s!"Binding input '{input.name}' is reserved for a Blueprint provider" #[record.provenance])
    else none

/-- Check complete raw producer envelopes before any materialization. -/
def authoringRecordIssues (records : Array AuthoringRecord) : Array Realizations.Diagnostic := Id.run do
  let mut issues := #[]
  let mut byId : Std.HashMap Name (Array AuthoringRecord) := {}
  for record in records do
    byId := byId.alter record.provenance.id fun bucket => some ((bucket.getD #[]).push record)
    issues := issues ++ record.bindingInputIssues
    if record.provenance.generated || record.provenance.id.isAnonymous ||
        record.provenance.moduleName.isAnonymous || record.project.isAnonymous ||
        Realizations.blank record.provenance.source || record.authored.sources.any (! ·.valid) ||
        record.authored.references.any (fun (key, doc) => !key.valid || doc.any (! ·.valid)) ||
        record.nativeGoals.any (fun (node, expected) => node.isAnonymous || expected.isAnonymous) then
      issues := issues.push (authoringIssue "invalid-authoring" "Invalid source authoring envelope" #[record.provenance])
  for (_, bucket) in byId do
    if let some first := bucket[0]? then
      if bucket.any (fun other => decide (other ≠ first)) then
        issues := issues.push (authoringIssue Realizations.DiagnosticCode.producerCollision
          "Conflicting raw authoring envelopes" (bucket.map (·.provenance)))
  return Realizations.canonical issues

/-- Every registration of one Blueprint label and its provenance. These are the
persisted inputs; the label's `NodeInventory` is assembled from them. -/
structure NodeRegistrations where
  registrations : Array SourceData.Registration := #[]
  /-- The local subset is exported; imported registrations remain evidence only. -/
  localRegistrations : Array SourceData.Registration := #[]
  /-- First module establishing the concept. An authored introduction takes precedence. -/
  ownerModule : Name := .anonymous
  contributors : Array Name := #[]
  conceptIntroducer? : Option Name := none
  authoredOwners : Array (SourceData.SourceDestination × Name) := #[]
  authoredOwnerConflict : Bool := false
deriving Inhabited, Repr

/-- Select the owner module for a label's accumulated registrations. -/
def NodeRegistrations.resolvedOwnerModule (pending : NodeRegistrations) : Name :=
  let prose := pending.authoredOwners.filter fun (destination, _) =>
    destination.realization.format == `verso || destination.realization.format == `markdown
  let owners := if prose.isEmpty then pending.authoredOwners else prose
  let modules : Array Name := owners.map Prod.snd
  (Realizations.canonical modules)[0]?.getD (pending.conceptIntroducer?.getD pending.ownerModule)

/-- Pure registration-bucket update, public for admission law proofs. -/
def NodeRegistrations.append (pending : NodeRegistrations) (incomingOwnerModule contributor : Name)
    (incoming : Array SourceData.Registration) (facts : List Record) (isLocal : Bool) : NodeRegistrations :=
  let authored := (incoming.flatMap (·.authoredDestinations)).map (·, contributor)
  let establishesConcept := SourceData.hasConceptEvidence incoming <|
    facts.any (fun fact => !fact.nativeAssociations.isEmpty || fact.priority.isSome)
  let ownerModule := if pending.ownerModule.isAnonymous && establishesConcept then incomingOwnerModule
    else pending.ownerModule
  let authoredOwnerConflict := pending.authoredOwnerConflict ||
    authored.any fun (destination, owner) =>
      pending.authoredOwners.any fun (previous, previousOwner) =>
        destination == previous && owner != previousOwner
  { pending with
    registrations := pending.registrations ++ incoming
    localRegistrations := if isLocal then pending.localRegistrations ++ incoming else pending.localRegistrations
    ownerModule
    contributors := pushUnique pending.contributors contributor
    conceptIntroducer? := if incoming.any (·.introduces) then
      (Realizations.canonical (pending.conceptIntroducer?.toArray.push contributor))[0]?
      else pending.conceptIntroducer?
    authoredOwners := authored.foldl pushUnique pending.authoredOwners
    authoredOwnerConflict }

/--
Persisted semantic state collected during elaboration.

Rendered traversal stores project from this state and add site-local facts such
as numbering, hrefs, preview ids, and HTML-cache keys. Keep those traversal
facts out of this environment extension unless they become stable semantic
data.
-/
structure State where
  /-- Compiled node information, assembled from `nodeRegistrations`. Derived, never exported. -/
  inventory : NameMap NodeInventory := {}
  /-- Next elaboration number, advanced only by accepted registrations and import replay. -/
  nextCount : Nat := 1
  /-- Every label's registrations and provenance, including rejected imports. -/
  nodeRegistrations : NameMap NodeRegistrations := {}
  /-- Configured projects indexed by the module that produced the registration. -/
  projectsByModule : NameMap (Array Name) := {}
  /-- Complete selected-fact evidence, newest first. Reverse for assembly so
  declaration presentation follows registration order, including imported evidence. -/
  factRecords : List Record := []
  /-- Current-module selected facts, newest first. Export in registration order
  without rewriting producer identity. -/
  localFactRecords : List Record := []
  /-- Labels with attribute applications in each module, in application order. -/
  blueprintAttributeLabelsByModule : NameMap AttributeLabelCatalog := {}
  /-- Current-module subset exported through the persistent extension. -/
  localBlueprintAttributeLabelsByModule : NameMap AttributeLabelCatalog := {}
  groups : NameMap String := {}
  localGroups : NameMap String := {}
  authors : NameMap AuthorInfo := {}
  localAuthors : NameMap AuthorInfo := {}
  leanNameLabels : NameMap (Array Realizations.RealizationBase) := {}
  /-- Whether `inferredUses` on `inventory` has been resolved against `leanNameLabels`. Derived, never exported. -/
  autoDepsSynced : Bool := false
  /-- Per-label set of Lean declaration names queried while deriving `inferredUses`. Derived, never exported. -/
  autoDepsVisited : NameMap NameSet := {}
  importedConflicts : Array ImportedConflict := #[]
  importedConflictsReported : Bool := false
  /-- At most one directive can be open; nested declarations are rejected. -/
  activeDirective : Option DirectiveDraft := none
  /-- Configuration belongs to this exact module and is never imported. -/
  authoringProject? : Option (Name × Name) := none
  authoringRecords : Array AuthoringRecord := #[]
  localAuthoringRecords : Array AuthoringRecord := #[]
deriving Inhabited, Repr

private def ImportedConflictKind.rank : ImportedConflictKind → Nat
  | .node => 0
  | .group => 1
  | .author => 2

def ImportedConflict.message (conflict : ImportedConflict) : String :=
  let heading := match conflict.kind with
    | .node => s!"Conflicting imported blueprint contributions for label '{conflict.label}'"
    | .group => s!"Duplicate imported blueprint group label '{conflict.label}'"
    | .author => s!"Duplicate imported blueprint author id '{conflict.label}'"
  let reasons := conflict.reasons.foldl (fun message reason => message ++ "\n" ++ reason) heading
  if conflict.modules.isEmpty then reasons else
    reasons ++ "\nContributing modules: " ++ String.intercalate ", " (conflict.modules.toList.map toString)

/-- Pure imported-conflict accumulator, public for admission law proofs. -/
def pushImportedConflict (conflicts : Array ImportedConflict)
    (kind : ImportedConflictKind) (label : Name)
    (reasons : Array String := #[]) (modules : Array Name := #[]) : Array ImportedConflict :=
  let sortModules (modules : Array Name) := modules.qsort (fun a b => a.toString < b.toString)
  if conflicts.any (fun conflict => conflict.kind == kind && conflict.label == label) then
    conflicts.map fun conflict =>
      if conflict.kind == kind && conflict.label == label then
        { conflict with
          reasons := reasons.foldl pushUnique conflict.reasons
          modules := sortModules (modules.foldl pushUnique conflict.modules) }
      else conflict
  else
    conflicts.push { kind, label, reasons, modules := sortModules modules }

/-- Pure canonical imported-conflict ordering, public for admission law proofs. -/
def sortImportedConflicts (conflicts : Array ImportedConflict) : Array ImportedConflict :=
  conflicts.qsort fun a b =>
    ImportedConflictKind.rank a.kind < ImportedConflictKind.rank b.kind ||
      (ImportedConflictKind.rank a.kind == ImportedConflictKind.rank b.kind &&
        a.label.toString < b.label.toString)

inductive Entry where
  | node (label ownerModule contributor : Name) (contributions : Array SourceData.Registration)
    (facts : List Record)
  | blueprintAttributeLabel (moduleName : Name) (label : Label)
  | group (label : Name) (header : String)
  | author (label : Name) (info : AuthorInfo)
  | authoring (record : AuthoringRecord)
deriving Inhabited, Repr

/-- Pure attribute-label catalog transition, public for admission law proofs. -/
def addBlueprintAttributeLabel
    (modules : NameMap AttributeLabelCatalog) (moduleName : Name) (label : Label) :
    NameMap AttributeLabelCatalog :=
  modules.insert moduleName <|
    (modules.getD moduleName {}).insert label

abbrev LeanAttachmentIndex := NameMap (Array Realizations.RealizationBase)

/-- Index each accepted Lean declaration under its complete pre-classification destination. -/
def addLeanDeclAttachment (index : LeanAttachmentIndex) (decl : Name)
    (base : Realizations.RealizationBase) : LeanAttachmentIndex :=
  let decl := decl.eraseMacroScopes
  index.insert decl (pushUnique (index.getD decl #[]) base)

/-- Pure accepted-attachment index transition, public for admission law proofs. -/
def addNodeLeanDeclAttachments (index : LeanAttachmentIndex) (node : NodeInventory) :
    LeanAttachmentIndex :=
  node.leanAttachments.foldl (fun acc (decl, base, _) => addLeanDeclAttachment acc decl base) index

/-- Pure node assembly transition, public for admission law proofs. -/
def assembleNode (label : Label) (pending : NodeRegistrations)
    (records : List Record) : Except (Array String) NodeInventory := do
  if pending.authoredOwnerConflict then
    throw #[s!"Label {label} was independently introduced by authored contributions"]
  -- Imported and local registrations can both be extended before capture.
  let assembled ← NodeAssembly.assemble label pending.registrations records (complete := false)
  return { assembled.node with
    ownerModule := pending.resolvedOwnerModule
    modules := pending.contributors }

/-- Pure accepted-node installation transition, public for admission law proofs. -/
def State.installNode (state : State) (label : Label) (node : NodeInventory) : State :=
  { state with
    inventory := state.inventory.insert label node
    nextCount := max state.nextCount (node.count + 1)
    leanNameLabels := addNodeLeanDeclAttachments state.leanNameLabels node }

/-- Pure selected-fact insertion transition, public for admission law proofs. -/
def insertFacts (facts records : List Record) : List Record :=
  facts.foldl (fun records record => collector.insert record records) records

private def State.recordProjects (state : State) (moduleName : Name)
    (registrations : Array SourceData.Registration) : State :=
  let projects := registrations.filterMap (·.configuredProject)
  if projects.isEmpty then state else
    let known := projects.foldl pushUnique (state.projectsByModule.getD moduleName #[])
    { state with projectsByModule := state.projectsByModule.insert moduleName known }

/-- An imported module contributes a fallback project only within the root Lake package. -/
def State.rootProjects (state : State) (env : Lean.Environment) : Array Name :=
  state.projectsByModule.toArray.flatMap fun (moduleName, projects) =>
    if moduleName == env.mainModule || (env.getModulePackage?.isSome &&
        (env.getModuleIdx? moduleName).bind env.getModulePackageByIdx? == env.getModulePackage?) then
      projects
    else #[]

/-- Assemble all ordinary stores before publishing any of them. -/
def State.addNode (state : State) (label : Label) (moduleName : Name)
    (incoming : SourceData.Registration) (facts : List Record) : Except (Array String) (State × NodeInventory) := do
  let previous := state.nodeRegistrations.getD label {}
  let pending := previous.append moduleName moduleName #[incoming] facts true
  let records := insertFacts facts state.factRecords
  let node ← assembleNode label pending records.reverse
  return ({ (state.installNode label node).recordProjects moduleName #[incoming] with
    nodeRegistrations := state.nodeRegistrations.insert label pending
    factRecords := records
    localFactRecords := insertFacts facts state.localFactRecords }, node)

/-- Resolve every imported label against the complete decoded evidence set. -/
def State.reassembleImported (state : State) : State := Id.run do
  let mut assembled := { state with
    inventory := {}, leanNameLabels := {}, nextCount := 1
    autoDepsSynced := false, autoDepsVisited := {} }
  let records := state.factRecords.reverse
  for (label, pending) in state.nodeRegistrations.toArray do
    match assembleNode label pending records with
    | .ok node => assembled := assembled.installNode label node
    | .error reasons =>
      let conflicts := pushImportedConflict assembled.importedConflicts .node label reasons pending.contributors
      assembled := { assembled with importedConflicts := conflicts }
  return { assembled with importedConflicts := sortImportedConflicts assembled.importedConflicts }

/-- Decode imports as raw evidence; resolution and node diagnostics happen once below. -/
def State.collectImportedEntry (state : State) : Entry → State
  | .authoring record => { state with authoringRecords := state.authoringRecords.push record }
  | .node label ownerModule contributor contributions facts =>
    let pending := (state.nodeRegistrations.getD label {}).append ownerModule contributor contributions facts false
    let records := insertFacts facts state.factRecords
    { state.recordProjects contributor contributions with
      nodeRegistrations := state.nodeRegistrations.insert label pending
      factRecords := records
      }
  | .blueprintAttributeLabel moduleName label =>
    { state with
      blueprintAttributeLabelsByModule :=
        addBlueprintAttributeLabel state.blueprintAttributeLabelsByModule moduleName label }
  | .group label header =>
    if state.groups.contains label then
      { state with importedConflicts := pushImportedConflict state.importedConflicts .group label }
    else
      { state with groups := state.groups.insert label header }
  | .author label info =>
    if state.authors.contains label then
      { state with importedConflicts := pushImportedConflict state.importedConflicts .author label }
    else
      { state with authors := state.authors.insert label info }

/-- Pure, total export of current-module entries, retaining each label's owner module. -/
def State.exportEntries (mainModule : Name) (state : State) : Array Entry :=
  let nodeEntries := state.nodeRegistrations.toArray.filterMap fun (name, pending) =>
    if pending.localRegistrations.isEmpty then none
    else
      let facts := (state.localFactRecords.filter (fun record => record.label == name)).reverse
      some <| Entry.node name pending.resolvedOwnerModule mainModule pending.localRegistrations facts
  let attributeLabelEntries :=
    state.localBlueprintAttributeLabelsByModule.toArray.flatMap fun (moduleName, labels) =>
      labels.labels.map (Entry.blueprintAttributeLabel moduleName)
  let groupEntries := state.localGroups.toArray.map fun (label, header) =>
    Entry.group label header
  let authorEntries := state.localAuthors.toArray.map fun (label, info) =>
    Entry.author label info
  nodeEntries ++ attributeLabelEntries ++ groupEntries ++ authorEntries ++
    state.localAuthoringRecords.map Entry.authoring

initialize informalExt : PersistentEnvExtension Entry Empty State ←
  registerPersistentEnvExtension {
    mkInitial := pure {}
    addEntryFn _ impossible := nomatch impossible
    addImportedFn entries := do
      let state := entries.foldl (init := ({} : State)) fun state entries =>
        entries.foldl (init := state) fun state entry => state.collectImportedEntry entry
      pure state.reassembleImported
    -- Export only local contributions, retaining the original label's module.
    exportEntriesFnEx env := fun state =>
      OLeanEntries.uniform (state.exportEntries env.mainModule)
  }

section EnvOps

variable [Monad m] [MonadEnv m] [MonadLog m] [AddMessageContext m] [MonadOptions m]

def modify (f : State -> State) : m Unit :=
  modifyEnv (informalExt.modifyState · f)

def modifyM (f : State -> m State) : m Unit := do
  let st := informalExt.getState (← getEnv)
  let st ← f st
  modifyEnv (informalExt.setState · st)

def stagedAuthoring : CoreM (Array AuthoringRecord) :=
  return (informalExt.getState (← getEnv)).authoringRecords

def configureAuthoringProject (project : Name) : CoreM (Except (Array Realizations.Diagnostic) Unit) := do
  let moduleName ← getMainModule
  let before := informalExt.getState (← getEnv)
  if project.isAnonymous || moduleName.isAnonymous then
    return .error #[authoringIssue "missing-project" "An explicit nonempty logical project is required"]
  if before.authoringProject?.any (fun (owner, value) => owner == moduleName && value != project) then
    return .error #[authoringIssue "project-conflict" "This module already selected a different project"]
  modify fun state => { state with authoringProject? := some (moduleName, project) }
  return .ok ()

/-- The module-local override takes precedence over the Lake or command option. -/
def sourceProject? [Monad n] [MonadEnv n] [MonadOptions n] : n (Option Name) := do
  let moduleName ← getMainModule
  let state := informalExt.getState (← getEnv)
  if let some (owner, project) := state.authoringProject? then
    if owner == moduleName then return some project
  return configuredProject (← getOptions)

/-- Resolve context at the producing site, never from an importing query. -/
def sourceProject : CoreM Name := do
  let some project ← sourceProject?
    | throwError "Blueprint sources require an explicit canonical 'verso.blueprint.project' option; set 'leanOptions := #[⟨`weak.verso.blueprint.project, \"<ProjectName>\"⟩]' in 'lakefile.lean' (or 'set_option verso.blueprint.project \"<ProjectName>\"')"
  return project

/-- Reuse a producer's native contract and object namespace (`@[blueprint]` or
compiled inline Lean fence); new directive attachments belong to `sourceProject`. -/
def nativeOwner (label declaration : Name) : CoreM (Realizations.RealizationBase × Realizations.Context) := do
  let env ← getEnv
  let node := (informalExt.getState env).inventory.get? label
  let owners : Array (Realizations.RealizationBase × Realizations.Context) :=
    node.toArray.flatMap fun node =>
      let attrs := node.nativeAssociations.filterMap fun association =>
        if association.reference.present && association.reference.origin == .blueprintAttr &&
            association.reference.canonical == declaration then
          some (association.realization, association.context)
        else none
      let inline := node.sources.filterMap fun source =>
        match source.payload with
        | .leanInline code =>
          if code.definedDeclNames.contains declaration then
            some (source.destination.realization, source.context)
          else none
        | _ => none
      attrs ++ inline
  match owners.toList.eraseDups with
  | [(base, context)] => return (base, context)
  | [] =>
    let project ← sourceProject
    return (⟨label, project, `lean⟩, Realizations.Context.forSystem `lean project)
  | _ => throwError "Label {label} has several native owners for '{declaration}'"

/-- Capture the owning source identity at production time. Missing ranges stay
explicit; no reader/provider runs before the owning module has finished building.
Pass `role := none` only for compiled Lean payloads, whose roles are checked. -/
def sourceAt (node origin : Name) (role : Option Name) (system : Option Name) (format : Name)
    (payload : SourceData.ProviderPayload) (ref : Syntax) : CoreM SourceData.SourceSelection := do
  let context : Realizations.Context := ⟨system, ← sourceProject⟩
  let location ← SourceLocation.ofSyntax? ref
  return {
    destination := ⟨⟨node, origin, format⟩, role⟩
    document := ⟨context, SourceData.modulePath (← getMainModule)⟩
    source := match location with
      | some location => .found location
      | none => .unavailable "Original source range unavailable at registration"
    payload }

/-- Pure authoring-record staging transition, public for admission law proofs. -/
def State.planAuthoring (state : State) (record : AuthoringRecord) :
    Except (Array Realizations.Diagnostic) State := do
  let issues := authoringRecordIssues (state.authoringRecords.push record)
  unless issues.isEmpty do throw issues
  if state.authoringRecords.any (fun previous => decide (previous = record)) then return state
  return { state with
    authoringRecords := state.authoringRecords.push record
    localAuthoringRecords := state.localAuthoringRecords.push record }

private def stageAuthoring (id : Name) (authored : AuthoredBatch)
    (nativeGoals : Array (Name × Name)) : CoreM (Except (Array Realizations.Diagnostic) Unit) := do
  let moduleName ← getMainModule
  let before := informalExt.getState (← getEnv)
  let some (owner, project) := before.authoringProject?
    | return .error #[authoringIssue "missing-project" "Configure this authoring module explicitly"]
  unless owner == moduleName && !id.isAnonymous do
    return .error #[authoringIssue "invalid-authoring" "Missing current-module configuration or site identity"]
  let provenance : Realizations.Provenance := {
    id := authoringId #[nameIdentity moduleName, toJson "authored", nameIdentity id]
    moduleName, source := SourceData.modulePath moduleName }
  match before.planAuthoring { provenance, project, authored, nativeGoals } with
  | .error issues => return .error issues
  | .ok candidate =>
    modify fun _ => candidate
    return .ok ()

def stageAuthored (id : Name) (batch : AuthoredBatch) : CoreM (Except (Array Realizations.Diagnostic) Unit) :=
  stageAuthoring id batch #[]

def stageNativeExpectation (id node expectedProposition : Name) :
    CoreM (Except (Array Realizations.Diagnostic) Unit) :=
  stageAuthoring id {} #[(node, expectedProposition)]

/-- Pure attribute-label recording transition, public for admission law proofs. -/
def State.recordAttributeLabel (state : State) (moduleName : Name) (label : Label) : State :=
  let label := label.eraseMacroScopes
  { state with
    blueprintAttributeLabelsByModule :=
      addBlueprintAttributeLabel state.blueprintAttributeLabelsByModule moduleName label
    localBlueprintAttributeLabelsByModule :=
      addBlueprintAttributeLabel state.localBlueprintAttributeLabelsByModule moduleName label }

/-- Labels contributed by attributes applied in this exact module, in application order. -/
def blueprintAttributeLabelsForModule (moduleName : Name) : m (Array Label) := do
  return ((informalExt.getState (← getEnv)).blueprintAttributeLabelsByModule.getD moduleName {}).labels

def importedConflicts : m (Array ImportedConflict) := do
  return (informalExt.getState (← getEnv)).importedConflicts

def reportImportedConflicts : m Unit := do
  modifyM fun state => do
    if state.importedConflictsReported || state.importedConflicts.isEmpty then
      return state
    for conflict in state.importedConflicts do
      logError conflict.message
    return { state with importedConflictsReported := true }

private def hasErrorsSince [MonadLiftT CoreM m] (messageCount : Nat) : m Bool := do
  let messages := (← liftM Core.getMessageLog).reportedPlusUnreported
  return (messages.toArray.extract messageCount messages.size).any (·.severity == .error)

/-- Derive effective `uses` and `planning` for every node with persisted
`autoDeps` against the complete current `leanNameLabels`, without mutating the
environment extension. -/
def State.resolveAutoDepsM [Monad m] (checkSystem : m Unit) (env : Environment) (state : State) : m State := do
  let attachmentsFor (decl : Name) : Array Realizations.RealizationBase :=
    state.leanNameLabels.getD decl.eraseMacroScopes #[]
  let mut inventory := state.inventory
  let mut autoDepsVisited : NameMap NameSet := {}
  for (label, node) in state.inventory.toArray do
    if !node.autoDeps.isEmpty then
      let resolved ←
        DependencyAnalysis.resolveSpecsWithM checkSystem env attachmentsFor node.autoDeps
      inventory := inventory.insert label { node with
        uses := resolved.uses ++ node.authoredUses
        planning := node.authoredPlanning ++ resolved.planning }
      autoDepsVisited := autoDepsVisited.insert label resolved.queried
  return { state with inventory, autoDepsVisited, autoDepsSynced := true }

def State.resolveAutoDeps (env : Environment) (state : State) : State :=
  Id.run <| state.resolveAutoDepsM (pure ()) env

/-- Incrementally refresh derived automatic uses after committing `label`.
On the first commit in a module (`!after.autoDepsSynced`), resolves every node
with persisted `autoDeps` in a single pass; on subsequent commits, recomputes
only `label` and nodes whose tracked dependency walk consulted a declaration
whose attachment list changed. Rejects the commit if any derived automatic use
conflicts with an equal-authority authored use. -/
private def State.refreshAutoDepsAfterCommit (env : Environment) (before after : State)
    (label : Label) (node : NodeInventory) : Except (Array String) (State × NodeInventory) := do
  let attachmentsFor (decl : Name) : Array Realizations.RealizationBase :=
    after.leanNameLabels.getD decl.eraseMacroScopes #[]
  let changedDecls := (node.leanAttachments.map (·.1.eraseMacroScopes)).foldl (init := #[]) fun acc decl =>
    if before.leanNameLabels.getD decl #[] != after.leanNameLabels.getD decl #[] && !acc.contains decl then
      acc.push decl
    else acc
  let checkCommittedUses (targetNode : NodeInventory) (resolvedUses : Array Realizations.AuthoredUse) :
      Except (Array String) (Array Realizations.AuthoredUse) :=
    let previousAuthored := (before.inventory.get? label).map (·.authoredUses) |>.getD #[]
    let incomingAuthored := targetNode.authoredUses.extract previousAuthored.size targetNode.authoredUses.size
    let (_, conflicts) := (NodeAssembly.mergeUses label (previousAuthored ++ resolvedUses) incomingAuthored).run #[]
    if conflicts.isEmpty then .ok (resolvedUses ++ targetNode.authoredUses) else .error conflicts
  let checkAffectedUses (targetLabel : Label) (targetNode : NodeInventory)
      (resolvedUses : Array Realizations.AuthoredUse) :
      Except (Array String) (Array Realizations.AuthoredUse) :=
    let (_, conflicts) := (NodeAssembly.mergeUses targetLabel targetNode.authoredUses resolvedUses).run #[]
    if conflicts.isEmpty then .ok (resolvedUses ++ targetNode.authoredUses) else .error conflicts
  if !after.autoDepsSynced then
    let mut inventory := after.inventory
    let mut autoDepsVisited : NameMap NameSet := {}
    let mut committedNode := node
    for (targetLabel, targetNode) in after.inventory.toArray do
      if !targetNode.autoDeps.isEmpty then
        let resolved :=
          DependencyAnalysis.resolveSpecsWith env attachmentsFor targetNode.autoDeps
        let uses ←
          if targetLabel == label then
            checkCommittedUses targetNode resolved.uses
          else if !changedDecls.isEmpty && changedDecls.any resolved.queried.contains then
            checkAffectedUses targetLabel targetNode resolved.uses
          else
            pure (resolved.uses ++ targetNode.authoredUses)
        let updated := { targetNode with
          uses
          planning := targetNode.authoredPlanning ++ resolved.planning }
        inventory := inventory.insert targetLabel updated
        autoDepsVisited := autoDepsVisited.insert targetLabel resolved.queried
        if targetLabel == label then
          committedNode := updated
      else if targetLabel == label then
        let uses ← checkCommittedUses targetNode #[]
        committedNode := { targetNode with uses }
        inventory := inventory.insert label committedNode
    return ({ after with inventory, autoDepsVisited, autoDepsSynced := true }, committedNode)
  let mut inventory := after.inventory
  let mut autoDepsVisited := after.autoDepsVisited
  let mut committedNode := node
  if !node.autoDeps.isEmpty then
    let resolved :=
      DependencyAnalysis.resolveSpecsWith env attachmentsFor node.autoDeps
    let uses ← checkCommittedUses node resolved.uses
    committedNode := { node with
      uses
      planning := node.authoredPlanning ++ resolved.planning }
    inventory := inventory.insert label committedNode
    autoDepsVisited := autoDepsVisited.insert label resolved.queried
  else
    let uses ← checkCommittedUses node #[]
    committedNode := { node with uses }
    inventory := inventory.insert label committedNode
    autoDepsVisited := autoDepsVisited.erase label
  if !changedDecls.isEmpty then
    for (otherLabel, otherNode) in after.inventory.toArray do
      if otherLabel != label && !otherNode.autoDeps.isEmpty then
        let affected := match autoDepsVisited.get? otherLabel with
          | some visited => changedDecls.any visited.contains
          | none => true
        if affected then
          let resolved :=
            DependencyAnalysis.resolveSpecsWith env attachmentsFor otherNode.autoDeps
          let uses ← checkAffectedUses otherLabel otherNode resolved.uses
          inventory := inventory.insert otherLabel { otherNode with
            uses
            planning := otherNode.authoredPlanning ++ resolved.planning }
          autoDepsVisited := autoDepsVisited.insert otherLabel resolved.queried
  return ({ after with inventory, autoDepsVisited, autoDepsSynced := true }, committedNode)

/-- Read the Blueprint state with all persisted `autoDeps` resolved against the
complete final association inventory, without mutating `informalExt`. Runs with
Lean heartbeat/cancellation checks in `CoreM`. -/
def resolvedState : CoreM State := do
  let env ← getEnv
  let state := informalExt.getState env
  if state.autoDepsSynced then
    return state
  else
    state.resolveAutoDepsM (Core.checkSystem "Blueprint dependency inference") env

/-- Publish a complete node registration, including the module catalog for an
attribute. An attribute cannot publish after reporting a newly found import conflict. -/
private def commitContribution (label : Label) (contribution : SourceData.Registration)
    (facts : List Record) (attributeGuard : Option (m Bool) := none) : m (Option NodeInventory) := do
  let contribution := { contribution with
    configuredProject := contribution.configuredProject <|> (← sourceProject?) }
  reportImportedConflicts
  let mainModule ← getMainModule
  let env ← getEnv
  let before := informalExt.getState env
  match before.addNode label mainModule contribution facts with
  | .ok (after, node) =>
    let mut state := after
    if let some mayPublish := attributeGuard then
      unless ← mayPublish do return none
      state := state.recordAttributeLabel mainModule label
    match State.refreshAutoDepsAfterCommit env before state label node with
    | .ok (resolved, node) =>
      modify fun _ => resolved
      return some node
    | .error reasons =>
      for reason in reasons do logError reason
      return none
  | .error reasons =>
    for reason in reasons do logError reason
    return none

/-- Register a node payload under an explicit label. -/
def contribute (label : Label) (contribution : SourceData.Registration) : m (Option NodeInventory) :=
  commitContribution label contribution []

/-- Register a producer-identified selected record with a node payload. -/
def contributeRecord (fact : Record) (contribution : SourceData.Registration) :
    m (Option NodeInventory) :=
  commitContribution fact.label contribution [fact]

/-- Admit an ordinary attribute association and export its catalog entry together. -/
def contributeAttribute (fact : Record) (payload : SourceData.Registration) : CoreM (Option NodeInventory) := do
  let messageCount := (← Core.getMessageLog).reportedPlusUnreported.size
  commitContribution fact.label payload [fact]
    (some (do return !(← hasErrorsSince messageCount)))

def checkLabelAndNesting [MonadLiftT CoreM m] (label : Label) (kind : Data.InProgressKind)
    (incomingHasAuthoredBody : Bool := true) : m Bool := do
  let { inventory, activeDirective, .. } := informalExt.getState (← getEnv)
  match (kind, inventory.get? label, activeDirective.isNone) with
  | (.statement _, none, true) => return true
  | (.statement _, some node, true) =>
    if !incomingHasAuthoredBody then
      return true
    let project ← liftM (m := CoreM) sourceProject
    if !node.hasProseBodyAt project `verso `statement then
      return true
    else do
      logError m!"Label {label} already defined"
      return false
  | (.proof, some node, true) =>
    let occupied ← if incomingHasAuthoredBody then
      pure (node.hasProseBodyAt (← liftM (m := CoreM) sourceProject) `verso `proof)
      else pure false
    if occupied then
      logError m!"Label {label} already has a proof"
      return false
    else if !node.kindIsExplicit && !node.hasStatementBody && (node.defaultProseView `statement).isNone then
      logError m!"Cannot add proof for {label}: statement/dependencies are missing"
      return false
    else
      return true
  | (.proof, none, true) =>
    logError m!"Cannot find proof for label {label}"
    return false
  | (_, _, false) =>
    logError m!"Cannot declare nested definitions"
    return false

private def DirectiveDraft.toRegistration (current : DirectiveDraft) (count : Nat) (ref : Syntax)
    (blocks : Array (Verso.Doc.Block Verso.Genre.Manual)) (sourceText : Option String) :
    CoreM SourceData.Registration := do
  let mut sources : Array SourceData.SourceSelection := #[]
  let mut planning := #[]
  let authored ← if !blocks.isEmpty then do
    let source ← sourceAt current.label (← sourceProject) (some current.role) none `verso
      (.prose { sourceText, blocks }) ref
    sources := sources.push source
    pure source.roleKey?
  else pure none
  let adopted ← if let some (selection, format) := current.adoption then do
    let origin := (← nativeOwner current.label selection.canonical).1.origin
    let source ← sourceAt current.label origin (some current.role) none (Realizations.docstringFormat format)
      (.attachedDocstring selection) ref
    sources := sources.push source
    pure source.roleKey?
  else pure none
  let mut owner := authored <|> adopted
  if owner.isNone && (current.role == `proof || !current.metadataUses.isEmpty) then
    let project ← sourceProject
    let key : Realizations.RealizationKey := ⟨current.label, project, `verso, current.role⟩
    planning := planning.push (key, Realizations.Context.prose project)
    owner := some key
  let demand := if current.role == `proof then Realizations.UseDemand.complete else .statement
  return {
    toNodeContribution := { current.toNodeContribution with count := if current.kind.isSome then count else 0 }
    introduces := current.kind.isSome
    sources, planning
    uses := current.uses ++ owner.toArray.flatMap (fun key => SourceData.usesFor key demand current.metadataUses)
    autoDeps := current.autoDeps }

private def DirectiveDraft.selectedFact? (current : DirectiveDraft) (ref : Syntax) : CoreM (Option Record) := do
  let externalRefs := current.externalRefs
  if externalRefs.isEmpty && current.priority.isNone then
    return none
  let some position := ref.getPos?
    | throwError "Blueprint selected contributions require a stable source position"
  let source ← Data.SourceLocation.ofSyntax? ref
  let associations ← externalRefs.mapM fun reference => do
    let (realization, context) ← nativeOwner current.label reference.canonical
    return { realization, context, placement := current.role, reference : SourceData.NativeAssociation }
  return some {
    id := {
      moduleName := ← getMainModule
      producer := `blueprint.directive
      subject := current.label
      site := position.byteIdx
      slot := 0 }
    label := current.label
    nativeAssociations := associations
    priority := current.priority
    source }

private def withRegistrationTransaction [MonadExceptOf Exception m] [MonadLiftT CoreM m]
    (action : m (Option α)) : m (Option α) := do
  let before := informalExt.getState (← getEnv)
  let result ← try action catch exception =>
    modify fun _ => before
    throw exception
  if result.isNone then modify fun _ => before
  return result

/-- Publish an elaborated Lean fence only after its recovered command state has
reported no errors. Roll back every Blueprint registration from the fence on
failure while retaining the Lean messages and recovered environment. -/
def withCodeRegistration [MonadExceptOf Exception m] [MonadLiftT CoreM m]
    (elaborate : m α) (register : α → m (Option β)) : m (Option β) := do
  reportImportedConflicts
  withRegistrationTransaction do
    let messageCount := (← liftM Core.getMessageLog).reportedPlusUnreported.size
    let value ← elaborate
    if ← hasErrorsSince messageCount then return none
    let result ← register value
    if ← hasErrorsSince messageCount then return none
    return result

/--
Elaborate and register one directive as a scoped Blueprint-state transaction.
Body registrations are visible during elaboration, but rejection, logged errors,
or exceptions restore all Blueprint stores. Other Lean environment changes and
messages are retained. Every exit restores the enclosing directive scope.
-/
def withDirective [MonadExceptOf Exception m] [MonadLiftT CoreM m]
    (prepare : m DirectiveDraft) (ref : Syntax)
    (body : m (DirectiveBodyOutput α)) :
    m (Option (α × Nat)) := do
  reportImportedConflicts
  withRegistrationTransaction do
    let messageCount := (← liftM Core.getMessageLog).reportedPlusUnreported.size
    let frame ← prepare
    let kind := frame.kind.map InProgressKind.statement |>.getD .proof
    if (← hasErrorsSince messageCount) ||
        !(← checkLabelAndNesting frame.label kind frame.hasAuthoredBody) then return none
    modify fun state => { state with activeDirective := some frame }
    let output ← body
    if ← hasErrorsSince messageCount then return none
    let state := informalExt.getState (← getEnv)
    let some current := state.activeDirective
      | logError "Internal error: Blueprint directive scope was closed during elaboration"; return none
    let contribution ← liftM <|
      current.toRegistration state.nextCount ref output.blocks output.sourceText
    let fact? ← liftM <| current.selectedFact? ref
    let some node ← commitContribution frame.label contribution fact?.toList | return none
    modify fun state => { state with activeDirective := none }
    return some (output.value, node.count)

def addUse (stx : Syntax) (useRef : UseRef) : m Unit := do
  match (informalExt.getState (← getEnv)).activeDirective with
  | none => logErrorAt stx m!"uses declaration outside an informal environment"
  | some current =>
    modify fun state =>
      { state with activeDirective := some { current with metadataUses := current.metadataUses.push useRef } }

def getNodeInventory? (label : Label) : m (Option NodeInventory) := do
  let env ← getEnv
  let state := informalExt.getState env
  match state.inventory.get? label with
  | none => return none
  | some node =>
    if state.autoDepsSynced || node.autoDeps.isEmpty then
      return some node
    else
      let attachmentsFor (decl : Name) : Array Realizations.RealizationBase :=
        state.leanNameLabels.getD decl.eraseMacroScopes #[]
      let resolved := DependencyAnalysis.resolveSpecsWith env attachmentsFor node.autoDeps
      return some { node with
        uses := resolved.uses ++ node.authoredUses
        planning := node.authoredPlanning ++ resolved.planning }

def attachmentsForLeanDecl (decl : Name) : m (Array Realizations.RealizationBase) := do
  return (informalExt.getState (← getEnv)).leanNameLabels.getD decl.eraseMacroScopes #[]

def registerGroup (label : Label) (header : String) : m Unit := do
  reportImportedConflicts
  let header := header.trimAscii.toString
  modifyM fun state => do
    match state.groups.get? label with
    | none =>
      return {
        state with
        groups := state.groups.insert label header
        localGroups := state.localGroups.insert label header
      }
    | some currentHeader =>
      if currentHeader = header then
        logWarning m!"Group {label} is declared multiple times with the same header; keeping '{currentHeader}'"
      else
        logError m!"Group {label} has conflicting headers: existing '{currentHeader}', new '{header}'"
      return state

def getAuthor? (label : AuthorId) : m (Option AuthorInfo) := do
  return (informalExt.getState (← getEnv)).authors.get? label

def registerAuthor (label : AuthorId) (info : AuthorInfo) : m Unit := do
  reportImportedConflicts
  let info := {
    info with
      displayName := info.displayName.trimAscii.toString
      url := info.url.map (·.trimAscii.toString)
      imageUrl := info.imageUrl.map (·.trimAscii.toString)
  }
  modifyM fun state => do
    match state.authors.get? label with
    | none =>
      return {
        state with
        authors := state.authors.insert label info
        localAuthors := state.localAuthors.insert label info
      }
    | some currentInfo =>
      if currentInfo = info then
        logWarning m!"Author {label} is declared multiple times with the same metadata; keeping '{currentInfo.displayName}'"
      else
        logError m!"Author {label} has conflicting metadata definitions"
      return state

end EnvOps
