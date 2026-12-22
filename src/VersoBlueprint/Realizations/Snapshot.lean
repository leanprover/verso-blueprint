/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Realizations.Capture
public import VersoBlueprint.Realizations.Frontier

public section

/-! Read-only projections of an admitted Blueprint assessment. -/

namespace Informal.Realizations.Assessment

open Lean Meta Elab Term Validation Translations SourceData Capture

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

def SelectedUse.bindingData (edge : SelectedUse) : Json :=
  BindingEncoding.selectedUse edge.use.source.base (some edge.use.source.role) edge.sourceContext
    edge.axis edge.use.target edge.use.origin edge.use.intent edge.selected

private def canonicalDiagnostics [Ord α] [BEq α] (issues : Array (α × Diagnostic)) :
    Array (α × Diagnostic) :=
  letI : Ord (α × Diagnostic) := ⟨fun a b => (compare a.1 b.1).then (compare a.2 b.2)⟩
  canonical issues

private def indexUses (uses : Array SelectedUse) : Std.HashMap Name (Array SelectedUse) :=
  uses.foldl (init := {}) fun out edge =>
    out.alter edge.source fun found => some ((found.getD #[]).push edge)

structure Snapshot where
  registry : Registry
  /-- Presentation provenance only. Equal checked specifications can have
  different names, so these names must never decide contract equality. -/
  specificationNames : Std.HashMap RealizationKey (Array Name) := {}
  uses : Array SelectedUse
  private usesByNode : Std.HashMap Name (Array SelectedUse) := indexUses uses
  private policyOverrides : Std.HashMap TranslationKey Policies.Obligation := {}
  private destinationRoles : Policies.DestinationRoles := {}
  private checkedByObject : Std.HashMap ObjectKey NativeLean.CheckedDeclaration := {}
  hiddenUseSources : Std.HashSet RealizationKey := {}
  /-- Verified own docstring selections, including those without canonical review content. -/
  docstringBlocks : Std.HashMap DocumentKey PreparedBlocks := {}
  /-- Source/provider diagnostics are distinct from native proof outcomes. -/
  sourceDiagnostics : SourceDiagnostics := {}
  /-- Fresh native classification for inventory only; Registry remains completion authority. -/
  nativeChecks : Array NativeLean.CheckedDeclaration := #[]

/-- The obligation delivered by an admitted translation, including an explicit override.
A generated key alone does not establish that the translation is still active. -/
def Snapshot.policyFor? (snapshot : Snapshot) (key : TranslationKey) : Option Policies.Obligation := do
  let relation ← snapshot.registry.translation? key
  Policies.obligation? snapshot.policyOverrides relation.key

/-- Build a minimal snapshot from an admitted registry and selected uses, keeping
private lookup indexes consistent. -/
def Snapshot.ofRegistry (registry : Registry) (uses : Array SelectedUse := #[]) : Snapshot :=
  { registry, uses }

/-- Index the exact edges for both node-local queries and batched projections. -/
def Snapshot.withUses (snapshot : Snapshot) (uses : Array SelectedUse) : Snapshot :=
  { snapshot with uses, usesByNode := indexUses uses }

/-- Replace verified own-docstring selections while keeping private snapshot indexes intact. -/
def Snapshot.withDocstringBlocks (snapshot : Snapshot)
    (docstringBlocks : Std.HashMap DocumentKey PreparedBlocks) : Snapshot :=
  { snapshot with docstringBlocks }

/-- Replace source/provider diagnostics while keeping private snapshot indexes intact. -/
def Snapshot.withSourceDiagnostics (snapshot : Snapshot)
    (sourceDiagnostics : SourceDiagnostics) : Snapshot :=
  { snapshot with sourceDiagnostics }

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

/-- Effective references for one display axis, shared by graph and traversal.
Merge only after filtering visibility and choosing the axis. -/
def Snapshot.defaultGraphUses (snapshot : Snapshot) (label axis : Name) : Array Data.UseRef :=
  Data.UseRef.mergeByLabel #[] <| (snapshot.defaultVisibleUses label).filterMap fun use =>
    use.use.graphRef?.bind fun (useAxis, ref) => if useAxis == axis then some ref else none

/-- Aggregate provider errors, including authored documents not used by a node.
This is a view of the scoped errors, not a separately maintained inventory. -/
def Snapshot.diagnostics (snapshot : Snapshot) : Array Diagnostic :=
  canonical (snapshot.sourceDiagnostics.nodes.map (·.2) ++ snapshot.sourceDiagnostics.documents.map (·.2))

/-- The ordinary source producer's native models, derived from the admitted
contributions. Full authored alternatives remain available in `registry`. -/
def Snapshot.nativeRealizationsFor (snapshot : Snapshot) (label : Name) : Array Realization :=
  snapshot.registry.ordinaryNativeRealizationsFor label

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
    let key : RequirementKey := .named (.declaration model.key declaration.object) model.key.role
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

private structure SourceDiagnosticIndex where
  nodes : Std.HashMap Name (Array Diagnostic)
  documents : Std.HashMap DocumentKey (Array Diagnostic)

private def indexSourceDiagnostics (diagnostics : SourceDiagnostics) : SourceDiagnosticIndex :=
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
    let diagnosticIndex := indexSourceDiagnostics snapshot.sourceDiagnostics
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
  let diagnosticIndex := indexSourceDiagnostics snapshot.sourceDiagnostics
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

private def Snapshot.ordinaryRequirements (snapshot : Snapshot) : Std.HashSet RequirementKey :=
  snapshot.registry.nodes.foldl (fun keys node =>
    (snapshot.nativeCheckContracts (snapshot.nativeRealizationsFor node.label)).foldl (fun keys contract =>
      if let some (key, _) := contract.required then keys.insert key else keys) keys)
    ({} : Std.HashSet RequirementKey)

/-- Live graphs and summaries need native readiness without exporting document
selections, evidence or relation records. A generated site reuses its frontier. -/
def Snapshot.actionableStageMap (snapshot : Snapshot) : NameMap String :=
  Frontier.stagesForActions (Frontier.nativeActions snapshot.registry snapshot.ordinaryRequirements)

/-- Export navigation with the document bodies referenced by its selections. -/
def Snapshot.frontierWithDocuments (snapshot : Snapshot) :
    Informal.Frontier.Work × Array RealizationDocuments.Payload :=
  Informal.Frontier.capture snapshot.registry (snapshot.uses.map fun edge => {
    source := edge.use.source
    authoredSelector := edge.use.target
    selectedTargets := edge.targets
    edgePurpose := if edge.sourceContext.system.isNone then .citation else .validation
    resolutionOutcome := { requirements := edge.requirements, diagnostic := edge.diagnostic }
    origin := edge.use.origin
    intent := edge.use.intent
    defaultVisible := !snapshot.hiddenUseSources.contains edge.use.source
    ordinaryNative := snapshot.registry.isOrdinaryNativeRealization edge.use.source
  }) snapshot.ordinaryRequirements snapshot.policyOverrides snapshot.destinationRoles
    snapshot.nodeSourceDiagnostics snapshot.specificationNames

/-- Compute navigation and readiness without selecting completion requests.
Use `completionWithFrontier` to export counts and unfinished work together. -/
def Snapshot.frontier (snapshot : Snapshot) : Informal.Frontier.Work :=
  snapshot.frontierWithDocuments.1

/-- Fold registry standings for the ordinary native realizations of one label. -/
def Snapshot.assessmentFor (snapshot : Snapshot) (label : Name) : NodeAssessment := Id.run do
  let models := snapshot.nativeRealizationsFor label
  if models.isEmpty then return {}
  let axiomLike := (snapshot.nativeCheckContracts models).any fun check =>
    snapshot.checkedByObject[check.object]?.any fun checked =>
      checked.status.isAxiomLike && snapshot.acceptsNativeCheck check checked
  return models.foldl (init := { axiomLike }) fun assessment model =>
    assessment.addNativeStanding model.key.role (snapshot.registry.standingFor (.realization model.key))

/-- Compute the display assessment once for each label in this capture. -/
def Snapshot.assessmentMap (snapshot : Snapshot) : Lean.NameMap NodeAssessment :=
  snapshot.registry.nodes.foldl (fun map node =>
    map.insert node.label (snapshot.assessmentFor node.label)) {}


/-- Build all derived indexes from the same admitted result. -/
def Snapshot.ofAssessment (facts : Facts) (registry : Registry) (uses : Array SelectedUse)
    (expanded : Policies.Expanded) (diagnostics : SourceDiagnostics) : Snapshot := {
  registry, uses, policyOverrides := expanded.policyOverrides
  specificationNames := facts.goals.foldl (init := {}) fun names fact =>
    names.alter fact.request.target fun found => some ((found.getD #[]).push fact.request.expected)
  destinationRoles := expanded.destinationRoles
  checkedByObject := facts.nativeChecks
  hiddenUseSources := facts.hiddenUseSources
  docstringBlocks := facts.docstringBlocks
  sourceDiagnostics := {
    nodes := canonicalDiagnostics diagnostics.nodes
    documents := canonicalDiagnostics diagnostics.documents }
  nativeChecks := (facts.nativeChecks.toArray.qsort fun a b => compare a.1 b.1 == .lt).map (·.2) }

end Informal.Realizations.Assessment
