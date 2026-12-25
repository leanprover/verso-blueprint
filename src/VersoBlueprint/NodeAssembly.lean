/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Contributions

public section

/-! The narrow assembly layer combines node payloads with the proved
external-association/priority slice.  It deliberately does not import the
environment extension or rendering consumers. -/

namespace Informal.NodeAssembly

open Lean Informal.Data Informal.Contributions

private abbrev MergeM := StateM (Array String)

private def conflict (message : String) : MergeM Unit :=
  modify fun messages => if messages.contains message then messages else messages.push message

private def mergeMetadata [BEq α] [ToString α] (label : Label) (field : String)
    (current incoming : Option α) : MergeM (Option α) := do
  match current, incoming with
  | none, _ => return incoming
  | _, none => return current
  | some existing, some value =>
    if existing != value then
      conflict s!"Label {label} declares conflicting {field}: existing '{existing}', new '{value}'"
    return current

private def inferredNodeKind (external : Array ExternalRef) (literate : Array Code) : NodeKind :=
  if external.any (·.kind == .thm) || literate.any (! ·.definedTheorems.isEmpty) then .theorem
  else if !external.isEmpty || literate.any (! ·.definedDefs.isEmpty) then .definition else .lemma

private def occupiesProseOrText : SourceData.ProviderPayload → Bool
  | .prose body => body.hasBody
  | .ownDocstring _ | .attachedDocstring _ | .namedDocstring _ | .text .. => true
  | _ => false

/-- Append exact source-owned dependency declarations, checking equal authority
before any duplicate presentation edges are merged. -/
def mergeUses (label : Label) (current incoming : Array Realizations.AuthoredUse) :
    StateM (Array String) (Array Realizations.AuthoredUse) := do
  let mut byEdge : Std.HashMap (Realizations.RealizationKey × Realizations.AuthoredTarget × Bool)
      Data.UseIntent := {}
  for use in current ++ incoming do
    let key := (use.source, use.target, use.origin == .manual)
    if let some previous := byEdge[key]? then
      if previous != use.intent then
        conflict s!"Label {label} declares conflicting {use.sourceAxis} dependency intents for '{use.target.node}' ({use.origin}): existing '{previous}', new '{use.intent}'"
    else byEdge := byEdge.insert key use.intent
  return current ++ incoming

/-- Pure registration reducer step, public for specification and law proofs. -/
def mergeContribution (label : Label) (node : NodeInventory)
    (incoming : SourceData.Registration) : StateM (Array String) NodeInventory := do
  let mut originals := node.originals
  for original in incoming.originals do
    if (original.key.find? originals).isSome then
      conflict s!"Label {label} already has associated {original.language} external markup in slot '{original.slot}'"
    else
      originals := originals.push original
  if !incoming.originals.isEmpty && originals.size > 1 then
    originals := originals.qsort fun a b => compare a.key b.key == .lt
  -- Keep every raw source and use; conflicts are scoped to their actual keys.
  let mut sources := node.sources
  for source in incoming.sources do
    for previous in sources do
      if previous.destination == source.destination then
        if occupiesProseOrText previous.payload && occupiesProseOrText source.payload then
          let role := source.destination.role.map toString |>.getD "compiled Lean"
          let article := if "aeiou".contains role.front then "an" else "a"
          conflict s!"Label {label}: duplicate-source: realization '{source.destination.realization.address}' already has {article} {role} source"
    sources := sources.push source
  let uses ← mergeUses label node.uses incoming.uses
  let autoDeps := node.autoDeps ++ incoming.autoDeps
  let planning := node.planning ++ incoming.planning
  let parent ← mergeMetadata label "parents" node.parent incoming.parent
  let owner ← mergeMetadata label "owners" node.owner incoming.owner
  let effort ← mergeMetadata label "effort values" node.effort incoming.effort
  let prUrl ← mergeMetadata label "PR URLs" node.prUrl incoming.prUrl
  let issueUrl ← mergeMetadata label "issue URLs" node.issueUrl incoming.issueUrl
  let kindIsExplicit := node.kindIsExplicit || incoming.kind.isSome
  let kind ← match incoming.kind with
    | some kind =>
      if node.kindIsExplicit && node.kind != kind then
        conflict s!"Label {label} declares conflicting statement kinds: existing '{node.kind}', new '{kind}'"
      pure kind
    | none => pure <| if node.kindIsExplicit then node.kind else
        inferredNodeKind node.externalAssociationSnapshots ({ node with sources }.inlineCodes)
  return { node with
    kind, kindIsExplicit
    count := if node.count == 0 then incoming.count else node.count
    sources, originals, uses, autoDeps, planning, parent, owner, effort, prUrl, issueUrl
    tags := incoming.tags.foldl pushUnique node.tags
    policyOptOuts := Realizations.canonical (node.policyOptOuts ++ incoming.policyOptOuts) }

