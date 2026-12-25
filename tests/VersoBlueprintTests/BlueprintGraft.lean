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

block_extension Block.graftAnchoredFixture where
  traverse := fun _ _ _ => pure none
  toTeX := none
  toHtml := some <| fun _ _ _ _ _ => pure <|
    .element "div" #[("class", "graft_anchored_fixture")] <| .seq #[
      .element "section" #[("id", "canonical-anchor"), ("aria-labelledby", "outside-heading")] <|
        .element "button" #[("aria-controls", "canonical-anchor outside-heading")] (.text "Toggle"),
      .element "label" #[("for", "canonical-anchor")] (.text "Label"),
      .element "a" #[("href", "#canonical-anchor")] (.text "Go to definition")]

open Verso.Doc.Elab in
@[directive]
def graftAnchoredDirective : DirectiveExpanderOf Unit
  | (), _ => ``(Doc.Block.other Block.graftAnchoredFixture #[])

#docs (Genre.Manual) manualGraftAnchoredDoc "Manual Anchored Blueprint Graft" :=
:::::::
::::definition "def:graft.manual.anchored"
:::graftAnchoredDirective
:::
::::

{blueprint_node "def:graft.manual.anchored" -header +compact}
:::::::

#docs (Genre.Manual) manualGraftMarginChaptersDoc "Manual Margin Graft Chapters" :=
:::::::
# Source Chapter

:::definition "def:graft.margin.source"
Statement with a margin note{margin}[A grafted margin note.] in the source chapter.
:::

# Graft Chapter

{blueprint_node "def:graft.margin.source"}
:::::::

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

#test_blueprint "blueprint-grafts"
  manualMultiNodeGraftDoc.toPart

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
      { group? := some facetProjectionGroup
        uses := #[
          facetRelated "def:graft.statement.dep" .statement,
          facetRelated "def:graft.proof.dep" .proof
        ]
        usedBy := #[facetRelated "def:graft.used.by" .statement] }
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
  withCapturedModel fun model => do
    let files ← buildManualPreviewDataFiles manualImpls facetCodeProjectionDoc (model := model)
    let label := Lean.Name.mkSimple "thm:graft.facet.code"
    let statementKey := Informal.PreviewCache.statementKey label
    let proofKey := Informal.PreviewCache.proofKey label
    let some statementEntry := files.manifest.previews.find? (·.key == statementKey)
      | return false
    let some proofEntry := files.manifest.previews.find? (·.key == proofKey)
      | return false
    let ctx ←
      Informal.Graft.RenderContext.ofFiles files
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
    (files : Informal.PreviewManifest.Files)
    (label : String) : IO Html := do
  let node :=
    ({ label, compact := true, showHeader := false } :
      Informal.Graft.BlueprintNodeConfig).toNode
  let ctx ← Informal.Graft.RenderContext.ofFiles files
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
  withCapturedModel fun model => do
    let (html, _st) ← renderManualDocHtmlStringAndState manualImpls manualGraftDoc (model := model)
    pure <|
      hasSubstr html "bp_graft_node" &&
        countSubstr html "Manual graft body." == 2 &&
        countSubstr html "class=\"bp_heading " == 1 &&
        !hasSubstr html "Blueprint node not found"

/-- info: true -/
#guard_msgs in
#eval
  withCapturedModel fun model => do
    let (html, _st) ← renderManualDocHtmlStringAndState manualImpls manualMultiNodeGraftDoc (model := model)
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
  withCapturedModel fun model => do
    let files ← buildManualPreviewDataFiles manualImpls manualMultiNodeGraftDoc (model := model)
    let ctx ← Informal.Graft.RenderContext.ofFiles files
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
  withCapturedModel fun model => do
    let files ← buildManualPreviewDataFiles manualImpls manualMultiNodeGraftDoc (model := model)
    let renderedHtml ← renderAuditNode files "def:graft.manual.left"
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
  withCapturedModel fun model => do
    let files ← buildManualPreviewDataFiles manualImpls manualMultiNodeGraftDoc (model := model)
    let node := graftNode "def:graft.manual.missing"
    let ctx ← Informal.Graft.RenderContext.ofFiles files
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
  withCapturedModel fun model => do
    let logs ← IO.mkRef #[]
    let logError (msg : String) : IO Unit := logs.modify (·.push msg)
    let files ← buildManualPreviewDataFiles manualImpls manualMultiNodeGraftDoc (model := model)
    let node := graftNode "def:graft.manual.left"
    let ctx := Informal.Graft.RenderContext.ofPreviewData? (some files.manifest) (some {}) (logError := logError)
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
#eval withCapturedModel fun model => do
  let (blocks, state) ← traverseManualDocBlocksAndState manualImpls manualMultiNodeGraftDoc (model := model)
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
#eval withCapturedModel fun model => do
  let (blocks, state) ← traverseManualDocBlocksAndState manualImpls facetCodeProjectionDoc (model := model)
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
  -- A required panel with no stored preview at all cannot vanish from the export.
  let .ok withoutPreviews := Lean.fromJson? (α := TraverseState)
    ((Lean.toJson state).setObjVal! "domains"
      (.obj (domains.erase Informal.LeanCodePreviewKey.domainName.toString)))
    | throw <| IO.userError "Could not restore state without Lean-code previews"
  let errors ← IO.mkRef (#[] : Array String)
  let _ ← PreviewManifest.buildPreviewDataFiles manualImpls (fun message => errors.modify (·.push message))
    (PreviewManifest.PreparedPreviewState.prepare withoutPreviews)
  unless (← errors.get).any (fun message =>
      hasSubstr message "thm:graft.facet.code" && hasSubstr message s!"Missing Blueprint Lean-code preview '{key}'") do
    throw <| IO.userError "Export silently dropped a required Lean-code panel"
  -- A required panel filed under its key but naming another preview is reported,
  -- not exported under the other name with the required key silently dropped.
  let some previews := state.domains.get? Informal.LeanCodePreviewKey.domainName
    | throw <| IO.userError "Missing Lean-code preview domain"
  let some stored := previews.objects.get? key
    | throw <| IO.userError "Missing stored inline panel"
  let misfiledObject := { stored with canonicalName := "elsewhere" }
  let misfiledDomain := { previews with objects := previews.objects.insert key misfiledObject }
  let .ok misfiled := Lean.fromJson? (α := TraverseState)
    ((Lean.toJson state).setObjVal! "domains"
      (Lean.toJson (state.domains.insert Informal.LeanCodePreviewKey.domainName misfiledDomain)))
    | throw <| IO.userError "Could not restore state with a misfiled Lean-code panel"
  errors.set #[]
  let _ ← PreviewManifest.buildPreviewDataFiles manualImpls (fun message => errors.modify (·.push message))
    (PreviewManifest.PreparedPreviewState.prepare misfiled)
  unless (← errors.get).any (fun message =>
      hasSubstr message s!"stored under '{key}' but its canonical name is 'elsewhere'") do
    throw <| IO.userError s!"Export accepted a misfiled Lean-code panel: {← errors.get}"
  let (_, externalState) ← traverseManualDocBlocksAndState manualImpls manualMultiNodeGraftDoc (model := model)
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
#eval withCapturedModel fun model => do
  let (blocks, initial) ← traverseManualDocBlocksAndState manualImpls manualMultiNodeGraftDoc (model := model)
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
  let ctx ← Informal.Graft.RenderContext.ofFiles files (manifest := manifest)
  let some cached ← ctx.renderedContent? node entry
    | throw <| IO.userError "Missing manifest-backed graft content"
  let cachedHtml ← Informal.Graft.renderNodeFromManifestCache {} ctx node
  unless cached.codeData.externalChecks == expectedChecks && cached.assessment.any (·.isComplete) &&
      hasSubstr cachedHtml.render headingStatus && hasSubstr cachedHtml.render panelStatus do
    throw <| IO.userError "Manifest-backed graft lost the captured heading or external panel check"
  let missing := { manifest with previews := manifest.previews.filter (·.key != codeKey) }
  let blankCtx ← Informal.Graft.RenderContext.ofFiles files (manifest := missing)
  let some blank ← blankCtx.renderedContent? node entry
    | throw <| IO.userError "Expected the graft body even when its code fragment is blank"
  unless blank.codeBodies.isEmpty && blank.codeData.externalChecks.isEmpty do
    throw <| IO.userError "A blank cached fragment contributed captured declaration checks"

-- Panel identity, rather than rendered text, determines uniqueness. Distinct
-- panels retain their own facts even when they render identical HTML. Empty
-- and Unicode-whitespace-only bodies contribute no facts.
#eval withCapturedModel fun model => do
  let (blocks, initial) ← traverseManualDocBlocksAndState manualImpls manualMultiNodeGraftDoc (model := model)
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
  let mut syntheticDefs : Array CodeDeclData := #[]
  let body : Array (Doc.Block Genre.Manual) := #[.para #[.text "identical-code-panel"]]
  for (blockId, decl, previewBlocks) in #[
      (`firstPanel, `firstPanelDecl, body), (`secondPanel, `secondPanelDecl, body),
      (`emptyPanel, `emptyPanelDecl, #[]),
      (`whitespacePanel, `whitespacePanelDecl, #[blank])] do
    let metadata : InlineCodeData := { blockId, label, declNames := #[decl] }
    syntheticDefs := syntheticDefs.push { kind := .defn, name := decl, provedStatus := .proved }
    state := TraversalIndex.InlineCode.saveData state metadata
    let key := TraversalIndex.LeanCodePreviews.lookupInlineKey blockId
    keys := keys.push key
    let preview := LeanCodePreview.Entry.ofInlineBlocks blockId label previewBlocks
      (.unavailable "synthetic panel identity test")
    state := TraversalIndex.LeanCodePreviews.saveData state key (Lean.toJson preview)
  if let some node := TraversalIndex.Nodes.node? state label then
    state := TraversalIndex.Nodes.saveNode state {
      node with
      literateDeclarations := {
        node.literateDeclarations with
        definedDefs := node.literateDeclarations.definedDefs ++ syntheticDefs } }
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
      hasSubstr rendered "bp_code_panel_decls\"><code>firstPanelDecl</code>, <code>secondPanelDecl</code></span>" do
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
  let context ← Informal.Graft.RenderContext.ofFiles files
  let node := graftNode "def:graft.manual.left"
  let some cached ← context.renderedContent? node duplicateEntry
    | throw <| IO.userError "Missing manifest-backed panel content"
  unless cached.codeBodies.size == 2 &&
      cached.codeData.literateDeclarations.declarations.map (·.name) == #[`firstPanelDecl, `secondPanelDecl] do
    throw <| IO.userError "Manifest-backed panels conflated equal HTML or repeated a preview key"

-- All export adapters share the same checked inputs. A malformed facet gets one
-- diagnostic, and verbose instrumentation cannot affect exported data or errors.
#eval withCapturedModel fun model => do
  let (_, initial) ← traverseManualDocBlocksAndState manualImpls manualMultiNodeGraftDoc (model := model)
  let label := Lean.Name.mkSimple "def:graft.manual.left"
  let key := PreviewCache.statementKey label
  let .ok (some facet) := RenderingResolution.facetByKey? initial key
    | throw <| IO.userError "Missing export-input fixture facet"
  let preview := { facet.preview with
    sourceRef := some {
      document := "missing-document"
      spans := #[{ text := some { path := "paper.tex", startLine := 1, endLine := 1 } }]
    }
  }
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

#eval withCapturedModel fun graftListMapModel => do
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
  unless listMapEntries[0]!.sourceLocation.ok &&
      listMapEntries[0]!.sourceLocation.location.any fun loc =>
        hasSubstr loc.path "Init/" && loc.path.endsWith ".lean" &&
        !Informal.SourcePath.isHostAbsoluteOrFileUri loc.path do
    throw <| IO.userError
      s!"Expected out-of-workspace stdlib declaration `List.map` to publish portable module-relative sourceLocation, got {repr listMapEntries[0]!.sourceLocation}"
  let ctx ← Informal.Graft.RenderContext.ofFiles files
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
  -- Change capture inputs before export so every assertion uses a matching
  -- manifest and cache. The qualified occurrence stays unchanged throughout.
  let .ok shortNode := TraversalIndex.Nodes.required state shortEntry.label
    | throw <| IO.userError "Missing short node"
  let .ok (some facet) := RenderingResolution.facetByKey? state shortKey
    | throw <| IO.userError "Missing short facet"
  let #[shortDecl] := shortNode.externalRefs
    | throw <| IO.userError "Expected one short declaration"
  let exportFacet := fun (decl : Data.ExternalRef) (adopt : Bool) => do
    let node := { shortNode with
      externalRefs := #[decl]
      statementExternalChecks := #[]
      adoptedStatement := if adopt then some { decl := decl.canonical, key := "map" } else none }
    let preview := { facet.preview with
      blocks := if adopt then facet.preview.blocks else #[]
      occurrenceRole := some (if adopt then .adoptedStatement else .authoredStatement) }
    let updated := state.saveDomainObjectData TraversalIndex.Nodes.domainName node.label.toString
      (Lean.toJson node)
    let updated := TraversalIndex.TraversalPreviews.saveData updated shortKey (Lean.toJson preview)
    PreviewManifest.buildPreviewDataFiles manualImpls (fun msg => throw <| IO.userError msg)
      (PreviewManifest.PreparedPreviewState.prepare updated)
  let renderGraft := fun (files : PreviewManifest.Files) (label : String) => do
    let .ok cache := Lean.fromJson? (α := PreviewManifest.HtmlCache.File) (Lean.toJson files.htmlCache)
      | throw <| IO.userError "Cache round trip failed"
    let context ← Informal.Graft.RenderContext.ofFiles files (htmlCache := cache)
    return (← Informal.Graft.renderNodeFromManifestCache {} context (graftNode label)).render
  let failed ← exportFacet { shortDecl with
    renderError? := some (.exception `List.map "facet-only render error"), sourceHref? := some "#failed" } false
  let errGraftStr ← renderGraft failed "def:graft.list_map.short"
  unless hasSubstr errGraftStr "facet-only render error" &&
      hasSubstr errGraftStr "#failed" && hasSubstr errGraftStr "bp_external_decl_render_error" &&
      !hasSubstr errGraftStr "bp_external_decl_line" do
    throw <| IO.userError "Failed facet reused a successful signature or lost its source"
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
  let unchecked ← exportFacet { shortDecl with provedStatus := none, sourceHref? := some "#short" } false
  let checkedGraftStr ← renderGraft unchecked "def:graft.list_map.qualified"
  let uncheckedGraftStr ← renderGraft unchecked "def:graft.list_map.short"
  unless hasSubstr checkedGraftStr "bp_external_decl_header_status bp_external_decl_ok bp_code_link_status_proved" &&
      !hasSubstr checkedGraftStr "#short" && hasSubstr uncheckedGraftStr "#short" &&
      hasSubstr uncheckedGraftStr "bp_external_decl_header_status bp_external_decl_awaiting bp_code_link_status_awaiting" &&
      !hasSubstr uncheckedGraftStr "bp_external_decl_header_status bp_external_decl_ok" do
    throw <| IO.userError "Cache-backed graft inherited another occurrence's badge or source"
  -- Hover IDs are allocated by the native render pass, never by site export.
  let some hovers := ctx.hovers? | throw <| IO.userError "Missing graft hover state"
  let docs := (← hovers.get).dedup.contentId
  let ids := (shortCached.codeBodies[0]!.render.splitOn "data-verso-hover=\"").drop 1
  unless !ids.isEmpty && ids.all (fun suffix =>
      docs.toArray.any fun (id, _) => suffix.startsWith (toString id ++ "\"")) do
    throw <| IO.userError "Declaration panel referenced a hover outside its render pass"
  let adopted ← exportFacet shortDecl true
  let adoptedHtml ← renderGraft adopted "def:graft.list_map.short"
  unless hasSubstr adoptedHtml "bp_external_decl_adopted_note" &&
      !(hasSubstr (← renderGraft adopted "def:graft.list_map.qualified") "bp_external_decl_adopted_note") do
    throw <| IO.userError "Docstring adoption escaped its facet"
  unless shortEntry.panelOverrides?.isNone do
    throw <| IO.userError "A spelling change alone duplicated the canonical fragment"
  -- A same-document graft with an empty ExternalDeclSnippets store must preserve the
  -- synthesized missing-fragment warning in its folded panel title.
  let emptySnippetState := TraversalIndex.ExternalDeclSnippets.install state {}
  let emptyHtmlManual ← renderManualBlocksHtmlWithState blocksA manualImpls emptySnippetState
  let emptyHtmlManualStr := emptyHtmlManual.render
  unless countSubstr emptyHtmlManualStr "render failed for 1 declaration" >= 2 do
    throw <| IO.userError "Same-document graft lost missing-fragment warning in folded panel title"
  -- Check emitted occurrence overrides against native cache lookup. The live
  -- VIR client exercises composition and failure cases in test_vir_client.py.
  let missing ← exportFacet { shortDecl with present := false } false
  let unavailable ← exportFacet { shortDecl with renderError? := some (.moduleUnavailable `List.map) } false
  for (output, expected) in #[
      (unchecked, "bp_code_link_status_awaiting"), (missing, "declaration not found"),
      (unavailable, "module unavailable for List.map"), (failed, "facet-only render error")] do
    let some preview := output.manifest.findEntry? shortKey
      | throw <| IO.userError "Missing code-only preview"
    let some #[(key, row)] := preview.panelOverrides?
      | throw <| IO.userError "Expected one sparse occurrence change"
    unless preview.codeOnlyPreview && preview.declPopupItems.isEmpty && key == codeKey &&
        (output.htmlCache.index.findEntry? shortKey).isNone &&
        (output.htmlCache.index.findEntry? codeKey).isNone do
      throw <| IO.userError "A declaration was stored twice"
    let some canonical := output.manifest.findEntry? codeKey
      | throw <| IO.userError "Missing canonical panel"
    let some decl := preview.declarationFor? canonical | throw <| IO.userError "Missing occurrence"
    let context ← Graft.RenderContext.ofFiles output
    unless row == ExternalCode.resolveDeclRow context.snippets.locator? decl
        (Inline := VersoBlueprint.ChunkLocator) do
      throw <| IO.userError "Occurrence row disagrees with its declaration"
    let .ok #[(_, body)] ← context.codeHtmlEntries preview | throw <| IO.userError "Missing replayed panel"
    unless hasSubstr body expected do
      throw <| IO.userError s!"Replayed declaration lost '{expected}'"

end CanonicalSpellingFixture

-- Native full code-only grafts must not silently render a truncated group when
-- bypassing PreviewArtifactIndex, while compact grafts, prose grafts, mixed
-- valid groups, and low-level cache collectors keep their semantics.
#eval show IO Unit from do
  let groupLabel := Lean.Name.mkSimple "code_only_group"
  let proseLabel := Lean.Name.mkSimple "prose_with_code"
  let groupKey := PreviewCache.statementKey groupLabel
  let proseKey := PreviewCache.statementKey proseLabel
  let inlineKey := "Informal.LeanCodePreview.inline.group"
  let declKey := "Informal.LeanCodePreview.Group.secondDecl"
  let blank := String.ofList [Char.ofNat 0xFEFF, Char.ofNat 0x00A0]
  let groupEntry : PreviewManifest.Entry := {
    (default : PreviewManifest.Entry) with
    label := groupLabel
    key := groupKey
    targetKind := .block
    facet := .statement
    title := "Code-only group"
    codeOnlyPreview := true
    leanCodePreviewKeys := #[inlineKey, declKey]
  }
  let proseEntry : PreviewManifest.Entry := {
    (default : PreviewManifest.Entry) with
    label := proseLabel
    key := proseKey
    targetKind := .block
    facet := .statement
    title := "Prose with code"
    codeOnlyPreview := false
    leanCodePreviewKeys := #[inlineKey, declKey]
  }
  let inlineEntry : PreviewManifest.Entry := {
    (default : PreviewManifest.Entry) with
    label := Lean.Name.mkSimple "inline.group"
    key := inlineKey
    targetKind := .inlineLeanCode
    facet := .statement
    title := "Inline group code"
  }
  let declEntry : PreviewManifest.Entry := {
    (default : PreviewManifest.Entry) with
    label := `Group.secondDecl
    key := declKey
    targetKind := .leanDecl
    facet := .statement
    title := "Group.secondDecl"
  }
  let manifest : PreviewManifest.File := {
    previews := #[groupEntry, proseEntry, inlineEntry, declEntry]
  }
  let fullCache : PreviewManifest.HtmlCache.File := {
    entries := #[
      { key := proseKey, html := "<p>Prose body.</p>" },
      { key := inlineKey, html := "<pre>inline-first</pre>" },
      { key := declKey, html := "<pre>decl-second</pre>" }
    ]
  }
  let fullNode := ({ label := "code_only_group" } : Informal.Graft.BlueprintNodeConfig).toNode
  let compactNode := ({ label := "code_only_group", compact := true } : Informal.Graft.BlueprintNodeConfig).toNode
  let proseNode := ({ label := "prose_with_code" } : Informal.Graft.BlueprintNodeConfig).toNode

  -- Valid mixed code-only group succeeds with both panels in order.
  let logs ← IO.mkRef (#[] : Array String)
  let logError (msg : String) : IO Unit := logs.modify (·.push msg)
  let validCtx := Informal.Graft.RenderContext.ofPreviewData? (some manifest) (some fullCache) (logError := logError)
  let some validContent ← validCtx.renderedContent? fullNode groupEntry
    | throw <| IO.userError "Valid mixed code-only group was rejected"
  unless validContent.body.render.isEmpty && validContent.codeBodies.size == 2 &&
      validContent.codeBodies[0]!.render == "<pre>inline-first</pre>" &&
      validContent.codeBodies[1]!.render == "<pre>decl-second</pre>" &&
      (← logs.get).isEmpty do
    throw <| IO.userError "Valid mixed code-only group lost panels or logged unexpected errors"
  let validRendered := (← Informal.Graft.renderNodeFromManifestCache {} validCtx fullNode).render
  unless hasSubstr validRendered "inline-first" &&
      hasSubstr validRendered "decl-second" &&
      !hasSubstr validRendered "Blueprint code-only group incomplete" do
    throw <| IO.userError s!"Valid mixed code-only graft failed to render both panels: {validRendered}"

  let repeated := { groupEntry with leanCodePreviewKeys := #[declKey, inlineKey, declKey] }
  let panels ← IO.ofExcept (← validCtx.codeHtmlEntries repeated)
  unless panels.map Prod.fst == #[declKey, inlineKey] do
    throw <| IO.userError "Group panels must follow first-occurrence order"
  for invalid in #[groupKey, proseKey, "unknown", "  "] do
    let broken := { groupEntry with leanCodePreviewKeys := #[inlineKey, invalid] }
    if (← validCtx.codeHtmlEntries broken).isOk then
      throw <| IO.userError s!"Code group accepted invalid member {invalid}"

  -- The collector and the full graft both reject a partial code-only preview.
  let missingSecondCache : PreviewManifest.HtmlCache.File := {
    fullCache with
    entries := fullCache.entries.filter (·.key != declKey)
  }
  logs.set #[]
  let missingCtx :=
    Informal.Graft.RenderContext.ofPreviewData? (some manifest) (some missingSecondCache) (logError := logError)
  let .error reason ← missingCtx.codeHtmlEntries groupEntry
    | throw <| IO.userError "Panel collection returned an incomplete code-only group"
  unless hasSubstr reason declKey do
    throw <| IO.userError s!"Missing panel diagnostic omitted its key: {reason}"
  let .none ← missingCtx.renderedContent? fullNode groupEntry
    | throw <| IO.userError "Full code-only graft silently truncated a missing member"
  let missingLogs ← logs.get
  unless missingLogs.any (fun msg =>
      hasSubstr msg groupKey && hasSubstr msg declKey && hasSubstr msg "missing from HTML cache") do
    throw <| IO.userError s!"Missing-member graft log omitted parent or member key: {missingLogs}"
  logs.set #[]
  let missingRendered := (← Informal.Graft.renderNodeFromManifestCache {} missingCtx fullNode).render
  unless hasSubstr missingRendered "Blueprint code-only group incomplete" &&
      hasSubstr missingRendered groupKey &&
      hasSubstr missingRendered declKey &&
      hasSubstr missingRendered "missing from HTML cache" &&
      !hasSubstr missingRendered "inline-first" do
    throw <| IO.userError s!"Missing-member graft diagnostic was misleading or partial: {missingRendered}"

  -- An absent typed body cannot be replaced by a fragment with the same key.
  let typedInline := { inlineEntry with declPopupItems := #[.inlineCode {
    chunkName := "inline.json", revision := "v1", recordKey := inlineKey }] }
  let typedManifest := { manifest with previews := #[groupEntry, typedInline, declEntry] }
  let typedCtx := Informal.Graft.RenderContext.ofPreviewData? (some typedManifest) (some fullCache) (logError := logError)
  let typedRendered := (← Informal.Graft.renderNodeFromManifestCache {} typedCtx fullNode).render
  unless hasSubstr typedRendered inlineKey && hasSubstr typedRendered "unavailable typed code panel" &&
      !hasSubstr typedRendered "HTML cache" && !hasSubstr typedRendered "inline-first" do
    throw <| IO.userError s!"Unavailable typed panel used the fragment path: {typedRendered}"

  -- Compact graft and prose graft on the same cache remain valid.
  logs.set #[]
  let some compactContent ← missingCtx.renderedContent? compactNode groupEntry
    | throw <| IO.userError "Compact code-only graft was rejected"
  unless compactContent.body.render.isEmpty && compactContent.codeBodies.isEmpty && (← logs.get).isEmpty do
    throw <| IO.userError "Compact code-only graft kept code panels or logged an error"
  let compactRendered := (← Informal.Graft.renderNodeFromManifestCache {} missingCtx compactNode).render
  unless !hasSubstr compactRendered "Blueprint code-only group incomplete" do
    throw <| IO.userError s!"Compact graft rendered an unexpected group error: {compactRendered}"
  logs.set #[]
  let some proseContent ← missingCtx.renderedContent? proseNode proseEntry
    | throw <| IO.userError "Prose graft was rejected when a code member was missing"
  unless proseContent.codeBodies.size == 1 && (← logs.get).isEmpty do
    throw <| IO.userError "Prose graft changed behavior when a code member was missing"
  let proseRendered := (← Informal.Graft.renderNodeFromManifestCache {} missingCtx proseNode).render
  unless hasSubstr proseRendered "Prose body." &&
      hasSubstr proseRendered "inline-first" &&
      !hasSubstr proseRendered "Blueprint code-only group incomplete" do
    throw <| IO.userError s!"Prose graft failed to preserve prose and available code: {proseRendered}"

  -- Blank second member and blank code override are also rejected specifically.
  let blankSecondCache : PreviewManifest.HtmlCache.File := {
    fullCache with
    entries := fullCache.entries.map fun e =>
      if e.key == declKey then { e with html := blank } else e
  }
  logs.set #[]
  let blankCtx :=
    Informal.Graft.RenderContext.ofPreviewData? (some manifest) (some blankSecondCache) (logError := logError)
  let .none ← blankCtx.renderedContent? fullNode groupEntry
    | throw <| IO.userError "Full code-only graft silently truncated a blank member"
  let blankRendered := (← Informal.Graft.renderNodeFromManifestCache {} blankCtx fullNode).render
  unless hasSubstr blankRendered "Blueprint code-only group incomplete" &&
      hasSubstr blankRendered groupKey &&
      hasSubstr blankRendered declKey &&
      hasSubstr blankRendered "blank in HTML cache" &&
      !hasSubstr blankRendered "inline-first" do
    throw <| IO.userError s!"Blank-member graft diagnostic was misleading or partial: {blankRendered}"

  let emptyKeysManifest : PreviewManifest.File := {
    previews := #[{ groupEntry with leanCodePreviewKeys := #[] }, proseEntry, inlineEntry, declEntry]
  }
  let emptyKeysCtx :=
    Informal.Graft.RenderContext.ofPreviewData? (some emptyKeysManifest) (some fullCache) (logError := logError)
  let emptyKeysRendered :=
    (← Informal.Graft.renderNodeFromManifestCache {} emptyKeysCtx fullNode).render
  unless hasSubstr emptyKeysRendered "Blueprint code-only group incomplete" &&
      hasSubstr emptyKeysRendered groupKey &&
      hasSubstr emptyKeysRendered "no Lean code preview keys" do
    throw <| IO.userError s!"Empty-keys code-only graft diagnostic was missing: {emptyKeysRendered}"

-- Grafted copies of a Manual block must scope duplicated element IDs and
-- internal ID references (including popovertarget, aria-details, and
-- ASCII-whitespace-separated ARIA lists) while preserving canonical hrefs and
-- external ID references.
#eval withCapturedModel fun model => do
  let sample : Html :=
    .element "div" #[] <| .seq #[
      .element "section" #[("id", "item-1"), ("aria-labelledby", "item-1\texternal-title")] <|
        .element "button" #[
          ("aria-controls", "item-1\n\texternal-title"),
          ("aria-details", "item-1 external-note"),
          ("popovertarget", "item-1")] (.text "Toggle"),
      .element "button" #[("popovertarget", "external-popover")] (.text "External"),
      .element "label" #[("for", "item-1")] (.text "Label"),
      .element "a" #[("href", "#item-1")] (.text "Link")]
  let scopedHtml := (VersoBlueprint.Html.scopeIds "bp-graft-9" sample).render
  unless hasSubstr scopedHtml "id=\"bp-graft-9-item-1\"" &&
      !hasSubstr scopedHtml "id=\"item-1\"" &&
      hasSubstr scopedHtml "for=\"bp-graft-9-item-1\"" &&
      hasSubstr scopedHtml "aria-labelledby=\"bp-graft-9-item-1\texternal-title\"" &&
      hasSubstr scopedHtml "aria-controls=\"bp-graft-9-item-1\n\texternal-title\"" &&
      hasSubstr scopedHtml "aria-details=\"bp-graft-9-item-1 external-note\"" &&
      hasSubstr scopedHtml "popovertarget=\"bp-graft-9-item-1\"" &&
      hasSubstr scopedHtml "popovertarget=\"external-popover\"" &&
      hasSubstr scopedHtml "href=\"#item-1\"" do
    throw <| IO.userError s!"Unexpected scoped HTML: {scopedHtml}"
  let (blocks, state) ← traverseManualDocBlocksAndState manualImpls manualGraftAnchoredDoc (model := model)
  let rendered := (← renderManualBlocksHtmlWithState blocks manualImpls state).render
  unless (rendered.splitOn "id=\"canonical-anchor\"").length == 2 &&
      (rendered.splitOn "href=\"#canonical-anchor\"").length == 3 &&
      hasSubstr rendered "id=\"bp-graft-" &&
      hasSubstr rendered "-canonical-anchor\"" &&
      hasSubstr rendered "for=\"bp-graft-" &&
      hasSubstr rendered "aria-labelledby=\"outside-heading\"" do
    throw <| IO.userError s!"Grafted copy duplicated canonical IDs or altered href targets: {rendered}"

-- Two-chapter margin-note graft regression: a {margin}[...] note authored in
-- one chapter and grafted into a second chapter must rewrite id, popovertarget,
-- and aria-details consistently in the grafted chapter while leaving the source
-- chapter's canonical margin note intact.
#eval show Lean.Elab.Term.TermElabM Unit from do
  let capture ← Informal.captureBlueprint
  liftM (m := IO) do
  let pid ← IO.Process.getPID
  let stamp ← IO.monoNanosNow
  let outDir : System.FilePath := s!"/tmp/vbp-graft-margin-test-{pid}-{stamp}"
  try
    let config : Verso.Genre.Manual.RenderConfig := {
      destination := outDir, emitHtmlSingle := .no, features := {} }
    let (output, code) ← IO.FS.withIsolatedStreams <|
      Informal.PreviewManifest.blueprintMainWithPreviewData
        capture manualGraftMarginChaptersDoc.toPart [] manualImpls (config := config)
    unless code == 0 do
      throw <| IO.userError s!"Failed to render two-chapter margin graft fixture: {output}"
    let sourceHtml ← IO.FS.readFile (outDir / "html-multi" / "Source-Chapter" / "index.html")
    let graftHtml ← IO.FS.readFile (outDir / "html-multi" / "Graft-Chapter" / "index.html")
    let extractAttr (needle html : String) : Option String :=
      match html.splitOn needle with
      | _ :: rest :: _ => (rest.splitOn "\"").head?
      | _ => none
    let some sourceTarget := extractAttr "popovertarget=\"" sourceHtml
      | throw <| IO.userError s!"Missing canonical margin popovertarget in Source-Chapter:\n{sourceHtml}"
    unless !sourceTarget.startsWith "bp-graft-" &&
        hasSubstr sourceHtml s!"id=\"{sourceTarget}\"" &&
        hasSubstr sourceHtml s!"aria-details=\"{sourceTarget}\"" do
      throw <| IO.userError s!"Canonical margin note attributes mismatched ({sourceTarget})"
    let some graftTarget := extractAttr "popovertarget=\"" graftHtml
      | throw <| IO.userError s!"Missing grafted margin popovertarget in Graft-Chapter:\n{graftHtml}"
    unless graftTarget.startsWith "bp-graft-" &&
        graftTarget.endsWith s!"-{sourceTarget}" &&
        hasSubstr graftHtml s!"id=\"{graftTarget}\"" &&
        hasSubstr graftHtml s!"aria-details=\"{graftTarget}\"" &&
        !hasSubstr graftHtml s!"id=\"{sourceTarget}\"" &&
        !hasSubstr graftHtml s!"popovertarget=\"{sourceTarget}\"" &&
        !hasSubstr graftHtml s!"aria-details=\"{sourceTarget}\"" do
      throw <| IO.userError s!"Grafted margin note attributes did not match scoped ID ({graftTarget} vs {sourceTarget})"
  finally
    try IO.FS.removeDirAll outDir catch _ => pure ()

end Verso.VersoBlueprintTests.BlueprintGraft
