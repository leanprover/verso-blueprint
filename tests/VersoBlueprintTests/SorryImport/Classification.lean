/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint
import VersoBlueprint.Informal.ExternalCode.Render
import VersoBlueprintTests.SorryImport.Consumer

open Lean Informal Informal.Data

namespace Verso.VersoBlueprintTests.SorryImport.Classification

private unsafe def loadProviderSetup : CoreM ModuleSetup := do
  -- Dynamic imports must use the same cache-in-place artifact map as normal
  -- elaboration. Lake's public setup interface resolves that map without
  -- materializing canonical oleans or changing the selected import visibility.
  let output ← liftM <| IO.Process.output {
    cmd := "./scripts/lean-low-priority"
    args := #["lake", "-q", "query", "-J", "+VersoBlueprintTests.SorryImport.Classification:setup"]
  }
  unless output.exitCode == 0 do throwError "Provider setup failed: {output.stderr}"
  ofExcept <| Json.parse output.stdout >>= fromJson?

private unsafe def withProviderSetup (setup : ModuleSetup) (importAll : Bool)
    (action : CoreM Bool) (loadExts : Bool := true) : CoreM Bool := do
  -- `importModules` resets `runInitializersRef` in `withImporting`'s `finally`
  -- block, so re-enable initializer execution before each dynamic import.
  if loadExts then
    liftM enableInitializersExecution
  let env ← liftM <| importModules
    #[{ module := `VersoBlueprintTests.SorryImport.Provider, importAll }]
    {} (loadExts := loadExts) (level := .exported) (arts := setup.importArts)
  withEnv env action

private def statusOf (name : Name) : CoreM ProvedStatus := do
  analyzeDeclaration name

/-- This suite checks native-provider evidence and visibility-boundary facts.
Public Blueprint completion is covered by capture-backed consumer tests. -/
private def checkSorryEvidence (cases : Array (Name × Array SorryInfo)) : CoreM Bool := do
  for (name, expected) in cases do
    let actual ← statusOf name
    unless actual.sorryEvidence == expected do
      throwError "Unexpected evidence for {name}: {repr actual}; expected {repr expected}"
  return true

private def statementDependency : SorryInfo := { location := .statement, origin := .dependency }
private def proofDependency : SorryInfo := { location := .proof, origin := .dependency }
private def proofDirect : SorryInfo := { location := .proof }
private def proofUnknown : SorryInfo := { location := .proof, origin := .unknown }
private def unlocalized : SorryInfo := { location := .unknown, origin := .unknown }

