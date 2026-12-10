/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Environment
import VersoBlueprint.ExternalModuleSource
import VersoBlueprint.Realizations.NativeSource
import VersoBlueprint.Realizations.Projection
import VersoBlueprint.Realizations.Report
import VersoBlueprint.Realizations.Frontier

/-! Capture ordinary, keyed Blueprint sources after their owning modules have
been built. Raw registrations remain the only persistent store. This boundary
collects the complete model, admits it, binds fresh checks to that same snapshot,
and admits the final result. A failed admission never returns a partial registry.
-/

namespace Informal.Realizations.Capture

open Lean Meta Elab Term Validation Translations SourceData

abbrev CaptureM := ExceptT (Array Diagnostic) TermElabM

private def reject [Monad m] (code subject message : String) (provenance : Array Provenance := #[]) : ExceptT (Array Diagnostic) m α :=
  ExceptT.mk (pure (.error #[{ code, subject, message, provenance := canonical provenance }]))

private def one [Monad m] (result : Except Diagnostic α) : ExceptT (Array Diagnostic) m α :=
  ExceptT.mk (pure (result.mapError (fun issue => #[issue])))

private def full [Monad m] (result : Except (Array Diagnostic) α) : ExceptT (Array Diagnostic) m α :=
  ExceptT.mk (pure result)

/-- The collector is one producer, with unambiguous typed boundaries for each
semantic slot. Query module/options and registration order are not identities. -/
private def contribution (family : Name) (key : Json) (value : α) : Contribution α :=
  { provenance := {
      id := Name.mkSimple (toJson (Vir.nameKey family, key)).compress
      moduleName := `VersoBlueprint.Realizations.Capture
      source := "ordinary Blueprint source collection", generated := true }, value }

private def authoredContribution (provenance : Provenance) (family : Name) (index : Nat) (value : α) : Contribution α :=
  { provenance := { provenance with
      id := Name.mkSimple (toJson (Vir.nameKey provenance.id, Vir.nameKey family, index)).compress
      generated := false }, value }

/-- The exact authored source, resolved destinations, and any scoped failure. -/
structure SelectedUse where
  use : AuthoredUse
  sourceContext : Context
  targets : Array RealizationKey := #[]
  requirements : Array RequirementKey := #[]
  diagnostic : Option Diagnostic := none
  deriving Repr, Inhabited

def SelectedUse.source (edge : SelectedUse) : Name := edge.use.source.node

def SelectedUse.sourceOrigin (edge : SelectedUse) : Option Name := some edge.use.source.origin

def SelectedUse.context (edge : SelectedUse) : Option Context := some edge.sourceContext

def SelectedUse.axis (edge : SelectedUse) : Name := edge.use.sourceAxis

def SelectedUse.reference (edge : SelectedUse) : Data.UseRef := edge.use.reference

def SelectedUse.selected (edge : SelectedUse) : Except Diagnostic (Array RequirementKey) :=
  match edge.diagnostic with
  | none => .ok edge.requirements
  | some issue => .error issue

def SelectedUse.effectiveTargetOrigin (edge : SelectedUse) : Option Name :=
  some (match edge.use.target with
    | .bare .. => edge.use.source.origin
    | .reachedBase base _ => base.origin
    | .exact key => key.origin)

def SelectedUse.bindingData (edge : SelectedUse) : Json :=
  BindingEncoding.selectedUse edge.use.source.base (some edge.use.source.role) edge.sourceContext
    edge.axis edge.use.target edge.use.origin edge.use.intent edge.selected

/-- Provider errors retain their request's identity independently of the
human-readable diagnostic subject, which may name a transitive dependency.
Shared authored documents are associated after complete model collection. -/
structure SourceDiagnostics where
  nodes : Array (Name × Diagnostic) := #[]
  documents : Array (DocumentKey × Diagnostic) := #[]
  deriving Repr, BEq

private def SourceDiagnostics.addNode (diagnostics : SourceDiagnostics) (label : Name)
    (issues : Array Diagnostic) : SourceDiagnostics :=
  { diagnostics with nodes := diagnostics.nodes ++ issues.map (label, ·) }

private def canonicalDiagnostics [Ord α] [BEq α] (issues : Array (α × Diagnostic)) :
    Array (α × Diagnostic) :=
  letI : Ord (α × Diagnostic) := ⟨fun a b => (compare a.1 b.1).then (compare a.2 b.2)⟩
  canonical issues

structure Snapshot where
  registry : Registry
  uses : Array SelectedUse
  private usesByNode : Std.HashMap Name (Array SelectedUse) := {}
  private ordinaryByNode : Std.HashMap Name (Array Realization) := {}
  private ordinaryKeys : Std.HashSet RealizationKey := {}
  policyOwners : Std.HashMap TranslationKey Policies.Obligation := {}
  private destinationRoles : Policies.DestinationRoles := {}
  private checkedByObject : Std.HashMap ObjectKey NativeLean.CheckedDeclaration := {}
  hiddenUseSources : Std.HashSet RealizationKey := {}
  /-- Verified own docstring selections, including those without canonical review content. -/
  docstringBlocks : Std.HashMap DocumentKey PreparedBlocks := {}
  /-- Source/provider diagnostics are distinct from native proof outcomes. -/
  sourceDiagnostics : SourceDiagnostics := {}
  /-- Fresh native classification for inventory only; Registry remains completion authority. -/
  nativeChecks : Array NativeLean.CheckedDeclaration := #[]

/-- Index the exact edges for both node-local queries and batched projections. -/
def Snapshot.withUses (snapshot : Snapshot) (uses : Array SelectedUse) : Snapshot :=
  { snapshot with
    uses
    usesByNode := uses.foldl (init := {}) fun out edge =>
      out.alter edge.source fun found => some ((found.getD #[]).push edge) }

/-- Display requires verification of this exact selection in the current capture. -/
def Snapshot.verifiedDocstringBlocks? (snapshot : Snapshot) (key : DocumentKey) : Option PreparedBlocks :=
  snapshot.docstringBlocks[key]?

/-- Prepare the traversal index in canonical selection order. -/
def Snapshot.renderDocstringBlocks (snapshot : Snapshot) : RenderDocstrings :=
  let keys := canonical (snapshot.docstringBlocks.toArray.map (·.1))
  RenderDocstrings.ofSelections <| keys.filterMap fun key =>
    snapshot.docstringBlocks[key]?.map (docstringBlockKey key, ·)

/-- The concept graph omits dependencies owned by a non-default docstring. -/
def Snapshot.defaultVisibleUses (snapshot : Snapshot) (label : Name) : Array SelectedUse :=
  (snapshot.usesByNode[label]?.getD #[]).filter fun use => !snapshot.hiddenUseSources.contains use.use.source

def Snapshot.defaultGraphUses (snapshot : Snapshot) (label axis : Name) : Array Data.UseRef :=
  ((snapshot.defaultVisibleUses label).filter fun use =>
    use.axis == axis && use.use.target.node != label).map (·.reference)

/-- Aggregate provider errors, including authored documents not used by a node.
This is a view of the scoped errors, not a separately maintained inventory. -/
def Snapshot.diagnostics (snapshot : Snapshot) : Array Diagnostic :=
  canonical (snapshot.sourceDiagnostics.nodes.map (·.2) ++ snapshot.sourceDiagnostics.documents.map (·.2))

private def ordinaryNativeByNode (input : Input) : Std.HashMap Name (Array Realization) :=
  input.realizations.foldl (init := {}) fun out record =>
    if record.isOrdinaryNativeRealization && !record.value.isPlanned then
      out.alter record.value.key.node fun found => some ((found.getD #[]).push record.value)
    else out

/-- Look up a declaration in the selected ordinary models. A node-level request
without an object must select a singleton realization. An exact dependency can
select a member of an ordinary realization with multiple declarations. -/
private def exactNativeOwners (models : Array Realization) (context : Context) (role : NativeLean.NativeRole)
    (object : Option ObjectKey) : Array (Realization × Declaration) :=
  models.filterMap fun model => do
    guard (model.context == context && model.key.role == role.toName)
    let declaration ← match object with
      | some object => model.declaration? object
      | none => match model.declarations with
        | #[declaration] => some declaration
        | _ => none
    guard (declaration.object.context == context && declaration.projection == role.projection)
    return (model, declaration)

/-- The ordinary source producer's native models, derived from the admitted
contributions. Full authored alternatives remain available in `registry`. -/
def Snapshot.nativeRealizationsFor (snapshot : Snapshot) (label : Name) : Array Realization :=
  snapshot.ordinaryByNode[label]?.getD #[]

/-- One declaration's ordinary native check slot, including unclassified
fallback declarations that have no matching required contract. -/
structure NativeCheckContract where
  realization : RealizationKey
  role : Name
  object : ObjectKey
  required : Option (RequirementKey × NativeLean.NativeRole)

/-- Find the required native check for each declaration in the selected ordinary
native realizations of a label. -/
def Snapshot.nativeCheckContracts (snapshot : Snapshot) (models : Array Realization) :
    Array NativeCheckContract :=
  models.flatMap fun model => model.declarations.map fun declaration =>
    let key : RequirementKey := ⟨.declaration model.key declaration.object, model.key.role⟩
    let required := do
      let role ← NativeLean.NativeRole.ofName? model.key.role
      let requirement ← snapshot.registry.requirement? key
      guard (declaration.required.contains key && requirement.expected == .check role.validator &&
        requirement.coverage == .dependencyClosure)
      return (key, role)
    { realization := model.key, role := model.key.role, object := declaration.object, required }

/-- A fresh check may be shared across labels. Only the exact observation
recorded for this declaration's own contract can supply its displayed status.
The observation may itself report an incomplete proof. -/
def Snapshot.acceptsNativeCheck (snapshot : Snapshot) (contract : NativeCheckContract)
    (checked : NativeLean.CheckedDeclaration) : Bool :=
  contract.object == checked.declaration && contract.required.any fun (key, role) =>
    let observation := checked.observationFor role
    (snapshot.registry.evidenceForRequirement key).any (·.observation == .check observation)

private structure SourceDiagnostics.Index where
  nodes : Std.HashMap Name (Array Diagnostic)
  documents : Std.HashMap DocumentKey (Array Diagnostic)

private def SourceDiagnostics.index (diagnostics : SourceDiagnostics) : SourceDiagnostics.Index :=
  let group {α : Type} [BEq α] [Hashable α] (entries : Array (α × Diagnostic)) :
      Std.HashMap α (Array Diagnostic) :=
    entries.foldl (init := {}) fun out (key, issue) =>
      out.alter key fun bucket => some ((bucket.getD #[]).push issue)
  ⟨group diagnostics.nodes, group diagnostics.documents⟩

private def nodeSourceDocuments (registry : Registry) (label : Name) : Array DocumentKey := Id.run do
  let mut documents := #[]
  for model in registry.realizations do
    if model.key.node == label then
      documents := documents ++ model.documents
      for declaration in model.declarations do
        if let some doc := (registry.object? declaration.object).bind (·.document) then
          documents := documents.push doc
  return documents

/-- Source/provider diagnostics associated with one admitted concept and its source documents. -/
def Snapshot.sourceDiagnosticsFor (snapshot : Snapshot) (label : Name) : Array Diagnostic :=
  if snapshot.sourceDiagnostics.nodes.isEmpty && snapshot.sourceDiagnostics.documents.isEmpty then #[]
  else
    let diagnosticIndex := snapshot.sourceDiagnostics.index
    let docDiagnostics :=
      if snapshot.sourceDiagnostics.documents.isEmpty then #[]
      else (nodeSourceDocuments snapshot.registry label).flatMap fun document =>
        diagnosticIndex.documents[document]?.getD #[]
    canonical (diagnosticIndex.nodes[label]?.getD #[] ++ docDiagnostics)

/-- Canonical per-node and site-level source/provider diagnostics for all admitted concepts.
Clean captures with no diagnostics return `#[]` immediately without scanning realizations. -/
def Snapshot.nodeSourceDiagnostics (snapshot : Snapshot) : Array Informal.Frontier.NodeDiagnostic := Id.run do
  if snapshot.sourceDiagnostics.nodes.isEmpty && snapshot.sourceDiagnostics.documents.isEmpty then
    return #[]
  let diagnosticIndex := snapshot.sourceDiagnostics.index
  let docsByNode : Std.HashMap Name (Array DocumentKey) :=
    if snapshot.sourceDiagnostics.documents.isEmpty then {}
    else snapshot.registry.realizations.foldl (init := {}) fun out model =>
      let declDocs := model.declarations.filterMap fun declaration =>
        (snapshot.registry.object? declaration.object).bind (·.document)
      let docs := model.documents ++ declDocs
      if docs.isEmpty then out
      else out.alter model.key.node fun found => some ((found.getD #[]) ++ docs)
  let mut attachedDocs : Std.HashSet DocumentKey := {}
  let mut rows := #[]
  for node in snapshot.registry.nodes do
    let nodeDiags := diagnosticIndex.nodes[node.label]?.getD #[]
    let nodeDocs := docsByNode[node.label]?.getD #[]
    for doc in nodeDocs do
      attachedDocs := attachedDocs.insert doc
    let docDiags := nodeDocs.flatMap fun document => diagnosticIndex.documents[document]?.getD #[]
    if !nodeDiags.isEmpty || !docDiags.isEmpty then
      for diagnostic in canonical (nodeDiags ++ docDiags) do
        rows := rows.push { node := node.label, diagnostic }
  -- Surface site-level diagnostics (e.g. policy quarantine filed under `Name.anonymous`)
  -- and any unattached document diagnostics (retaining their `DocumentKey` so distinct
  -- projects/documents with identical errors do not collapse).
  for diagnostic in diagnosticIndex.nodes[Name.anonymous]?.getD #[] do
    rows := rows.push { node := Name.anonymous, diagnostic }
  for (doc, diagnostic) in snapshot.sourceDiagnostics.documents do
    unless attachedDocs.contains doc do
      rows := rows.push { node := Name.anonymous, document := some doc, diagnostic }
  return canonical rows

/-- Export the exact captured use rows and compute project-wide work readiness. -/
def Snapshot.frontier (snapshot : Snapshot) : Informal.Frontier.Snapshot :=
  let ordinaryRequirements := snapshot.ordinaryByNode.fold (fun keys _ models =>
    (snapshot.nativeCheckContracts models).foldl (fun keys contract =>
      if let some (key, _) := contract.required then keys.insert key else keys) keys)
    ({} : Std.HashSet RequirementKey)
  Informal.Frontier.capture snapshot.registry (snapshot.uses.map fun edge => {
    source := edge.use.source
    authoredSelector := edge.use.target
    selectedTargets := edge.targets
    edgePurpose := if edge.sourceContext.system.isNone then .citation else .validation
    resolutionOutcome := { requirements := edge.requirements, diagnostic := edge.diagnostic }
    origin := edge.use.origin
    intent := edge.use.intent
    defaultVisible := !snapshot.hiddenUseSources.contains edge.use.source
    ordinaryNative := snapshot.ordinaryKeys.contains edge.use.source
  }) ordinaryRequirements snapshot.policyOwners snapshot.destinationRoles snapshot.nodeSourceDiagnostics

/-- Derive a consumer view from the same admitted snapshot. No source/status
fallbacks, new checker invocation or second dependency evaluator occur here. -/
private def Snapshot.assessmentForWith (snapshot : Snapshot)
    (label : Name) (report : Report.SnapshotReport) : NodeAssessment := Id.run do
  let registry := snapshot.registry
  let nativeModels := (report.realizations.filter (·.ordinaryNative)).map (·.value)
  let declarations := nativeModels.flatMap (·.declarations)
  let objects := canonical (declarations.map (·.object))
  let checks := snapshot.nativeCheckContracts nativeModels
  -- A declaration retained at its fallback placement may have no classified
  -- role. Every selected declaration must have its native contract before a
  -- sibling can contribute to a complete node summary.
  let coversDeclarations := !checks.isEmpty && checks.all (·.required.isSome)
  let locallyComplete (selected : Array NativeCheckContract) :=
    coversDeclarations && !selected.isEmpty &&
      selected.all fun check => check.required.any fun (key, _) => (registry.localResult key).complete
  -- Body checks cover selected proofs and computational implementations.
  let bodyChecks := checks.filter (·.role != `statement)
  let statementComplete := locallyComplete (checks.filter (·.role != `proof))
  let bodyComplete := locallyComplete bodyChecks
  let proofChecks := checks.filter (·.role == `proof)
  let proofRoleComplete := if proofChecks.isEmpty then none else some (locallyComplete proofChecks)
  let requiredComplete := coversDeclarations &&
    checks.all fun check => check.required.any fun (key, _) => (registry.resultForRequirement key).complete
  let uses := snapshot.usesByNode[label]?.getD #[]
  let nativeContexts := Std.HashMap.ofArray (nativeModels.map fun model => (model.key, model.context))
  let selectsNative (use : SelectedUse) := nativeContexts[use.use.source]? == some use.sourceContext
  let selected := uses.filter selectsNative
  let typeIncomplete := checks.any fun check =>
    check.role == `statement && !check.required.any (fun (key, _) => (registry.localResult key).complete)
  -- Complete a failing type before considering the implementation that requires it.
  let implementationsReady := typeIncomplete || checks.all fun check =>
    check.role != `implementation || check.required.all fun (key, _) =>
      (registry.localResult key).complete || (registry.resultForRequirement key).blockedBy.isEmpty
  let dependenciesComplete (edges : Array SelectedUse) :=
    edges.all fun use =>
      match use.selected with
      | .error _ => false
      | .ok keys => !keys.isEmpty && keys.all (fun key => (registry.resultForRequirement key).complete)
  return {
    hasNativeDeclarations := !objects.isEmpty
    -- Native checks share object identities across labels. Only an attachment
    -- whose own required native check accepted this checked observation reports
    -- its axiom-like status; a failed source range does not withdraw an
    -- accepted check, while a rejected role-disagreement check cannot borrow a
    -- sibling's accepted check.
    hasAxiomLike := checks.any fun check =>
      snapshot.checkedByObject[check.object]?.any fun checked =>
        checked.status.isAxiomLike && snapshot.acceptsNativeCheck check checked
    nativeStatementComplete := statementComplete
    hasNativeBodyRequirement := !bodyChecks.isEmpty
    nativeBodyComplete := bodyComplete
    proofRoleComplete
    requiredComplete
    selectedLeanUseCount := selected.size
    statementDependenciesComplete := implementationsReady &&
      dependenciesComplete (selected.filter fun use => use.use.source.role == `statement)
    proofDependenciesComplete := dependenciesComplete selected }

/-- Derive the display assessment of a single admitted concept. -/
def Snapshot.assessmentFor (snapshot : Snapshot) (label : Name) : NodeAssessment :=
  snapshot.assessmentForWith label (Report.ofNode snapshot.registry label)

/-- Compute the display assessment once for each label in this capture. -/
def Snapshot.assessmentMap (snapshot : Realizations.Capture.Snapshot) :
    Lean.NameMap Realizations.NodeAssessment :=
  let reports := Report.ReportIndex.build snapshot.registry
  snapshot.registry.nodes.foldl (fun map node =>
    map.insert node.label (snapshot.assessmentForWith node.label (reports.ofNode node.label))) {}

private structure Collected where
  input : Input := {}
  observations : Array (Provenance × RequirementKey × Observation) := #[]
  docstringBlocks : Std.HashMap DocumentKey PreparedBlocks := {}
  hiddenUseSources : Std.HashSet RealizationKey := {}
  sourceDiagnostics : SourceDiagnostics := {}
  uses : Array AuthoredUse := #[]
  observedRoles : Std.HashMap RealizationBase (Array Name) := {}
  nativeChecks : Std.HashMap ObjectKey NativeLean.CheckedDeclaration := {}

private def recordObservation (collected : Collected) (key : RequirementKey) (observation : Observation) : Collected :=
  { collected with observations := collected.observations.push ((contribution `observation (BindingEncoding.requirementKey key) ()).provenance, key, observation) }

/-- Lossless view of the fields consumed by capture; not another store. -/
structure Raw where
  nodes : Array (Name × Data.NodeInventory)
  registered : NameSet
  facts : List Contributions.Record
  authored : Array Environment.AuthoringRecord
  initialIssues : Array Diagnostic
  projects : Array Name := #[]
  optionPolicies : Option (Array TranslationPolicy) := none

def Raw.ofState (state : Environment.State) (projects : Array Name := #[]) : Raw := {
  nodes := state.inventory.toArray
  registered := state.nodeRegistrations.toArray.foldl (init := {}) fun names (name, registrations) =>
    if SourceData.hasConceptEvidence registrations.registrations
        ((state.inventory.find? name).any fun node => !node.nativeAssociations.isEmpty || node.priority.isSome) then
      names.insert name
    else names
  facts := state.factRecords
  authored := state.authoringRecords
  projects
  initialIssues := Environment.authoringRecordIssues state.authoringRecords ++ state.importedConflicts.map fun conflict =>
    { code := DiagnosticCode.importedConflict, subject := conflict.label.toString, message := conflict.message } }

/-- A request for a declaration in the compiled environment. Presentation paths are excluded. -/
structure NativeRequest where
  context : Context
  name : Name
  /-- Permissive authoring can retain an unresolved spelling. Only resolved
  associations establish an identity that capture may inspect. -/
  present : Bool := true
  moduleName? : Option Name := none
  /-- An adopted source must still be owned by this imported Lake package. -/
  package? : Option String := none
  range? : Option DeclarationRange := none
  selectionRange? : Option DeclarationRange := none
  deriving Inhabited, BEq

instance : Hashable NativeRequest := ⟨fun request => hash (request.context, request.name, request.moduleName?, request.package?)⟩

def NativeRequest.ofAssociation (context : Context) (association : NativeAssociation) : NativeRequest := {
  context, name := association.reference.canonical, present := association.reference.present
  moduleName? := association.reference.provenance.moduleName?
  range? := association.reference.range?, selectionRange? := association.reference.selectionRange? }

structure CheckRequest where
  witness : ObjectKey
  deriving Inhabited, BEq, Hashable

def CheckRequest.project (request : CheckRequest) : Name :=
  request.witness.context.project

structure SpecificationRequest where
  expected : Name
  provenance : Provenance
  deriving Inhabited, BEq

instance : Hashable SpecificationRequest := ⟨fun request => hash (request.expected, request.provenance.id)⟩

/-- A compiled proposition selected by its owning producer. -/
structure ExpectedRequest where
  node : Name
  project : Name
  specification : SpecificationRequest
  deriving Inhabited

def ExpectedRequest.expected (request : ExpectedRequest) : Name :=
  request.specification.expected

def ExpectedRequest.provenance (request : ExpectedRequest) : Provenance :=
  request.specification.provenance

/-- An expected-goal observation is keyed by its proposition, project and the
witness resolved by the capture recipe. -/
structure ExpectedKey where
  project : Name
  expected : Name
  witness : ObjectKey
  deriving BEq, Hashable

/-- A compiled registration and its optional docstring request. -/
structure SourceStep where
  source : SourceSelection
  documented : Option (Except Diagnostic NativeRequest) := none
  deriving Inhabited

structure DeclarationStep where
  name : Name
  native : Array NativeRequest := #[]
  check : CheckRequest
  deriving Inhabited

private def DeclarationStep.hasCheck (step : DeclarationStep) : Bool :=
  step.native.any (·.present)

private structure NativeDeclarationResult where
  name : Name
  roles : Array Name := #[]
  prepared : Except (Array Diagnostic) NativeSource.Prepared
  checked : Except Diagnostic NativeLean.CheckedDeclaration

structure RealizationStep where
  key : RealizationBase
  sources : Array SourceStep
  associations : Array NativeAssociation
  declarations : Array DeclarationStep
  deriving Inhabited

structure NodeStep where
  label : Name
  accepted : Data.NodeInventory
  realizations : Array RealizationStep
  records : List Contributions.Record

structure AuthoredStep where
  record : Environment.AuthoringRecord
  goals : Array ExpectedRequest

/-- The ordered assembly recipe owns its typed requests. Structural errors are
checked by the recipe at the position where they arise. -/
structure Plan where
  private mk ::
  raw : Raw
  ordinary : Array NodeStep := #[]
  authored : Array AuthoredStep := #[]

private def Plan.realizations (p : Plan) : Array RealizationStep :=
  p.ordinary.flatMap (·.realizations)

private def Plan.sources (p : Plan) : Array SourceStep :=
  p.realizations.flatMap (·.sources)

private def Plan.declarations (p : Plan) : Array DeclarationStep :=
  p.realizations.flatMap (·.declarations)

def Plan.documents (p : Plan) : Array DocumentRequest :=
  p.authored.flatMap (·.record.authored.sources)

def Plan.native (p : Plan) : Array NativeRequest :=
  p.declarations.flatMap (·.native)

def Plan.documented (p : Plan) : Array NativeRequest :=
  p.sources.filterMap (fun step => step.documented.bind Except.toOption)

def Plan.checks (p : Plan) : Array CheckRequest :=
  (p.declarations.filter DeclarationStep.hasCheck).map (·.check)

def Plan.expected (p : Plan) : Array ExpectedRequest :=
  p.authored.flatMap (·.goals)

def plan (raw : Raw) : Plan := Id.run do
  let mut ordinary := #[]
  let facts := raw.facts.foldl (init := ({} : Std.HashMap Name (List Contributions.Record)))
    fun out record => out.alter record.label fun found => some (record :: found.getD [])
  for (label, accepted) in raw.nodes do
    let nodeRecords := facts[label]?.getD []
    let records := nodeRecords.toArray
    let mut realizations := #[]
    let mut groups : Std.HashMap RealizationBase (Array SourceSelection × Array NativeAssociation) := {}
    for source in accepted.sources do
      groups := groups.alter source.destination.realization fun found =>
        let (sources, associations) := found.getD (#[], #[])
        some (sources.push source, associations)
    for association in accepted.nativeAssociations do
      groups := groups.alter association.realization fun found =>
        let (sources, associations) := found.getD (#[], #[])
        some (sources, associations.push association)
    for key in canonical (groups.toArray.map (·.1)) do
      let (sources, associations) := groups[key]?.getD (#[], #[])
      -- Invalid contexts are rejected before any of these jobs execute.
      let context := (canonical ((sources.filter (·.destination.role.isNone)).map (·.context) ++
        associations.map (·.context)))[0]?.getD default
      let mut sourceSteps := #[]
      for source in sources do
        let mut documented : Option (Except Diagnostic NativeRequest) := none
        let selectedStatementAssociations (producer moduleName canonical : Name)
            (subject : Option Name := none) : Array NativeAssociation :=
          let owners := records.filter fun record =>
            record.id.producer == producer && record.id.moduleName == moduleName &&
              subject.all (· == record.id.subject) &&
              record.source.isSome && record.source == source.source.location
          ((owners.flatMap (·.nativeAssociations)).filter fun association =>
            association.reference.canonical == canonical && association.placement == `statement).toList.eraseDups.toArray
        if let some adoption := source.adoption then
          if !source.adoptedPackageAgrees adoption then
            documented := some (.error source.adoptedProjectIssue)
          else if source.isNamedDocstring then
            documented := some (.ok {
              context := ⟨some `lean, source.context.project⟩, name := adoption.canonical
              moduleName? := some adoption.moduleName, package? := adoption.package })
          else match selectedStatementAssociations `blueprint.directive adoption.consumerModule adoption.canonical with
          | #[association] =>
            if association.reference.provenance.moduleName? != some adoption.moduleName then
              documented := some (.error {
                code := DiagnosticCode.sourceAssociationUnavailable, subject := label.toString
                message := "Adopted docstring and native attachment disagree on the owning module" })
            else
              documented := some (.ok { NativeRequest.ofAssociation association.context association with
                package? := adoption.package })
          | _ => documented := some (.error {
              code := DiagnosticCode.ambiguousDocstring, subject := label.toString
              message := "An adopted docstring requires its own directive's unique selected native attachment" })
        else if let some owner := source.ownDocstring then
          match selectedStatementAssociations `blueprint.attribute owner.moduleName owner.canonical (some owner.canonical) with
          | #[association] => documented := some (.ok { NativeRequest.ofAssociation association.context association with
              moduleName? := some owner.moduleName })
          | _ =>
            documented := some (.error {
              code := DiagnosticCode.ambiguousDocstring, subject := label.toString,
              message := "Attribute prose requires one exact owning native association" })
        sourceSteps := sourceSteps.push { source, documented }
      let mut declarations := #[]
      for name in nativeNames associations sources do
        let native := (associations.filter (·.reference.canonical == name)).map
          (NativeRequest.ofAssociation context)
        let inline := sources.filterMap fun source => do
          let .leanInline code := source.payload | none
          guard (code.definedDeclNames.contains name)
          return { context, name, moduleName? := some code.moduleName : NativeRequest }
        declarations := declarations.push {
          name, native := native ++ inline, check := { witness := ⟨context, name.toString⟩ } }
      realizations := realizations.push { key, sources := sourceSteps, associations, declarations }
    ordinary := ordinary.push { label, accepted, realizations, records := nodeRecords.reverse }
  let (records, _) := raw.authored.foldl (init := (#[], ({} : NameSet))) fun (out, seen) record =>
    if seen.contains record.provenance.id then (out, seen)
    else (out.push record, seen.insert record.provenance.id)
  let authored := records.map fun record => {
    record
    goals := record.nativeGoals.map fun (node, expected) => {
      node, project := record.project
      specification := { expected, provenance := record.provenance } }
    : AuthoredStep }
  return { raw, ordinary, authored }

/-- An answer owns the identity of the request it answers. -/
structure ResultEntry (request : Type) (α : Type) where
  request : request
  result : α

/-- Answers identified by the request they answer, not by a position in a plan,
so any plan asking the same requests can use them. Answers that no request asks
for are ignored. Pure evaluation checks association and shape, not authenticity
of supplied facts. -/
structure Observations where
  documents : Array (ResultEntry DocumentRequest (Document × Array Diagnostic)) := #[]
  native : Array (ResultEntry NativeRequest (Except Diagnostic NativeSource.Prepared)) := #[]
  documented : Array (ResultEntry NativeRequest (Except Diagnostic NativeSource.Documented)) := #[]
  checks : Array (ResultEntry CheckRequest (Except Diagnostic NativeLean.CheckedDeclaration)) := #[]
  specifications : Array (ResultEntry SpecificationRequest (Except (Array Diagnostic) Unit)) := #[]
  expected : Array (ResultEntry ExpectedKey (Except Diagnostic NativeLean.Checked)) := #[]

/-- The same assembly recipe is interpreted once with real providers and once
with pure table lookups. No admission happens in the provider interpreter. -/
private structure Providers (m : Type → Type) where
  document : DocumentRequest → ExceptT (Array Diagnostic) m (Document × Array Diagnostic)
  native : NativeRequest → ExceptT (Array Diagnostic) m (Except Diagnostic NativeSource.Prepared)
  documented : NativeRequest → ExceptT (Array Diagnostic) m (Except Diagnostic NativeSource.Documented)
  check : CheckRequest → ExceptT (Array Diagnostic) m (Except Diagnostic NativeLean.CheckedDeclaration)
  specification : SpecificationRequest → ExceptT (Array Diagnostic) m (Except (Array Diagnostic) Unit)
  expected : ExpectedKey → ExceptT (Array Diagnostic) m (Except Diagnostic NativeLean.Checked)

private def leanArtifactPath (path : String) : Bool :=
  let path := path.toLower
  path.endsWith ".lean" || path.endsWith ".olean" ||
    path.endsWith ".olean.server" || path.endsWith ".olean.private"

private def readDocument (reader : System.FilePath → IO String) (request : DocumentRequest) :
    TermElabM (Document × Array Diagnostic) := do
  let key := request.key
  let format := request.format
  let path : System.FilePath := key.path
  if key.provider == `lean || format == `lean || path.isAbsolute ||
      (key.path.splitOn "/").contains ".." || leanArtifactPath key.path then
    return ({ key, format, text := "" }, #[{
      code := DiagnosticCode.invalidExternalSource, subject := key.path
      message := "Authored external sources require a relative non-Lean file path" }])
  try
    let text ← reader key.path
    if blank text then
      return ({ key, format, text }, #[{ code := DiagnosticCode.sourceUnavailable, subject := key.path, message := "Canonical source is empty" }])
    return ({ key, format, text }, #[])
  catch _ =>
    -- An unavailable document is explicit empty content, never invented source.
    -- The pure evaluator blocks a required subject that needs these bytes.
    return ({ key, format, text := "" }, #[{ code := DiagnosticCode.sourceUnavailable, subject := key.path, message := "Cannot read canonical source" }])

private def request (job : NativeRequest) : CoreM (Except Diagnostic NativeSource.Request) := do
  let name := job.name
  unless job.present do return .error {
    code := DiagnosticCode.missingDeclaration, subject := name.toString
    message := "This attachment did not resolve in its authoring environment" }
  if job.moduleName?.any (·.isAnonymous) then return .error {
    code := DiagnosticCode.sourceAssociationUnavailable, subject := name.toString
    message := "Inline Lean attachment has no owning module" }
  let env ← getEnv
  unless (env.checked.get.find? name).isSome do
    return .error {
      code := DiagnosticCode.missingDeclaration, subject := name.toString
      message := "Declaration is not in the current checked environment" }
  let some owner := ExternalModuleSource.moduleNameForDecl? env name
    | return .error {
      code := DiagnosticCode.sourceAssociationUnavailable, subject := name.toString
      message := "Cannot determine the current declaration owner" }
  if let some moduleName := job.moduleName? then
    if moduleName != owner then return .error {
      code := DiagnosticCode.sourceAssociationUnavailable, subject := name.toString
      message := "Stored native module disagrees with current declaration owner" }
  return .ok {
    project := job.context.project, canonical := name, moduleName := owner
    package? := job.package?, range? := job.range?, selectionRange? := job.selectionRange? }

private def prepareNative [Monad m] (providers : Providers m) (step : DeclarationStep) :
    ExceptT (Array Diagnostic) m (Except (Array Diagnostic) NativeSource.Prepared) := do
  let name := step.name
  let mut prepared := #[]
  let mut issues := #[]
  for job in step.native do
    match ← providers.native job with
    | .error issue => issues := issues.push issue
    | .ok value => prepared := prepared.push value
  if !issues.isEmpty then return .error (canonical issues)
  let some first := prepared[0]?
    | return .error #[{ code := DiagnosticCode.sourceAssociationUnavailable, subject := name.toString, message := "No owning source association" }]
  if prepared.any (fun other => other.ranges.range != first.ranges.range ||
      other.ranges.selectionRange != first.ranges.selectionRange ||
      other.moduleName != first.moduleName || other.declaration != first.declaration ||
      other.roles != first.roles || other.statementContext != first.statementContext ||
      other.semanticContext != first.semanticContext ||
      canonical other.semanticDiagnostics != canonical first.semanticDiagnostics) then
    return .error #[{ code := DiagnosticCode.ambiguousSource, subject := name.toString, message := "Competing owning sources for the same declaration" }]
  return .ok first

private def ordinaryNodeIssue (raw : Raw) (node : NodeStep) : Option Diagnostic :=
  if !raw.registered.contains node.label then
    if node.accepted.sources.any (·.isNamedDocstring) then
      some { code := DiagnosticCode.namedDocstringMissingConcept, subject := node.label.toString
             message := "A named docstring requires a concept declaration or other concept evidence" }
    else
      some { code := DiagnosticCode.missingSourceEnvelope, subject := node.label.toString
             message := "Accepted concept has no retained source registrations" }
  else match Contributions.resolve node.label node.records with
  | .error diagnostics =>
    some { code := DiagnosticCode.producerCollision, subject := node.label.toString, message := reprStr diagnostics }
  | .ok view => Id.run do
    let associations := node.accepted.nativeAssociations ++
      view.supports.toArray.flatMap (·.nativeAssociations)
    let nativeIssues := associations.flatMap (·.rawIssues node.label)
    let inlineIssues := (node.accepted.sources.filter (·.payload matches .leanInline _)).flatMap
      (·.rawIssues node.label)
    return (nativeIssues ++ inlineIssues)[0]?

private def ordinaryUses (node : NodeStep) : Except Diagnostic (Array AuthoredUse) := do
  let uses := node.accepted.uses ++ node.accepted.sources.flatMap SourceData.SourceSelection.adoptedUses
  if let some use := uses.find? (!SourceData.validUse node.label ·) then
    throw { code := "use-destination-mismatch", subject := use.source.address
            message := "Use must preserve an exact source and valid target" }
  let (_, conflicts) := (NodeAssembly.mergeUses node.label #[] uses).run #[]
  if let some message := conflicts[0]? then
    throw { code := DiagnosticCode.conflictingDependencyIntents, subject := node.label.toString, message }
  return uses

private def agreedContext (key : String) (contexts : Array Context) : Except Diagnostic Context :=
  match canonical contexts with
  | #[context] => .ok context
  | _ => .error { code := DiagnosticCode.sourceContextMismatch, subject := key
                  message := "A realization role requires one agreed stored source context" }

private def nativeContext (step : RealizationStep) : Except Diagnostic Context :=
  let contexts := (step.sources.filter (·.source.destination.role.isNone)).map (·.source.context) ++
    step.associations.map (·.context)
  if contexts.isEmpty then .ok default
  else agreedContext (step.key.keyFor `compiled).address contexts

/-- Schedule only the prefix that the ordinary recipe can reach. The recipe
still emits structural diagnostics at their original positions. -/
private def Plan.scheduledChecks (p : Plan) : Array (Name × ObjectKey) := Id.run do
  let mut requests := #[]
  for node in p.ordinary do
    if (ordinaryNodeIssue p.raw node).isSome || !(ordinaryUses node).isOk then return requests
    for step in node.realizations do
      unless (nativeContext step).isOk do return requests
      for declaration in step.declarations do
        if declaration.hasCheck then requests := requests.push (declaration.check.project, declaration.check.witness)
  return requests

private def collectOrdinary [Monad m] (providers : Providers m) (p : Plan) : ExceptT (Array Diagnostic) m Collected := do
  let mut collected : Collected := {}
  let mut associationsByObject : Std.HashMap ObjectKey (Except (Array Diagnostic) Unit) := {}
  for node in p.ordinary do
    let label := node.label
    let accepted := node.accepted
    if let some issue := ordinaryNodeIssue p.raw node then
      full (.error #[issue])
    let uses ← one (ordinaryUses node)
    collected := { collected with
      sourceDiagnostics := collected.sourceDiagnostics.addNode label (NodeAssembly.defaultProseIssues label accepted)
      hiddenUseSources := accepted.hiddenSourceKeys.fold (·.insert ·) collected.hiddenUseSources
      input.nodes := collected.input.nodes.push (contribution `node (toJson (Vir.nameKey label))
        (accepted.toConcept label label.toString))
      uses := collected.uses ++ uses }
    let plannedBases := accepted.planning.foldl (init := ({} : Std.HashSet RealizationBase))
      (fun out (key, _) => out.insert key.base)
    for (key, context) in accepted.planning do
      let record := contribution `planning (toJson (BindingEncoding.realizationKey key, BindingEncoding.context context))
        ({ key, context, body := .planned } : Realization)
      collected := { collected with input.realizations := collected.input.realizations.push record }
    for step in node.realizations do
      let base := step.key
      let sources := step.sources.map (·.source)
      let associations := step.associations
      let context ← one (nativeContext step)
      let object (name : Name) : ObjectKey := ⟨context, name.toString⟩
      let mut declarationResults : Array NativeDeclarationResult := #[]
      for declarationStep in step.declarations do
        let prepared ← prepareNative providers declarationStep
        let checked ← if declarationStep.hasCheck then providers.check declarationStep.check else pure (.error {
          code := DiagnosticCode.missingDeclaration, subject := declarationStep.name.toString
          message := "No resolved native attachment to check" })
        let result : NativeDeclarationResult := { name := declarationStep.name, prepared, checked }
        let checkedRoleNames := checked.toOption.map fun check => check.roles.map NativeLean.NativeRole.toName
        if let (.ok source, some roleNames) := (prepared, checkedRoleNames) then
          if source.roles != roleNames then
            let issue : Diagnostic := {
              code := DiagnosticCode.nativeRoleDisagreement, subject := declarationStep.name.toString
              message := "Owning-source and native-check classifications disagree" }
            -- Retain the source's intrinsic roles, but no passing check or
            -- usable source selection can be borrowed for this owner.
            declarationResults := declarationResults.push {
              result with prepared := .error #[issue], checked := .error issue, roles := source.roles }
            continue
        if let .ok check := checked then
          collected := { collected with nativeChecks := collected.nativeChecks.insert check.declaration check }
        let roles := (checkedRoleNames <|> prepared.toOption.map (·.roles)).getD #[]
        declarationResults := declarationResults.push { result with roles }

      let checkedRoles := declarationResults.map fun result => (result.name, result.roles)
      let roleIndex := Std.HashMap.ofArray checkedRoles
      let rolesForName (name : Name) : Array Name := roleIndex[name]?.getD #[]
      let observed := canonical (declarationResults.flatMap (·.roles))
      unless declarationResults.isEmpty do
        collected := { collected with observedRoles := collected.observedRoles.insert base observed }
        if !plannedBases.contains base && declarationResults.all (fun result =>
            result.prepared.isOk && result.checked.toOption.any (·.classification.isSome) && !result.roles.isEmpty) then
          collected := { collected with input.baseClassifications := collected.input.baseClassifications.push (base, observed) }
      let declarationRoles (name : Name) : Array Name :=
        SourceData.declarationRoles associations sources (rolesForName name) name
      let sourceRoleNames := sources.filterMap (·.destination.role)
      let roleNames := canonical (sourceRoleNames ++ declarationResults.flatMap fun declaration =>
        declarationRoles declaration.name)
      let mut sourceDocs : Array (Name × DocumentKey) := #[]
      for sourceStep in step.sources do
        let source := sourceStep.source
        if let some reason := source.source.error then
          collected := { collected with sourceDiagnostics := collected.sourceDiagnostics.addNode label #[{
            code := DiagnosticCode.sourceAssociationUnavailable, subject := source.destination.address, message := reason }] }
        if let some role := source.destination.role then
          let selectedKey := source.selectedDocumentKey
          let selectedText ← match sourceStep.documented with
            | none => pure source.selectedText
            | some (.error diagnostic) =>
              pure (.error diagnostic)
            | some (.ok request) => do
              match ← providers.documented request with
              | .error diagnostic =>
                pure (.error diagnostic)
              | .ok documented =>
                if docstringFormat? documented.format != some source.format then
                  let diagnostic : Diagnostic := {
                    code := DiagnosticCode.sourceFormatUnavailable
                    subject := source.destination.address
                    message := "Direct native docstring format does not match its authored realization context" }
                  pure (.error diagnostic)
                else
                  let registeredUses := source.ownDocstring.map (·.directUses) <|>
                    source.adoption.map (·.directUses)
                  if registeredUses.any (· != documented.directUses) then
                    pure (.error {
                      code := DiagnosticCode.docstringUsesChanged
                      subject := request.name.toString
                      message := "Compiled docstring references changed since registration; retained the registered dependencies" })
                  else
                    collected := { collected with
                      docstringBlocks := collected.docstringBlocks.insert selectedKey documented.preparedBlocks }
                    pure documented.content
          let selectedValue ← match selectedText with
            | .ok text => pure text
            | .error diagnostic => do
              collected := { collected with sourceDiagnostics := collected.sourceDiagnostics.addNode label #[diagnostic] }
              pure ""
          let selectedDocument : Document := { key := selectedKey, format := source.format, text := selectedValue }
          let selectedContribution := contribution `document
            (BindingEncoding.documentKey selectedKey) selectedDocument
          collected := { collected with input := { collected.input with
            documents := collected.input.documents.push selectedContribution } }
          sourceDocs := sourceDocs.push (role, selectedKey)
      let mut roleModels : Array Realization := #[]
      for role in roleNames do
        let key := base.keyFor role
        let explicitSources := sources.filter (·.destination.role == some role)
        let nativeNamesHere := declarationResults.filter fun declaration =>
          (declarationRoles declaration.name).contains role
        let roleContext ← one (agreedContext key.address (explicitSources.map (·.context) ++
          if nativeNamesHere.isEmpty then #[] else #[context]))
        let nativeRole := NativeLean.NativeRole.ofName? role
        let declarations := declarationResults.filterMap fun result => Id.run do
          let roles := declarationRoles result.name
          unless roles.contains role do return none
          let some nativeRole := nativeRole | return none
          let witness := object result.name
          let nativeRoles := rolesForName result.name
          let requirement : RequirementKey := ⟨.declaration (base.keyFor role) witness, role⟩
          let selected := !nativeRoles.isEmpty && nativeRoles.contains role
          let required := if selected then #[requirement] else #[]
          return some {
            object := witness,
            projection := nativeRole.projection,
            required, sourceIssues := match result.prepared with
              | .error issues => issues
              | .ok _ => #[] }
        let documents := canonical (sourceDocs.filterMap fun (sourceRole, document) =>
          if sourceRole == role then some document else none)
        roleModels := roleModels.push {
          key, context := roleContext, body := .materialized declarations documents }
      let issues := roleModels.flatMap fun model =>
        let explicitIssues := (sources.filter (·.destination.role == some model.key.role)).flatMap (·.issues label model)
        if !associations.isEmpty || sources.any (·.payload matches .leanInline _) then
          explicitIssues ++ nativeMembershipIssues label model associations (sources.filter (·.payload matches .leanInline _)) checkedRoles
        else explicitIssues
      unless issues.isEmpty do full (.error issues)
      for declaration in declarationResults do
        let witness := object declaration.name
        let nativeRoles := declarationRoles declaration.name
        let association : Except (Array Diagnostic) Unit ← match declaration.prepared with
          | .error issues => do
            collected := { collected with sourceDiagnostics := collected.sourceDiagnostics.addNode label issues }
            pure (.error issues)
          | .ok prepared => do
            collected := { collected with
              sourceDiagnostics := collected.sourceDiagnostics.addNode label prepared.semanticDiagnostics
              input.bindingInputs := collected.input.bindingInputs ++ nativeRoles.flatMap fun role =>
                match NativeLean.NativeRole.ofName? role with
                | none => #[]
                | some nativeRole =>
                  let (slot, content?) := match nativeRole.projection with
                    | .statement => (`nativeStatementContext, prepared.statementContext)
                    | .implementation => (`nativeContext, prepared.semanticContext)
                  content?.toArray.map fun content => contribution slot
                    (BindingEncoding.subject (Subject.declaration (base.keyFor role) witness)) {
                      subject := .declaration (base.keyFor role) witness,
                      name := nativeRole.contextName, content } }
            pure (.ok ())
        -- Any successful association resolves the shared object. The owned
        -- selection keeps its own failure even if a sibling succeeds.
        let combined := match associationsByObject[witness]?, association with
          | some (.ok ()), _ => .ok ()
          | some (.error prior), .error issues => .error (prior ++ issues)
          | _, current => current
        associationsByObject := associationsByObject.insert witness combined
        for role in nativeRoles do
          unless (rolesForName declaration.name).contains role do continue
          let some nativeRole := NativeLean.NativeRole.ofName? role | continue
          let key : RequirementKey := ⟨.declaration (base.keyFor role) witness, role⟩
          let validator := nativeRole.validator
          let prerequisites := if nativeRole != .statement then
            #[⟨.declaration (base.keyFor `statement) witness, `statement⟩] else #[]
          collected := { collected with
            input.requirements := collected.input.requirements.push
              (contribution `requirement (BindingEncoding.requirementKey key) {
                key, expected := .check validator, coverage := .dependencyClosure, prerequisites }) }
          match declaration.checked with
          | .ok checked =>
            collected := recordObservation collected key (.check (checked.observationFor nativeRole))
          | .error diagnostic =>
            collected := recordObservation collected key (.check {
              validator, declaration := some witness, outcome := .unavailable,
              explanation := diagnostic.message })
      for model in roleModels do
        collected := { collected with
          input.realizations := collected.input.realizations.push
            (contribution `realization (BindingEncoding.realizationKey model.key) model) }
  let objects := associationsByObject.toArray.map fun (key, association) =>
    let value : ObjectObservation := match association with
      | .ok () => { key, resolution := .resolved }
      | .error issues => {
        key, resolution := if issues.any (·.code == DiagnosticCode.missingDeclaration) then .missing else .unsupported
        explanation := (toJson (canonical issues)).compress }
    contribution `object (BindingEncoding.objectKey key) value
  return { collected with input.objects := objects }

private def ownedDefinition (name : Name) (provenance : Provenance) : CaptureM Unit := do
  let env ← getEnv
  let some (.defnInfo info) := env.checked.get.find? name
    | reject DiagnosticCode.invalidExpectation name.toString "Expected a checked owned Prop definition, not an axiom" #[provenance]
  unless info.safety == .safe do
    reject DiagnosticCode.invalidExpectation name.toString "Expected a safe proposition definition" #[provenance]
  unless ExternalModuleSource.moduleNameForDecl? env name == some provenance.moduleName do
    reject DiagnosticCode.wrongExpectationOwner name.toString "Specification belongs to another module" #[provenance]
  unless (← findDeclarationRanges? name).isSome do
    reject DiagnosticCode.sourceAssociationUnavailable name.toString "Specification has no native declaration ranges" #[provenance]

private def collectAuthored [Monad m] (providers : Providers m) (p : Plan)
    (collected : Collected) : ExceptT (Array Diagnostic) m Collected := do
  let mut collected := collected
  let ordinary := ordinaryNativeByNode collected.input
  let mut updatedModels : Std.HashMap RealizationKey Realization := {}
  for step in p.authored do
    let record := step.record
    let issues := record.bindingInputIssues
    unless issues.isEmpty do full (.error issues)
    for (goalRequest, index) in step.goals.zipIdx do
      let node := goalRequest.node
      let models := (ordinary[node]?.getD #[]).map fun model => updatedModels[model.key]?.getD model
      let noOwner : ExceptT (Array Diagnostic) m Unit :=
        reject DiagnosticCode.ambiguousNativeExpectation node.toString
          "Expected proposition requires one exact ordinary proof realization in its stored context" #[record.provenance]
      let #[(model, declaration)] := exactNativeOwners models ⟨some `lean, record.project⟩ .proof none
        | noOwner
      let witness := declaration.object
      let key := model.key
      let expectedKey : RequirementKey := ⟨.declaration key witness, `expectedProof⟩
      let some updated := model.attachDeclarationRequirement? expectedKey | noOwner
      full (← providers.specification goalRequest.specification)
      let checked ← one (← providers.expected {
        project := goalRequest.project, expected := goalRequest.expected, witness })
      updatedModels := updatedModels.insert key updated
      let input := { collected.input with
        requirements := collected.input.requirements.push (authoredContribution record.provenance `expectedRequirement index {
          key := expectedKey, expected := .proof checked.goal witness, coverage := .dependencyClosure })
        bindingInputs := collected.input.bindingInputs ++ (checked.semanticContext.toArray.map fun content =>
          authoredContribution record.provenance `expectedContext index {
            subject := expectedKey.subject, name := NativeLean.expectedContext, requirement := some expectedKey, content }) }
      collected := { collected with
        input := input
        sourceDiagnostics := collected.sourceDiagnostics.addNode node
          checked.semanticDiagnostics }
      let provenance := (authoredContribution record.provenance `expectedObservation index ()).provenance
      collected := { collected with observations := collected.observations.push (provenance, expectedKey, .proof checked.observation) }
    let batch := record.authored
    for (key, index) in batch.sources.zipIdx do
      let (document, issues) ← providers.document key
      collected := { collected with
        input.documents := collected.input.documents.push (authoredContribution record.provenance `document index document)
        sourceDiagnostics := { collected.sourceDiagnostics with
          documents := collected.sourceDiagnostics.documents ++ issues.map (document.key, ·) } }
    collected := { collected with
      uses := collected.uses ++ batch.uses
      input := { collected.input with
      bindingInputs := collected.input.bindingInputs ++ batch.bindingInputs.mapIdx (authoredContribution record.provenance `bindingInput)
      objects := collected.input.objects ++ batch.references.mapIdx (fun index (key, document) =>
        authoredContribution record.provenance `reference index {
          key, document, resolution := .unsupported, explanation := "Authored reference: source-native resolver/checker is not connected" })
      realizations := collected.input.realizations ++ batch.realizations.mapIdx (authoredContribution record.provenance `realization)
      translations := collected.input.translations ++ batch.translations.mapIdx (authoredContribution record.provenance `translation)
      claims := collected.input.claims ++ batch.claims.mapIdx (authoredContribution record.provenance `claim)
      requirements := collected.input.requirements ++ batch.requirements.mapIdx (authoredContribution record.provenance `requirement)
      evidence := collected.input.evidence ++ batch.reviews.mapIdx (fun index judgment =>
        authoredContribution record.provenance `review index {
          id := judgment.id, requirement := judgment.requirement, binding := judgment.binding,
          observation := .review judgment.observation })
      reviewSelections := collected.input.reviewSelections ++
        batch.reviewSelections.mapIdx (authoredContribution record.provenance `reviewSelection) } }
  return { collected with input.realizations := collected.input.realizations.map fun record =>
    if record.isOrdinaryNativeRealization then
      { record with value := updatedModels[record.value.key]?.getD record.value }
    else record }

private structure UseIndex where
  nodes : Std.HashMap Name Data.NodeKind
  models : Std.HashMap RealizationKey Realization
  native : Std.HashMap RealizationBase (Std.HashMap ObjectKey (Array (RealizationKey × Declaration)))
  requirements : Std.HashMap RequirementKey Requirement
  vocab : Std.HashMap (Name × Name) (Array Name)
  classifications : Std.HashMap RealizationBase (Array Name)
  checked : Std.HashMap ObjectKey NativeLean.CheckedDeclaration

private def UseIndex.build (input : Input) (checked : Std.HashMap ObjectKey NativeLean.CheckedDeclaration)
    (models : Array Realization) : UseIndex := Id.run do
  let mut native : Std.HashMap RealizationBase (Std.HashMap ObjectKey (Array (RealizationKey × Declaration))) := {}
  for record in input.realizations do
    let model := record.value
    unless record.isOrdinaryNativeRealization do continue
    let mut objects := native[model.key.base]?.getD {}
    for decl in model.declarations do
      objects := objects.alter decl.object fun found => some ((found.getD #[]).push (model.key, decl))
    unless objects.isEmpty do native := native.insert model.key.base objects
  return {
    nodes := Std.HashMap.ofArray (input.nodes.map fun record => (record.value.label, record.value.kind))
    models := Std.HashMap.ofArray (models.map fun model => (model.key, model))
    native, checked
    requirements := Std.HashMap.ofArray <| input.requirements.filterMap fun record =>
      if record.provenance.generated then some (record.value.key, record.value) else none
    vocab := (input.vocab.withBuiltIns models).index
    classifications := Std.HashMap.ofArray input.baseClassifications }

private def endpointFailure (code : String) (key : RealizationKey) (message : String) : Diagnostic :=
  { code, subject := key.address, message }

private def UseIndex.resolveExact (index : UseIndex) (key : RealizationKey)
    (proseFallback : Bool := false) : Except Diagnostic Realization := do
  let node := index.nodes.contains key.node
  let model := index.models[key]?
  let allowed := proseFallback || index.vocab[(key.origin, key.format)]?.any (·.contains key.role)
  if let some issue := endpointIssue? ⟨key, .semantic⟩ node model.isSome allowed index.classifications[key.base]? then
    throw issue
  let some model := model | throw (endpointFailure DiagnosticCode.missingRealization key "Dependency realization is absent")
  if model.isPlanned then
    throw (endpointFailure DiagnosticCode.plannedRealization key "Dependency realization is a planning stub")
  return model

private def UseIndex.nativeContract (index : UseIndex) (key : RealizationKey) (decl : Declaration) :
    Except Diagnostic RequirementKey := do
  let fail code message := endpointFailure code key message
  if let some issue := decl.sourceIssues.find? (·.code == DiagnosticCode.nativeRoleDisagreement) then
    throw issue
  let some checked := index.checked[decl.object]?
    | throw (fail DiagnosticCode.unavailableNativeContract s!"No current native classification for '{decl.object.native}'")
  let some role := NativeLean.NativeRole.ofName? key.role
    | throw (fail DiagnosticCode.invalidNativeContract "Invalid native dependency role")
  let requirement : RequirementKey := ⟨.declaration key decl.object, key.role⟩
  let some contract := index.requirements[requirement]?
    | throw (fail DiagnosticCode.unavailableNativeContract "Dependency has no exact checked native contract")
  unless checked.roles.contains role && decl.projection == role.projection &&
      contract.expected == .check role.validator && contract.coverage == .dependencyClosure &&
      decl.required.contains requirement do
    throw (fail DiagnosticCode.invalidNativeContract "Dependency has no exact contract for its selected native role")
  if role != .statement then
    let statement : RequirementKey := ⟨.declaration (key.base.keyFor `statement) decl.object, `statement⟩
    unless contract.prerequisites.contains statement && index.requirements.contains statement do
      throw (fail DiagnosticCode.invalidNativeContract "A body role must depend on its own selected statement")
  return requirement

private def UseIndex.resolveNative (index : UseIndex) (base : RealizationBase) (demand : UseDemand)
    (edge : SelectedUse) : SelectedUse := Id.run do
  let kind := (index.nodes[base.node]?).getD .lemma
  let predicted := if demand == .statement then `statement else
    if kind.isTheoremLike then `proof else `implementation
  let predicted := base.keyFor predicted
  let objects := index.native[base]?.getD {}
  if objects.isEmpty then
    let diagnostic := match index.resolveExact predicted with
      | .error issue => issue
      | .ok _ => endpointFailure DiagnosticCode.unavailableNativeContract predicted "Dependency has no ordinary native declarations"
    return { edge with targets := #[predicted], diagnostic := some diagnostic }
  let mut targets := #[]
  let mut requirements := #[]
  let mut diagnostics := #[]
  for (object, owners) in objects do
    let sourceIssue := owners.findSome? fun (_, decl) =>
      decl.sourceIssues.find? (fun diagnostic => diagnostic.code == DiagnosticCode.nativeRoleDisagreement ||
        diagnostic.code == DiagnosticCode.missingDeclaration)
    let classified := index.checked[object]?.filter fun checked =>
      !checked.roles.isEmpty && !checked.status.isMissing
    let exact := if sourceIssue.isSome then predicted else
      (classified.map fun checked => base.keyFor (NativeLean.roleForAxis checked.roles demand.axis).toName).getD predicted
    let selection : Except Diagnostic RequirementKey := do
      if let some issue := sourceIssue then throw issue
      unless classified.isSome do
        throw (endpointFailure DiagnosticCode.unavailableNativeContract predicted
          s!"No current native classification for '{object.native}'")
      letI : Ord (RealizationKey × Declaration) := ⟨fun a b => (compare a.1 b.1).then (compare a.2 b.2)⟩
      let candidates := canonical (owners.filter (·.1 == exact))
      match candidates with
      | #[(key, declaration)] => index.nativeContract key declaration
      | #[] => throw (endpointFailure DiagnosticCode.unavailableNativeContract exact "Missing exact native role")
      | _ => throw (endpointFailure DiagnosticCode.ambiguousNativeContract exact "Several ordinary owners provide the exact native role")
    match selection with
    | .error issue =>
      targets := targets.push exact
      diagnostics := diagnostics.push issue
    | .ok key =>
      if let some model := key.subject.realization? then targets := targets.push model
      requirements := requirements.push key
  return { edge with
    targets := canonical targets, requirements := canonical requirements
    diagnostic := (canonical diagnostics)[0]? }

/-- Resolve a persisted native base against every current declaration at that base. -/
def selectNativeTarget (input : Input)
    (nativeChecks : Std.HashMap ObjectKey NativeLean.CheckedDeclaration)
    (base : RealizationBase) (demand : UseDemand) : Except Diagnostic (Array RequirementKey) :=
  let models := (normalizeRealizations input.realizations).1
  let index := UseIndex.build input nativeChecks models
  (index.resolveNative base demand {
    use := { source := base.keyFor demand.axis, target := .reachedBase base demand }
    sourceContext := Context.forSystem `lean base.origin }).selected

private def UseIndex.resolve (index : UseIndex) (edge : SelectedUse) : SelectedUse := Id.run do
  let use := edge.use
  let system := edge.sourceContext.system
  let exact (key : RealizationKey) (proseFallback : Bool := false) : SelectedUse := Id.run do
    let edge := { edge with targets := #[key] }
    let model := index.resolveExact key proseFallback
    match model with
    | .error issue => return { edge with diagnostic := some issue }
    | .ok target =>
      if system != some `lean then return edge
      if target.context.system != system || target.declarations.isEmpty then
        return { edge with diagnostic := some (endpointFailure DiagnosticCode.unavailableNativeContract key
          "Exact native dependency has no Lean declaration to check") }
      let mut requirements := #[]
      let mut diagnostics := #[]
      for decl in target.declarations do
        match index.nativeContract key decl with
        | .ok requirement => requirements := requirements.push requirement
        | .error issue => diagnostics := diagnostics.push issue
      return { edge with requirements := canonical requirements, diagnostic := (canonical diagnostics)[0]? }
  let foreign (node : Name) : SelectedUse :=
    { edge with diagnostic := some {
      code := DiagnosticCode.unavailableNativeContract, subject := node.toString
      message := "This formal system requires an exact authored dependency target" } }
  let selfDependency := { edge with diagnostic := some (endpointFailure DiagnosticCode.invalidNativeContract
    use.source "A Lean base cannot depend on itself") }
  match use.target with
  | .exact key => return exact key
  | .reachedBase base demand =>
    if system == some `lean && base.format == `lean then
      if use.source.base == base then return selfDependency
      return index.resolveNative base demand edge
    return foreign base.node
  | .bare node demand =>
    if system == some `lean then
      let base : RealizationBase := ⟨node, use.source.origin, `lean⟩
      if use.source.base == base then return selfDependency
      return index.resolveNative base demand edge
    if system.isSome then return foreign node
    let key (format : Name) : RealizationKey := ⟨node, use.source.origin, format, `statement⟩
    let candidates := #[`verso, `versodocstring, `docstring, `markdown, `lean].map key
    let selected := candidates.find? fun key => (index.models[key]?).any (! ·.isPlanned)
    return exact (selected.getD (key `verso)) (proseFallback := selected.isNone)

private def selectUses (collected : Collected) : Except (Array Diagnostic) (Array SelectedUse) := do
  let (models, issues) := normalizeRealizations collected.input.realizations
  unless issues.isEmpty do throw issues
  let index := UseIndex.build collected.input collected.nativeChecks models
  let mut resolved : Array SelectedUse := #[]
  let mut byDestination : Std.HashMap (RealizationKey × Option AuthoredTarget × List RealizationKey) Nat := {}
  let mut intents : Std.HashMap (RealizationKey × RealizationKey × Bool) Data.UseIntent := {}
  for use in collected.uses do
    let some source := index.models[use.source]? | do
      resolved := resolved.push {
        use, sourceContext := { system := (expectedSystem? use.source.format).join, project := use.source.origin }
        diagnostic := some (endpointFailure DiagnosticCode.missingUseRealization use.source
          "An authored use requires its exact source realization") }
      continue
    let edge := index.resolve { use, sourceContext := source.context }
    for target in edge.targets do
      let key := (use.source, target, use.origin == .manual)
      -- Equal-authority intents for the same exact incidence are an atomic
      -- admission error, including when the two selectors spell it differently.
      if (intents[key]?).any (· != use.intent) then
        throw #[endpointFailure DiagnosticCode.conflictingDependencyIntents use.source
          s!"Conflicting equal-authority dependency intents for {target.address}"]
      intents := intents.insert key use.intent
    let unresolved := if edge.targets.isEmpty then some use.target else none
    let pair := (use.source, unresolved, edge.targets.toList)
    if let some previous := byDestination[pair]? then
      let prior := resolved[previous]!
      -- Preserve manual authority. At equal authority, keep the strongest
      -- demand even when both selectors reach the same prose statement.
      let wins := if use.origin == prior.use.origin then
          (compare prior.use.target.demand use.target.demand).then (compare use prior.use) == .lt
        else use.origin == .manual
      let chosen := if wins then edge else prior
      let result := { chosen with
        requirements := canonical (prior.requirements ++ edge.requirements)
        diagnostic := (canonical (prior.diagnostic.toArray ++ edge.diagnostic.toArray))[0]? }
      resolved := resolved.set! previous result
    else
      byDestination := byDestination.insert pair resolved.size
      resolved := resolved.push edge
  return resolved

/-- A mechanical check of contract selection, not a proof checker. Only this
actual selection computation can produce its observation. Target failures remain
inspectable edge diagnostics; the gate makes them block the Blueprint closure
without turning a missing edge into a nonexistent prerequisite key. -/
private def connectUses (collected : Collected) (uses : Array SelectedUse) : Collected := Id.run do
  -- Only ordinary capture owns automatic native prerequisite wiring. Authored
  -- reviews/checks may use the same names and even the same native validators.
  -- Index the generated contracts once, before adding any selection requirements.
  let nativeContracts := collected.input.requirements.foldl
    (init := ({} : Std.HashMap RequirementKey Name)) fun out record =>
      if record.value.coverage == .dependencyClosure &&
          record.value.expected.isNativeDeclarationCheck &&
          record.provenance.generated then
        match record.value.expected with
        | .check validator => out.insert record.value.key validator
        | _ => out
      else out
  let usesBySource := uses.foldl (init := ({} : Std.HashMap RealizationKey (Array SelectedUse))) fun out edge =>
    out.alter edge.use.source fun found => some ((found.getD #[]).push edge)
  let authoredBySource := (canonical collected.uses).foldl (init := ({} : Std.HashMap RealizationKey (Array AuthoredUse)))
    fun out use => out.alter use.source fun found => some ((found.getD #[]).push use)
  let mut collected := collected
  let mut additions : Std.HashMap RequirementKey (Array RequirementKey) := {}
  for model in collected.input.realizations.map (·.value) do
    let relevant := usesBySource[model.key]?.getD #[]
    if relevant.isEmpty || model.isPlanned then continue
    if model.context.system.isNone then
      let content := (Json.arr ((authoredBySource[model.key]?.getD #[]).map BindingEncoding.authoredUse)).compress
      let subject := Subject.realization model.key
      let record := contribution `authoredUses (BindingEncoding.realizationKey model.key)
        ({ subject, name := `blueprint.authoredUses, content } : BindingInput)
      collected := { collected with input.bindingInputs := collected.input.bindingInputs.push record }
      continue
    if model.context.system != some `lean then continue
    let some role := NativeLean.NativeRole.ofName? model.key.role | continue
    for declaration in model.declarations do
      let subject := Subject.declaration model.key declaration.object
      let name := model.key.role
      let validator := role.validator
      let key : RequirementKey := ⟨subject, name⟩
      unless nativeContracts[key]? == some validator do continue
      let selectionKey : RequirementKey := ⟨subject, name ++ `dependencySelection⟩
      let bindings := relevant.map fun edge =>
        let part := edge.bindingData
        (part.compress, part)
      let bindings := (bindings.qsort fun left right => left.1 < right.1).map (·.2)
      let failures := relevant.filterMap fun edge => match edge.selected with
        | .error diagnostic => some diagnostic | .ok _ => none
      additions := additions.insert key (#[selectionKey] ++ relevant.flatMap (·.requirements))
      collected := { collected with input := { collected.input with
        requirements := collected.input.requirements.push (contribution `requirement (BindingEncoding.requirementKey selectionKey) {
          key := selectionKey, expected := .check dependencySelectionValidator })
        bindingInputs := collected.input.bindingInputs.push (contribution `dependencySelection (BindingEncoding.requirementKey selectionKey) {
          subject, name := selectedUses, requirement := some selectionKey
          content := (Json.arr bindings).compress }) } }
      collected := recordObservation collected selectionKey (.check {
        validator := dependencySelectionValidator
        outcome := if failures.isEmpty then .passed else .unavailable
        explanation := if failures.isEmpty then "Every dependency selected its exact current native contract"
          else (toJson (canonical failures)).compress })
  if additions.isEmpty then return collected
  return { collected with input.requirements := collected.input.requirements.map fun record =>
    if !record.provenance.generated then record else
    match additions[record.value.key]? with
    | none => record
    | some keys => { record with value.prerequisites := canonical (record.value.prerequisites ++ keys) } }

/-- Derive edge-local own-type observations from the real native declaration
checks already run for this capture. This reuses only the underlying checked
fact; `finish later binds each copy to its exact `proves contract. -/
private def attachOwnTypeObservations (collected : Collected) : Collected := Id.run do
  let mut collected := collected
  for requirement in collected.input.requirements do
    let .proves witness := requirement.value.expected | continue
    let observation := match collected.nativeChecks[witness]? with
      | some checked =>
        .check { checked.body with validator := NativeLean.ownTypeValidator }
      | none =>
        .check {
          validator := NativeLean.ownTypeValidator
          declaration := some witness
          outcome := .unavailable
          explanation := "No native declaration check in this capture applies to the selected witness" }
    collected := recordObservation collected requirement.value.key observation
  return collected

private def assemble [Monad m] (providers : Providers m) (p : Plan) : ExceptT (Array Diagnostic) m Collected := do
  unless p.raw.initialIssues.isEmpty do full (.error (canonical p.raw.initialIssues))
  collectOrdinary providers p >>= collectAuthored providers p

/-- Ordinary captures feed graph JSON and readable CLI selectors. Validate the
complete public label set once; pure registries may still use arbitrary Names. -/
private def publicLabelIssues (labels : Array Name) : Array Diagnostic := Id.run do
  let mut seen : Std.HashMap String Name := {}
  let mut issues := #[]
  for label in labels do
    let spelling := Data.Label.publicString label
    if label.isAnonymous || spelling.trimAscii.isEmpty || label.toString.toName != label then
      issues := issues.push {
        code := DiagnosticCode.unsupportedPublicLabel, subject := label.toString
        message := "Blueprint public labels must be nonempty and round-trip through Lean name JSON; choose an explicit string label" }
    else
      match seen[spelling]? with
      | some previous =>
        if previous != label then
          issues := issues.push {
            code := DiagnosticCode.ambiguousPublicLabel, subject := spelling
            message := s!"Distinct labels '{previous}' and '{label}' share the public spelling '{spelling}'; use distinct explicit labels" }
      | none => seen := seen.insert spelling label
  return canonical issues

/-- Bind captured observations to the checked structural input and admit the
whole evidence batch atomically. -/
private def finish (p : Plan) (collected : Collected) : Except (Array Diagnostic) Snapshot := do
  let labels := collected.input.nodes.map (·.value.label) ++ collected.uses.map (fun use => use.target.node)
  let groups := collected.input.nodes.filterMap fun record =>
    record.value.parent.map (fun label => (show Name from label))
  let labelIssues := publicLabelIssues labels ++ publicLabelIssues groups
  unless labelIssues.isEmpty do throw labelIssues
  let useKeys := (collected.uses.map (·.source)) ++ collected.uses.filterMap (fun use =>
    match use.target with
    | .exact key => some key
    | .reachedBase base demand => some (base.keyFor demand.axis)
    | .bare .. => none)
  let (policies, _) ← (Policies.effective p.raw.optionPolicies
    (p.raw.authored.flatMap (·.authored.policies)) p.raw.projects).mapError (#[·])
  let expanded ← Policies.expand collected.input policies collected.observedRoles
  let keyIssues := publicRealizationKeyIssues (expanded.input.allReferencedRealizationKeys ++ useKeys)
  unless keyIssues.isEmpty do throw keyIssues
  let collected := { collected with
    input := expanded.input
    sourceDiagnostics := collected.sourceDiagnostics.addNode .anonymous expanded.diagnostics }
  let uses ← selectUses collected
  let sourceDiagnostics := uses.foldl (init := collected.sourceDiagnostics) fun diagnostics edge =>
    if let some issue := edge.diagnostic.filter (·.code == DiagnosticCode.missingUseRealization) then
      diagnostics.addNode edge.source #[issue]
    else diagnostics
  let collected := connectUses { collected with sourceDiagnostics } uses
  let collected := attachOwnTypeObservations collected
  let registry ← admitWithEvidence collected.input fun bindingFor =>
    collected.observations.mapM fun (provenance, key, observation) => do
      let some binding := bindingFor key
        | throw #[{
            code := DiagnosticCode.missingBinding, subject := key.name.toString,
            message := "Complete candidate has no contract binding", provenance := canonical #[provenance] }]
      return { provenance, value := { id := provenance.id, requirement := key, binding, observation } }
  let frontierIssues := Informal.Frontier.publicKeyIssues registry (collected.sourceDiagnostics.documents.map (·.1))
  unless frontierIssues.isEmpty do throw frontierIssues
  let ordinaryByNode := ordinaryNativeByNode registry.contributions
  let ordinaryKeys := ordinaryByNode.fold (fun keys _ models =>
    models.foldl (fun keys model => keys.insert model.key) keys) ({} : Std.HashSet RealizationKey)
  return ({
    registry, uses, ordinaryByNode, ordinaryKeys, policyOwners := expanded.owners
    destinationRoles := expanded.destinationRoles
    checkedByObject := collected.nativeChecks
    hiddenUseSources := collected.hiddenUseSources
    docstringBlocks := collected.docstringBlocks
    sourceDiagnostics := {
      nodes := canonicalDiagnostics collected.sourceDiagnostics.nodes
      documents := canonicalDiagnostics collected.sourceDiagnostics.documents }
    nativeChecks := (collected.nativeChecks.toArray.qsort fun a b => compare a.1 b.1 == .lt).map (·.2) } : Snapshot).withUses uses

private def batchIssue (code family subject : String) : Array Diagnostic := #[{
  code, subject := s!"{family}:{subject}", message := "Malformed capture observation batch" }]

/-- Index answers by the request they answer. Insertion order has no meaning;
two answers to one request are rejected. -/
private def indexResults [BEq κ] [Hashable κ] (family : String) (subject : κ → String)
    (entries : Array (ResultEntry κ α)) : Except (Array Diagnostic) (Std.HashMap κ α) := do
  let mut table := {}
  for entry in entries do
    if table.contains entry.request then
      throw (batchIssue DiagnosticCode.duplicateObservation family (subject entry.request))
    table := table.insert entry.request entry.result
  return table

/-- The answer to `request`, which must agree with the request by content. -/
private def answerFor [BEq κ] [Hashable κ] (family subject : String) (table : Std.HashMap κ α)
    (request : κ) (agrees : α → Bool := fun _ => true) : ExceptT (Array Diagnostic) Id α := do
  let some result := table.get? request
    | full (.error (batchIssue DiagnosticCode.missingObservation family subject))
  unless agrees result do full (.error (batchIssue DiagnosticCode.mismatchedObservation family subject))
  return result

/-- Content checks apply to successful answers; provider failures carry no content. -/
private def whenOk (agrees : α → Bool) : Except ε α → Bool
  | .ok value => agrees value
  | .error _ => true

private def associatedMatches (request : NativeRequest) (prepared : NativeSource.Prepared) : Bool :=
  request.present && prepared.canonical == request.name &&
    prepared.declaration == ⟨⟨some `lean, request.context.project⟩, request.name.toString⟩ &&
    request.moduleName?.all (fun owner => !owner.isAnonymous && owner == prepared.moduleName) &&
    request.range?.all (· == prepared.ranges.range) &&
    request.selectionRange?.all (· == prepared.ranges.selectionRange)

/-- Evaluate the plan with one request-keyed table per observation family.
Table construction rejects duplicate requests. The recipe looks up each request
it makes and checks that its answer agrees with the request. Production uses
`observe` to obtain fresh facts before evaluation. -/
def evaluate (p : Plan) (observations : Observations) : Except (Array Diagnostic) Snapshot := do
  let documents ← indexResults "document" (·.key.path) observations.documents
  let native ← indexResults "native" (·.name.toString) observations.native
  let documented ← indexResults "documented" (·.name.toString) observations.documented
  let checks ← indexResults "check" (·.witness.native) observations.checks
  let specifications ← indexResults "specification" (·.expected.toString) observations.specifications
  let expected ← indexResults "expected" (·.expected.toString) observations.expected
  let providers : Providers Id := {
    document := fun request =>
      answerFor "document" request.key.path documents request
        (fun answer => answer.1.key == request.key && answer.1.format == request.format)
    native := fun request =>
      answerFor "native" request.name.toString native request (whenOk (associatedMatches request))
    documented := fun request =>
      answerFor "documented" request.name.toString documented request
        (whenOk (fun value => associatedMatches request value.toPrepared))
    check := fun request =>
      answerFor "check" request.witness.native checks request (whenOk fun value =>
        value.declaration == request.witness)
    specification := fun request =>
      answerFor "specification" request.expected.toString specifications request
    expected := fun request =>
      answerFor "expected" request.expected.toString expected request (whenOk fun checked =>
        checked.observation.witness == request.witness && checked.goal.documents.isEmpty &&
          checked.goal.context == request.witness.context) }
  let collected ← (assemble providers p).run
  finish p collected

/-- Execute the observation phase, converting ordinary exceptions to diagnostics.
Lean runtime resource exceptions and interrupts propagate; they cannot produce
partial observations. Environment, metavariables and info state are restored on
every exit, while traces are retained. This is also the scope used by `observe. -/
def withObservationState (action : TermElabM (Except (Array Diagnostic) α)) :
    TermElabM (Except (Array Diagnostic) α) := do
  let saved ← Term.saveState
  try
    action
  catch exception =>
    return .error #[{ code := DiagnosticCode.captureFailed, subject := "Blueprint", message := ← exception.toMessageData.toString }]
  finally
    saved.restore (restoreInfo := true)

/-- Answer each distinct request once. A request the plan lists several times
shares its one answer, so the answers hold at most one entry per request. -/
private def answerOnce [Monad m] [MonadLiftT (ST IO.RealWorld) m] [BEq κ] [Hashable κ]
    (answers : IO.Ref (Std.HashMap κ α)) (request : κ) (provide : m α) : m α := do
  if let some result := (← answers.get)[request]? then return result
  let result ← provide
  answers.modify (·.insert request result)
  return result

private def entries [BEq κ] [Hashable κ] (answers : Std.HashMap κ α) : Array (ResultEntry κ α) :=
  answers.toArray.map fun (request, result) => { request, result }

initialize registerTraceClass `blueprint.capture.inspection
initialize registerTraceClass `blueprint.capture.docstring

/-- One effect scope for all providers, including dependent expected goals.
The supplied reader is a byte-reading seam for tests, not a native-success hook.
Physical reads are shared for authored external documents. Lean observations
come from the compiled environment.
Environment, metavariables and info state are restored even on exceptions. -/
def observe (p : Plan) (readFile : System.FilePath → IO String := IO.FS.readFile) :
    TermElabM (Except (Array Diagnostic) Observations) := withObservationState do
    let snapshot ← liftM <| IO.mkRef (#[] : Array (System.FilePath × String))
    let reader (path : System.FilePath) : IO String := do
      let physical ← IO.FS.realPath path
      if leanArtifactPath physical.toString then
        throw (IO.userError "Expected an external source, not a Lean artifact")
      if let some (_, text) := (← snapshot.get).find? (·.1 == physical) then return text
      let text ← readFile physical
      snapshot.modify (·.push (physical, text))
      return text
    let semantics ← NativeLean.newSemanticContext
    let inspection ← Data.newSorryInspectionSession
    let preparedBatch ← liftM <| IO.mkRef false
    let documents ← liftM <| IO.mkRef ({} : Std.HashMap DocumentRequest (Document × Array Diagnostic))
    let native ← liftM <| IO.mkRef ({} : Std.HashMap NativeRequest (Except Diagnostic NativeSource.Prepared))
    let documented ← liftM <| IO.mkRef ({} : Std.HashMap NativeRequest (Except Diagnostic NativeSource.Documented))
    let compiledDocstrings ← liftM <| IO.mkRef ({} : Std.HashMap Name NativeSource.CompiledDocstring)
    let compileDocstring name doc := answerOnce compiledDocstrings name do
      trace[blueprint.capture.docstring] "Compiled docstring for {name}"
      NativeSource.compileDocstring name doc
    let checks ← liftM <| IO.mkRef ({} : Std.HashMap CheckRequest (Except Diagnostic NativeLean.CheckedDeclaration))
    let specifications ← liftM <| IO.mkRef ({} :
      Std.HashMap SpecificationRequest (Except (Array Diagnostic) Unit))
    let expected ← liftM <| IO.mkRef ({} : Std.HashMap ExpectedKey (Except Diagnostic NativeLean.Checked))
    let providers : Providers TermElabM := {
      document := fun key => answerOnce documents key (readDocument reader key)
      native := fun job => answerOnce native job do
        match ← request job with
        | .error issue => pure (.error issue)
        | .ok request => NativeSource.prepare request semantics
      documented := fun job => answerOnce documented job do
        match ← request job with
        | .error issue => pure (.error issue)
        | .ok request => NativeSource.prepareDocumented request semantics compileDocstring
      check := fun job => answerOnce checks job do
        unless ← preparedBatch.get do
          NativeLean.prepareDeclarations inspection p.scheduledChecks
          preparedBatch.set true
        NativeLean.checkDeclaration job.project job.witness (some inspection)
      specification := fun key => answerOnce specifications key
        (ownedDefinition key.expected key.provenance).run
      expected := fun key => answerOnce expected key
        (NativeLean.checkSpecification key.project key.witness key.expected #[] semantics inspection) }
    -- Shared pure recipe resolves dependent arguments and ordered fatal checks.
    -- Its temporary input is not admitted and never escapes this boundary.
    match ← (assemble providers p).run with
    | .error issues => return .error issues
    | .ok _ =>
      if ← isTracingEnabledFor `blueprint.capture.inspection then
        let work ← inspection.work
        trace[blueprint.capture.inspection] "Declaration inspections: {work.declarationInspections}; dependency edge visits: {work.edgeVisits}; certificate scans: {work.certificateScans}"
      return .ok {
        documents := entries (← documents.get), native := entries (← native.get)
        documented := entries (← documented.get)
        checks := entries (← checks.get), specifications := entries (← specifications.get)
        expected := entries (← expected.get) }
initialize registerTraceClass `blueprint.capture

/-- Fresh observation followed by pure, atomic evaluation. Timings include the
shared ordered recipe in observe; they are not provider-only microbenchmarks. -/
def capture : TermElabM (Except (Array Diagnostic) Snapshot) := do
  let options ← getOptions
  let env ← getEnv
  let state := Environment.informalExt.getState env
  let raw := Raw.ofState state (state.rootProjects env)
  let option := if options.contains `verso.blueprint.policies then some (Environment.verso.blueprint.policies.get options) else none
  let optionPolicies ← match Policies.parseOption option with
    | .ok policies => pure policies
    | .error issue => return .error #[issue]
  let projects := (← Environment.sourceProject?).map (#[·]) |>.getD raw.projects
  match Policies.effective optionPolicies (raw.authored.flatMap (·.authored.policies)) projects with
  | .error issue => return .error #[issue]
  | .ok (_, fallback) =>
    if let some project := fallback then
      unless (Environment.policyWarnings.getState (← getEnv)).contains project do
        modifyEnv fun env => Environment.policyWarnings.modifyState env (·.insert project)
        logWarning m!"Blueprint selected the implicit Verso-to-Lean policy for '{project}'. Set 'verso.blueprint.policies' explicitly to configure it."
  let p := plan { raw with projects, optionPolicies }
  let started ← IO.monoMsNow
  let observed ← observe p
  let observedAt ← IO.monoMsNow
  trace[blueprint.capture] "observe: {observedAt - started} ms"
  match observed with
  | .error issues => return .error issues
  | .ok observations =>
    let result := evaluate p observations
    -- Force pure evaluation before sampling the end of the phase.
    let ok := result.isOk
    let evaluatedAt ← IO.monoMsNow
    trace[blueprint.capture] "evaluate: {evaluatedAt - observedAt} ms (success: {ok})"
    return result

end Informal.Realizations.Capture
