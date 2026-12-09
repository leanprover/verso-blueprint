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
        manifestInternalSchemaVersion == 25 &&
        fileProps.contains "nodes" &&
        fileProps.contains "frontier" && fileRequired.contains "frontier" &&
        nodeRowHasRealizations &&
        fileProps.contains "previews" &&
        fileProps.contains "groups" &&
        fileProps.contains "sourceDocuments" &&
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
#eval checkObjectSchema "Informal.PreviewManifest.NodeRow" #[
  ("label", stringSchema),
  ("primaryKey", schemaHasStringNull),
  ("bodyless", schemaHasRefNull "#/$defs/Informal.PreviewManifest.NodeOccurrenceMetadata"),
  ("assessment", schemaHasRefNull "#/$defs/Informal.Realizations.NodeAssessment")
]

#guard_msgs in
#eval checkObjectSchema "Informal.Realizations.AssessmentSummary" #[
  ("proofRoleComplete", schemaHasValueNull fun schema =>
    (schema.getObjValAs? String "type").toOption == some "boolean"),
  ("selectedLeanUseCount", nonNegativeIntegerSchema)
]

#guard_msgs in
#eval checkObjectSchema "Informal.Graph.NodeData" #[
  ("assessment", schemaHasRefNull "#/$defs/Informal.Realizations.AssessmentSummary")
]

#guard_msgs in
#eval checkObjectSchema "Informal.Realizations.NodeAssessment" #[
  ("proofRoleComplete", schemaHasValueNull fun schema =>
    (schema.getObjValAs? String "type").toOption == some "boolean"),
  ("selectedLeanUseCount", nonNegativeIntegerSchema),
  ("details", schemaHasValueNull fun schema =>
    (schema.getObjValAs? String "type").toOption == some "object")
]

/-- info: true -/
#guard_msgs in
#eval show Bool from Id.run do
  let summary : Informal.Realizations.AssessmentSummary := {}
  let decodeSummary := fromJson? (α := Informal.Realizations.AssessmentSummary)
  let .ok summaryFields := (toJson summary).getObj? | return false
  let checkSummaryRoundTrip (value : Informal.Realizations.AssessmentSummary) :=
    (decodeSummary (toJson value)).toOption == some value
  let summaryOk :=
    summaryFields.size == 10 &&
    !summaryFields.contains "details" &&
    (#[summary, { summary with proofRoleComplete := some true },
      { summary with proofRoleComplete := some false }]).all checkSummaryRoundTrip &&
    summaryFields.toList.all (fun (key, _) => !(decodeSummary (.obj (summaryFields.erase key))).isOk) &&
    !(decodeSummary (.obj (summaryFields.insert "details" .null))).isOk &&
    !(decodeSummary (.obj (summaryFields.insert "details" (Json.mkObj [])))).isOk &&
    !(decodeSummary (.obj (summaryFields.insert "unknown" .null))).isOk
  let assessment : Informal.Realizations.NodeAssessment := {}
  let decode := fromJson? (α := Informal.Realizations.NodeAssessment)
  let .ok fields := (toJson assessment).getObj? | return false
  let details := Json.mkObj [("assessment", Json.mkObj []), ("uses", Json.arr #[])]
  let checkRoundTrip (value : Informal.Realizations.NodeAssessment) :=
    (decode (toJson value)).toOption == some value
  return summaryOk &&
    (#[assessment, { assessment with proofRoleComplete := some true, details },
      { assessment with proofRoleComplete := some false, details }]).all checkRoundTrip &&
    fields.toList.all (fun (key, _) => !(decode (.obj (fields.erase key))).isOk) &&
    !(decode (.obj (fields.insert "unknown" .null))).isOk &&
    !(decode (.obj ((fields.erase "details").insert "unknown" .null))).isOk &&
    (#[Json.str "null", Json.arr #[], Json.bool true, toJson 1]).all (fun invalid =>
      !(decode (.obj (fields.insert "details" invalid))).isOk) &&
    !(decode (.obj (fields.insert "proofRoleComplete" (.str "true")))).isOk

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
    assessment := some { hasNativeDeclarations := true, nativeStatementComplete := true } }
  let model : Informal.Graph.GraphModel := { nodes := #[node] }
  let ordinary : Informal.Graph.GraphModel := { nodes := #[{ node with
    assessment := none }] }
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