-- Blueprint itself is still a legacy module. Run its actual classifier in an
-- environment imported at the ordinary module-system visibility level, rather
-- than accidentally testing the legacy import-all view of Provider.
private def ordinaryTypeOnlyControl : CoreM Bool := do
  let status ← statusOf `sorryImportTypeOnly
  return status.sorryEvidence == #[statementDependency, unlocalized] && status.hasUnverifiedCoverage &&
    status.isIncomplete && status.hasTypeGap && !status.hasProofGap &&
    !status.containsExplicitSorry && status.hasUnlocalizedSorry

-- Hidden bodies prove no local source hole. A clean type can isolate the gap
-- to the proof, but the origin of that gap remains unknown.
private def ordinaryEvidenceControl : CoreM Bool :=
  checkSorryEvidence #[
    (`sorryImportComplete, #[]),
    (`sorryImportCompleteDef, #[]),
    (`sorryImportAdmitted, #[proofUnknown]),
    (`sorryImportNumber, #[proofUnknown]),
    (`sorryImportComposed, #[proofUnknown]),
    (`sorryImportComposedDef, #[proofUnknown]),
    (`sorryImportBoth, #[statementDependency, unlocalized]),
    (`sorryImportHypothesis, #[statementDependency, unlocalized]),
    (`sorryImportAxiom, #[]),
    (`sorryImportOpaqueComplete, #[]),
    (`sorryImportOpaqueAdmitted, #[proofUnknown]),
    (`sorryImportExposed, #[proofDependency]),
    (`sorryImportExposedComplete, #[]),
    (`sorryImportStandardAxioms, #[]),
    (`SorryImportRecord, #[statementDependency]),
    (`SorryImportRecord.mk, #[statementDependency]),
    (`sorryImportRecordHypothesis, #[statementDependency]),
    (`SorryImportNestedRecord, #[statementDependency]),
    (`sorryImportNestedHypothesis, #[statementDependency]),
    (`SorryImportNestedCompleteRecord, #[]),
    (`sorryImportNestedCompleteHypothesis, #[]),
    (`SorryImportCompleteRecord, #[]),
    (`SorryImportCompleteRecord.mk, #[]),
    (``Quot, #[])
  ]

-- Import-all exposes evidence that an ordinary import cannot justify. In
-- particular, the complete type-only proof stays free of proof-side evidence.
private def importAllEvidenceControl : CoreM Bool :=
  checkSorryEvidence #[
    (`sorryImportComplete, #[]),
    (`sorryImportCompleteDef, #[]),
    (`sorryImportAdmitted, #[proofDirect]),
    (`sorryImportNumber, #[proofDirect]),
    (`sorryImportComposed, #[proofDependency]),
    (`sorryImportComposedDef, #[proofDependency]),
    (`sorryImportTypeOnly, #[statementDependency]),
    (`sorryImportHypothesis, #[statementDependency]),
    (`sorryImportBoth, #[statementDependency, proofDirect, proofDependency]),
    (`sorryImportAxiom, #[]),
    (`sorryImportOpaqueComplete, #[]),
    (`sorryImportOpaqueAdmitted, #[proofDirect]),
    (`SorryImportRecord, #[statementDependency]),
    (`sorryImportRecordHypothesis, #[statementDependency]),
    (`sorryImportNestedHypothesis, #[statementDependency]),
    (`SorryImportNestedCompleteRecord, #[]),
    (`sorryImportNestedCompleteHypothesis, #[]),
    (`SorryImportCompleteRecord, #[])
  ]

-- Cached absence cannot authorize completion of hidden declarations, whether
-- the hidden proof is actually complete or hides an omitted constructor hole.
private def hiddenBodyCoverageControl : CoreM Bool := do
  for name in #[`sorryImportComplete, `sorryImportCompleteDef,
      `sorryImportOpaqueComplete, `sorryImportNestedCompleteHypothesis,
      `sorryImportHiddenHelper] do
    let status ← statusOf name
    unless status.isIncomplete && status.hasUnverifiedCoverage &&
        !status.containsExplicitSorry do return false
  let helper ← statusOf `sorryImportExposedHiddenHelper
  unless (← statusOf `sorryImportAxiom).isAxiomLike do return false
  for name in #[`sorryImportExposedComplete, `SorryImportCompleteRecord,
      `SorryImportCompleteRecord.mk, `SorryImportNestedCompleteRecord, ``Quot] do
    unless (← statusOf name).isProved do
      throwError "Visible complete control remained unverified: {name}"
  let cached ← collectAxioms `sorryImportHiddenHelper
  let exposedCached ← collectAxioms `sorryImportExposedHiddenHelper
  return cached.isEmpty && exposedCached.isEmpty &&
    !helper.isProved && helper.hasUnverifiedCoverage

-- Batching retains independent evidence, hidden-body coverage, and authored
-- theorem kind when ordinary import visibility presents a public axiom view.
private def batchingAndKindControl : CoreM Bool := do
  let names := #[`sorryImportExposedComplete, `sorryImportComplete,
    `sorryImportAdmitted, `sorryImportAxiom]
  let statuses ← analyzeDeclarations names
  let individual ← names.mapM statusOf
  let refs ← (names.map ExternalRef.ofName).mapM registerExternalRef
  return statuses == individual && statuses[0]!.isProved &&
    statuses[1]!.isUnverified && statuses[2]!.hasKnownSorry &&
    statuses[3]!.isAxiomLike && refs.all (fun ref => ref.present && ref.provedStatus.isNone) &&
    refs[1]!.binding?.any (·.kind == .thm) && refs[2]!.binding?.any (·.kind == .thm)

-- Independently inspecting actual bodies resolves both clean and omitted-hole
-- cases. Import-all must verify complete controls, not merely lack evidence.
private def importAllBodyCoverageControl : CoreM Bool := do
  unless (← statusOf `sorryImportAxiom).isAxiomLike do return false
  let batch ← analyzeDeclarations #[`sorryImportComplete, `sorryImportCompleteDef,
    `sorryImportAxiom]
  unless batch.size == 3 && batch[0]!.isProved && batch[1]!.isProved &&
      batch[2]!.isAxiomLike do return false
  for name in #[`sorryImportComplete, `sorryImportCompleteDef,
      `sorryImportOpaqueComplete, `sorryImportStandardAxioms,
      `SorryImportCompleteRecord, `SorryImportNestedCompleteRecord,
      `sorryImportNestedCompleteHypothesis] do
    unless (← statusOf name).isProved do
      throwError "Complete control remained unverified: {name}"
  let helper ← statusOf `sorryImportHiddenHelper
  let exposed ← statusOf `sorryImportExposedHiddenHelper
  return helper.dependsOnSorry && helper.hasProofGap && !helper.isProved &&
    exposed.dependsOnSorry && !exposed.isProved

private def externalRefRenderingControl : CoreM Bool := do
  let checkedReference (reference : ExternalRef) : CoreM ExternalRef := do
    let reference ← registerExternalRef reference
    return reference.withStatus (some (← statusOf reference.requestName))
  let ref ← checkedReference (ExternalRef.ofName `sorryImportTypeOnly)
  let proofRef ← checkedReference (ExternalRef.ofName `sorryImportComposed)
  let completeRef ← registerExternalRef (ExternalRef.ofName `sorryImportComplete)
  let missingRef ← registerExternalRef (ExternalRef.ofName `unknownSorryImport)
  let nestedRef ← checkedReference (ExternalRef.ofName `sorryImportNestedHypothesis)
  let env ← getEnv
  let mut snippets : Lean.NameMap (VersoBlueprint.DeclSnippet.DenseSubVersoExport × VersoBlueprint.DeclSnippet.ManualDeclSnippet) := {}
  for r in #[ref, proofRef] do
    if let some cinfo := env.find? r.requestName then
      if let .ok payload ← (Informal.DeclSnippet.captureDeclPayload r.requestName cinfo).run' then
        snippets := snippets.insert r.requestName (payload.exports, payload.snippet)
  let lookupSnippet (name : Name) := snippets.get? name.eraseMacroScopes
  let html := (ExternalCode.renderPreviewHtml #[ref] lookupSnippet).render
  let proofHtml := (ExternalCode.renderPreviewHtml #[proofRef] lookupSnippet).render
  let renderHasUnknown := html.contains "depends on sorry"
  let proofRenderHasUnknown := proofHtml.contains "sorry detected" &&
    !proofHtml.contains "depends on sorry" && !proofHtml.contains "contains sorry"
  -- These refs are provider inventory only. A rendered ref or cached status
  -- does not establish current Blueprint completion.
  return ref.present && renderHasUnknown && proofRenderHasUnknown &&
    ref.provedStatus.any (fun status => status.sorryEvidence == #[statementDependency, unlocalized] && status.hasUnverifiedCoverage) &&
    completeRef.present &&
    nestedRef.provedStatus.any (fun status => status.sorryEvidence == #[statementDependency] && status.hasUnverifiedCoverage) &&
    !missingRef.present && missingRef.binding?.isNone && missingRef.observedStatus == some .missing

-- A missing collector extension cannot authorize body absence. The exposed
-- numeric consumer actually uses the admitted value; this is not an unused-let
-- control. Lean's original-kind module entries remain available in this import.
private def noExtsWithoutBodiesControl : CoreM Bool := do
  let names := #[`sorryImportNumber, `sorryImportExposed, `sorryImportAxiom,
    `sorryImportExposedComplete, `sorryImportComplete]
  let statuses ← analyzeDeclarations names
  let individual ← names.mapM analyzeDeclaration
  return statuses == individual &&
    statuses[0]!.isUnverified && !statuses[0]!.isAxiomLike &&
    statuses[1]!.isUnverified && !statuses[1]!.isProved &&
    statuses[2]!.isAxiomLike && statuses[3]!.isProved &&
    statuses[4]!.isUnverified && !statuses[4]!.isAxiomLike

-- Loading bodies supplies evidence even without initialized summary extensions.
-- Clean controls remain complete, and genuine axioms retain their own policy.
private def noExtsWithBodiesControl : CoreM Bool := do
  let hidden ← statusOf `sorryImportNumber
  let exposed ← statusOf `sorryImportExposed
  let axiomStatus ← statusOf `sorryImportAxiom
  let clean ← statusOf `sorryImportComplete
  return hidden.containsExplicitSorry && !hidden.isProved &&
    exposed.dependsOnSorry && !exposed.isProved &&
    axiomStatus.isAxiomLike && clean.isProved

-- Resolve the Lake artifact map once and run every import-visibility /
-- extension-loading configuration against that shared `ModuleSetup`.
/-- info: true -/
#guard_msgs in
#eval show CoreM Bool from do
  let setup ← loadProviderSetup
  let ordinary ← withProviderSetup setup false do
    let typeOnly ← ordinaryTypeOnlyControl
    let evidence ← ordinaryEvidenceControl
    let hiddenBodies ← hiddenBodyCoverageControl
    let batching ← batchingAndKindControl
    let refs ← externalRefRenderingControl
    return #[typeOnly, evidence, hiddenBodies, batching, refs].all id
  let importAll ← withProviderSetup setup true do
    let evidence ← importAllEvidenceControl
    let bodyCoverage ← importAllBodyCoverageControl
    return #[evidence, bodyCoverage].all id
  let noExtsOrdinary ← withProviderSetup setup false (loadExts := false) noExtsWithoutBodiesControl
  let noExtsImportAll ← withProviderSetup setup true (loadExts := false) noExtsWithBodiesControl
  return #[ordinary, importAll, noExtsOrdinary, noExtsImportAll].all id

end Verso.VersoBlueprintTests.SorryImport.Classification
