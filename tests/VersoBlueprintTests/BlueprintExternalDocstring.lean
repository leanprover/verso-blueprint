/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprintTests.BlueprintExternalDocstring.Consumer
import VersoBlueprintTests.BlueprintExternalDocstring.ConflictOwner
import VersoBlueprintTests.Blueprint.Support
import VersoBlueprint.Realizations.Authoring
import VersoBlueprint.Realizations.Assessment
import VersoBlueprint.Lib.PreviewSource

open Lean Elab Command Term Verso Verso.Genre Informal Realizations
open Verso.VersoBlueprintTests.Blueprint.Support

namespace VersoBlueprintTests.BlueprintExternalDocstring

set_option verso.blueprint.project "externalDocstringQuery"

private def one : Name := Name.mkSimple "external.docstring.one"
private def two : Name := Name.mkSimple "external.docstring.two"
private def verso : Name := Name.mkSimple "external.docstring.verso"
private def versoWithProof : Name := Name.mkSimple "external.docstring.versoWithProof"
private def project : Name := `externalDocstringFixture
private def upstreamBody : String := "The **upstream statement marker** retains λ and 😀."
private def markdownMarker : String := "<strong>upstream statement marker</strong>"
private def versoMarker : String := "<strong>upstream Verso marker</strong>"
private def proofMarker : String := "<strong>consumer proof marker</strong>"
private def checkedMarker : String := "bp_code_panel_status bp_code_link_status_proved"
private def awaitingMarker : String := "bp_code_panel_status bp_code_link_status_awaiting"

private def unsupportedAdoptions : Array (Name × Name × String) := #[
  (Name.mkSimple "external.docstring.bareLocal", ``ExternalDocstringFixture.bareLocal,
    "<strong>bare local marker</strong>"),
  (Name.mkSimple "external.docstring.snippetBinder", ``ExternalDocstringFixture.snippetBinder,
    "<strong>snippet binder marker</strong>")]

private def adoptedReview (label : Name) : RequirementKey :=
  .named (.realization ((⟨label, project, `versodocstring, `statement⟩ : RealizationKey))) `adoptedReview

private def ensure (condition : Bool) (failure : String) : TermElabM Unit :=
  unless condition do throwError failure

private def obtain [Repr ε] (result : Except ε α) : TermElabM α :=
  match result with
  | .ok value => pure value
  | .error issues => throwError "Unexpected capture rejection: {repr issues}"

private def statementDocuments (snapshot : Assessment.Snapshot) (label : Name) (language : Name) :
    Array Document :=
  snapshot.registry.realizations.flatMap fun model =>
    if model.key.node == label && model.key.role == `statement && model.context == ⟨none, project⟩ then
      (model.documents.filterMap snapshot.registry.document?).filter (·.format == language)
    else #[]

private def hasStatement (snapshot : Assessment.Snapshot) (label : Name)
    (language : Name := `docstring) (body : String := upstreamBody) : Bool :=
  (statementDocuments snapshot label language).any (·.text.trimAscii.toString == body)

