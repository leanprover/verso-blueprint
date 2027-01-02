/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprintTests.BlueprintImportedContributions.LiterateDoc
import VersoBlueprintTests.Blueprint.Support

open Lean Verso Informal
open Verso.Genre.Manual
open Verso.VersoBlueprintTests.Blueprint.Support

private def literateBlueprintText : Doc.Part Genre.Manual := (%doc VersoBlueprintTests.BlueprintImportedContributions.LiterateDoc)
#test_blueprint "imported-literate-attachments" literateBlueprintText

#eval withCapturedModel fun model => do
  let forward := literateBlueprintText
  for part in #[forward, { forward with subParts := forward.subParts.reverse }] do
    let doc : Doc.VersoDoc Genre.Manual := .mk (fun _ => part) "{}"
    let (html, state) ← renderManualDocHtmlStringAndState extension_impls% doc (model := model)
    let source : Source.Ref := {
      document := "literate-notes"
      spans := #[{ page := "1", text := some {
        path := "source/custom-client.tex", startLine := 1, endLine := 1 } }]
    }
    let state := TraversalIndex.SourceDocuments.saveData state source.document {
      id := source.document, title := "Literate notes", kind := .text
      textRoot := some "tests/test_blueprints/preview_runtime_showcase" }
    let key := PreviewCache.key `key_theorem .statement
    let some preview := TraversalIndex.TraversalPreviews.entry? state key
      | throw <| IO.userError "Missing statement occurrence"
    let state := TraversalIndex.TraversalPreviews.saveData state key (toJson { preview with sourceRef := some source })
    let blocks := TraversalIndex.InlineCode.blocks state `key_theorem
    unless blocks.size == 2 && blocks[0]!.blockId != blocks[1]!.blockId do
      throw <| IO.userError "Literate blocks did not retain distinct identities"
    let files ← PreviewManifest.buildPreviewDataFiles none extension_impls%
      (fun message => throw <| IO.userError message)
      (PreviewManifest.PreparedPreviewState.prepare state)
    let some statement := files.manifest.findEntry? "key_theorem--statement"
      | throw <| IO.userError "Missing statement preview"
    unless statement.leanCodePreviewKeys.size == 2 do
      throw <| IO.userError "Statement preview lost a literate block"
    let some code := statement.codeData
      | throw <| IO.userError "Missing literate declaration data"
    unless code.literateDeclarations.declarations.size == 2 do
      throw <| IO.userError "Declaration index lost a literate theorem"
    let renderContext ← Graft.RenderContext.ofFiles files
    for decl in #[`inlineAttached, `inlineSecond] do
      let some block := TraversalIndex.InlineCode.forDecl? state `key_theorem decl
        | throw <| IO.userError s!"Missing declaration {decl}"
      let key := TraversalIndex.LeanCodePreviews.lookupInlineKey block.blockId
      let some preview := files.manifest.findEntry? key
        | throw <| IO.userError s!"Missing preview {key}"
      let some cached ← renderContext.bodyHtml? preview
        | throw <| IO.userError s!"Missing code HTML {key}"
      unless statement.leanCodePreviewKeys.contains key && preview.sourceLocation.ok &&
          preview.title == "Lean code for key_theorem" && preview.sources == #[source] &&
          (TraversalIndex.InlineCode.href? state block.blockId).isSome &&
          hasSubstr html key && hasSubstr cached decl.toString do
        throw <| IO.userError s!"Literate code links, sources, or previews disagree for {decl}"
      if decl == `inlineSecond then
        unless block.foldCodeBlock && !block.foldProofs do
          throw <| IO.userError "Literate occurrence folding options were lost"


