import VersoBlueprint.PreviewManifest

namespace Verso.VersoBlueprintTests.BlueprintPreviewSchema

open Lean
open Informal.PreviewManifest

private def stringSchema (schema : Json) : Bool :=
  (schema.getObjValAs? String "type" |>.toOption) == some "string"

private def stringSchemaHasMinLengthOne (schema : Json) : Bool :=
  stringSchema schema && (schema.getObjValAs? Nat "minLength" |>.toOption) == some 1

private def integerSchema (schema : Json) : Bool :=
  (schema.getObjValAs? String "type" |>.toOption) == some "integer"

private def nonNegativeIntegerSchema (schema : Json) : Bool :=
  integerSchema schema && (schema.getObjValAs? Nat "minimum" |>.toOption) == some 0

private def refSchema (expected : String) (schema : Json) : Bool :=
  (schema.getObjValAs? String "$ref" |>.toOption) == some expected

private def arrayOfRef (expected : String) (schema : Json) : Bool :=
  (schema.getObjValAs? String "type" |>.toOption) == some "array" &&
    (schema.getObjVal? "items").toOption.any (refSchema expected)

private def schemaHasValueNull (valueSchema : Json → Bool) (schema : Json) : Bool :=
  match schema.getObjValAs? (Array Json) "anyOf" with
  | .error _ => false
  | .ok schemas =>
      schemas.any valueSchema &&
        schemas.any (fun schema =>
          (schema.getObjValAs? String "type" |>.toOption) == some "null")

private def schemaHasStringNull : Json → Bool := schemaHasValueNull stringSchema

private def schemaHasNonEmptyStringNull : Json → Bool :=
  schemaHasValueNull stringSchemaHasMinLengthOne

private def schemaHasIntegerNull : Json → Bool := schemaHasValueNull integerSchema

private def schemaHasRefNull (expected : String) : Json → Bool :=
  schemaHasValueNull (refSchema expected)