private def hasNoMarkdown (snapshot : Assessment.Snapshot) (label : Name) : Bool :=
  (statementDocuments snapshot label `docstring).all (·.text.trimAscii.isEmpty)

private def hasNativeProof (snapshot : Assessment.Snapshot) (label : Name) (declaration : Name) : Bool :=
  (snapshot.nativeRealizationsFor label).any fun model =>
    model.context == ⟨some `lean, project⟩ && model.key.role == `proof &&
      model.declarations.any (·.object.native == declaration.toString) &&
      (snapshot.registry.resultFor (.realization model.key)).complete

private def adoptionOccurrences (blocks : Array (Verso.Doc.Block Manual)) :
    Array (Manual.Block × Array (Verso.Doc.Block Manual)) :=
  let visit := Verso.Doc.Block.rewriteOtherM (genre1 := Manual) (genre2 := Manual)
    (m := StateM (Array (Manual.Block × Array (Verso.Doc.Block Manual))))
    (fun go container children => .other container <$> children.mapM go)
    (fun _ go container children => do
      if (fromJson? (α := BlockOccurrence) container.data).toOption.any (·.role == .adoptedStatement) then
        modify (·.push (container, children))
      return .other container (← children.mapM go))
  ((visit (.concat blocks)).run #[]).2

private def ensureAdoptedBody (state : Environment.State) (snapshot : Assessment.Snapshot)
    (nodes : Array RenderNode) (label : Name) (available : Bool) : TermElabM Unit := do
  let some source := (state.inventory.get? label).bind (·.adoptedStatement?)
    | throwError "Missing adoption for {label}"
  let some node := nodes.find? (·.label == label) | throwError "Missing rendered node for {label}"
  let key := source.selectedDocumentKey
  let store := snapshot.renderDocstringBlocks
  let traversal := TraversalIndex.DocstringBlocks.install (Manual.TraverseState.initialize {}) store
  let resolved := node.adoptedStatement.bind fun adopted =>
    TraversalIndex.DocstringBlocks.lookup? traversal adopted.key
  let data := node.toBlockData
  let shown := if available then source.adoption.map (·.canonical) else none
  ensure (node.adoptedStatement.map (·.key) == (if available then some (Capture.docstringBlockKey key) else none) &&
    node.adoptedStatement.map (·.decl) == shown &&
    data.shownAdoptedDocstring? == (if data.role == .adoptedStatement then shown else none) &&
    (snapshot.verifiedDocstringBlocks? key).isSome == available &&
    (resolved.map (·.blocks.size)).getD 0 == (if available then 1 else 0))
    s!"Unexpected adopted body visibility for {label}"

private def ensurePreviewSelection (label : Name) (capture : Except (Array Realizations.Diagnostic) Assessment.Snapshot)
    (expected : Option (PreviewCache.Facet × String)) : TermElabM Unit := do
  let env ← getEnv
  let (selection?, model) ← match capture with
    | .ok snapshot => pure (PreviewSource.capturedSelection? env label snapshot, ← RenderModel.ofSnapshot none snapshot)
    | .error _ => pure (PreviewSource.environmentSelection? env label, ← unassessedRenderModel)
  let html := (← renderManualSelectionHtml extension_impls% selection? model).render
  let key := expected.map fun (facet, _) => PreviewCache.key label facet
  ensure (selection?.map (·.key) == key)
    s!"Unexpected preview selection for {label}: expected {key}, got {selection?.map (·.key)}"
  if let some (_, marker) := expected then
    ensure (hasSubstr html marker) s!"Preview for {label} did not render {marker}: {html}"
  else
    ensure html.isEmpty s!"Preview for {label} rendered without a selected body: {html}"
  for marker in #[markdownMarker, versoMarker, proofMarker] do
    unless expected.any (fun (_, wanted) => wanted == marker) do
      ensure (!hasSubstr html marker) s!"Preview for {label} rendered a different body: {html}"
  ensure (!hasSubstr html "A different source marker") s!"Preview for {label} rendered another declaration: {html}"

private def ensureNestedPreviewRender (capture : Except (Array Realizations.Diagnostic) Assessment.Snapshot)
    (adopted checked : Bool) : TermElabM Unit := do
  -- Render the original statement and proof occurrences inside a selected
  -- preview, so each must resolve its own presentation facts in traversal.
  let blocks := #[Verso.Doc.Block.blockquote ExternalDocstringFixture.chapter.toPart.content]
  let selection := PreviewSource.Selection.ofBlocks one .statement blocks
  let model ← match capture with
    | .ok snapshot => RenderModel.ofSnapshot none snapshot
    | .error _ => unassessedRenderModel
  let rendered ← renderManualSelectionHtml extension_impls% (some selection) model
  -- Native declaration panels can independently display compiled docstrings.
  -- Check the adopted statement and authored proof in their prose bodies.
  let collectProse := rendered.visitM (m := StateM (Array String)) (tag := fun _ attrs contents => do
    if attrs.any (fun (name, value) => name == "class" && (value.splitOn " ").contains "bp_content") then
      modify (·.push contents.render)
    pure none)
  let prose := (collectProse.run #[]).2
  let containsProse (marker : String) := prose.any (fun body => hasSubstr body marker)
  ensure (containsProse markdownMarker == adopted && containsProse versoMarker == adopted &&
    containsProse proofMarker)
    s!"Nested preview did not preserve the captured statement and authored proof visibility (adopted={adopted})"
  let html := rendered.render
  ensure (hasSubstr html checkedMarker == checked && hasSubstr html awaitingMarker == !checked)
    s!"Nested preview did not preserve the captured external declaration status (checked={checked})"

run_cmd liftCoreM <| Authoring.configureProject project

run_cmd liftTermElabM do
  liftM (m := TermElabM) (α := Unit) <| Authoring.stage `adoptedReviewRequirements {
    requirements := unsupportedAdoptions.map fun (label, _, _) =>
      { key := adoptedReview label, expected := .review `correspondence `MockReviewer } }
  let env ← getEnv
  let state := Environment.informalExt.getState env
  let raw := Capture.Raw.ofState state
  let plan := Capture.plan raw
  let capture (plan : Capture.Plan) (readFile : System.FilePath → IO String := IO.FS.readFile) := do
    let observations ← obtain (← Capture.observe plan readFile)
    obtain (Assessment.evaluate plan observations)
  let valid ← obtain (← Assessment.run)
  let validNodes := Informal.RenderNode.capture state (some valid)
  for (label, marker) in #[(one, markdownMarker), (two, markdownMarker),
      (verso, versoMarker), (versoWithProof, versoMarker)] do
    ensurePreviewSelection label (.ok valid) (some (.statement, marker))
  ensurePreviewSelection one (.error #[]) (some (.proof, proofMarker))
  ensurePreviewSelection verso (.error #[]) none
  ensureNestedPreviewRender (.ok valid) (adopted := true) (checked := true)
  ensureNestedPreviewRender (.error #[]) (adopted := false) (checked := false)
  -- Check the imported chapter, not a local directive term: only the occurrence
  -- is serialized in the chapter, and its body is filled from capture.
  let importedAdoptions := adoptionOccurrences ExternalDocstringFixture.chapter.toPart.content
  ensure (importedAdoptions.size == 11 && importedAdoptions.all (·.2.isEmpty))
    "Imported adoption occurrences persisted copied docstring blocks"
  let canonical := ``ExternalDocstringFixture.selected
  let ownerModule := `VersoBlueprintTests.BlueprintExternalDocstring.Owner
  let consumerModule := `VersoBlueprintTests.BlueprintExternalDocstring.Consumer
  let some ownerIdx := env.getModuleIdxFor? canonical | throwError "Missing imported native owner"
  let some ownerPackage := env.getModulePackageByIdx? ownerIdx | throwError "Missing loaded package identity"
  for label in #[one, two] do
    let some node := state.inventory.get? label | throwError "Missing re-exported consumer node"
    let #[source] := node.sources.filter (·.adoption.isSome) | throwError "Missing exact adoption record"
    let .attachedDocstring adoption := source.payload | throwError "Missing reference-only adoption"
    ensure (adoption.canonical == canonical && adoption.moduleName == ownerModule &&
      adoption.package == some ownerPackage && adoption.consumerModule == consumerModule &&
      source.context == ⟨none, project⟩ && source.format == `docstring && source.document.path == SourceData.modulePath consumerModule)
      "Re-export lost the independent producer, source owner, package, or project"
    ensure (hasStatement valid label && hasNativeProof valid label canonical)
      "Two labels must be able to adopt the same exact comment independently of native proof coverage"
  ensure (hasNativeProof valid one ``ExternalDocstringFixture.alternative)
    "Adopting one docstring removed another attached native declaration"
  ensure ((statementDocuments valid verso `versodocstring).any (fun doc =>
      doc.text.contains "upstream Verso marker" && doc.text.contains (Vir.nameKey ``Lean.Doc.Data.Const)) &&
    hasNativeProof valid verso ``ExternalDocstringFixture.versoSelected)
    "A direct Verso docstring must keep its format, compiled payload and native proof"
  ensure (valid.registry.realizations.any fun model =>
    model.key.node == one && model.context == ⟨none, project⟩ && model.key.role == `proof &&
      !model.documents.isEmpty)
    "The consumer proof did not retain its independently addressable realization"
  let reviews ← unsupportedAdoptions.mapM fun (label, declaration, marker) => do
    ensureAdoptedBody state valid validNodes label true
    ensurePreviewSelection label (.ok valid) (some (.statement, marker))
    let #[document] := statementDocuments valid label `versodocstring
      | throwError "Expected one canonical document selection for {label}"
    ensure (document.text.isEmpty && valid.docstringBlocks.contains document.key &&
      (valid.assessmentFor label).isComplete && hasNativeProof valid label declaration &&
      valid.sourceDiagnostics.nodes.any (fun (owner, issue) =>
        owner == label && issue.code == "unsupported-docstring-extension"))
      s!"Expected verified adopted prose without canonical review content for {label}"
    let requirement := adoptedReview label
    let some binding := valid.registry.bindingFor requirement
      | throwError "Missing review binding for {label}"
    return ({
      id := Name.str label "mockApproval", requirement, binding
      observation := {
        criterion := `correspondence
        reviewer := `MockReviewer
        outcome := .passed
        explanation := "Mock approval for the current fixture binding" } } : Validation.ReviewJudgment)
  liftM (m := TermElabM) (α := Unit) <| Authoring.stage `adoptedReviewApprovals {
    reviews
    reviewSelections := reviews.map fun review => { requirement := review.requirement, judgment := some review.id } }
  let reviewed ← obtain (← Assessment.run)
  for review in reviews do
    let result := reviewed.registry.localResult review.requirement
    ensure ((reviewed.registry.selectedReview review.requirement).toOption == some (some review.id))
      "Expected the explicit mock approval to be selected"
    ensure (reviewed.registry.bindingFor review.requirement == some review.binding &&
      !result.complete && result.diagnostics.any (·.code == "content-unavailable"))
      "A passing review must still require available canonical content"

  for (suffix, name, format, code) in #[
      ("undocumented", ``ExternalDocstringFixture.undocumented, `markdown, "unsupported-docstring"),
      ("empty", ``ExternalDocstringFixture.emptyComment, `markdown, "missing-docstring"),
      ("inherited", ``ExternalDocstringFixture.inherited, `markdown, "unsupported-docstring"),
      ("inheritedWithOwnComment", ``ExternalDocstringFixture.inheritedWithOwnComment, `markdown, "inherited-docstring"),
      ("ambiguous", ``ExternalDocstringFixture.ambiguous, `verso, "ambiguous-docstring")] do
    let label := Name.mkSimple ("external.docstring." ++ suffix)
    let scopedIssues := valid.sourceDiagnostics.nodes.filter (·.1 == label)
    let #[document] := statementDocuments valid label (docstringFormat format) | throwError "Missing docstring slot for {label}"
    ensure (document.text.isEmpty && !valid.docstringBlocks.contains document.key &&
      hasNativeProof valid label name && scopedIssues.countP (·.2.code == code) == 1)
      s!"Unavailable own docstring for {label} must retain native completion and issue {code}; got {repr scopedIssues}"
    ensureAdoptedBody state valid validNodes label false
    ensurePreviewSelection label (.ok valid) none
  ensure (!(valid.sourceDiagnostics.nodes.any (fun (label, _) => label == one || label == two)))
    "A valid sibling selection acquired the missing declaration's source diagnostic"

  let compiled ← capture plan (fun _ => throw (IO.userError "Unexpected source read"))
  ensure (compiled.registry.documents == valid.registry.documents && compiled.sourceDiagnostics == valid.sourceDiagnostics &&
    compiled.docstringBlocks.size == valid.docstringBlocks.size &&
    compiled.docstringBlocks.toArray.all (fun (key, _) => valid.docstringBlocks.contains key))
    "Adoption must use the loaded artifacts independently of the source reader"
  ensureNestedPreviewRender (.ok compiled) (adopted := true) (checked := true)

  -- Isolate one registration before replanning. The sibling shares the same
  -- declaration but must not authorize a forged owner.
  let some original := state.inventory.get? one | throwError "Missing protected adoption"
  for alter in #[(fun adoption : SourceData.AdoptedDocstring => { adoption with moduleName := `WrongModule }),
      fun adoption : SourceData.AdoptedDocstring => { adoption with package := some "WrongPackage" }] do
    let forged := { original with sources := original.sources.map fun source =>
      match source.payload with
      | .attachedDocstring adoption =>
        let altered := alter adoption
        { source with payload := .attachedDocstring altered }
      | _ => source }
    let wrongState := { state with inventory := state.inventory.insert one forged }
    let wrong ← capture (Capture.plan (Capture.Raw.ofState wrongState))
    let wrongNodes := Informal.RenderNode.capture wrongState (some wrong)
    ensureAdoptedBody wrongState wrong wrongNodes one false
    ensureAdoptedBody wrongState wrong wrongNodes two true
    ensure (hasNoMarkdown wrong one && hasNativeProof wrong one canonical && hasStatement wrong two &&
      wrong.sourceDiagnostics.nodes.any (fun (label, _) => label == one) &&
      !(wrong.sourceDiagnostics.nodes.any (fun (label, _) => label == two)))
      "Matching comment bytes or a valid sibling bypassed exact package/module ownership"
    ensurePreviewSelection one (.ok wrong) (some (.proof, proofMarker))
    ensurePreviewSelection two (.ok wrong) (some (.statement, markdownMarker))