/-- Raw well-formedness only. Destination membership is checked after complete
realization composition; no fixed language-slot representability gate remains. -/
def registrationIssues (label : Label) (incoming : SourceData.Registration) : Array String := Id.run do
  let mut errors := incoming.sources.flatMap fun source =>
    (source.rawIssues label).map fun issue => s!"Label {label}: {issue.code}: {issue.message}"
  if incoming.policyOptOuts.any (fun opt =>
      opt.targetOrigin.any Name.isAnonymous || opt.targetFormat.any Name.isAnonymous) then
    errors := errors.push s!"Label {label}: policy opt-out targets must be nonempty"
  for (key, context) in incoming.planning do
    if !key.valid || key.node != label || !context.valid then
      errors := errors.push s!"Label {label}: invalid planning source"
  for use in incoming.uses do
    if !SourceData.validUse label use then
      errors := errors.push s!"Label {label}: invalid-use-destination: Use must preserve an exact source and valid target"
  for spec in incoming.autoDeps do
    if !spec.valid label then
      errors := errors.push s!"Label {label}: invalid-auto-deps: Automatic dependency specification must preserve its enclosing concept and valid targets"
  return errors

end Informal.NodeAssembly

namespace Informal.Data

/-- Apply body, kind, markup, dependency, and literate payloads to a node.
Selected associations and priority are supplied separately through identified
records. This reducer preserves those fields on an already assembled node. -/
def NodeInventory.applyRegistrations (label : Label) (node : NodeInventory)
    (contributions : Array SourceData.Registration) : Except (Array String) NodeInventory :=
  let sourceErrors := contributions.flatMap (Informal.NodeAssembly.registrationIssues label)
  let (node, errors) := (contributions.foldlM (Informal.NodeAssembly.mergeContribution label) node).run sourceErrors
  if errors.isEmpty then .ok node else .error errors

end Informal.Data

namespace Informal.NodeAssembly

open Lean Informal.Data Informal.Contributions

private def recordMessage (record : Record) : String :=
  let statement := (record.nativeAssociations.filter (·.placement == `statement)).map (·.reference)
  let proof := (record.nativeAssociations.filter (·.placement == `proof)).map (·.reference)
  let refs := String.intercalate ", " (statement.toList.map fun ref => ref.canonical.toString)
  let proofRefs := if proof.isEmpty then "" else
    s!" proofRefs=[{String.intercalate ", " (proof.toList.map fun ref => ref.canonical.toString)}]"
  s!"{record.id.moduleName}.{record.id.producer}:{record.id.subject}@{record.id.site}/{record.id.slot} label={record.label} refs=[{refs}]{proofRefs} priority={record.priority}"

private def externalOriginMessage : ExternalOrigin → String
  | .directiveLean => "directive"
  | .blueprintAttr => "attribute"

private def provedStatusMessage : ProvedStatus → String
  | .proved => "proved"
  | .missing => "missing"
  | .axiomLike => "axiom-like"
  | .incomplete info =>
    s!"incomplete(known-sorry={info.knownSorry.size}, unverified={info.unverified.size})"

