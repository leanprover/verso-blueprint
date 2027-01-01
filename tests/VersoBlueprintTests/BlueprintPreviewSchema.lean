import VersoBlueprint.Site
import VersoBlueprintTests.FrontierFixture

namespace Verso.VersoBlueprintTests.BlueprintPreviewSchema

open Lean
open Informal.PreviewManifest

-- Count a flattened key once and attribute it to the original projection.
run_meta do
  let fields ← schemaFieldSources
  for (record, key, projection) in #[
      (``Informal.Frontier.Layout.Snapshot, "uses", ``Informal.Frontier.Layout.Work.uses),
      (``Entry, "label", ``Informal.BlockMetadata.label)] do
    let matchesKey := fields.filter fun (name, k, _) => name == record && k == key
    unless matchesKey == #[(record, key, projection)] do
      throwError "Unexpected field source for {record}.{key}: {repr matchesKey}"

-- Every documented manifest field across imported modules must retain its
-- description in `schemaJson`. Under Lean's module system, `PreviewManifest.lean`
-- loads `.olean.server` docstrings via private `meta import all` on field-owning modules.
run_meta do
  let env ← getEnv
  let fields ← schemaFieldSources
  let .ok defsJson := schemaJson.getObjVal? "$defs"
    | throwError "Schema is missing $defs"
  for (record, key, proj) in fields do
    if let some doc ← findDocString? env proj then
      let doc := doc.trimAscii.toString
      let actual? := do
        let recSchema ← (defsJson.getObjVal? record.toString).toOption
        let props ← (recSchema.getObjVal? "properties").toOption
        let fieldSchema ← (props.getObjVal? key).toOption
        (fieldSchema.getObjValAs? String "description").toOption
      unless actual?.any (·.contains doc) do
        let mod? := (env.getModuleIdxFor? proj).bind fun idx => env.header.moduleNames[idx.toNat]?
        throwError "Schema field {record}.{key} (from {mod?.getD .anonymous}) lost its docstring in `schemaJson`; add `meta import all {mod?.getD .anonymous}` to `VersoBlueprint.PreviewManifest`."

private def stringSchema (schema : Json) : Bool :=
  (schema.getObjValAs? String "type" |>.toOption) == some "string"

private def integerSchema (schema : Json) : Bool :=
  (schema.getObjValAs? String "type" |>.toOption) == some "integer"

private def nonNegativeIntegerSchema (schema : Json) : Bool :=
  integerSchema schema && (schema.getObjValAs? Nat "minimum" |>.toOption) == some 0

private def refSchema (expected : String) (schema : Json) : Bool :=
  (schema.getObjValAs? String "$ref" |>.toOption) == some expected

private def arrayOfRef (expected : String) (schema : Json) : Bool :=
  (schema.getObjValAs? String "type" |>.toOption) == some "array" &&
    (schema.getObjVal? "items").toOption.any (refSchema expected)

private def rowIndices (schema : Json) : Bool :=
  (schema.getObjValAs? String "type" |>.toOption) == some "array" &&
    (schema.getObjVal? "items").toOption.any nonNegativeIntegerSchema

private def schemaHasValueNull (valueSchema : Json → Bool) (schema : Json) : Bool :=
  match schema.getObjValAs? (Array Json) "anyOf" with
  | .error _ => false
  | .ok schemas =>
      schemas.any valueSchema &&
        schemas.any (fun schema =>
          (schema.getObjValAs? String "type" |>.toOption) == some "null")

private def schemaHasStringNull : Json → Bool := schemaHasValueNull stringSchema

private def schemaHasIntegerNull : Json → Bool := schemaHasValueNull integerSchema

private def schemaHasRefNull (expected : String) : Json → Bool :=
  schemaHasValueNull (refSchema expected)

