/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Verso.Output.Html
import VersoBlueprint
import Verso.Doc.Concrete
import VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintGraft

open Verso
open Verso.Genre.Manual
open Informal
open Verso.Output
open Verso.Output.Html
open Verso.VersoBlueprintTests.Blueprint.Support

private def graftBlankPanelText : String := String.singleton (Char.ofNat 0x00a0)

block_extension Block.graftBlankPanelFixture where
  traverse := fun _ _ _ => pure none
  toTeX := none
  toHtml := some <| fun _ _ _ _ _ => pure (.text graftBlankPanelText)

def manualImpls : ExtensionImpls := extension_impls%

def graftManualLeftValue : Nat := 2

#docs (Genre.Manual) manualGraftDoc "Manual Blueprint Graft" :=
:::::::
:::definition "def:graft.manual.source"
Manual graft body.
:::

{blueprint_node "def:graft.manual.source" -header +compact}
:::::::

#docs (Genre.Manual) facetCodeProjectionDoc "Graft Facet Code Projection" :=
:::::::
:::theorem "thm:graft.facet.code"
Statement facet with attached Lean code.
:::

:::proof "thm:graft.facet.code"
Proof facet without its own Lean code.
:::

```lean "thm:graft.facet.code"
theorem graftFacetCodeWitness : True := by
  trivial
```

{blueprint_node "thm:graft.facet.code"}
:::::::

#docs (Genre.Manual) manualMultiNodeGraftDoc "Manual Multi-Node Blueprint Graft" :=
:::::::
:::definition "def:graft.manual.left" (tags := "graft, source") (effort := "small") (lean := "graftManualLeftValue")
Manual left graft body with inline math $`x + y = y + x` and an attached Lean preview.
:::

:::theorem "thm:graft.manual.sum" (uses := "def:graft.manual.left") (priority := "high")
The grafted theorem states $`(a + b) + c = a + (b + c)`.
:::

:::proof "thm:graft.manual.sum"
The proof graft records the same goal and keeps the proof facet selectable.
:::

:::definition "def:graft.manual.right" (uses := "thm:graft.manual.sum")
Manual right graft body references {uses "def:graft.manual.left"}[] and includes display math:
$$`\sum_{i=0}^{n} i = n`.
:::

{blueprint_node "def:graft.manual.left" (displayLabel := "Featured definition")}

{blueprint_node "thm:graft.manual.sum" (displayLabel := "Theorem view") -header +compact}

{blueprint_node "thm:graft.manual.sum" (facet := "proof") (displayLabel := "Proof view") -header +compact}

{blueprint_node "def:graft.manual.right" (displayLabel := "Uses view") +compact}
:::::::

/--
error: `blueprint_side_by_side` is only available in Slides decks; in Manual documents, place `{blueprint_node}` commands one after another
-/
#guard_msgs in
#docs (Genre.Manual) manualSideBySideRejectedDoc "Manual Side-by-Side Rejected" :=
:::::::
:::blueprint_side_by_side
{blueprint_node "def:graft.manual.left"}
:::
:::::::

/-- Captured in this fixture's environment before unrelated fixtures are imported. -/
def manualMultiNodeGraftDocBlueprint : Informal.BlueprintDocument := .capture manualMultiNodeGraftDoc.toPart

private def graftNode (label : String) : Informal.Graft.BlueprintNode :=
  ({ label := label } : Informal.Graft.BlueprintNodeConfig).toNode

private def graftManifestRenderConfig : Informal.Graft.ManifestRenderConfig :=
  {
    blockRenderConfig := {
      wrapperClass := "bp_test_graft_node_blueprint"
      codeBodyClass := "bp_test_graft_code_body"
    }
    nodeAttrs := fun node => node.renderedAttrsWithClass "bp_test_graft_node"
    renderMissingNode := fun node title detail =>
      .element "div" (node.renderedAttrsWithClass "bp_test_graft_notice") <|
        VersoBlueprint.Html.text s!"{title}: {detail}"
  }

private def facetRelated
    (label : String) (axis : Informal.PreviewCache.Facet) :
    Informal.PreviewManifest.RelatedEntry :=
  {
    label := Lean.Name.mkSimple label
    title := label
    dependencies := #[{ facet := axis }]
  }

private def facetProjectionEntry
    (facet : Informal.PreviewCache.Facet) : Informal.PreviewManifest.Entry :=
  {
    key := Informal.PreviewCache.key (Lean.Name.mkSimple "thm:graft.facet") facet
    targetKind := .block
    label := Lean.Name.mkSimple "thm:graft.facet"
    facet
    kind := some .theorem
    title := "Theorem 7"
    displayCaption := some "Theorem"
    displayLabel := some "7"
    parent := some (Lean.Name.mkSimple "grp:graft.facet")
    uses := #[
      facetRelated "def:graft.statement.dep" .statement,
      facetRelated "def:graft.proof.dep" .proof
    ]
    usedBy := #[facetRelated "def:graft.used.by" .statement]
  }

private def facetProjectionGroup : Informal.PreviewManifest.GroupRelation :=
  {
    label := Lean.Name.mkSimple "grp:graft.facet"
    title := "Graft facet group"
    declared := true
    entries := #[facetRelated "def:graft.group.member" .statement]
  }

/- Manifest-backed graft presentation projects dependency and auxiliary UI by facet. -/
#guard
  let content : Informal.PreviewManifest.BlockRender.RenderedContent := {
    body := VersoBlueprint.Html.text "Facet body"
    codeBodies := #[VersoBlueprint.Html.text "Facet code body"]
  }
  let render facet :=
    Informal.PreviewManifest.BlockRender.renderWithRenderedContent
      {}
      (facetProjectionEntry facet)
      content
      (some facetProjectionGroup)
      |>.render
  let statement := render .statement
  let proof := render .proof
  hasSubstr statement "Statement uses · 1" &&
    hasSubstr statement "def:graft.statement.dep" &&
    !hasSubstr statement "def:graft.proof.dep" &&
    hasSubstr statement "class=\"bp_extra_slot bp_extra_slot_group\"" &&
    hasSubstr statement "class=\"bp_extra_slot bp_extra_slot_used_by\"" &&
    hasSubstr statement "bp_code_panel_wrapper" &&
    hasSubstr proof "Proof uses · 1" &&
    hasSubstr proof "def:graft.proof.dep" &&
    !hasSubstr proof "def:graft.statement.dep" &&
    !hasSubstr proof "class=\"bp_extra_slot bp_extra_slot_group\"" &&
    !hasSubstr proof "class=\"bp_extra_slot bp_extra_slot_used_by\"" &&
    !hasSubstr proof "bp_code_panel_wrapper"

/- An unattached proof does not borrow the statement's code metadata or panels. -/
/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    let files ← buildManualPreviewDataFiles manualImpls facetCodeProjectionDoc
    let label := Lean.Name.mkSimple "thm:graft.facet.code"
    let statementKey := Informal.PreviewCache.statementKey label
    let proofKey := Informal.PreviewCache.proofKey label
    let some statementEntry := files.manifest.previews.find? (·.key == statementKey)
      | return false
    let some proofEntry := files.manifest.previews.find? (·.key == proofKey)
      | return false
    let ctx :=
      Informal.Graft.RenderContext.ofPreviewData? (some files.manifest) (some files.htmlCache)
    let statementNode :=
      (({ label := "thm:graft.facet.code" } :
        Informal.Graft.BlueprintNodeConfig).toNode)
    let proofNode :=
      (({ label := "thm:graft.facet.code", facet := some "proof" } :
        Informal.Graft.BlueprintNodeConfig).toNode)
    let statementHtml ←
      Informal.Graft.renderNodeFromManifestCache {} ctx statementNode
    let proofHtml ←
      Informal.Graft.renderNodeFromManifestCache {} ctx proofNode
    pure <|
      !statementEntry.leanCodePreviewKeys.isEmpty &&
      statementEntry.codeData.isSome &&
      proofEntry.codeData.isNone && proofEntry.leanCodePreviewKeys.isEmpty &&
      hasSubstr statementHtml.render "graftFacetCodeWitness" &&
      hasSubstr statementHtml.render "bp_code_panel_wrapper" &&
      !hasSubstr proofHtml.render "graftFacetCodeWitness" &&
      !hasSubstr proofHtml.render "bp_code_panel_wrapper"

