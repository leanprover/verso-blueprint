/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintImportedContributions.LateAttachment
import VersoBlueprintTests.BlueprintImportedContributions.GraphFreeDoc
import VersoBlueprintTests.Blueprint.Support

open Lean Verso
open Verso.Genre.Manual
open Verso.VersoBlueprintTests.Blueprint.Support

private def graphDoc : Doc.VersoDoc Genre.Manual :=
  .mk (fun _ => %doc VersoBlueprintTests.BlueprintImportedContributions.Doc) "{}"

private def graphFreeDoc : Doc.VersoDoc Genre.Manual :=
  .mk (fun _ => %doc VersoBlueprintTests.BlueprintImportedContributions.GraphFreeDoc) "{}"

private def manualImpls : ExtensionImpls := extension_impls%

#test_blueprint "imported-late-attachments" graphDoc.toPart

-- The generator sees the attachment after both documents and their overview
-- commands have been compiled. Every rendered view must use the final semantics.
#eval withCapturedModel fun model => do
  let expected : Array Informal.Data.UseRef := #[
    { label := `proof_dep, intent := .technical },
    { label := `statement_dep }
  ]
  for (doc, withGraph) in #[(graphDoc, true), (graphFreeDoc, false)] do
    let files ← buildManualPreviewDataFiles manualImpls doc (model := model)
    let some statement := files.manifest.findEntry? "key_theorem--statement"
      | throw <| IO.userError "Missing statement preview"
    let some proof := files.manifest.findEntry? "key_theorem--proof"
      | throw <| IO.userError "Missing proof preview"
    unless statement.proofUses == expected && proof.proofUses == expected do
      throw <| IO.userError s!"Late dependency missing from preview: {repr proof.proofUses}"
    unless statement.tags.contains "late" && proof.effort == some "small" do
      throw <| IO.userError "Late metadata missing from previews"
    unless !statement.leanCodePreviewKeys.isEmpty do
      throw <| IO.userError "Late Lean association missing from statement preview"
    let some statementHtml := (← previewBodyHtml? files statement.key)
      | throw <| IO.userError "Missing statement HTML"
    let some proofHtml := (← previewBodyHtml? files proof.key)
      | throw <| IO.userError "Missing proof HTML"
    unless hasSubstr statementHtml "A statement declared in this module." &&
        hasSubstr proofHtml "A proof declared in a different module from its statement." do
      throw <| IO.userError "Refreshing semantics replaced a chapter's body"
    if withGraph then
      let some node := files.graphs.findSome? fun graph =>
          graph.nodes.find? (·.label == `key_theorem)
        | throw <| IO.userError "Missing graph node"
      unless node.proofUses == proof.proofUses do
        throw <| IO.userError "Graph and preview dependencies disagree"
    else
      unless files.graphs.isEmpty do
        throw <| IO.userError "A graph-free document acquired a graph"

#eval show CoreM Unit from do
  let some node ← Informal.Environment.getNodeInventory? `key_theorem | throwError "Missing node"
  unless node.usesOn `proof == #[
      { label := `proof_dep, intent := .technical }, { label := `statement_dep }] do
    throwError "Final environment lost the late dependency"

-- Traversal resolves nested occurrences without rewriting their compiled payloads.
#eval withCapturedModel fun model => do
  let occurrence : Informal.BlockOccurrence := {
    label := `key_theorem
    role := .proof
    count := 47
    partPrefix := some "Appendix"
    foldProofBlock := true
    sourceLocation := .unavailable "original chapter location"
  }
  let nested : Doc.Block Genre.Manual := .blockquote #[
    .other (Informal.Block.informal occurrence) #[.para #[.text "Nested proof"]]
  ]
  let custom : Doc.Block Genre.Manual :=
    .other (Informal.Commands.Block.graph { selection := some #[] }) #[]
  let (traversed, state) ← Informal.traverseManualBlocks #[nested, custom]
    (model.withExtensions extension_impls%)
  let .blockquote #[.other container #[.para #[.text "Nested proof"]]] := traversed[0]!
    | throw <| IO.userError "Traversal changed nested document structure"
  unless container.data == toJson occurrence && (container.data.getObjVal? "tags").toOption.isNone do
    throw <| IO.userError "Compiled occurrences acquired copied semantic metadata"
  let .ok resolved := Informal.TraversalIndex.Nodes.resolve state occurrence
    | throw <| IO.userError "Missing shared rendering node"
  unless resolved.count == 47 && resolved.partPrefix == some "Appendix" &&
      resolved.foldProofBlock && resolved.sourceLocation == occurrence.sourceLocation &&
      resolved.isProof && resolved.tags.contains "late" do
    throw <| IO.userError "Shared rendering data lost occurrence settings or late metadata"
  for entry in Informal.GraphApi.cachedEntries state do
    let .ok entry := entry | throw <| IO.userError "Invalid cached graph"
    unless entry.data.nodes.isEmpty do
      throw <| IO.userError "The project model replaced an explicitly empty selection"

  -- Saved traversal data is sufficient for rendering; no recapture or AST repair is needed.
  let .ok restored := fromJson? (α := Verso.Genre.Manual.TraverseState) (toJson state)
    | throw <| IO.userError "Could not restore the rendering registry"
  let restoredHtml ← Informal.renderManualBlocksHtmlWithState traversed extension_impls% restored
  unless hasSubstr restoredHtml.render "Nested proof" &&
      (Informal.TraversalIndex.Nodes.capturedData? restored `key_theorem).any (·.tags.contains "late") do
    throw <| IO.userError "Restored traversal lost the captured rendering context"
  let build state := Informal.PreviewManifest.buildPreviewDataFiles none extension_impls%
    (fun message => throw <| IO.userError message)
    (Informal.PreviewManifest.PreparedPreviewState.prepare state)
  let files ← build state
  let restoredFiles ← build restored
  unless !files.manifest.previews.isEmpty &&
      (← IO.ofExcept files.manifest.encode) == (← IO.ofExcept restoredFiles.manifest.encode) &&
      toJson files.htmlCache == toJson restoredFiles.htmlCache do
    throw <| IO.userError "Restoring traversal changed the generated manifest or preview cache"

  -- The public cross-reference projection omits unrendered nodes and code-render payloads.
  let xref := Informal.PreviewManifest.buildPublicXrefJson restored
  let .ok contents := do
      let domain ← xref.getObjVal? Informal.TraversalIndex.Nodes.domainName.toString
      domain.getObjVal? "contents"
    | throw <| IO.userError "Missing public node cross-references"
  let .ok #[target] := (contents.getObjVal? "key_theorem").bind Json.getArr?
    | throw <| IO.userError "Missing rendered node cross-reference"
  let .ok data := target.getObjVal? "data"
    | throw <| IO.userError "Missing public node metadata"
  unless (data.getObjValAs? (Array String) "tags").toOption.any (·.contains "late") &&
      (data.getObjVal? "externalRefs").toOption.isNone &&
      (data.getObjVal? "defaultStatement").toOption.isNone &&
      (data.getObjVal? "codeData").toOption.isNone &&
      (data.getObjVal? "role").toOption.isNone &&
      (contents.getObjVal? "statement_dep").toOption.isNone do
    throw <| IO.userError "Public cross-references leaked rendering payloads or unrendered nodes"

-- Proof-only site for an attribute-backed node whose authored statement is omitted:
-- the public xref file retains the node link without leaking
-- the omitted statement blocks.
section ProofOnlyXrefControl
open Informal

/-- Attribute docstring on proof-only xref control theorem. -/
@[blueprint "proof_only_xref_node"]
theorem proofOnlyXrefNodeThm : True := trivial

#docs (Genre.Manual) proofOnlyXrefStatementDoc "Omitted statement chapter" :=
:::::::
:::theorem "proof_only_xref_node"
OmittedStatementMarker7391
:::
:::::::

#docs (Genre.Manual) proofOnlyXrefProofDoc "Proof-only chapter" :=
:::::::
:::proof "proof_only_xref_node"
Proof body rendered in the proof-only site.
:::

:::theorem "xref_facet_control"
:::

:::proof "xref_facet_control"
The filled proof supplies the public link for this label.
:::
:::::::

end ProofOnlyXrefControl

#eval withCapturedModel fun model => do
  let marker := "OmittedStatementMarker7391"
  let (html, state) ← renderManualDocHtmlStringAndState manualImpls proofOnlyXrefProofDoc (model := model)
  let files ← buildManualPreviewDataFiles manualImpls proofOnlyXrefProofDoc (model := model)
  let some renderNode := Informal.TraversalIndex.Nodes.node? state `proof_only_xref_node
    | throw <| IO.userError "Missing RenderNode for proof_only_xref_node"
  unless (model.resolveStatementBlocks? renderNode.defaultStatement).any (fun prepared =>
      hasSubstr (toJson prepared.blocks).compress marker) do
    throw <| IO.userError "Positive control failed: traversal RenderNode missing omitted statement marker"
  let xref := Informal.PreviewManifest.buildPublicXrefJson state
  let .ok contents := do
      let domain ← xref.getObjVal? Informal.TraversalIndex.Nodes.domainName.toString
      domain.getObjVal? "contents"
    | throw <| IO.userError "Missing public node cross-references for proof-only site"
  let .ok #[target] := (contents.getObjVal? "proof_only_xref_node").bind Json.getArr?
    | throw <| IO.userError "Proof-only site lost public xref link for proof_only_xref_node"
  let .ok data := target.getObjVal? "data"
    | throw <| IO.userError "Missing public node metadata for proof_only_xref_node"
  let .ok #[proofTarget] := (contents.getObjVal? "xref_facet_control").bind Json.getArr?
    | throw <| IO.userError "Missing public xref for the filled proof and empty statement"
  let .ok proofFacet := proofTarget.getObjVal? "data" >>= (·.getObjValAs? String "facet")
    | throw <| IO.userError "Missing public facet for the filled proof"
  unless (Informal.TraversalIndex.Nodes.occurrence? state `xref_facet_control).any
        (·.role == .authoredStatement) && proofFacet == "proof" &&
      (proofTarget.getObjValAs? String "id").toOption == some "--informal-preview-xref_facet_control--proof" do
    throw <| IO.userError s!"Public facet and proof anchor disagree: {proofTarget.compress}"
  unless (data.getObjVal? "defaultStatement").toOption.isNone &&
      !hasSubstr html marker &&
      !hasSubstr (← IO.ofExcept files.manifest.encode).compress marker &&
      !hasSubstr (toJson files.htmlCache).compress marker &&
      !hasSubstr xref.compress marker do
    throw <| IO.userError "Proof-only site leaked omitted statement marker into public artifacts"
  IO.FS.withTempDir fun tmpDir => do
    let outDir := tmpDir / "html-multi"
    let cfg : Verso.Genre.Manual.Config := { destination := tmpDir }
    Verso.Genre.Manual.emitFindHtml [] outDir state cfg
    let findIndex := outDir / "find" / "index.html"
    let versoPage ← IO.FS.readFile findIndex
    Informal.PreviewManifest.emitPublicXref outDir state
    let xrefText ← IO.FS.readFile (outDir / "xref.json")
    unless (← IO.FS.readFile findIndex) == versoPage &&
        !hasSubstr versoPage marker && !hasSubstr versoPage "defaultStatement" do
      throw <| IO.userError "Expected Verso's unchanged find page without private data"
    unless (Json.parse xrefText).toOption == some xref &&
        hasSubstr xrefText "proof_only_xref_node" &&
        !hasSubstr xrefText marker && !hasSubstr xrefText "defaultStatement" do
      throw <| IO.userError "Unexpected public cross-reference data"

section PlacementRetraversal
open Informal

/-- OriginalAttributePlacementMarker. -/
@[blueprint "placement_retraversal"]
theorem placementRetraversalThm : True := trivial

@[blueprint "code_only_retraversal" (docstring := false)]
theorem codeOnlyRetraversalThm : True := trivial

#docs (Genre.Manual) placementRetraversalDoc "Reusable attribute placement" :=
:::::::
{blueprint_node "placement_retraversal"}
:::::::

#docs (Genre.Manual) codeOnlyRetraversalDoc "Reusable code-only placement" :=
:::::::
{blueprint_node "code_only_retraversal"}
:::::::

#docs (Genre.Manual) placementRetraversalOverride "New default statement" :=
:::::::
:::theorem "placement_retraversal"
AuthoredPlacementOverrideMarker.
:::

:::theorem "code_only_retraversal"
RemovedPlacementStatementMarker.
:::
:::::::

private def captureWithoutProse (labels : Array Lean.Name) :
    Lean.Elab.Term.TermElabM RenderModel :=
  Lean.withoutModifyingEnv do
    Lean.modifyEnv fun env =>
      Informal.Environment.informalExt.modifyState env fun st =>
        labels.foldl (init := st) fun st label =>
          match st.inventory.get? label with
          | some node =>
            let sources := node.sources.filter fun s =>
              match s.payload with
              | .prose _ => false
              | _ => true
            { st with inventory := st.inventory.insert label { node with sources } }
          | none => st
    Informal.captureRenderModel none

#eval show Lean.Elab.Term.TermElabM Unit from do
  let modelBeforePlacementOverride ← captureWithoutProse #[`placement_retraversal, `code_only_retraversal]
  let modelAfterPlacementOverride ← Informal.captureRenderModel none
  liftM (m := IO) do
  let label := `placement_retraversal
  let key := PreviewCache.statementKey label
  let oldText := "OriginalAttributePlacementMarker"
  let newText := "AuthoredPlacementOverrideMarker"
  let fail (message : String) : IO Unit := throw <| IO.userError message
  let (original, originalState) ← traverseManualDocBlocksAndState manualImpls placementRetraversalDoc
    (model := modelBeforePlacementOverride)
  let chapter ← renderManualBlocksHtmlWithState original manualImpls originalState (logError := fail)
  let previews ← PreviewManifest.buildPreviewDataFiles none manualImpls fail
    (PreviewManifest.PreparedPreviewState.prepare originalState)
  unless (collectProseBodies chapter).any (hasSubstr · oldText) &&
      (← previewBodyHtml? previews key).any (hasSubstr · oldText) do
    throw <| IO.userError "Original attribute placement did not render its docstring"
  let updatedModel := modelAfterPlacementOverride
  let (updated, freshState) ← traverseManualBlocks original (updatedModel.withExtensions manualImpls) fail
  let chapter ← renderManualBlocksHtmlWithState updated manualImpls freshState (logError := fail)
  let previews ← PreviewManifest.buildPreviewDataFiles none manualImpls fail
    (PreviewManifest.PreparedPreviewState.prepare freshState)
  let isCurrent (html : String) := hasSubstr html newText && !hasSubstr html oldText
  let preview := (← previewBodyHtml? previews key)
  let prose := collectProseBodies chapter
  unless prose.any isCurrent && !prose.any (hasSubstr · oldText) && preview.any isCurrent do
    throw <| IO.userError "Re-traversal retained the previous model’s attribute docstring"
  let some id := (TraversalIndex.TraversalPreviews.entry? freshState key).bind (·.target)
    | throw <| IO.userError "Graft lost its selected placement ID"
  let some selected := (updatedModel.nodes.find? (·.label == label)).bind
      (updatedModel.resolveStatementBlocks? ∘ RenderNode.defaultStatement)
    | throw <| IO.userError "Fresh model lost the authored default statement"
  let digest := SHA256.text (toJson selected.blocks).compress
  let xref := PreviewManifest.buildPublicXrefJson freshState
  unless TraversalIndex.ResolvedPlacements.digest? freshState id == some digest &&
      !(xref.getObjVal? TraversalIndex.ResolvedPlacements.spec.name.toString).isOk do
    throw <| IO.userError "Placement digest is missing or leaked into public xrefs"

#eval show Lean.Elab.Term.TermElabM Unit from do
  let modelBeforePlacementOverride ← captureWithoutProse #[`placement_retraversal, `code_only_retraversal]
  let modelAfterPlacementOverride ← Informal.captureRenderModel none
  liftM (m := IO) do
  let label := `code_only_retraversal
  let key := PreviewCache.statementKey label
  let marker := "RemovedPlacementStatementMarker"
  let fail (message : String) : IO Unit := throw <| IO.userError message
  let codeOnly := modelBeforePlacementOverride
  unless (codeOnly.nodes.find? (·.label == label)).any fun node =>
      (codeOnly.resolveStatementBlocks? node.defaultStatement).isNone do
    throw <| IO.userError "Code-only fixture has a default statement selection"
  let render (blocks : Array (Doc.Block Genre.Manual)) (state : TraverseState) := do
    let html ← renderManualBlocksHtmlWithState blocks manualImpls state (logError := fail)
    let files ← PreviewManifest.buildPreviewDataFiles none manualImpls fail
      (PreviewManifest.PreparedPreviewState.prepare state)
    return (html.render, (← previewBodyHtml? files key))
  let (filled, state) ← traverseManualDocBlocksAndState manualImpls codeOnlyRetraversalDoc
    (model := modelAfterPlacementOverride)
  let (chapter, preview) ← render filled state
  unless hasSubstr chapter marker && preview.any (hasSubstr · marker) do
    throw <| IO.userError "Filled placement did not render the statement override"
  let (cleared, freshState) ← traverseManualBlocks filled (codeOnly.withExtensions manualImpls) fail
  let (chapter, preview) ← render cleared freshState
  unless (TraversalIndex.TraversalPreviews.entry? freshState key).any (·.blocks.isEmpty) &&
      !hasSubstr chapter marker && !preview.any (hasSubstr · marker) do
    throw <| IO.userError "Code-only re-traversal retained the removed statement"

end PlacementRetraversal

section RetainedPlacementIds
open Informal

@[blueprint "graft_id_outer" (docstring := false)]
theorem outerPlacementThm : True := trivial

/-- Statement of the nested placement. -/
@[blueprint "graft_id_inner"]
theorem innerPlacementThm : True := trivial

@[blueprint "graft_id_sibling" (docstring := false)]
theorem siblingPlacementThm : True := trivial

#docs (Genre.Manual) nestedPlacementSource "Reusable nested placement" :=
:::::::
:::theorem "graft_id_outer"
Statement of the enclosing placement.

{blueprint_node "graft_id_inner" +compact}
:::
:::::::

#docs (Genre.Manual) nestedPlacementDoc "Nested placement targets" :=
:::::::
{blueprint_node "graft_id_outer" +compact}

See {bpref "graft_id_outer"}[].

{blueprint_node "graft_id_sibling" +compact}
:::::::

#eval show Lean.Elab.Term.TermElabM Unit from do
  let initialPlacementModel ← captureWithoutProse #[`graft_id_outer]
  let model ← Informal.captureRenderModel none
  liftM (m := IO) do
  let fail (message : String) : IO Unit := throw <| IO.userError message
  let checkTargets (state : TraverseState) := do
    let xref := PreviewManifest.buildPublicXrefJson state
    let .ok contents := xref.getObjVal? TraversalIndex.Nodes.domainName.toString >>= (·.getObjVal? "contents")
      | throw <| IO.userError "Missing public targets for the nested placement"
    let target (label : Name) := do
      let key := PreviewCache.statementKey label
      let some id := (TraversalIndex.TraversalPreviews.entry? state key).bind (·.target)
        | throw <| IO.userError s!"Missing placement ID for {label}"
      let .ok #[entry] := (contents.getObjVal? label.toString).bind Json.getArr?
        | throw <| IO.userError s!"Missing public xref for {label}"
      unless (entry.getObjValAs? String "id").toOption == some s!"--informal-preview-{key}" do
        throw <| IO.userError s!"Wrong public anchor for {label}: {entry.compress}"
      return id
    let outer ← target `graft_id_outer
    let inner ← target `graft_id_inner
    unless outer != inner do
      throw <| IO.userError "Nested placement shares its parent's internal ID"
    return (outer, inner)
  let (original, initial) ← traverseManualDocBlocksAndState manualImpls nestedPlacementDoc
    (model := model) (logError := fail)
  let (outer, _) ← checkTargets initial
  let (_, freshState) ← traverseManualBlocks original (model.withExtensions manualImpls) fail
  let (retainedOuter, freshInner) ← checkTargets freshState
  unless retainedOuter == outer && !initial.ids.contains freshInner do
    throw <| IO.userError "Fresh allocation reused a retained block or inline ID"

  -- Direct traversal skips the PreviewRender reservation pass.
  let direct := model.install (TraverseState.initialize {})
  let logger : Logger IO := {
    log := fun _ message _ => fail message
    errors := pure #[]
    warnings := pure #[] }
  let (_, direct) ← (TraverseM.run manualImpls {} direct
    (original.mapM Verso.Genre.Manual.traverseBlock)).run logger
  let _ ← checkTargets direct

  -- Whole-document re-traversal with a growing placement body before a later sibling
  -- must preserve the sibling's retained ID and public xref anchor.
  let docPart := nestedPlacementDoc.toPart
  let some firstDoc ← (HtmlDocument.traverse .multi {} docPart).run
      (initialPlacementModel.withExtensions manualImpls) |>.run logger
    | throw <| IO.userError "Initial whole-document traversal failed"
  let some secondDoc ← (HtmlDocument.traverse .multi {} firstDoc.text).run
      (model.withExtensions manualImpls) |>.run logger
    | throw <| IO.userError "Re-traversal of grown whole document failed"
  let (wholeOuter, wholeInner) ← checkTargets secondDoc.state
  let wholeXref := PreviewManifest.buildPublicXrefJson secondDoc.state
  let .ok wholeContents :=
      wholeXref.getObjVal? TraversalIndex.Nodes.domainName.toString >>= (·.getObjVal? "contents")
    | throw <| IO.userError "Missing public targets on whole-document re-traversal"
  let sibKey := PreviewCache.statementKey `graft_id_sibling
  let some wholeSibling := (TraversalIndex.TraversalPreviews.entry? secondDoc.state sibKey).bind (·.target)
    | throw <| IO.userError "Missing sibling placement ID on whole-document re-traversal"
  let .ok #[sibEntry] := (wholeContents.getObjVal? "graft_id_sibling").bind Json.getArr?
    | throw <| IO.userError "Missing public xref for graft_id_sibling on whole-document re-traversal"
  unless (sibEntry.getObjValAs? String "id").toOption == some s!"--informal-preview-{sibKey}" do
    throw <| IO.userError s!"Wrong sibling public anchor on whole-document re-traversal: {sibEntry.compress}"
  unless wholeOuter != wholeSibling && wholeInner != wholeSibling do
    throw <| IO.userError "Growing placement body collided with later sibling's retained internal ID"
  pure ()

end RetainedPlacementIds

section GraftCycle
open Informal

@[blueprint "graft_self_cycle"]
theorem selfGraftThm : True := trivial

/-- RepeatedSiblingPlacementMarker. -/
@[blueprint "graft_sibling_control"]
theorem siblingGraftThm : True := trivial

#docs (Genre.Manual) selfGraftSource "Source with a recursive placement" :=
:::::::
:::theorem "graft_self_cycle"
SelfGraftStatementMarker.

> {blueprint_node "graft_self_cycle"}
:::
:::::::

#docs (Genre.Manual) graftCycleAndSiblings "Cycle and sibling placements" :=
:::::::
{blueprint_node "graft_self_cycle"}

{blueprint_node "graft_sibling_control"}

{blueprint_node "graft_sibling_control"}
:::::::

#eval withCapturedModel fun model => do
  let errors ← IO.mkRef (#[] : Array String)
  let (blocks, state) ← traverseManualDocBlocksAndState manualImpls graftCycleAndSiblings
    (model := model) (logError := fun message => errors.modify (·.push message))
  let expected := "Cyclic Blueprint placement for 'graft_self_cycle' (statement) along active expansion path"
  unless (← errors.get) == #[expected] do
    throw <| IO.userError s!"Expected one nested-cycle diagnostic, got {repr (← errors.get)}"
  let chapter ← renderManualBlocksHtmlWithState blocks manualImpls state
    (logError := fun message => throw <| IO.userError message)
  let bodies := collectProseBodies chapter
  let selfCount := (bodies.filter (hasSubstr · "SelfGraftStatementMarker")).size
  let siblingCount := (bodies.filter (hasSubstr · "RepeatedSiblingPlacementMarker")).size
  unless selfCount == 1 && siblingCount == 2 do
    throw <| IO.userError s!"Expected one cycle statement and two sibling statements, got {selfCount} and {siblingCount}"

end GraftCycle