-- Text spans are checked against their document's files when the manifest is built:
-- the document needs a textRoot, the file must exist under it, and the lines must
-- lie within the file.
#eval withCapturedModel fun model => do
  let doc : Doc.VersoDoc Genre.Manual := .mk (fun _ => literateBlueprintText) "{}"
  let (_, state) ← renderManualDocHtmlStringAndState extension_impls% doc (model := model)
  let key := PreviewCache.key `key_theorem .statement
  let some preview := TraversalIndex.TraversalPreviews.entry? state key
    | throw <| IO.userError "Missing statement occurrence"
  let root := "tests/test_blueprints/preview_runtime_showcase"
  let cases : Array (String × Option String × String × Nat × Option String) := #[
    ("valid", some root, "source/custom-client.tex", 82, none),
    ("no root", none, "source/custom-client.tex", 1, some "declares no textRoot"),
    ("missing file", some root, "source/absent.tex", 1, some "does not exist under textRoot"),
    ("lines beyond the file", some root, "source/custom-client.tex", 100000, some "which has")]
  for (name, textRoot, path, endLine, expected) in cases do
    let source : Source.Ref := {
      document := "notes", spans := #[{ text := some { path, startLine := 1, endLine } }] }
    let state := TraversalIndex.SourceDocuments.saveData state source.document {
      id := source.document, kind := .text, textRoot }
    let state := TraversalIndex.TraversalPreviews.saveData state key (toJson { preview with sourceRef := some source })
    let errors ← IO.mkRef (#[] : Array String)
    discard <| PreviewManifest.buildPreviewDataFiles none extension_impls%
      (fun message => errors.modify (·.push message)) (PreviewManifest.PreparedPreviewState.prepare state)
    let errors ← errors.get
    let ok := match expected with
      | none => errors.isEmpty
      | some text => errors.size == 1 && hasSubstr errors[0]! text
    unless ok do
      throw <| IO.userError s!"{name}: unexpected text span errors {errors}"

-- Importing a statement does not number a document that renders only its code.
#eval withCapturedModel fun model => do
  let part := literateBlueprintText
  let text := { part with subParts := #[part.subParts[1]!, part.subParts[2]!] }
  let doc : Doc.VersoDoc Genre.Manual := .mk (fun _ => text) "{}"
  let (html, state) ← renderManualDocHtmlStringAndState extension_impls% doc
    (model := model)
  unless !TraversalIndex.Nodes.hasRenderedOccurrence state `key_theorem &&
      countSubstr html "Lean code for key_theorem" >= 2 &&
      !hasSubstr html "Lean code for Theorem" do
    throw <| IO.userError "Code-only chapters used an elaboration number as a document number"

-- Project declaration facts survive omitting their entire formalization chapter.
theorem omittedExternalComplete : True := trivial

#docs (Genre.Manual) omittedCodeStatements "Statements without code chapters" :=
:::::::
:::theorem "omitted:literate"
Statement with an omitted literate proof.
:::

:::theorem "omitted:mixed" (lean := "omittedExternalComplete")
Statement with complete external and incomplete literate associations.
:::
:::::::

#guard_msgs (drop warning) in
#docs (Genre.Manual) omittedCodeFormalization "Omitted formalization" :=
:::::::
```lean "omitted:literate"
theorem omittedLiterateSorry : True := by sorry
```

```lean "omitted:mixed"
theorem omittedMixedSorry : True := by sorry
```
:::::::