private def snapshotStatusMessage (ref : ExternalRef) : String :=
  (ref.provedStatus.map provedStatusMessage).getD "awaiting capture"

private def externalSourceMessage (ref : ExternalRef) : String :=
  let provenance := match ref.provenance with
    | .inWorkspace moduleName sourcePath => s!"workspace:{moduleName}:{sourcePath}"
    | .outWorkspace moduleName sourcePath? =>
      s!"external:{moduleName}:{sourcePath?.getD "-"}"
    | .unknown => "unknown"
  s!"{provenance}; href={ref.sourceHref?.getD "-"}"

private def registrationSourceMessage : Option SourceLocation → String
  | none => "-"
  | some source =>
    s!"{source.path}:{source.range.start.line}:{source.range.start.character}-{source.range.end.line}:{source.range.end.character}"

private def renderStateMessage : Option ExternalDeclRenderError → String
  | none => "ok"
  | some error => s!"error({error.message})"

private def referenceFieldMessage (references : Array ExternalRef)
    (field : ExternalRef → String) : String :=
  String.intercalate ", " (references.toList.map field)

private def collisionDifferenceMessage (first record : Record) : String := Id.run do
  let mut differences := #[]
  if first.label != record.label then
    differences := differences.push s!"label ({first.label} → {record.label})"
  if first.priority != record.priority then
    differences := differences.push s!"priority ({first.priority} → {record.priority})"
  if first.source != record.source then
    differences := differences.push
      s!"registration source ({registrationSourceMessage first.source} → {registrationSourceMessage record.source})"
  if first.nativeAssociations.map (fun association => (association.realization, association.context, association.placement)) !=
      record.nativeAssociations.map (fun association => (association.realization, association.context, association.placement)) then
    differences := differences.push "native destinations"
  if first.allReferences.map (·.canonical) != record.allReferences.map (·.canonical) then
    differences := differences.push "native associations"
  if first.allReferences.map (·.origin) != record.allReferences.map (·.origin) then
    let origins := referenceFieldMessage first.allReferences (externalOriginMessage ·.origin)
    let recordOrigins := referenceFieldMessage record.allReferences (externalOriginMessage ·.origin)
    differences := differences.push s!"origin ({origins} → {recordOrigins})"
  if first.allReferences.map (·.present) != record.allReferences.map (·.present) then
    let presence := referenceFieldMessage first.allReferences (fun ref => toString ref.present)
    let recordPresence := referenceFieldMessage record.allReferences (fun ref => toString ref.present)
    differences := differences.push s!"presence ({presence} → {recordPresence})"
  if first.allReferences.map (fun ref => (ref.provenance, ref.sourceHref?)) !=
      record.allReferences.map (fun ref => (ref.provenance, ref.sourceHref?)) then
    let sources := referenceFieldMessage first.allReferences externalSourceMessage
    let recordSources := referenceFieldMessage record.allReferences externalSourceMessage
    differences := differences.push s!"source metadata ({sources} → {recordSources})"
  if first.allReferences.map (·.provedStatus) != record.allReferences.map (·.provedStatus) then
    let statuses := referenceFieldMessage first.allReferences snapshotStatusMessage
    let recordStatuses := referenceFieldMessage record.allReferences snapshotStatusMessage
    differences := differences.push s!"status ({statuses} → {recordStatuses})"
  if first.allReferences.map (·.renderError?) != record.allReferences.map (·.renderError?) then
    differences := differences.push s!"render differs ({referenceFieldMessage first.allReferences (renderStateMessage ·.renderError?)} → {referenceFieldMessage record.allReferences (renderStateMessage ·.renderError?)})"
  if first.allReferences != record.allReferences && differences.isEmpty then
    differences := differences.push "reference snapshot"
  return s!"differs from first support in {String.intercalate "; " differences.toList}"