private def impls : Manual.ExtensionImpls := extension_impls%

/-- info: true -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM Bool from do
  let model ← Informal.captureRenderModel none
  let html ← renderManualDocHtmlString impls ExternalDocstringFixture.chapter (model := model)
  let files ← buildManualPreviewDataFiles impls ExternalDocstringFixture.chapter (model := model)
  let preview (label : Name) := previewBodyHtml? files (PreviewCache.statementKey label)
  let selectedPreview (html : String) := hasSubstr html markdownMarker &&
    !hasSubstr html "A different source marker for the other attached declaration"
  pure <| hasSubstr html markdownMarker && hasSubstr html proofMarker && hasSubstr html versoMarker &&
    hasSubstr html checkedMarker && !hasSubstr html awaitingMarker &&
    (← preview one).any selectedPreview && (← preview two).any selectedPreview &&
    (← preview verso).any (fun html => hasSubstr html versoMarker)

-- `leanDocstring` coexists cleanly alongside an authored Verso statement body on the
-- same directive (`verso` wins display; `docstring` is tracked independently).
#docs (Manual) coexistingAdoptionBody "Coexisting adopted docstring and Verso body" :=
:::::::
:::theorem "external.docstring.coexisting" (lean := "ExternalDocstringFixture.selected") (leanDocstring := "ExternalDocstringFixture.selected")
An independently authored statement.
:::
:::::::