private def renderAuditNode
    (manifest : Informal.PreviewManifest.File)
    (htmlCache : Informal.PreviewManifest.HtmlCache.File)
    (label : String) : IO Html := do
  let node :=
    ({ label, compact := true, showHeader := false } :
      Informal.Graft.BlueprintNodeConfig).toNode
  let ctx := Informal.Graft.RenderContext.ofPreviewData? (some manifest) (some htmlCache)
  Informal.Graft.renderNodeFromManifestCache
    {
      blockRenderConfig := {
        wrapperClass := "audit_blueprint_node"
        codeBodyClass := "audit_blueprint_code"
      }
      nodeAttrs := fun node =>
        node.renderedAttrsWithClass "audit_graft_node"
    }
    ctx
    node

/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    let (html, _st) ← renderManualDocHtmlStringAndState manualImpls manualGraftDoc
    pure <|
      hasSubstr html "bp_graft_node" &&
        countSubstr html "Manual graft body." == 2 &&
        countSubstr html "class=\"bp_heading " == 1 &&
        !hasSubstr html "Blueprint node not found"

/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    let (html, _st) ← renderManualDocHtmlStringAndState manualImpls manualMultiNodeGraftDoc
    pure <|
      hasSubstr html "bp_graft_manifest_node" &&
        countSubstr html "data-bp-blueprint-node=\"true\"" == 4 &&
        countSubstr html "Manual left graft body with inline math" == 2 &&
        countSubstr html "The grafted theorem states" == 2 &&
        countSubstr html "The proof graft records" == 2 &&
        countSubstr html "Manual right graft body references" == 2 &&
        hasSubstr html "Featured definition" &&
        hasSubstr html "Uses view" &&
        hasSubstr html "graftManualLeftValue" &&
        hasSubstr html "bp_math inline" &&
        hasSubstr html "bp_math display" &&
        hasSubstr html "data-bp-facet=\"proof\"" &&
        hasSubstr html "bp_code_panel_wrapper" &&
        !hasSubstr html "Blueprint node not found"

/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    let files ← buildManualPreviewDataFiles manualImpls manualMultiNodeGraftDoc
    let ctx := Informal.Graft.RenderContext.ofPreviewData? (some files.manifest) (some files.htmlCache)
    let node := { graftNode "def:graft.manual.left" with displayLabel? := some "API view" }
    let renderedHtml ← Informal.Graft.renderNodeFromManifestCache
      graftManifestRenderConfig
      ctx
      node
    let rendered := renderedHtml.render
    pure <|
      hasSubstr rendered "data-bp-rendered=\"static\"" &&
        hasSubstr rendered "bp_graft_manifest_node" &&
        hasSubstr rendered "bp_test_graft_node" &&
        hasSubstr rendered "bp_test_graft_node_blueprint" &&
        hasSubstr rendered "bp_test_graft_code_body" &&
        hasSubstr rendered "API view" &&
        hasSubstr rendered "Manual left graft body with inline math" &&
        hasSubstr rendered "graftManualLeftValue" &&
        hasSubstr rendered "bp_code_panel_wrapper" &&
        !hasSubstr rendered "Blueprint node not found"

/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    let files ← buildManualPreviewDataFiles manualImpls manualMultiNodeGraftDoc
    let renderedHtml ← renderAuditNode files.manifest files.htmlCache "def:graft.manual.left"
    let rendered := renderedHtml.render
    pure <|
      hasSubstr rendered "audit_graft_node" &&
        hasSubstr rendered "audit_blueprint_node" &&
        hasSubstr rendered "data-bp-rendered=\"static\"" &&
        hasSubstr rendered "Manual left graft body with inline math" &&
        !hasSubstr rendered "bp_heading" &&
        !hasSubstr rendered "bp_code_panel_wrapper" &&
        !hasSubstr rendered "Blueprint node not found"

#guard
  let attrs := (graftNode "def:graft.manual.left").renderedAttrsWithClass "audit_graft_node"
  attrs.contains ("class", "bp_graft_manifest_node audit_graft_node") &&
    attrs.contains ("data-bp-rendered", "static") &&
    (attrs.filter (fun attr => attr.1 == "class")).size == 1

#guard
  let attrs := Informal.Graft.setClassAttr
    (graftNode "def:graft.manual.left").renderedAttrs
    "bp_graft_node"
  attrs.contains ("class", "bp_graft_node") &&
    attrs.contains ("data-bp-rendered", "static") &&
    (attrs.filter (fun attr => attr.1 == "class")).size == 1

/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    let node := graftNode "def:graft.manual.left"
    let ctx := Informal.Graft.RenderContext.ofPreviewData? none none
    let renderedHtml ← Informal.Graft.renderNodeFromManifestCache
      graftManifestRenderConfig
      ctx
      node
    let rendered := renderedHtml.render
    pure <|
      hasSubstr rendered "Preview manifest unavailable" &&
        hasSubstr rendered "Provide a Blueprint preview manifest" &&
        hasSubstr rendered "bp_test_graft_notice" &&
        hasSubstr rendered "data-bp-rendered=\"static\""

/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    let files ← buildManualPreviewDataFiles manualImpls manualMultiNodeGraftDoc
    let node := graftNode "def:graft.manual.missing"
    let ctx := Informal.Graft.RenderContext.ofPreviewData? (some files.manifest) (some files.htmlCache)
    let renderedHtml ← Informal.Graft.renderNodeFromManifestCache
      graftManifestRenderConfig
      ctx
      node
    let rendered := renderedHtml.render
    pure <|
      hasSubstr rendered "Blueprint node not found" &&
        hasSubstr rendered "label `def:graft.manual.missing`" &&
        hasSubstr rendered "facet `statement`" &&
        hasSubstr rendered node.key &&
        hasSubstr rendered "bp_test_graft_notice"

/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    let logs ← IO.mkRef #[]
    let logError (msg : String) : IO Unit := logs.modify (·.push msg)
    let files ← buildManualPreviewDataFiles manualImpls manualMultiNodeGraftDoc
    let node := graftNode "def:graft.manual.left"
    let ctx := Informal.Graft.RenderContext.ofPreviewData? (some files.manifest) (some {}) logError
    let renderedHtml ← Informal.Graft.renderNodeFromManifestCache
      graftManifestRenderConfig
      ctx
      node
    let rendered := renderedHtml.render
    let logs ← logs.get
    pure <|
      hasSubstr rendered "Blueprint HTML cache entry not found" &&
        hasSubstr rendered node.key &&
        logs.any (fun msg => hasSubstr msg "Blueprint HTML cache: missing rendered body") &&
        logs.any (fun msg => hasSubstr msg node.key)

