/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintNativeFixture
import VersoBlueprintTests.Blueprint.Support
import VersoBlueprint.Commands.Summary.Collect
import VersoBlueprint.Vbp
import VersoBlueprint.PreviewManifest.BlockRender
import VersoBlueprintTests.BlueprintProofLeanRefs.Provider

open Lean Verso Genre Manual Informal
open Verso.VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintProofLeanRefs

-- Two occurrences share a declaration, but can carry different evidence.
#guard Id.run do
  let ref : Data.ExternalRef := { written := `Nat.add, binding? := some { canonical := `Nat.add } }
  let proved := (ref.withStatus (some .proved))
  let hole := (ref.withStatus (some (.incomplete {
    knownSorry := #[{ location := .proof, origin := .direct }] })))
  let badge := ExternalCode.headerBadgeForDecl
  return badge proved == .proved && badge hole == .containsSorry &&
    (badge hole).title == s!"{StatusKeyEntry.warning.meaning} (contains sorry)" &&
    (declarationStatusPresentation hole.provedStatus true).summaryText == "sorry in proof" &&
    badge ref == .awaiting && badge { proved with binding? := none } == .missing &&
    badge (ref.withStatus (some (.incomplete {}))) == .unverified &&
    badge (ref.withStatus (some .axiomLike)) == .axiomLike &&
    badge (ref.withStatus (some (.incomplete {
      knownSorry := #[{ location := .statement, origin := .dependency }] }))) == .dependsOnSorry


@[blueprint "proof.inferred.dep"]
theorem inferredDependency : True := True.intro

theorem attachedResult : True := inferredDependency

theorem admittedAttachedResult : True := by sorry

theorem dependentAttachedResult : True := True.intro

-- Synthetic provider observations exercise replay and deduplication independently
-- of the classifier. Neither facet, input order, batching nor exact replay may
-- discard the original provider inventory.
#eval show IO Unit from do
  let good : Data.ExternalRef := {
    written := `Example.repeated
    binding? := some { canonical := `Example.repeated, kind := .thm, provedStatus := some .proved } }
  let known : Data.ProvedStatus := .incomplete { knownSorry := #[{
    location := .proof, origin := .dependency, refs? := some 2 }] }
  let unverified : Data.ProvedStatus := .incomplete { unverified := #[{
    location := .proof, declaration := good.requestName, reason := .bodyUnavailable }] }
  for isProof in #[false, true] do
    for status in #[known, unverified] do
      let gap := (good.withStatus (some status))
      for refs in #[#[good, gap], #[gap, good]] do
        -- Keep producer identities fixed across batching and exact replay.
        -- Both facets enter the identified slice and retain their authored side.
        let assemble := fun (indices : Array Nat) =>
          let records := indices.toList.map fun index =>
            ({ id := { moduleName := `Repeated, producer := `test, subject := `repeated,
                       site := index, slot := 0 },
               label := `repeated,
               nativeAssociations := BlueprintNativeFixture.associations `repeated (if isProof then `proof else `statement) #[refs[index]!],
               priority := none, source := none }
              : Contributions.Record)
          (NodeAssembly.assemble `repeated #[] records).map (·.node)
        let indices := (List.range refs.size).toArray
        let .ok batched := assemble indices
          | throw <| IO.userError "Repeated associations were rejected"
        let .ok (_, incremental) := indices.foldlM
            (fun (state : Array Nat × Data.NodeInventory) index => do
              let accumulated := state.1.push index
              return (accumulated, ← assemble accumulated)) (#[], ({} : Data.NodeInventory))
          | throw <| IO.userError "Incremental associations were rejected"
        let .ok replayed := assemble (indices ++ indices)
          | throw <| IO.userError "Replayed associations were rejected"
        for node in #[batched, incremental, replayed] do
          let refs := node.associatedExternalRefs
          unless refs.size == 1 && refs[0]!.observedStatus == some status &&
              node.leanDecls == #[good.requestName] do
            throw <| IO.userError "Same-facet deduplication discarded status evidence"
  for status in #[known, unverified, Data.ProvedStatus.incomplete {}, .missing, .axiomLike] do
    let ref := if status == .missing then { good with binding? := none } else good.withStatus (some status)
    let code : Data.Code := { definedTheorems := #[{
      kind := .thm
      name := good.requestName, provedStatus := .proved }] }
    let node : Data.NodeInventory := {
      kind := .theorem
      nativeAssociations := BlueprintNativeFixture.associations `providerSnapshot `proof #[ref]
      sources := #[BlueprintNativeFixture.source `providerSnapshot `blueprintFixtures none `lean (.leanInline code)] }
    let source : BlockCodeData := {
      externalDecls := node.associatedExternalRefs
      literateDeclarations := (RenderNode.ofNode `overlap node).literateDeclarations }
    let expected := if ref.present then status else Data.ProvedStatus.proved
    unless source.summaryExternalDecls.isEmpty == ref.present && source.externalDecls.size == 1 &&
        source.externalDecls[0]!.observedStatus == some status &&
        source.summaryLiterateDeclarations.declarations[0]!.provedStatus.reportJson == expected.reportJson do
      throw <| IO.userError "Panel display precedence discarded external status evidence"
    let data : BlockData := { label := `overlap, kind := .theorem, count := 1, codeData := some source }
    let rendered := CodeSummary.renderParts data { source := some source } (fun _ => none)
    unless rendered.statusMark.any (fun mark =>
        mark.title.contains "Validation unavailable" && mark.status == .unassessed) do
      throw <| IO.userError "Provider display status supplied a missing realization assessment"
  let code : Data.Code := { definedTheorems := #[{
    kind := .thm
    name := good.requestName, provedStatus := .proved }] }
  let node : Data.NodeInventory := {
    kind := .theorem
    nativeAssociations := BlueprintNativeFixture.associations `providerSnapshot `proof #[good]
    sources := #[BlueprintNativeFixture.source `providerSnapshot `blueprintFixtures none `lean (.leanInline code)] }
  let external := (good.withStatus (some unverified))
  let observed := { node with
    nativeAssociations := BlueprintNativeFixture.associations `providerSnapshot `proof #[external] }
  unless observed.associatedExternalRefs[0]!.provedStatus == some unverified do
    throw <| IO.userError "Inline provider inventory discarded external lookup evidence"

/--
warning: Label «proof.attachments.mixed»: external Lean name 'No.Such.AttachedResult' could not be resolved in current namespace/open declarations; reference remains unresolved
-/
#guard_msgs in
set_option verso.blueprint.externalCode.strictResolve false in
#docs (Manual) proofReferencesDoc "Proof references" :=
:::::::
:::lemma_ "proof.helper.owner" (lean := "Nat.add_comm")
A separately owned helper.
:::
:::lemma_ "proof.references" (lean := "Nat.add_assoc")
A statement with its own implementation.
:::
:::proof "proof.references" (lean := "Nat.add_comm, Nat.add_left_comm") (autoDeps := true) (uses := "proof.helper.owner")
A proof with two associated declarations.
:::
:::lemma_ "proof.attachments.only"
A statement whose Lean association is on the proof.
:::
:::proof "proof.attachments.only" (lean := "attachedResult") (autoDeps := true)
The attached theorem contributes to this node and infers its proof dependency.
:::
:::lemma_ "proof.attachments.admitted"
A statement with an incomplete associated proof.
:::
:::proof "proof.attachments.admitted" (lean := "admittedAttachedResult") (autoDeps := false)
The attached proof hole remains visible after capture.
:::
:::lemma_ "proof.attachments.mixed"
A proof with a resolved declaration and a missing association.
:::
:::proof "proof.attachments.mixed" (lean := "attachedResult, admittedAttachedResult, No.Such.AttachedResult") (autoDeps := false)
The proof panel retains a complete declaration, an admitted sibling, and a missing reference.
:::
:::lemma_ "proof.attachments.mixedDependent" (lean := "dependentAttachedResult") (uses := "proof.attachments.mixed") (autoDeps := false)
A dependent statement needs the full target's statement contract.
:::
:::lemma_ "proof.attachments.both" (lean := "attachedResult")
The same declaration can be mentioned on both facets.
:::
:::proof "proof.attachments.both" (lean := "attachedResult")
Both mentions retain their facet while contributing one canonical declaration.
:::
:::lemma_ "proof.without.references" (lean := "Nat.add_assoc")
A statement with implementation metadata.
:::
:::proof "proof.without.references"
A proof with no attached references.
:::
:::proof "proof.imported.crossFacet" (lean := "Provider.crossFacetProof")
This imported statement association also has a proof-facet occurrence.
:::
:::::::

/- Both facets contribute to node membership, dependency inference, and source inventory. -/
#eval show CoreM Unit from do
  let state ← Environment.resolvedState
  let some node := state.inventory.get? (Name.mkSimple "proof.references")
    | throwError "Missing proof-reference node"
  unless (node.nativeRefsOn `statement).map (·.requestName) == #[`Nat.add_assoc] &&
      (node.nativeRefsOn `proof).map (·.requestName) == #[`Nat.add_comm, `Nat.add_left_comm] do
    throwError "A declaration lost its authored facet"
  unless node.leanDecls == #[`Nat.add_assoc, `Nat.add_comm, `Nat.add_left_comm] do
    throwError "Proof declarations were excluded from node membership"
  unless (node.usesOn `proof).map (·.label) == #[Name.mkSimple "proof.helper.owner", Name.mkSimple "proof.without.references"] &&
      (node.usesOn `statement).isEmpty do
    throwError "Expected both proof providers and no statement dependency"
  unless (state.leanNameLabels.getD `Nat.add_comm #[]).map (·.node) ==
      #[Name.mkSimple "proof.helper.owner", Name.mkSimple "proof.references"] do
    throwError "Proof declarations were excluded from the accepted index"
  let some proofOnly := state.inventory.get? (Name.mkSimple "proof.attachments.only")
    | throwError "Missing proof-only association node"
  unless proofOnly.hasAssociatedCode && proofOnly.leanDecls == #[``attachedResult] &&
      (proofOnly.nativeRefsOn `proof).map (·.requestName) == #[``attachedResult] &&
      (proofOnly.usesOn `proof).map (·.label) == #[Name.mkSimple "proof.inferred.dep"] &&
      (proofOnly.usesOn `statement).isEmpty do
    throwError "Proof association did not contribute membership or inferred proof dependencies"
  let some admitted := state.inventory.get? (Name.mkSimple "proof.attachments.admitted")
    | throwError "Missing admitted proof association"
  unless (admitted.nativeRefsOn `proof).size == 1 && (admitted.nativeRefsOn `proof)[0]!.provedStatus.isNone do
    throwError "Ordinary proof association checked its proof during registration"
  let some mixed := state.inventory.get? (Name.mkSimple "proof.attachments.mixed")
    | throwError "Missing mixed proof associations"
  let refs := mixed.nativeRefsOn `proof
  let env ← getEnv
  let lookupSnippet := Informal.externalDeclSnippetPairLookup? env
  unless refs.map (·.observedStatus) == #[none, none, some .missing] &&
      (refs.extract 0 2).all (fun ref => ref.present && ref.binding?.any (·.kind == .thm) &&
        ref.range?.isSome && ref.selectionRange?.isSome &&
        ref.renderError?.isNone && (lookupSnippet ref.requestName).isSome) do
    throwError "Registration lost source facts or inspected a proof body"
  let preview := (ExternalCode.renderPreviewHtml refs lookupSnippet).render
  -- Both uncaptured rows show the awaiting mark, whose tooltip says so.
  unless countSubstr preview "bp_external_decl_awaiting bp_code_link_status_awaiting" == 2 &&
      countSubstr preview s!"title=\"{StatusKeyEntry.awaiting.meaning}\"" == 2 &&
      hasSubstr preview "declaration not found" && !hasSubstr preview "unverified" do
    throwError "Uncaptured display confused waiting, missing and unverified declarations"
  let name := ``attachedResult
  let some association := mixed.nativeAssociations.find? (fun association =>
    association.placement == `proof && association.reference.requestName == name)
    | throwError "Missing proof association for the project isolation control"
  let checks : Std.HashMap (Realizations.RealizationKey × Realizations.ObjectKey) Data.ProvedStatus := {}
  let checks := checks.insert (association.realization.keyFor `proof, ⟨⟨some `lean, `otherProject⟩, name.toString⟩) .proved
  let model := RenderNode.ofNode (Name.mkSimple "proof.attachments.mixed") mixed (nativeChecks := some checks)
  unless (model.proofExternalChecks.find? (·.1 == name)) == some (name, none) do
    throwError "A declaration in another project supplied the display status"
  let some both := state.inventory.get? (Name.mkSimple "proof.attachments.both")
    | throwError "Missing shared-facet association"
  unless both.leanDecls == #[``attachedResult] && both.associatedExternalRefs.size == 1 do
    throwError "The same declaration on two facets was counted twice"
  let proofGap : Data.ProvedStatus := .incomplete {
    knownSorry := #[{ location := .proof, origin := .dependency }] }
  let crossFacetGap : Data.NodeInventory := { both with
    nativeAssociations := both.nativeAssociations.map fun association =>
      if association.placement == `proof then
        { association with reference := (association.reference.withStatus (some proofGap)) }
      else association }
  unless (crossFacetGap.nativeRefsOn `proof)[0]!.provedStatus == some proofGap do
    throwError "Canonical deduplication erased proof-facet provider evidence"
  for status in #[Data.ProvedStatus.proved, .axiomLike, .missing,
      proofGap, .incomplete { knownSorry := #[{ location := .unknown, origin := .unknown }] },
      .incomplete { unverified := #[{ location := .proof, reason := .bodyUnavailable }] }] do
    let associations := proofOnly.nativeAssociations.map fun association =>
      { association with reference := if status == .missing then { association.reference with binding? := none } else association.reference.withStatus (some status) }
    let changed := { proofOnly with nativeAssociations := associations }
    unless (changed.nativeRefsOn `proof)[0]!.observedStatus == some status &&
        (changed.nativeRefsOn `proof)[0]!.present == (status != .missing) do
      throwError "Proof association provider facts did not survive projection"

-- Add a second proof association to a compiled imported node. Export only this
-- local contribution and check both associations again after another import.
private def contributeProofReferences (label : Data.Label) (references : Array Data.ExternalRef)
    (payload : SourceData.Registration := {}) :
    CoreM (Option Data.NodeInventory) := do
  let fact : Contributions.Record := {
    id := ⟨← getMainModule, `test.proofAssociations, label, 0, 0⟩
    label, nativeAssociations := BlueprintNativeFixture.associations label `proof references
    priority := none, source := none }
  Environment.contributeRecord fact payload

run_meta do
  let ref ← registerExternalRef
    (Data.ExternalRef.ofName ``Provider.secondProof)
  let some _ ← contributeProofReferences (Name.mkSimple "proof.imported.associations") #[ref]
    | throwError "Could not extend the imported proof associations"
  let some node ← Environment.getNodeInventory? (Name.mkSimple "proof.imported.associations")
    | throwError "Missing imported proof node"
  unless node.leanDecls == #[``Provider.firstProof, ``Provider.secondProof] do
    throwError "Local proof association discarded imported membership"

-- Re-observe a compiled admitted proof with a synthetic neutral snapshot.
-- This is a projection/replay control, not a claim about classifier output.
run_meta do
  let ref ← registerExternalRef
    (Data.ExternalRef.ofName ``Provider.admittedProof)
  let ref := (ref.withStatus (some (← Data.analyzeDeclaration ref.requestName)))
  let neutral := (ref.withStatus (some .proved))
  let some _ ← contributeProofReferences (Name.mkSimple "proof.imported.repeated") #[neutral, ref]
    | throwError "Could not repeat the imported proof association"
  let some node ← Environment.getNodeInventory? (Name.mkSimple "proof.imported.repeated")
    | throwError "Missing repeated imported proof node"
  unless (node.nativeRefsOn `proof).size == 1 &&
      node.associatedExternalRefs[0]!.provedStatus.any (·.isIncomplete) &&
      node.leanDecls == #[``Provider.admittedProof] do
    throwError "Repeated compiled proof association erased incompleteness"

-- Synthetic neutral inline evidence tests display precedence. The external
-- snapshot supplies the actual admitted proof's classification.
run_meta do
  withEnv (← getEnv) do
    let ref ← registerExternalRef
      (Data.ExternalRef.ofName ``Provider.admittedProof)
    let ref := (ref.withStatus (some (← Data.analyzeDeclaration ref.requestName)))
    let code : Data.Code := { definedTheorems := #[{
      kind := .thm
      name := ``Provider.admittedProof, provedStatus := .proved }] }
    let some _ ← contributeProofReferences (Name.mkSimple "proof.inline.overlap") #[ref] {
      kind := some .theorem, sources := #[BlueprintNativeFixture.source (Name.mkSimple "proof.inline.overlap") `blueprintFixtures none `lean (.leanInline code)] }
      | throwError "Could not register inline/external overlap"
    let some node ← Environment.getNodeInventory? (Name.mkSimple "proof.inline.overlap")
      | throwError "Missing inline/external overlap"
    let source : BlockCodeData := {
      externalDecls := node.associatedExternalRefs
      literateDeclarations := (RenderNode.ofNode (Name.mkSimple "proof.inline.overlap") node).literateDeclarations }
    unless source.externalDecls.size == 1 &&
        source.externalDecls[0]!.observedStatus.any (·.isIncomplete) &&
        node.inlineCodes[0]!.definedTheorems[0]!.provedStatus == .proved &&
        source.summaryExternalDecls.isEmpty &&
        source.summaryLiterateDeclarations.definedTheorems[0]!.provedStatus.isIncomplete do
      throwError "Inline/external provider snapshots were not preserved independently"

/- Page HTML, cached proof previews, manifest facets, and node queries retain the same proof refs. -/
#eval withCapturedModel fun model => do
  let (html, state) ← renderManualDocHtmlStringAndState extension_impls% proofReferencesDoc (model := model)
  unless hasSubstr html "Lean declarations attached to this proof" do
    throw <| IO.userError "Proof declaration panel missing from page HTML"
  let files ← PreviewManifest.buildPreviewDataFiles none extension_impls%
    (fun message => throw <| IO.userError message)
    (PreviewManifest.PreparedPreviewState.prepare state)
    ({ mode := .none } : ExternalMarkupRender.Config)
  let label := Name.mkSimple "proof.references"
  let some statement := files.manifest.findEntry? (PreviewCache.statementKey label)
    | throw <| IO.userError "Missing statement facet"
  let some proof := files.manifest.findEntry? (PreviewCache.proofKey label)
    | throw <| IO.userError "Missing proof facet"
  unless statement.codeData.any (·.externalDecls.map (·.requestName) == #[`Nat.add_assoc]) &&
      proof.codeData.any (·.externalDecls.map (·.requestName) == #[`Nat.add_comm, `Nat.add_left_comm]) &&
      proof.leanCodePreviewKeys.size == 2 do
    throw <| IO.userError "Manifest borrowed declarations from the other facet"
  -- Rendered HTML bodies of external declarations belong in `htmlCache`, not `manifest.previews`.
  unless proof.codeData.any (fun code =>
        !code.externalDecls.isEmpty &&
        code.externalDecls.all (·.renderError?.isNone)) do
    throw <| IO.userError "Manifest proof externalDecls reported an unexpected render error"
  let manifestJson := (← IO.ofExcept files.manifest.encode).compress
  if hasSubstr manifestJson "hoverPayloads" || hasSubstr manifestJson "bp_external_decl_line" then
    throw <| IO.userError "Manifest retained rendered external declaration HTML outside htmlCache"
  for key in proof.leanCodePreviewKeys do
    unless (← previewBodyHtml? files key).any (fun html => !html.isEmpty) do
      throw <| IO.userError s!"Missing rendered external declaration preview for {key}"
  let noRefs := Name.mkSimple "proof.without.references"
  unless (files.manifest.findEntry? (PreviewCache.proofKey noRefs)).any
      (fun entry => entry.codeData.isNone && entry.leanCodePreviewKeys.isEmpty) do
    throw <| IO.userError "An unattached proof borrowed statement code"
  let some proofBody := (← previewBodyHtml? files (PreviewCache.proofKey label))
    | throw <| IO.userError "Missing cached proof HTML"
  let rendered := PreviewManifest.BlockRender.renderWithRenderedContent {} proof {
    body := .raw proofBody
    codeBodies := #[.raw "Supporting declaration preview"]
    codeData := proof.codeData.getD {}
  }
  unless hasSubstr rendered.render "Lean declarations attached to this proof" &&
      hasSubstr rendered.render "Supporting declaration preview" do
    throw <| IO.userError "Cached proof rendering dropped its supporting declarations"
  let .ok (some query) := VersoBlueprint.Vbp.parseQueryPlan ["node", "proof.references"]
    | throw <| IO.userError "Node query failed to parse"
  let index := files.manifest.index
  let .ok result ← query.run index
    | throw <| IO.userError "Node query reported unknown label"
  let .ok proofJson := result.getObjVal? "proof"
    | throw <| IO.userError "Node query omitted the proof facet"
  unless (proofJson.getObjVal? "codeData").toOption == some (toJson proof.codeData) do
    throw <| IO.userError "Node query dropped proof reference metadata"
  let .ok (some codeQuery) := VersoBlueprint.Vbp.parseQueryPlan ["code", "attachedResult"]
    | throw <| IO.userError "Code query failed to parse"
  let .ok codeResult ← codeQuery.run index
    | throw <| IO.userError "Code query failed unexpectedly"
  let .ok matchingLabels := codeResult.getObjValAs? (Array Json) "labels"
    | throw <| IO.userError "Code query omitted its labels"
  unless matchingLabels.any (fun entry => (entry.getObjValAs? String "label").toOption ==
      some "proof.attachments.only") do
    throw <| IO.userError "Code query omitted a proof-only association"
  -- The statement heading reports the node's assessment even when only the
  -- proof has a declaration panel. Related entries carry the same mark.
  for (name, expected) in #[("proof.attachments.only", "proved"),
      ("proof.attachments.admitted", "warning"), ("proof.attachments.mixed", "missing")] do
    let key := Name.mkSimple name
    let some data := TraversalIndex.Nodes.capturedData? state key
      | throw <| IO.userError s!"Missing captured node {name}"
    let heading := CodeSummary.renderParts data { source := data.codeData } (fun _ => none)
    let entry := heading.codeEntry.render
    unless data.codeData.isNone && heading.statusMark.any (·.status.classSuffix == expected) &&
        entry.contains s!"bp_code_link_status_{expected}" && entry.contains "bp_code_summary_status" &&
        !entry.contains "bp_code_hover_none" && !entry.contains "bp_code_decl_list" &&
        !entry.contains "No associated Lean declarations" do
      throw <| IO.userError s!"Expected a {expected} heading without statement code for {name}"
    unless (CodeSummary.blockStatusVisual data).classSuffix == expected &&
        (index.statusOf key).any (·.classSuffix == expected) do
      throw <| IO.userError s!"Related entry for {name} disagrees with its heading"
  for (label, complete) in #[("proof.attachments.only", true), ("proof.attachments.admitted", false)] do
    let .ok (some statusQuery) := VersoBlueprint.Vbp.parseQueryPlan ["status", label]
      | throw <| IO.userError "Status query failed to parse"
    let .ok status ← statusQuery.run index
      | throw <| IO.userError s!"Status query reported unknown label for {label}"
    let .ok validation := status.getObjVal? "validation"
      | throw <| IO.userError "Status query omitted captured validation"
    unless (validation.getObjValAs? Bool "captured").toOption == some true &&
        ((validation.getObjVal? "standing" >>= (·.getObjValAs? Validation.Standing "proof")).toOption ==
          some (if complete then .complete else .unfinished)) do
      throw <| IO.userError "Status query ignored the proof association's native validation"
    let .ok declarations := status.getObjValAs? (Array Json) "sourceDeclarationSnapshots"
      | throw <| IO.userError "Status query omitted declaration inventory"
    unless declarations.size == 1 &&
        (declarations[0]!.getObjValAs? String "facet").toOption == some "proof" &&
        (declarations[0]!.getObjValAs? String "association").toOption == some "external" do
      throw <| IO.userError "Status query lost proof association provenance"
  let mixedLabel := "proof.attachments.mixed"
  let some mixedProof := files.manifest.findEntry? (PreviewCache.proofKey (Name.mkSimple mixedLabel))
    | throw <| IO.userError "Missing mixed proof's rendered facet"
  let mixedChecks := mixedProof.codeData.map (·.displayExternalDecls) |>.getD #[]
  unless mixedChecks.size == 3 && mixedChecks[0]!.provedStatus == some .proved &&
      mixedChecks[1]!.provedStatus.any (·.containsExplicitSorry) && !mixedChecks[2]!.present do
    throw <| IO.userError "The mixed proof panel did not retain distinct captured declaration statuses"
  -- Each row shows its mark; the tooltip says what it means and, when unfinished, where.
  unless hasSubstr html "bp_external_decl_header_status bp_external_decl_ok bp_code_link_status_proved" &&
      hasSubstr html "bp_external_decl_header_status bp_external_decl_sorry bp_code_link_status_warning" &&
      hasSubstr html s!"title=\"{StatusKeyEntry.warning.meaning} (contains sorry)\"" &&
      hasSubstr html "declaration not found" && !hasSubstr html "awaiting capture" do
    throw <| IO.userError "Page HTML did not show current per-declaration statuses and source errors"
  for (decl, badge) in #[( ``attachedResult, "bp_external_decl_ok bp_code_link_status_proved"),
      (``admittedAttachedResult, "bp_external_decl_sorry bp_code_link_status_warning")] do
    let key := TraversalIndex.LeanCodePreviews.lookupKey decl
    unless (← previewBodyHtml? files key).any (·.contains s!"bp_external_decl_header_status {badge}") do
      throw <| IO.userError s!"Generated Lean code preview lost the checked status of {decl}"
  let .ok (some mixedQuery) := VersoBlueprint.Vbp.parseQueryPlan ["status", mixedLabel]
    | throw <| IO.userError "Mixed proof status query failed to parse"
  let .ok mixed ← mixedQuery.run index
    | throw <| IO.userError "Mixed proof status query reported unknown label"
  let .ok validation := mixed.getObjVal? "validation"
    | throw <| IO.userError "Mixed proof lost its captured assessment"
  unless (validation.getObjValAs? Bool "captured").toOption == some true &&
      (validation.getObjVal? "standing" >>= (·.getObjValAs? Validation.Standing "proof")).toOption == some .missing do
    throw <| IO.userError "Mixed proof did not retain the missing sibling standing"
  let .ok diagnostics := validation.getObjValAs? (Array Json) "sourceDiagnostics"
    | throw <| IO.userError "Mixed proof status omitted capture diagnostics"
  unless diagnostics.any (fun diagnostic =>
      (diagnostic.getObjValAs? String "code").toOption == some "missing-declaration" &&
      (diagnostic.getObjValAs? String "subject").toOption == some "No.Such.AttachedResult") do
    throw <| IO.userError "Mixed proof status omitted its missing native declaration"
  let .ok declarations := mixed.getObjValAs? (Array Json) "sourceDeclarationSnapshots"
    | throw <| IO.userError "Mixed proof status omitted declaration inventory"
  let verdict (field : String) (row : Json) :=
    (row.getObjVal? field >>= (·.getObjValAs? String "verdict")).toOption
  unless declarations.map (verdict "sourceSnapshotStatus") ==
      #[some "awaiting-capture", some "awaiting-capture", some "missing"] do
    throw <| IO.userError "Mixed proof query rewrote registration statuses with fresh checks"
  unless (declarations[2]?.bind fun row => (row.getObjVal? "kind").toOption) == some Json.null &&
      (declarations.extract 0 2).all (fun row =>
        (row.getObjVal? "kind").toOption == some (toJson Data.DeclarationKind.thm)) do
    throw <| IO.userError "Missing references must not be reported as definitions"
  let .ok currentChecks := validation.getObjValAs? (Array Json) "externalDeclarationChecks"
    | throw <| IO.userError "Mixed proof query omitted current external checks"
  let verdictFor (decl : Name) := currentChecks.findSome? fun row =>
    if (row.getObjValAs? String "name").toOption == some decl.toString then verdict "status" row else none
  unless verdictFor ``attachedResult == some "complete" && verdictFor ``admittedAttachedResult == some "incomplete" &&
      verdictFor `No.Such.AttachedResult == none && currentChecks.size == 2 &&
      currentChecks.all (fun row => (row.getObjValAs? String "facet").toOption == some "proof") do
    throw <| IO.userError "Mixed proof query lost the different captured outcomes or their facet"

open Lean Elab Command in
run_cmd liftTermElabM do
  let .ok snapshot ← Realizations.Assessment.run
    | throwError "Mixed proof capture failed"
  let mixedLabel := Name.mkSimple "proof.attachments.mixed"
  let dependent := Name.mkSimple "proof.attachments.mixedDependent"
  let graph := Graph.buildModel snapshot #[dependent]
  let some mixed := graph.nodes.find? (·.label == mixedLabel)
    | throwError "Mixed proof is missing from the dependency graph"
  unless (snapshot.assessmentFor mixedLabel).proof == some .missing &&
      mixed.statementStatus == .formalized && mixed.proofStatus == .incomplete &&
      mixed.actionableStage == some "proof" do
    throwError "The missing proof member did not stay distinct from the checked statement"
  let assessment := snapshot.assessmentFor dependent
  unless assessment.isComplete &&
      graph.nodes.any (fun node => node.label == dependent && node.statementStatus == .formalized) do
    throwError "A prose citation must leave the dependent Lean theorem assessed independently"
  let summary ← liftM (m := CoreM) (Commands.buildSummary snapshot)
  unless summary.missingLeanDecls.countP (·.label == mixedLabel) == 1 &&
      summary.actionablePriorities.any (fun item => item.label == mixedLabel && item.stage == "proof") do
    throwError "Summary lost the missing declaration or counted the mixed node as closed"

/--
error: Label «proof.duplicate» has duplicate external Lean reference 'Nat.add' (canonical 'Nat.add'); previously declared as 'Nat.add'
-/
#guard_msgs in
#docs (Manual) duplicateProofRefs "Duplicate proof refs" :=
:::::::
:::lemma_ "proof.duplicate"
Statement.
:::
:::proof "proof.duplicate" (lean := "Nat.add, Nat.add")
Proof.
:::
:::::::

/--
error: Label «proof.missing»: external Lean name 'No.Such.ProofHelper' could not be resolved in current namespace/open declarations
-/
#guard_msgs in
#docs (Manual) missingProofRef "Missing proof ref" :=
:::::::
:::lemma_ "proof.missing"
Statement.
:::
:::proof "proof.missing" (lean := "No.Such.ProofHelper")
Proof.
:::
:::::::

end Verso.VersoBlueprintTests.BlueprintProofLeanRefs

-- Lean has two different declarations here. A label's readable spelling would
-- collapse them, leaving consumers unable to attribute the incomplete check.
theorem «IdentityFixture.witness» : True := trivial
theorem IdentityFixture.witness : True := by sorry

#docs (Manual) identityFixture "Structural declaration names" :=
:::::::
:::theorem "declNames" (lean := "«IdentityFixture.witness», IdentityFixture.witness")
A flat name and a hierarchical name.
:::
:::::::

open Lean Elab Command in
run_cmd liftTermElabM do
  let model ← captureRenderModel none
  let files ← buildManualPreviewDataFiles extension_impls% identityFixture (model := model)
    (logError := fun msg => throw (IO.userError msg))
  let index := files.manifest.index
  let query (selector : String) : TermElabM Json := do
    let .ok (some plan) := VersoBlueprint.Vbp.parseQueryPlan [selector, "declNames"]
      | throwError "could not parse {selector}"
    let .ok result ← liftM (plan.run (m := IO) index) | throwError "unknown label"
    return result
  let status ← query "status"
  let .ok rows := status.getObjVal? "validation" >>= (·.getObjValAs? (Array Json) "externalDeclarationChecks")
    | throwError "missing checks"
  let flat := Name.mkSimple "IdentityFixture.witness"
  let nested := `IdentityFixture.witness
  let resultFor (name : Name) := rows.findSome? fun row => do
    guard ((row.getObjValAs? Name "name").toOption == some name)
    (row.getObjVal? "status" >>= (·.getObjValAs? String "verdict")).toOption
  unless rows.size == 2 && resultFor flat == some "complete" && resultFor nested == some "incomplete" do
    throwError "check was assigned to the wrong declaration"
  let .ok target := (← query "frontier").getObjVal? "target" | throwError "missing target"
  for (obj, field) in #[(status, "sourceDeclarationSnapshots"),
      (← query "node-compact", "declarations"), (target, "declarations")] do
    let .ok decls := obj.getObjValAs? (Array Json) field | throwError "missing {field}"
    unless decls.filterMap (fun d => (d.getObjValAs? Name "name").toOption) == #[flat, nested] do
      throwError "lossy Lean names in {field}"