private def diagnosticMessages (label : Label) (diagnostics : Diagnostics) : Array String :=
  let idKey := fun id : ContributionId =>
    s!"{id.moduleName.toString}/{id.producer.toString}/{id.subject.toString}/{id.site}/{id.slot}"
  let collisions := diagnostics.collisions.toArray.qsort fun a b => idKey a.1 < idKey b.1
  let priorities := diagnostics.priorityConflict.toArray.qsort fun a b => a.1 < b.1
  let supportKey := fun record : Record =>
    s!"{idKey record.id}/{record.label.toString}/" ++
      String.intercalate "," (record.allReferences.toList.map fun ref => ref.canonical.toString) ++
      s!"/{record.priority}"
  let keyedSupports := fun (supports : List Record) => supports.toArray.map fun record =>
    (supportKey record, reprStr record, record)
  let supportOrder := fun (a b : String × String × Record) =>
    a.1 < b.1 || (a.1 = b.1 && a.2.1 < b.2.1)
  let collisionMessages := collisions.flatMap fun (id, supports) =>
    #[s!"Label {label} has conflicting contribution identity {id.moduleName}.{id.producer}:{id.subject} at {id.site}/{id.slot}"] ++
      match (keyedSupports supports |>.qsort supportOrder).toList with
      | [] => #[]
      | first :: rest => #[recordMessage first.2.2] ++
        rest.toArray.map fun record =>
          s!"{recordMessage record.2.2}; {collisionDifferenceMessage first.2.2 record.2.2}"
  let priorityMessages := priorities.flatMap fun (value, supports) =>
    #[s!"Label {label} declares conflicting priorities including '{value}'"] ++
      ((keyedSupports supports |>.qsort supportOrder).map fun support => recordMessage support.2.2)
  collisionMessages ++ priorityMessages

/-- Assemble one complete source inventory atomically. The accepted resolver
view supplies all keyed native associations and agreed priority. Source/use
payloads retain their original destinations and scopes; no completion is inferred.
Metadata display defaults are independent of validation. -/
structure Assembly where
  node : NodeInventory
  view : View

private def project (node : NodeInventory) (view : View) : Assembly :=
  let nativeAssociations := view.supports.toArray.flatMap (·.nativeAssociations)
  let kind := if node.kindIsExplicit then node.kind else
    inferredNodeKind (nativeAssociations.map (·.reference)) node.inlineCodes
  { node := { node with nativeAssociations, priority := view.priority, kind }, view }

/-- Validate authored defaults after composing all extensions of the label. -/
def defaultAuthoredProseIssues (label : Label) (node : NodeInventory) : Array Realizations.Diagnostic :=
  let roles := Realizations.canonical (node.sources.filterMap (·.destination.role))
  roles.filterMap fun role =>
    let bases := Realizations.canonical ((node.defaultProseCandidates role).map (·.destination.realization))
    if bases.size > 1 then
      some { code := Realizations.DiagnosticCode.ambiguousDefaultProse, subject := label.toString
             message := s!"Role '{role}' has multiple occupied bases ({String.intercalate ", " (bases.toList.map (·.address))})" }
    else none