-- A required selected facet cannot degrade into a plausible metadata shell when
-- either its cached content or captured semantics are malformed.
#eval show IO Unit from do
  let (blocks, state) ← traverseManualDocBlocksAndState manualImpls manualMultiNodeGraftDoc
  let label := LabelNameParsing.parse "def:graft.manual.left"
  let key := PreviewCache.statementKey label
  let .ok (some selected) := RenderingResolution.facetByKey? state key
    | throw <| IO.userError "Missing graft test facet"
  let .ok none := RenderingResolution.facetByKey? state "omitted--proof"
    | throw <| IO.userError "An absent facet borrowed another facet"
  let corruptPreview := TraversalIndex.TraversalPreviews.saveData state key (Lean.Json.str "broken")
  let wrongPreview := { selected.preview with facet := .proof }
  let wrongIdentity := TraversalIndex.TraversalPreviews.saveData state key (Lean.toJson wrongPreview)
  let corruptNode := state.saveDomainObjectData TraversalIndex.Nodes.domainName label.toString
    (Lean.Json.str "broken")
  for (invalid, expected) in #[(corruptPreview, "Malformed Blueprint preview"),
      (wrongIdentity, "Mismatched Blueprint preview identity"),
      (corruptNode, "Malformed rendering node")] do
    let .error error := RenderingResolution.facetByKey? invalid key
      | throw <| IO.userError "Invalid selected facet was accepted"
    unless hasSubstr error expected do
      throw <| IO.userError s!"Selected-facet diagnostic lost its cause: {error}"
    let errors ← IO.mkRef (#[] : Array String)
    let logError := fun message => errors.modify (·.push message)
    let html ← renderManualBlocksHtmlWithState blocks manualImpls invalid (logError := logError)
    unless hasSubstr html.render "Invalid Blueprint node" &&
        (← errors.get).any (hasSubstr · expected) do
      throw <| IO.userError "Live graft concealed a required facet lookup failure"
    errors.set #[]
    let files ← PreviewManifest.buildPreviewDataFiles manualImpls logError
      (PreviewManifest.PreparedPreviewState.prepare invalid)
    unless (files.manifest.findEntry? key).isNone && !(← errors.get).isEmpty do
      throw <| IO.userError "Export fabricated metadata for an invalid selected facet"
  let missingModel := TraversalIndex.TraversalPreviews.saveData (.initialize {}) key
    (Lean.toJson selected.preview)
  let .error error := RenderingResolution.facetByKey? missingModel key
    | throw <| IO.userError "A selected facet accepted a missing model"
  unless hasSubstr error "initialize traversal" do
    throw <| IO.userError "Missing model was confused with missing content"
  let some codeKey := (RenderingResolution.codePreviewKeys state selected)[0]?
    | throw <| IO.userError "Missing associated code preview"
  let corruptCode := TraversalIndex.LeanCodePreviews.saveData state codeKey (Lean.Json.str "broken")
  let .error malformed := RenderingResolution.codePanelByKey corruptCode codeKey
    | throw <| IO.userError "Malformed code preview was accepted"
  let .error absent := RenderingResolution.codePanelByKey state "absent-code-preview"
    | throw <| IO.userError "Missing required code preview was accepted"
  unless hasSubstr malformed "Malformed Blueprint Lean-code preview" &&
      hasSubstr absent "Missing Blueprint Lean-code preview" do
    throw <| IO.userError "Code-preview diagnostics lost the missing/malformed distinction"

-- Included inline content requires the matching metadata, even when its preview
-- payload is otherwise valid. Exercise both live rendering and export.
#eval show IO Unit from do
  let (blocks, state) ← traverseManualDocBlocksAndState manualImpls facetCodeProjectionDoc
  let label := Lean.Name.mkSimple "thm:graft.facet.code"
  let some block := (TraversalIndex.InlineCode.blocks state label)[0]?
    | throw <| IO.userError "Missing inline code fixture"
  let key := TraversalIndex.LeanCodePreviews.lookupInlineKey block.blockId
  let .ok valid := RenderingResolution.codePanelByKey state key
    | throw <| IO.userError "Valid inline panel was rejected"
  unless valid.facts.literateDeclarations.declarations.any (·.name == ``graftFacetCodeWitness) do
    throw <| IO.userError "Resolved panel lost its declaration facts"
  let .ok domains := (Lean.toJson state.domains).getObj?
    | throw <| IO.userError "Could not serialize fixture domains"
  let .ok missing := Lean.fromJson? (α := TraverseState)
    ((Lean.toJson state).setObjVal! "domains"
      (.obj (domains.erase TraversalIndex.InlineCode.domainName.toString)))
    | throw <| IO.userError "Could not restore state with missing inline metadata"
  let corrupt := state.saveDomainObjectData TraversalIndex.InlineCode.domainName block.blockId.toString
    (Lean.Json.str "broken")
  let wrongBlock := state.saveDomainObjectData TraversalIndex.InlineCode.domainName block.blockId.toString
    (Lean.toJson { block with blockId := `wrongBlock })
  let wrongOwner := state.saveDomainObjectData TraversalIndex.InlineCode.domainName block.blockId.toString
    (Lean.toJson { block with label := `wrongOwner })
  let wrongPreview := TraversalIndex.LeanCodePreviews.saveData state key
    (Lean.toJson { valid.preview with target := `wrongTarget })
  for (invalid, expected) in #[(missing, "Missing Blueprint inline-code metadata"),
      (corrupt, "Malformed Blueprint inline-code metadata"),
      (wrongBlock, "Mismatched Blueprint inline-code identity"),
      (wrongOwner, "Mismatched Blueprint inline-code owner"),
      (wrongPreview, "Mismatched Blueprint Lean-code preview identity")] do
    let .error error := RenderingResolution.codePanelByKey invalid key
      | throw <| IO.userError "Invalid code panel was accepted"
    unless hasSubstr error expected do
      throw <| IO.userError s!"Code-panel diagnostic lost its cause: {error}"
    let errors ← IO.mkRef (#[] : Array String)
    let logError := fun message => errors.modify (·.push message)
    let _ ← renderManualBlocksHtmlWithState blocks manualImpls invalid (logError := logError)
    unless (← errors.get).any (hasSubstr · expected) do
      throw <| IO.userError "Live graft concealed invalid code-panel metadata"
    errors.set #[]
    let files ← PreviewManifest.buildPreviewDataFiles manualImpls logError
      (PreviewManifest.PreparedPreviewState.prepare invalid)
    unless (files.manifest.findEntry? key).isNone &&
        (files.htmlCache.entries.all (·.key != key)) &&
        (← errors.get).any (hasSubstr · expected) do
      throw <| IO.userError "Export emitted an invalid code panel"
  let (_, externalState) ← traverseManualDocBlocksAndState manualImpls manualMultiNodeGraftDoc
  let externalKey := TraversalIndex.LeanCodePreviews.lookupKey ``graftManualLeftValue
  let .ok external := RenderingResolution.codePanelByKey externalState externalKey
    | throw <| IO.userError "Valid external panel was rejected"
  let .error _ := RenderingResolution.codePanel externalState "wrong-key" external.preview
    | throw <| IO.userError "External preview accepted the wrong storage key"
  let .error _ := RenderingResolution.codePanel externalState externalKey
    { external.preview with target := `wrongTarget }
    | throw <| IO.userError "External preview accepted inconsistent declaration identity"

private def exportInBothModes (state : TraverseState) :
    IO (PreviewManifest.Files × Array String) := do
  let prepared := PreviewManifest.PreparedPreviewState.prepare state
  let quietErrors ← IO.mkRef (#[] : Array String)
  let verboseErrors ← IO.mkRef (#[] : Array String)
  let quiet ← PreviewManifest.buildPreviewDataFiles manualImpls
    (fun message => quietErrors.modify (·.push message)) prepared
  let (progress, verbose) ← IO.FS.withIsolatedStreams <|
    PreviewManifest.buildPreviewDataFiles manualImpls
      (fun message => verboseErrors.modify (·.push message)) prepared (verbose := true)
  unless !progress.isEmpty && Lean.toJson quiet.manifest == Lean.toJson verbose.manifest &&
      Lean.toJson quiet.htmlCache == Lean.toJson verbose.htmlCache &&
      (← quietErrors.get) == (← verboseErrors.get) do
    throw <| IO.userError "Verbose instrumentation changed export data or diagnostics"
  return (quiet, ← quietErrors.get)

-- A code preview may carry an older declaration snapshot. Both grafts use
-- the captured facet's checks for their panel summaries.
#eval show IO Unit from do
  let (blocks, initial) ← traverseManualDocBlocksAndState manualImpls manualMultiNodeGraftDoc
  let node := graftNode "def:graft.manual.left"
  let name := ``graftManualLeftValue
  let codeKey := TraversalIndex.LeanCodePreviews.lookupKey name
  let some preview := TraversalIndex.LeanCodePreviews.entry? initial codeKey
    | throw <| IO.userError "Missing external graft code preview"
  let .externalDecl decl := preview.source
    | throw <| IO.userError "Expected an external declaration in the graft code preview"
  let preview := { preview with source := .externalDecl { decl with provedStatus := none } }
  let state := TraversalIndex.LeanCodePreviews.saveData initial codeKey (Lean.toJson preview)
  let expectedChecks := #[(name, some Data.ProvedStatus.proved)]
  let panelStatus := "bp_code_panel_status bp_code_link_status_proved"
  let headingStatus := "Native Lean requirements: complete"

  let rendered ← renderManualBlocksHtmlWithState blocks manualImpls state
  let collectGrafts := rendered.visitM (m := StateM (Array String)) (tag := fun _ attrs contents => do
    if (Informal.Graft.BlueprintNode.fromAttrs? attrs).any (·.key == node.key) then
      modify (·.push contents.render)
    pure none)
  let #[manual] := (collectGrafts.run #[]).2
    | throw <| IO.userError "Expected exactly one same-document graft for the selected definition"
  unless hasSubstr manual headingStatus && hasSubstr manual panelStatus do
    throw <| IO.userError "Same-document graft lost the captured heading or external panel check"

  let files ← PreviewManifest.buildPreviewDataFiles manualImpls
    (fun message => throw <| IO.userError message) (PreviewManifest.PreparedPreviewState.prepare state)
  let some entry := files.manifest.findEntry? node.key
    | throw <| IO.userError "Missing manifest-backed graft fixture"
  let manifest := { files.manifest with previews := files.manifest.previews.map fun panel =>
    if panel.key == codeKey then
      { panel with codeData := panel.codeData.map fun facts =>
        { facts with externalChecks := #[(name, some .missing)] } }
    else panel }
  let ctx := Informal.Graft.RenderContext.ofPreviewData? (some manifest) (some files.htmlCache)
  let some cached ← ctx.renderedContent? node entry
    | throw <| IO.userError "Missing manifest-backed graft content"
  let cachedHtml ← Informal.Graft.renderNodeFromManifestCache {} ctx node
  unless cached.codeData.externalChecks == expectedChecks && cached.assessment.any (·.requiredComplete) &&
      hasSubstr cachedHtml.render headingStatus && hasSubstr cachedHtml.render panelStatus do
    throw <| IO.userError "Manifest-backed graft lost the captured heading or external panel check"
  let blankCache := { files.htmlCache with entries := files.htmlCache.entries.map fun panel =>
    if panel.key == codeKey then { key := panel.key, html := graftBlankPanelText } else panel }
  let blankCtx := Informal.Graft.RenderContext.ofPreviewData? (some manifest) (some blankCache)
  let some blank ← blankCtx.renderedContent? node entry
    | throw <| IO.userError "Expected the graft body even when its code fragment is blank"
  unless blank.codeBodies.isEmpty && blank.codeData.externalChecks.isEmpty do
    throw <| IO.userError "A blank cached fragment contributed captured declaration checks"

-- Panel identity, rather than rendered text, determines uniqueness. Distinct
-- panels retain their own facts even when they render identical HTML. Empty
-- and Unicode-whitespace-only bodies contribute no facts.
#eval show IO Unit from do
  let (blocks, initial) ← traverseManualDocBlocksAndState manualImpls manualMultiNodeGraftDoc
  let label := Lean.Name.mkSimple "def:graft.manual.left"
  let facetKey := PreviewCache.statementKey label
  let .ok (some facet) := RenderingResolution.facetByKey? initial facetKey
    | throw <| IO.userError "Missing panel-identity fixture facet"
  let (blankId, initial) := (freshId (m := StateM TraverseState)).run initial
  let blank : Doc.Block Genre.Manual := .other { Block.graftBlankPanelFixture with id := some blankId } #[]
  let renderedBlank ← renderManualBlocksHtmlWithState #[blank] manualImpls initial
  unless renderedBlank.render == graftBlankPanelText do
    throw <| IO.userError "The whitespace fixture must emit a literal nonbreaking space"
  let mut state := initial
  let mut keys := #[]
  let body : Array (Doc.Block Genre.Manual) := #[.para #[.text "identical-code-panel"]]
  for (blockId, decl, previewBlocks) in #[
      (`firstPanel, `firstPanelDecl, body), (`secondPanel, `secondPanelDecl, body),
      (`emptyPanel, `emptyPanelDecl, #[]),
      (`whitespacePanel, `whitespacePanelDecl, #[blank])] do
    let metadata : InlineCodeData := { blockId, label, definedDefs := #[{ kind := .defn, name := decl, provedStatus := .proved }] }
    state := TraversalIndex.InlineCode.saveData state metadata
    let key := TraversalIndex.LeanCodePreviews.lookupInlineKey blockId
    keys := keys.push key
    let preview := LeanCodePreview.Entry.ofInlineBlocks blockId label previewBlocks
      (.unavailable "synthetic panel identity test")
    state := TraversalIndex.LeanCodePreviews.saveData state key (Lean.toJson preview)
  let preview := { facet.preview with leanCodePreviewKeys := keys ++ keys }
  state := TraversalIndex.TraversalPreviews.saveData state facetKey (Lean.toJson preview)
  let .ok (some resolved) := RenderingResolution.facetByKey? state facetKey
    | throw <| IO.userError "Could not resolve repeated panel keys"
  unless RenderingResolution.codePreviewKeys state resolved ==
      keys.push (TraversalIndex.LeanCodePreviews.lookupKey ``graftManualLeftValue) do
    throw <| IO.userError "Panel keys were not deduplicated in first-occurrence order"
  let html ← renderManualBlocksHtmlWithState blocks manualImpls state
  let rendered := html.render
  unless (rendered.splitOn "identical-code-panel").length == 3 &&
      hasSubstr rendered "bp_code_panel_decls\"><code>firstPanelDecl</code>, <code>secondPanelDecl</code>" &&
      !hasSubstr rendered "<code>emptyPanelDecl</code>" &&
      !hasSubstr rendered "<code>whitespacePanelDecl</code>" do
    throw <| IO.userError "Panel rendering conflated identity, equal HTML or empty output"
  let (files, errors) ← exportInBothModes state
  unless errors.isEmpty && (files.manifest.findEntry? keys[0]!).isSome &&
      (files.manifest.findEntry? keys[1]!).isSome &&
      (files.manifest.findEntry? keys[2]!).isNone &&
      (files.manifest.findEntry? keys[3]!).isNone do
    throw <| IO.userError "Code export dropped a distinct identity or retained blank output"
  let some entry := files.manifest.findEntry? facetKey
    | throw <| IO.userError "Missing exported panel-identity facet"
  let duplicateEntry := { entry with leanCodePreviewKeys := keys ++ keys }
  let context := Informal.Graft.RenderContext.ofPreviewData? (some files.manifest) (some files.htmlCache)
  let node := graftNode "def:graft.manual.left"
  let some cached ← context.renderedContent? node duplicateEntry
    | throw <| IO.userError "Missing manifest-backed panel content"
  unless cached.codeBodies.size == 2 &&
      cached.codeData.literateDeclarations.declarations.map (·.name) == #[`firstPanelDecl, `secondPanelDecl] do
    throw <| IO.userError "Manifest-backed panels conflated equal HTML or repeated a preview key"

-- All export adapters share the same checked inputs. A malformed facet gets one
-- diagnostic, and verbose instrumentation cannot affect exported data or errors.
#eval show IO Unit from do
  let (_, initial) ← traverseManualDocBlocksAndState manualImpls manualMultiNodeGraftDoc
  let label := Lean.Name.mkSimple "def:graft.manual.left"
  let key := PreviewCache.statementKey label
  let .ok (some facet) := RenderingResolution.facetByKey? initial key
    | throw <| IO.userError "Missing export-input fixture facet"
  let preview := { facet.preview with sourceRef := some { document := "missing-document" } }
  let state := TraversalIndex.TraversalPreviews.saveData initial key (Lean.toJson preview)
  let state := TraversalIndex.TraversalPreviews.saveData state "broken--statement" (Lean.Json.str "broken")
  let (quiet, errors) ← exportInBothModes state
  unless errors.size == 2 &&
      (errors.filter (hasSubstr · "malformed preview entry broken--statement")).size == 1 &&
      (errors.filter (hasSubstr · "unknown source document 'missing-document'")).size == 1 do
    throw <| IO.userError s!"Facet export diagnostics were lost or repeated: {errors}"
  unless (quiet.manifest.findEntry? "broken--statement").isNone do
    throw <| IO.userError "Rejected facet became an exported entry"

-- Two facets referencing `List.map` with different spellings (`List.map` vs short
-- `map`) and differing `pp.universes` share one canonical preview key and identical
-- declaration HTML while each graft preserves its own authored `written` spelling.
section CanonicalSpellingFixture

section ShortOpen
open List in
set_option pp.universes true in
#docs (Genre.Manual) graftShortListMapDoc "Short List.map" :=
:::::::
:::definition "def:graft.list_map.short" (lean := "map")
Short `map` reference.
:::
:::::::
end ShortOpen

set_option pp.universes false in
#docs (Genre.Manual) graftBothListMapDoc "Both List.map Grafts" :=
:::::::
:::definition "def:graft.list_map.qualified" (lean := "List.map")
Qualified `List.map` reference.
:::

{blueprint_node "def:graft.list_map.qualified"}

{blueprint_node "def:graft.list_map.short"}
:::::::

private def graftListMapModel : Informal.RenderModel := blueprint_render_model%

#eval show IO Unit from do
  let (blocksA, stateA) ← traverseManualDocBlocksAndState manualImpls graftBothListMapDoc
    (model := graftListMapModel)
  let qualifiedKey := PreviewCache.statementKey (Lean.Name.mkSimple "def:graft.list_map.qualified")
  let shortKey := PreviewCache.statementKey (Lean.Name.mkSimple "def:graft.list_map.short")
  let (_, stateShort) ← traverseManualDocBlocksAndState manualImpls graftShortListMapDoc
    (model := graftListMapModel)
  -- Merge short facet preview entry into `stateA` (simulating cross-chapter document).
  let some shortPreviewObj := TraversalIndex.TraversalPreviews.object? stateShort shortKey
    | throw <| IO.userError "Missing short List.map preview entry"
  let state := stateA.saveDomainObjectData TraversalIndex.TraversalPreviews.domainName shortKey shortPreviewObj.data
  let files ← PreviewManifest.buildPreviewDataFiles manualImpls
    (fun msg => throw <| IO.userError msg) (PreviewManifest.PreparedPreviewState.prepare state)
  let codeKey := TraversalIndex.LeanCodePreviews.lookupKey `List.map
  let listMapEntries := files.manifest.previews.filter (·.targetKind == .leanDecl)
  unless listMapEntries.size == 1 && listMapEntries[0]!.key == codeKey do
    throw <| IO.userError s!"Expected one canonical List.map preview key, got {listMapEntries.map (·.key)}"
  unless listMapEntries[0]!.codeData.any fun code =>
      code.externalDecls.map (·.written) == #[`List.map] do
    throw <| IO.userError "Shared canonical preview entry must use canonical `List.map` spelling"
  let ctx := Informal.Graft.RenderContext.ofPreviewData? (some files.manifest) (some files.htmlCache)
  let some qualEntry := files.manifest.findEntry? qualifiedKey
    | throw <| IO.userError "Missing qualified manifest entry"
  let some shortEntry := files.manifest.findEntry? shortKey
    | throw <| IO.userError "Missing short manifest entry"
  let some qualCached ← ctx.renderedContent? (graftNode "def:graft.list_map.qualified") qualEntry
    | throw <| IO.userError "Missing qualified graft content"
  let some shortCached ← ctx.renderedContent? (graftNode "def:graft.list_map.short") shortEntry
    | throw <| IO.userError "Missing short graft content"
  unless qualCached.codeData.externalDecls.map (·.written) == #[`List.map] &&
      shortCached.codeData.externalDecls.map (·.written) == #[`map] &&
      qualCached.codeBodies == shortCached.codeBodies do
    throw <| IO.userError
      s!"Expected shared body with per-facet spellings (List.map vs map), got {qualCached.codeData.externalDecls.map (·.written)} and {shortCached.codeData.externalDecls.map (·.written)}"
  let renderedManual ← renderManualBlocksHtmlWithState blocksA manualImpls state
  let renderedManualStr := renderedManual.render
  unless hasSubstr renderedManualStr "List.map" &&
      hasSubstr renderedManualStr "bp_code_link_status_proved" &&
      !hasSubstr renderedManualStr "bp_external_decl_awaiting" do
    throw <| IO.userError "Same-document Manual graft lost checked proved status or List.map rendering"
  -- An explicit occurrence `renderError?` on a facet must render as a failed row
  -- in cache-backed graft HTML rather than displaying the shared successful signature,
  -- and must not poison the shared canonical hover in either order.
  let erroredManifest : PreviewManifest.File := {
    files.manifest with
    previews := files.manifest.previews.map fun entry =>
      if entry.key == shortKey then
        { entry with codeData := entry.codeData.map fun code =>
          { code with externalDecls := code.externalDecls.map fun d =>
            { d with renderError? := some (.exception d.canonical "facet-only render error") } } }
      else entry
  }
  let errCtx := Informal.Graft.RenderContext.ofPreviewData? (some erroredManifest) (some files.htmlCache)
  let errGraftHtml ← Informal.Graft.renderNodeFromManifestCache {} errCtx
    (graftNode "def:graft.list_map.short")
  let errGraftStr := errGraftHtml.render
  unless hasSubstr errGraftStr "facet-only render error" &&
      hasSubstr errGraftStr "bp_external_decl_render_error" &&
      !hasSubstr errGraftStr "bp_external_decl_line" &&
      !hasSubstr errGraftStr "class=\"bp_external_decl_rendered\"" do
    throw <| IO.userError s!"Cache-backed graft displayed successful signature for errored occurrence: {errGraftStr}"
  -- In both orders (errored-first vs ok-first), the shared canonical preview
  -- keeps the available canonical body rather than being poisoned by one errored ref.
  let okDecl := (qualEntry.codeData.bind (·.externalDecls[0]?)).getD (Data.ExternalRef.ofName `List.map)
  let errDecl := { okDecl with renderError? := some (.exception `List.map "occurrence-only error") }
  let canonFromErr := LeanCodePreview.canonicalExternalDeclRef state errDecl
  let canonFromOk := LeanCodePreview.canonicalExternalDeclRef state okDecl
  unless canonFromErr.renderError?.isNone && canonFromOk.renderError?.isNone &&
      canonFromErr.written == `List.map && canonFromOk.written == `List.map &&
      LeanCodePreview.shouldUpgradeExternalDecl (some errDecl) okDecl &&
      !LeanCodePreview.shouldUpgradeExternalDecl (some okDecl) errDecl do
    throw <| IO.userError "Errored occurrence poisoned or prevented upgrading the canonical external preview"
  -- A cache-backed graft for an unchecked facet must display `awaiting capture`
  -- rather than inheriting `✓ proved` from the shared canonical cache row.
  let uncheckedManifest : PreviewManifest.File := {
    files.manifest with
    previews := files.manifest.previews.map fun entry =>
      if entry.key == shortKey then
        { entry with codeData := entry.codeData.map fun code =>
          { code with
            externalChecks := #[]
            externalDecls := code.externalDecls.map fun d => { d with provedStatus := none } } }
      else entry
  }
  let uncheckedCtx := Informal.Graft.RenderContext.ofPreviewData? (some uncheckedManifest) (some files.htmlCache)
  let checkedGraftHtml ← Informal.Graft.renderNodeFromManifestCache {} uncheckedCtx
    (graftNode "def:graft.list_map.qualified")
  let uncheckedGraftHtml ← Informal.Graft.renderNodeFromManifestCache {} uncheckedCtx
    (graftNode "def:graft.list_map.short")
  let checkedGraftStr := checkedGraftHtml.render
  let uncheckedGraftStr := uncheckedGraftHtml.render
  unless hasSubstr checkedGraftStr "bp_external_decl_header_status bp_external_decl_ok bp_code_link_status_proved" &&
      hasSubstr uncheckedGraftStr "bp_external_decl_header_status bp_external_decl_awaiting bp_code_link_status_awaiting" &&
      !hasSubstr uncheckedGraftStr "bp_external_decl_header_status bp_external_decl_ok" do
    throw <| IO.userError s!"Cache-backed unchecked graft inherited proved badge from canonical cache:\nchecked={checkedGraftStr}\nunchecked={uncheckedGraftStr}"
  -- A same-document graft with an empty ExternalDeclHtml store must preserve the
  -- synthesized missing-fragment warning in its folded panel title.
  let emptyHtmlState := TraversalIndex.ExternalDeclHtml.install state {}
  let emptyHtmlManual ← renderManualBlocksHtmlWithState blocksA manualImpls emptyHtmlState
  let emptyHtmlManualStr := emptyHtmlManual.render
  unless countSubstr emptyHtmlManualStr "render failed for 1 declaration" >= 2 do
    throw <| IO.userError "Same-document graft lost missing-fragment warning in folded panel title"
  -- Cross-renderer parity check (Lean SSR / cache-backed graft / Node `resolveBlueprintPreview`):
  -- verifies structured `HtmlCache.Entry` (`externalDeclView` + `defaultOccurrence`, no duplicated `html`),
  -- checked vs unchecked badges, adopted docstring omitting main docstring while keeping member sections,
  -- missing & explicit renderError precedence, incomplete cache (`html-cache-entry-missing`),
  -- `decodeBlueprintHtmlCache`, and non-aliasing hover IDs across two declarations both using local hover 0.
  let some canonicalCacheEntry := files.htmlCache.index.findEntry? codeKey
    | throw <| IO.userError "Missing canonical List.map HTML cache entry"
  unless canonicalCacheEntry.html.isEmpty &&
      canonicalCacheEntry.externalDeclView?.isSome &&
      canonicalCacheEntry.defaultOccurrence?.isSome do
    throw <| IO.userError "Expected structured externalDeclView + defaultOccurrence without duplicated html"
  let canonicalCacheEntryJson := (Lean.toJson canonicalCacheEntry).compress
  let checkedDecl := { okDecl with written := `map, present := true, provedStatus := some .proved, renderError? := none }
  let uncheckedDecl := { okDecl with written := `map, present := true, provedStatus := none, renderError? := none }
  let missingDecl := { okDecl with written := `map, present := false, renderError? := none }
  let unavailDecl := { okDecl with written := `map, present := true, renderError? := some (.moduleUnavailable `List.map) }
  let excDecl := { okDecl with written := `map, present := true, renderError? := some (.exception `List.map "browser-only error") }
  let checkedOcc := Informal.ExternalCode.occurrenceViewForCachedDecl checkedDecl canonicalCacheEntry.externalDeclView?
  let uncheckedOcc := Informal.ExternalCode.occurrenceViewForCachedDecl uncheckedDecl canonicalCacheEntry.externalDeclView?
  let missingOcc := Informal.ExternalCode.occurrenceViewForCachedDecl missingDecl canonicalCacheEntry.externalDeclView?
  let unavailOcc := Informal.ExternalCode.occurrenceViewForCachedDecl unavailDecl canonicalCacheEntry.externalDeclView?
  let excOcc := Informal.ExternalCode.occurrenceViewForCachedDecl excDecl canonicalCacheEntry.externalDeclView?
  let leanCheckedHtml := (Informal.ExternalCode.renderCachedOccurrenceHtml checkedDecl canonicalCacheEntry.externalDeclView?).render
  let leanUncheckedHtml := (Informal.ExternalCode.renderCachedOccurrenceHtml uncheckedDecl canonicalCacheEntry.externalDeclView?).render
  let leanMissingHtml := (Informal.ExternalCode.renderCachedOccurrenceHtml missingDecl canonicalCacheEntry.externalDeclView?).render
  let leanExcHtml := (Informal.ExternalCode.renderCachedOccurrenceHtml excDecl canonicalCacheEntry.externalDeclView?).render
  -- Also test adoptedDocstring omitting main docstring while preserving member sections (`Constructors`)
  -- and non-aliasing hover IDs when two declarations both start at local hover ID 0.
  let sectionView : Informal.CanonicalExternalDeclView := {
    decl := "Parity.Stage"
    kindClass := "inductive"
    kindMarker := "inductive"
    signatureWideHtml := "<pre data-verso-hover=\"1000000\">inductive Stage</pre>"
    signatureNarrowHtml := "<pre data-verso-hover=\"1000000\">inductive Stage</pre>"
    docstring? := some { format := .markdown, html := "<div class=\"docstring\"><p>MAIN DOCSTRING TEXT</p></div>" }
    sections := #[{ id := "sec-ctors", label := "Constructors", bodyHtml := "<div class=\"constructor\">initial : Stage</div>" }]
  }
  let stageRef : Data.ExternalRef := {
    written := `Stage, canonical := `Parity.Stage, present := true, provedStatus := some .proved, renderError? := none
  }
  let stagePlainOcc := Informal.ExternalCode.occurrenceViewForCachedDecl stageRef (some sectionView)
  let stageAdoptedOcc := Informal.ExternalCode.occurrenceViewForCachedDecl stageRef (some sectionView) (adoptedDocstring? := some `Parity.Stage)
  let leanStagePlain := (Informal.ExternalCode.renderCachedOccurrenceHtml stageRef (some sectionView)).render
  let leanStageAdopted := (Informal.ExternalCode.renderCachedOccurrenceHtml stageRef (some sectionView) (adoptedDocstring? := some `Parity.Stage)).render
  unless hasSubstr leanStagePlain "MAIN DOCSTRING TEXT" &&
      hasSubstr leanStagePlain "Constructors" &&
      !hasSubstr leanStageAdopted "MAIN DOCSTRING TEXT" &&
      hasSubstr leanStageAdopted "Its docstring is the statement above." &&
      hasSubstr leanStageAdopted "Constructors" do
    throw <| IO.userError s!"Adopted docstring parity failed in Lean:\nplain={leanStagePlain}\nadopted={leanStageAdopted}"
  -- Two declarations with distinct local hover ID 0 payloads must remap to distinct destination hover IDs.
  let mkLocal0 (declName payload : String) : Informal.ExternalDeclRenderedHtml := {
    view := {
      decl := declName, kindClass := "def", kindMarker := "def"
      signatureWideHtml := "<span data-bp-external-hover-local=\"0\">x<span data-bp-external-hover-inline-local=\"0\"></span></span>"
      signatureNarrowHtml := "<span data-bp-external-hover-local=\"0\">x<span data-bp-external-hover-inline-local=\"0\"></span></span>"
    }
    hoverPayloads := #[{ localId := 0, html := payload }]
  }
  let localLookup (n : Lean.Name) : Option Informal.ExternalDeclRenderedHtml :=
    if n == `HoverA then some (mkLocal0 "HoverA" "<p>hover-A</p>")
    else if n == `HoverB then some (mkLocal0 "HoverB" "<p>hover-B</p>")
    else none
  let refA : Data.ExternalRef := { written := `HoverA, canonical := `HoverA, present := true, provedStatus := some .proved, renderError? := none }
  let refB : Data.ExternalRef := { written := `HoverB, canonical := `HoverB, present := true, provedStatus := some .proved, renderError? := none }
  let (some viewA, _, hs1) := Informal.ExternalCode.renderCanonicalCacheEntry refA PreviewManifest.HtmlCache.initialHoverState localLookup
    | throw <| IO.userError "Missing viewA in hover-transfer check"
  let (some viewB, _, _) := Informal.ExternalCode.renderCanonicalCacheEntry refB hs1 localLookup
    | throw <| IO.userError "Missing viewB in hover-transfer check"
  unless hasSubstr viewA.signatureWideHtml "data-verso-hover=\"1000000\"" &&
      hasSubstr viewB.signatureWideHtml "data-verso-hover=\"1000001\"" &&
      !hasSubstr viewA.signatureWideHtml "data-bp-external-hover-local" &&
      !hasSubstr viewB.signatureWideHtml "data-bp-external-hover-local" do
    throw <| IO.userError s!"Hover ID transfer aliased local ID 0: A={viewA.signatureWideHtml}, B={viewB.signatureWideHtml}"
  let fullCacheJson := (Lean.toJson files.htmlCache).compress
  -- Verify static link relativization through Verso's page finalizer on BOTH
  -- failed-row `openSourceHref?` and rendered card `origin?.href?` links.
  let failedRootLinkDecl := {
    excDecl with sourceHref? := some "/src/Nat.lean"
  }
  let okRootLinkDecl := {
    checkedDecl with sourceHref? := some "/src/Nat.lean"
  }
  let failedStaticHtml := Informal.ExternalCode.renderCachedOccurrenceHtml failedRootLinkDecl none
  let okStaticHtml := Informal.ExternalCode.renderCachedOccurrenceHtml okRootLinkDecl canonicalCacheEntry.externalDeclView?
  let failedRelRoot := (Verso.Genre.Manual.Html.relativize #[] failedStaticHtml).render
  let failedRelSub := (Verso.Genre.Manual.Html.relativize #["ch1"] failedStaticHtml).render
  let okRelRoot := (Verso.Genre.Manual.Html.relativize #[] okStaticHtml).render
  let okRelSub := (Verso.Genre.Manual.Html.relativize #["ch1"] okStaticHtml).render
  unless hasSubstr failedRelRoot "href=\"src/Nat.lean\"" &&
      !hasSubstr failedRelRoot "href=\"/src/Nat.lean\"" &&
      hasSubstr failedRelSub "href=\"../src/Nat.lean\"" &&
      hasSubstr okRelRoot "href=\"src/Nat.lean\"" &&
      !hasSubstr okRelRoot "href=\"/src/Nat.lean\"" &&
      hasSubstr okRelSub "href=\"../src/Nat.lean\"" do
    throw <| IO.userError s!"Verso relativize did not rewrite external-decl links:\nfailedRoot={failedRelRoot}\nfailedSub={failedRelSub}\nokRoot={okRelRoot}\nokSub={okRelSub}"
  -- Verify Lean `FromJson` enforces mutually exclusive cache entry shapes and
  -- accepts missing/renderError occurrences without an `externalDeclView`.
  let validOkOccJson := Lean.toJson checkedOcc
  let validMissingOccJson := Lean.toJson missingOcc
  let validExcOccJson := Lean.toJson excOcc
  let validViewJson := Lean.toJson sectionView
  let rejectLeanEntry (label : String) (j : Lean.Json) : IO Unit := do
    if (Lean.fromJson? (α := PreviewManifest.HtmlCache.Entry) j).isOk then
      throw <| IO.userError s!"Lean HtmlCache.Entry decoder unexpectedly accepted invalid case: {label}"
  let dropJsonField (j : Lean.Json) (field : String) : Lean.Json :=
    match j with
    | .obj kvs => .obj (kvs.erase field)
    | other => other
  let viewNoSectionsJson := dropJsonField validViewJson "sections"
  let occNoPanelTextJson := dropJsonField validOkOccJson "panelText"
  let occNoAdoptedJson := dropJsonField validOkOccJson "adoptedDocstring"
  rejectLeanEntry "whitespace-only html" <|
    Lean.Json.mkObj [("key", Lean.toJson "x"), ("html", Lean.toJson "   ")]
  rejectLeanEntry "null html" <|
    Lean.Json.mkObj [("key", Lean.toJson "x"), ("html", .null)]
  rejectLeanEntry "both html and defaultOccurrence" <|
    Lean.Json.mkObj [("key", Lean.toJson "x"), ("html", Lean.toJson "<p>hi</p>"), ("defaultOccurrence", validMissingOccJson)]
  rejectLeanEntry "both html and externalDeclView" <|
    Lean.Json.mkObj [("key", Lean.toJson "x"), ("html", Lean.toJson "<p>hi</p>"), ("externalDeclView", validViewJson)]
  rejectLeanEntry "ok with empty externalDeclView" <|
    Lean.Json.mkObj [("key", Lean.toJson "x"), ("defaultOccurrence", validOkOccJson), ("externalDeclView", Lean.Json.mkObj [])]
  rejectLeanEntry "ok with array externalDeclView" <|
    Lean.Json.mkObj [("key", Lean.toJson "x"), ("defaultOccurrence", validOkOccJson), ("externalDeclView", Lean.Json.arr #[])]
  rejectLeanEntry "ok without externalDeclView" <|
    Lean.Json.mkObj [("key", Lean.toJson "x"), ("defaultOccurrence", validOkOccJson)]
  rejectLeanEntry "ok with view missing sections" <|
    Lean.Json.mkObj [("key", Lean.toJson "x"), ("defaultOccurrence", validOkOccJson), ("externalDeclView", viewNoSectionsJson)]
  rejectLeanEntry "ok with occurrence missing panelText" <|
    Lean.Json.mkObj [("key", Lean.toJson "x"), ("defaultOccurrence", occNoPanelTextJson), ("externalDeclView", validViewJson)]
  rejectLeanEntry "ok with occurrence missing adoptedDocstring" <|
    Lean.Json.mkObj [("key", Lean.toJson "x"), ("defaultOccurrence", occNoAdoptedJson), ("externalDeclView", validViewJson)]
  rejectLeanEntry "externalDeclView without defaultOccurrence" <|
    Lean.Json.mkObj [("key", Lean.toJson "x"), ("externalDeclView", validViewJson)]
  rejectLeanEntry "whitespace-only html" <|
    Lean.Json.mkObj [("key", Lean.toJson "x"), ("html", Lean.toJson " ")]
  rejectLeanEntry "null html alongside structured entry" <|
    Lean.Json.mkObj [("key", Lean.toJson "x"), ("html", Lean.Json.null), ("defaultOccurrence", validOkOccJson), ("externalDeclView", validViewJson)]
  let dropJsonField (j : Lean.Json) (field : String) : Lean.Json :=
    match j with
    | .obj kvs => .obj (kvs.erase field)
    | other => other
  rejectLeanEntry "ok with view missing sections" <|
    Lean.Json.mkObj [("key", Lean.toJson "x"), ("defaultOccurrence", validOkOccJson), ("externalDeclView", dropJsonField validViewJson "sections")]
  rejectLeanEntry "ok with occurrence missing panelText" <|
    Lean.Json.mkObj [("key", Lean.toJson "x"), ("defaultOccurrence", dropJsonField validOkOccJson "panelText"), ("externalDeclView", validViewJson)]
  rejectLeanEntry "ok with occurrence missing adoptedDocstring" <|
    Lean.Json.mkObj [("key", Lean.toJson "x"), ("defaultOccurrence", dropJsonField validOkOccJson "adoptedDocstring"), ("externalDeclView", validViewJson)]
  let setJsonField (j : Lean.Json) (field : String) (v : Lean.Json) : Lean.Json :=
    match j with
    | .obj kvs => .obj (kvs.insert field v)
    | other => other
  rejectLeanEntry "missing with null origin" <|
    Lean.Json.mkObj [("key", Lean.toJson "n"), ("defaultOccurrence", setJsonField validMissingOccJson "origin" Lean.Json.null)]
  rejectLeanEntry "ok with null renderError" <|
    Lean.Json.mkObj [("key", Lean.toJson "n"), ("defaultOccurrence", setJsonField validOkOccJson "renderError" Lean.Json.null), ("externalDeclView", validViewJson)]
  rejectLeanEntry "ok with null openSourceHref" <|
    Lean.Json.mkObj [("key", Lean.toJson "n"), ("defaultOccurrence", setJsonField validOkOccJson "openSourceHref" Lean.Json.null), ("externalDeclView", validViewJson)]
  rejectLeanEntry "ok with null origin.href" <|
    Lean.Json.mkObj [("key", Lean.toJson "n"),
      ("defaultOccurrence", setJsonField validOkOccJson "origin" (Lean.Json.mkObj [("origin", Lean.toJson "source"), ("text", Lean.toJson "a.lean"), ("href", Lean.Json.null)])),
      ("externalDeclView", validViewJson)]
  rejectLeanEntry "ok with null externalDeclView.docstring" <|
    Lean.Json.mkObj [("key", Lean.toJson "n"), ("defaultOccurrence", validOkOccJson), ("externalDeclView", setJsonField validViewJson "docstring" Lean.Json.null)]
  for (label, occJ) in #[("missing without view", validMissingOccJson), ("renderError without view", validExcOccJson)] do
    match Lean.fromJson? (α := PreviewManifest.HtmlCache.Entry)
        (Lean.Json.mkObj [("key", Lean.toJson "x"), ("defaultOccurrence", occJ)]) with
    | .ok decoded =>
      unless decoded.hasBody && !decoded.renderedHtml.isEmpty do
        throw <| IO.userError s!"Lean decoded {label} but hasBody/renderedHtml failed"
    | .error err =>
      throw <| IO.userError s!"Lean rejected valid {label}: {err}"
  -- Verify present-but-empty optional strings (`origin.href? := some ""`, `renderError? := some ""`,
  -- `openSourceHref? := some ""`) and quote/angle escaping produce byte-for-byte Lean/Node parity.
  let emptyOriginHrefOcc : Informal.ExternalDeclOccurrenceView := {
    checkedOcc with
    badge := { checkedOcc.badge with title := "it's \"ok\" & <fine>" }
    origin? := some { origin := "source", text := "a'b\"c.lean", href? := some "" }
  }
  let emptyErrOcc : Informal.ExternalDeclOccurrenceView := {
    excOcc with
    renderError? := some ""
    openSourceHref? := some ""
  }
  let leanEmptyOriginHrefHtml :=
    VersoBlueprint.Runtime.ExternalDeclView.renderDeclListHtml
      #[VersoBlueprint.Runtime.ExternalDeclView.renderDeclRowHtml emptyOriginHrefOcc canonicalCacheEntry.externalDeclView?]
  let leanEmptyErrHtml :=
    VersoBlueprint.Runtime.ExternalDeclView.renderDeclListHtml
      #[VersoBlueprint.Runtime.ExternalDeclView.renderDeclRowHtml emptyErrOcc none]
  let jsCheck := s!"
import assert from 'node:assert/strict';
import \{ resolveBlueprintPreview } from './src/VersoBlueprint/Commands/preview-runtime-render.mjs';
import \{ decodeBlueprintHtmlCache } from './src/VersoBlueprint/Commands/preview-runtime-data.mjs';
import \{ renderExternalDeclListHtml, renderExternalDeclRowHtml } from './src/VersoBlueprint/Commands/preview-runtime-base.mjs';
const canonicalKey = {(Lean.toJson codeKey).compress};
const canonicalEntry = {canonicalCacheEntryJson};
assert.equal(canonicalEntry.html, undefined);
const decodedMap = decodeBlueprintHtmlCache({fullCacheJson});
assert.ok(decodedMap.has(canonicalKey));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'bad' }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'x', html: '   ' }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'x', html: null }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'x', html: '<p>hi</p>', defaultOccurrence: {validMissingOccJson.compress} }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'x', html: '<p>hi</p>', externalDeclView: {validViewJson.compress} }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'x', defaultOccurrence: \{ kind: 'ok' }, externalDeclView: \{} }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'x', defaultOccurrence: {validOkOccJson.compress}, externalDeclView: \{} }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'x', defaultOccurrence: {validOkOccJson.compress}, externalDeclView: [] }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'x', defaultOccurrence: {validOkOccJson.compress} }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'x', defaultOccurrence: {validOkOccJson.compress}, externalDeclView: {viewNoSectionsJson.compress} }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'x', defaultOccurrence: {occNoPanelTextJson.compress}, externalDeclView: {validViewJson.compress} }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'x', defaultOccurrence: {occNoAdoptedJson.compress}, externalDeclView: {validViewJson.compress} }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'x', defaultOccurrence: \{ ...{validMissingOccJson.compress}, origin: null } }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'x', externalDeclView: {validViewJson.compress} }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'x', html: ' ' }] }));
const baseOkOcc = {validOkOccJson.compress};
const baseView = {validViewJson.compress};
const viewNoSections = \{ ...baseView }; delete viewNoSections.sections;
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'x', defaultOccurrence: baseOkOcc, externalDeclView: viewNoSections }] }));
const occNoPanelText = \{ ...baseOkOcc }; delete occNoPanelText.panelText;
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'x', defaultOccurrence: occNoPanelText, externalDeclView: baseView }] }));
const occNoAdopted = \{ ...baseOkOcc }; delete occNoAdopted.adoptedDocstring;
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'x', defaultOccurrence: occNoAdopted, externalDeclView: baseView }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'n', html: null, defaultOccurrence: baseOkOcc, externalDeclView: baseView }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'n', defaultOccurrence: \{ ...{validMissingOccJson.compress}, origin: null } }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'n', defaultOccurrence: \{ ...baseOkOcc, renderError: null }, externalDeclView: baseView }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'n', defaultOccurrence: \{ ...baseOkOcc, openSourceHref: null }, externalDeclView: baseView }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'n', defaultOccurrence: \{ ...baseOkOcc, origin: \{ origin: 'source', text: 'a.lean', href: null } }, externalDeclView: baseView }] }));
assert.throws(() => decodeBlueprintHtmlCache(\{ entries: [\{ key: 'n', defaultOccurrence: baseOkOcc, externalDeclView: \{ ...baseView, docstring: null } }] }));
const missingOnlyMap = decodeBlueprintHtmlCache(\{ entries: [\{ key: 'm', defaultOccurrence: {validMissingOccJson.compress} }] });
assert.ok(missingOnlyMap.has('m'));
const errOnlyMap = decodeBlueprintHtmlCache(\{ entries: [\{ key: 'e', defaultOccurrence: {validExcOccJson.compress} }] });
assert.ok(errOnlyMap.has('e'));
const runCase = async (occObj, cacheEntry = canonicalEntry, declLabel = 'List.map', includeCodeCache = true) => \{
  const facetEntry = \{
    key: 'facet--statement',
    targetKind: 'block',
    codeOnlyPreview: true,
    leanCodePreviewKeys: [canonicalKey],
    externalDeclOccurrences: [[declLabel, occObj]]
  };
  const codeEntry = \{ key: canonicalKey, targetKind: 'leanDecl', label: declLabel };
  const dataApi = \{
    loadManifestEntry: async (k) => k === facetEntry.key ? facetEntry : (k === canonicalKey ? codeEntry : null),
    loadHtmlCacheEntry: async (k) => k === facetEntry.key ? \{ html: '<!--inert-->' } : (k === canonicalKey && includeCodeCache ? cacheEntry : null),
    readHtmlCacheStatus: () => (\{ state: 'ready' }),
    manifestDiagnosticHtml: () => '',
    htmlCacheDiagnosticHtml: () => '<p>missing-cache</p>'
  };
  return resolveBlueprintPreview(facetEntry.key, \{ dataApi });
};
const checkedRes = await runCase({(Lean.toJson checkedOcc).compress});
assert.equal(checkedRes.ok, true);
assert.equal(checkedRes.html, {(Lean.toJson leanCheckedHtml).compress});
const uncheckedRes = await runCase({(Lean.toJson uncheckedOcc).compress});
assert.equal(uncheckedRes.ok, true);
assert.equal(uncheckedRes.html, {(Lean.toJson leanUncheckedHtml).compress});
const missingRes = await runCase({(Lean.toJson missingOcc).compress});
assert.equal(missingRes.ok, true);
assert.equal(missingRes.html, {(Lean.toJson leanMissingHtml).compress});
const unavailRes = await runCase({(Lean.toJson unavailOcc).compress});
assert.equal(unavailRes.ok, true);
assert.ok(unavailRes.html.includes('Render failed: module unavailable for List.map'));
const errorRes = await runCase({(Lean.toJson excOcc).compress});
assert.equal(errorRes.ok, true);
assert.equal(errorRes.html, {(Lean.toJson leanExcHtml).compress});
const stageCacheEntry = \{ key: canonicalKey, defaultOccurrence: {(Lean.toJson stagePlainOcc).compress}, externalDeclView: {(Lean.toJson sectionView).compress} };
const stagePlainRes = await runCase({(Lean.toJson stagePlainOcc).compress}, stageCacheEntry, 'Parity.Stage');
assert.equal(stagePlainRes.ok, true);
assert.equal(stagePlainRes.html, {(Lean.toJson leanStagePlain).compress});
const stageAdoptedRes = await runCase({(Lean.toJson stageAdoptedOcc).compress}, stageCacheEntry, 'Parity.Stage');
assert.equal(stageAdoptedRes.ok, true);
assert.equal(stageAdoptedRes.html, {(Lean.toJson leanStageAdopted).compress});
const emptyOriginHrefRes = await runCase({(Lean.toJson emptyOriginHrefOcc).compress});
assert.equal(emptyOriginHrefRes.ok, true);
assert.equal(emptyOriginHrefRes.html, {(Lean.toJson leanEmptyOriginHrefHtml).compress});
assert.equal(
  renderExternalDeclListHtml([renderExternalDeclRowHtml({(Lean.toJson emptyErrOcc).compress}, null)]),
  {(Lean.toJson leanEmptyErrHtml).compress}
);
const incompleteCacheRes = await runCase({(Lean.toJson missingOcc).compress}, canonicalEntry, 'List.map', false);
assert.equal(incompleteCacheRes.ok, false);
assert.equal(incompleteCacheRes.reason, 'html-cache-entry-missing');
assert.ok(incompleteCacheRes.diagnosticHtml.includes('missing-cache'));
"
  let jsOut ← IO.Process.output { cmd := "node", args := #["--input-type=module", "--eval", jsCheck] }
  unless jsOut.exitCode == 0 do
    throw <| IO.userError s!"Cross-renderer parity check failed: {jsOut.stderr}"

end CanonicalSpellingFixture

end Verso.VersoBlueprintTests.BlueprintGraft