/-- Check required properties with structure- and field-specific failure messages. -/
private def checkObjectSchema (name : String) (fields : Array (String × (Json → Bool)))
    (absent : Array String := #[]) : IO Unit := do
  let .ok defs := schemaJson.getObjVal? "$defs"
    | throw <| IO.userError "Schema is missing $defs"
  let .ok schema := defs.getObjVal? name
    | throw <| IO.userError s!"Missing schema: {name}"
  let .ok propertiesJson := schema.getObjVal? "properties"
    | throw <| IO.userError s!"{name}: missing properties"
  let .ok properties := propertiesJson.getObj?
    | throw <| IO.userError s!"{name}: properties is not an object"
  let .ok required := schema.getObjValAs? (Array String) "required"
    | throw <| IO.userError s!"{name}: missing or invalid required fields"
  for (field, predicate) in fields do
    unless required.contains field do
      throw <| IO.userError s!"{name}.{field}: not required"
    unless (properties.get? field).any predicate do
      throw <| IO.userError s!"{name}.{field}: missing or unexpected property schema"
  for field in absent do
    if properties.contains field || required.contains field then
      throw <| IO.userError s!"{name}.{field}: obsolete field still present"

/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    let schema := schemaJson
    let defs? := Json.getObjVal? schema "$defs"
    let rootRef? := Json.getObjVal? schema "$ref"
    pure <| Id.run do
      let Except.ok defsJson := defs? | return false
      let Except.ok defs := defsJson.getObj? | return false
      let Except.ok rootRefJson := rootRef? | return false
      let Except.ok rootRef := fromJson? (α := String) rootRefJson | return false
      let some fileSchema := defs.get? "Informal.PreviewManifest.File" | return false
      let some entrySchema := defs.get? "Informal.PreviewManifest.Entry" | return false
      let Except.ok filePropsJson := Json.getObjVal? fileSchema "properties" | return false
      let Except.ok fileProps := filePropsJson.getObj? | return false
      let Except.ok entryPropsJson := Json.getObjVal? entrySchema "properties" | return false
      let Except.ok entryProps := entryPropsJson.getObj? | return false
      let fileRequired? := do
        let requiredJson ← fileSchema.getObjVal? "required" |>.toOption
        fromJson? (α := Array String) requiredJson |>.toOption
      let entryRequired? := do
        let requiredJson ← entrySchema.getObjVal? "required" |>.toOption
        fromJson? (α := Array String) requiredJson |>.toOption
      let some relatedEntrySchema := defs.get? "Informal.PreviewManifest.RelatedEntry" | return false
      let some graphNodeSchema := defs.get? "Informal.Graph.NodeData" | return false
      let schemaText := schema.compress
      let previewKeySchemaHasNonEmptyStringNull (schema : Json) : Bool :=
        match Json.getObjVal? schema "properties" with
        | Except.error _ => false
        | Except.ok propsJson =>
            match propsJson.getObj? with
            | Except.error _ => false
            | Except.ok props =>
                match props.get? "previewKey" with
                | none => false
                | some previewKeyJson => schemaHasNonEmptyStringNull previewKeyJson
      let internalSchemaDesc? := do
        let internalSchemaJson ← fileProps.get? "vbpInternalSchemaVersion"
        internalSchemaJson.getObjValAs? String "description" |>.toOption
      let proofUsesDesc? := do
        let proofUsesJson ← entryProps.get? "proofUses"
        proofUsesJson.getObjValAs? String "description" |>.toOption
      let useRefProps? := do
        let useRefJson ← defs.get? "Informal.Data.UseRef"
        let useRefPropsJson ← useRefJson.getObjVal? "properties" |>.toOption
        useRefPropsJson.getObj? |>.toOption
      let leanCodePreviewKeysDesc? := do
        let leanCodePreviewKeysJson ← entryProps.get? "leanCodePreviewKeys"
        leanCodePreviewKeysJson.getObjValAs? String "description" |>.toOption
      let foldCodeBlockDesc? := do
        let foldCodeBlockJson ← entryProps.get? "foldCodeBlock"
        foldCodeBlockJson.getObjValAs? String "description" |>.toOption
      let foldProofBlockDesc? := do
        let foldProofBlockJson ← entryProps.get? "foldProofBlock"
        foldProofBlockJson.getObjValAs? String "description" |>.toOption
      let sourceLocationDesc? := do
        let sourceLocationJson ← entryProps.get? "sourceLocation"
        sourceLocationJson.getObjValAs? String "description" |>.toOption
      let kindDesc? := do
        let kindJson ← entryProps.get? "kind"
        kindJson.getObjValAs? String "description" |>.toOption
      let labelDesc? := do
        let labelJson ← entryProps.get? "label"
        labelJson.getObjValAs? String "description" |>.toOption
      let authoredLabelDesc? := do
        let authoredLabelJson ← entryProps.get? "authoredLabel"
        authoredLabelJson.getObjValAs? String "description" |>.toOption
      let some fileRequired := fileRequired? | return false
      let some entryRequired := entryRequired? | return false
      let some useRefProps := useRefProps? | return false
      let displayCaptionDesc? := do
        let displayCaptionJson ← entryProps.get? "displayCaption"
        displayCaptionJson.getObjValAs? String "description" |>.toOption
      let entryKindText := (defs.get? "Informal.PreviewManifest.EntryKind").map (·.compress) |>.getD ""
      let nodeRowProps? := do
        let nodeRowSchema ← defs.get? "Informal.PreviewManifest.NodeRow"
        let propsJson ← nodeRowSchema.getObjVal? "properties" |>.toOption
        propsJson.getObj? |>.toOption
      let nodeRowHasRealizations := nodeRowProps?.any (·.contains "realizations")
      rootRef == "#/$defs/Informal.PreviewManifest.File" &&
        !fileProps.contains "version" &&
        !fileProps.contains "schemaVersion" &&
        !fileProps.contains "traverseState" &&
        fileProps.contains "vbpInternalSchemaVersion" &&
        fileRequired.contains manifestInternalSchemaVersionField &&
        manifestInternalSchemaVersion == 35 &&
        fileProps.contains "nodes" && fileProps.contains "completion" &&
        nodeRowProps?.any (·.contains "completion") &&
        fileProps.contains "frontier" && fileRequired.contains "frontier" &&
        nodeRowHasRealizations &&
        fileProps.contains "previews" &&
        fileProps.contains "groups" &&
        fileProps.contains "sourceDocuments" &&
        fileProps.contains "texPrelude" &&
        defs.contains "VersoBlueprint.DeclSnippet.DeclSnippetLocator" &&
        entryProps.contains "key" &&
        entryProps.contains "targetKind" &&
        entryProps.contains "label" &&
        entryProps.contains "authoredLabel" &&
        entryProps.contains "facet" &&
        entryProps.contains "kind" &&
        entryProps.contains "title" &&
        entryProps.contains "displayCaption" &&
        entryProps.contains "displayLabel" &&
        entryProps.contains "href" &&
        entryProps.contains "sourceLocation" &&
        entryRequired.contains "sourceLocation" &&
        entryProps.contains "parent" &&
        entryProps.contains "parentTitle" &&
        entryProps.contains "statementUses" &&
        entryProps.contains "proofUses" &&
        !entryProps.contains "statementDeps" &&
        !entryProps.contains "proofDeps" &&
        useRefProps.contains "label" &&
        useRefProps.contains "origin" &&
        useRefProps.contains "intent" &&
        !useRefProps.contains "intents" &&
        entryProps.contains "leanCodePreviewKeys" &&
        entryProps.contains "codeData" &&
        !entryProps.contains "declSnippet" &&
        entryRequired.contains "declPopupItems" &&
        (entryProps.get? "declPopupItems").any (arrayOfRef "#/$defs/VersoBlueprint.DeclSnippet.DeclPopupItem") &&
        entryProps.contains "foldProofBlock" &&
        entryProps.contains "foldCodeBlock" &&
        entryProps.contains "externalMarkup" &&
        entryProps.contains "sources" &&
        !entryProps.contains "assessment" &&
        !entryProps.contains "source" &&
        !entryProps.contains "blocks" &&
        !entryProps.contains "leanCode" &&
        entryProps.contains "uses" &&
        entryProps.contains "usedBy" &&
        !entryProps.contains "group" &&
        entryProps.contains "ownerDisplayName" &&
        entryProps.contains "ownerUrl" &&
        entryProps.contains "ownerImageUrl" &&
        entryProps.contains "prUrl" &&
        entryProps.contains "issueUrl" &&
        entryProps.contains "issueNumber" &&
        !entryProps.contains "toBlockMetadata" &&
        entryProps.contains "tags" &&
        entryProps.contains "priority" &&
        entryProps.contains "effort" &&
        !entryProps.contains "html" &&
        labelDesc? == some "Canonical target label: informal label, Lean declaration name, citation label, or external-markup witness label." &&
        authoredLabelDesc? == some "Authored/display label text, preserving string-authored punctuation without pretty-name quoting." &&
        proofUsesDesc? == some "Structured proof use metadata, preserving origin and intent tags." &&
        displayCaptionDesc? == some "Structured heading caption for renderers that need to lay out the title. A\nproof's caption and label name its statement, as in \"Proof of Theorem 1\"." &&
        leanCodePreviewKeysDesc? == some "Manifest/cache-backed preview keys for Lean code previews associated with this entry." &&
        foldProofBlockDesc? ==
          some "Whether the canonical proof shell is collapsed when this is a proof entry." &&
        foldCodeBlockDesc? ==
          some "Whether the associated Lean code panel is collapsed for this canonical traversal entry." &&
        (internalSchemaDesc?.getD "").contains "Internal generated-data schema marker" &&
        sourceLocationDesc? == some "Source location lookup result for this manifest entry." &&
        kindDesc? == some "Kind (definition, proposition, lemma, theorem, corollary)." &&
        !schemaText.contains "Lean `Name`" &&
        entryKindText.contains "inlineLeanCode" &&
        entryKindText.contains "externalMarkup" &&
        previewKeySchemaHasNonEmptyStringNull relatedEntrySchema &&
        (relatedEntrySchema.compress.contains "dependencies") &&
        !(relatedEntrySchema.compress.contains "\"axes\"") &&
        previewKeySchemaHasNonEmptyStringNull graphNodeSchema &&
        defs.contains "Informal.PreviewManifest.EntryKind" &&
        defs.contains "Informal.Data.UseRef" &&
        defs.contains "Informal.Data.UseOrigin" &&
        defs.contains "Informal.Data.UseIntent" &&
        defs.contains "Informal.PreviewManifest.RelatedEntry" &&
        defs.contains "Informal.PreviewManifest.GroupRelation" &&
        defs.contains "Informal.Relation.Dependency" &&
        !defs.contains "Informal.PreviewManifest.RelationAxis" &&
        defs.contains "Informal.Data.ExternalMarkup" &&
        defs.contains "Informal.Data.ExternalMarkupLanguage" &&
        defs.contains "Informal.Data.ExternalMarkupLocation" &&
        defs.contains "Informal.Source.DocumentKind" &&
        defs.contains "Informal.Source.Ref" &&
        defs.contains "Informal.Source.PdfBox" &&
        defs.contains "Informal.Data.SourceLocation" &&
        defs.contains "Informal.Data.SourceLocationResult" &&
        defs.contains "Lean.Lsp.Range" &&
        defs.contains "Lean.Lsp.Position" &&
        defs.contains "Informal.Data.NodeKind" &&
        defs.contains "Informal.PreviewCache.Facet"

#guard_msgs in
#eval checkObjectSchema "Informal.PreviewManifest.File" #[
  ("nodes", arrayOfRef "#/$defs/Informal.PreviewManifest.NodeRow")
]

#guard_msgs in
#eval checkObjectSchema "Informal.Frontier.Snapshot" #[
  ("sourceDiagnostics", arrayOfRef "#/$defs/Informal.Frontier.NodeDiagnostic")
]