/-- Report ambiguity in the presentation default while retaining each exact comment. -/
def defaultDocstringIssues (label : Label) (node : NodeInventory) : Array Realizations.Diagnostic :=
  if !(node.defaultProseCandidates `statement).isEmpty then #[] else
    #[("own", node.ownDocstringCandidates), ("attached", node.attachedDocstringCandidates)].filterMap
      fun (kind, candidates) =>
        if candidates.size <= 1 then none
        else
          let bases := Realizations.canonical (candidates.map (·.destination.realization))
          some { code := Realizations.DiagnosticCode.ambiguousDefaultProse, subject := label.toString
                 message := s!"Multiple default {kind} docstring statements ({String.intercalate ", " (bases.toList.map (·.address))})" }
/-- Validate default selection once all extensions of a label have been composed. -/
def defaultProseIssues (label : Label) (node : NodeInventory) : Array Realizations.Diagnostic :=
  defaultAuthoredProseIssues label node ++ defaultDocstringIssues label node

/-- Shared by registration checks and late planning slots from declaration exclusions. -/
def contextIssues (label : Label) (sources : Array SourceData.SourceSelection)
    (planning : Array (Realizations.RealizationKey × Realizations.Context))
    (records : Array Record := #[]) : Array String := Id.run do
  let mut issues := #[]
  let mut sourceContexts : Std.HashMap (Realizations.RealizationBase × Name) Realizations.Context := {}
  for (key, context) in planning do
    let slot := (key.base, key.role)
    if (sourceContexts[slot]?).any (· != context) then
      issues := issues.push s!"Label {label}: source-context-mismatch: Planning source '{key.address}' has conflicting contexts"
    sourceContexts := sourceContexts.insert slot context
  let mut nativeContexts : Std.HashMap Realizations.RealizationBase Realizations.Context := {}
  for source in sources do
    let destination := source.destination
    if destination.role.isNone then
      if let some previous := nativeContexts[destination.realization]? then
        if previous != source.context then
          issues := issues.push s!"Label {label}: source-context-mismatch: Native realization '{destination.realization.address}' has conflicting source contexts"
      nativeContexts := nativeContexts.insert destination.realization source.context
    else
      let key := (destination.realization, destination.role.getD .anonymous)
      if let some previous := sourceContexts[key]? then
        if previous != source.context then
          issues := issues.push s!"Label {label}: source-context-mismatch: Realization '{destination.address}' has conflicting source contexts"
      sourceContexts := sourceContexts.insert key source.context
  for record in records do
    for association in record.nativeAssociations do
      if let some previous := nativeContexts[association.realization]? then
        if previous != association.context then
          let message := s!"Label {label}: source-context-mismatch: Native realization '{association.realization.address}' has conflicting source contexts"
          unless issues.contains message do issues := issues.push message
      else
        nativeContexts := nativeContexts.insert association.realization association.context
  return issues

/-- Raw keyed destination checks shared by local planning and complete import
reassembly. They do not establish composed membership or native-name stability. -/
def sourceDestinationIssues (label : Label) (payloads : Array SourceData.Registration)
    (records : List Record) (_complete : Bool := true) : Array String := Id.run do
  let records := (recordsFor label records).toArray
  let issues := records.flatMap fun record =>
    record.nativeAssociations.flatMap fun association =>
      (association.rawIssues label).map fun issue =>
        s!"Label {label}: {issue.code}: {issue.message} ({issue.subject})"
  return issues ++ contextIssues label (payloads.flatMap (·.sources)) (payloads.flatMap (·.planning)) records

/-- Check every selected name without rewriting retained source evidence.
A second erasure must not move the declaration key normalized by display/indexing. -/
def referenceNameErrors (label : Label) (records : List Record) : Array String :=
  ((recordsFor label records).flatMap fun record =>
    record.allReferences.toList.filterMap fun ref =>
      if ref.canonical.eraseMacroScopes.eraseMacroScopes == ref.canonical.eraseMacroScopes then none
      else some s!"Label {label} has external Lean reference '{ref.written}' with unstable canonical name '{ref.canonical}': erasing macro scopes again changes the declaration key").toArray

/-- Both structural and selected-name errors remain visible, in that order.
Payload and resolver conflicts still precede this final admission check. -/
def admissionErrors (label : Label) (payloads : Array SourceData.Registration)
    (records : List Record) (complete : Bool := true) : Array String :=
  sourceDestinationIssues label payloads records complete ++ referenceNameErrors label records

/-- Assemble a complete label, or validate the accepted prefix of an open registration sequence. -/
def assemble (label : Label) (payloads : Array SourceData.Registration) (records : List Record)
    (complete : Bool := true) :
    Except (Array String) Assembly :=
  match NodeInventory.applyRegistrations label {} payloads with
  | .error errors => .error errors
  | .ok node => match resolve label records with
    | .error result => .error (diagnosticMessages label result)
    | .ok view =>
      let issues := admissionErrors label payloads records complete
      if issues.isEmpty then .ok (project node view) else .error issues

end Informal.NodeAssembly