run_cmd liftTermElabM do
  let label := Name.mkSimple "external.docstring.coexisting"
  let env ← getEnv
  let state := Environment.informalExt.getState env
  let some node := state.inventory.get? label | throwError "Missing coexisting node"
  ensure (node.defaultAdoptedStatement?.isNone &&
      (node.proseView project `verso `statement).any (·.hasBody) &&
      node.adoptedStatement?.isSome)
    "Coexisting directive must retain both verso and docstring realizations with verso owning default display"
  let raw := Capture.Raw.ofState state
  let plan := Capture.plan { raw with nodes := raw.nodes.filter (·.1 == label), authored := #[] }
  let observations ← obtain (← Capture.observe plan)
  let valid ← obtain (Assessment.evaluate plan observations)
  let versoKey := (⟨label, project, `verso, `statement⟩ : Realizations.RealizationKey)
  let docKey := (⟨label, project, `docstring, `statement⟩ : Realizations.RealizationKey)
  ensure ((valid.registry.realization? versoKey).isSome && (valid.registry.realization? docKey).isSome &&
      hasStatement valid label `verso "An independently authored statement." &&
      hasStatement valid label `docstring upstreamBody)
    "Capture must retain independent verso and docstring statement realizations"
  -- Before capture, the coexisting adoption is unverified: an authored Verso
  -- occurrence stays visible while an adoption-only occurrence stays hidden.
  let renderNode := RenderNode.ofNode label node
  let html ← renderManualDocHtmlString impls coexistingAdoptionBody (model := { nodes := #[renderNode] })
  ensure (renderNode.adoptedStatement.isNone && hasSubstr html "An independently authored statement.")
    "Authored Verso statement must stay visible while an unverified adoption stays hidden"

/-- error: 'leanDocstring' must select the canonical name of one present declaration in 'lean' -/
#guard_msgs in
#docs (Manual) nonmember "Unattached selected declaration" :=
:::::::
:::theorem "external.docstring.nonmember" (lean := "ExternalDocstringFixture.alternative") (leanDocstring := "ExternalDocstringFixture.selected")
:::
:::::::

-- A later authored Verso statement cleanly coexists alongside an imported adopted docstring.
#docs (Manual) explicitAfterAdoption "Coexisting Verso body after imported adoption" :=
:::::::
:::theorem "external.docstring.one"
A later explicit consumer body.
:::
:::::::

-- An adoption and a local docstring can share the format at distinct origins.
run_cmd liftCoreM do
  modifyEnv fun env => Environment.informalExt.modifyState env fun s => { s with authoringProject? := none }

set_option verso.blueprint.project "externalDocstringAdoptionOrigin" in
#docs (Manual) adoptionAfterAttribute "Attached docstring at a different origin" :=
:::::::
:::theorem "external.docstring.attribute" (lean := "ExternalDocstringFixture.selected") (leanDocstring := "ExternalDocstringFixture.selected")
:::
:::::::

run_cmd liftCoreM <| Authoring.configureProject project

-- Two directives occupying distinct destinations (`verso/statement` and `docstring/statement`)
-- succeed in either order, while duplicate authored bodies and competing docstrings still fail.
#docs (Manual) directiveOrderAdoptFirst "Adoption before manual body" :=
:::::::
:::theorem "external.docstring.order.adoptFirst" (lean := "ExternalDocstringFixture.selected") (leanDocstring := "ExternalDocstringFixture.selected")
:::

:::theorem "external.docstring.order.adoptFirst"
Manual statement after adoption.
:::
:::::::

#docs (Manual) directiveOrderManualFirst "Manual body before adoption" :=
:::::::
:::theorem "external.docstring.order.manualFirst"
Manual statement before adoption.
:::

:::theorem "external.docstring.order.manualFirst" (lean := "ExternalDocstringFixture.selected") (leanDocstring := "ExternalDocstringFixture.selected")
:::
:::::::

/-- error: Label «external.docstring.order.manualFirst» already defined -/
#guard_msgs in
#docs (Manual) directiveOrderDupManual "Duplicate manual statement after order test" :=
:::::::
:::theorem "external.docstring.order.manualFirst"
Second manual statement.
:::
:::::::

/--
error: Label «external.docstring.order.manualFirst»: duplicate-source: realization '«external.docstring.order.manualFirst»/externalDocstringFixture/docstring' already has a statement source
-/
#guard_msgs (error) in
#docs (Manual) directiveOrderDupAdoption "Competing adoption after order test" :=
:::::::
:::theorem "external.docstring.order.manualFirst" (lean := "ExternalDocstringFixture.alternative") (leanDocstring := "ExternalDocstringFixture.alternative")
:::
:::::::

run_cmd liftTermElabM do
  let state := Environment.informalExt.getState (← getEnv)
  for labelStr in #["external.docstring.order.adoptFirst", "external.docstring.order.manualFirst"] do
    let label := Name.mkSimple labelStr
    let some node := state.inventory.get? label | throwError "Missing directive-order node {labelStr}"
    ensure (node.defaultAdoptedStatement?.isNone &&
        node.hasAuthoredStatementBody &&
        node.adoptedStatement?.isSome)
      s!"Directive-order node {labelStr} must retain both verso and docstring statement realizations"

-- Adding an authored Verso statement for a label with a rejected imported adoption
-- must never publish the rejected docstring from the earlier adoption-only occurrence.
#docs (Manual) manualOverrideForRejectedAdoption "Manual override for rejected adoption" :=
:::::::
:::theorem "external.docstring.inheritedWithOwnComment"
Manual override for inherited docstring.
:::
:::::::

/-- info: true -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM Bool from do
  let modelAfterOverride ← Informal.captureRenderModel none
  let label := Name.mkSimple "external.docstring.inheritedWithOwnComment"
  let rejectedText := "An own body that is overridden by inheritance."
  let manualText := "Manual override for inherited docstring."
  -- 1. Rendering the original chapter alone (containing only the rejected adoption occurrence)
  --    must keep the rejected comment absent from both chapter prose and statement preview cache.
  let earlierHtml ← renderManualDocHtmlString impls ExternalDocstringFixture.chapter (model := modelAfterOverride)
  let earlierFiles ← buildManualPreviewDataFiles impls ExternalDocstringFixture.chapter (model := modelAfterOverride)
  let earlierPreview := (← previewBodyHtml? earlierFiles (PreviewCache.statementKey label))
  -- 2. Rendering both chapters together must keep the rejected comment absent while showing
  --    the authored manual statement in chapter prose and statement preview cache.
  let combinedPart : Verso.Doc.Part Manual := {
    ExternalDocstringFixture.chapter.toPart with
    content := ExternalDocstringFixture.chapter.toPart.content ++ manualOverrideForRejectedAdoption.toPart.content
  }
  let combined : Verso.Doc.VersoDoc Manual := .mk (fun _ => combinedPart) "{}"
  let combinedHtml ← renderManualDocHtmlString impls combined (model := modelAfterOverride)
  let combinedFiles ← buildManualPreviewDataFiles impls combined (model := modelAfterOverride)
  let combinedPreview := (← previewBodyHtml? combinedFiles (PreviewCache.statementKey label))
  pure <|
    !hasSubstr earlierHtml rejectedText &&
    !(earlierPreview.any (fun html => hasSubstr html rejectedText)) &&
    !hasSubstr combinedHtml rejectedText &&
    hasSubstr combinedHtml manualText &&
    !(combinedPreview.any (fun html => hasSubstr html rejectedText)) &&
    (combinedPreview.any (fun html => hasSubstr html manualText))

-- Exhaustive display-precedence & OccurrenceRole truth-table test:
-- covers all combinations of (hasAttrDocstring, adoptedState, hasAuthoredVerso)
-- across defaultAdoptedStatement? and capture-verified statement selection,
-- OccurrenceRole.merge, RenderNode.ofBlockData, and PublicXrefData.
run_cmd liftTermElabM do
  let label := Name.mkSimple "precedence.truthTable"
  let authoredBlock : Verso.Doc.Block Manual := .para #[.text "AUTHORED_BODY"]
  let attrBlock : Verso.Doc.Block Manual := .para #[.text "ATTR_DOC_BODY"]
  let adoptedBlock : Verso.Doc.Block Manual := .para #[.text "ADOPTED_DOC_BODY"]
  let docKey : Realizations.DocumentKey :=
    ⟨Context.prose project, SourceData.modulePath `TruthTableMod⟩
  let authoredSrc : SourceData.SourceSelection := {
    destination := ⟨⟨label, project, `verso⟩, some `statement⟩
    document := docKey
    source := .unavailable "truth table"
    payload := .prose { sourceText := some "AUTHORED_BODY", blocks := #[authoredBlock] } }
  let attrSrc : SourceData.SourceSelection := {
    destination := ⟨⟨label, `VersoBlueprint, `docstring⟩, some `statement⟩
    document := docKey
    source := .unavailable "truth table"
    payload := .ownDocstring { moduleName := `TruthTableMod, canonical := `TruthTableDecl } }
  let adoptedSrc : SourceData.SourceSelection := {
    destination := ⟨⟨label, `VersoBlueprint, `docstring⟩, some `statement⟩
    document := docKey
    source := .unavailable "truth table"
    payload := .attachedDocstring {
      consumerModule := `TruthTableMod, canonical := `TruthTableDecl
      moduleName := `TruthTableMod, package := none } }
  let allRoles : Array OccurrenceRole :=
    #[.authoredStatement, .adoptedStatement, .defaultPlacement, .proof]
  -- 1. OccurrenceRole.merge algebraic properties (commutative, idempotent, associative),
  --    explicit mixed-pair precedence (adopted/proof, defaultPlacement/proof, adopted/defaultPlacement),
  --    RenderNode.ofBlockData precision, and exact allow-listed PublicXrefData key set.
  ensure (OccurrenceRole.adoptedStatement.merge .proof == .adoptedStatement &&
      OccurrenceRole.defaultPlacement.merge .proof == .defaultPlacement &&
      OccurrenceRole.adoptedStatement.merge .defaultPlacement == .adoptedStatement)
    "OccurrenceRole.merge mixed-pair precedence regressed"
  let expectedPublicKeys : Array String := #[
    "assessment", "count", "effort", "facet", "globalCount", "issueUrl", "kind", "label",
    "owner", "ownerDisplayName", "ownerImageUrl", "ownerUrl", "parent", "partPrefix",
    "prUrl", "priority", "tags"
  ]
  for r1 in allRoles do
    ensure (r1.merge r1 == r1) s!"OccurrenceRole.merge not idempotent for {repr r1}"
    let synthetic : BlockData := { label, role := r1, count := 0 }
    let back := RenderNode.ofBlockData synthetic
    ensure (back.hasAuthoredStatement == (r1 == .authoredStatement))
      s!"RenderNode.ofBlockData misclassified hasAuthoredStatement for {repr r1}"
    let pubJson := toJson synthetic.toPublicXrefData
    let .ok obj := pubJson.getObj? | throwError "PublicXrefData must serialize as a JSON object"
    let actualKeys := (obj.toArray.map (·.1)).qsort (· < ·)
    ensure (actualKeys == expectedPublicKeys &&
        (pubJson.getObjValAs? String "facet").toOption == some (if r1.isProof then "proof" else "statement"))
      s!"PublicXrefData key set drifted from explicit allow-list: got {repr actualKeys}"
    for r2 in allRoles do
      ensure (r1.merge r2 == r2.merge r1) s!"OccurrenceRole.merge not commutative for {repr r1}, {repr r2}"
      for r3 in allRoles do
        ensure ((r1.merge r2).merge r3 == r1.merge (r2.merge r3))
          s!"OccurrenceRole.merge not associative for {repr r1}, {repr r2}, {repr r3}"
  -- 2. All cells of (docstringKind ∈ {none, attrUnverified, adoptedUnverified, adoptedVerified, attrVerified}) ×
  --    (hasAuthored ∈ {false, true}) × (hasAttributeAssociations ∈ {false, true}).
  for docKind in #[0, 1, 2, 3, 4] do
    for hasAuthored in #[false, true] do
      for hasAttrAssoc in #[false, true] do
        let mut sources : Array SourceData.SourceSelection := #[]
        if hasAuthored then sources := sources.push authoredSrc
        if docKind == 1 || docKind == 4 then sources := sources.push attrSrc
        if docKind == 2 || docKind == 3 then sources := sources.push adoptedSrc
        let attrAssoc : SourceData.NativeAssociation := {
          realization := ⟨label, project, `lean⟩
          context := ⟨some `lean, project⟩
          placement := `statement
          reference := { Data.ExternalRef.ofName `TruthTableDecl with origin := .blueprintAttr } }
        let node : Data.NodeInventory := {
          sources
          nativeAssociations := if hasAttrAssoc then #[attrAssoc] else #[]
        }
        let verified := docKind == 3 || docKind == 4
        let selectedKey := (if docKind == 3 then adoptedSrc else attrSrc).selectedDocumentKey
        let renderNode := RenderNode.ofNode label node (verifiedDocstring := fun key =>
          verified && key == selectedKey)
        let store := Capture.RenderDocstrings.ofSelections #[(Capture.docstringBlockKey selectedKey,
          .ofBlocks #[if docKind == 3 then adoptedBlock else attrBlock])]
        let model : RenderModel := { docstringBlocks := store }
        let expectDefaultAdopted := !hasAuthored && (docKind == 2 || docKind == 3)
        ensure (node.defaultAdoptedStatement?.isSome == expectDefaultAdopted)
          s!"defaultAdoptedStatement? mismatch for docKind={docKind}, hasAuthored={hasAuthored}"
        let expectedBlocks? : Option (Array (Verso.Doc.Block Manual)) :=
          if !hasAttrAssoc then none
          else if hasAuthored then some #[authoredBlock]
          else if docKind == 3 then some #[adoptedBlock]
          else if docKind == 4 then some #[attrBlock]
          else none
        let selected := (model.resolveStatementBlocks? renderNode.defaultStatement).map (·.blocks)
        ensure (toJson selected == toJson expectedBlocks?)
          s!"Default statement mismatch for docKind={docKind}, hasAuthored={hasAuthored}, hasAttrAssoc={hasAttrAssoc}"
        ensure (renderNode.adoptedStatement.map (·.key) ==
            (if docKind == 3 then some (Capture.docstringBlockKey selectedKey) else none))
          s!"Adoption verification mismatch for docKind={docKind}, hasAuthored={hasAuthored}, hasAttrAssoc={hasAttrAssoc}"