/-- Check property schemas and presence with structure- and field-specific failure messages. -/
private def checkObjectSchema (name : String) (fields : Array (String × (Json → Bool)))
    (absent : Array String := #[]) (optional : Array String := #[]) : IO Unit := do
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
    unless required.contains field == !optional.contains field do
      throw <| IO.userError s!"{name}.{field}: wrong required/optional classification"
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
      let some fileSchema := defs.get? "Informal.PreviewManifest.StoredFile" | return false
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
      let schemaText := schema.compress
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
      rootRef == "#/$defs/Informal.PreviewManifest.StoredFile" &&
        !fileProps.contains "graphs" &&
        !fileProps.contains "version" &&
        !fileProps.contains "schemaVersion" &&
        !fileProps.contains "traverseState" &&
        fileProps.contains "vbpInternalSchemaVersion" &&
        fileRequired.contains manifestInternalSchemaVersionField &&
        fileProps.contains "nodes" && fileProps.contains "completion" &&
        nodeRowProps?.any (·.contains "completion") &&
        fileProps.contains "frontier" && fileRequired.contains "frontier" &&
        !nodeRowHasRealizations &&
        fileProps.contains "previews" &&
        fileProps.contains "groups" &&
        fileProps.contains "tags" &&
        fileProps.contains "sourceDocuments" &&
        fileProps.contains "texPrelude" &&
        defs.contains "Informal.Data.TagDeclaration" &&
        defs.contains "VersoBlueprint.ChunkLocator" &&
        entryProps.contains "key" &&
        entryProps.contains "typedBody" &&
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
        !entryProps.contains "parentTitle" &&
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
        entryProps.contains "panelOverrides" && !entryRequired.contains "panelOverrides" &&
        (entryProps.get? "declPopupItems").any (arrayOfRef "#/$defs/VersoBlueprint.DeclSnippet.DeclPopupItem") &&
        entryProps.contains "foldProofBlock" &&
        entryProps.contains "foldCodeBlock" &&
        entryProps.contains "externalMarkup" &&
        entryProps.contains "sources" &&
        !entryProps.contains "assessment" &&
        !entryProps.contains "source" &&
        !entryProps.contains "blocks" &&
        !entryProps.contains "leanCode" &&
        fileProps.contains "offsiteOrder" &&
        !entryProps.contains "uses" &&
        !entryProps.contains "usedBy" &&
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
        defs.contains "Informal.PreviewManifest.EntryKind" &&
        defs.contains "Informal.Data.UseRef" &&
        defs.contains "Informal.Data.UseOrigin" &&
        defs.contains "Informal.Data.UseIntent" &&
        !defs.contains "Informal.PreviewManifest.RelatedEntry" &&
        !defs.contains "Informal.PreviewManifest.GroupRelation" &&
        !defs.contains "Informal.Relation.Dependency" &&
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
#eval checkObjectSchema "Informal.PreviewManifest.StoredFile" #[
  ("nodes", arrayOfRef "#/$defs/Informal.PreviewManifest.NodeRow"),
  ("groups", arrayOfRef "#/$defs/Informal.Relation.GroupMetadata")
]

#guard_msgs in
#eval checkObjectSchema "Informal.Frontier.Layout.Snapshot" #[
  ("sourceDiagnostics", arrayOfRef "#/$defs/Informal.Frontier.NodeDiagnostic")
]

#guard_msgs in
#eval checkObjectSchema "Informal.PreviewManifest.NodeRow" #[
  ("label", stringSchema),
  ("primaryKey", schemaHasStringNull),
  ("reference", refSchema "#/$defs/Informal.PreviewManifest.ReferenceOverride"),
  ("bodyless", schemaHasRefNull "#/$defs/Informal.PreviewManifest.NodeOccurrenceMetadata"),
  ("assessment", schemaHasRefNull "#/$defs/Informal.Validation.NodeAssessment")
] #[] #["reference"]

#guard_msgs in
#eval checkObjectSchema "Informal.Relation.GroupMetadata" #[
  ("label", stringSchema), ("title", stringSchema)
] #["entries"]

private def standingSchema (schema : Json) : Bool :=
  (schema.getObjVal? "enum").toOption == some (toJson Informal.Validation.Standing.all)

#guard_msgs in
#eval checkObjectSchema "Informal.Frontier.RealizationRow" #[
  ("key", refSchema "#/$defs/Informal.Realizations.RealizationKey"),
  ("standing", standingSchema)
] #["context", "status", "localComplete"]

#guard_msgs in
#eval checkObjectSchema "Informal.Frontier.Layout.RequirementRow" #[
  ("key", refSchema "#/$defs/Informal.Realizations.RequirementKey"),
  ("prerequisites", rowIndices),
  ("blockedBy", arrayOfRef "#/$defs/Informal.Realizations.RequirementKey"),
  ("binding", fun schema => (schema.getObjValAs? String "type").toOption == some "string")
] (optional := #["binding"])

#guard_msgs in
#eval checkObjectSchema "Informal.Frontier.Layout.Resolution" #[
  ("requirements", rowIndices)
]

#guard_msgs in
#eval checkObjectSchema "Informal.Frontier.RelationIncidence" #[
  ("spec", refSchema "#/$defs/Informal.Frontier.RelationSpec"),
  ("standing", standingSchema),
  ("coverageResult", schemaHasRefNull "#/$defs/Informal.Frontier.RelationJudgment"),
  ("correspondenceResult", schemaHasRefNull "#/$defs/Informal.Frontier.RelationJudgment")
] #["key", "kind", "source", "target", "correspondenceComplete", "blockedByCount", "reviewOutOfDate", "openRequests"]