#guard_msgs in
#eval checkObjectSchema "Informal.PreviewManifest.NodeRow" #[
  ("label", stringSchema),
  ("primaryKey", schemaHasStringNull),
  ("bodyless", schemaHasRefNull "#/$defs/Informal.PreviewManifest.NodeOccurrenceMetadata"),
  ("assessment", schemaHasRefNull "#/$defs/Informal.Validation.NodeAssessment")
]

private def standingSchema (schema : Json) : Bool :=
  (schema.getObjVal? "enum").toOption == some (toJson Informal.Validation.Standing.all)

#guard_msgs in
#eval checkObjectSchema "Informal.RealizationDisplay.Realization" #[
  ("key", refSchema "#/$defs/Informal.Realizations.RealizationKey"),
  ("standing", standingSchema)
] #["context", "status", "localComplete"]

#guard_msgs in
#eval checkObjectSchema "Informal.RealizationDisplay.RequirementRef" #[
  ("key", refSchema "#/$defs/Informal.Realizations.RequirementKey")
]

#guard_msgs in
#eval checkObjectSchema "Informal.RealizationDisplay.Link" #[
  ("standing", standingSchema),
  ("coverageResult", schemaHasRefNull "#/$defs/Informal.Validation.Status"),
  ("correspondenceResult", schemaHasRefNull "#/$defs/Informal.Validation.Status")
] #["correspondenceComplete", "blockedByCount", "reviewOutOfDate"]

#guard_msgs in
#eval checkObjectSchema "Informal.Graph.NodeData" #[
  ("actionableStage", schemaHasStringNull)
] #["assessment"]

#guard_msgs in
#eval checkObjectSchema "Informal.Validation.NodeAssessment" #[
  ("statement", schemaHasValueNull standingSchema),
  ("implementation", schemaHasValueNull standingSchema),
  ("proof", schemaHasValueNull standingSchema),
  ("axiomLike", fun schema => (schema.getObjValAs? String "type").toOption == some "boolean")
]

/-- info: true -/
#guard_msgs in
#eval show Bool from Id.run do
  let assessment : Informal.Validation.NodeAssessment := {}
  let decode := fromJson? (α := Informal.Validation.NodeAssessment)
  let .ok fields := (toJson assessment).getObj? | return false
  let roundTrip (value : Informal.Validation.NodeAssessment) :=
    (decode (toJson value)).toOption == some value
  let proofOnly := { assessment with proof := some .complete }
  let (statement, proof) := Informal.Graph.statusesForAssessment proofOnly none
  let legacy := Json.mkObj ((["hasNative" ++ "Declarations", "hasAxiom" ++ "Like",
    "nativeStatement" ++ "Complete", "hasNativeBody" ++ "Requirement", "nativeBody" ++ "Complete",
    "proofRole" ++ "Complete", "required" ++ "Complete", "selectedLeanUse" ++ "Count",
    "statementDependencies" ++ "Complete", "proofDependencies" ++ "Complete"]).map (·, .null))
  return fields.size == 4 &&
    ["statement", "implementation", "proof"].all (fun role => fields.get? role == some .null) &&
    roundTrip assessment && roundTrip proofOnly &&
    Informal.Validation.Standing.all.all (fun value =>
      roundTrip { assessment with statement := some value, implementation := some value, proof := some value }) &&
    statement == .blocked && proof == .formalized &&
    (Informal.Graph.statusCoherenceError? statement proof none).isNone &&
    fields.toList.all (fun (key, _) => !(decode (.obj (fields.erase key))).isOk) &&
    !(decode (.obj (fields.insert "details" .null))).isOk &&
    !(decode (.obj ((fields.erase "proof").insert "unexpected" .null))).isOk &&
    !(decode (.obj (fields.insert "proof" (.str "invalid-standing")))).isOk &&
    !(decode legacy).isOk

#guard_msgs in
#eval checkObjectSchema "Informal.Graph.GraphData" #[
  ("legends", arrayOfRef "#/$defs/Informal.Graph.Legend")
]

/-- info: true -/
#guard_msgs in
#eval
  let visual : Informal.Graph.NodeVisual := { fillcolor := "#fff" }
  let encoded := toJson visual
  !(encoded.getObjVal? "gradientangle").isOk && !(encoded.getObjVal? "tooltip").isOk