-- An assessed node in a custom graph without a rendered Blueprint occurrence keeps
-- its assessment entry in `manifest.nodes` while `manifest.graphs` carries
-- `AssessmentSummary` without `details`. Persisted validation rejects assessed
-- graph nodes missing from `manifest.nodes` while allowing unassessed unresolved
-- endpoints.
#eval show IO Unit from do
  let customSummary : Informal.Realizations.AssessmentSummary := {
    hasNativeDeclarations := true
    nativeStatementComplete := true
    hasNativeBodyRequirement := true
    nativeBodyComplete := false
    proofRoleComplete := some false
    requiredComplete := false
    statementDependenciesComplete := true
    proofDependenciesComplete := true
  }
  let expectedCustomRowAssessment : Informal.Realizations.NodeAssessment := {
    toAssessmentSummary := customSummary
    details := .null
  }
  let customModel : Informal.Graph.GraphModel := {
    nodes := #[
      {
        label := `custom_assessed
        title := "Custom Assessed Node"
        displayLabel := "Custom 1"
        parent := some `custom_demo_group
        href := some "https://example.invalid/custom"
        visual := { fillcolor := "#fff", color := "#000" }
        assessment := some customSummary
      },
      {
        label := `custom_unresolved
        title := "Custom Unresolved Endpoint"
        displayLabel := "Missing 1"
        visual := { fillcolor := "#fff", color := "#000" }
        assessment := none
        warnings := { unknownRef := true }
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
  unless graphAssessed.assessment == some customSummary &&
      !(toJson graphAssessed).compress.contains "\"details\"" do
    throw <| IO.userError "Expected finalized custom graph node to carry AssessmentSummary without details"
  let some catalogRow := files.manifest.index.nodesByLabel.get? `custom_assessed
    | throw <| IO.userError "Expected custom-graph assessed node to be preserved in manifest.nodes"
  unless catalogRow.assessment == some expectedCustomRowAssessment && catalogRow.bodyless.isSome do
    throw <| IO.userError "Expected manifest.nodes row for custom-graph assessed node"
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
  IO.FS.withTempDir fun dir => do
    let validPath := dir / "valid-manifest.json"
    IO.FS.writeFile validPath (toJson files.manifest).compress
    let loaded ← readFile validPath
    unless (loaded.index.nodesByLabel.get? `custom_assessed).bind (·.assessment) ==
        some expectedCustomRowAssessment do
      throw <| IO.userError "Round-tripped manifest lost custom-graph assessment row"
    let missingRowPath := dir / "missing-row-manifest.json"
    IO.FS.writeFile missingRowPath (toJson { files.manifest with nodes := #[] }).compress
    let rejected ←
      try
        discard <| readFile missingRowPath
        pure false
      catch err =>
        pure (err.toString.contains "assessed graph node custom_assessed is missing from the manifest node catalog")
    unless rejected do
      throw <| IO.userError "readFile did not reject assessed graph node missing from manifest.nodes"
  -- Identical assessment summaries across two custom graphs share one catalog row
  -- without diagnostics, while differing summaries on a shared label report a
  -- conflict naming the label and both occurrences.
  let (secondGraphId, stateSame) :=
    (Verso.Genre.Manual.freshId (m := StateM Verso.Genre.Manual.TraverseState)).run state
  let stateSame := Informal.GraphApi.saveData stateSame secondGraphId (some customModel) {}
  let sameErrorsRef ← IO.mkRef (#[] : Array String)
  let sameFiles ← buildPreviewDataFiles {} (fun msg => sameErrorsRef.modify (·.push msg))
    (PreparedPreviewState.prepare stateSame)
  unless (← sameErrorsRef.get).isEmpty && sameFiles.manifest.nodes.size == 1 do
    throw <| IO.userError "Identical custom-graph assessments should share one catalog row without error"
  let conflictingSummary := { customSummary with nativeBodyComplete := true, proofRoleComplete := some true }
  let conflictingModel : Informal.Graph.GraphModel := {
    customModel with
    nodes := customModel.nodes.map fun n =>
      if n.label == `custom_assessed then { n with assessment := some conflictingSummary } else n
  }
  let stateConflict := Informal.GraphApi.saveData state secondGraphId (some conflictingModel) {}
  let conflictErrorsRef ← IO.mkRef (#[] : Array String)
  discard <| buildPreviewDataFiles {} (fun msg => conflictErrorsRef.modify (·.push msg))
    (PreparedPreviewState.prepare stateConflict)
  let conflictErrors ← conflictErrorsRef.get
  unless conflictErrors.any fun err =>
      err.contains "conflicting assessment for custom_assessed" &&
      err.contains (Informal.GraphApi.cacheKey graphId) &&
      err.contains (Informal.GraphApi.cacheKey secondGraphId) do
    throw <| IO.userError s!"Expected conflict diagnostic for shared custom-graph label, got: {conflictErrors}"
  -- An unassessed occurrence before an assessed occurrence for the same label
  -- still reports an assessment conflict, regardless of graph order.
  let unassessedModel : Informal.Graph.GraphModel := {
    nodes := #[{
      label := `custom_assessed
      title := "Unassessed First"
      displayLabel := "Unassessed"
      visual := { fillcolor := "#fff", color := "#000" }
      assessment := none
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
      err.contains "conflicting assessment for custom_assessed" &&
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
      assessment := some customSummary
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