@[blueprint "mixedNativeControl" (docstring := false)]
private def mixedNamedImplementation : Nat := 7

-- Named adoptions can be registered before their concept, including on proof roles.
run_cmd liftTermElabM do
  let original ← getEnv
  try
    let state := Environment.informalExt.getState original
    let some source := (state.inventory.get? one).bind (·.adoptedStatement?)
      | throwError "Missing the imported adoption fixture"
    let some adoption := source.adoption | throwError "Missing compiled adoption"
    let package := some "VersoBlueprint"
    let notes := `VersoBlueprint.notes
    let named (node role : Name) : SourceData.SourceSelection := {
      source with
      destination := ⟨⟨node, notes, `docstring⟩, some role⟩
      payload := .namedDocstring { adoption with package } }
    let proofLabel := `namedForwardProof
    let proof := named proofLabel `proof
    let some _ ← Environment.contribute proofLabel { sources := #[proof] }
      | throwError "A named proof docstring should register before its concept"
    let .error standalone ← Assessment.run
      | throwError "A standalone named docstring created a public concept"
    ensure (standalone.any (·.code == DiagnosticCode.namedDocstringMissingConcept))
      s!"Wrong standalone named-docstring rejection: {repr standalone}"
    let scopedUse : AuthoredUse := {
      source := proof.destination.keyFor `proof, target := .bare one .complete }
    for extension in #[({} : SourceData.Registration), { uses := #[scopedUse] }] do
      let some _ ← Environment.contribute proofLabel extension
        | throwError "An extension must be allowed to wait for concept evidence"
      let extState := Environment.informalExt.getState (← getEnv)
      ensure (!extension.introduces && !(Capture.Raw.ofState extState).registered.contains proofLabel)
        "An empty or realization-scoped registration established a concept"
      let .error issues ← Assessment.run
        | throwError "A named docstring and a metadata-free extension created a concept"
      ensure (issues.any (·.code == DiagnosticCode.namedDocstringMissingConcept))
        s!"Wrong metadata-free extension rejection: {repr issues}"
    let attached := { proof with payload := .attachedDocstring { adoption with package } }
    ensure (attached.selectedDocumentKey != proof.selectedDocumentKey)
      "Attached and named docstrings must have distinct document keys"
    let some _ ← Environment.contribute proofLabel { introduces := true, kind := some .theorem }
      | throwError "Independent concept registration did not compose with the named proof docstring"
    let completed ← obtain (← Assessment.run)
    ensure ((completed.registry.realization? (proof.destination.keyFor `proof)).any
        (fun model => model.key.origin == notes && completed.hiddenUseSources.contains model.key) &&
      (completed.verifiedDocstringBlocks? proof.selectedDocumentKey).isSome)
      s!"The forward proof docstring was not verified: {repr completed.diagnostics}"

    let bundledLabel := `namedBundledProof
    let bundledProof := named bundledLabel `proof
    let some _ ← Environment.contribute bundledLabel { introduces := true, kind := some .theorem, sources := #[bundledProof] }
      | throwError "An explicit concept and named proof docstring should register together"
    let bundled ← obtain (← Assessment.run)
    ensure ((bundled.registry.nodes.any (·.label == bundledLabel)) &&
      (bundled.verifiedDocstringBlocks? bundledProof.selectedDocumentKey).isSome)
      "Capture lost concept evidence bundled with the named proof docstring"

    let importedLabel := `namedImportedConcept
    let extension : SourceData.Registration := { sources := #[named importedLabel `proof] }
    let emptyState : Environment.State := {}
    let (conceptState, _) ← obtain (emptyState.addNode importedLabel `Concept { introduces := true, kind := some .theorem } [])
    let (notesState, _) ← obtain (emptyState.addNode importedLabel `Notes extension [])
    let conceptEntries := conceptState.exportEntries `Concept
    let notesEntries := notesState.exportEntries `Notes
    for entries in #[conceptEntries ++ notesEntries, notesEntries ++ conceptEntries] do
      let imported := (entries.foldl Environment.State.collectImportedEntry emptyState).reassembleImported
      let some node := imported.inventory.get? importedLabel | throwError "Imported concept was lost"
      ensure (node.ownerModule == `Concept && node.modules.contains `Notes && node.sources.size == 1 &&
        (Capture.Raw.ofState imported).registered.contains importedLabel)
        "The explicit concept must own its imported label in both import orders"

    let badProject := { source with destination.realization.origin := `OtherPackage }
    let state := Environment.informalExt.getState (← getEnv)
    let raw := Capture.Raw.ofState state
    let plan := Capture.plan { raw with nodes := raw.nodes.map fun (name, node) =>
      if name == one then (name, { node with sources := #[badProject] }) else (name, node) }
    let obs ← obtain (← Capture.observe plan)
    let badSnap ← obtain (Assessment.evaluate plan obs)
    ensure (badSnap.sourceDiagnostics.nodes.any (fun (label, issue) =>
        label == one && issue.code == DiagnosticCode.docstringSourceProjectMismatch) &&
      (badSnap.verifiedDocstringBlocks? badProject.selectedDocumentKey).isNone)
      s!"Wrong source-project capture diagnostic missing: {repr badSnap.sourceDiagnostics.nodes}"

    let root := `namedUseRoot
    let target := `namedUseTarget
    let rootSource := named root `statement
    let use : AuthoredUse := {
      source := rootSource.destination.keyFor `statement, target := .bare target }
    for label in #[root, target] do
      let some _ ← Environment.contribute label { introduces := true, kind := some .theorem }
        | throwError "Could not register the independent concept {label}"
    let some rootInventory ← Environment.contribute root { sources := #[rootSource], uses := #[use] }
      | throwError "Could not register the named statement and its dependency"
    let snapshot ← obtain (← Assessment.run)
    let graph := (Graph.buildModel snapshot #[root]).finish "named-uses" {}
    let rendered := RenderNode.ofNode root rootInventory (assessment := some (snapshot.assessmentFor root))
    ensure (snapshot.uses.any (fun edge => edge.source == root && edge.reference.label == target &&
        edge.use.source == use.source) && (snapshot.defaultGraphUses root `statement).isEmpty &&
      graph.nodes.size == 1 && graph.edges.isEmpty &&
      (rootInventory.usesOn `statement).isEmpty && rendered.statementUses.isEmpty &&
      (rootInventory.defaultProseView `statement).isNone)
      "A named-docstring use escaped into the default graph, panel, or prose placeholder"
    let mixedRoles := `namedStatementAuthoredProof
    let namedStatement := named mixedRoles `statement
    let authoredProof := { namedStatement with
      destination.role := some `proof
      destination.realization.format := `verso
      payload := .prose { blocks := #[.para #[.text "A proof."]], sourceText := some "A proof." } }
    let namedUse := { use with source := namedStatement.destination.keyFor `statement }
    let some mixedInventory ← Environment.contribute mixedRoles {
      introduces := true, kind := some .theorem, sources := #[namedStatement, authoredProof], uses := #[namedUse] }
      | throwError "Could not register the mixed prose roles"
    let mixedSnapshot ← obtain (← Assessment.run)
    let mixedGraph := (Graph.buildModel mixedSnapshot #[mixedRoles]).finish "mixed-prose-roles" {}
    ensure ((RenderNode.ofNode mixedRoles mixedInventory).statementUses.isEmpty &&
      (mixedSnapshot.defaultGraphUses mixedRoles `statement).isEmpty &&
      mixedGraph.edges.isEmpty &&
      mixedSnapshot.uses.any (fun edge => edge.source == mixedRoles && edge.use.source == namedUse.source))
      "An authored proof must not expose a statement use owned only by a named docstring"
    let some native := state.inventory.get? (Name.mkSimple "mixedNativeControl") >>=
        fun inventory => inventory.nativeAssociations[0]?
      | throwError "Missing the compiled native implementation control"
    for (mixed, format, role, axis, visible) in #[
        (`mixedImplementationUse, `lean, `implementation, `proof, true),
        (`mixedNamedStatementUse, `docstring, `statement, `statement, false)] do
      let source := named mixed `statement
      let freshAssociation : SourceData.NativeAssociation := {
        realization := { source.destination.realization with format := `lean }
        context := ⟨some `lean, source.context.project⟩
        placement := `statement
        reference := native.reference }
      let fact : Contributions.Record := {
        id := { moduleName := ← getMainModule, producer := `mixedOwnerFixture, subject := mixed, site := 0, slot := 0 }
        label := mixed, priority := none, source := none
        nativeAssociations := #[freshAssociation] }
      let use : AuthoredUse := {
        source := ⟨mixed, notes, format, role⟩
        target := .bare target (if axis == `proof then .complete else .statement) }
      let some inventory ← Environment.contributeRecord fact { sources := #[source], uses := #[use] }
        | throwError "Could not register mixed native and named-docstring owners"
      let preCaptureRendered := RenderNode.ofNode mixed inventory (assessment := none)
      let snapshot ← obtain (← Assessment.run)
      let graph := (Graph.buildModel snapshot #[mixed]).finish "mixed-owners" {}
      let state := Environment.informalExt.getState (← getEnv)
      let some rendered := (Informal.RenderNode.capture state (some snapshot)).find? (·.label == mixed)
        | throwError "Missing mixed-owner panel"
      ensure ((snapshot.nativeRealizationsFor mixed).any (·.key.role == `implementation) &&
        snapshot.uses.any (fun edge => edge.source == mixed && edge.reference.label == target && edge.use.source == use.source) &&
        snapshot.frontier.uses.any (fun edge => edge.source == use.source &&
          edge.authoredSelector.node == target && edge.ordinaryNative == visible) &&
        (snapshot.defaultGraphUses mixed axis).any (·.label == target) == visible &&
        (graph.nodes.size == 2) == visible && (graph.edges.size == 1) == visible &&
        (inventory.usesOn axis).any (·.label == target) == visible &&
        (if axis == `statement then preCaptureRendered.statementUses else preCaptureRendered.proofUses).any (·.label == target) == visible &&
        (if axis == `statement then rendered.statementUses else rendered.proofUses).any (·.label == target) == visible &&
        (inventory.defaultProseView axis).isNone)
        s!"Incorrect named-docstring visibility for owner {repr use.source}"
  finally
    setEnv original

-- The attribute supplies a default placement without contributing a second docstring.
@[blueprint "external.docstring.adoptionRetraversal"]
theorem adoptionRetraversalAnchor : True := trivial

#docs (Manual) adoptionAfterPlaceholder "Adoption after an empty statement" :=
:::::::
:::theorem "external.docstring.adoptionRetraversal"
:::

:::theorem "external.docstring.adoptionRetraversal" (lean := "ExternalDocstringFixture.selected") (leanDocstring := "ExternalDocstringFixture.selected")
:::
:::::::

#docs (Manual) adoptedPlacementDoc "Reusable adopted placement" :=
:::::::
{blueprint_node "external.docstring.adoptionRetraversal"}
:::::::

run_cmd liftTermElabM do
  let label := Name.mkSimple "external.docstring.adoptionRetraversal"
  let key := PreviewCache.statementKey label
  let sources := Environment.informalExt.getState (← getEnv)
  let captured ← obtain (← Assessment.run)
  let some adoption := (sources.inventory.get? label).bind (·.defaultAdoptedStatement?)
    | throwError "Missing the adopted source selection for the re-traversal fixture"
  let forSnapshot (snapshot : Assessment.Snapshot) : RenderModel :=
    { nodes := Informal.RenderNode.capture sources (some snapshot)
      docstringBlocks := snapshot.renderDocstringBlocks }
  let verifiedModel := forSnapshot captured
  ensure ((verifiedModel.nodes.find? (·.label == label)).any (·.adoptedStatement.isSome))
    "Initial model did not verify the adopted statement"
  let unverifiedModel := forSnapshot <| captured.withDocstringBlocks <|
    captured.docstringBlocks.erase adoption.selectedDocumentKey
  ensure ((unverifiedModel.nodes.find? (·.label == label)).any fun node =>
    node.adoptedStatement.isNone &&
      (unverifiedModel.resolveStatementBlocks? node.defaultStatement).isNone)
    "Unverified model did not select an empty statement"
  let check : IO Unit := do
    let fail (message : String) : IO Unit := throw <| IO.userError message
    let (_, state) ← traverseManualDocBlocksAndState impls adoptionAfterPlaceholder (model := verifiedModel)
    let .ok (some resolved) := RenderingResolution.facetByKey? state key
      | throw <| IO.userError "Missing the adopted preview after its placeholder"
    unless (TraversalIndex.Nodes.occurrence? state label).any (·.role == .authoredStatement) &&
        resolved.preview.hasRenderedBody && !resolved.preview.isAuthoredStatement &&
        resolved.preview.occurrenceRole == some .adoptedStatement && resolved.preview.bodySource.isNone &&
        resolved.data.role == .adoptedStatement && !(RenderNode.ofBlockData resolved.data).hasAuthoredStatement do
      throw <| IO.userError "Adopted preview incorrectly claimed authored prose"

    let render (blocks : Array (Verso.Doc.Block Manual)) (state : Manual.TraverseState) := do
      let html ← renderManualBlocksHtmlWithState blocks impls state (logError := fail)
      let files ← PreviewManifest.buildPreviewDataFiles none impls fail
        (PreviewManifest.PreparedPreviewState.prepare state)
      return (collectProseBodies html, (← previewBodyHtml? files key))
    let (original, state) ← traverseManualDocBlocksAndState impls adoptedPlacementDoc (model := verifiedModel)
    let (chapter, preview) ← render original state
    unless chapter.any (hasSubstr · markdownMarker) && preview.any (hasSubstr · markdownMarker) do
      throw <| IO.userError "Verified adoption was absent from the initial placement or preview"
    let (updated, freshState) ← traverseManualBlocks original (unverifiedModel.withExtensions impls) fail
    let (chapter, preview) ← render updated freshState
    unless (TraversalIndex.TraversalPreviews.entry? freshState key).any (·.blocks.isEmpty) &&
        !chapter.any (hasSubstr · markdownMarker) && !preview.any (hasSubstr · markdownMarker) do
      throw <| IO.userError "Fresh traversal retained unverified adopted prose"
    -- Exercise the directive itself as well as a default placement. Each fresh
    -- state must replace the retained child blocks and register one occurrence.
    let adoptionOnly := (adoptionOccurrences adoptionAfterPlaceholder.toPart.content).map fun (container, blocks) =>
      Verso.Doc.Block.other container blocks
    unless adoptionOnly.size == 1 do fail "Expected one adoption-only directive"
    let (filled, filledState) ← traverseManualBlocks adoptionOnly (verifiedModel.withExtensions impls) fail
    let (blank, blankState) ← traverseManualBlocks filled (unverifiedModel.withExtensions impls) fail
    let (refilled, refilledState) ← traverseManualBlocks blank (verifiedModel.withExtensions impls) fail
    let knownTarget := TraversalIndex.Nodes.target? filledState label
    for (blocks, state, expected) in #[(filled, filledState, true), (blank, blankState, false),
        (refilled, refilledState, true)] do
      let (chapter, preview) ← render blocks state
      let entries := TraversalIndex.TraversalPreviews.entry? state key
      unless knownTarget.isSome && TraversalIndex.Nodes.target? state label == knownTarget &&
          entries.any (fun entry => entry.hasRenderedBody == expected) &&
          chapter.any (hasSubstr · markdownMarker) == expected &&
          preview.any (hasSubstr · markdownMarker) == expected &&
          (TraversalIndex.Nodes.object? state label).any (·.ids.toArray.size == 1) do
        fail "Adoption-only re-traversal lost or duplicated its selected body or target"
  liftM check

-- Canonical directives must succeed regardless of whether an alternative prose body
-- was registered before or after the directive on both statement and proof axes.
run_cmd liftTermElabM do
  let label := Name.mkSimple "external.docstring.altBeforeDirective"
  let altStmt ← Environment.sourceAt label `alternative (some `statement) none `verso
    (.prose { sourceText := some "Alternative statement body", blocks := #[.para #[.text "Alternative statement body"]] })
    Syntax.missing
  let altProof ← Environment.sourceAt label `alternative (some `proof) none `verso
    (.prose { sourceText := some "Alternative proof body", blocks := #[.para #[.text "Alternative proof body"]] })
    Syntax.missing
  let some _ ← Environment.contribute label { sources := #[altStmt, altProof] }
    | throwError "Could not pre-register alternative statement and proof"

#docs (Manual) directiveAfterAlternative "Canonical directives after an alternative" :=
:::::::
:::theorem "external.docstring.altBeforeDirective"
Canonical statement body.
:::

:::proof "external.docstring.altBeforeDirective"
Canonical proof body.
:::

:::theorem "external.docstring.directiveBeforeAlt"
Canonical statement body first.
:::

:::proof "external.docstring.directiveBeforeAlt"
Canonical proof body first.
:::
:::::::

run_cmd liftTermElabM do
  let labelFirst := Name.mkSimple "external.docstring.directiveBeforeAlt"
  let altStmt ← Environment.sourceAt labelFirst `alternative (some `statement) none `verso
    (.prose { sourceText := some "Alternative statement after", blocks := #[.para #[.text "Alternative statement after"]] })
    Syntax.missing
  let altProof ← Environment.sourceAt labelFirst `alternative (some `proof) none `verso
    (.prose { sourceText := some "Alternative proof after", blocks := #[.para #[.text "Alternative proof after"]] })
    Syntax.missing
  let some _ ← Environment.contribute labelFirst { sources := #[altStmt, altProof] }
    | throwError "Could not register alternative statement and proof after directives"
  let snapshot ← obtain (← Assessment.run)
  let state := Environment.informalExt.getState (← getEnv)
  for (label, expectedStmt, expectedProof) in #[
      (Name.mkSimple "external.docstring.altBeforeDirective", "Canonical statement body.", "Canonical proof body."),
      (labelFirst, "Canonical statement body first.", "Canonical proof body first.")] do
    let some node := state.inventory.get? label
      | throwError "Missing directive/alternative order node {label}"
    ensure ((node.authoredProseView `statement).bind (·.sourceText) == some expectedStmt &&
      (node.authoredProseView `proof).bind (·.sourceText) == some expectedProof &&
      (node.proseView `alternative `verso `statement).any (·.hasBody) &&
      (node.proseView `alternative `verso `proof).any (·.hasBody) &&
      (snapshot.registry.realization? ⟨label, project, `verso, `statement⟩).isSome &&
      (snapshot.registry.realization? ⟨label, `alternative, `verso, `statement⟩).isSome &&
      (snapshot.registry.realization? ⟨label, project, `verso, `proof⟩).isSome &&
      (snapshot.registry.realization? ⟨label, `alternative, `verso, `proof⟩).isSome)
      s!"Directive/alternative registration order broke default selection or retention for {label}"

/-- The canonical owned docstring. -/
@[blueprint "external.docstring.ownDefault"]
private theorem ownDefaultDocstring : True := trivial

/-- An alternative owned docstring. -/
@[blueprint "external.docstring.ownAlternative"]
private theorem ownAlternateDocstring : True := trivial

run_cmd liftTermElabM do
  let fixture := Environment.informalExt.getState (← getEnv)
  let ownLabel := Name.mkSimple "external.docstring.ownDefault"
  let alternateLabel := Name.mkSimple "external.docstring.ownAlternative"
  let some attached := (fixture.inventory.get? one).bind (·.adoptedStatement?)
    | throwError "Missing the canonical attached docstring"
  let some adoption := attached.adoption | throwError "Missing the attached declaration"
  let some own := (fixture.inventory.get? ownLabel).bind (·.ownDocstringStatement?)
    | throwError "Missing the canonical owned docstring"
  let some ownAlternative := (fixture.inventory.get? alternateLabel).bind (·.ownDocstringStatement?)
    | throwError "Missing the alternative owned docstring"
  let setBase (source : SourceData.SourceSelection) (label base : Name) : SourceData.SourceSelection :=
    { source with destination.realization.node := label, destination.realization.origin := base }
  let attachedAlternative := { (setBase attached one `alternate) with
    payload := .attachedDocstring { adoption with canonical := ``ExternalDocstringFixture.alternative } }
  let attached := { (setBase attached one attached.context.project) with
    payload := .attachedDocstring { adoption with package := none } }
  let ownAlternative := setBase ownAlternative ownLabel `alternate
  let owners := fixture.factRecords.filter (fun fact => fact.label == ownLabel || fact.label == alternateLabel)
  let owners := owners.map fun fact => { fact with
    label := ownLabel
    nativeAssociations := fact.nativeAssociations.map fun association =>
      { association with realization.node := ownLabel } }
  let importedFacts := (fixture.factRecords.filter (·.label == one)).map fun fact => {
    fact with
    nativeAssociations := fact.nativeAssociations.map fun association =>
      if association.reference.canonical == ``ExternalDocstringFixture.alternative then
        { association with
          realization.origin := `alternate
          context := Context.forSystem `lean `alternate }
      else association }
  let moduleName ← getMainModule
  for (label, first, second, owner, facts) in #[
      (one, attached, attachedAlternative, adoption.consumerModule, importedFacts),
      (ownLabel, own, ownAlternative, moduleName, owners)] do
    for canonical in (if first.ownDocstring.isSome then #[true, false] else #[true]) do
      let first := if canonical then first else setBase first label `other
      for sources in #[#[first, second], #[second, first]] do
        let compose (sources : Array SourceData.SourceSelection) : TermElabM Environment.State := do
          let mut state : Environment.State := {}
          for source in sources do
            let (next, _) ← obtain (state.addNode label owner { sources := #[source] } facts)
            state := next
          return state
        let state ← compose sources
        let some node := state.inventory.get? label | throwError "Missing the composed docstring fixture"
        let choose (node : Data.NodeInventory) :=
          if first.ownDocstring.isSome then node.ownDocstringStatement? else node.adoptedStatement?
        let plan := Capture.plan (Capture.Raw.ofState state)
        if canonical then
          let snapshot ← obtain (Assessment.evaluate plan (← obtain (← Capture.observe plan)))
          ensure ((choose node).any (·.selectedDocumentKey == first.selectedDocumentKey) &&
            sources.all (fun source => (snapshot.verifiedDocstringBlocks? source.selectedDocumentKey).isSome))
            "The canonical docstring must win in either registration order, with both bodies retained"
        else
          let issues := NodeAssembly.defaultProseIssues label node
          let snapshot ← obtain (Assessment.evaluate plan (← obtain (← Capture.observe plan)))
          let reported := snapshot.sourceDiagnostics.nodes.filterMap fun (owner, issue) =>
            if owner == label && issue.code == DiagnosticCode.ambiguousDefaultProse then some issue else none
          ensure ((choose node).isNone && reported == issues && issues.size == 1 &&
            sources.all (fun source => (snapshot.registry.realization? (source.destination.keyFor `statement)).isSome))
            "Competing defaults must diagnose presentation ambiguity and admit each exact edition in either order"
          let body : Data.InformalBody := {
            blocks := #[.para #[.text "Authored override."]]
            sourceText := some "Authored override." }
          let shadow := { (setBase first label first.context.project) with
            destination.realization.format := `verso, payload := .prose body }
          if first.ownDocstring.isSome then
            let shadowed ← compose (sources.push shadow)
            let shadowedPlan := Capture.plan (Capture.Raw.ofState shadowed)
            discard <| obtain (Assessment.evaluate shadowedPlan (← obtain (← Capture.observe shadowedPlan)))

end VersoBlueprintTests.BlueprintExternalDocstring
