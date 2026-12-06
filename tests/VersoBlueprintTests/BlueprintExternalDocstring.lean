/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprintTests.BlueprintExternalDocstring.Consumer
import VersoBlueprintTests.BlueprintExternalDocstring.ConflictOwner
import VersoBlueprintTests.Blueprint.Support
import VersoBlueprint.Realizations.Authoring
import VersoBlueprint.Realizations.Capture
import VersoBlueprint.Widget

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
  ⟨.realization ((⟨label, `docstring⟩ : RealizationKey).forRole `statement), `adoptedReview⟩

private def ensure (condition : Bool) (failure : String) : TermElabM Unit :=
  unless condition do throwError failure

private def obtain [Repr ε] (result : Except ε α) : TermElabM α :=
  match result with
  | .ok value => pure value
  | .error issues => throwError "Unexpected capture rejection: {repr issues}"

private def statementDocuments (snapshot : Capture.Snapshot) (label : Name) (language : Name) :
    Array Document :=
  snapshot.registry.realizations.flatMap fun model =>
    if model.key.node == label && model.role == `statement && model.context == ⟨language, project⟩ then
      model.documents.filterMap snapshot.registry.document?
    else #[]

private def hasStatement (snapshot : Capture.Snapshot) (label : Name)
    (language : Name := `markdown) (body : String := upstreamBody) : Bool :=
  (statementDocuments snapshot label language).any (·.text.trimAscii.toString == body)

private def hasNoMarkdown (snapshot : Capture.Snapshot) (label : Name) : Bool :=
  (statementDocuments snapshot label `markdown).all (·.text.trimAscii.isEmpty)

private def hasNativeProof (snapshot : Capture.Snapshot) (label : Name) (declaration : Name) : Bool :=
  (snapshot.nativeRealizationsFor label).any fun model =>
    model.context == ⟨`lean, project⟩ && model.role == `proof &&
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

private def ensureAdoptedBody (state : Environment.State) (snapshot : Capture.Snapshot)
    (nodes : Array RenderNode) (label : Name) (available : Bool) : TermElabM Unit := do
  let some source := (state.inventory.get? label).bind (·.adoptedStatement?)
    | throwError "Missing adoption for {label}"
  let some node := nodes.find? (·.label == label) | throwError "Missing rendered node for {label}"
  let model : RenderModel := { nodes, docstringBlocks := snapshot.renderDocstringBlocks }
  let resolved := model.resolveStatementBlocks? node.adoptedStatement
  let data := node.toBlockData
  ensure (data.adoptedStatementAvailable == some available &&
    resolved.isSome == available &&
    (snapshot.verifiedDocstringBlocks? source.selectedDocumentKey).isSome == available &&
    (data.visibleBody ((resolved.map (·.blocks)).getD #[])).size == (if available then 1 else 0) &&
    (data.visibleBody #[()]).size == (if available then 1 else 0))
    s!"Unexpected adopted body visibility for {label}"

private def ensureWidgetPreview (label : Name) (capture : Except (Array Realizations.Diagnostic) Capture.Snapshot)
    (expected : Option (PreviewCache.Facet × String)) : TermElabM Unit := do
  let widget ← buildFromCapture label capture
  let html := (← widget.renderPreviewHtml).render
  let key := expected.map fun (facet, _) => PreviewCache.key label facet
  ensure (widget.previewSelection?.map (·.key) == key)
    s!"Unexpected widget preview selection for {label}: expected {key}, got {widget.previewSelection?.map (·.key)}"
  if let some (_, marker) := expected then
    ensure (hasSubstr html marker) s!"Widget preview for {label} did not render {marker}: {html}"
  else
    ensure html.isEmpty s!"Widget preview for {label} rendered without a selected body: {html}"
  for marker in #[markdownMarker, versoMarker, proofMarker] do
    unless expected.any (fun (_, wanted) => wanted == marker) do
      ensure (!hasSubstr html marker) s!"Widget preview for {label} rendered a different body: {html}"
  ensure (!hasSubstr html "A different source marker") s!"Widget preview for {label} rendered another declaration: {html}"

private def ensureNestedWidgetPreview (capture : Except (Array Realizations.Diagnostic) Capture.Snapshot)
    (adopted checked : Bool) : TermElabM Unit := do
  let widget ← buildFromCapture one capture
  -- Render the original statement and proof occurrences inside a selected
  -- preview, so each must resolve its own presentation facts in traversal.
  let blocks := #[Verso.Doc.Block.blockquote ExternalDocstringFixture.chapter.toPart.content]
  let nested := { widget with previewSelection? := some (.ofBlocks one .statement blocks) }
  let rendered ← nested.renderPreviewHtml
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
    s!"Nested widget did not preserve the captured statement and authored proof visibility (adopted={adopted})"
  let html := rendered.render
  ensure (hasSubstr html checkedMarker == checked && hasSubstr html awaitingMarker == !checked)
    s!"Nested widget did not preserve the captured external declaration status (checked={checked})"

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
    obtain (Capture.evaluate plan observations)
  let valid ← obtain (← Capture.capture)
  let validNodes := TraversalIndex.Nodes.capture state (some valid)
  for (label, marker) in #[(one, markdownMarker), (two, markdownMarker),
      (verso, versoMarker), (versoWithProof, versoMarker)] do
    ensureWidgetPreview label (.ok valid) (some (.statement, marker))
  ensureWidgetPreview one (.error #[]) (some (.proof, proofMarker))
  ensureWidgetPreview verso (.error #[]) none
  ensureNestedWidgetPreview (.ok valid) (adopted := true) (checked := true)
  ensureNestedWidgetPreview (.error #[]) (adopted := false) (checked := false)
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
    let .adoptedDocstring adoption := source.payload | throwError "Missing reference-only adoption"
    ensure (adoption.canonical == canonical && adoption.moduleName == ownerModule &&
      adoption.package == some ownerPackage && adoption.consumerModule == consumerModule &&
      source.context == ⟨`markdown, project⟩ && source.document.path == SourceData.modulePath consumerModule)
      "Re-export lost the independent producer, source owner, package, or project"
    ensure (hasStatement valid label && hasNativeProof valid label canonical)
      "Two labels must be able to adopt the same exact comment independently of native proof coverage"
  ensure (hasNativeProof valid one ``ExternalDocstringFixture.alternative)
    "Adopting one docstring removed another attached native declaration"
  ensure ((statementDocuments valid verso `verso).any (fun doc =>
      doc.text.contains "upstream Verso marker" && doc.text.contains (Vir.nameKey ``Lean.Doc.Data.Const)) &&
    hasNativeProof valid verso ``ExternalDocstringFixture.versoSelected)
    "A direct Verso docstring must keep its format, compiled payload and native proof"
  ensure (valid.registry.realizations.any fun model =>
    model.key.node == one && model.context == ⟨`verso, project⟩ && model.role == `proof &&
      !model.documents.isEmpty)
    "The consumer proof did not retain its independently addressable realization"
  let reviews ← unsupportedAdoptions.mapM fun (label, declaration, marker) => do
    ensureAdoptedBody state valid validNodes label true
    ensureWidgetPreview label (.ok valid) (some (.statement, marker))
    let #[document] := statementDocuments valid label `verso
      | throwError "Expected one canonical document selection for {label}"
    ensure (document.text.isEmpty && valid.verifiedDocstrings.contains document.key &&
      (valid.assessmentFor label).requiredComplete && hasNativeProof valid label declaration &&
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
  let reviewed ← obtain (← Capture.capture)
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
    let #[document] := statementDocuments valid label format | throwError "Missing docstring slot for {label}"
    ensure (document.text.isEmpty && !valid.verifiedDocstrings.contains document.key &&
      hasNativeProof valid label name && scopedIssues.countP (·.2.code == code) == 1)
      s!"Unavailable own docstring for {label} must retain native completion and issue {code}; got {repr scopedIssues}"
    ensureAdoptedBody state valid validNodes label false
    ensureWidgetPreview label (.ok valid) none
  ensure (!(valid.sourceDiagnostics.nodes.any (fun (label, _) => label == one || label == two)))
    "A valid sibling selection acquired the missing declaration's source diagnostic"

  let compiled ← capture plan (fun _ => throw (IO.userError "Unexpected source read"))
  ensure (compiled.registry.documents == valid.registry.documents && compiled.sourceDiagnostics == valid.sourceDiagnostics &&
    compiled.verifiedDocstrings == valid.verifiedDocstrings)
    "Adoption must use the loaded artifacts independently of the source reader"
  ensureNestedWidgetPreview (.ok compiled) (adopted := true) (checked := true)

  -- Isolate one registration before replanning. The sibling shares the same
  -- declaration but must not authorize a forged owner.
  let some original := state.inventory.get? one | throwError "Missing protected adoption"
  for alter in #[(fun adoption : SourceData.AdoptedDocstring => { adoption with moduleName := `WrongModule }),
      fun adoption : SourceData.AdoptedDocstring => { adoption with package := some "WrongPackage" }] do
    let forged := { original with sources := original.sources.map fun source =>
      match source.payload with
      | .adoptedDocstring adoption => { source with payload := .adoptedDocstring (alter adoption) }
      | _ => source }
    let wrongState := { state with inventory := state.inventory.insert one forged }
    let wrong ← capture (Capture.plan (Capture.Raw.ofState wrongState))
    let wrongNodes := TraversalIndex.Nodes.capture wrongState (some wrong)
    ensureAdoptedBody wrongState wrong wrongNodes one false
    ensureAdoptedBody wrongState wrong wrongNodes two true
    ensure (hasNoMarkdown wrong one && hasNativeProof wrong one canonical && hasStatement wrong two &&
      wrong.sourceDiagnostics.nodes.any (fun (label, _) => label == one) &&
      !(wrong.sourceDiagnostics.nodes.any (fun (label, _) => label == two)))
      "Matching comment bytes or a valid sibling bypassed exact package/module ownership"
    ensureWidgetPreview one (.ok wrong) (some (.proof, proofMarker))
    ensureWidgetPreview two (.ok wrong) (some (.statement, markdownMarker))

#show_graph "external.docstring.one"
#show_graph "external.docstring.verso"

private def impls : Manual.ExtensionImpls := extension_impls%
private def model : RenderModel := blueprint_render_model%

/-- info: true -/
#guard_msgs in
#eval show IO Bool from do
  let html ← renderManualDocHtmlString impls ExternalDocstringFixture.chapter (model := model)
  let files ← buildManualPreviewDataFiles impls ExternalDocstringFixture.chapter (model := model)
  let preview (label : Name) := files.htmlCache.findHtml? (PreviewCache.statementKey label)
  let selectedPreview (html : String) := hasSubstr html markdownMarker &&
    !hasSubstr html "A different source marker for the other attached declaration"
  pure <| hasSubstr html markdownMarker && hasSubstr html proofMarker && hasSubstr html versoMarker &&
    hasSubstr html checkedMarker && !hasSubstr html awaitingMarker &&
    (preview one).any selectedPreview && (preview two).any selectedPreview &&
    (preview verso).any (fun html => hasSubstr html versoMarker)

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
      (node.proseView `verso `statement).any (·.hasBody) &&
      node.adoptedStatement?.isSome)
    "Coexisting directive must retain both verso and docstring realizations with verso owning default display"
  let raw := Capture.Raw.ofState state
  let plan := Capture.plan { raw with nodes := raw.nodes.filter (·.1 == label), authored := #[] }
  let observations ← obtain (← Capture.observe plan)
  let valid ← obtain (Capture.evaluate plan observations)
  let versoKey := Realizations.RealizationKey.forRole ⟨label, `verso⟩ `statement
  let docKey := Realizations.RealizationKey.forRole ⟨label, `docstring⟩ `statement
  ensure ((valid.registry.realization? versoKey).isSome && (valid.registry.realization? docKey).isSome &&
      hasStatement valid label `verso "An independently authored statement." &&
      hasStatement valid label `markdown upstreamBody)
    "Capture must retain independent verso and docstring statement realizations"
  -- Before capture, the coexisting adoption is unverified: an authored Verso
  -- occurrence stays visible while an adoption-only occurrence stays hidden.
  let renderNode := RenderNode.ofNode label node
  let authoredData := renderNode.resolve { label, count := 0, role := .authoredStatement }
  let adoptedData := renderNode.resolve { label, count := 0, role := .adoptedStatement }
  ensure (renderNode.adoptedStatementAvailable == some false &&
      (authoredData.visibleBody #[()]).size == 1 &&
      (adoptedData.visibleBody #[()]).isEmpty)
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

-- A second docstring adoption on a label that already has a `docstring` statement fails cleanly.
/--
error: Label «external.docstring.attribute»: duplicate-source: realization 'docstring' already has a statement source
-/
#guard_msgs (error) in
#docs (Manual) adoptionAfterAttribute "Competing attribute docstring" :=
:::::::
:::theorem "external.docstring.attribute" (lean := "ExternalDocstringFixture.selected") (leanDocstring := "ExternalDocstringFixture.selected")
:::
:::::::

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
error: Label «external.docstring.order.manualFirst»: duplicate-source: realization 'docstring' already has a statement source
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

private def modelAfterOverride : RenderModel := blueprint_render_model%

/-- info: true -/
#guard_msgs in
#eval show IO Bool from do
  let label := Name.mkSimple "external.docstring.inheritedWithOwnComment"
  let rejectedText := "An own body that is overridden by inheritance."
  let manualText := "Manual override for inherited docstring."
  -- 1. Rendering the original chapter alone (containing only the rejected adoption occurrence)
  --    must keep the rejected comment absent from both chapter prose and statement preview cache.
  let earlierHtml ← renderManualDocHtmlString impls ExternalDocstringFixture.chapter (model := modelAfterOverride)
  let earlierFiles ← buildManualPreviewDataFiles impls ExternalDocstringFixture.chapter (model := modelAfterOverride)
  let earlierPreview := earlierFiles.htmlCache.findHtml? (PreviewCache.statementKey label)
  -- 2. Rendering both chapters together must keep the rejected comment absent while showing
  --    the authored manual statement in chapter prose and statement preview cache.
  let combinedPart : Verso.Doc.Part Manual := {
    ExternalDocstringFixture.chapter.toPart with
    content := ExternalDocstringFixture.chapter.toPart.content ++ manualOverrideForRejectedAdoption.toPart.content
  }
  let combined : Verso.Doc.VersoDoc Manual := .mk (fun _ => combinedPart) "{}"
  let combinedHtml ← renderManualDocHtmlString impls combined (model := modelAfterOverride)
  let combinedFiles ← buildManualPreviewDataFiles impls combined (model := modelAfterOverride)
  let combinedPreview := combinedFiles.htmlCache.findHtml? (PreviewCache.statementKey label)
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
-- BlockData.visibleBody, OccurrenceRole.merge, RenderNode.ofBlockData, and PublicXrefData.
run_cmd liftTermElabM do
  let label := Name.mkSimple "precedence.truthTable"
  let authoredBlock : Verso.Doc.Block Manual := .para #[.text "AUTHORED_BODY"]
  let attrBlock : Verso.Doc.Block Manual := .para #[.text "ATTR_DOC_BODY"]
  let adoptedBlock : Verso.Doc.Block Manual := .para #[.text "ADOPTED_DOC_BODY"]
  let docKey (lang : Name) : Realizations.DocumentKey :=
    ⟨⟨lang, project⟩, SourceData.modulePath `TruthTableMod⟩
  let authoredSrc : SourceData.SourceSelection := {
    destination := ⟨⟨label, `verso⟩, some `statement⟩
    document := docKey `verso
    source := .unavailable "truth table"
    payload := .prose { sourceText := some "AUTHORED_BODY", blocks := #[authoredBlock] } }
  let attrSrc : SourceData.SourceSelection := {
    destination := ⟨⟨label, `docstring⟩, some `statement⟩
    document := docKey `markdown
    source := .unavailable "truth table"
    payload := .ownDocstring { moduleName := `TruthTableMod, canonical := `TruthTableDecl } }
  let adoptedSrc : SourceData.SourceSelection := {
    destination := ⟨⟨label, `docstring⟩, some `statement⟩
    document := docKey `markdown
    source := .unavailable "truth table"
    payload := .adoptedDocstring {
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
          realization := ⟨label, `lean⟩
          context := ⟨`lean, project⟩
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
        -- visibleBody gating across all 4 OccurrenceRoles:
        for role in allRoles do
          let data := renderNode.resolve { label, role, count := 0 }
          let expectVisible := role != .adoptedStatement || docKind == 3
          ensure ((data.visibleBody #[()]).size == (if expectVisible then 1 else 0))
            s!"visibleBody mismatch for docKind={docKind}, hasAuthored={hasAuthored}, role={repr role}"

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
  let captured ← obtain (← Capture.capture)
  let some adoption := (sources.inventory.get? label).bind (·.defaultAdoptedStatement?)
    | throwError "Missing the adopted source selection for the re-traversal fixture"
  let forSnapshot (snapshot : Capture.Snapshot) : RenderModel :=
    { nodes := TraversalIndex.Nodes.capture sources (some snapshot)
      docstringBlocks := snapshot.renderDocstringBlocks }
  let verifiedModel := forSnapshot captured
  ensure ((verifiedModel.nodes.find? (·.label == label)).any (·.adoptedStatementAvailable == some true))
    "Initial model did not verify the adopted statement"
  let unverifiedModel := forSnapshot { captured with
    verifiedDocstrings := captured.verifiedDocstrings.filter (· != adoption.selectedDocumentKey) }
  ensure ((unverifiedModel.nodes.find? (·.label == label)).any fun node =>
    node.adoptedStatementAvailable == some false &&
      (unverifiedModel.resolveStatementBlocks? node.defaultStatement).isNone)
    "Unverified model did not select an empty statement"
  let check : IO Unit := do
    let fail (message : String) : IO Unit := throw <| IO.userError message
    let (_, state) ← traverseManualDocBlocksAndState impls adoptionAfterPlaceholder (model := verifiedModel)
    let .ok (some resolved) := RenderingResolution.facetByKey? state key
      | throw <| IO.userError "Missing the adopted preview after its placeholder"
    unless (TraversalIndex.Nodes.occurrence? state label).any (·.role == .authoredStatement) &&
        resolved.preview.hasRenderedBody && !resolved.preview.isAuthoredStatement &&
        resolved.preview.occurrenceRole == some .adoptedStatement &&
        resolved.data.role == .adoptedStatement && !(RenderNode.ofBlockData resolved.data).hasAuthoredStatement do
      throw <| IO.userError "Adopted preview inherited the empty statement’s authored role"

    let render (blocks : Array (Verso.Doc.Block Manual)) (state : Manual.TraverseState) := do
      let html ← renderManualBlocksHtmlWithState blocks impls state (logError := fail)
      let files ← PreviewManifest.buildPreviewDataFiles impls fail
        (PreviewManifest.PreparedPreviewState.prepare state)
      return (collectProseBodies html, files.htmlCache.findHtml? key)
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

end VersoBlueprintTests.BlueprintExternalDocstring
