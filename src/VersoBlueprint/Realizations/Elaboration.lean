/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Realizations.Snapshot

public section

/-! Pure elaboration of observed Blueprint facts. Native contracts, independent
proof requests, generated translations and dependency gates are constructed
here. Only the complete batch is admitted and bound to the current evidence. -/

namespace Informal.Realizations.Elaboration

open Lean Validation Translations SourceData Capture Assessment

private structure Candidate where
  input : Input
  observations : Array (Provenance × RequirementKey × Observation) := #[]
  sourceDiagnostics : SourceDiagnostics
  nativeChecks : Std.HashMap ObjectKey NativeLean.CheckedDeclaration

private def recordObservation (collected : Candidate) (key : RequirementKey) (observation : Observation) : Candidate :=
  { collected with observations := collected.observations.push ((contribution `observation (BindingEncoding.requirementKey key) ()).provenance, key, observation) }

/-- Intrinsic roles can support checks. Presentation placement alone cannot.
Keep the provider answer specific to the source occurrence that supplied it. -/
private def nativeContracts (facts : Facts) : Candidate := Id.run do
  let mut collected : Candidate := {
    input := { nodes := facts.nodes, documents := facts.documents, objects := facts.objects
               bindingInputs := facts.bindingInputs, baseClassifications := facts.baseClassifications }
    sourceDiagnostics := facts.sourceDiagnostics
    nativeChecks := facts.nativeChecks }
  let mut generated : Std.HashSet RequirementKey := {}
  for declaration in facts.declarations do
    let base := declaration.base
    let witness := declaration.witness
    for role in declaration.roles do
      let some nativeRole := NativeLean.NativeRole.ofName? role | continue
      let key : RequirementKey := .named (.declaration (base.keyFor role) witness) role
      generated := generated.insert key
      let validator := nativeRole.validator
      let prerequisites := if nativeRole != .statement then
        #[.named (.declaration (base.keyFor `statement) witness) `statement] else #[]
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
  let realizations := facts.realizations.map fun record => Id.run do
    unless record.isOrdinaryNativeRealization do return record
    let model := record.value
    let declarations := model.declarations.map fun decl =>
      let key : RequirementKey := .named (.declaration model.key decl.object) model.key.role
      if generated.contains key then { decl with required := #[key] } else decl
    return { record with value.body := .materialized declarations model.documents }
  return { collected with input.realizations := realizations }

/-- Elaborate the same proof address before and after a witness arrives.
The demand never fabricates a realization. -/
private def proofRequests (facts : Facts) (collected : Candidate) : Candidate := Id.run do
  let mut collected := collected
  let mut contracts : Std.HashMap RealizationKey RequirementKey := {}
  for fact in facts.goals do
    let key := fact.request.target
    let expectedKey : RequirementKey := .named (.realization key) `expectedProof
    let expected := match fact.result with
      | .inl goal => Expectation.proofTarget goal
      | .inr checked => .proof checked.goal checked.observation.witness
    let site := fact.request.provenance
    let requirement := authoredContribution site `expectedRequirement fact.index {
      key := expectedKey, expected, coverage := .dependencyClosure : Requirement }
    collected := { collected with input.requirements := collected.input.requirements.push requirement }
    let .inr checked := fact.result | continue
    contracts := contracts.insert key expectedKey
    let provenance := (authoredContribution site `expectedObservation fact.index ()).provenance
    collected := { collected with
      input.bindingInputs := collected.input.bindingInputs ++ checked.semanticContext.toArray.map fun content =>
        authoredContribution site `expectedContext fact.index {
          subject := expectedKey.subject, name := NativeLean.expectedContext, requirement := some expectedKey, content }
      observations := collected.observations.push (provenance, expectedKey, .proof checked.observation) }
  if contracts.isEmpty then return collected
  return { collected with input.realizations := collected.input.realizations.map fun record =>
    if record.isOrdinaryNativeRealization then
      match contracts[record.value.key]? with
      | some key => { record with value.required := canonical (record.value.required.push key) }
      | none => record
    else record }

private def authoredContracts (facts : Facts) (collected : Candidate) : Candidate := Id.run do
  let mut collected := collected
  for record in facts.authored do
    let batch := record.authored
    collected := { collected with input := { collected.input with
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
  return collected

private structure UseIndex where
  nodes : Std.HashMap Name Data.NodeKind
  models : Std.HashMap RealizationKey Realization
  native : Std.HashMap RealizationBase (Std.HashMap String (Array (RealizationKey × Declaration)))
  requirements : Std.HashMap RequirementKey Requirement
  vocab : Std.HashMap (Name × Name) (Array Name)
  classifications : Std.HashMap RealizationBase (Array Name)
  checked : Std.HashMap ObjectKey NativeLean.CheckedDeclaration

private def UseIndex.build (input : Input) (checked : Std.HashMap ObjectKey NativeLean.CheckedDeclaration)
    (models : Array Realization) : UseIndex := Id.run do
  let mut native : Std.HashMap RealizationBase (Std.HashMap String (Array (RealizationKey × Declaration))) := {}
  for record in input.realizations do
    let model := record.value
    unless record.isOrdinaryNativeRealization do continue
    let mut objects := native[model.key.base]?.getD {}
    for decl in model.declarations do
      objects := objects.alter decl.object.native fun found => some ((found.getD #[]).push (model.key, decl))
    unless objects.isEmpty do native := native.insert model.key.base objects
  return {
    nodes := Std.HashMap.ofArray (input.nodes.map fun record => (record.value.label, record.value.kind))
    models := Std.HashMap.ofArray (models.map fun model => (model.key, model))
    native, checked
    requirements := Std.HashMap.ofArray <| input.requirements.filterMap fun record =>
      if record.provenance.generated then some (record.value.key, record.value) else none
    vocab := (input.vocab.withBuiltIns models).index
    classifications := input.endpointRoles (Std.HashMap.ofArray input.baseClassifications) }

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
  let requirement : RequirementKey := .named (.declaration key decl.object) key.role
  let some contract := index.requirements[requirement]?
    | throw (fail DiagnosticCode.unavailableNativeContract "Dependency has no exact checked native contract")
  unless checked.roles.contains role && decl.projection == role.projection &&
      contract.expected == .check role.validator && contract.coverage == .dependencyClosure &&
      decl.required.contains requirement do
    throw (fail DiagnosticCode.invalidNativeContract "Dependency has no exact contract for its selected native role")
  if role != .statement then
    let statement : RequirementKey := .named (.declaration (key.base.keyFor `statement) decl.object) `statement
    unless contract.prerequisites.contains statement && index.requirements.contains statement do
      throw (fail DiagnosticCode.invalidNativeContract "A body role must depend on its own selected statement")
  return requirement

private def UseIndex.resolveNative (index : UseIndex) (base : RealizationBase) (demand : UseDemand)
    (edge : SelectedUse) (reached : Option (Std.HashSet String) := none) : SelectedUse := Id.run do
  let kind := (index.nodes[base.node]?).getD .lemma
  let predicted := if demand == .statement then `statement else
    if kind.isTheoremLike then `proof else `implementation
  let predicted := base.keyFor predicted
  let mut targets := #[]
  let mut diagnostics := #[]
  -- A whole-base use asks for all members of the demanded roles. An inferred
  -- use selects only reached objects, which an unbound spelling cannot name.
  if reached.isNone then
    for role in NativeLean.NativeRole.all do
      if demand == .statement && role != .statement then continue
      let key := base.keyFor role.toName
      if let some issue := index.models[key]?.bind (fun m => m.unresolvedIssues[0]?) then
        targets := targets.push key
        diagnostics := diagnostics.push issue
  let objects := index.native[base]?.getD {}
  if objects.isEmpty && targets.isEmpty then
    let diagnostic := match index.resolveExact predicted with
      | .error issue => issue
      | .ok _ => endpointFailure DiagnosticCode.unavailableNativeContract predicted "Dependency has no ordinary native declarations"
    return { edge with targets := #[predicted], diagnostic := some diagnostic }
  let mut requirements := #[]
  -- Ordinary capture agrees on one context per base. Index by the native
  -- part of ObjectKey and check that agreement before selecting any object.
  let names := match reached with
    | some names => names.toArray
    | none => objects.keysArray
  for name in names do
    let owners := objects.getD name #[]
    let some (_, first) := owners[0]? | do
      targets := targets.push predicted
      diagnostics := diagnostics.push (endpointFailure DiagnosticCode.unavailableNativeContract predicted
        s!"Inferred dependency '{name}' has no native owner at this base")
      continue
    let object := first.object
    unless owners.all (·.2.object == object) do
      targets := targets.push predicted
      diagnostics := diagnostics.push (endpointFailure DiagnosticCode.ambiguousNativeContract predicted
        s!"Several native objects match '{name}' at this base")
      continue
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
      if let some issue := target.unresolvedIssues[0]? then
        return { edge with diagnostic := some issue }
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
    let (code, message) := if index.nodes.contains node then
      (DiagnosticCode.unavailableNativeContract, "This formal system requires an exact authored dependency target")
    else
      (DiagnosticCode.missingNode, "Endpoint node does not exist")
    { edge with diagnostic := some { code, subject := node.toString, message } }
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

private abbrev SharedUses := Std.HashMap RealizationKey (Array SelectedUse)

/-- An authored whole-base selector covers a narrower inference on that
same base and demand, even if it also selects another role. Exact endpoints
and uses from another origin must keep their own incidence. -/
private def destinationRoles (shared : SharedUses) (edge : SelectedUse) : Array RealizationKey := Id.run do
  let .reachedBase base demand := edge.use.target | return edge.targets
  if edge.use.origin != .automatic || edge.targets.isEmpty then return edge.targets
  for other in shared.getD edge.use.source #[] do
    if other.use.target matches .exact .. then continue
    if other.use.target.demand == demand && other.targets.size > edge.targets.size &&
        other.targets.all (·.base == base) && edge.targets.all (other.targets.contains ·) then
      return other.targets
  return edge.targets

/-- Apply the same authority and conflict rules to the visible projection
and to each declaration's actual prerequisites. -/
private def mergeSelections (edges : Array SelectedUse) (shared : SharedUses := {}) :
    Except (Array Diagnostic) (Array SelectedUse) := do
  let mut resolved : Array SelectedUse := #[]
  let mut byDestination : Std.HashMap (RealizationKey × Option AuthoredTarget × List RealizationKey) Nat := {}
  let mut intents : Std.HashMap (RealizationKey × RealizationKey × Bool) Data.UseIntent := {}
  for edge in edges do
    let use := edge.use
    for target in edge.targets do
      let key := (use.source, target, use.origin == .manual)
      -- Equal-authority intents for the same exact incidence are an atomic
      -- admission error, including when the two selectors spell it differently.
      if (intents[key]?).any (· != use.intent) then
        throw #[endpointFailure DiagnosticCode.conflictingDependencyIntents use.source
          s!"Conflicting equal-authority dependency intents for {target.address}"]
      intents := intents.insert key use.intent
    let unresolved := if edge.targets.isEmpty then some use.target else none
    let targets := destinationRoles shared edge
    let pair := (use.source, unresolved, targets.toList)
    if let some previous := byDestination[pair]? then
      let prior := resolved[previous]!
      -- Preserve manual authority. At equal authority, keep the strongest
      -- demand even when both selectors reach the same prose statement.
      let wins := if use.origin == prior.use.origin then
          (compare prior.use.target.demand use.target.demand).then (compare use prior.use) == .lt
        else use.origin == .manual
      let chosen := if wins then edge else prior
      let result := { chosen with
        targets
        requirements := canonical (prior.requirements ++ edge.requirements)
        diagnostic := (canonical (prior.diagnostic.toArray ++ edge.diagnostic.toArray))[0]? }
      resolved := resolved.set! previous result
    else
      byDestination := byDestination.insert pair resolved.size
      resolved := resolved.push edge
  return resolved