/-- info: true -/
#guard_msgs in
#eval
  let node : Informal.Graph.NodeData := {
    label := `legend, title := "Legend", displayLabel := "Legend"
    visual := { fillcolor := "#fff", color := "#000" }
    statementStatus := .formalized, proofStatus := .none }
  let model : Informal.Graph.GraphModel := { nodes := #[node] }
  let ordinary : Informal.Graph.GraphModel := { nodes := #[{ node with
    statementStatus := .unassessed, proofStatus := .unassessed }] }
  let graph := model.finish "legend" {}
  model.legends == graph.legends && ordinary.legends == graph.legends &&
    graph.legends == #[Informal.Graph.GraphModel.fullLegend] &&
    (fromJson? (α := Informal.Graph.GraphData) (toJson graph)).isOk &&
    match (toJson graph).getObj? with
    | .error _ => false
    | .ok fields =>
      let forged := Json.obj (fields.insert "legends" (.arr #[]))
      let extraWarning := match fields.get? "nodes" with
        | some (.arr #[.obj nodeFields]) =>
          let warnings := Json.mkObj [("unknownRef", .bool false), ("futureWarning", .bool true)]
          Json.obj (fields.insert "nodes" (.arr #[.obj (nodeFields.insert "warnings" warnings)]))
        | _ => .null
      !(fromJson? (α := Informal.Graph.GraphData) forged).isOk &&
        !(fromJson? (α := Informal.Graph.GraphData) extraWarning).isOk &&
        !(fromJson? (α := Informal.Graph.WarningFlags)
          (Json.mkObj [("unknownRef", .bool false), ("futureWarning", .bool true)])).isOk

#guard_msgs in
#eval checkObjectSchema "Informal.Source.Document" #[
  ("id", stringSchema),
  ("title", stringSchema),
  ("kind", refSchema "#/$defs/Informal.Source.DocumentKind"),
  ("pdf", schemaHasStringNull),
  ("pageRoot", schemaHasStringNull),
  ("imageRoot", schemaHasStringNull),
  ("textRoot", schemaHasStringNull),
  ("textUrl", schemaHasStringNull)
] #["toDocumentMetadata"]

#guard_msgs in
#eval checkObjectSchema "Informal.Source.Span" #[
  ("page", schemaHasStringNull),
  ("anchor", schemaHasStringNull),
  ("citation", schemaHasStringNull),
  ("text", schemaHasRefNull "#/$defs/Informal.Source.TextRange"),
  ("pdf", schemaHasRefNull "#/$defs/Informal.Source.PdfSpan")
]

#guard_msgs in
#eval checkObjectSchema "Informal.Source.TextRange" #[
  ("path", stringSchema),
  ("startLine", integerSchema),
  ("endLine", integerSchema),
  ("startCharacter", schemaHasIntegerNull),
  ("endCharacter", schemaHasIntegerNull)
]

#guard_msgs in
#eval checkObjectSchema "Informal.Source.PdfSpan" #[
  ("path", stringSchema),
  ("image", schemaHasStringNull),
  ("box", schemaHasRefNull "#/$defs/Informal.Source.PdfBox")
]

private def expectManifestError (message : String) (action : IO Unit) : IO Unit := do
  let error? ← try
    action
    pure none
  catch error =>
    pure (some error.toString)
  unless error?.any (·.contains message) do
    throw <| IO.userError s!"Expected manifest error '{message}', got {error?}"

-- A non-unassessed custom graph node gets a catalog row even without a site
-- occurrence. Its assessment comes from captured state when available.
#eval show IO Unit from do
  let customAssessment : Informal.Validation.NodeAssessment := {
    statement := some .complete, proof := some .unfinished }
  let (statementStatus, proofStatus) := Informal.Graph.statusesForAssessment customAssessment (some "proof")
  let customModel : Informal.Graph.GraphModel := {
    nodes := #[
      {
        label := `custom_assessed
        title := "Custom Assessed Node"
        displayLabel := "Custom 1"
        parent := some `custom_demo_group
        href := some "https://example.invalid/custom"
        visual := { fillcolor := "#fff", color := "#000" }
        statementStatus
        proofStatus
        actionableStage := some "proof"
      },
      {
        label := `custom_unresolved
        title := "Custom Unresolved Endpoint"
        displayLabel := "Missing 1"
        visual := { fillcolor := "#fff", color := "#000" }
        warnings := { unknownRef := true }
      },
      {
        label := `custom_prose
        title := "Custom Prose Node"
        displayLabel := "Prose 1"
        href := some "https://example.invalid/prose"
        visual := { fillcolor := "#fff" }
      }
    ]
    groupMetadata := #[{
      label := `custom_demo_group
      title := "Custom Demo Group"
      declared := true
    }]
  }
  let initial : Verso.Genre.Manual.TraverseState := Verso.Genre.Manual.TraverseState.initialize {}
  let (graphId, state) := (Verso.Genre.Manual.freshId (m := StateM Verso.Genre.Manual.TraverseState)).run initial
  let state := Informal.GraphApi.saveData state graphId (some customModel) {}
  let files ← buildPreviewDataFiles {} (fun msg => throw <| IO.userError msg)
    (PreparedPreviewState.prepare state)
  let some graph := files.manifest.graphs[0]?
    | throw <| IO.userError "Expected finalized custom graph in manifest"
  let some graphAssessed := graph.nodes.find? (·.label == `custom_assessed)
    | throw <| IO.userError "Expected assessed node in finalized custom graph"
  unless graphAssessed.statementStatus == .formalized && graphAssessed.proofStatus == .incomplete &&
      graphAssessed.actionableStage == some "proof" && !((toJson graphAssessed).getObjVal? "assessment").isOk do
    throw <| IO.userError "Expected finalized statuses and actionable stage on the custom graph node"
  let some catalogRow := files.manifest.index.nodesByLabel.get? `custom_assessed
    | throw <| IO.userError "Expected custom-graph assessed node to be preserved in manifest.nodes"
  unless catalogRow.assessment.isNone do
    throw <| IO.userError "Synthetic custom graph status must not fabricate a captured assessment"
  let some bodyless := catalogRow.bodyless
    | throw <| IO.userError "Expected bodyless metadata for custom-graph assessed node"
  let some group := files.manifest.groups.find? (·.label == `custom_demo_group)
    | throw <| IO.userError "Expected manifest.groups to include parent group of custom-graph assessed node"
  unless bodyless.parent == some `custom_demo_group &&
      bodyless.parentTitle == some "Custom Demo Group" &&
      group.title == "Custom Demo Group" &&
      group.entries.any (·.label == `custom_assessed) do
    throw <| IO.userError "Custom-graph grouped node metadata and manifest.groups disagreed"
  if files.manifest.index.nodesByLabel.contains `custom_unresolved then
    throw <| IO.userError "Unexpected manifest.nodes row for unassessed unresolved endpoint"
  let realization : Informal.Realizations.RealizationKey := ⟨`custom_assessed, `example, `lean, `proof⟩
  let declaration : Informal.Realizations.ObjectKey := ⟨⟨some `lean, `example⟩, "r3Good"⟩
  let statement := { realization with role := `statement }
  let completed : Informal.Frontier.RequirementRow := {
    key := ⟨.declaration statement declaration, `statement⟩, prerequisites := #[],
    status := .complete, ordinaryNative := true }
  let requirement : Informal.Frontier.RequirementRow := {
    key := ⟨.declaration realization declaration, `proof⟩, prerequisites := #[completed.key],
    status := .pending, ordinaryNative := true }
  let action : Informal.Frontier.ActionRow := { action := .finishNative requirement.key, anchors := #[realization] }
  let unfinished : Informal.Frontier.OpenRealization := { key := realization, status := .pending }
  let frontier : Informal.Frontier.Snapshot := {
    requirements := #[completed, requirement], actions := #[action], openRealizations? := some #[unfinished] }
  let completion : Informal.Realizations.Assessment.Completion.Progress :=
    { blueprint := ⟨1, 2⟩, nodes := ⟨0, 1⟩, unassessedNodes := 1 }
  let capturedState := state
    |> (Informal.TraversalIndex.RenderOverviews.saveData · `frontier frontier)
    |> (Informal.TraversalIndex.RenderOverviews.saveData · `completion (some completion))
    |> (Informal.TraversalIndex.Nodes.saveNode · {
      label := `custom_assessed, parent := some `custom_demo_group, assessment := some customAssessment
      completion := some ⟨1, 2⟩
      realizations := { realizations := #[{
        key := realization, system := some `lean, slug := "lean.proof", language := "lean",
        project := "example", role := "proof", declarations := #[declaration.native], standing := .unfinished }] } })
    |> (Informal.TraversalIndex.Nodes.saveNode · { label := `custom_prose, assessment := some {}, completion := some {} })
  let captured ← buildPreviewDataFiles {} (fun msg => throw <| IO.userError msg)
    (PreparedPreviewState.prepare capturedState)
  let readyModel : Informal.Graph.GraphModel := { customModel with nodes := customModel.nodes.map fun node =>
    if node.label == `custom_assessed then
      { node with statementStatus := .ready, proofStatus := .none, actionableStage := some "statement" }
    else node }
  let readyState := Informal.GraphApi.saveData capturedState graphId (some readyModel) {}
  let graphKey := Informal.GraphApi.cacheKey graphId
  expectManifestError s!"between captured assessment for custom_assessed and graph '{graphKey}'" do
    discard <| buildPreviewDataFiles {} (fun msg => throw <| IO.userError msg)
      (PreparedPreviewState.prepare readyState)
  let incoherentModel : Informal.Graph.GraphModel := { readyModel with nodes := readyModel.nodes.map fun node =>
    if node.label == `custom_assessed then
      { node with actionableStage := some "proof", statementStatus := .formalized } else node }
  let incoherentState := Informal.GraphApi.saveData state graphId (some incoherentModel) {}
  expectManifestError s!"graph '{graphKey}', node custom_assessed: actionable proof requires an incomplete proof" do
    discard <| buildPreviewDataFiles {} (fun msg => throw <| IO.userError msg)
      (PreparedPreviewState.prepare incoherentState)
  IO.FS.withTempDir fun dir => do
    let path := dir / "test-manifest.json"
    let readFixture (manifest : File) : IO File := do
      IO.FS.writeFile path (toJson manifest).compress
      readFile path
    discard <| readFixture files.manifest
    let primary : Entry := {
      key := "informal:custom_assessed:statement", label := `custom_assessed,
      targetKind := .block, facet := .statement, title := "Rendered node" }
    let rendered := { files.manifest with
      previews := #[primary], nodes := collectNodeRows #[primary] (fun _ => none) }
    expectManifestError "graph occurrence has assessed status for uncaptured site node custom_assessed" do
      discard <| readFixture rendered
    let loaded ← readFixture captured.manifest
    unless (loaded.index.nodesByLabel.get? `custom_assessed).any (fun row =>
        row.realizations.realizations.any (·.key == realization)) do
      throw <| IO.userError "Round-tripped manifest lost the graph-only node's captured realization"
    let proseAxiom := { captured.manifest with nodes := captured.manifest.nodes.map fun row =>
      if row.label == `custom_prose then { row with assessment := some { axiomLike := true } } else row }
    expectManifestError "prose-only node custom_prose cannot set axiomLike" do
      discard <| readFixture proseAxiom
    let helper := { realization with node := `offsite_helper }
    let helperKey := { requirement.key with subject := .declaration helper declaration }
    let withHelper := { frontier with
      requirements := frontier.requirements.push { requirement with key := helperKey }
      actions := frontier.actions.push { action := .finishNative helperKey, anchors := #[helper] } }
    let setAssessment (assessment : Option Informal.Validation.NodeAssessment) :=
      captured.manifest.nodes.map fun row =>
        if row.label == realization.node then { row with assessment } else row
    let withFrontier (replacement : Informal.Frontier.Snapshot) := { captured.manifest with frontier := replacement }
    let alternative := { realization with origin := `editorial, role := `implementation }
    let alternativeKey : Informal.Realizations.RequirementKey := ⟨.declaration alternative declaration, `implementation⟩
    let withAlternative (frontier : Informal.Frontier.Snapshot) : Informal.Frontier.Snapshot :=
      { frontier with
        requirements := frontier.requirements.push { requirement with key := alternativeKey, ordinaryNative := false }
        actions := frontier.actions.push { action := .finishNative alternativeKey, anchors := #[alternative] } }
    let blocked := { customAssessment with proof := some .waiting }
    let blockedFrontier := { frontier with
      requirements := #[completed, { requirement with status := .blocked }], actions := #[] }
    let sibling := { statement with origin := `sibling }
    let siblingDecl := { declaration with context := ⟨some `lean, `sibling⟩, native := "siblingLemma" }
    let siblingKey : Informal.Realizations.RequirementKey := ⟨.declaration sibling siblingDecl, `statement⟩
    let statementAction : Informal.Frontier.ActionRow := { action := .finishNative siblingKey, anchors := #[sibling] }
    let siblingRequirement := { completed with key := siblingKey, status := .pending }
    let siblingActions := { frontier with
      requirements := frontier.requirements.push siblingRequirement
      actions := #[statementAction, action] }
    let siblingAssessment := { customAssessment with statement := some .unfinished, proof := some .waiting }
    discard <| readFixture {
      withFrontier {
        requirements := #[completed, siblingRequirement], actions := #[statementAction]
        openRealizations? := some #[{ unfinished with key := sibling }, { unfinished with status := .blocked }] } with
      nodes := (setAssessment (some siblingAssessment)).map fun row =>
        if row.label == sibling.node then { row with completion := some ⟨0, 2⟩ } else row
      completion := some { completion with blueprint := ⟨0, 2⟩ }
      graphs := #[] }
    for graphs in #[#[], captured.manifest.graphs] do
      for read in #[readFile, readFileWithoutGraphs] do
        let readFixture (manifest : File) := do
          IO.FS.writeFile path (toJson { manifest with graphs }).compress
          read path
        let loaded ← readFixture (withFrontier withHelper)
        unless !loaded.index.nodesByLabel.contains helper.node &&
            loaded.frontier.actions.any (·.action == .finishNative helperKey) do
          throw <| IO.userError "Manifest dropped a pending off-site native action"
        let badRole := { requirement.key with name := `statement }
        let noDecl := { requirement.key with subject := .realization realization }
        for (invalid, diagnostic) in #[
            (withFrontier { frontier with openRealizations? := none }, "disagree with blueprint completion"),
            (withFrontier { frontier with openRealizations? := some #[unfinished, unfinished] },
              "duplicate outstanding request"),
            (withFrontier { frontier with openRealizations? := some #[{ unfinished with status := .complete }] },
              "Completed or duplicate outstanding request"),
            (withFrontier { frontier with openRealizations? := some #[{ unfinished with key := helper }] },
              "disagree with completion for custom_assessed"),
            (withFrontier { frontier with requirements := #[completed, { requirement with status := .complete }] },
              "requires an existing pending requirement"),
            (withFrontier { frontier with requirements := #[completed] }, "requires an existing pending requirement"),
            (withFrontier { frontier with requirements := frontier.requirements.push requirement },
              "duplicate frontier requirement"),
            (withFrontier { frontier with actions := frontier.actions.push action },
              "duplicate finishNative action for requirement"),
            (withFrontier { frontier with actions := #[] },
              "missing finishNative action for pending ordinary requirement"),
            (withFrontier { withHelper with actions := frontier.actions },
              s!"missing finishNative action for pending ordinary requirement: {(toJson helperKey).compress}"),
            (withFrontier { frontier with requirements := #[completed,
                { requirement with prerequisites := requirement.prerequisites.push requirement.key }] },
              "prerequisite cycle"),
            (withFrontier { frontier with requirements := #[
                { completed with prerequisites := #[requirement.key] }, requirement] },
              "prerequisite cycle"),
            (withFrontier { frontier with requirements := #[
                { completed with prerequisites := #[completed.key] }, requirement] },
              "prerequisite cycle"),
            (withFrontier { frontier with requirements := #[requirement] },
              "requires completed prerequisite"),
            (withFrontier { frontier with requirements := #[{ completed with status := .blocked }, requirement] },
              "requires completed prerequisite"),
            (withFrontier { frontier with actions := #[{ action with anchors := #[helper] }] },
              "lacks its declaration's realization anchor"),
            (withFrontier { frontier with actions := #[{ action with action := .finishNative badRole }] },
              "must match its declaration's native role"),
            (withFrontier { frontier with actions := #[{ action with action := .finishNative noDecl }] },
              "must name a declaration requirement"),
            ({ captured.manifest with nodes := setAssessment (some {}) },
              "requires an unfinished native assessment"),
            ({ captured.manifest with nodes := setAssessment none },
              "requires an unfinished native assessment"),
            ({ captured.manifest with nodes := setAssessment (some { customAssessment with proof := some .complete }) },
              "requires an unfinished native assessment"),
            (withFrontier (withAlternative frontier), "pending requirement for an ordinary native declaration"),
            ({ withFrontier (withAlternative blockedFrontier) with nodes := setAssessment (some blocked) },
              "pending requirement for an ordinary native declaration"),
            ({ withFrontier siblingActions with nodes := setAssessment (some siblingAssessment) },
              "finishNative proof action disagrees with the native assessment")] do
          expectManifestError diagnostic (discard <| readFixture invalid)
    expectManifestError "graph occurrence disagrees with the node assessment or frontier for custom_assessed" do
      discard <| readFixture { captured.manifest with frontier := {} }
    unless (loaded.index.nodesByLabel.get? `custom_assessed).bind (·.assessment) == some customAssessment do
      throw <| IO.userError "Round-tripped manifest lost the captured custom-graph assessment"
    unless (loaded.index.nodesByLabel.get? `custom_prose).any (fun row =>
        row.assessment == some {} && row.bodyless.isSome) do
      throw <| IO.userError "Round-tripped manifest lost the graph-only captured prose row"
    expectManifestError "assessed graph node custom_assessed is missing from the manifest node catalog" do
      discard <| readFixture { files.manifest with nodes := #[] }
    let matching ← IO.ofExcept <| Informal.GraphApi.finishData state "matching-status" customModel {}
    let agreed ← readFixture { files.manifest with graphs := #[graph, matching] }
    unless agreed.graphs.size == 2 do throw <| IO.userError "Expected both agreeing graph occurrences"
    let readyGraph ← IO.ofExcept <| Informal.GraphApi.finishData state "ready-status" readyModel {}
    for graphs in #[#[graph, readyGraph], #[readyGraph, graph]] do
      expectManifestError "conflicting graph status for custom_assessed" do
        discard <| readFixture { files.manifest with graphs }
  -- Matching graph status tuples share a catalog row. Conflicts name both occurrences.
  let (secondGraphId, stateSame) :=
    (Verso.Genre.Manual.freshId (m := StateM Verso.Genre.Manual.TraverseState)).run state
  let stateSame := Informal.GraphApi.saveData stateSame secondGraphId (some customModel) {}
  let sameErrorsRef ← IO.mkRef (#[] : Array String)
  let sameFiles ← buildPreviewDataFiles {} (fun msg => sameErrorsRef.modify (·.push msg))
    (PreparedPreviewState.prepare stateSame)
  unless (← sameErrorsRef.get).isEmpty && sameFiles.manifest.nodes.size == 1 do
    throw <| IO.userError "Identical custom graph statuses should share one catalog row without error"
  let conflictingModel : Informal.Graph.GraphModel := {
    customModel with
    nodes := customModel.nodes.map fun n =>
      if n.label == `custom_assessed then { n with actionableStage := none } else n
  }
  let stateConflict := Informal.GraphApi.saveData state secondGraphId (some conflictingModel) {}
  let conflictErrorsRef ← IO.mkRef (#[] : Array String)
  discard <| buildPreviewDataFiles {} (fun msg => conflictErrorsRef.modify (·.push msg))
    (PreparedPreviewState.prepare stateConflict)
  let conflictErrors ← conflictErrorsRef.get
  unless conflictErrors.any fun err =>
      err.contains "conflicting graph status for custom_assessed" &&
      err.contains (Informal.GraphApi.cacheKey graphId) &&
      err.contains (Informal.GraphApi.cacheKey secondGraphId) do
    throw <| IO.userError s!"Expected conflict diagnostic for shared custom-graph label, got: {conflictErrors}"
  -- An unassessed first occurrence must also trigger a conflict.
  let unassessedModel : Informal.Graph.GraphModel := {
    nodes := #[{
      label := `custom_assessed
      title := "Unassessed First"
      displayLabel := "Unassessed"
      visual := { fillcolor := "#fff", color := "#000" }
      warnings := { unknownRef := true }
    }]
  }
  let stateUnassessedFirst :=
    Informal.GraphApi.saveData
      (Informal.GraphApi.saveData initial graphId (some unassessedModel) {})
      secondGraphId (some customModel) {}
  let unassessedConflictRef ← IO.mkRef (#[] : Array String)
  discard <| buildPreviewDataFiles {} (fun msg => unassessedConflictRef.modify (·.push msg))
    (PreparedPreviewState.prepare stateUnassessedFirst)
  let unassessedConflicts ← unassessedConflictRef.get
  unless unassessedConflicts.any fun err =>
      err.contains "conflicting graph status for custom_assessed" &&
      err.contains (Informal.GraphApi.cacheKey graphId) &&
      err.contains (Informal.GraphApi.cacheKey secondGraphId) do
    throw <| IO.userError s!"Unassessed-first conflict was missed: {unassessedConflicts}"
  -- Declared custom group metadata supersedes an earlier undeclared fallback
  -- across custom graphs.
  let fallbackGroupModel : Informal.Graph.GraphModel := {
    nodes := #[{
      label := `fallback_member
      title := "Fallback Member"
      displayLabel := "Fallback"
      parent := some `custom_demo_group
      href := some "https://example.invalid/fallback"
      visual := { fillcolor := "#fff", color := "#000" }
      statementStatus
      proofStatus
      actionableStage := some "proof"
    }]
    groupMetadata := #[{
      label := `custom_demo_group
      title := "custom_demo_group"
      declared := false
    }]
  }
  let stateFallbackFirst :=
    Informal.GraphApi.saveData
      (Informal.GraphApi.saveData initial graphId (some fallbackGroupModel) {})
      secondGraphId (some customModel) {}
  let mergedGroupFiles ← buildPreviewDataFiles {} (fun msg => throw <| IO.userError msg)
    (PreparedPreviewState.prepare stateFallbackFirst)
  let some mergedGroup := mergedGroupFiles.manifest.groups.find? (·.label == `custom_demo_group)
    | throw <| IO.userError "Missing merged custom_demo_group"
  let some fallbackRow := mergedGroupFiles.manifest.index.nodesByLabel.get? `fallback_member
    | throw <| IO.userError "Missing fallback_member row"
  unless mergedGroup.declared && mergedGroup.title == "Custom Demo Group" &&
      fallbackRow.bodyless.bind (·.parentTitle) == some "Custom Demo Group" &&
      mergedGroup.entries.any (·.label == `fallback_member) &&
      mergedGroup.entries.any (·.label == `custom_assessed) do
    throw <| IO.userError "Declared custom group metadata did not supersede undeclared fallback"
  -- Real page generators (`blueprintMain` and `blueprintMainWithPreviewData`)
  -- with their normal loggers must reject incoherent custom-graph tuples before
  -- serializing `<script class="bp-graph-data">` or `blueprint-manifest.json`,
  -- while accepting the coherent `(ready, none, "statement")` control.
  let mkSingleGraphDoc (model : Informal.Graph.GraphModel) : Verso.Doc.Part Verso.Genre.Manual := {
    title := #[.text "Custom Graph Coherence"]
    titleString := "Custom Graph Coherence"
    metadata := none
    content := #[.other (Informal.Commands.Block.graph { graphModel := some model }) #[]]
    subParts := #[]
  }
  let impls : Verso.Genre.Manual.ExtensionImpls := extension_impls%
  let emptyRenderModel : Informal.RenderModel := {}
  IO.FS.withTempDir fun root => do
    let mkCfg (subdir : String) : Verso.Genre.Manual.RenderConfig := {
      destination := root / subdir
      emitTeX := false
      emitHtmlSingle := .immediately
      emitHtmlMulti := .no
    }
    -- 1. Incoherent tuple `(ready, none, "proof")`: both generators fail and omit the graph.
    let badDoc := mkSingleGraphDoc incoherentModel
    let plainBadCfg := mkCfg "plain-bad"
    let (plainBadOut, plainBadCode) ← IO.FS.withIsolatedStreams <|
      blueprintMain badDoc (extensionImpls := impls) (options := []) (config := plainBadCfg)
        (model := emptyRenderModel)
    unless plainBadCode != 0 &&
        plainBadOut.contains "graph '" &&
        plainBadOut.contains "custom_assessed" &&
        plainBadOut.contains "actionable proof requires an incomplete proof" do
      throw <| IO.userError
        s!"Plain blueprintMain failed to reject incoherent graph: code={plainBadCode}, out={plainBadOut}"
    let plainBadHtml ← IO.FS.readFile (plainBadCfg.destination / "html-single" / "index.html")
    if plainBadHtml.contains "bp-graph-data" then
      throw <| IO.userError "Plain blueprintMain serialized a rejected incoherent graph into HTML"
    let previewBadCfg := mkCfg "preview-bad"
    let (previewBadOut, previewBadCode) ← IO.FS.withIsolatedStreams <|
      blueprintMainWithPreviewData badDoc ["--external-markup-render", "none"] impls
        (config := previewBadCfg) (model := emptyRenderModel)
    unless previewBadCode != 0 &&
        previewBadOut.contains "graph '" &&
        previewBadOut.contains "custom_assessed" &&
        previewBadOut.contains "actionable proof requires an incomplete proof" do
      throw <| IO.userError
        s!"Preview blueprintMainWithPreviewData failed to reject incoherent graph: code={previewBadCode}, out={previewBadOut}"
    let previewBadHtml ← IO.FS.readFile (previewBadCfg.destination / "html-single" / "index.html")
    if previewBadHtml.contains "bp-graph-data" then
      throw <| IO.userError "Preview blueprintMainWithPreviewData serialized a rejected incoherent graph into HTML"
    let previewBadManifest ← readFile (previewBadCfg.destination / "html-single" / "-verso-data" / manifestFilename)
    unless previewBadManifest.graphs.isEmpty do
      throw <| IO.userError "Preview blueprintMainWithPreviewData serialized a rejected incoherent graph into blueprint-manifest.json"
    -- 2. Valid control `(ready, none, "statement")`: both generators succeed and emit valid GraphData.
    let goodDoc := mkSingleGraphDoc readyModel
    let plainGoodCfg := mkCfg "plain-good"
    let (plainGoodOut, plainGoodCode) ← IO.FS.withIsolatedStreams <|
      blueprintMain goodDoc (extensionImpls := impls) (options := []) (config := plainGoodCfg)
        (model := emptyRenderModel)
    unless plainGoodCode == 0 do
      throw <| IO.userError
        s!"Plain blueprintMain rejected valid control graph: code={plainGoodCode}, out={plainGoodOut}"
    let plainGoodHtml ← IO.FS.readFile (plainGoodCfg.destination / "html-single" / "index.html")
    let some afterTag := (plainGoodHtml.splitOn "class=\"bp-graph-data\">")[1]?
      | throw <| IO.userError "Plain blueprintMain control emitted no bp-graph-data"
    let rawPlainGraph := (afterTag.splitOn "</script>").head!
    let .ok plainDecoded := Json.parse rawPlainGraph >>= fromJson? (α := Informal.Graph.GraphData)
      | throw <| IO.userError "Plain blueprintMain control emitted undecodable GraphData"
    unless plainDecoded.nodes.any (fun n => n.label == `custom_assessed && n.actionableStage == some "statement") do
      throw <| IO.userError "Plain blueprintMain control lost expected node status tuple"
    let previewGoodCfg := mkCfg "preview-good"
    let (previewGoodOut, previewGoodCode) ← IO.FS.withIsolatedStreams <|
      blueprintMainWithPreviewData goodDoc ["--external-markup-render", "none"] impls
        (config := previewGoodCfg) (model := emptyRenderModel)
    unless previewGoodCode == 0 do
      throw <| IO.userError
        s!"Preview blueprintMainWithPreviewData rejected valid control graph: code={previewGoodCode}, out={previewGoodOut}"
    let previewGoodHtml ← IO.FS.readFile (previewGoodCfg.destination / "html-single" / "index.html")
    let previewGoodManifest ← readFile (previewGoodCfg.destination / "html-single" / "-verso-data" / manifestFilename)
    let some previewGraph := previewGoodManifest.graphs[0]?
      | throw <| IO.userError "Preview blueprintMainWithPreviewData control omitted manifest graph"
    unless previewGoodManifest.graphs.size == 1 &&
        previewGoodHtml.contains (toJson previewGraph).compress &&
        previewGraph.nodes.any (fun n => n.label == `custom_assessed && n.actionableStage == some "statement") do
      throw <| IO.userError "Preview blueprintMainWithPreviewData control emitted mismatched graph payload"
    -- 3. Duplicate label: both generators apply canonicalize (first-record wins) before validation.
    let some validNode := readyModel.nodes.find? (·.label == `custom_assessed)
      | throw <| IO.userError "Missing valid ready node"
    let some invalidNode := incoherentModel.nodes.find? (·.label == `custom_assessed)
      | throw <| IO.userError "Missing invalid incoherent node"
    let dupValidFirst : Informal.Graph.GraphModel := {
      nodes := #[validNode, invalidNode]
      groupMetadata := readyModel.groupMetadata
    }
    let dupInvalidFirst : Informal.Graph.GraphModel := {
      nodes := #[invalidNode, validNode]
      groupMetadata := readyModel.groupMetadata
    }
    let plainDupValidCfg := mkCfg "plain-dup-valid"
    let (plainDupValidOut, plainDupValidCode) ← IO.FS.withIsolatedStreams <|
      blueprintMain (mkSingleGraphDoc dupValidFirst) (extensionImpls := impls) (options := [])
        (config := plainDupValidCfg) (model := emptyRenderModel)
    unless plainDupValidCode == 0 do
      throw <| IO.userError
        s!"Plain blueprintMain rejected valid-first duplicate label: code={plainDupValidCode}, out={plainDupValidOut}"
    let plainDupValidHtml ← IO.FS.readFile (plainDupValidCfg.destination / "html-single" / "index.html")
    let some afterDupTag := (plainDupValidHtml.splitOn "class=\"bp-graph-data\">")[1]?
      | throw <| IO.userError "Plain blueprintMain valid-first duplicate emitted no bp-graph-data"
    let rawPlainDupGraph := (afterDupTag.splitOn "</script>").head!
    let .ok plainDupDecoded := Json.parse rawPlainDupGraph >>= fromJson? (α := Informal.Graph.GraphData)
      | throw <| IO.userError "Plain blueprintMain valid-first duplicate emitted undecodable GraphData"
    let some plainDupNode := plainDupDecoded.nodes[0]?
      | throw <| IO.userError "Plain blueprintMain valid-first duplicate emitted empty nodes"
    unless plainDupDecoded.nodes.size == 1 &&
        plainDupNode.actionableStage == some "statement" do
      throw <| IO.userError "Plain blueprintMain valid-first duplicate did not keep the first record"
    let previewDupValidCfg := mkCfg "preview-dup-valid"
    let (previewDupValidOut, previewDupValidCode) ← IO.FS.withIsolatedStreams <|
      blueprintMainWithPreviewData (mkSingleGraphDoc dupValidFirst) ["--external-markup-render", "none"]
        impls (config := previewDupValidCfg) (model := emptyRenderModel)
    unless previewDupValidCode == 0 do
      throw <| IO.userError
        s!"Preview blueprintMainWithPreviewData rejected valid-first duplicate: code={previewDupValidCode}, out={previewDupValidOut}"
    let previewDupValidManifest ← readFile (previewDupValidCfg.destination / "html-single" / "-verso-data" / manifestFilename)
    let some previewDupGraph := previewDupValidManifest.graphs[0]?
      | throw <| IO.userError "Preview blueprintMainWithPreviewData valid-first duplicate omitted manifest graph"
    let some previewDupNode := previewDupGraph.nodes[0]?
      | throw <| IO.userError "Preview blueprintMainWithPreviewData valid-first duplicate emitted empty nodes"
    unless previewDupValidManifest.graphs.size == 1 &&
        previewDupGraph.nodes.size == 1 &&
        previewDupNode.actionableStage == some "statement" do
      throw <| IO.userError "Preview blueprintMainWithPreviewData valid-first duplicate lost first record"
    let plainDupInvalidCfg := mkCfg "plain-dup-invalid"
    let (plainDupInvalidOut, plainDupInvalidCode) ← IO.FS.withIsolatedStreams <|
      blueprintMain (mkSingleGraphDoc dupInvalidFirst) (extensionImpls := impls) (options := [])
        (config := plainDupInvalidCfg) (model := emptyRenderModel)
    unless plainDupInvalidCode != 0 &&
        plainDupInvalidOut.contains "actionable proof requires an incomplete proof" do
      throw <| IO.userError
        s!"Plain blueprintMain accepted invalid-first duplicate: code={plainDupInvalidCode}, out={plainDupInvalidOut}"
    let plainDupInvalidHtml ← IO.FS.readFile (plainDupInvalidCfg.destination / "html-single" / "index.html")
    if plainDupInvalidHtml.contains "bp-graph-data" then
      throw <| IO.userError "Plain blueprintMain serialized invalid-first duplicate graph into HTML"
    let previewDupInvalidCfg := mkCfg "preview-dup-invalid"
    let (previewDupInvalidOut, previewDupInvalidCode) ← IO.FS.withIsolatedStreams <|
      blueprintMainWithPreviewData (mkSingleGraphDoc dupInvalidFirst) ["--external-markup-render", "none"]
        impls (config := previewDupInvalidCfg) (model := emptyRenderModel)
    unless previewDupInvalidCode != 0 &&
        previewDupInvalidOut.contains "actionable proof requires an incomplete proof" do
      throw <| IO.userError
        s!"Preview blueprintMainWithPreviewData accepted invalid-first duplicate: code={previewDupInvalidCode}, out={previewDupInvalidOut}"
    let previewDupInvalidHtml ← IO.FS.readFile (previewDupInvalidCfg.destination / "html-single" / "index.html")
    if previewDupInvalidHtml.contains "bp-graph-data" then
      throw <| IO.userError "Preview blueprintMainWithPreviewData serialized invalid-first duplicate into HTML"
    let previewDupInvalidManifest ← readFile (previewDupInvalidCfg.destination / "html-single" / "-verso-data" / manifestFilename)
    unless previewDupInvalidManifest.graphs.isEmpty do
      throw <| IO.userError "Preview blueprintMainWithPreviewData serialized invalid-first duplicate into manifest"

end Verso.VersoBlueprintTests.BlueprintPreviewSchema

section FrontierRoundTrip
open Lean Informal.Frontier Informal.Realizations Informal.Translations Informal.Validation

private def checkWire [ToJson α] [FromJson α] [BEq α] (value : α) : Bool :=
  (fromJson? (α := α) (toJson value)).toOption == some value

#guard
  let context := Context.forSystem `lean `Port.Project
  let object : ObjectKey := ⟨context, "Port.native"⟩
  let realization : RealizationKey := ⟨.mkSimple "thm:key", `Port.Project, `lean, `proof⟩
  let translation : TranslationKey := ⟨`Port.Project, `blueprint.policy.«a.b»⟩
  let claim : ClaimKey := ⟨translation, `claim⟩
  let diagnostic : Diagnostic := {
    code := "test", subject := "wire", message := "detail"
    provenance := #[{ id := `producer, moduleName := `Fixture, source := "test", generated := true }] }
  let requirements : Array RequirementKey :=
    #[.realization realization, .declaration realization object, .translation translation, .claim claim].map
      (fun subject => ⟨subject, `contract⟩)
  checkWire context && checkWire (Context.prose `Port.Project) && checkWire object &&
    checkWire realization && checkWire translation && checkWire claim && checkWire diagnostic &&
    requirements.all (fun key => checkWire key.subject && checkWire key) &&
    #[Status.complete, .blocked, .pending, .unassessed].all (fun status =>
      checkWire status && checkWire ({ status, blockedBy := requirements, diagnostics := #[diagnostic] } : Result)) &&
    checkWire EndpointRole.semantic && checkWire EndpointRole.context &&
    toJson EndpointRole.semantic == .str "target" &&
    checkWire (Action.createTarget realization) &&
    toJson (Action.createTarget realization) == Json.mkObj [("createTarget", Json.mkObj [("target", toJson realization)])] &&
    checkWire (Action.finishNative requirements[1]!) &&
    checkWire (Action.reviewCorrespondence translation requirements[3]!)

end FrontierRoundTrip