#guard_msgs in
#eval checkObjectSchema "Informal.Frontier.RelationJudgment" #[
  ("status", refSchema "#/$defs/Informal.Validation.Status"),
  ("openReasons", refSchema "#/$defs/Informal.Frontier.Reasons")
] (optional := #["openReasons"])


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
  (ordinary.finish "ordinary" {}).legends == graph.legends &&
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

/-- Supply `model` as the captured project graph that every graph occurrence selects from. -/
private def withProject (state : Verso.Genre.Manual.TraverseState) (model : Informal.Graph.GraphModel) :
    Verso.Genre.Manual.TraverseState :=
  let state := Informal.TraversalIndex.RenderOverviews.saveData state `graph (toJson model)
  Informal.TraversalIndex.RenderOverviews.saveData state `tags (#[] : Array Informal.Data.TagDeclaration)

-- Only site occurrences contribute catalog rows. Graphs are finalized for HTML.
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
  let state := Informal.GraphApi.saveData (withProject state customModel) graphId none {}
  let files ← buildPreviewDataFiles none {} (fun msg => throw <| IO.userError msg)
    (PreparedPreviewState.prepare state)
  let some graph := files.graphs[0]?
    | throw <| IO.userError "Expected the finalized project graph for HTML"
  let some graphAssessed := graph.nodes.find? (·.label == `custom_assessed)
    | throw <| IO.userError "Expected assessed node in the finalized project graph"
  unless graphAssessed.statementStatus == .formalized && graphAssessed.proofStatus == .incomplete &&
      graphAssessed.actionableStage == some "proof" && !((toJson graphAssessed).getObjVal? "assessment").isOk do
    throw <| IO.userError "Expected finalized statuses and actionable stage on the project graph node"
  unless files.manifest.nodes.isEmpty && files.manifest.groups.isEmpty do
    throw <| IO.userError "A graph block added rows to the node or group catalog"
  let realization : Informal.Realizations.RealizationKey := ⟨`custom_assessed, `example, `lean, `proof⟩
  let declaration : Informal.Realizations.ObjectKey := ⟨⟨some `lean, `example⟩, "r3Good"⟩
  let statement := { realization with role := `statement }
  let completed : Informal.Frontier.RequirementRow := {
    key := .named (.declaration statement declaration) `statement, prerequisites := #[],
    status := .complete, localStatus := .complete, contract := .check "lean", ordinaryNative := true }
  let requirement : Informal.Frontier.RequirementRow := {
    key := .named (.declaration realization declaration) `proof, prerequisites := #[completed.key],
    status := .pending, localStatus := .pending, contract := .check "lean", ordinaryNative := true }
  let action : Informal.Frontier.ActionRow := { action := .finishNative requirement.key, anchors := #[realization] }
  let frontier : Informal.Frontier.Work := {
    requirements := #[completed, requirement], actions := #[action]
    realizations := #[{ key := realization, system := some `lean, project := "example"
                        declarations := #[declaration.native], standing := .unfinished }] }
  -- The same semantic references survive a different table order. Selection
  -- multiplicity and partial failure survive too. A retired blocker has no row.
  let retired := Informal.Realizations.RequirementKey.named completed.key.subject `retired
  let withBlocker := { requirement with blockedBy := #[retired] }
  let edge := fixtureUseEdge `custom_assessed `proof `missing (missingNode := true)
  let selection := { edge.resolutionOutcome with
    requirements := #[completed.key, requirement.key, completed.key] }
  for i in [:2] do
    let rows := if i == 0 then #[completed, withBlocker] else #[withBlocker, completed]
    let work := { frontier with
      requirements := rows, uses := #[{ edge with resolutionOutcome := selection }] }
    let input : File := { frontier := fixtureSnapshot work }
    let json ← IO.ofExcept input.encode
    let stored : StoredFile ← IO.ofExcept (fromJson? json)
    unless stored.frontier.requirements[1 - i]!.prerequisites == #[i] &&
        stored.frontier.uses[0]!.resolutionOutcome.requirements == #[i, 1 - i, i] &&
        stored.frontier.requirements[1 - i]!.blockedBy == #[retired] do
      throw <| IO.userError "File-local references did not follow their table"
    let decoded : File ← IO.ofExcept (fromJson? json)
    unless toJson decoded.frontier == toJson input.frontier do
      throw <| IO.userError "Manifest encoding changed a semantic frontier reference"
  let invalid : Informal.Frontier.Layout.Work Nat := {
    uses := #[{ edge with resolutionOutcome := { requirements := #[0] } }] }
  let malformed := (toJson (default : Informal.Frontier.Layout.Snapshot Nat)).mergeObj (toJson invalid)
  let empty ← IO.ofExcept ({} : File).encode
  let .error message := fromJson? (α := File) (empty.setObjVal! "frontier" malformed)
    | throw <| IO.userError "Reader accepted a reference into an empty table"
  unless message.contains "invalid frontier requirement index" do
    throw <| IO.userError s!"Wrong reason for rejecting a dangling reference: {message}"
  let capturedState := state
    |> (Informal.TraversalIndex.RenderOverviews.saveData · `frontier (fixtureSnapshot frontier))
  let captured ← buildPreviewDataFiles none {} (fun msg => throw <| IO.userError msg)
    (PreparedPreviewState.prepare capturedState)
  -- Catalog rows for the two captured nodes, as a site with their occurrences records them.
  let bodylessRow (label : Name) (title : String) (href : String) (parent? : Option Name)
      (assessment : Informal.Validation.NodeAssessment) : NodeRow := {
    label, assessment := some assessment, primaryKey := none
    bodyless := some {
      label, authoredLabel := labelString label, title, href := some href, parent := parent? } }
  let group : Informal.Relation.GroupMetadata :=
    { label := `custom_demo_group, title := "Custom Demo Group", declared := true }
  let capturedRows := #[
    bodylessRow `custom_assessed "Custom Assessed Node" "https://example.invalid/custom"
      (some `custom_demo_group) customAssessment,
    bodylessRow `custom_prose "Custom Prose Node" "https://example.invalid/prose" none {}]
  let capturedManifest := { captured.manifest with nodes := capturedRows, groups := #[group] }
  let readyModel : Informal.Graph.GraphModel := { customModel with nodes := customModel.nodes.map fun node =>
    if node.label == `custom_assessed then
      { node with statementStatus := .ready, proofStatus := .none, actionableStage := some "statement" }
    else node }
  let graphKey := Informal.GraphApi.cacheKey graphId
  let incoherentModel : Informal.Graph.GraphModel := { readyModel with nodes := readyModel.nodes.map fun node =>
    if node.label == `custom_assessed then
      { node with actionableStage := some "proof", statementStatus := .formalized } else node }
  let incoherentState := Informal.GraphApi.saveData (withProject state incoherentModel) graphId none {}
  expectManifestError s!"graph '{graphKey}', node custom_assessed: actionable proof requires an incomplete proof" do
    discard <| buildPreviewDataFiles none {} (fun msg => throw <| IO.userError msg)
      (PreparedPreviewState.prepare incoherentState)
  IO.FS.withTempDir fun dir => do
    let path := dir / "test-manifest.json"
    let readStored (json : Json) : IO File := do
      IO.FS.writeFile path json.compress
      readFile path
    let readFixture (manifest : File) : IO File := do
      readStored (← IO.ofExcept manifest.encode)
    let encoded ← IO.ofExcept capturedManifest.encode
    let loadedIndex ← do
      IO.FS.writeFile path encoded.compress
      readIndex path
    let loaded := loadedIndex.file
    unless (loadedIndex.nodesByLabel.get? `custom_assessed).any (fun row =>
        (loaded.realizationIndex.node row.label).realizations.any (·.key == realization)) do
      throw <| IO.userError "Round-tripped manifest lost the node's captured realization"
    -- Native/JS key parity (`String.trim()` / `Informal.BrowserString.trim`):
    -- reject duplicate, ASCII/Unicode blank, and ASCII/Unicode trimmed-collision keys
    -- in both the manifest and the HTML cache, support Unicode-trimmed lookup, and
    -- preserve repeated valid references to the same target.
    let nbsp : String := String.singleton (Char.ofNat 0x00A0)
    let bom : String := String.singleton (Char.ofNat 0xFEFF)
    let ideographicSpace : String := String.singleton (Char.ofNat 0x3000)
    let citeEntry : Entry := {
      key := "citation:a"
      targetKind := .citation
      facet := .statement
      label := `a
      title := "first"
    }
    expectManifestError "Blueprint manifest contains duplicate key citation:a" do
      discard <| readFixture { previews := #[citeEntry, { citeEntry with title := "second" }] }
    expectManifestError "Blueprint manifest contains duplicate key citation:a" do
      discard <| readFixture { previews := #[citeEntry, { citeEntry with key := " citation:a ", title := "second" }] }
    expectManifestError "Blueprint manifest contains duplicate key citation:a" do
      discard <| readFixture { previews := #[citeEntry, { citeEntry with key := s!"{bom}citation:a", title := "second" }] }
    expectManifestError "Blueprint manifest contains duplicate key citation:a" do
      discard <| readFixture { previews := #[citeEntry, { citeEntry with key := s!"{nbsp}citation:a{nbsp}", title := "second" }] }
    expectManifestError "is missing key" do
      discard <| readFixture { previews := #[{ citeEntry with key := "   " }] }
    expectManifestError "is missing key" do
      discard <| readFixture { previews := #[{ citeEntry with key := nbsp }] }
    expectManifestError "is missing key" do
      discard <| readFixture { previews := #[{ citeEntry with key := s!"{bom}{nbsp}{ideographicSpace}" }] }
    let paddedCite : Entry := { citeEntry with key := s!"{bom}citation:padded{nbsp}", title := "padded" }
    let paddedManifestIdx ← do
      IO.FS.writeFile path (← IO.ofExcept ({ previews := #[paddedCite] } : File).encode).compress
      readIndex path
    unless (paddedManifestIdx.findEntry? "citation:padded").map (·.title) == some "padded" &&
        (paddedManifestIdx.findEntry? s!"{nbsp}citation:padded{bom}").map (·.title) == some "padded" &&
        (paddedManifestIdx.file.index.findEntry? s!"{bom}citation:padded{nbsp}").map (·.title) == some "padded" do
      throw <| IO.userError "Manifest index did not normalize Unicode whitespace in key lookup"
    let codeEntry : Entry := {
      key := "lean-code:shared"
      targetKind := .leanDecl
      facet := .statement
      label := `shared
      title := "shared"
    }
    let repeatedRefA : Entry := {
      citeEntry with
      key := "citation:ref-a"
      leanCodePreviewKeys := #["lean-code:shared", s!"{bom}lean-code:shared{nbsp}"]
    }
    let repeatedRefB : Entry := {
      citeEntry with
      key := "citation:ref-b"
      leanCodePreviewKeys := #["lean-code:shared"]
    }
    let repeatedIdx ← do
      IO.FS.writeFile path (← IO.ofExcept ({ previews := #[codeEntry, repeatedRefA, repeatedRefB] } : File).encode).compress
      readIndex path
    unless (repeatedIdx.codeEntries repeatedRefA).size == 2 &&
        (repeatedIdx.codeEntries repeatedRefB).size == 1 do
      throw <| IO.userError "Manifest index did not preserve repeated valid references"
    let cachePath := dir / "test-html-cache.json"
    let readCacheFixture (cache : HtmlCache.File) : IO HtmlCache.Index := do
      IO.FS.writeFile cachePath (toJson cache).compress
      HtmlCache.readIndex cachePath
    let validCacheEntry : HtmlCache.Entry := { key := "citation:a", html := "<p>ok</p>" }
    let cacheIdx ← readCacheFixture { entries := #[validCacheEntry] }
    unless cacheIdx.findHtml? "citation:a" == some "<p>ok</p>" &&
        cacheIdx.findHtml? s!"{bom}citation:a{nbsp}" == some "<p>ok</p>" do
      throw <| IO.userError "Validated HTML cache index failed valid/Unicode-trimmed lookup"
    let paddedCacheIdx ← readCacheFixture { entries := #[{ key := s!"{nbsp}citation:padded{bom}", html := "<p>padded</p>" }] }
    unless paddedCacheIdx.findHtml? "citation:padded" == some "<p>padded</p>" &&
        paddedCacheIdx.file.findHtml? s!"{bom}citation:padded{nbsp}" == some "<p>padded</p>" do
      throw <| IO.userError "HTML cache index did not normalize Unicode whitespace in key lookup"
    expectManifestError "Blueprint HTML cache contains duplicate key citation:a" do
      discard <| readCacheFixture { entries := #[validCacheEntry, { validCacheEntry with html := "<p>dup</p>" }] }
    expectManifestError "Blueprint HTML cache contains duplicate key citation:a" do
      discard <| readCacheFixture { entries := #[validCacheEntry, { validCacheEntry with key := " citation:a " }] }
    expectManifestError "Blueprint HTML cache contains duplicate key citation:a" do
      discard <| readCacheFixture { entries := #[validCacheEntry, { validCacheEntry with key := s!"{bom}citation:a" }] }
    expectManifestError "Blueprint HTML cache contains duplicate key citation:a" do
      discard <| readCacheFixture { entries := #[validCacheEntry, { validCacheEntry with key := s!"{nbsp}citation:a{nbsp}" }] }
    expectManifestError "is missing key" do
      discard <| readCacheFixture { entries := #[{ validCacheEntry with key := "  " }] }
    expectManifestError "is missing key" do
      discard <| readCacheFixture { entries := #[{ validCacheEntry with key := nbsp }] }
    expectManifestError "is missing key" do
      discard <| readCacheFixture { entries := #[{ validCacheEntry with key := s!"{bom}{nbsp}{ideographicSpace}" }] }
    expectManifestError "has empty html" do
      discard <| readCacheFixture { entries := #[{ validCacheEntry with html := "   " }] }
    expectManifestError "has empty html" do
      discard <| readCacheFixture { entries := #[{ validCacheEntry with html := s!"{nbsp}{bom}" }] }
    -- Edit the persisted rows after encoding so the writer cannot reject them first.
    let storedFrontier ← IO.ofExcept (encoded.getObjVal? "frontier")
    let rows ← IO.ofExcept (storedFrontier.getObjValAs? (Array Json) "requirements")
    let #[statementRow, proofRow] := rows
      | throw <| IO.userError "Expected the statement and proof requirement rows"
    let readWithProof (row : Json) :=
      let updated := storedFrontier.setObjVal! "requirements" (.arr #[statementRow, row])
      readStored (encoded.setObjVal! "frontier" updated)
    let statementKey ← IO.ofExcept (statementRow.getObjVal? "key")
    expectManifestError "duplicate frontier requirement" do
      discard <| readWithProof (proofRow.setObjVal! "key" statementKey)
    expectManifestError s!"invalid frontier requirement index {rows.size}" do
      discard <| readWithProof (proofRow.setObjVal! "prerequisites" (toJson #[rows.size]))
    let proseAxiom := { capturedManifest with nodes := capturedManifest.nodes.map fun row =>
      if row.label == `custom_prose then { row with assessment := some { axiomLike := true } } else row }
    expectManifestError "prose-only node custom_prose cannot set axiomLike" do
      discard <| readFixture proseAxiom
    let helper := { realization with node := `offsite_helper }
    let helperKey := Informal.Realizations.RequirementKey.named (.declaration helper declaration) `proof
    let withHelper := { frontier with
      requirements := frontier.requirements.push { requirement with key := helperKey }
      actions := frontier.actions.push { action := .finishNative helperKey, anchors := #[helper] } }
    let setAssessment (assessment : Option Informal.Validation.NodeAssessment) :=
      capturedManifest.nodes.map fun row =>
        if row.label == realization.node then { row with assessment } else row
    let withFrontier (replacement : Informal.Frontier.Work) :=
      { capturedManifest with frontier := fixtureSnapshot replacement }
    let alternative := { realization with origin := `editorial, role := `implementation }
    let alternativeKey : Informal.Realizations.RequirementKey := .named (.declaration alternative declaration) `implementation
    let withAlternative (frontier : Informal.Frontier.Work) : Informal.Frontier.Work :=
      { frontier with
        requirements := frontier.requirements.push { requirement with key := alternativeKey, ordinaryNative := false }
        actions := frontier.actions.push { action := .finishNative alternativeKey, anchors := #[alternative] } }
    let blocked := { customAssessment with proof := some .waiting }
    let blockedFrontier := { frontier with
      requirements := #[completed, { requirement with status := .blocked }], actions := #[] }
    let sibling := { statement with origin := `sibling }
    let siblingDecl := { declaration with context := ⟨some `lean, `sibling⟩, native := "siblingLemma" }
    let siblingKey : Informal.Realizations.RequirementKey := .named (.declaration sibling siblingDecl) `statement
    let statementAction : Informal.Frontier.ActionRow := { action := .finishNative siblingKey, anchors := #[sibling] }
    let siblingRequirement := { completed with key := siblingKey, status := .pending }
    let siblingActions := { frontier with
      requirements := frontier.requirements.push siblingRequirement
      actions := #[statementAction, action] }
    let siblingAssessment := { customAssessment with statement := some .unfinished, proof := some .waiting }
    discard <| readFixture {
      withFrontier { requirements := #[completed, siblingRequirement], actions := #[statementAction] } with
      nodes := setAssessment (some siblingAssessment) }
    do
      let loaded ← readFixture (withFrontier withHelper)
      unless !loaded.index.nodesByLabel.contains helper.node &&
          loaded.frontier.actions.any (·.action == .finishNative helperKey) do
        throw <| IO.userError "Manifest dropped a pending off-site native action"
      let badRole := Informal.Realizations.RequirementKey.named requirement.key.subject `statement
      let noDecl := Informal.Realizations.RequirementKey.named (.realization realization) `proof
      for (invalid, diagnostic) in #[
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
          (withFrontier { frontier with requirements := #[requirement] },
            "no live requirement"),
          (withFrontier { frontier with requirements := #[{ completed with status := .blocked }, requirement] },
            "requires completed prerequisite"),
          (withFrontier { frontier with actions := #[{ action with anchors := #[helper] }] },
            "lacks its declaration's realization anchor"),
          (withFrontier { frontier with actions := #[{ action with action := .finishNative badRole }] },
            "must match its declaration's native role"),
          (withFrontier { frontier with actions := #[{ action with action := .finishNative noDecl }] },
            "must name a declaration requirement"),
          ({ capturedManifest with nodes := setAssessment (some {}) },
            "requires an unfinished native assessment"),
          ({ capturedManifest with nodes := setAssessment none },
            "requires an unfinished native assessment"),
          ({ capturedManifest with nodes := setAssessment (some { customAssessment with proof := some .complete }) },
            "requires an unfinished native assessment"),
          (withFrontier (withAlternative frontier), "pending requirement for an ordinary native declaration"),
          ({ withFrontier (withAlternative blockedFrontier) with nodes := setAssessment (some blocked) },
            "pending requirement for an ordinary native declaration"),
          ({ withFrontier siblingActions with nodes := setAssessment (some siblingAssessment) },
            "finishNative proof action disagrees with the native assessment")] do
        expectManifestError diagnostic (discard <| readFixture invalid)
    unless (loaded.index.nodesByLabel.get? `custom_assessed).bind (·.assessment) == some customAssessment do
      throw <| IO.userError "Round-tripped manifest lost the captured assessment"
  -- Graph blocks only select project nodes, so a second block or a selection leaves the
  -- catalog unchanged and needs no cross-graph status reconciliation.
  let (secondGraphId, stateTwo) :=
    (Verso.Genre.Manual.freshId (m := StateM Verso.Genre.Manual.TraverseState)).run state
  let stateTwo := Informal.GraphApi.saveData stateTwo secondGraphId (some #[`custom_assessed]) {}
  let twoFiles ← buildPreviewDataFiles none {} (fun msg => throw <| IO.userError msg)
    (PreparedPreviewState.prepare stateTwo)
  unless (toJson twoFiles.manifest.nodes).compress == (toJson files.manifest.nodes).compress &&
      (toJson twoFiles.manifest.groups).compress == (toJson files.manifest.groups).compress &&
      twoFiles.graphs.size == 2 &&
      twoFiles.graphs.any (·.nodes.map (·.label) == #[`custom_assessed]) do
    throw <| IO.userError "A second graph block or a selection changed the catalog or the selected nodes"
  -- Real page generators (`blueprintMain` and `Informal.buildSite`)
  -- with their normal loggers must reject incoherent project-graph tuples before
  -- serializing `<script class="bp-graph-data">`,
  -- while accepting the coherent `(ready, none, "statement")` control.
  -- `custom_assessed` is a captured node with a rendered occurrence, an unfinished
  -- statement and a pending statement action, as a captured render model records it.
  let graphDoc : Verso.Doc.Part Verso.Genre.Manual := {
    title := #[.text "Project Graph Coherence"]
    titleString := "Project Graph Coherence"
    metadata := none
    content := #[
      .other (Informal.Block.informal { label := `custom_assessed, role := .authoredStatement, count := 0 }) #[],
      .other (Informal.Commands.Block.graph {}) #[]]
    subParts := #[]
  }
  let impls : Verso.Genre.Manual.ExtensionImpls := extension_impls%
  let pendingStatement := { completed with status := .pending }
  let capturedNode := Informal.RenderNode.ofBlockData {
    label := `custom_assessed, count := 0, assessment := some { statement := some .unfinished } }
  let capturedFrontier := fixtureSnapshot {
    requirements := #[pendingStatement]
    actions := #[{ action := .finishNative pendingStatement.key, anchors := #[statement] }] }
  let projectModel (graph : Informal.Graph.GraphModel) : Informal.RenderModel :=
    { graph, nodes := #[capturedNode], frontier := capturedFrontier }
  IO.FS.withTempDir fun root => do
    let mkCfg (subdir : String) : Verso.Genre.Manual.RenderConfig := {
      destination := root / subdir
      emitTeX := false
      emitHtmlSingle := .immediately
      emitHtmlMulti := .no
    }
    let expectUnpublished (cfg : Verso.Genre.Manual.RenderConfig) : IO Unit := do
      if ← cfg.destination.pathExists then
        throw <| IO.userError s!"Rejected graph published a partial site at {cfg.destination}"
    -- 1. Incoherent tuple `(ready, none, "proof")`: both generators fail without publishing partial HTML.
    let plainBadCfg := mkCfg "plain-bad"
    let (plainBadOut, plainBadCode) ← IO.FS.withIsolatedStreams <|
      blueprintMain (.standalone (projectModel incoherentModel)) graphDoc [] (extensionImpls := impls) (config := plainBadCfg)
    unless plainBadCode != 0 &&
        plainBadOut.contains "graph '" &&
        plainBadOut.contains "custom_assessed" &&
        plainBadOut.contains "actionable proof requires an incomplete proof" do
      throw <| IO.userError
        s!"Plain blueprintMain failed to reject incoherent graph: code={plainBadCode}, out={plainBadOut}"
    expectUnpublished plainBadCfg
    let previewBadCfg := mkCfg "preview-bad"
    let (previewBadOut, previewBadCode) ← IO.FS.withIsolatedStreams <|
      Informal.buildSite (.standalone (projectModel incoherentModel)) graphDoc ["--external-markup-render", "none"] impls
        (config := previewBadCfg)
    unless previewBadCode != 0 &&
        previewBadOut.contains "graph '" &&
        previewBadOut.contains "custom_assessed" &&
        previewBadOut.contains "actionable proof requires an incomplete proof" do
      throw <| IO.userError
        s!"Preview Informal.buildSite failed to reject incoherent graph: code={previewBadCode}, out={previewBadOut}"
    expectUnpublished previewBadCfg
    -- 2. Valid control `(ready, none, "statement")`: both generators succeed and emit valid GraphData.
    let plainGoodCfg := mkCfg "plain-good"
    let (plainGoodOut, plainGoodCode) ← IO.FS.withIsolatedStreams <|
      blueprintMain (.standalone (projectModel readyModel)) graphDoc [] (extensionImpls := impls) (config := plainGoodCfg)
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
      Informal.buildSite (.standalone (projectModel readyModel)) graphDoc ["--external-markup-render", "none"] impls
        (config := previewGoodCfg)
    unless previewGoodCode == 0 do
      throw <| IO.userError
        s!"Preview Informal.buildSite rejected valid control graph: code={previewGoodCode}, out={previewGoodOut}"
    let previewGoodHtml ← IO.FS.readFile (previewGoodCfg.destination / "html-single" / "index.html")
    unless previewGoodHtml.contains (toJson plainDecoded).compress do
      throw <| IO.userError "Preview generator changed the embedded graph"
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
      blueprintMain (.standalone (projectModel dupValidFirst)) graphDoc [] (extensionImpls := impls)
        (config := plainDupValidCfg)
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
      Informal.buildSite (.standalone (projectModel dupValidFirst)) graphDoc ["--external-markup-render", "none"]
        impls (config := previewDupValidCfg)
    unless previewDupValidCode == 0 do
      throw <| IO.userError
        s!"Preview Informal.buildSite rejected valid-first duplicate: code={previewDupValidCode}, out={previewDupValidOut}"
    let previewDupHtml ← IO.FS.readFile (previewDupValidCfg.destination / "html-single" / "index.html")
    unless previewDupHtml.contains (toJson plainDupDecoded).compress do
      throw <| IO.userError "Preview generator changed the canonicalized duplicate graph"
    let plainDupInvalidCfg := mkCfg "plain-dup-invalid"
    let (plainDupInvalidOut, plainDupInvalidCode) ← IO.FS.withIsolatedStreams <|
      blueprintMain (.standalone (projectModel dupInvalidFirst)) graphDoc [] (extensionImpls := impls)
        (config := plainDupInvalidCfg)
    unless plainDupInvalidCode != 0 &&
        plainDupInvalidOut.contains "actionable proof requires an incomplete proof" do
      throw <| IO.userError
        s!"Plain blueprintMain accepted invalid-first duplicate: code={plainDupInvalidCode}, out={plainDupInvalidOut}"
    expectUnpublished plainDupInvalidCfg
    let previewDupInvalidCfg := mkCfg "preview-dup-invalid"
    let (previewDupInvalidOut, previewDupInvalidCode) ← IO.FS.withIsolatedStreams <|
      Informal.buildSite (.standalone (projectModel dupInvalidFirst)) graphDoc ["--external-markup-render", "none"]
        impls (config := previewDupInvalidCfg)
    unless previewDupInvalidCode != 0 &&
        previewDupInvalidOut.contains "actionable proof requires an incomplete proof" do
      throw <| IO.userError
        s!"Preview Informal.buildSite accepted invalid-first duplicate: code={previewDupInvalidCode}, out={previewDupInvalidOut}"
    expectUnpublished previewDupInvalidCfg

end Verso.VersoBlueprintTests.BlueprintPreviewSchema

section FrontierRoundTrip
open Lean Informal.Frontier Informal.Realizations Informal.Translations Informal.Validation

private def checkWire [ToJson α] [FromJson α] [BEq α] (value : α) : Bool :=
  (fromJson? (α := α) (toJson value)).toOption == some value

#guard
  let context := Context.forSystem `lean `Port.Project
  let object : ObjectKey := ⟨context, "Port.native"⟩
  let realization : RealizationKey := ⟨.mkSimple "thm:key", `Port.Project, `lean, `proof⟩
  let translation : TranslationKey := .authored `Port.Project `blueprint.policy.«a.b»
  let claim : ClaimKey := ⟨translation, `claim⟩
  let diagnostic : Diagnostic := {
    code := "test", subject := "wire", message := "detail"
    provenance := #[{ id := `producer, moduleName := `Fixture, source := "test", generated := true }] }
  let requirements : Array RequirementKey :=
    #[.realization realization, .declaration realization object, .translation translation, .claim claim].map
      (fun subject => .named subject `contract)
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
    checkWire (Action.reviewCorrespondence requirements[3]!)

end FrontierRoundTrip