/-- Transient inputs to assessment. Only the visible projection reaches the
concept graph. Internal dependencies are present in the requirement graph. -/
private structure Selection where
  visible : Array SelectedUse
  shared : SharedUses
  sourceDiagnostics : SourceDiagnostics
  individual : Std.HashMap (RealizationKey × String) (Array SelectedUse)

private def selectUses (collected : Candidate) (batches : Array UseBatch) :
    Except (Array Diagnostic) Selection := do
  let (models, issues) := normalizeRealizations collected.input.realizations
  unless issues.isEmpty do throw issues
  let index := UseIndex.build collected.input collected.nativeChecks models
  let mut visible := #[]
  let mut shared : SharedUses := {}
  let mut sourceDiagnostics := collected.sourceDiagnostics
  let mut individual : Std.HashMap (RealizationKey × String) (Array SelectedUse) := {}
  for batch in batches do
    -- Group only hits of the same source declaration on the same target base.
    -- The origin tag alone cannot distinguish inference from authored metadata.
    let mut groups : Std.HashMap (RealizationKey × RealizationBase)
        (Std.HashMap Name (Std.HashSet String)) := {}
    for hit in batch.inferred do
      groups := groups.alter (hit.source, hit.target) fun group =>
        some ((group.getD {}).alter hit.owner fun names => some ((names.getD {}).insert (ObjectKey.leanSpelling hit.reached)))
    for use in canonical (batch.inferred.map InferredUse.toUse) do
      let .reachedBase target demand := use.target | continue
      let source := index.models[use.source]?
      let sourceContext := (source.map (·.context)).getD (.forSystem `lean use.source.origin)
      let objects := index.native[use.source.base]?.getD {}
      let mut targets := #[]
      let mut requirements := #[]
      let mut diagnostics := #[]
      for (owner, names) in groups.getD (use.source, target) {} do
        let native := ObjectKey.leanSpelling owner
        unless (objects.getD native #[]).any (·.1 == use.source) do
          let issue := endpointFailure DiagnosticCode.missingUseRealization use.source
            s!"Inferred dependency requires '{native}' in its source role"
          sourceDiagnostics := sourceDiagnostics.addNode use.source.node #[issue]
          diagnostics := diagnostics.push issue
          continue
        let edge := index.resolveNative target demand { use, sourceContext } (some names)
        individual := individual.alter (use.source, native) fun es => some ((es.getD #[]).push edge)
        targets := targets ++ edge.targets
        requirements := requirements ++ edge.requirements
        diagnostics := diagnostics ++ edge.diagnostic.toArray
      if use.source.base != target then
        visible := visible.push {
          use, sourceContext, targets := canonical targets
          requirements := canonical requirements, diagnostic := (canonical diagnostics)[0]? }
    for use in batch.authored do
      let some source := index.models[use.source]? | do
        let issue := endpointFailure DiagnosticCode.missingUseRealization use.source
          "An authored use requires its exact source realization"
        sourceDiagnostics := sourceDiagnostics.addNode use.source.node #[issue]
        visible := visible.push {
          use, sourceContext := { system := (expectedSystem? use.source.format).join, project := use.source.origin }
          diagnostic := some issue }
        continue
      let edge := index.resolve { use, sourceContext := source.context }
      shared := shared.alter use.source fun es => some ((es.getD #[]).push edge)
      visible := visible.push edge
  return { visible := ← mergeSelections visible shared, shared, individual, sourceDiagnostics }

private structure PreparedSelection where
  content : String
  prerequisites : Array RequirementKey
  observation : Observation

/-- Encode only the edges this declaration warrants. Declarations with the
same authored uses and no inferred edges can reuse this computation. -/
private def prepareSelection (relevant : Array SelectedUse) : PreparedSelection :=
  let bindings := relevant.map fun edge =>
    let part := edge.bindingData
    (part.compress, part)
  let content := (Json.arr ((bindings.qsort fun left right => left.1 < right.1).map (·.2))).compress
  let targets := relevant.flatMap (·.requirements)
  let failures := relevant.filterMap fun edge => match edge.selected with
    | .error diagnostic => some (diagnostic, edge.use.target.node) | .ok _ => none
  -- Readers need the dependency's node. Its address in `subject` is only for display.
  let report := letI : Ord (Diagnostic × Name) := lexOrd
    (canonical failures).map fun (diagnostic, node) => (toJson diagnostic).setObjVal! "node" (toJson node)
  let observation := Observation.check {
    validator := dependencySelectionValidator
    outcome := if failures.isEmpty then .passed else .unavailable
    explanation := if failures.isEmpty then "Every dependency selected its exact current native contract"
      else (Json.arr report).compress }
  { content, prerequisites := targets, observation }

/-- A mechanical check of contract selection, not a proof checker. Only this
actual selection computation can produce its observation. Its gate reports
target failures even for internal dependencies with no visible edge. -/
private def connectUses (collected : Candidate) (selection : Selection) : Except (Array Diagnostic) Candidate := do
  -- Only the native policy owns automatic native prerequisite wiring. Authored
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
  let mut collected := collected
  let mut additions : Std.HashMap RequirementKey (RequirementKey × Array RequirementKey) := {}
  for model in collected.input.realizations.map (·.value) do
    if model.isPlanned then continue
    let shared := selection.shared[model.key]?.getD #[]
    if model.context.system.isNone then
      if shared.isEmpty then continue
      let content := (Json.arr ((canonical (shared.map (·.use))).map BindingEncoding.authoredUse)).compress
      let subject := Subject.realization model.key
      let record := contribution `authoredUses (BindingEncoding.realizationKey model.key)
        ({ subject, name := `blueprint.authoredUses, content } : BindingInput)
      collected := { collected with input.bindingInputs := collected.input.bindingInputs.push record }
      continue
    if model.context.system != some `lean then continue
    let some role := NativeLean.NativeRole.ofName? model.key.role | continue
    let name := model.key.role
    let owners := model.declarations.filterMap fun declaration =>
      let key := RequirementKey.named (.declaration model.key declaration.object) name
      if nativeContracts[key]? == some role.validator then some key else none
    if owners.isEmpty then continue

    let common ← if shared.isEmpty then pure none else do
      pure (some (prepareSelection (← mergeSelections shared)))
    for key in owners do
      let .declaration _ obj := key.subject | continue
      let selected ← match selection.individual[(model.key, obj.native)]? with
        | none => pure common
        | some edges => do pure (some (prepareSelection (← mergeSelections (edges ++ shared) selection.shared)))
      let some prepared := selected | continue
      let selectionKey := RequirementKey.named key.subject (name ++ `dependencySelection)
      let id := BindingEncoding.requirementKey selectionKey
      additions := additions.insert key (selectionKey, prepared.prerequisites)
      collected := { collected with input := { collected.input with
        requirements := collected.input.requirements.push (contribution `requirement id {
          key := selectionKey, expected := .check dependencySelectionValidator })
        bindingInputs := collected.input.bindingInputs.push (contribution `dependencySelection id {
          subject := key.subject, name := selectedUses, requirement := some selectionKey, content := prepared.content }) } }
      collected := recordObservation collected selectionKey prepared.observation
  if additions.isEmpty then return collected
  return { collected with input.requirements := collected.input.requirements.map fun record =>
    if !record.provenance.generated then record else
    match additions[record.value.key]? with
    | none => record
    | some (gate, targets) =>
      { record with value.prerequisites := canonical (record.value.prerequisites.push gate ++ targets) } }

/-- Derive edge-local own-type observations from the real native declaration
checks already run for this capture. This reuses only the underlying checked
fact. Admission binds each copy to its exact `proves` contract. -/
private def attachOwnTypeObservations (collected : Candidate) : Candidate := Id.run do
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


/-- Expand the selected policies before resolving use edges. Bind evidence
only after elaborating all prerequisites and structural inputs. Rendering
runs this step before and after filling semantic descriptors. Policy expansion
and use selection must depend only on the shared source inventory. -/
private def prepare (facts : Facts) (policies : Array TranslationPolicy) :
    Except (Array Diagnostic) (Candidate × Array SelectedUse × Policies.Expanded) := do
  let collected := authoredContracts facts (proofRequests facts (nativeContracts facts))
  let selectors := facts.uses.flatMap UseBatch.selectors
  let labels := collected.input.nodes.map (·.value.label) ++ selectors.map (fun use => use.target.node)
  let groups := collected.input.nodes.filterMap fun record =>
    record.value.parent.map (fun label => (show Name from label))
  let labelIssues := publicLabelIssues labels ++ publicLabelIssues groups
  unless labelIssues.isEmpty do throw labelIssues
  let useKeys := (selectors.map (·.source)) ++ selectors.filterMap (fun use =>
    match use.target with
    | .exact key => some key
    | .reachedBase base demand => some (base.keyFor demand.axis)
    | .bare .. => none)
  let expanded ← Policies.expand collected.input policies facts.observedRoles
  let keyIssues := publicRealizationKeyIssues (expanded.input.allReferencedRealizationKeys ++ useKeys)
  unless keyIssues.isEmpty do throw keyIssues
  let collected := { collected with
    input := expanded.input
    sourceDiagnostics := collected.sourceDiagnostics.addNode .anonymous expanded.diagnostics }
  let selection ← selectUses collected facts.uses
  let uses := selection.visible
  let collected ← connectUses { collected with sourceDiagnostics := selection.sourceDiagnostics } selection
  let collected := attachOwnTypeObservations collected
  return (collected, uses, expanded)

/-- Plan from the resolved inventory before binding evidence. Expanding the actual
policies and use edges here avoids guessing demand from source syntax. -/
def renderDemand (facts : Facts) (policies : Array TranslationPolicy) :
    Except (Array Diagnostic) (Std.HashSet ObjectKey) := do
  let (candidate, _, _) ← prepare facts policies
  let fresh := candidate.observations.foldl (init := {}) fun out (_, key, _) => out.insert key
  return candidate.input.renderDemand fresh

/-- Bind only after all prerequisites and structural inputs have been elaborated. -/
def assess (facts : Facts) (policies : Array TranslationPolicy) : Except (Array Diagnostic) Snapshot := do
  let (collected, uses, expanded) ← prepare facts policies
  let registry ← admitWithEvidence collected.input fun bindingFor =>
    collected.observations.mapM fun (provenance, key, observation) => do
      let some binding := bindingFor key
        | throw #[{
            code := DiagnosticCode.missingBinding, subject := (toJson key).compress,
            message := "Complete candidate has no contract binding", provenance := canonical #[provenance] }]
      return { provenance, value := { id := provenance.id, requirement := key, binding, observation } }
  let provenance := collected.sourceDiagnostics.nodes.flatMap (·.2.provenance) ++
    collected.sourceDiagnostics.documents.flatMap (·.2.provenance) ++
    uses.flatMap (fun edge => edge.diagnostic.toArray.flatMap (·.provenance))
  let frontierIssues := Informal.Frontier.publicKeyIssues registry (collected.sourceDiagnostics.documents.map (·.1)) provenance
  unless frontierIssues.isEmpty do throw frontierIssues
  return Snapshot.ofAssessment facts registry uses expanded collected.sourceDiagnostics

/-- Evaluate one inventory with authored and explicitly supplied policies.
The implicit project default belongs to the environment entry point. -/
def evaluate (facts : Facts) (extra : Array TranslationPolicy := #[]) : Except (Array Diagnostic) Snapshot := do
  let selected ← (Environment.effectivePolicies facts.authored (extra := extra)).mapError (#[·])
  assess facts selected

end Informal.Realizations.Elaboration