#eval withCapturedModel fun model => do
  let errors ← IO.mkRef (#[] : Array String)
  let (blocks, state) ← traverseManualDocBlocksAndState extension_impls% omittedCodeStatements
    (fun error => errors.modify (·.push error)) (model := model)
  let .ok restored := fromJson? (α := Verso.Genre.Manual.TraverseState) (toJson state)
    | throw <| IO.userError "Could not restore omitted-code rendering state"
  for state in #[state, restored] do
    let html ← renderManualBlocksHtmlWithState blocks extension_impls% state
    let files ← PreviewManifest.buildPreviewDataFiles none extension_impls%
      (fun error => errors.modify (·.push error)) (PreviewManifest.PreparedPreviewState.prepare state)
    for (label, declaration, expectedCount) in #[
        (`«omitted:literate», `omittedLiterateSorry, 1),
        (`«omitted:mixed», `omittedMixedSorry, 2)] do
      let some data := TraversalIndex.Nodes.capturedData? state label
        | throw <| IO.userError s!"Missing rendering facts for {label}"
      let heading := CodeSummary.renderParts data { source := data.codeData } (fun _ => none)
      let some graphNode := model.graph.nodes.find? (·.label == label)
        | throw <| IO.userError "Missing captured graph node"
      let some assessment := data.assessment
        | throw <| IO.userError "Captured node data has no realization assessment"
      let headingSnapshot := data.codeData.getD {}
      let snapshotCount := headingSnapshot.literateDeclarations.declarations.size +
        headingSnapshot.externalDecls.size
      let some headingMark := heading.statusMark
        | throw <| IO.userError "Associated declarations have no heading status"
      let manifestAssessment := (files.manifest.index.nodesByLabel.get? label).bind (·.assessment)
      unless snapshotCount == expectedCount && manifestAssessment == some assessment &&
          graphNode.statementStatus == .formalized do
        throw <| IO.userError s!"Display, manifest, and graph disagreed on the captured status for {label}"
      let frontierText := (Lean.toJson model.frontier).compress
      if declaration == `omittedLiterateSorry then
        unless assessment.hasNative && assessment.statementLocallyComplete &&
            assessment.proof.any (!·.isLocallyComplete) && !assessment.isComplete &&
            graphNode.proofStatus == .incomplete && graphNode.actionableStage == some "proof" &&
            headingMark.title.contains "Statement: complete" &&
            headingMark.title.contains "Proof: unfinished" &&
            frontierText.contains declaration.toString &&
            model.summary.incompleteDetails.any (·.decl == declaration) &&
            hasSubstr heading.codeEntry.render "bp_code_link_status_warning" &&
            hasSubstr html.render declaration.toString do
          throw <| IO.userError (s!"Captured native validation and summary disagree about omitted declaration {declaration}: " ++
            s!"assessment={repr assessment}; graph={repr graphNode.proofStatus}; heading={headingMark.title}; " ++
            s!"frontierMention={frontierText.contains declaration.toString}; " ++
            s!"summaryMention={model.summary.incompleteDetails.any (·.decl == declaration)}; " ++
            s!"headingWarning={hasSubstr heading.codeEntry.render "bp_code_link_status_warning"}; " ++
            s!"htmlHasDeclaration={hasSubstr html.render declaration.toString}")
      else
        unless assessment.hasNative && assessment.statementLocallyComplete &&
            assessment.proof.any (!·.isLocallyComplete) && !assessment.isComplete &&
            graphNode.proofStatus == .incomplete && graphNode.actionableStage == some "proof" &&
            headingMark.title.contains "Statement: complete" &&
            headingMark.title.contains "Proof: unfinished" &&
            frontierText.contains "omittedExternalComplete" && frontierText.contains declaration.toString &&
            model.summary.incompleteDetails.any (·.decl == declaration) &&
            hasSubstr heading.codeEntry.render "bp_code_link_status_warning" &&
            hasSubstr html.render declaration.toString do
          throw <| IO.userError "Captured incomplete code declaration was conflated with its complete external theorem"
      let some entry := files.manifest.findEntry? (PreviewCache.key label .statement)
        | throw <| IO.userError "Missing statement manifest entry"
      unless entry.codeData.any (·.literateDeclarations.declarations.any (·.name == declaration)) &&
          (TraversalIndex.InlineCode.blocks state label).isEmpty &&
          (Resolve.resolveInlineLeanDeclHref? state declaration).isNone &&
          entry.leanCodePreviewKeys.size == expectedCount - 1 do
        throw <| IO.userError "Omitted code lost semantic facts or acquired a document-local panel or preview"
      let context ← Graft.RenderContext.ofFiles files
      let some content ← context.renderedContent? { label := label.toString, key := entry.key } entry
        | throw <| IO.userError "Missing manifest-backed statement content"
      let panelSnapshotCount := content.codeData.literateDeclarations.declarations.size +
        content.codeData.externalDecls.size
      unless panelSnapshotCount == expectedCount - 1 &&
          !content.codeData.literateDeclarations.declarations.any (·.name == declaration) &&
          !content.codeData.externalDecls.any (·.requestName == declaration) do
        throw <| IO.userError "A manifest-backed code panel counted an omitted declaration"
      let shell := (PreviewManifest.BlockRender.renderWithRenderedContent {} entry content).render
      unless hasSubstr shell "bp_code_link_status_warning" &&
          (expectedCount == 1 || hasSubstr shell "bp_code_panel_status bp_code_link_status_proved") do
        throw <| IO.userError "Manifest-backed heading and visible panel lost their distinct status scopes"
  unless (← errors.get).isEmpty do
    throw <| IO.userError s!"Omitted-code rendering errors: {← errors.get}"
