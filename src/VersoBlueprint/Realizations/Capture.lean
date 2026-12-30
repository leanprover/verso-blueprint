/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Environment
public import VersoBlueprint.ExternalModuleSource
public import VersoBlueprint.Realizations.NativeSource

public section

/-! Plan and observe sources, then replay keyed answers into a policy-independent
inventory. Both interpreters check the same source identities in the same order. -/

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
def contribution (family : Name) (key : Json) (value : α) : Contribution α :=
  { provenance := {
      id := Name.mkSimple (toJson (Vir.nameKey family, key)).compress
      moduleName := `VersoBlueprint.Realizations.Capture
      source := "ordinary Blueprint source collection", generated := true }, value }

def authoredContribution (provenance : Provenance) (family : Name) (index : Nat) (value : α) : Contribution α :=
  { provenance := { provenance with
      id := Name.mkSimple (toJson (Vir.nameKey provenance.id, Vir.nameKey family, index)).compress
      generated := false }, value }

/-- Provider errors retain their request's identity independently of the
human-readable diagnostic subject, which may name a transitive dependency.
Shared authored documents are associated after complete model collection. -/
structure SourceDiagnostics where
  nodes : Array (Name × Diagnostic) := #[]
  documents : Array (DocumentKey × Diagnostic) := #[]
  deriving Repr, BEq

def SourceDiagnostics.addNode (diagnostics : SourceDiagnostics) (label : Name)
    (issues : Array Diagnostic) : SourceDiagnostics :=
  { diagnostics with nodes := diagnostics.nodes ++ issues.map (label, ·) }

/-- Lossless view of the fields consumed by capture; not another store. -/
structure Raw where
  nodes : Array (Name × Data.NodeInventory)
  registered : NameSet
  facts : List Contributions.Record
  authored : Array Environment.AuthoringRecord
  initialIssues : Array Diagnostic

/-- Supply a resolved inventory. The pure capture pipeline cannot infer dependencies
from Lean declarations and rejects outstanding inference inputs. -/
def Raw.ofState (state : Environment.State) : Raw := {
  nodes := state.inventory.toArray
  registered := state.nodeRegistrations.toArray.foldl (init := {}) fun names (name, registrations) =>
    if SourceData.hasConceptEvidence registrations.registrations
        ((state.inventory.find? name).any fun node => !node.nativeAssociations.isEmpty || node.priority.isSome) then
      names.insert name
    else names
  facts := state.factRecords
  authored := state.authoringRecords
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
  range? : Option Lsp.Range := none
  selectionRange? : Option Lsp.Range := none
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
  deriving Inhabited, BEq, Hashable

def ExpectedRequest.target (request : ExpectedRequest) : RealizationKey :=
  ⟨request.node, request.project, `lean, `proof⟩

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
          if source.isNamedDocstring then
            documented := some (.ok {
              context := ⟨some `lean, source.context.project⟩, name := adoption.canonical
              moduleName? := some adoption.moduleName, package? := adoption.package })
          else match selectedStatementAssociations `blueprint.directive adoption.consumerModule adoption.canonical with
          | #[association] =>
            if source.destination.realization.origin != association.realization.origin then
              documented := some (.error source.adoptedProjectIssue)
            else if association.reference.provenance.moduleName? != some adoption.moduleName then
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
          name, native := native ++ inline, check := { witness := .ofLean context name } }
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
  goals : Array (ResultEntry ExpectedRequest (Except Diagnostic Goal)) := #[]
  expected : Array (ResultEntry ExpectedKey (Except Diagnostic NativeLean.Checked)) := #[]

/-- The same assembly recipe is interpreted once with real providers and once
with pure table lookups. No admission happens in the provider interpreter. -/
private structure Providers (m : Type → Type) where
  document : DocumentRequest → ExceptT (Array Diagnostic) m (Document × Array Diagnostic)
  native : NativeRequest → ExceptT (Array Diagnostic) m (Except Diagnostic NativeSource.Prepared)
  documented : NativeRequest → ExceptT (Array Diagnostic) m (Except Diagnostic NativeSource.Documented)
  check : CheckRequest → ExceptT (Array Diagnostic) m (Except Diagnostic NativeLean.CheckedDeclaration)
  specification : SpecificationRequest → ExceptT (Array Diagnostic) m (Except (Array Diagnostic) Unit)
  goal : ExpectedRequest → ExceptT (Array Diagnostic) m (Except Diagnostic Goal)
  expected : ExpectedKey → ExceptT (Array Diagnostic) m (Except Diagnostic NativeLean.Checked)


/-- A provider result scoped to this source owner. A successful check on
another occurrence of the same object cannot repair a disagreement here. -/
structure NativeFact where
  base : RealizationBase
  witness : ObjectKey
  roles : Array Name
  checked : Except Diagnostic NativeLean.CheckedDeclaration

/-- Either a checked proposition alone or the result of also checking its
selected witness. The index preserves the exact author's contribution site. -/
structure GoalFact where
  request : ExpectedRequest
  index : Nat
  result : Goal ⊕ NativeLean.Checked

/-- A producer's inferred observations and explicit selectors. Preserve the
order between producers, including those supplying both kinds of use. -/
structure UseBatch where
  inferred : Array InferredUse := #[]
  authored : Array AuthoredUse := #[]

/-- Admission also checks dependencies internal to a label. -/
def UseBatch.selectors (batch : UseBatch) : Array AuthoredUse :=
  batch.inferred.map InferredUse.toUse ++ batch.authored

/-- Source data and answers before elaboration. Ordinary declarations carry
no generated contracts. Authored records pass through unchanged. -/
structure Facts where
  nodes : Array (Contribution Node) := #[]
  documents : Array (Contribution Document) := #[]
  objects : Array (Contribution ObjectObservation) := #[]
  realizations : Array (Contribution Realization) := #[]
  bindingInputs : Array (Contribution BindingInput) := #[]
  baseClassifications : Array (RealizationBase × Array Name) := #[]
  authored : Array Environment.AuthoringRecord := #[]
  declarations : Array NativeFact := #[]
  goals : Array GoalFact := #[]
  docstringBlocks : Std.HashMap DocumentKey PreparedBlocks := {}
  hiddenUseSources : Std.HashSet RealizationKey := {}
  sourceDiagnostics : SourceDiagnostics := {}
  uses : Array UseBatch := #[]
  observedRoles : Std.HashMap RealizationBase (Array Name) := {}
  nativeChecks : Std.HashMap ObjectKey NativeLean.CheckedDeclaration := {}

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
  if !node.accepted.autoDeps.isEmpty then
    some { code := DiagnosticCode.invalidNode, subject := node.label.toString
           message := "Unresolved automatic dependencies. Use Environment.resolvedState before Capture.Raw.ofState." }
  else if !raw.registered.contains node.label then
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

private def ordinaryUses (node : NodeStep) : Except Diagnostic UseBatch := do
  let authored := node.accepted.authoredUses ++ node.accepted.sources.flatMap SourceData.SourceSelection.adoptedUses
  let batch : UseBatch := { inferred := node.accepted.inferredUses, authored }
  if let some hit := batch.inferred.find? (fun h => h.owner.isAnonymous || h.reached.isAnonymous) then
    throw { code := "use-destination-mismatch", subject := hit.source.address
            message := "An inferred use requires both Lean declaration names" }
  let uses := batch.selectors
  if let some use := uses.find? (!SourceData.validUse node.label ·) then
    throw { code := "use-destination-mismatch", subject := use.source.address
            message := "Use must preserve an exact source and valid target" }
  let conflicts := NodeAssembly.useIntentIssues node.label uses
  if let some message := conflicts[0]? then
    throw { code := DiagnosticCode.conflictingDependencyIntents, subject := node.label.toString, message }
  return batch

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

private def collectOrdinary [Monad m] (providers : Providers m) (p : Plan) : ExceptT (Array Diagnostic) m Facts := do
  let mut collected : Facts := {}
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
      nodes := collected.nodes.push (contribution `node (toJson (Vir.nameKey label))
        (accepted.toConcept label label.toString))
      uses := collected.uses.push uses }
    let plannedBases := accepted.planning.foldl (init := ({} : Std.HashSet RealizationBase))
      (fun out (key, _) => out.insert key.base)
    for (key, context) in accepted.planning do
      let record := contribution `planning (toJson (BindingEncoding.realizationKey key, BindingEncoding.context context))
        ({ key, context, body := .planned } : Realization)
      collected := { collected with realizations := collected.realizations.push record }
    for step in node.realizations do
      let base := step.key
      let sources := step.sources.map (·.source)
      let associations := step.associations
      let context ← one (nativeContext step)
      let object := ObjectKey.ofLean context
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
          collected := { collected with baseClassifications := collected.baseClassifications.push (base, observed) }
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
          collected := { collected with documents := collected.documents.push selectedContribution }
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
          return some {
            object := witness,
            projection := nativeRole.projection,
            sourceIssues := match result.prepared with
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
              bindingInputs := collected.bindingInputs ++ nativeRoles.flatMap fun role =>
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
        collected := { collected with declarations := collected.declarations.push {
          base, witness, roles := declaration.roles, checked := declaration.checked } }
      for model in roleModels do
        collected := { collected with
          realizations := collected.realizations.push
            (contribution `realization (BindingEncoding.realizationKey model.key) model) }
  let objects := associationsByObject.toArray.map fun (key, association) =>
    let value : ObjectObservation := match association with
      | .ok () => { key, resolution := .resolved }
      | .error issues => {
        key, resolution := if issues.any (·.code == DiagnosticCode.missingDeclaration) then .missing else .unsupported
        explanation := (toJson (canonical issues)).compress }
    contribution `object (BindingEncoding.objectKey key) value
  return { collected with objects := objects }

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
    (collected : Facts) : ExceptT (Array Diagnostic) m Facts := do
  let mut collected := collected
  let ordinary := ordinaryNativeByNode collected.realizations
  let nodes := if p.authored.any (fun step => !step.goals.isEmpty) then
      Std.HashSet.ofArray (collected.nodes.map (·.value.label))
    else {}
  let supplied := Std.HashSet.ofArray (p.authored.flatMap fun step =>
    step.record.authored.realizations.filterMap fun model =>
      if model.isPlanned then none else some model.key)
  for step in p.authored do
    let record := step.record
    let issues := record.bindingInputIssues
    unless issues.isEmpty do full (.error issues)
    for (goalRequest, index) in step.goals.zipIdx do
      let node := goalRequest.node
      let key := goalRequest.target
      let context := Context.forSystem `lean record.project
      let models := (ordinary[node]?.getD #[]).filter (·.key.base == key.base)
      let proofs := models.filter (·.key == key)
      let noOwner : ExceptT (Array Diagnostic) m Unit :=
        reject DiagnosticCode.ambiguousNativeExpectation node.toString
          "Expected proposition requires one exact ordinary proof in its stored context" #[record.provenance]
      unless nodes.contains node do
        reject DiagnosticCode.missingNode node.toString "A proof request needs an existing node" #[record.provenance]
      -- A broken reference is an error even in a permissive document. Keep
      -- the original cause visible alongside the failed witness selection.
      let candidates := if proofs.isEmpty then models else proofs
      let issues := candidates.flatMap fun model => model.declarations.flatMap (·.sourceIssues)
      unless issues.isEmpty do
        full (.error (issues.push {
          code := DiagnosticCode.ambiguousNativeExpectation, subject := node.toString
          message := "Could not select a witness from the supplied references"
          provenance := #[record.provenance] }))
      if proofs.isEmpty then
        if supplied.contains key then noOwner
        full (← providers.specification goalRequest.specification)
        let goal ← one (← providers.goal goalRequest)
        collected := { collected with goals := collected.goals.push ⟨goalRequest, index, .inl goal⟩ }
        continue
      let #[model] := proofs | noOwner
      let #[declaration] := model.declarations | noOwner
      unless model.context == context && declaration.object.context == context &&
          declaration.projection == NativeLean.NativeRole.proof.projection do noOwner
      let witness := declaration.object
      full (← providers.specification goalRequest.specification)
      let checked ← one (← providers.expected {
        project := goalRequest.project, expected := goalRequest.expected, witness })
      collected := { collected with
        sourceDiagnostics := collected.sourceDiagnostics.addNode node checked.semanticDiagnostics
        goals := collected.goals.push ⟨goalRequest, index, .inr checked⟩ }
    let batch := record.authored
    for (key, index) in batch.sources.zipIdx do
      let (document, issues) ← providers.document key
      collected := { collected with
        documents := collected.documents.push (authoredContribution record.provenance `document index document)
        sourceDiagnostics := { collected.sourceDiagnostics with
          documents := collected.sourceDiagnostics.documents ++ issues.map (document.key, ·) } }
    collected := { collected with authored := collected.authored.push record, uses := collected.uses.push { authored := batch.uses } }
  return collected

private def assemble [Monad m] (providers : Providers m) (p : Plan) : ExceptT (Array Diagnostic) m Facts := do
  unless p.raw.initialIssues.isEmpty do full (.error (canonical p.raw.initialIssues))
  collectOrdinary providers p >>= collectAuthored providers p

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
    prepared.declaration == .ofLean (.forSystem `lean request.context.project) request.name &&
    request.moduleName?.all (fun owner => !owner.isAnonymous && owner == prepared.moduleName) &&
    request.range?.all (· == prepared.ranges.range.toLspRange) &&
    request.selectionRange?.all (· == prepared.ranges.selectionRange.toLspRange)

/-- Replay the plan with one request-keyed table per observation family.
Table construction rejects duplicate requests. The recipe looks up each request
it makes and checks that its answer agrees with the request. Production uses
`observe` to obtain fresh facts before evaluation. -/
def replay (p : Plan) (observations : Observations) : Except (Array Diagnostic) Facts := do
  let documents ← indexResults "document" (·.key.path) observations.documents
  let native ← indexResults "native" (·.name.toString) observations.native
  let documented ← indexResults "documented" (·.name.toString) observations.documented
  let checks ← indexResults "check" (·.witness.native) observations.checks
  let specifications ← indexResults "specification" (·.expected.toString) observations.specifications
  let goals ← indexResults "goal" (·.expected.toString) observations.goals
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
    goal := fun request =>
      answerFor "goal" request.expected.toString goals request (whenOk fun goal =>
        goal.context == Context.forSystem `lean request.project && goal.documents.isEmpty && !blank goal.fingerprint)
    expected := fun request =>
      answerFor "expected" request.expected.toString expected request (whenOk fun checked =>
        checked.observation.witness == request.witness && checked.goal.documents.isEmpty &&
          checked.goal.context == request.witness.context) }
  (assemble providers p).run

/-- Execute the observation phase, converting ordinary exceptions to diagnostics.
Lean runtime resource exceptions and interrupts propagate; they cannot produce
partial observations. Environment, metavariables and info state are restored on
every exit, while traces are retained. This is also the scope used by `observe`. -/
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

private def observeCore (p : Plan) (readFile : System.FilePath → IO String)
    (demand? : Option (Facts → Except (Array Diagnostic) (Std.HashSet ObjectKey))) :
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
    let checkAvailability ← NativeLean.Semantic.newAvailabilityCheck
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
    let goals ← liftM <| IO.mkRef ({} : Std.HashMap ExpectedRequest (Except Diagnostic Goal))
    let expected ← liftM <| IO.mkRef ({} : Std.HashMap ExpectedKey (Except Diagnostic NativeLean.Checked))
    let providers : Providers TermElabM := {
      document := fun key => answerOnce documents key (readDocument reader key)
      native := fun job => answerOnce native job do
        match ← request job with
        | .error issue => pure (.error issue)
        | .ok request => if demand?.isSome then NativeSource.identify request
                         else NativeSource.prepare request semantics
      documented := fun job => answerOnce documented job do
        match ← request job with
        | .error issue => pure (.error issue)
        | .ok request => if demand?.isSome then NativeSource.identifyDocumented request compileDocstring
                         else NativeSource.prepareDocumented request semantics compileDocstring
      check := fun job => answerOnce checks job do
        unless ← preparedBatch.get do
          NativeLean.prepareDeclarations inspection p.scheduledChecks
          preparedBatch.set true
        NativeLean.checkDeclaration job.project job.witness (some inspection)
      specification := fun key => answerOnce specifications key
        (ownedDefinition key.expected key.provenance).run
      goal := fun key => answerOnce goals key (NativeLean.checkGoal key.project key.expected inspection)
      expected := fun key => answerOnce expected key
        (NativeLean.checkSpecification key.project key.witness key.expected #[] semantics inspection) }
    -- Shared pure recipe resolves dependent arguments and ordered fatal checks.
    -- Its temporary inventory is not admitted and never escapes this boundary.
    match ← (assemble providers p).run with
    | .error issues => return .error issues
    | .ok inventory =>
      if ← isTracingEnabledFor `blueprint.capture.inspection then
        let work ← inspection.work
        trace[blueprint.capture.inspection] "Declaration inspections: {work.declarationInspections}; dependency edge visits: {work.edgeVisits}; certificate scans: {work.certificateScans}"
      -- The inventory contains all source associations, observations, and use edges.
      -- Only the private render path may defer encoding their semantic descriptors.
      let mut nativeEntries := entries (← native.get)
      if let some planDemand := demand? then
        let demand ← match planDemand inventory with
          | .ok demand => pure demand
          | .error issues => return .error issues
        let finish (source : NativeSource.Prepared) : CoreM NativeSource.Prepared := do
          if demand.contains source.declaration then
            return ← source.withSemantics semantics
          let project := source.declaration.context.project
          let statement ← checkAvailability .statement project #[source.canonical]
          let value ← checkAvailability .implementation project #[source.canonical]
          return { source with semanticDiagnostics := canonical (statement.toArray ++ value.toArray) }
        nativeEntries ← nativeEntries.mapM fun entry => do
          let .ok source := entry.result | return entry
          return { entry with result := .ok (← liftM (finish source)) }
        trace[blueprint.capture.inspection] "Native objects selected for fingerprints: {demand.size}"
      return .ok {
        documents := entries (← documents.get), native := nativeEntries
        -- Replay consumes the compiled comment and owner here. Native
        -- contracts select their declarations through nativeEntries.
        documented := entries (← documented.get)
        checks := entries (← checks.get), specifications := entries (← specifications.get)
        goals := entries (← goals.get), expected := entries (← expected.get) }

/-- One effect scope for all providers, including dependent expected goals.
The supplied reader is a byte-reading seam for tests, not a native-success hook.
Physical reads are shared for authored external documents. Lean observations
come from the compiled environment.
Environment, metavariables and info state are restored even on exceptions. -/
def observe (p : Plan) (readFile : System.FilePath → IO String := IO.FS.readFile) :
    TermElabM (Except (Array Diagnostic) Observations) :=
  observeCore p readFile none

/-- Internal render hook, callable only by `Realizations.Assessment`. Both callbacks
are trusted and must not save the facts or expose transient bindings. Use `observe` or
`collect` for reusable observations or standalone inventories with full descriptors. -/
def elabProjection (raw : Raw)
    (demand : Facts → Except (Array Diagnostic) (Std.HashSet ObjectKey))
    (render : Facts → CaptureM α) : CaptureM α := do
  let p := plan raw
  let answers ← ExceptT.mk (observeCore p IO.FS.readFile (some demand))
  render (← full (replay p answers))

/-- Collect checked source facts without resolving policies or admitting a registry.
Use replay directly when working with recorded provider answers. -/
def collect (raw : Raw) : TermElabM (Except (Array Diagnostic) Facts) := do
  let p := plan raw
  return (← observe p).bind (replay p)

end Informal.Realizations.Capture
